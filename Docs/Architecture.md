# Architecture

```mermaid
flowchart LR
  A[Capture<br>camera, photos, PDF, link, QR] --> B[Preparation<br>edges, perspective, rotation]
  B --> C[Recognition<br>Vision text]
  C --> D[Layout<br>columns, rows, price tables]
  D --> E[Parsing<br>sections, dishes, prices, notes]
  E --> F[Identification<br>309-dish catalogue]
  F --> G[Pictures<br>restaurant, licensed, AI, fallback]
  E --> H[(SwiftData)]
  G --> H
  H --> I[Visual menu]
```

| Part | Where | Depends on UI |
|---|---|---|
| Engine: everything up to pictures | `Packages/MenuCore` | No, tested on the Mac in seconds |
| App: screens, storage, settings | `VisualMenu` | Yes |
| Illustration server | `Backend` | No |

`AppServices` creates every service once and hands it down through the environment. Recognisers, picture sources, the illustrator and the network client are protocols, so tests and new providers plug in without touching the screens. Tests use stand-ins that live only in the test targets; nothing in the app can fall back to them.

## Rules the code keeps

- **Nothing is invented.** The parser only regroups text it was given. A price that cannot be read is left empty and marked for review.
- **Every picture says what it is.** `DishImage` stores source kind, provider, author, licence, links and match confidence. Only a photo that the restaurant's own page ties to that dish is shown as the restaurant's.
- **Allergens come only from the menu.** Typical ingredients from the catalogue are shown separately and never feed the dietary filters.
- **No picture beats a wrong picture.** A candidate needs a matching name, a reusable licence and a check that it shows served food.

## Decisions worth knowing

**No language model for explanations.** Apple's on-device model was built in, measured and removed: asked about seven dishes outside the catalogue it got four or five wrong (it called corvina, a fish, beef). Explanations now come from the catalogue and a glossary of over 300 culinary words, and a dish neither knows gets no explanation.

**Curated pictures first.** 296 of the 309 catalogue dishes point to a photograph that was picked by eye from Wikimedia Commons, so common dishes need no search and cannot get a random picture. The other 13 had no good licensed photo and use the fallback.

**Failures and absences are different.** "No photo exists" is remembered for a week. "The service did not answer" is not remembered and offers a retry.

**Illustrations are limited to the menu's facts.** Only the dish's name, description, cuisine and stated ingredients are sent, after permission.

## Adding things

- **A language for the interface:** add it to the three string catalogues in `VisualMenu/Resources` and to `CFBundleLocalizations` in `project.yml`.
- **A menu language:** add its section words to `MenuLexicon.swift` and a case to `WorldMenuTests.swift`.
- **A picture source:** conform to `DishImageProvider` and add it in `AppServices.swift`.
- **A catalogue dish:** edit the sources in `Tools/catalog` and rebuild `dishes.json`.
