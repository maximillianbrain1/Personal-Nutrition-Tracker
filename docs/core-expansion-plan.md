# Core nutrition expansion

## Audit baseline

- Repository: the nested `OpenNutriTracker` Git repository in this workspace.
- Starting point: `feat/cosori-smart-scale` at `5e2b21e2`, the branch that adds
  the working native COSORI integration. Work continues on
  `feat/core-nutrition-expansion` so the scale commit remains in its history.
- Working tree was clean before the feature branch was created.
- Toolchain: Flutter 3.44.6 / Dart 3.12.2 through FVM.
- Baseline `flutter analyze`: clean.
- Baseline tests: 2,180 passed; one pre-existing failure in
  `plaintext_destination_guard_test.dart` for a zoned link-local IPv6 literal.
  The scale decoder, repository, BLoC, and quantity-entry tests passed.

## Existing architecture

The app uses feature-oriented clean architecture with Flutter BLoCs and GetIt.
User data is stored locally in AES-encrypted Hive CE boxes. Diary intakes are
denormalized snapshots: `IntakeDBO` stores a unique id, unit, base amount,
meal type, complete `MealDBO`, and local `DateTime`. `TrackedDayDBO` caches
daily calorie/macro goals and totals. The configured day boundary is applied
by `DayBoundaryCalc`; midnight values used by diary navigation are treated as
day labels rather than instants.

`MealEntity` supports remote, custom, and recipe sources, serving metadata,
and the full nutrient model. Recipes aggregate every supported nutrient from
ingredient snapshots and expose the result as a normal `MealEntity`. Custom
foods already have a single edit/save pipeline. Search combines custom foods,
recipes, cached results, and remote OFF/Supabase results; a recent-intake BLoC
already exists, but there is no explicit favorite model. Trends already read
tracked days, intake history, activities, and weight logs. Export/import
serializes the existing DBOs. Hive evolves records by appending optional
`@HiveField` values and regenerating checked-in adapters; there is no destructive
schema-version migration step.

The COSORI integration is correctly isolated behind `ScaleRepository`, with a
single `CosoriBleScaleRepository` singleton and factory-created
`SmartScaleBloc`s. New weighing surfaces must use that abstraction and must not
add BLE discovery, pairing, decoding, or connection code.

## Implementation plan

1. Add a transactional-style copy use case that creates fresh intake ids,
   remaps timestamps onto a destination logical day, updates cached day totals
   once per batch, and supports undo. Add explicit append confirmation,
   per-meal copy, individual “Log again”, and selective “Copy yesterday” UI.
2. Build reusable in-memory usage statistics from one bounded history read.
   Rank locally with documented normalized recency, frequency, meal-context,
   time/day context, streak, and favorite signals; use a recent contextual
   median for quantity. Surface deduplicated Suggested/Recent/Favorites groups.
3. Append optional cooked-yield fields to recipes. Invalidate yield when the
   ingredient fingerprint changes, compute all nutrients against cooked mass,
   and reuse `ScaleRepository` for yield and portion weighing.
4. Add a pure, fixture-tested Nutrition Facts parser, then an on-device OCR
   adapter and editable confirmation screen that saves only through the custom
   food pipeline. Images remain temporary. Ambiguous multi-column labels require
   a user choice.
5. Add an analytics service over shared period/intake queries, keeping work out
   of widget builds. Extend Trends with tracked-day averages, target semantics,
   exact food contributions, comparisons, and clearly qualified energy/weight
   estimates.

Each phase is formatted, localized, analyzed, tested, built, manually exercised
where a simulator/device is available, checked against COSORI regressions,
documented here, and committed before the next phase.

## Phase 1 result — repeat and copy tools

- Added one copy use case for selective whole-day and per-meal copies. It
  generates fresh intake ids, retains the stored meal/recipe/custom-food
  snapshot and base quantities, remaps each time within the destination's
  configured logical day, updates the denormalized tracked-day totals, and can
  undo the batch.
- Added **Copy yesterday** with All meals and individual meal selection. A
  destination that already contains entries requires an explicit Append
  confirmation; copied entries never replace existing data.
- Added per-meal copy and per-item **Log again**. Log again opens the existing
  meal-detail route with the prior display unit and quantity pre-filled, so the
  amount remains editable and the existing scale-assisted input remains
  available.
- Added localized strings for every supported locale and deterministic Hive
  repository tests covering the Eggs 150 g / Toast 80 g / Coffee 250 ml
  acceptance case, new ids, unchanged history, totals, undo, and a 06:00
  logical-day boundary.
- Verification: localization generation has no untranslated keys; `flutter
  analyze` is clean; the focused copy tests and all COSORI feature tests pass;
  the iOS develop simulator build succeeds and launches. Android build
  verification is unavailable because this machine has no Android SDK or
  `ANDROID_HOME`. The complete suite reports 2,184 passing tests and the same
  single pre-existing zoned link-local IPv6 failure recorded in the baseline.
  The simulator reached onboarding; its optional demo-data bootstrap remained
  in a loading state, so interactive seeded-history verification was not
  available in that run.
