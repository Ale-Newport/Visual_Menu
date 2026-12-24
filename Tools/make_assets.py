"""Draws the sample menu and the app icon, and prepares the photos of the welcome screen.

  python3 Tools/make_assets.py [--heroes FOLDER]

The sample menu belongs to an invented restaurant. Hero photos are CC0 works from Wikimedia Commons:
Burrata2.jpg, Ratatouille_home_cooked.jpg, and the profiteroles of Le Vaudeville.
"""
import json, pathlib, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import random

ROOT = pathlib.Path(__file__).parent.parent / "VisualMenu/Resources"
ASSETS = ROOT / "Assets.xcassets"
SERIF, SERIF_BOLD, SERIF_ITALIC = [f"/System/Library/Fonts/Supplemental/Georgia{s}.ttf" for s in ("", " Bold", " Italic")]


def font(path, size):
    return ImageFont.truetype(path, size)


def sample_menu():
    width, height = 1600, 2360
    page = Image.new("RGB", (width, height), (252, 251, 247))
    draw = ImageDraw.Draw(page)
    ink, soft, accent = (38, 38, 36), (96, 94, 88), (36, 89, 59)

    def centered(text, y, face, fill):
        draw.text(((width - draw.textlength(text, font=face)) / 2, y), text, font=face, fill=fill)

    centered("Casa Marisol", 110, font(SERIF_BOLD, 104), accent)
    centered("Cocina de la isla y del mar", 244, font(SERIF_ITALIC, 38), soft)
    draw.line((620, 326, 980, 326), fill=accent, width=3)

    def item(y, name, details, price):
        name_face, price_face = font(SERIF_BOLD, 43), font(SERIF, 43)
        draw.text((150, y), name, font=name_face, fill=ink)
        draw.text((width - 150 - draw.textlength(price, font=price_face), y), price, font=price_face, fill=ink)
        if details:
            draw.text((150, y + 58), details, font=font(SERIF, 32), fill=soft)
        return y + (124 if details else 84)

    y = 390
    for title, dishes in [
        ("Para empezar", [
            ("Papas arrugadas con mojo rojo", "Papa negra, sal marina, pimentón y ajo (V)", "7,50 €"),
            ("Croquetas de jamón ibérico", "Bechamel cremosa, seis unidades (1, 7)", "9,50 €"),
            ("Pulpo a la gallega", "Pimentón de La Vera, aceite de oliva y patata (14)", "16,90 €"),
            ("Gazpacho andaluz", "Tomate, pepino, pimiento y pan (V) (1)", "6,80 €"),
        ]),
        ("Platos principales", [
            ("Ropa vieja canaria", "Garbanzos, carne deshilachada, papas y pimiento", "13,50 €"),
            ("Paella de marisco", "Gambas, mejillones y calamar. Mínimo dos personas (2, 14)", "18,00 €"),
            ("Bacalao al pil pil", "Ajo, guindilla y aceite de oliva (4)", "17,50 €"),
            ("Solomillo de ternera", "A la brasa, con patatas y pimientos", "24,00 €"),
            ("Capricho de Marisol", "Pregunte por el plato de hoy", "S/M"),
        ]),
        ("Postres", [
            ("Tarta de queso", "Al horno, con mermelada de frutos rojos (1, 3, 7)", "6,50 €"),
            ("Churros con chocolate", None, "5,00 €"),
        ]),
    ]:
        draw.text((150, y), title, font=font(SERIF_BOLD, 60), fill=accent)
        y += 100
        for dish in dishes:
            y = item(y, *dish)
        y += 34

    notes = font(SERIF, 27)
    draw.line((150, y + 2, width - 150, y + 2), fill=(205, 203, 196), width=2)
    draw.text((150, y + 24), "Alérgenos: 1 gluten, 2 crustáceos, 3 huevos, 4 pescado, 7 lácteos, 14 moluscos. (V) Vegetariano.", font=notes, fill=soft)
    draw.text((150, y + 64), "IGIC incluido.", font=notes, fill=soft)
    assert y + 100 < height, y

    # A trace of paper and light so it reads as a page, not as a rendering.
    random.seed(4)
    grain = Image.effect_noise((width, height), 7).convert("L")
    page = Image.composite(page, Image.new("RGB", page.size, (232, 229, 220)), grain.point(lambda v: 255 if v > 118 else 236))
    page.filter(ImageFilter.GaussianBlur(0.5)).save(ROOT / "SampleMenu.jpg", quality=82)


