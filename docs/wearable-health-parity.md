# Wearable health source comparison and validation

Reference inspected: [rfivesix/train-libre](https://github.com/rfivesix/train-libre)
at **5e20bca4a11239dda85d5f37e6e95256ba31012a** (2026-10-25 checkout).
The actual Dart/native implementation was inspected, rather than treating the
README as the feature specification.

## Comparison

| Train Libre implementation inspected | Breakscale implementation |
| --- | --- |
| `features/diary/presentation/diary_health_sync_coordinator.dart`, diary view model; analytics section cards | Reactive four-metric Home/Diary card and full dashboard; selected-day navigation and per-metric analysis |
| `features/steps/presentation/steps_module_screen.dart`, day/week/month chart widgets; `steps_aggregation_repository.dart`, steps sync/local persistence | Hourly/day/7-day/31-day charts, history/date selection, explicit historical refresh, automatic or single-source view, custom target; platform daily aggregation avoids phone+watch addition |
| `features/sleep/domain/scoring/sleep_scoring_engine.dart` and `metrics/regularity_calculator.dart` | Upstream five-domain SHS v3 scoring and circular regularity calculators adapted with attribution; score/completeness/component values, score trend, timing/regularity/stages/continuity/duration |
| Sleep day/week/month overview pages, timeline/score widgets, `nightly_metrics_calculator.dart`, `heart_rate_metrics.dart`, source mappers/pipeline | Noon-to-noon main-night timeline, stage durations, awake periods, efficiency, nap separation, period duration/score charts, sleep pulse and 30-night baseline/delta |
| `features/pulse/domain/pulse_analysis_engine.dart`, pulse repository/tracking service/screen | Timestamp de-duplication, valid pulse range, weighted averages, min/max, direct resting measurement, sample counts/coverage, sample/period charts and history |
| Measurement health imports and measurement export records | Non-destructive health-weight overlay in existing measurement history and trend chart; manual-first collision policy, hidden imported readings, app weight units |
| `features/health_export/health_export_coordinator.dart`, export models/service, Apple Health/Health Connect adapters/platforms; export settings | Separate per-domain/profile consent and native idempotent exports for local weight, water, available nutrition nutrients, and manual workout summaries; replacement, deletion reconciliation, retry/profile guards |

The score and circular regularity files (and their adapted upstream tests) are
GPL-3.0-derived work from Train Libre; this repository also uses GPL-3.0. The
source revision and license attribution appear in those files. Ingestion,
storage, widgets and export orchestration are adapted to this app rather than
copying Train Libre's Drift/Riverpod schema and lifecycle.

## Deliberate differences and limits

- The analysis surfaces use this app's theme, navigation, encrypted Hive profile
  lifecycle, existing weight history and nine locales. Periods are rolling
  1/7/31-day windows ending at the selected date, rather than separate upstream
  calendar-week/calendar-month page implementations.
- Sleep scoring formulas match the inspected upstream engine. Inputs use the
  `health` plugin's available records, not Train Libre's native ingestion and
  full source-confidence/session-repair metadata. Main sleep uses the documented
  90-minute gap/noon window policy. Upstream's separate explanatory detail-page
  layouts are consolidated into the sleep analysis screen. Sleep scores remain
  informational estimates, not diagnoses.
- Pulse uses a five-minute influence cap on either side of an observation.
  Upstream's nearest-neighbor weighting can extend to window edges and span
  large gaps; this implementation shows observed coverage instead. Resting
  pulse uses the platform's actual resting category rather than substituting
  upstream's lowest-20%-sample estimate when unavailable.
- There is no direct Garmin integration, companion watch app, or invented
  wearable HRV/oxygen/temperature data. Source availability and historical
  access are constrained by Apple Health/Health Connect and granted categories.
- Export supports the measurements actually logged by this app. Imported body
  fat is never re-exported; a historical BMI is not fabricated from the current
  height. Workout export carries the session summary/type, not Train Libre's
  optional lifting segment metadata. No manual step records exist to export.
- Health snapshots are not part of the existing food/activity zip backup.
  Local clear/profile deletion does not remove already exported health-store
  records; the settings disclosure explains where to remove them.

## Validation

Automated suites cover interval overlap and duplicate writers, source selection,
missing/invalid data, awake/stage precedence, nap isolation, pulse weighting and
coverage, DST/UTC offsets, upstream score/regularity behavior, late replacements,
midnight debounce, old history retention, repeated imports, permission denial,
partial grants, failure retention, opt-out/clear/profile races, manual weight
preservation/hiding, exported units and missing nutrients, idempotent retry,
edits/deletes, consent changes and export feedback-loop exclusion.

Widget suites exercise dashboard/detail navigation, source/goal/range controls,
loading/error/empty states, live profile changes, and all four detail screens
at 320 logical pixels with 200% text. The simulator harness runs the production
screens with realistic synthetic phone/watch overlap, sleep stages and pulse
samples in an isolated encrypted temporary box. It does not read the simulator's
health store or touch real profile consent. Screenshots are emitted under
`build/wellness-qa/` by `test_driver/wellness.dart`.

Commands and final results are recorded below after validation completes.

### Final results — 2026-10-25

| Check | Result |
| --- | --- |
| `.fvm/flutter_sdk/bin/flutter test` | **2,391 passed**, including existing food, training, weight, profile, workout-import and deletion regression suites |
| `flutter analyze` with the pinned FVM SDK | **No issues found** |
| Localization generation/key audit | All nine ARBs contain all 51 wellness keys; no missing localization keys; `l10n_untranslated.json` is `{}` |
| `git diff --check` | Passed |
| Production-widget simulator scenario | Passed on iPhone 15 Pro Max / iOS 18.6 and iPhone SE (3rd generation) / iOS 18.6; **26 screenshots** total |
| Narrow/large-text tests | All four detail screens passed at 320 logical pixels / 200% text in widget tests; 200% text also exercised on both simulator sizes |
| Android normal debug app | `flutter build apk --debug --flavor develop -t lib/main.dart --no-pub` passed, including Kotlin Health Connect writer compilation |
| iOS normal release app | `flutter build ios --release --flavor develop -t lib/main.dart --no-pub` passed; team `NGT8AG89TW`; normal `lib/main.dart` entry point |
| Physical iPhone delivery | Rechecked connected Max’s iPhone; installed and launched `com.maximillianbrain.breakscale.develop` in place using `devicectl`; **no uninstall, reset, or demo/test entry point** |

The simulator scenario traverses the embedded health card, steps, sleep, pulse,
weight, and the real weight-history screen. It verifies a same-day manual entry
survives the imported overlay, hiding an imported weight survives another sync,
loading/error/empty refresh states behave correctly, and profile switching
removes the previous profile's cards. The circular regularity calculation was
also corrected for a floating-point edge case where identical wake times could
produce NaN; a dedicated regression test pins the fix.

Screenshots and concise evidence are under `build/wellness-qa/` and
`build/wellness-qa-narrow/` (generated, intentionally not committed). The small
QA simulator was removed after testing. The signed normal iOS app remains at
`build/ios/iphoneos/Runner.app`.

**Verification limit:** synthetic simulator data exercised the production UI,
analysis, encrypted cache and weight overlay, while platform channels were
mocked for automated export/permission tests. Native writers compiled for both
platforms. Actual Apple Health / Health Connect grants, real wearable ingestion,
native record replacement/deletion and consent revocation were **not** exercised
against real health stores. Installation/launch on the physical iPhone is not a
claim of live health synchronization. No private health samples were inspected
and no new consent/export setting was silently enabled.
