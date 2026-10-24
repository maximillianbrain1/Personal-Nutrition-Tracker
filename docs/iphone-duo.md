# Running the development app on iPhone Duo

Use Xcode 27.1 or later with the iOS 27.1 SDK. The project uses Xcode's
selected iPhoneOS SDK automatically; do not raise the minimum deployment
version to 27.1. The existing `develop` scheme uses the local development
team and `com.maximillianbrain.breakscale.develop` bundle identifier.

Check the selected installation first:

```sh
xcodebuild -version
xcode-select -p
```

If a newer Xcode is installed alongside the old one, open the newer Xcode,
then choose **Xcode → Settings → Locations → Command Line Tools** and select
it. Launch Xcode once to finish installing components and the iOS platform.

## Install on the phone

1. Connect the Duo to the Mac, unlock it, and accept the Trust prompts.
2. Enable Developer Mode in the phone's Settings → Privacy & Security if
   requested, then restart the phone and confirm Developer Mode.
3. In this app directory, run `fvm flutter pub get`.
4. Open `ios/Runner.xcworkspace` in Xcode. Select the **develop** scheme and
   the connected phone as the destination.
5. Under Runner → Signing & Capabilities, check the development team. If
   provisioning fails, sign in through Xcode → Settings → Accounts and let
   Xcode register the connected phone with automatic signing.
6. Run the app from Xcode, or install a release-mode development build:

```sh
fvm flutter devices
fvm flutter run --release --flavor develop -d 'DEVICE_ID'
```

Use the phone's identifier from the first command. A release-mode build can
launch without the debugger attached. A signing certificate and provisioning
profile covering that phone are still required; an unsigned `.app` cannot
be installed directly.

## Layout changes

- The main navigation switches between bottom tabs and a scrollable side
  rail at 720 logical pixels of available window width, preserving tab,
  input, and scroll state during resizing.
- All navigator routes respect asymmetric horizontal safe-area insets.
- Main content, meal details, and scale selection have bounded reading
  widths on expanded displays. Meal controls scroll when the viewport or
  keyboard leaves little vertical space.
- iOS scanners default to free rotation. The explicit orientation toggle
  remains available; Android retains its phone-sized portrait default.
- Meal route initialization happens once so later dependency changes do not
  replace a hydrated food or resend the original food profile to the scale.
- Food-unit buttons use their form's actual width instead of display width.
- CocoaPods targets use at least the app's existing iOS 15.5 minimum so
  Xcode 27 can build older dependencies. Higher dependency minimums are kept.

## Local build verification

On October 24, 2026, the normal `lib/main.dart` release build for the
`develop` flavor compiled successfully with Xcode 27.1 and the iOS 27.1 SDK.
The output is `build/ios/iphoneos/Runner.app`. This validation build is
unsigned; signing and provisioning for the connected phone are still needed
before installation. The 51 focused Flutter tests passed before this native
build, including layout resizing, retained meal inputs, and scale decoding.

The iOS 27.1 Duo simulator also ran the sample-data debug entry point.
Home and Diary were checked closed and fully open; navigation switched
between bottom tabs and the side rail, Diary stayed selected after folding,
and the reserved status area used the app background with readable icons.
The normal build target was restored to `lib/main.dart` afterward. The
sample-data entry point must not be installed on a real user's device.

This checkout currently has placeholder Supabase connection settings in
`.env`. No working replacement was found in the local project folders.
Supabase-backed food search needs the real project URL and client anon key,
followed by regeneration of `lib/core/utils/env.g.dart` as described in
`AGENTS.md`. This is separate from Duo layout and local scale support.

## Validation on Duo

Widget tests cover resizing, safe-area changes, state retention, and scanner
rotation preferences. They are not hardware confirmation. After building with
Xcode 27.1, test these on the Duo simulator and the physical phone:

- Complete onboarding closed, then open and close while entering data.
- Switch tabs, scroll a diary, and resize or use Split View.
- Search for a food and edit quantity with the keyboard visible in both
  display configurations and in landscape.
- Scan a barcode and check camera preview alignment after opening/closing.
- Wake the scale, close VeSync's scale page, allow Bluetooth, and select the
  scale in app settings. Open a food, weigh it, then open/close and rotate the
  Duo. Confirm readings and the scale's food display continue updating.
- Background/resume the app and exercise the existing reconnect control if
  Bluetooth disconnects.

These changes use Flutter's window sizing and safe-area support. They do not
add native hinge-angle or reserved-region APIs, a dual-display camera view,
multiple app windows, or background Bluetooth operation. Partially folded
poses and camera occlusion must be checked separately on the actual Duo;
advanced fold-aware positioning may require additional Flutter/iOS support.

Apple's SDK and test guidance:
https://developer.apple.com/iphone-duo/prepare/
