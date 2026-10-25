# Apple Intelligence assistance

Enable **You → Settings → Apple Intelligence → Use on-device assistance**.
Requires an eligible iPhone, iOS 26+, Apple Intelligence enabled in system
settings, and the system model downloaded. Settings reports availability and
has a refresh action. The switch defaults off and does not change or remove
existing external-provider credentials.

## Implemented flows

- **Whole-meal text entry:** uses the existing meal interpreter, validation,
  food resolver and review flow. Stated quantities and household-measure names
  are retained; nutrient values cannot be returned by the meal interface.
  Unmatched household measures require review rather than substituting an
  unrelated default serving.
- **Recipe text and cookbook OCR:** interpretation extracts exact ingredient
  substrings. Deterministically identified ingredients omitted by the model
  are retained. Original text remains visible during review and is saved in
  the recipe description. Existing website extraction is retained, with the
  same assisted food-matching stage after extraction.
- **Recipe import UI:** paste, URL and scan inputs use the ordinary Review
  recipe action. Apple Intelligence is selected automatically from the current
  Settings preference at request time. There is no dedicated AI button or AI
  input screen in the import flow. The native recipe-generation task remains
  available internally, but import does not expose a generation shortcut.
- **Recipe matching:** every ingredient is processed in batches of four. The
  model first prepares a short food-search query, preserving ingredient identity
  and cooking state while removing chopping instructions and size grades. It
  then selects from up to five actual food candidates and their supplied portion
  records. Invalid and duplicate indices are ignored. Model selection is recorded
  separately from the lexical search score. No confidence number or gram weight
  is generated. Documented weights are calculated in Flutter and shown with their
  portion basis. Continue carries prepared suggestions into the existing editor
  without opening every ingredient; nothing is saved until the editor's Save.
  Missing portion records now fall back to food-specific kitchen estimates.
  Handfuls, bunches, sprigs, pinches, dashes, drizzles, cups and spoons can be
  filled automatically. The editable defaults include 10 g per handful of fresh
  parsley, 240 g per cup of wine, and 13.5 g per tablespoon of olive oil.
  These are approximate product defaults, not measured or universal values.
  Volume conventions follow [FDA household measures](https://www.fda.gov/regulatory-information/search-fda-guidance-documents/guidance-industry-guidelines-determining-metric-equivalents-household-measures):
  cup 240 ml, tablespoon 15 ml, teaspoon 5 ml. Food-specific densities convert
  volume to mass; unknown liquids are not assigned water density.
  Per-100-ml nutrition records are normalized to per 100 g using the same density
  before recipe calculations. Model category hints select from a bounded catalog.
  ≈ and an Estimated weight label remain visible in import and saved ingredients.
  Provenance survives Hive, JSON backup, QR payloads, and household templates.
  Editing a weight clears its estimate flag and retains the source measure;
  saved corrections are reused for the same food and measure in later imports.
  Substitutions, unknown food/measure combinations and amounts such as “to taste”
  still require a decision. Original lines remain visible. Lemon juice
  and zest counts are parsed without substituting whole-lemon weight.
- **Ingredient scale capture:** the existing ingredient quantity sheet can use
  its builder's connected scale. Each ingredient requires a fresh observed zero
  after opening the sheet, then a positive stable gram reading no more than
  five seconds old. Capture is explicit. Disconnects reset the zero requirement.
  Volume-based food records retain manual entry; no density is invented.
- **Amount changes:** the meal quantity screen accepts descriptions such as
  “halve this” or “change to 150 grams.” Flutter validates the operation and
  performs multiplication. The change updates the review form, with undo;
  the ordinary Add action still controls diary writes.
- **Nutrition labels:** existing OCR and numeric parsing remain primary. If no
  nutrition is recognized, the model can isolate exact source snippets for
  another deterministic parsing attempt. Unsupported or invented snippets are
  rejected. Per-100-g and per-serving columns retain their separate bases.
- **Workouts:** Routines → Describe a workout extracts sets, reps and explicitly
  stated loads. Each exercise is selected from the existing catalog, then the
  routine editor reviews the prescription. Incompatible or unspecified load
  conventions leave the load unset and preserve it in notes. No completed
  session or diary activity is generated. Sets/reps and explicit load units
  are required; unsupported descriptions stay editable on the input screen.
- **Dictation:** use the keyboard's microphone in text inputs. No new audio
  recording, storage, or speech-permission flow is introduced.

## Runtime and privacy

`AppleIntelligenceBridge.swift` uses Foundation Models guided generation with
separate task schemas. Flutter communicates over `breakscale/apple-intelligence`.
Prewarming retains an unused session; every generation consumes a fresh session
without earlier conversations. No model adapter, cloud model, or external API
key is used by this bridge. Photo plate recognition is not enabled.

Requests are limited to 14,000 input characters and 45 seconds. Disposing an
assisted input screen cancels its request; late cancelled results are rejected.
Model failures preserve standard meal entry or the editable recipe source.
On-device preference never falls through to an external text provider. Existing
photo-provider flows still require their existing external-provider setup and
confirmation. Food searches and website imports can continue using the network.
Source and generated content are not logged by the new service.

No new Hive type is required. Optional ingredient fields 5 and 6 retain the
estimate basis and original quantity line; legacy records read them as null. Existing recipes and external
provider configuration remain readable. The legacy general-purpose calculator's
volume-to-mass approximation is not used to derive assisted-import gram weights;
changing legacy manual-recipe semantics is outside this integration.

## Validation and remaining product work

Automated checks cover the native bridge compilation, application simulator
build, existing app tests, local-only fallback, cancellation, source grounding,
recipe generation marking, label column bases, workout validation, amount-edit
bounds, and scale measurement boundaries.

Actual model accuracy, latency, refusal behavior and supported-language quality
still require an eligible physical iPhone. Simulator builds and mocked model
responses do not establish those properties. Before shipping, exercise messy
cookbook scans, tablespoon/count quantities, raw/cooked alternatives, multi-column
labels and dumbbell/barbell descriptions on the device.

The optional later features from the design plan—automatic recipe adjustment to
macro targets, conversational copying of historical diary meals, direct voice
sessions, and hands-free ingredient identification—are not exposed by this
implementation. Recipe generation does not promise a requested nutrition target;
review the calculated result after matching ingredients.
