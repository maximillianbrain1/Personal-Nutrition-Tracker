# Household recipe and routine sharing

## Apple “Access Unavailable”

This message is an Apple developer-account access restriction. A free Xcode
Personal Team and an Apple Development signing certificate do not establish
Developer Program membership or CloudKit resource access.

For an individual building their own app:
1. Sign in to the [Apple developer account](https://developer.apple.com/account/)
   with the account used for enrollment.
2. If that account is not enrolled, use
   [Apple Developer Program enrollment](https://developer.apple.com/programs/enroll/).
   Apple's published fee is US$99/year, with regional pricing where available.
   Enrollment and payment must be completed by the account owner.
3. If already enrolled, check the selected team, membership status, and current
   agreements. An organization’s Account Holder/Admin may need to grant resource
   access. An App Store Connect-only invitation is not necessarily developer-team
   membership. If the membership confirmation email has not arrived within
   24 hours of payment, Apple's enrollment guide directs you to Developer Support.

Sources checked October 24, 2026:
[Enrollment](https://developer.apple.com/help/account/membership/program-enrollment/),
[Access troubleshooting](https://developer.apple.com/help/account/access/resolving-access-issues),
[Account overview](https://developer.apple.com/help/account/basics/about-your-developer-account/).

The recipient of a CloudKit household invitation uses their own iCloud account;
they do not need to purchase a Developer Program membership to accept a share.

## Available now without CloudKit

Open **Settings → Household → Household template library**.

1. Choose **Recipes** or **Routines**.
2. Select a complete saved definition and review the content.
3. Choose **Add to household library**. This saves an independent snapshot in the
   existing encrypted household draft store on this device.
4. Open the saved template and choose **Copy sharing code**.
5. Transfer that code yourself to your spouse using your preferred channel.
6. On the other phone, open the same library, choose **Import sharing code**,
   paste the code, review it, then add it.
7. Choose **Use a local copy** to save the definition into Recipes or into the
   active profile's routine library. It creates fresh local IDs and does not
   write a diary entry or start a workout.

No messages are sent and nothing is uploaded automatically. The app clearly
labels this library as local while CloudKit is unavailable. Manual transfer
creates independent copies; edits and removals do not propagate between phones.
Both phones need a build containing this feature. Changing an original recipe
or routine does not silently change a previously selected sharing snapshot.

## Exactly what is shared

Recipe snapshots include the title, ingredient names/brands, ingredient amounts
and units, gram conversions, explicitly listed food nutrients, batch weight and
optional serving count. All supported food micronutrients are retained.
The recipient recomputes recipe nutrition using the existing recipe calculation
and save pipeline, retaining the cooked-batch denominator. Recipes with pending
ingredients or an invalidated cooked yield are refused until confirmed.

Routine snapshots include the title, exercise names/equipment, measurement/load
conventions, generic muscle contributions, normalized superset groups, set types,
target repetition ranges and rest durations. Completed sets in the source do not
become completed sets in the copy. Actual weights/reps, prescribed load, RPE,
RIR, completion dates, progression increments and personal notes are excluded.

Both types exclude original local IDs, profile/member IDs, photos and local paths,
source URLs, descriptions/notes, source timestamps, diary records and HealthKit
records. Recipe preparation instructions stored in the description are therefore
not transferred in this version. Existing local recipes and routines retain them.

The manually copied code uses the exact same typed, versioned template schema
prepared for CloudKit. Every nested object rejects extra fields. Reimporting an
identical template ID is a no-op; a divergent same-ID template is rejected rather
than replacing an existing definition. “Use a local copy” intentionally creates
a new copy each time it is chosen.

## CloudKit status

The household draft contract is now schema version 2. Existing version 1
equipment-only drafts migrate additively with empty template lists while keeping
their household ID, local owner token and equipment.

Swift prepares one HouseholdEquipment root record plus separate
HouseholdRecipeTemplate / HouseholdRoutineTemplate records inside the same
dedicated custom zone. CKShare remains zone-wide with public permission disabled.
The native boundary independently validates all nested fields, types, limits,
UUIDs and allowed kinds before constructing any record. There is a 256 KiB
per-template bound, 512 KiB household payload bound and 100-template limit.

This remains an **offline CloudKit preview**, with no CKContainer account access,
record saves, live CKSyncEngine delegate, invitation sending or share acceptance.
Enabling developer-account access alone will not make syncing operational.

After developer access is resolved, the remaining work is:
- Provision a dedicated CloudKit container and matching development entitlements.
- Implement private/shared engines with durable state, inbound validation,
  account isolation, conflict/deletion handling and revoked-share cleanup.
- Add create/invite/accept/leave/revoke UI and two-account device tests.
- Review actual outbound records and obtain approval before the first upload
  or invitation. Family membership alone grants no share access.

## Files changed in this follow-up

- New template projection/validation/conversion:
  lib/features/household_sharing/domain/household_template.dart
- Extended draft schema and encrypted library operations:
  lib/features/household_sharing/domain/household_draft.dart
  lib/features/household_sharing/data/household_draft_store.dart
- New library UI:
  lib/features/household_sharing/presentation/household_library_screen.dart
- New entry from household settings:
  lib/features/household/presentation/household_settings_screen.dart
- Extended Swift allowlist and record preparation:
  ios/Runner/HouseholdCloudKitDraft.swift
- Ten translated UI strings in all nine lib/l10n/intl_*.arb files.
- Added/extended tests:
  test/fixture/household_template_fixtures.dart
  test/fixture/household_templates.json
  test/unit_test/household_template_test.dart
  test/unit_test/household_cloudkit_draft_test.dart
  test/widget_test/household_library_screen_test.dart
  tools/tests/household_cloudkit_draft_test.swift
- This setup guide and a link from docs/breakscale-training-cloudkit.md.

The existing dirty feature branch and inherited training/nutrition changes were
preserved. No dependency or entitlement changes, account enrollment, container
provisioning, remote data upload, invitation, installation, merge or deployment
was performed in this follow-up.

## Verification

- Focused template, encrypted store, platform bridge and UI tests: 15 passed.
- Entire Flutter test suite: **2,298 passed, zero failed**.
- Flutter analysis: no issues.
- Native offline Swift test: passed, including both record types, shared fixture
  compatibility, private permission and nested private-field rejection.
- Both Swift files type-check against the iOS simulator SDK with Swift 5 and
  the existing iOS 15.5 deployment target. CKSyncEngine stays availability-guarded.
- Unsigned arm64 iOS develop simulator build: succeeded, using the same explicit
  ARCHS=arm64 / ONLY_ACTIVE_ARCH=YES Xcode command recorded in the original audit.
- Non-metadata locale key parity and ten new translations across all nine locale
  files: passed; generated untranslated report empty.
- git diff --check: passed.

The new build was not installed on either physical iPhone. Live CloudKit sync,
share acceptance/revocation and account-switch behavior remain unimplemented and
untested against Apple accounts; no live-sharing success is claimed.