def icon(name, background, plate, ring, line, top_light):
    """A plate with the lines of a menu on it."""
    scale, size = 2, 1024
    s = size * scale
    image = Image.new("RGBA", (s, s), background)
    if top_light:
        glow = Image.linear_gradient("L").resize((s, s)).point(lambda v: int((255 - v) * 0.16))
        image.paste((255, 255, 255, 255), (0, 0), glow)
    draw = ImageDraw.Draw(image)
    c = s / 2
    if plate:
        shadow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
        r = s * 0.352
        ImageDraw.Draw(shadow).ellipse((c - r, c - r + s * 0.022, c + r, c + r + s * 0.022), fill=(0, 0, 0, 90))
        image.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(s * 0.022)))
        draw = ImageDraw.Draw(image)
    r = s * 0.35
    draw.ellipse((c - r, c - r, c + r, c + r), fill=plate or None, outline=None if plate else ring, width=int(s * 0.02))
    r = s * 0.262
    draw.ellipse((c - r, c - r, c + r, c + r), outline=ring, width=int(s * 0.007))
    thick = s * 0.026
    for offset, left, right, price in [(-0.092, -0.165, 0.045, True), (0.0, -0.165, 0.075, True), (0.092, -0.165, 0.015, True)]:
        y = c + offset * s
        draw.rounded_rectangle((c + left * s, y - thick / 2, c + right * s, y + thick / 2), thick / 2, fill=line)
        if price:
            draw.rounded_rectangle((c + 0.118 * s, y - thick / 2, c + 0.168 * s, y + thick / 2), thick / 2, fill=line)
    folder = ASSETS / "AppIcon.appiconset"
    folder.mkdir(parents=True, exist_ok=True)
    image = image.resize((size, size), Image.LANCZOS)
    (image if background[3] == 0 else image.convert("RGB")).save(folder / f"{name}.png")


def icons():
    icon("Icon", (36, 89, 59, 255), (253, 253, 251, 255), (214, 218, 210, 255), (36, 89, 59, 255), True)
    icon("Icon-Dark", (0, 0, 0, 0), (222, 236, 226, 255), (178, 200, 185, 255), (24, 62, 41, 255), False)
    icon("Icon-Tinted", (0, 0, 0, 255), (235, 235, 235, 255), (170, 170, 170, 255), (40, 40, 40, 255), False)
    images = [{"idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "Icon.png"}]
    for look, file in (("dark", "Icon-Dark.png"), ("tinted", "Icon-Tinted.png")):
        images.append({"appearances": [{"appearance": "luminosity", "value": look}], "idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": file})
    (ASSETS / "AppIcon.appiconset/Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2))


def heroes(folder):
    for source, name in (("burrata", "HeroBurrata"), ("ratatouille", "HeroRatatouille"), ("profiteroles", "HeroProfiteroles")):
        photo = Image.open(pathlib.Path(folder) / f"{source}.jpg").convert("RGB")
        side = min(photo.size)
        left = (photo.width - side) // (1 if source == "burrata" else 2 if source == "ratatouille" else 8)
        top = (photo.height - side) // 2
        target = ASSETS / f"{name}.imageset"
        target.mkdir(parents=True, exist_ok=True)
        photo.crop((left, top, left + side, top + side)).resize((330, 330), Image.LANCZOS).save(target / f"{name}.jpg", quality=84)
        (target / "Contents.json").write_text(json.dumps({"images": [{"idiom": "universal", "filename": f"{name}.jpg"}], "info": {"author": "xcode", "version": 1}}, indent=2))


if __name__ == "__main__":
    sample_menu()
    icons()
    if "--heroes" in sys.argv:
        heroes(sys.argv[sys.argv.index("--heroes") + 1])
