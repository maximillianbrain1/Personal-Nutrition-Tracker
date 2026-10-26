# Train Libre implementation milestones

Started 2026-10-25. Existing baseline: `0f5a1ce6`; clean checkout.
Health-dashboard chat finished its shared work before integrations began.

## 1. Tracking foundations — delivered
- [x] Encrypted, profile-scoped measurements and supplements; validated units
- [x] Quick entry, history/chart, edit/delete, diary integration
- [x] JSON backup/import, idempotency and profile isolation
- [x] Automated, simulator, normal iOS build and in-place iPhone delivery

## 2. Adaptive nutrition — delivered
- [x] Inspect Bayesian estimator, goal trajectory and weekly review reference
- [x] Complete-day intake checks, weight trend, uncertainty, formula fallback
- [x] Review/apply weekly recommendation; no exercise double-credit
- [x] Automated/simulator checks and normal iPhone update

## 3. iPhone integration — delivered in current build
- [x] App Group snapshot bridge and native widget extension
- [x] Calories/macros, hydration, steps, recovery and workouts
- [x] Persisted-session Live Activity, rest deadline and controls
- [x] Lifecycle/profile/staleness tests, signing/build and iPhone update

## 4. Capture and sharing — delivered; physical depth QA pending
- [x] Depth-assisted physical reference, editable meal review, fallback
- [x] Portable workout/routine sharing with cards, validated preview/import
- [ ] Malformed/duplicate coverage, regression/static/simulator/device checks

## Reference and licensing
Inspected actual source in `/tmp/break-scale-train-libre`: measurement/session
models, supplement logs and repositories, Bayesian estimator, depth scale
calculator. Existing GPL adaptation policy and notices will be retained for
adapted code. Further source comparisons and verification evidence are recorded
per milestone below. No synthetic data may be installed on a real profile.

### Adaptive source review
Read Train Libre's `bayesian_tdee_estimator.dart`, Bayesian
`observation_model.dart`, `rate_trajectory_controller.dart`, and
`weekly_goal_review_service.dart`. Useful patterns: formula prior, weight slope
combined with intake, noise/completeness penalties, abstaining with sparse data,
and capped weekly corrections. Breakscale will use independent rolling windows
rather than a recursive posterior so overlapping days are never counted as new
independent evidence. A complete-day confirmation must match current food data;
missing days will never be filled with zero.

