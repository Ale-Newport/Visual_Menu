# App Store preparation

The app has not been submitted, signed for distribution or reviewed by Apple.

## Checklist

**You need to do these**
- [ ] Join the Apple Developer Program and set `DEVELOPMENT_TEAM` in `Config/Local.xcconfig`.
- [ ] Decide the bundle identifier (now `com.alejandronewport.visualmenu` in `Config/Shared.xcconfig`) and register it.
- [ ] Check that the name "Visual Menu" is free in App Store Connect. It is generic, so have a second choice ready.
- [ ] Publish the [privacy policy](PrivacyPolicy.md) and a support page, and set `PRIVACY_POLICY_HOST_PATH` and `SUPPORT_HOST_PATH`. Review requires both.
- [ ] Set `API_CONTACT` to a public contact page. Wikimedia and Openverse ask heavy users to be reachable.
- [ ] Ask Openverse for registered access before launch. Anonymous search is limited to a few requests a day; when it runs out, the app carries on with Wikimedia only.
- [ ] Try the camera, folded menus, QR codes and translation on real iPhones, with VoiceOver too. None of these could be tested here.
- [ ] Decide on AI illustrations. To launch without them, leave `IMAGE_API_HOST` empty. To launch with them, follow the [server guide](../Backend/README.md) and look at a good sample of pictures first.

**For each release**
- [ ] Raise `CURRENT_PROJECT_VERSION` (and `MARKETING_VERSION`) in `Config/Shared.xcconfig`.
- [ ] Run every test in [Testing](Testing.md).
- [ ] In Xcode choose Any iOS Device, then Product > Archive, then Validate App and Distribute App.
- [ ] Test through TestFlight with people in a real restaurant before submitting.

## App Privacy answers

| Question | Answer |
|---|---|
| Do you collect data? | Yes |
| Type | User Content > Other User Content (names and descriptions of dishes) |
| Purpose | App Functionality |
| Linked to the person? | No |
| Used for tracking? | No |

This matches `PrivacyInfo.xcprivacy`. Encryption: only standard HTTPS, already declared as exempt.

## Review notes

> Visual Menu needs no account. To try it without a printed menu, tap "Try It with a Sample Menu" on the first screen, or import a photo or PDF of any menu.
> Photos come from Wikimedia Commons and Openverse under licences that allow commercial use. Credits appear with each picture and in Settings > Photo Credits.
> AI illustrations are [off in this version / off until the person agrees on a screen that names what is sent and to whom]. They are always labelled.
> Allergen details appear only when printed on the menu, together with advice to ask the staff.

Age rating: answer "none" throughout, except that menus may mention alcohol (infrequent references). Category: Food & Drink.

## Texts

| | English | Español |
|---|---|---|
| Name (30) | Visual Menu: See Every Dish | Visual Menu: mira cada plato |
| Subtitle (30) | Scan a menu, see the food | Escanea la carta, ve la comida |
| Keywords (100) | restaurant,scanner,food,photo,translate,travel,dish,allergen,cuisine,tapas,eat,order,picture | restaurante,carta,escáner,comida,foto,traducir,viaje,alérgenos,cocina,tapas,pedir,comer |

**Promotional text (170)**

- EN: Point your iPhone at any menu and see what the dishes look like, with prices, plain explanations and translations. No account, no ads.
- ES: Apunta con el iPhone a cualquier carta y mira cómo son los platos, con precios, explicaciones claras y traducción. Sin cuenta y sin anuncios.

**Description, English**

> You know the name of the dish. You have no idea what it looks like.
>
> Scan the menu and Visual Menu turns it into pictures: every dish in its section, with its original name, description and price.
>
> • Scan paper menus of several pages, or import photos, PDFs, links and QR codes
> • See a photo of typical dishes, always with its source
> • Find out what an unfamiliar dish is
> • Translate descriptions while keeping original names
> • Compare two dishes side by side, or go through them one by one and decide at the table
> • Search, filter, sort by price and save favorites
> • Correct anything that was misread. Your corrections are remembered
> • Open saved menus without a connection
>
> Photos show how a dish is usually served, so your plate may look different. Allergen information appears only when the menu prints it: always confirm with the restaurant.
>
> Menus are read on your device. No account, no ads, no tracking.

**Descripción, español**

> Sabes cómo se llama el plato. No tienes ni idea de cómo es.
>
> Escanea la carta y Visual Menu la convierte en imágenes: cada plato en su sección, con su nombre original, su descripción y su precio.
>
> • Escanea cartas de varias páginas o importa fotos, PDF, enlaces y códigos QR
> • Mira una foto de los platos típicos, siempre con su procedencia
> • Averigua qué es un plato que no conoces
> • Traduce las descripciones y conserva los nombres originales
> • Compara dos platos o repásalos uno a uno para decidir en la mesa
> • Busca, filtra, ordena por precio y guarda favoritos
> • Corrige lo que se haya leído mal. Tus correcciones se recuerdan
> • Abre las cartas guardadas sin conexión
>
> Las fotos muestran cómo se suele servir un plato, así que el tuyo puede ser distinto. Los alérgenos aparecen solo si la carta los indica: confírmalo siempre con el restaurante.
>
> Las cartas se leen en tu dispositivo. Sin cuenta, sin anuncios y sin seguimiento.
