# Wearable health

Home and each selected Diary day have a Wearable health card. Tap a metric for
its analysis, or open the dashboard from Settings → Apple Health / Health
Connect → Wearable health. The feature reads the phone's health store, with a
separate opt-in for the active profile. It never enables itself.

## Dashboard and analysis

- Steps: daily totals, hourly distribution, 1/7/31-day charts, history, a date
  picker, source selection, and a daily goal (presets or a custom 100–100,000).
- Sleep: main-night duration, stages, colored and textual timelines, awake
  periods, efficiency, nap duration, five-domain Sleep Health Score and its
  completeness, period score trends, circular bedtime/wake regularity, and
  sleep pulse with a 30-night baseline (at least ten valid nights).
- Pulse: time-weighted average, minimum/maximum, platform resting heart rate,
  sample count, observed coverage, sample chart and history. An observation
  contributes no more than five minutes on either side; gaps do not imply
  continuous monitoring.
- Weight: daily readings and trends in the selected kg/lb/st unit, linked to
  Profile → Weight history. Health weights are a view over the encrypted
  health cache. A same-day manual measurement takes priority; it is never
  overwritten. Deleting a health reading locally hides it on later imports.
  Clearing the health cache removes the health overlay without deleting any
  manual entries.

Source selection applies to health dashboard/analysis views for the profile.
Automatic daily steps use the health store's aggregate. Hourly and explicitly
selected-source steps allocate raw intervals and resolve overlaps by the
largest rate, rather than adding phone and watch writers. Consequently the
hourly distribution can differ from the platform's prioritized daily total.
Sleep chooses one source and resolves specific stages over generic asleep
intervals; awake takes priority. A gap longer than 90 minutes separates sessions;
the longest sleep session is scored and the others count as naps.

Health days use **local midnight**, independently of the food diary's custom
day-start setting. Sleep nights run from noon on the previous day until noon
on the selected date. Absolute record timestamps preserve elapsed time across
UTC offsets and daylight-saving changes. Calendar labels and units follow the
app's localization/settings. Missing or inaccessible readings show a dash.

These cards never add calorie credits. Existing workout import continues to
create ordinary activities in Home and Diary and credit the configured share
of workout energy. Exports written by this app are excluded from workout
re-import across profiles, avoiding another calorie credit.

## Wearables

Apple Watch data arrives through Apple Health. Garmin data is available only
if Garmin Connect shares the relevant category into Apple Health or Health
Connect and the user grants this app access. Availability depends on the
platform and the writer:

- [Garmin and Apple Health](https://support.garmin.com/en-US/?faq=lK5FPB9iPF5PXFkIpFlFPA)
- [Garmin and Health Connect](https://support.garmin.com/en-GB/?faq=JToBEy0jfe6pIygark2Ui5)

There is no watch companion app, direct Garmin login, or direct Garmin API.

## Storage, refresh and deletion

Consent, source/goal settings, raw analysis records, derived snapshots, hidden
weight keys, export preferences and export ledger live in the AES-encrypted,
per-profile WellnessBox. This feature performs no network upload. Wellness
records remain outside the existing diary zip export.

Launch/resume refresh is debounced for 15 minutes, except across local midnight
or a UTC-offset change. The last 31 calendar days are replaced on each refresh,
including empty results, to pick up late uploads, edits, revocation and deletion
without adding totals twice. Older accumulated snapshots remain available.
Choosing an older period and pressing Import now explicitly refreshes its
selected window, up to 31 days. Health Connect may restrict historical access;
unavailable history remains missing.

A failed read retains the previous complete snapshot. Android categories are
queried independently after permission checks. iOS does not disclose read
authorization: denied/revoked categories can be indistinguishable from no data.
The dashboard displays unavailable categories when the platform reports them.
Disabling reading preserves cached history. Clear summaries disables reading
and removes health snapshots/hidden weight keys, preserving the independent
export settings and ledger. Full profile deletion removes its local WellnessBox.
Pending reads are invalidated on opt-out, clear or profile change. Observers
refresh Home, Diary, dashboard and weight history; old profile results cannot
populate the new profile's screen.

## Optional health export

Each profile can separately opt into writing **weight**, **water**, **nutrition**
and **manual workout summaries**. Each category starts off. Enabling one shows
a disclosure and requests write permission for that category. Reading consent
does not grant export consent. Export now is available in health settings;
launch/resume also reconciles enabled exports.

Nutrition writes available energy, protein, carbohydrate, fat, fiber, sugar and
sodium. Unknown nutrients are omitted, never inferred as zero. Hydration uses
liters, weight kilograms, nutrients grams, and energy kcal. Workouts use the
logged duration/energy, with strength/cycling/running/dance types where known;
other activities retain a generic type. Imported readings/workouts never echo
back to the health store. Only local manually logged data is eligible.

Native writers use HealthKit sync identifiers/versions and Health Connect
client record IDs/versions, scoped by profile and domain. An encrypted ledger
skips unchanged records; edits replace the same identity. Deleting local records
reconciles only known app-owned identities on the next enabled export. Stable
native identities also make retries safe after a process exit between a native
write and ledger persistence. Failed writes do not advance the ledger. Switching
profiles or changing export consent stops subsequent records; a native request
already submitted can finish for the originating profile.

Turning export off, clearing local data, or deleting a profile leaves existing
exports in the phone's health store. Remove those through Apple Health/Health
Connect. No remote deletion is silently performed by a local data clear. Other
apps may read exported data according to their own permissions.

See [source comparison and validation](wearable-health-parity.md) for upstream
paths, deliberate differences and test evidence.
