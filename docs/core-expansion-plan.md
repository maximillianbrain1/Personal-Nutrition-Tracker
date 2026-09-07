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

## Phase 2 result — local smart foods

Add Food now derives three mutually exclusive groups from diary history:
**Suggested for you**, **Recently**, and **Favorites**. A stable key combines
the source and food code, falling back to normalized name plus brand, so the
same food cannot occupy more than one group. Favorites are explicit,
per-profile keys stored as optional Hive field 39; older databases therefore
read an empty set without a migration. The food snapshot and its nutrition
remain sourced from diary history rather than being duplicated in config.

The history read is capped at the 750 newest Hive records and cached for 30
seconds by a singleton use case. The entire diary is never materialized just
for opening search. Ranking is pure, local, deterministic, and normalized:

```text
score = 0.22 * exp(-ageDays / 30)
      + 0.20 * log(1 + count) / log(1 + largestCount)
      + 0.32 * (logs in requested meal / all logs)
      + 0.08 * mean(exp(-circularHourDistance / 4))
      + 0.06 * smoothed weekday share
      + 0.05 * recent consecutive-day streak / 7
      + 0.20 when manually favorited
```

Ties use the stable food key. Favorites are allocated first, then the six
highest-scoring non-favorites, then newest remaining foods, which guarantees
cross-section deduplication. The displayed “Usually” quantity is the median of
the nine newest logs in the requested meal when at least two exist, otherwise
the nine newest logs overall. The modal unit is retained and the stored base
quantity is converted back for the editable meal-detail form, so isolated
outliers do not dominate and scale-assisted editing still uses the existing
path.

The acceptance fixture (12 egg breakfasts, 10 yogurt breakfasts, chicken
mostly at lunch, rice at dinner) ranks eggs/yogurt first at breakfast and rice
first at dinner; a 1,000 g yogurt outlier leaves its usual amount at 185 g.
Focused recommendation, recipe-search compatibility, localization, and COSORI
tests pass, and `flutter analyze` is clean. The complete suite reaches 2,190
passes with only the recorded baseline IPv6 failure. The iOS develop simulator
build succeeds. Manual simulator verification with sample history showed both
deduplicated sections and favorite controls, and opening Brown rice carried its
displayed usual 520 g into the editable quantity field.

## Phase 3 result — cooked recipe yield

Recipes can now store the actual finished batch mass independently of the raw
ingredient total. The builder accepts decimal gram values manually and, when a
scale is configured, reuses the existing `ScaleRepository`, `SmartScaleBloc`,
settled-reading policy, and scale controls. The saved record includes the
measurement source/time and a deterministic fingerprint of the ingredient
snapshot. No second BLE path was introduced.

All supported nutrient fields are first summed from the ingredient snapshots
and then normalized against the finished mass. The acceptance fixture starts
with 2,000 g of ingredients, records a 1,600 g finished yield, and verifies that
a 400 g portion receives exactly one quarter of calories and every other
supported nutrient. Recipe logging continues through the existing editable
meal-detail screen, including its scale-assisted quantity entry; portions over
the saved batch mass show a warning without corrupting the value.

Any ingredient add, edit, or removal explicitly invalidates the measurement,
clears its metadata, and restores ingredient-mass nutrition until the yield is
confirmed again. Users can also deliberately clear a yield. Missing and zero
weights are handled without division by zero, decimal measurements round-trip
through Hive, and pre-existing recipes with a deliberate total-weight override
retain it as a legacy yield and gain a fingerprint on their next save.

Localization generation has no untranslated keys; `flutter analyze` and 33
focused cooked-yield tests pass. The full suite reaches 2,197 passes with only
the recorded baseline zoned-IPv6 failure, all 10 COSORI/scale regression tests
pass, and the iOS develop simulator build succeeds. The rebuilt app installed
and launched on the booted iPhone 16 Pro simulator, but the host locked before
the final interactive UI walkthrough, so that visual smoke check could not be
completed in this run.

## Phase 4 result — Nutrition Facts scanner

The custom-food flow now offers **Scan Nutrition Facts** from Add Food and the
Recipes/Custom Foods page. A failed product-barcode lookup offers the same
local fallback, and the custom-food editor itself has a scan action so an
inaccurate database result can be replaced with a reviewed local food.

The implementation keeps strict boundaries: `image_picker` captures a single
camera image; `NutritionLabelOcrService` passes its temporary path to the
native on-device recognizer; `NutritionLabelParser` consumes only raw text;
and the result opens the existing advanced custom-food editor. The image is
deleted immediately after recognition. OCR results are never saved
automatically: the user must review the values, enter a valid food name, and
use the existing save action/persistence path.

