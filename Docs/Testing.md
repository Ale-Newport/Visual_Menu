# Testing

## Run the tests

The engine, in seconds on the Mac:

```bash
swift test --package-path Packages/MenuCore
```

The app and its screens. Use any simulator name you have:

```bash
xcodebuild test -project VisualMenu.xcodeproj -scheme VisualMenu -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

The illustration server:

```bash
cd Backend && npm test
```

## What is covered

| Area | How |
|---|---|
| Recognition | Real Vision recognition on drawn pages: the brief's example, two columns, no prices, prices after descriptions, 110 dishes, blank page |
| Bad photographs | The same page blurred, dark, with glare, tilted, curved, sideways, upside down, and in perspective on a table |
| Languages | French, Italian, German, Portuguese and Japanese pages, and Spanish in three handwriting-style fonts |
| Real menus | Recorded recognition of three Wikimedia Commons photographs: a handwritten chalkboard, a coffee board with a price per size, an old card in francs |
| Prices | Formats, currencies, sizes, supplements, quantities that are not prices, unreadable digits |
| Dishes | Spellings and languages, Spanish and Mexican tortilla, Canarian and Cuban ropa vieja, invented names that must stay unknown |
| Pictures | Priority, licences, credit, unrelated or non-food pictures, busy and broken services, offline, retry, cancellation, shared downloads |
| AI illustrations | Nothing is sent before permission, only menu facts are sent, the result is labelled, invalid answers are refused |
| Storage | Reopening, corrections kept on a rescan, favourites carried to a new version, deletion from disk |
| Screens | Scan, browse, favourite, reopen, correct, search, choose, delete, Spanish at the largest text size, accessibility audit, light and dark, landscape |

By hand, a photograph of a real coffee-shop board was imported from the photo library on the iPad simulator, read, and shown as a menu.

The screen tests use the sample menu, so they run the whole path from picture to saved menu. `GalleryTests` saves a screenshot of every screen for review.

## Not tested yet

- **Any physical device.** The document camera, live QR scanning, torch, haptics, memory and battery need a real iPhone.
- **iOS 26.** The app targets it, but only iOS 27.2 was available.
- **Real folded or glossy menus**, and VoiceOver used by a person.
- **The illustration server with a real image model.**

## Known limits

- **Handwriting is a gamble.** On the chalkboard photograph all four dishes were found, but some names were misspelt, one price lost its first digit (130 was read as 30) and two prices could not be read. When this many prices are unreadable the app asks the person to check all of them, but a single wrong digit on an otherwise clear page can still slip through.
- **Small misreadings** of letters happen in photographs ("pimienta" lost its first letter on the coffee board). Names and prices can be corrected with a long press, and corrections are remembered.
- **Pages that are not menus** still produce "dishes" from their sentences.
- **Uncommon dishes** depend on Wikimedia and Openverse. When those are busy, dishes show the fallback and are retried after one and three minutes while the menu is open.
- **Recognition speed** was 0.1 to 0.3 seconds a page on an M2 Max Mac for drawn pages and 0.5 to 0.8 for photographs. The first recognition after installing took over a minute on the busy test Mac while the system prepared its model. Measure both on an iPhone.
