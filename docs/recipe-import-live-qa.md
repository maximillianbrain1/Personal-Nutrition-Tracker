# Live recipe import QA — October 24, 2026

Six public recipe pages were selected from web search to cover fractions,
counts, tablespoons, package sizes, prices, explicit gram equivalents, and
editorial HTML without structured recipe data.

| Publisher / recipe | Source ingredient rows | Imported ingredients | Link extraction | Native save / reopen |
| --- | ---: | ---: | --- | --- |
| [My Forking Life — Chipotle Chicken](https://www.myforkinglife.com/chipotle-chicken/) | 10 | 11 | Passed | Passed |
| [Budget Bytes — Black Bean Soup](https://www.budgetbytes.com/smoky-black-bean-soup/) | 10 | 10 | Passed | Passed |
| [King Arthur Baking — Banana Bread](https://www.kingarthurbaking.com/recipes/banana-bread-recipe) | 14 | 14 | Passed | Passed |
| [Good Food — Chickpea curry](https://www.bbcgoodfood.com/recipes/kadala-curry) | 15 | 15 | Passed | Passed |
| [CSPI — Simple Lentil Soup](https://www.cspi.org/recipe/simple-lentil-soup) | 10 | 10 | Passed after fix | Passed |
| [Fancy Apron — Chipotle Chicken](https://fancyaproncooking.com/6987/copycat-chipotle-chicken-recipe-for-a-busy-weeknight/) | 13 | 13 | Passed | Not run; link extraction only |

The My Forking Life page has a combined sauce-and-pepper row. Splitting that
row accounts for 11 imported ingredients from 10 published rows. Source
JSON-LD was independently inspected for the five publishers that provide it;
the CSPI ingredient list was inspected in its editorial HTML. No source
ingredient was deliberately omitted during the native tests.

## Native test procedure

The iPhone simulator used the production service locator, live website
requests, actual configured food lookups, the existing recipe editor, and
real encrypted Hive storage. A separate temporary QA profile isolated test
recipes from existing data and was removed after the run. Food lookup and
storage were not mocked.

For each of the five native cases, the test pasted the URL in the import
screen, waited for review, kept every ingredient unconfirmed, saved the draft,
switched away and back to reopen its boxes, and reopened and saved the recipe
again. Assertions checked every original ingredient line, the source link,
draft status, and unknown nutrition. Screenshots of the reopened editors were
captured; a reopened banana-bread editor and live review screens were visually
inspected. The five native cases passed after the fixes.

This checks the previously reported inability to save with missing weights.
It does not certify nutrition totals or the identity of every food suggestion.

## Issues found and fixed

- CSPI's ordinary Ingredients and Instructions lists were not recognized.
  The reader now supports explicit article/main sections without importing
  navigation or nutrition-panel lists.
- Published parenthetical gram equivalents were not used. They now supply
  the ingredient's weight and are removed from its food-search phrase.
  Ambiguous package sizes and ranges still require review.
- Prices and preparation notes polluted searches. Search phrases now omit
  costs and non-food notes while retaining original text for review and
  preserving relevant food-state qualifiers. Package-size prefixes are
  removed from search text without treating package counts as food weights.
- Counted measures after a food name, such as garlic cloves, now retain their
  measure type when a compatible portion record is available.

## Remaining limitations

Food suggestions still require human review. During the live run, a garlic
ingredient received a garlic-baguette suggestion, and a powder alternative
received a paste suggestion. Finding a product with calorie data is not proof
that it is the correct ingredient. No suggestions were confirmed and no test
recipe was logged as eaten.

This workspace's reference-food backend was not configured with a usable
absolute URL. Usable matches in the test came from Open Food Facts, which is
primarily a product database; broad fresh-food coverage was not verified.
Credentials were not changed as part of this test.

The native test is opt-in because public sites and food services can change or
rate-limit requests. Run only on a simulator:

```sh
fvm flutter test integration_test/recipe_web_qa_test.dart \
  -d SIMULATOR_ID --flavor develop \
  --dart-define=RUN_LIVE_RECIPE_QA=true --no-pub
```

The normal automated suite remains offline/deterministic. After the changes,
2,258 tests passed and static analysis was clean.