The selected OCR dependency is
[`google_mlkit_text_recognition` 0.17.1](https://pub.dev/packages/google_mlkit_text_recognition/versions),
published under the MIT license for Android/iOS and updated for this app's
Flutter 3.44 / Dart 3.12 toolchain. It is the narrow text-recognition package,
not the size-heavy umbrella plugin. The native APIs run on-device. Its iOS
15.5 minimum matches the project. The plugin's documented Apple-silicon
simulator hook is enabled in the Podfile because Google's binary ML Kit pods
do not natively expose an arm64-simulator slice.

The pure parser tolerates optional unit spaces, decimal values, common OCR
`I`/`l`/`O` substitutions, `Total Carbs`, British `Dietary Fibre`, and the
“Includes 5 g Added Sugars” order. It separates a description such as `2/3
cup` from the parenthesized 55 g serving mass. Nutrient values remain
per-serving in the review form and the existing custom-food transformation
converts them exactly once to per 100 g. The advanced editor now exposes the
remaining supported label nutrients (including trans fat, cholesterol, and
the stored vitamins/minerals) rather than discarding recognized values.
Added-sugar extraction is tested but is not persisted because the current
nutrient data model has no added-sugar field.

Labels containing “per serving / per container” or “as packaged / as
prepared” produce separate candidates and block on an explicit localized
column choice. A second column's mass is deliberately left blank and must be
entered during review, since applying the first column's serving grams would
silently mis-normalize container/prepared values.

Four deterministic fixtures cover a clean US label, noisy OCR, a compact
label, and multiple columns. They verify serving grams, calories, fat,
saturated fat, carbohydrates, fiber, sugars, added sugars, protein, sodium,
and unit conversion. A save-pipeline test verifies one-time per-serving to
per-100-g conversion, including extended nutrients. Localization generation
has no untranslated keys and `flutter analyze` is clean. The full suite
reaches 2,202 passes with only the recorded baseline zoned-IPv6 failure; all
10 COSORI/scale regression tests pass. The iOS develop simulator build,
including the ML Kit native pods, succeeds and the rebuilt app launches. The
Mac remained locked, so the camera/review UI could not be interactively driven
in the simulator; simulator cameras also cannot validate real label capture.

## Phase 5 result — advanced nutrition analytics

Trends now supports 7-, 30-, and 90-day windows plus an explicit custom date
range. The selected custom dates survive profile, weight, and unit refreshes.
The existing All option remains available. Charts use the selected period end
instead of assuming today, so historical custom ranges render consistently.

`NutritionAnalyticsService` owns the calculations outside the widget tree. A
bounded Hive repository query filters intakes while iterating storage and reads
only the current and analogous previous period. Logical-day assignment uses the
configured day-start offset and preserves date-only diary/import labels. The
service emits `NutritionPeriod`, `NutrientSummary`, `NutrientContribution`,
`FoodUsageSummary`, and `EnergyBalanceSummary` values consumed by Trends.

Daily averages cover calories, protein, carbohydrate, fat, fiber, sodium, and
saturated fat. Only days represented by a tracked-day record enter the
denominator: a tracked day with zero intake remains zero, while a missing diary
day is omitted. Protein and fiber use minimum semantics; sodium and saturated
fat use maximum semantics; calories use the app's existing asymmetric target
window; carbohydrate and fat use a ±10% target range. The UI shows those
directions/ranges explicitly along with hit counts and consistency percentages.

Nutrient detail screens include a tracked-day chart, comparison with the
analogous prior period, and exact food contributions calculated from each
logged quantity (`per100 × amount / 100`). The acceptance fixture totals 180 g
protein and produces Chicken 90 g / 50%, Eggs 50 g / 27.78%, and Yogurt 40 g /
22.22%. The overview also offers net carbs only when both carbohydrate and
fiber data exist. Food analytics reports most frequently logged foods and
their average logged amount; every core nutrient's detail view provides its
corresponding top contributors.

The energy/weight card is deliberately descriptive. It compares average logged
calories with the average tracked calorie target, totals that logged
difference, shows weight change, and reports a rough body-mass-change energy
equivalent. The single assumption is centralized as 7,700 kcal/kg in
`EnergyBalanceSummary.approximateKcalPerKgBodyMass`. The interface states that
food logs and body weight are imperfect proxies and does not present the values
as a metabolic measurement.

Deterministic tests cover all seven nutrient averages, exact contribution
amounts and shares, tracked-zero versus missing days, minimum/maximum/range
goals, prior-period comparisons, custom inclusive ranges, energy estimates,
weight change, net carbs, refresh preservation, and the 06:00 logical-day
boundary. All supported locales contain the new UI strings and `flutter
analyze` is clean. The complete suite reaches 2,213 passing tests with only the
same pre-existing zoned link-local IPv6 failure recorded at baseline. All 15
scale/COSORI-focused tests pass. The iOS develop simulator build succeeds; the
rebuilt app installs and launches, and a manual simulator walkthrough confirms
the 7/30/90/custom controls, tracked-day overview, directional targets, net
carbs, and nutrient-detail navigation. Android remains unavailable because no
Android SDK is installed. Phase 5 adds derived queries and no persisted fields,
so it requires no database migration and leaves existing history untouched.
