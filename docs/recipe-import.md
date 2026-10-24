# Recipe link, text, and photo import

Open **+ → Recipes → + → Import or scan recipe** (also accessible from
**You → Recipes**). The existing QR import remains available separately.

- Paste an HTTPS recipe URL or recipe text. A website with multiple recipes
  offers a selection. Structured Recipe JSON-LD is preferred; recognized
  recipe-card markup and explicit editorial ingredient/instruction lists are
  limited fallbacks. Paywalls, login pages, JavaScript-only
  pages, and blocked websites may require pasted text or screenshots instead.
- Scan a cookbook page with the camera, or choose up to ten screenshots/photos.
  Additional scans append pages. Recognized text can be edited before review.
  Tap a thumbnail to compare the extracted text with the original image.
- Choose **Review recipe**. Check the name and servings, then confirm the food
  match and quantity for every ingredient. You can also continue before every
  ingredient is complete and save the recipe as a draft. Missing food matches can be
  searched manually. Explicitly exclude ingredients that will not be used.
- Mass units (g/kg/mg/oz/lb), decimals and fractions are converted to grams.
  Tablespoons, teaspoons, cups and counts use the selected food's measured
  portions or a product label carrying an explicit gram equivalent. The
  quantity stays editable in that measure, with the resulting grams and its
  conversion basis shown. Different size variants require a choice; absent
  data, package sizes and ranges still require a checked gram weight.
  Raw/cooked qualifications are preserved in search queries.
- A line such as “3 chipotle chiles in adobo sauce plus 1.5 tbsp adobo sauce”
  becomes two ingredients. A connector splits a line only when followed by
  another quantity, so “salt and pepper” stays intact. This applies to text,
  scanned text, and structured website recipes.
- Changing the food match recalculates its portion conversion. A weight for
  one product is never carried into another product as an automatic density.
  Recipes continue storing normalized gram quantities for the existing
  nutrition calculator; no database migration is needed.
- Continue to the existing recipe editor to adjust the ingredients,
  instructions, tags or cooked batch weight. Save creates a reusable recipe.
  No food intake is logged during import.

Nutrition uses confirmed food-database snapshots and the existing recipe
calculator. Nutrition claims embedded in webpages are not imported. Source URLs
and instructions are preserved in the recipe description.

Photo recognition uses the existing native on-device Latin-script OCR service.
Photos are not sent to an AI provider. Camera captures are deleted when the
import flow closes; gallery originals are kept. Food searches contact configured
food databases, and website imports contact the supplied website. Failed
extractions keep the input editable. A website request is limited to 25 seconds,
five redirects and 4 MiB, with HTTPS required at every redirect.

This feature adds recipe import and scanning. Weekly planning, recipe discovery,
llmn optimization, and synchronization between phones are separate work.

## Saving unfinished imports

Missing weights or food matches do not prevent saving. An unfinished ingredient
retains its original recipe line and quantity in the encrypted recipe store and
JSON backups. The recipe list marks it as a draft. Open the recipe editor and tap
an unfinished ingredient to confirm its food and weight, or deliberately remove
an ingredient you will not use.

Drafts show a completion notice instead of calorie or macro totals. They remain
out of meal-logging searches, and diary logging, household serving and QR sharing
are unavailable until all ingredients are complete. Completing the last ingredient
restores nutrition calculation and normal serving actions. No weights are guessed
and unfinished ingredients are never silently discarded.

Published gram equivalents in an ingredient line are used directly, without
assuming a density for cups or tablespoons. Prices and preparation notes are
kept in the original line but removed from food-search text. See
[the live recipe QA report](recipe-import-live-qa.md) for tested websites,
verification scope and remaining food-matching limitations.
