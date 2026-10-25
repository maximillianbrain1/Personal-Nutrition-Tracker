# Breakscale training and household CloudKit slice

This document records the initial implementation. For the current recipe/routine
template library, manual transfer, version 2 schema and Apple enrollment blocker,
see [Household sharing setup](household-sharing-setup.md).

## Checkout and provenance

Work started on October 24, 2026 in the nested application repository,
at commit `79613c1a57e64014ce9f94fa08286a3778904a3b` on
`feat/household-serving-mode`. The outer folder is a different Git repository.
Created `codex/breakscale-private-household` from that app checkout, carrying
its existing uncommitted changes. No reset, stash, merge, push, deployment,
invitation, or user-data upload was performed.

The other visible chats using this folder were idle or stopped when checked.
The missing historical conversation plan was not available; this implementation
follows the explicit workout and privacy requirements in the handoff.

**Inherited before this branch:** the complete `lib/features/training/`
directory (repository, models, catalog, analytics, page, muscle map),
`training_domain_test.dart`, `training_muscle_map_test.dart`, training navigation,
profile-scoped TrainingBox storage, diary activity links/deletion, health import
deduplication, local backup hooks, and the training locale strings.
These were uncommitted, and the inherited app did not compile: baseline analysis
reported 22 issues, including syntax errors, a missing muscle-label function,
and an undefined CSV exporter.

**New work:** repairs and tests of that inherited workout slice, editable RIR,
next-set ordering adapted from Train Libre, a flat CSV set export, correct
persistent diary projection replay, custom macro-ratio preservation on edits,
dialog/controller lifecycle repair, updated training-aware test fixtures, and
the isolated local household/Swift scaffold described below. No upstream
nutrition module, backend, database, exercise catalog, UI, or telemetry imported.

## Train Libre audit

