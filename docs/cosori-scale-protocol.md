# COSORI nutrition scale BLE protocol

This document describes the protocol implemented by OpenNutriTracker. It was
derived from PacketLogger captures and validated against a physical scale on
2026-09-05 and 2026-09-06. Production code implements weight capture and the
connection-scoped live food display. It does not send tare, unit, calibration,
reset, firmware, or persistent saved-food commands.

## Device identity

- **CONFIRMED:** advertised name `COSORI Nutrition Scale`.
- **CONFIRMED:** manufacturer company id `0x06d0`, with a nine-byte payload.
- **CONFIRMED:** payload byte 0 is `0x32`; bytes 1–6 are the reversed BLE
  address used by the application handshake.
- **CONFIRMED:** GATT manufacturer `lefu`, model `COSORI Nutrition Scale`,
  hardware `V1.1`, firmware `016.058.013` on the tested device.
- **UNKNOWN:** exact retail CNS/CK board model and compatibility with other
  firmware versions.

Discovery requires the name, manufacturer signature, and GATT identity. A
device address is never hard-coded. Apple platforms persist CoreBluetooth's
opaque device identifier rather than assuming a MAC address is available.

## GATT transport

All short UUIDs use the Bluetooth base UUID.

| Service | Characteristic | Use |
| --- | --- | --- |
| `180A` | `2A29`, `2A24` | Verify manufacturer and model |
| `180F` | `2A19` | Optional standard battery percentage |
| `FFF0` | `FFF1` | Scale-to-app notifications |
| `FFF0` | `FFF2` | App-to-scale writes without response |

**CONFIRMED:** live weight is not present in advertisements. The app must
connect, subscribe to `FFF1`, and complete the session handshake. Frames longer
than 20 bytes are written to `FFF2` in 20-byte GATT chunks.

## A5 envelope

| Offset | Size | Meaning |
| --- | ---: | --- |
| 0 | 1 | `A5` magic |
| 1 | 1 | Flags (`23` request, `13` response, `03` push) |
| 2 | 1 | Sequence byte |
| 3 | 2 | Little-endian body length; total is body + 6 |
| 5 | 1 | Additive complement checksum |
| 6 | 1 | Version, observed `01` |
| 7 | 2 | Little-endian opcode |
| 9 | 1 | Observed `00` |
| 10 | 1 | Channel (`00` plaintext handshake, `01` encrypted) |
| 11 | variable | Payload |

**CONFIRMED:** the sum of every complete frame byte modulo 256 is `FF`.
Notifications can split a frame (commonly 20 + 7 bytes), so they are
reassembled before validation.

## Minimal session handshake

1. Subscribe to `FFF1`.
2. Send plaintext opcode `4201`: Unix seconds LE32, timezone in signed
   half-hours, address length `06`, reversed address bytes, a small prime
   modulus LE16, base byte, and client public value LE16.
3. Validate the `4201` response (`00 06`, matching address, peer public value).
4. Derive the shared value with modular exponentiation. The 16-byte AES key is
   the first half of `SHA256(decimal ASCII shared + ',' + address bytes)`.
5. Generate a random 16-byte session IV. Send opcode `4202` on channel 1. Its
   AES-128-CBC/PKCS#7 plaintext is `06 | address | 10 | IV`, encrypted with a
   zero IV.
6. Decrypt the `4202` response with the new session IV and require
   `00 06 | address`.

**CONFIRMED:** after this two-message handshake the tested scale streams A187
readings without a VeSync account, cloud request, or proprietary SDK.

## A187 measurement plaintext

The encrypted A187 payload decrypts to seven bytes:

| Offset | Size | Meaning | Evidence |
| --- | ---: | --- | --- |
| 0 | 1 | `00` positive, `01` negative | CONFIRMED |
| 1 | 2 | Unsigned LE magnitude | CONFIRMED |
| 3 | 1 | Observed `00`; possible high byte | UNKNOWN; nonzero rejected |
| 4–5 | 2 | `02 00` g, `03 01` ml water, `04 01` fl oz | CONFIRMED |
| 6 | 1 | `00` changing, `01` settled | INFERRED strongly from transitions |

Grams and millilitres divide the magnitude by 10. Fluid ounces divide by 100.
Representative captures include `00 8c 00 00 02 00 01` = 14.0 g settled,
`00 26 07 00 02 00 01` = 183.0 g settled, and
`01 7c 01 00 04 01 01` = -3.8 fl oz settled.

OpenNutriTracker applies only positive, settled gram measurements to a meal.
Other units remain visible as feedback but never silently change food quantity.
Malformed, unknown-unit, bad-checksum, and invalid-padding packets fail closed.

## Live food and nutrition display

When a gram-based food detail screen is open, OpenNutriTracker uses the
selected food's per-100-g values to drive the scale's app-controlled display:

1. Send encrypted `444C` plaintext `01` with request flags `23`.
2. For each gram reading, scale the food's nutrients by
   `max(weight, 0) / 100` and round to tenths.
3. Send encrypted `4444` with push flags `03`. The plaintext contains a
   1–20-byte UTF-8 name followed by eleven unsigned 24-bit little-endian
   values in tenths: calories, protein, total fat, saturated fat, trans fat,
   carbohydrate, fiber, sugars, cholesterol, sodium, and iron.
4. Reassert `444C/01` after the first seven refreshes, matching the captured
   VeSync cadence. Send `444C/00` when leaving the meal workflow.

Missing nutrient fields are sent as zero. Names are truncated only at UTF-8
code-point boundaries. This mode is connection-scoped and does not overwrite
the scale's numbered saved-food slots.

**CONFIRMED:** on 2026-09-06 the development iOS build connected directly to
the physical COSORI scale, replaced its retained `05 Avocado` display with the
food selected in OpenNutriTracker, and refreshed the displayed nutrition as
weight changed. No VeSync account, vendor SDK, laptop relay, or cloud request
was used for the BLE interaction.

## Other events and unknowns

- **CONFIRMED:** opcode `A186` with decrypted byte `01` accompanies physical
  tare. It is recorded as session state but remote tare is not implemented.
- **UNKNOWN:** overload/zero flags, larger magnitude range, other units,
  remote controls, and firmware-family compatibility.
- **CONFIRMED:** `444C`/`4444` control the connection-scoped food display and
  are implemented; a command for replacing persistent `4443` slots remains
  unidentified.
