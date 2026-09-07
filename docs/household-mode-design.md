# Household serving mode

## Current architecture audit

Repository: `/Users/max/Documents/ChatGPT/break-scale/OpenNutriTracker`.
Development started from clean commit `27d1e937` on
`feat/core-nutrition-expansion`; implementation lives on
`feat/household-serving-mode`.

OpenNutriTracker uses feature-oriented clean architecture and encrypted Hive
storage. `ProfileDBO` records live in one shared registry. Each profile points
to an isolated set of intake, tracked-day, user, config, activity, weight,
water, and fasting boxes through its `boxSuffix`. The empty suffix preserves
the original single-profile box names. Shared definitions (recipes and custom
meals) remain global.

`HiveDBProvider.switchProfile` closes and replaces the live per-profile box
set and changes `activeProfileId`. Household mode does not call it. The existing
`SendIntakeToProfilesUsecase` already proved the intended alternative: open a
target's encrypted boxes with `openScopedBox`, wrap them in
`ScopedHiveDBProvider`, and run the normal repositories against that provider.
The active profile uses the already-open provider and inactive profiles use
scoped providers, so the active profile pointer and UI state do not move.

Intakes contain a denormalized `MealEntity` nutrition snapshot, gram-equivalent
amount, meal type, and timestamp. Diary summaries are held separately in
`TrackedDayDBO`. Normal logging writes an intake, creates the tracked day with
that profile's goals if needed, and adds calories/macros. Household logging
uses the same entities and goal calculations, then reconciles the summary from
the target profile's actual diary records to make retry idempotent.

Recipes are global definitions whose aggregate nutrition is calculated from
their ingredients. `RecipeEntity.toMealEntity()` exposes that existing per-100g
nutrition pipeline. A measured cooked yield replaces the recipe's denominator
while retaining total batch nutrition. Its ingredient fingerprint is checked
on use; ingredient edits invalidate the measurement and block logging until it
is confirmed or remeasured. Therefore a household serving of `x` cooked grams
naturally receives `x / cookedYield * totalRecipeNutrition` without a second
nutrition implementation. The intake snapshots also mean a later recipe edit
does not rewrite a committed serving.

The COSORI integration is a single `ScaleRepository` backed by
`CosoriBleScaleRepository`. It filters the advertised device, validates the
manufacturer/model and GATT transport, performs the captured encrypted
handshake, decodes A187 measurements, and publishes connection and reading
streams. `mealQuantityFromScale` accepts only positive, stable gram readings.
Household mode reuses the same repository/bloc and policy. No new BLE write or
remote-tare command was added; the screen instructs the user to press the
physical tare button. See `docs/cosori-scale-protocol.md` for the prior physical
protocol validation.

Baseline `flutter analyze` was clean. The baseline `flutter test` run completed
2,213 tests with one unrelated existing failure:
`plaintext_destination_guard_test.dart` expects a zoned link-local literal to
be allowed.

## Design

Household membership is a nullable Hive field on each existing profile record.
Null migrates to false, so no profile or diary data is copied or reset. Settings
provides a lightweight selector; no account or duplicate-profile model exists.
Deleting a profile removes it from the household automatically because the
membership is on the profile itself.

`HouseholdServingSession` is an in-memory draft containing the meal snapshot,
meal/date, optional cooked batch weight, members, per-member grams and entry
source, plus draft/ready/committed status. Weighing never writes a diary. The
review computes every nutrient by applying each person's grams to the existing
per-100g snapshot, shows total portioned and informational remaining weight,
and commits only when the user chooses **Log household**. Manual entry remains
available with or without a connected scale. Members can be edited, removed,
or temporarily added to the session.

Recipe detail keeps ordinary **Add to diary** behavior unchanged and adds the
contextual **Serve household** action. Both flows use the existing meal-type
picker and local `DateTime` behavior. Leftovers remain ordinary recipe logs;
there is deliberately no inventory mutation.

## Write and failure strategy

`sendIntakesToProfiles` accepts a `ProfileIntakeTarget` per destination, so
amounts differ independently. Targets are processed sequentially because Hive
does not provide a transaction spanning separate boxes. Each household intake
gets a stable session/profile id. Before insertion the destination is checked
for that id; retry therefore cannot duplicate a member whose first write
succeeded.

Each target returns `logged`, `alreadyLogged`, `skipped`, or `failed`. The UI
reports partial success with the failed profile names and offers retry. Every
attempt, including an already-present intake after an interrupted attempt,
recomputes the day's calorie and macro summary from actual diary entries. This
repairs interruption between the intake and summary writes without double
counting. Cross-profile all-or-nothing atomicity is impossible with isolated
Hive files, so explicit per-profile outcomes plus safe retry is the strongest
practical guarantee without weakening isolation.

## Persistence and migration

`ProfileDBO.isHouseholdMember` uses Hive field 5 and is nullable on disk. The
generated adapter treats missing field 5 as null; the domain mapping treats it
as false. This is the repository's established additive migration mechanism.
No boxes are deleted, renamed, or reset.

## Scope notes

Repeat-meal support remains unchanged. Persisted household split suggestions
are intentionally deferred; they are optional and must never silently assume
today's quantities, especially in scale mode. Remaining cooked food is display
only. Remote tare is not exposed because no already-validated tare operation
exists in the repository.