### Native reference review
Inspected Train Libre's `build_home_widget_snapshot.dart`,
`build_workout_live_activity_content.dart`, and `ios/Runner/DepthScanPlugin.swift`.
The reference explicitly separates food logical-day rollover from calendar-day
steps, preserves an expired rest deadline instead of treating it as a pending
set, and uses one capture session for photograph and depth alignment. Those
constraints apply here too. Apple references checked:
[Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
and [scene depth](https://developer.apple.com/documentation/arkit/arframe/scenedepth).
Native implementation will publish dated snapshots, label stale values, and
keep timer deadlines absolute; no per-second background Flutter timer is needed.

### Milestone 1 verification so far
- Full regression suite: **2,400 passed**, including five preliminary adaptive
  estimator tests and four new tracking test cases (multiple assertions each).
- Static analysis: no issues found before the final localized unit-label change.
- Production tracking UI passed on iPhone 15 Pro Max and iPhone SE (3rd gen),
  iOS 18.6. Five screenshots per device: empty, populated, 200% text,
  supplements, and empty second profile. Temporary encrypted synthetic stores;
  the harness refuses physical devices using native device information.
- Visual review caught overlapping chart axis labels with enlarged fonts. Axis
  labels were removed; the adjacent chronological entries carry exact values,
  units and timestamps. Narrow simulator screenshot verified the correction.
- Native builds and Flutter commands must run serially: concurrent plugin
  regeneration caused missing local Swift packages. `flutter pub get` restored
  the generated dependencies. This was a tooling failure, not a device test.
- Signed normal release build passed (`lib/main.dart`, develop flavor,
  team NGT8AG89TW), 100.0 MB. Installed in place on Max's connected iPhone
  `TEST_DEVICE_A`, existing bundle identifier, no uninstall/reset.
- Launch verification is pending: devicectl returned iOS `Locked` on launch.
  The user was asked to unlock the device; milestone 2 proceeds independently.

### Milestone 2 implementation
Uses a formula-centered normal prior with an independent 14-calendar-day window,
least-squares weight slope and conservative observation/model noise. Requires
all 14 intake days explicitly confirmed against current food IDs, amounts and
calorie data, and at least seven valid weights spanning ten days. This is a
rough energy-balance estimate, not measured metabolism or a clinical interval.
Sudden/noisy or implausible data causes abstention. Weekly Apply validates the
same evidence and goal again; accepted targets expire after 14 days and edits
to goal settings invalidate them. Active targets exclude exercise credits.
The existing formula and its macro calculations remain the default/fallback.
No recursive posterior is fed overlapping observations repeatedly.

### Milestone 2 verification so far
- Full regression: **2,406 passed**. Additional tests cover stale food evidence,
  accepted-target expiry/goal changes, metadata isolation, macro consistency,
  exercise bypass, and fixed targets on workout completion/edit/deletion.
- Production UI simulator scenario passed on iPhone SE (3rd gen), iOS 18.6:
  insufficient data, review, applied target, 200% text, formula choice and
  profile switch. Screenshots in `build/adaptive-qa/`.
- Generic diary activity deltas and training's direct durable projection both
  respect accepted fixed targets. Past accepted day targets are retained in
  an encrypted ledger; current goals are validated against current settings.
- Normal signed iOS release build is running; live iPhone launch remains
  dependent on unlocking Max's phone.

### Physical iPhone delivery — milestones 1 and 2
After the user unlocked the phone, milestone 1 launched successfully. Then the
normal signed milestone 2 build (100.0 MB) was installed in place and launched
successfully on Max's iPhone. Both used `lib/main.dart`, existing bundle ID and
team. No uninstall, reset, or synthetic/demo entry point was used. This proves
installation/launch, not a manual live-device walkthrough of every screen.
Milestone 2 final static analysis: no issues. Full suite: 2,406 passed.

### Native surfaces implementation notes
App Group: `group.com.maximillianbrain.breakscale`. Shared summaries are an
explicit per-profile choice under Profile → Widgets & Live Activities. That
screen discloses the platform extension cache sits outside encrypted Hive.
The five widget kinds use the existing food/water logical day, calendar-day
steps, training-load recovery model, and saved completed workout summaries.
Rest commands carry an opaque profile hash, session ID and expected deadline.
Applying a command after relaunch requires the saved deadline to match; after
a successful save, replaying the same command fails that precondition. Commands
are acknowledged only after saving. Profile changes clear the shared cache and
end outgoing activities before publishing the new profile. Ordinary tracking
remains available when platform widgets or capabilities are unavailable.
- Real native simulator checks now pass for summary publication and the actual
  `LiveActivityIntent` rest adjustment. The platform bridge uses millisecond
  timestamps; test comparisons allow 1 ms instead of truncating a Dart
  microsecond timestamp to whole seconds.
- Kept the simulator app installed, terminated it with `simctl`, then relaunched
  the integration entry point. The encrypted saved session and native Live
  Activity recovered the same absolute rest deadline. A separate native
  XCUITest verified the ActivityConfiguration in Notification Center (same view
  as the Lock Screen) and found its Skip control. UI images are retained in
  `build/native-ui-qa/`; further visual checks are ongoing.

### Milestone 3 verification and signing
- Full regression: **2,411 passed**; final static analysis: **no issues**.
- Actual simulator ActivityKit intent tests passed for +30, process termination
  and relaunch, profile A→B→A, Skip, and opt-out. Skip clears the saved rest
  deadline; opt-out removes the shared snapshot and ends activities.
- Native XCUITest passed for Notification Center activity rendering and controls.
  Actual WidgetKit gallery and Home Screen screenshots show 400/2400 kcal and
  20/40/20 g macros correctly. SpringBoard does not expose the Home widget's
  remote text through its accessibility tree on this simulator; the initial
  Home assertion therefore failed despite a correct screenshot. The test now
  retains the screen for visual inspection instead of asserting absent AX data.
- The first two physical builds stopped at provisioning: cached app profile
  lacked App Groups, widget profile was missing, and CLI reported No Accounts.
  The user confirmed their account. Opening Signing & Capabilities and refreshing
  profiles in Xcode produced app and widget profiles for team NGT8AG89TW with
  `group.com.maximillianbrain.breakscale`. No purchase or account change made.
  Signed-device delivery remains pending a successful normal build.

### Capture and sharing implementation
- ARKit sceneDepth and the RGB frame come from the same ARFrame. High-confidence
  centre depth must be 15–120 cm with at least 50% valid samples. Intrinsics
  establish a camera-plane size reference. A centred, editable rectangle sets
  width/length; height, density and shape remain explicitly reviewed inputs.
  The model is approximate geometry × density, not measured food nutrition.
- Depth capture stays in memory on the device. Unsupported hardware, denied
  permission, failed capture, unreliable depth, cancellation or backgrounding
  leave manual dimensions available. The selected resolved solid food row can
  receive reviewed grams; the existing meal batch still requires Save all.
  No depth data is passed to the AI provider or saved in exports.
- Portable JSON/link/code contains only the selected routine definition,
  optional target loads, and explicitly selected workout set results. Local
  IDs, dates, notes, Health IDs, diary records and paths are omitted. Attribution
  attached to exercise definitions is preserved. Preview precedes import.
- Import creates a reusable routine; it never imports sender activity history
  or calorie credits. Stable content identity plus equivalent-definition checks
  preserve edits and prevent repeat imports. Another copy is explicit. Plain
  household routine codes remain accepted; extended target loads use the
  portable envelope because older household schemas cannot represent them.
- Incoming UTF-8 JSON is bounded to 256 KiB, nesting to 16, and links are
  strictly validated. Results/targets must align with the validated definition;
  finite numeric ranges and unknown-field checks apply before saving.
- Seven new pure/storage cases and a full-backup/household-code interoperability
  case passed (14 tests together with training repository regressions).
- First capture/sharing simulator attempt had a harness localization getter
  compile error. Flutter drive then ran a previously installed native test.
  That output is **not** capture/sharing evidence. The harness was corrected;
  subsequent build logs must show the intended scenario name before acceptance.

### Current-build delivery requested
The user directed prioritizing the current normal build and iPhone installation
and said not to spend further time on smaller iPhones. Further layout runs and
broad final regression were deferred accordingly. Before this direction, the
correct capture/sharing simulator scenario **passed**: local manual fallback,
reviewed approximate grams, preview/import, duplicate handling, native PNG
card rendering, and 200% text. Actual exported PNG was inspected. Native depth
capture compiled but has not been exercised against a physical food scene.
Milestones 3 and 4 will ship together in the requested current build, rather
than claiming two separate physical deliveries. Existing phone data is retained.

### Current physical delivery completed
Normal signed release **2.2.0 (64)**, **100.9 MB**, built successfully from
`lib/main.dart` with the develop flavor and team NGT8AG89TW. Installed in place
on Max’s physical iPhone `TEST_DEVICE_A` using the existing bundle
`com.maximillianbrain.breakscale.develop`. `devicectl` confirmed successful app
launch. No uninstall/reset or synthetic entry point was used. This delivers the
current widget/Live Activity and capture/sharing code together as requested.
Physical scene-depth accuracy and a live-device walkthrough remain unverified;
this delivery confirms normal signing, install and launch. Final full-suite
rerun was deferred at the user’s direction to install the current version now.

The same normal release 2.2.0 (64) was subsequently installed in place and
launched successfully on the connected physical iPhone Duo Diana
`TEST_DEVICE_B`, at the user’s request.
Pre-commit static analysis of the complete current source: no issues found.


### Follow-up verification — 2026-10-26
Resumed the deferred final verification, without additional small-device
simulator runs. The first full run found one test-harness failure: a newly
added layout test attempted to find a control before its lazy list had built
it. The harness now enables/disposes semantics and scrolls the intended
vertical list to the control. No layout/product change was needed.

Two additional regression tests reproduced cross-profile async races:
- A training mutation queued behind another repository operation could pick up
  the new active profile when its turn began. Mutations now capture the
  initiating profile before waiting for the lock and check it before loading
  or writing. Queued work from an outgoing profile is rejected.
- Adaptive “use formula” could read outgoing state, await configuration, then
  write that metadata into a different active profile. It now checks the same
  profile and open tracking box after the await; neither profile is changed
  if a switch occurred.

Both tests failed against the original implementation and passed after the
fixes. Final complete regression: **2,422 passed**. Localization key parity and
JSON duplicate-key checks passed across all nine locales. Version 2.2.0 (65)
is prepared for a normal release build. Actual physical scene-depth accuracy
still requires a user-positioned scene; the user has been asked to report
whether Capture returns the photo and editable dimensions.

Final static analysis: **no issues found**. Normal signed release **2.2.0 (65)**
built successfully from `lib/main.dart` (100.9 MB); both app and widget bundle
versions are 65. The attempted in-place install on iPhone Duo Diana failed
before installation because CoreDevice could not establish its connection
(connection reset by peer). The user was asked to reconnect/unlock the device.
Build 64 remains the last confirmed installed version; build 65 is ready.
