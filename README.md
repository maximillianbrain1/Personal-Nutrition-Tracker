# Personal-Nutrition-Tracker

Personal-Nutrition-Tracker is an open-source nutrition and training app for iOS
and Android.
Cook one batch, weigh each person's portion, and log it to their own food
diary in one session.

Built on [OpenNutriTracker by Simon Oppowa and contributors](https://github.com/simonoppowa/OpenNutriTracker),
which provides the food diary, barcode scanning, and food database search.

## What we added

- **Household servings.** Record the cooked weight of a recipe and enter each
  person's portion by hand or with a scale. The app calculates nutrition from
  each share of the batch and logs it to that person's local profile after
  review. Share recipes and workout routines between phones with
  [copy-and-paste codes](docs/household-sharing-setup.md).
- **COSORI Bluetooth scale.** We reverse-engineered the scale's Bluetooth Low
  Energy protocol so stable gram readings can fill in meal portions and recipe
  ingredients. [Protocol notes](docs/cosori-scale-protocol.md)
- **Recipe and label capture.** [Import recipes](docs/recipe-import.md) from
  links, pasted text, or cookbook photos. On-device OCR reads recipe pages and
  nutrition labels. Review food matches and weights before saving, or keep an
  unfinished recipe as a draft.
- **Training and adaptive nutrition.** Build routines from the offline exercise
  catalog, log sets and reps, and track body measurements and supplements.
  Review calorie targets based on confirmed food diaries and weight trends.
  See steps, sleep, and pulse from Apple Health or Health Connect.
  [Adaptive nutrition](lib/features/adaptive_nutrition) ·
  [Wearable health](docs/wearable-health-sync.md)
- **Native iPhone tools.** Use Home Screen widgets, Live Activities for workout
  rest timers, and depth-assisted portion estimates on compatible devices.
  [Optional Apple Intelligence assistance](docs/apple-intelligence.md) helps
  interpret meal and recipe text on supported iPhones.

## Privacy

Profiles, diaries, and recipes are stored locally in encrypted Hive boxes.
Food search connects to Open Food Facts and OpenNutriTracker's Supabase backend,
which includes USDA FoodData Central and Germany's BLS. Recipe URL imports
contact the linked site. [Food database setup](docs/supabase-self-hosting.md) ·
[Upstream privacy reference](https://github.com/simonoppowa/OpenNutriTracker#privacy)

## Run locally

Install [FVM](https://fvm.app/) and set up Xcode or the Android SDK for your
target device. Run these commands from the root of a fresh checkout.

```sh
fvm install
cp .env.example .env
fvm flutter pub get
fvm flutter gen-l10n
fvm dart run build_runner build
fvm flutter run --flavor develop
```

Use your Supabase URL and anon key in `.env` for backend food search. For
physical iPhone builds, configure signing for your own development team in
Xcode.

## License and credits

The app code is licensed under [GNU GPL v3.0](LICENSE).

- **Workout tracking.** The workout logbook adapts Train Libre's logic for
  choosing the next set, including within supersets.
  [Train Libre source](https://github.com/rfivesix/train-libre/tree/5e20bca4a11239dda85d5f37e6e95256ba31012a) ·
  [Adapted implementation](lib/features/training/domain/workout_next_set.dart)
- **Exercise data.** The offline catalog adapts the OpenExerciseDB dataset
  bundled with Train Libre. The catalog is licensed under CC BY-SA 4.0 and
  derives in part from wger. Individual exercise and translation records retain
  their original authors and licenses.
  [OpenExerciseDB](https://github.com/rfivesix/OpenExerciseDB) ·
  [wger](https://wger.de) · [Catalog notice](assets/training/NOTICE.md) ·
  [Per-record attribution](assets/training/ATTRIBUTION.md)