Pinned public source:
[rfivesix/train-libre at 5e20bca4a11239dda85d5f37e6e95256ba31012a](https://github.com/rfivesix/train-libre/tree/5e20bca4a11239dda85d5f37e6e95256ba31012a).
Audited source in a temporary checkout; it is not a runtime dependency.

- The code has a GPL v3 LICENSE; this app also has a GPL v3 LICENSE.
  The adaptation remains in that licensed application, with pinned source and
  modification notices in the adapted file. Distribution must retain the source,
  license and attribution obligations.
- The exercise database is separately licensed: README and THIRD_PARTY_NOTICES
  identify OpenExerciseDB under CC BY-SA 4.0, derived in part from wger, with
  record-level license/author attribution. No database, illustration, font,
  instruction text, or exercise dataset was copied.
- Architecture uses feature modules, Provider/view models, Drift/SQLite and
  legacy sqflite, unlike this app's BLoCs and encrypted Hive CE. Importing the
  storage layer wholesale would duplicate both schema and migration systems.
- Direct dependencies include posthog_flutter ^5.36.0, icloud_storage ^2.0.3,
  workmanager ^0.10.7, http ^1.2.0, speech_to_text ^7.4.0,
  audioplayers ^6.1.0, permission_handler >=12.0.3 <13.0.0, and a Git
  flutter_body_highlighter dependency declared at main (lockfile resolves it).
  Several UI/plugin versions differ from this app's pins. None was added here.
- PostHog's implementation defers SDK setup until telemetry opt-in and
  configures event filters. Its existence still means the project cannot be
  treated as a network-free library. AI clients call provider endpoints;
  catalog refreshers fetch remote content; iCloud backup is a separate path.
  All excluded.
- Health integrations include Apple Health/Health Connect weight, steps,
  workout heart rate and sleep adapters, plus native platform channels.
  None imported. Existing Breakscale health imports remain local.
- Reusable, narrow pure logic: workout next-set ordering, set completion,
  progression rules and metric calculations. Imported only the contiguous
  superset round-order algorithm from
  `lib/features/workout/domain/workout_next_set.dart`, adapted to existing
  snapshot/string-ID models and treating skipped sets as terminal.
  Other progression and recovery calculations remain inherited Breakscale code;
  this is not feature parity with Train Libre.

Audit scope is the declared dependencies and relevant workout/network/health
source paths at the pinned revision, not a complete transitive security audit.

## Working workout slice

Training is reachable through the inherited main navigation. Start a workout,
choose an exercise, add/edit a set, enter load and reps, optional RPE and RIR,
and choose Complete. Reps, RIR and rest persist in the encrypted profile box.
Completing a previously unfinished set starts the saved wall-clock rest deadline;
editing an already-completed set does not restart it. Pausing clears the timer.
The next pending set is selected in the list, alternating contiguous superset
members by round and tolerating unequal set counts.

Completed workouts project one linked activity into the local diary. The
after-image journal is encoded, read back, then replayed through the same path
used after interruption. This fixes a normal-save crash caused by nested DBO
objects not yet having crossed the JSON boundary. Replays replace activities
and day totals rather than incrementing them twice. Editing/deleting calorie
credit adjusts the existing day goal; custom macro percentages are retained.
Health-linked deleted sessions retain local external-ID tombstones.

Settings backups include canonical training.json for merge import; CSV export
adds training_sets.csv with session/exercise/set IDs, status, kg, reps, RIR,
RPE, rest seconds and completion time. These are existing explicit local export
flows, completely separate from household sharing. CSV is a flat set report,
not a complete routine/program backup.

## Household boundary and offline CloudKit scaffold

A new encrypted global HouseholdDraftBox is independent of every profile's
private boxes and the existing local household-serving feature. The draft
store supports idempotent creation, owner-checked equipment editing, restart
persistence and deletion. The owner token is random local installation metadata,
not an Apple account, person/profile ID, membership proof, or CloudKit permission.

The only native payload is exactly:
`schemaVersion`, `householdId` (UUID v4), and `equipment`, whose values are
limited to kitchenScale, oven and airFryer. The local owner token is omitted.
There is no freeform note, diary, recipe-nutrition payload, training record,
body measurement, serving quantity, participant profile, or HealthKit field.
Dart and Swift have explicit allowlists; Swift rejects unknown keys and values.

`HouseholdCloudKitBridge.preview` uses a registered Flutter method channel on
iOS and an explicit local-only fallback elsewhere. Swift constructs a dedicated
custom zone ID, an equipment CKRecord and a zone-wide CKShare with public access
disabled. It does not save any of them. No CKContainer is opened, no account
queried, no sync engine started, and no upload/invitation method exists.

`HouseholdSyncConfiguration.make` is only a future provisioning seam: it
accepts a private or shared CKDatabase and sets automaticallySync=false.
It returns a CKSyncEngine configuration, not a running engine. It has no
production delegate, durable engine-state store, conflict resolver or remote
fetch/apply path. Nothing invokes it. CKSyncEngine requires iOS 17+; the draft
preview itself does not raise the app's minimum iOS deployment target.

CloudKit owner records must live in a custom private zone; invited participants
access the accepted share through their shared database. Apple Family membership
does not create a CKShare or grant access.
See Apple's [CKShare documentation](https://developer.apple.com/documentation/cloudkit/ckshare)
and [CKSyncEngine documentation](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5).

## Provisioning and remaining work

Cloud sharing is deliberately not exposed as a working user-facing feature.
There are no iCloud entitlements/container IDs, CKSharingSupported switch,
background sync, share acceptance or invitations added in this slice.

Before an approved on-device sharing trial:
1. Choose the exact additional non-health object types and review their fields.
   Do not connect local nutrition/training exports or profile boxes.
2. Provision an app-specific CloudKit container and development entitlements
   for both app flavors with the Apple developer account.
3. Implement per-account private/shared engines, encrypted durable engine state,
   outbound allowlisted records, inbound validation, change tags/conflicts,
   deletions, retry/offline behavior, account changes and revocation cleanup.
4. Resolve actual ownership and participant permissions from CKShare, never
   localOwnerId. Add explicit review, create/share/accept/leave/revoke UI.
5. Obtain approval before saving records, enabling sharing, sending invitations
   or uploading any user data. Test two Apple accounts/devices, rejected/revoked
   shares, sign-out/account changes and offline edits.

Hardware COSORI, OCR camera and HealthKit permissions were not exercised.
The baseline IPv6 test failure mentioned in older project notes must be assessed
from this run's actual results rather than assumed.

## Exact file ownership

Inherited tracked changes carried forward:
- lib/core/data/data_source/{user_activity_data_source.dart,user_activity_dbo.dart,user_activity_dbo.g.dart}
- lib/core/domain/entity/user_activity_entity.dart
- lib/core/domain/usecase/{delete_all_user_data_usecase.dart,delete_user_activity_usecase.dart}
- lib/core/presentation/main_screen.dart
- lib/core/utils/{hive_db_provider.dart,locator.dart}
- lib/features/diary/{diary_page.dart,presentation/bloc/calendar_day_bloc.dart}
- lib/features/home/{home_page.dart,presentation/bloc/home_bloc.dart}
- lib/features/settings/domain/usecase/{export_data_usecase.dart,import_data_usecase.dart}
- lib/l10n/intl_{en,de,cs,it,pl,sk,tr,uk,zh}.arb

Inherited untracked files carried forward:
- lib/features/training/domain/{training_models.dart,training_catalog.dart,training_analytics.dart}
- lib/features/training/data/training_repository.dart
- lib/features/training/presentation/{training_page.dart,widgets/muscle_map.dart}
- test/unit_test/training_domain_test.dart
- test/widget_test/training_muscle_map_test.dart

This turn modified inherited training_repository.dart, training_page.dart and
muscle_map.dart, added trainingRir to the nine ARBs, regenerated the existing
user_activity_dbo.g.dart, and extended hive_db_provider.dart/locator.dart for
household drafts. The remaining inherited paths above were preserved.

New implementation files:
- lib/features/training/domain/workout_next_set.dart
- lib/features/household_sharing/domain/household_draft.dart
- lib/features/household_sharing/data/{household_draft_store.dart,household_cloudkit_bridge.dart}
- ios/Runner/{HouseholdCloudKitDraft.swift,HouseholdCloudKitBridge.swift}

New native wiring:
- ios/Runner/AppDelegate.swift
- ios/Runner.xcodeproj/project.pbxproj

New tests and audit:
- test/unit_test/{household_cloudkit_draft_test.dart,workout_next_set_test.dart,training_repository_test.dart}
- test/widget_test/training_logging_test.dart
- tools/tests/household_cloudkit_draft_test.swift
- docs/breakscale-training-cloudkit.md

Updated fixtures to supply the inherited TrainingBox:
- test/helpers/fake_hive_db_provider.dart
- test/unit_test/{import_workouts_usecase_test.dart,delete_all_user_data_usecase_test.dart,delete_all_user_data_cancels_notifications_test.dart}

## Verification on this checkout

- Flutter 3.44.6 / Dart 3.12.2 through FVM.
- `fvm dart run build_runner build --delete-conflicting-outputs`: passed.
- `fvm flutter gen-l10n`: passed; untranslated report is empty.
  Computed non-metadata key parity across all nine locale ARBs. The new RIR
  value has a translation in each. The feature diff has 94 added keys in total.
- `fvm flutter analyze --no-pub`: no issues.
- `fvm flutter test --no-pub --reporter expanded`: **2,287 passed, zero failed**.
  This includes nutrition, recipes/cooked yield, OCR parser, analytics,
  household serving, COSORI, training, profile wipe, and health-import tests.
  The historical zoned IPv6 failure did not reproduce in this run.
- New tests cover typed household payload boundaries, ownership and encrypted
  restart persistence, platform fallback/channel payload, superset ordering,
  workout reps/RIR/rest entry and invalid input, projection recovery and
  idempotent edit/delete/import, custom macro-ratio preservation, health
  tombstones, future-schema refusal and training-data wipe.
- Native offline CKRecord/CKShare validation test: passed. Both Swift files
  type-check against the iOS simulator SDK, Swift 5 language mode and iOS 15.5
  deployment target; the CKSyncEngine configuration seam is guarded by iOS 17
  availability.
- `git diff --check` and Xcode project/plist validation: passed.

The first Flutter iOS build could not find CocoaPods on PATH; the installed
1.16.2 command was found under ~/.gem/bin. Retrying reached Xcode but returned
an uninformative status 255. A direct unsigned Xcode build exposed Flutter's
multi-architecture unpack check. Retrying with ARCHS=arm64 and
ONLY_ACTIVE_ARCH=YES **succeeded**, including both bridge files and AppDelegate.
The output is
`build/ios-draft-validation/Build/Products/Debug-develop-iphonesimulator/Runner.app`.
This is an unsigned arm64 simulator build; it was not installed or launched.
The normal multi-architecture Flutter build command still needs toolchain
diagnosis; the successful single-architecture command was:

```sh
xcodebuild -workspace ios/Runner.xcworkspace -scheme develop \
  -configuration Debug-develop -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/ios-draft-validation \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

No production CloudKit provisioning was attempted. The remaining sharing work is
listed above; existing exercise names/enum labels also need a broader localization
pass beyond the translated UI strings inherited in this checkout.
