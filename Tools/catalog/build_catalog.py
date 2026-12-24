#!/usr/bin/env python3
"""Builds dishes.json from dishes.psv.

For every dish it asks Wikipedia for the lead photograph of the matching article (or uses the file
pinned in image_overrides.psv), then reads licence and author from Wikimedia Commons. Files without a
reusable licence are dropped. Results are cached in .cache so reruns stay light on Wikimedia.

  python3 build_catalog.py                 # rebuild the bundled catalogue
  python3 build_catalog.py --sheets DIR    # also download thumbnails into contact sheets for review
"""
import argparse, concurrent.futures, html, io, json, pathlib, re, sys, time, urllib.parse, urllib.request

HERE = pathlib.Path(__file__).parent
OUTPUT = HERE.parent.parent / "Packages/MenuCore/Sources/MenuCore/Resources/dishes.json"
CACHE = HERE / ".cache"
AGENT = "VisualMenuCatalogBuilder/1.0 (build script)"
ALLOWED = re.compile(r"^(cc0|public domain|pd|cc by(-sa)? \d(\.\d)?|cc by(-sa)?|attribution|no restrictions)", re.I)


def fetch(url, tries=5):
    for attempt in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": AGENT}), timeout=30) as r:
                return r.read()
        except Exception as error:
            if attempt == tries - 1:
                raise
            time.sleep(1.5 * 2 ** attempt)


def api(host, **params):
    params |= {"format": "json", "formatversion": "2", "action": "query"}
    return json.loads(fetch(f"https://{host}/w/api.php?" + urllib.parse.urlencode(params)))


def chunks(items, size):
    for i in range(0, len(items), size):
        yield items[i:i + size]


def cached(name, build):
    CACHE.mkdir(exist_ok=True)
    path = CACHE / name
    data = json.loads(path.read_text()) if path.exists() else {}
    before = len(data)
    build(data)
    if len(data) != before:
        path.write_text(json.dumps(data, ensure_ascii=False, indent=1))
    return data


def lead_images(articles):
    """'es:Paella' -> {'title':…, 'file':…} following redirects."""
    def build(data):
        for language in {a.split(":", 1)[0] for a in articles}:
            missing = [a.split(":", 1)[1] for a in articles if a.startswith(language + ":") and a not in data]
            for group in chunks(sorted(set(missing)), 45):
                query = api(f"{language}.wikipedia.org", titles="|".join(group), redirects=1, prop="pageimages|pageprops",
                            piprop="name", pilicense="free", pilimit=50, ppprop="wikibase_item").get("query", {})
                renamed = {}
                for step in ("normalized", "redirects"):
                    for move in query.get(step, []):
                        renamed[move["from"]] = move["to"]
                pages = {p["title"]: p for p in query.get("pages", [])}
                for title in group:
                    final = title
                    while final in renamed:
                        final = renamed[final]
                    page = pages.get(final, {})
                    data[f"{language}:{title}"] = {"title": final, "missing": page.get("missing", False),
                                                   "file": page.get("pageimage"), "item": page.get("pageprops", {}).get("wikibase_item")}
    return cached("articles.json", build)


