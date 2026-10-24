# Recipe link, text, and photo import

Open **+ → Recipes → + → Import or scan recipe** (also accessible from
**You → Recipes**). The existing QR import remains available separately.

- Paste an HTTPS recipe URL or recipe text. A website with multiple recipes
  offers a selection. Structured Recipe JSON-LD is preferred; recognized
  recipe-card markup is a limited fallback. Paywalls, login pages, JavaScript-only
  pages, and blocked websites may require pasted text or screenshots instead.
- Scan a cookbook page with the camera, or choose up to ten screenshots/photos.
  Additional scans append pages. Recognized text can be edited before review.
  Tap a thumbnail to compare the extracted text with the original image.
- Choose **Review recipe**. Check the name and servings, then confirm the food
  match and total gram weight for every ingredient. Missing food matches can be
  searched manually. Explicitly exclude ingredients that will not be used.
- Mass units (g/kg/mg/oz/lb), decimals and fractions are converted to grams.
  Cups, liquid measures, counts, package sizes and ranges require a checked
  gram weight. Raw/cooked qualifications are preserved in search queries.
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
