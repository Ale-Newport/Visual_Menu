# Visual Menu

Scan a restaurant menu and see what its dishes look like. A native iPhone and iPad app in Swift and SwiftUI, in English and Spanish.

- Reads paper menus, photos, PDFs, links and QR codes into sections, dishes, prices and allergens, on the device.
- Finds a licensed photo for each dish and always says where it comes from.
- Explains unfamiliar dishes, translates descriptions, compares dishes and helps to choose at the table.
- Keeps menus for offline use. No account, ads or tracking.

## Build and run

You need Xcode 27 (built with 27.3) and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The app runs on iOS 26 or later.

```bash
xcodegen generate
```

```bash
open VisualMenu.xcodeproj
```

Choose the VisualMenu scheme and a simulator, and press Run. The app works without any configuration. "Try It with a Sample Menu" shows everything without a printed menu; the camera needs a real device.

Run `xcodegen generate` again after adding or removing files. `project.yml` is the source of the Xcode project.

## Configuration

Everything here is optional for development. Copy the example and fill in what you have:

```bash
cp Config/Local.example.xcconfig Config/Local.xcconfig
```

| Setting | What it does | If empty |
|---|---|---|
| `DEVELOPMENT_TEAM` | Signs the app for devices and the App Store | Simulator only |
| `IMAGE_API_HOST` | Address of your [illustration server](Backend/README.md) | AI illustrations do not appear anywhere |
| `API_CONTACT` | Public contact sent to Wikimedia and Openverse | Requests carry only the app's name |
| `PRIVACY_POLICY_HOST_PATH`, `SUPPORT_HOST_PATH` | Links in Settings, required by App Review | The links are hidden |

Git ignores `Local.xcconfig`, but anything in it ends up readable inside the app, so never put a secret there. Keys for image models live only on the server.

## Learn more

- [Architecture](Docs/Architecture.md): how a photo becomes a visual menu, and why it was built this way
- [Testing](Docs/Testing.md): how to run the tests, what they cover and what is still untested
- [App Store](Docs/AppStore.md): checklist, texts and privacy answers
- [Privacy policy](Docs/PrivacyPolicy.md)

## Credits

Dish photos belong to their authors on Wikimedia Commons and are credited in the app. `Tools/catalog` rebuilds the dish catalogue and `Tools/make_assets.py` draws the icon and the sample menu, whose restaurant is fictional.