def file_info(files):
    def text(value):
        return html.unescape(re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", value or ""))).strip()

    def build(data):
        missing = sorted({f for f in files if f and f not in data})
        for group in chunks(missing, 40):
            query = api("commons.wikimedia.org", titles="|".join("File:" + f for f in group), prop="imageinfo",
                        iiprop="url|size|mime|extmetadata", iiurlwidth=960,
                        iiextmetadatafilter="LicenseShortName|LicenseUrl|Artist|Credit|AttributionRequired")
            names = {m["to"]: m["from"] for m in query["query"].get("normalized", [])}
            for page in query["query"]["pages"]:
                original = names.get(page["title"], page["title"]).removeprefix("File:")
                if "imageinfo" not in page:
                    data[original] = {}
                    continue
                info = page["imageinfo"][0]
                meta = {k: v.get("value", "") for k, v in info.get("extmetadata", {}).items()}
                data[original] = {"page": info["descriptionurl"], "url": info.get("thumburl") or info["url"], "width": info["width"], "height": info["height"],
                                  "mime": info["mime"], "license": text(meta.get("LicenseShortName")), "licenseURL": meta.get("LicenseUrl") or None,
                                  "author": text(meta.get("Artist"))[:80] or None}
    return cached("files.json", build)


def load():
    rows = []
    for line in (HERE / "dishes.psv").read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        key, names, cuisine, article, en, es, ingredients_en, ingredients_es = [part.strip() for part in line.split("|")]
        rows.append(dict(id=key, names=[n.strip() for n in names.split(";")], cuisine=cuisine, article=article, summary={"en": en, "es": es},
                         ingredients={"en": [i.strip() for i in ingredients_en.split(",")], "es": [i.strip() for i in ingredients_es.split(",")]}))
    overrides, path = {}, HERE / "image_overrides.psv"
    if path.exists():
        for line in path.read_text().splitlines():
            if line.strip() and not line.startswith("#"):
                key, name = [p.strip() for p in line.split("|", 1)]
                overrides[key] = name
    return rows, overrides


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sheets")
    parser.add_argument("--only", help="comma separated ids for the contact sheets")
    options = parser.parse_args()
    rows, overrides = load()
    articles = lead_images([r["article"] for r in rows])
    chosen = {}
    for row in rows:
        override = overrides.get(row["id"])
        chosen[row["id"]] = None if override == "none" else (override or articles[row["article"]]["file"])
    chosen = {k: v.replace("_", " ") if v else None for k, v in chosen.items()}
    files = file_info([f for f in chosen.values() if f])

    output, problems = [], []
    for row in rows:
        article = articles[row["article"]]
        if article["missing"]:
            problems.append(f"{row['id']}: article not found: {row['article']}")
        info = files.get(chosen[row["id"]] or "", {})
        image = None
        if info and ALLOWED.match(info["license"]) and info["mime"] in ("image/jpeg", "image/png", "image/webp"):
            # Attribution licences need somebody to credit.
            if not info["author"] and not re.match(r"cc0|public|pd|no res", info["license"], re.I):
                problems.append(f"{row['id']}: {info['license']} without an author ({chosen[row['id']]})")
            else:
                image = {k: info[k] for k in ("page", "author", "license", "licenseURL")} | {"url": info["url"].split("?")[0]}
        else:
            problems.append(f"{row['id']}: no usable image ({chosen[row['id']]}, {info.get('license') if info else None})")
        entry = {k: row[k] for k in ("id", "names", "cuisine", "summary", "ingredients")}
        language, title = row["article"].split(":", 1)
        if not article["missing"]:
            entry["article"] = f"https://{language}.wikipedia.org/wiki/" + urllib.parse.quote(article["title"].replace(" ", "_"))
        if image:
            entry["image"] = image
        output.append(entry)
    OUTPUT.write_text(json.dumps(output, ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"{len(output)} dishes, {sum('image' in e for e in output)} with a verified-licence photo")
    print("\n".join(problems))

    if options.sheets:
        from PIL import Image, ImageDraw
        wanted = [e for e in output if "image" in e and (not options.only or e["id"] in options.only.split(","))]
        folder = pathlib.Path(options.sheets)
        folder.mkdir(parents=True, exist_ok=True)

        def load_thumb(entry):
            path = folder / (entry["id"] + ".img")
            if not path.exists() or path.stat().st_size == 0:
                path.write_bytes(fetch(re.sub(r"/\d+px-", "/330px-", entry["image"]["url"])))
                time.sleep(0.4)
            return Image.open(io.BytesIO(path.read_bytes())).convert("RGB")

        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            thumbs = list(pool.map(lambda e: (e["id"], load_thumb(e)), wanted))
        for number, group in enumerate(chunks(thumbs, 48)):
            sheet = Image.new("RGB", (8 * 190, 6 * 160), "white")
            draw = ImageDraw.Draw(sheet)
            for index, (key, thumb) in enumerate(group):
                x, y = index % 8 * 190, index // 8 * 160
                side = min(thumb.width / 186, thumb.height / 140)
                crop = (186 * side, 140 * side)
                left, top = (thumb.width - crop[0]) / 2, (thumb.height - crop[1]) / 2
                sheet.paste(thumb.crop((int(left), int(top), int(left + crop[0]), int(top + crop[1]))).resize((186, 140)), (x, y))
                draw.text((x + 2, y + 142), key[:28], fill="black")
            sheet.save(folder / f"sheet{number}.png")


if __name__ == "__main__":
    main()
