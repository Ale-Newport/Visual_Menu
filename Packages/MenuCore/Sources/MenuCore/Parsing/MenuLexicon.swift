import Foundation

/// Vocabulary used to understand menu structure. Matching only labels text that was read; it never adds any.
enum MenuLexicon {
    /// Folded words that appear in section headings across the supported languages.
    static let sectionWords: Set<String> = [
        // Spanish
        "entrante", "entrantes", "entradas", "entremeses", "aperitivos", "picoteo", "tapas", "raciones", "pinchos", "pintxos", "montaditos",
        "bocadillos", "bocatas", "tostas", "tostadas", "ensaladas", "sopas", "cremas", "caldos", "cucharas", "cuchara", "guisos", "potajes",
        "primeros", "segundos", "principales", "platos", "plato", "carnes", "carne", "aves", "caza", "pescados", "pescado", "mariscos", "marisco",
        "arroces", "paellas", "fideuas", "pastas", "pizzas", "huevos", "verduras", "vegetales", "vegetariano", "vegetarianos", "vegano", "veganos",
        "guarniciones", "guarnicion", "acompanamientos", "postres", "postre", "dulces", "helados", "bebidas", "refrescos", "vinos", "vino", "cervezas",
        "cocteles", "cafes", "cafe", "infusiones", "licores", "desayunos", "desayuno", "meriendas", "almuerzos", "cenas", "infantil", "ninos",
        "brasa", "parrilla", "plancha", "frituras", "fritos", "embutidos", "quesos", "ibericos", "conservas", "croquetas", "hamburguesas", "burgers",
        "sandwiches", "wraps", "tacos", "burritos", "combinados", "especialidades", "sugerencias", "recomendaciones", "mojos", "salsas", "extras",
        "tintos", "blancos", "rosados", "cavas", "espumosos", "aguas", "zumos", "batidos", "compartir", "frios", "calientes", "mar", "tierra", "huerta",
        "menu", "degustacion", "dia", "carta", "papas", "gofio", "pan", "panes",
        // English
        "starters", "starter", "appetizers", "appetisers", "appetizer", "small", "plates", "nibbles", "snacks", "bites", "sharing", "share", "sharers",
        "salads", "salad", "soups", "soup", "mains", "main", "courses", "course", "entrees", "entree", "meat", "meats", "poultry", "fish", "seafood",
        "grill", "grilled", "steaks", "pasta", "rice", "noodles", "ramen", "curries", "curry", "sushi", "sashimi", "maki", "nigiri", "rolls", "dim", "sum",
        "sides", "side", "dishes", "vegetables", "vegetarian", "vegan", "desserts", "dessert", "sweets", "puddings", "drinks", "beverages", "wines", "wine",
        "beers", "beer", "cocktails", "coffee", "tea", "teas", "juices", "breakfast", "brunch", "lunch", "dinner", "kids", "children", "specials",
        "sandwich", "wraps", "eggs", "sauces", "toppings", "spirits", "soft", "hot", "cold", "red", "white", "rose", "sparkling", "tasting", "set",
        // Italian
        "antipasti", "antipasto", "primi", "secondi", "piatti", "contorni", "contorno", "dolci", "insalate", "zuppe", "risotti", "pizze", "bevande",
        "vini", "birre", "carni", "pesce", "pesci", "bruschette", "classiche", "speciali", "bianche", "rosse", "caffe",
        // French
        "entrees", "plats", "plat", "viandes", "viande", "poissons", "poisson", "desserts", "fromages", "salades", "soupes", "potages", "boissons",
        "accompagnements", "garnitures", "vins", "bieres", "formules", "formule", "volailles", "crustaces", "enfant", "principaux", "froides", "chaudes",
        // German
        "vorspeisen", "vorspeise", "hauptgerichte", "hauptspeisen", "hauptgange", "suppen", "salate", "fleisch", "fisch", "fischgerichte",
        "fleischgerichte", "beilagen", "nachspeisen", "nachtisch", "getranke", "weine", "biere", "kinder", "gerichte", "spezialitaten", "vegetarische",
        // Portuguese
        "petiscos", "peixes", "peixe", "mariscos", "saladas", "sopas", "acompanhamentos", "sobremesas", "sobremesa", "bebidas", "vinhos", "cervejas",
        "massas", "pratos", "prato", "principais", "aves", "grelhados",
        // Catalan, Basque, Galician
        "amanides", "carns", "peixos", "arrossos", "begudes", "tapes", "entrants", "segons", "primers",
        // Japanese, Chinese, Korean
        "前菜", "麺類", "ご飯もの", "丼もの", "定食", "一品料理", "寿司", "刺身", "焼き物", "揚げ物", "サラダ", "デザート", "飲み物", "ドリンク",
        "冷菜", "凉菜", "热菜", "熱菜", "主食", "汤类", "湯類", "小吃", "点心", "點心", "甜点", "甜品", "饮料", "飲料", "식사", "면류", "안주", "음료", "디저트",
    ].reduce(into: []) { $0.insert(TextNormalizer.fold($1)) }

    /// Words allowed inside a heading without making it look like a dish.
    static let headingFillers: Set<String> = [
        "para", "to", "for", "de", "del", "la", "el", "los", "las", "y", "e", "and", "a", "al", "en", "the", "our", "nuestro", "nuestra", "nuestros", "nuestras",
        "from", "di", "della", "i", "le", "les", "des", "du", "et", "und", "vom", "aus", "dem", "der", "die", "das", "zum", "zu", "con", "with", "o", "or",
        "casa", "house", "chef", "caseros", "caseras", "homemade", "special", "especial", "especiales", "nos", "da", "do", "dos", "of", "on", "side", "dalla", "dal",
        "por", "copas", "copa", "botella", "by", "glass", "all", "day", "todo", "chefs", "s", "empezar", "comenzar", "picar", "begin", "start",
    ]

    /// Heading phrases whose price covers a whole set of courses.
    static let setMenuPhrases = ["menu del dia", "menu diario", "menu degustacion", "menu ejecutivo", "menu infantil", "tasting menu", "set menu", "lunch menu", "menu du jour", "formule", "menu fin de semana", "menu especial", "kids menu", "tagesmenu", "menu do dia"]

    static let drinkSectionWords: Set<String> = [
        "bebidas", "refrescos", "vinos", "vino", "cervezas", "cocteles", "cafes", "cafe", "infusiones", "licores", "tintos", "blancos", "rosados", "cavas",
        "espumosos", "aguas", "zumos", "batidos", "drinks", "beverages", "wines", "wine", "beers", "beer", "cocktails", "coffee", "tea", "teas", "juices", "spirits",
        "sparkling", "bevande", "vini", "birre", "caffe", "boissons", "vins", "bieres", "getranke", "weine", "biere", "vinhos", "cervejas", "begudes", "soft",
    ]

    /// Unpriced text that is information for guests rather than something to order.
    static let noticePatterns: [String] = [
        #"\balerg"#, #"\b(bom|buen|bon|buon|guten) (ap+etit|provecho)"#, #"^\w{1,3}\s?=\s?\S+"#, #"\ballerg"#, #"\bintoleran"#, #"\biva\b"#, #"\bigic\b"#, #"\bvat\b"#, #"service charge"#, #"\bservizio\b"#, #"\bcoperto\b"#,
        #"\bconsult"#, #"\bplease (ask|inform|let)"#, #"ask (your|our) (server|waiter|staff)"#, #"www\."#, #"https?:"#, #"\.com\b"#, #"\.es\b"#, #"@\w+"#,
        #"\btel[ée]?f?"#, #"\+?\d[\d ]{8,}\d"#, #"\bhorario"#, #"opening hours"#, #"\bwi-?fi\b"#, #"\binstagram\b"#, #"\bfacebook\b"#, #"\bpregunte (a|al|sobre|por (las |los |el )?(alerg|intoler|opcion))"#,
        #"precios? (en|incluye|con)"#, #"prices? (in|include|are)"#, #"\bincluye\b.*\b(pan|bebida|postre|cafe)\b"#, #"\bminimum\b.*\b(people|persons)\b"#,
        #"\bsuplemento\b"#, #"\bsupplement\b"#, #"prix nets"#, #"service compris"#, #"\breservas?\b"#, #"\bbook(ings)?\b"#, #"^\W*(gracias|thank you|bon appetit|buen provecho|enjoy)"#,
        #"raw or undercooked"#, #"foodborne"#, #"\bgratuity\b"#,
    ]

    static let connectives: Set<String> = [
        "de", "del", "con", "y", "e", "a", "al", "la", "el", "en", "sobre", "with", "and", "of", "in", "on", "the", "our", "or", "au", "aux", "et", "di", "alla", "al", "mit", "und",
        "da", "com", "para", "su", "sus", "their", "a", "&", "+", "/", "las", "los", "le", "les", "des", "du",
    ]

    static let genericTitles: Set<String> = [
        "menu", "carta", "la carta", "nuestra carta", "our menu", "speisekarte", "la carte", "menu carta", "food menu", "food", "comida", "ementa", "il menu", "carta de comidas",
        "restaurant", "restaurante", "ristorante", "bar", "cafe", "cafeteria",
    ]

    static let priceLabels: Set<String> = [
        "media", "racion", "tapa", "1/2", "½", "entera", "entero", "medio", "copa", "botella", "glass", "bottle", "half", "full", "small", "medium", "large", "regular",
        "pequena", "pequeno", "mediana", "mediano", "grande", "s", "m", "l", "xl", "unidad", "ud", "und", "docena", "dozen", "each", "pinta", "pint", "cana", "jarra", "doble", "single", "double",
        "plato", "pincho", "piccola", "piccolo", "verre", "bouteille", "klein", "gross", "1/2 racion", "½ racion", "media racion", "individual", "lunch", "dinner", "1", "cup", "bowl",
    ]

    /// Size initials that head a price column: "CH  M  G" or "S  M  L".
    static let sizeHeadings: Set<String> = priceLabels.subtracting(["1", "plato"]).union(["p", "ch", "g", "gde", "med", "reg", "lg", "sm", "xs", "k", "0.2l", "0.3l", "0.5l", "25cl", "33cl", "50cl"])

    static let marketPrice = [#"\bs\s?/\s?m\b"#, #"\bs\.m\.?(?=\W|$)"#, #"\bp\.?\s?s\.?\s?m\.?(?=\W|$)"#, #"seg[uú]n (precio de )?(mercado|peso)"#, #"precio (de|seg[uú]n) mercado"#, #"market price"#, #"\bm\.?p\.(?=\W|$)"#, #"prix du march[eé]"#, #"tagespreis"#, #"prezzo di mercato"#]

    static let allergenNames: [String: Allergen] = [
        "gluten": .gluten, "glutine": .gluten, "cereales con gluten": .gluten, "cereals containing gluten": .gluten, "wheat": .gluten, "trigo": .gluten, "cereales": .gluten, "cereals": .gluten,
        "crustaceos": .crustaceans, "crustaceans": .crustaceans, "crustacean": .crustaceans, "crustaces": .crustaceans, "crostacei": .crustaceans, "shellfish": .crustaceans, "krebstiere": .crustaceans,
        "huevo": .eggs, "huevos": .eggs, "egg": .eggs, "eggs": .eggs, "oeufs": .eggs, "uova": .eggs, "eier": .eggs, "ovos": .eggs,
        "pescado": .fish, "pescados": .fish, "fish": .fish, "poisson": .fish, "pesce": .fish, "fisch": .fish, "peixe": .fish,
        "cacahuete": .peanuts, "cacahuetes": .peanuts, "peanut": .peanuts, "peanuts": .peanuts, "arachides": .peanuts, "arachidi": .peanuts, "erdnusse": .peanuts, "mani": .peanuts,
        "soja": .soy, "soya": .soy, "soy": .soy, "soybeans": .soy, "soia": .soy,
        "leche": .milk, "lacteos": .milk, "lactosa": .milk, "milk": .milk, "dairy": .milk, "lait": .milk, "latte": .milk, "milch": .milk, "leite": .milk, "lactose": .milk,
        "frutos secos": .nuts, "frutos de cascara": .nuts, "nuts": .nuts, "tree nuts": .nuts, "fruits a coque": .nuts, "frutta a guscio": .nuts, "nusse": .nuts,
        "apio": .celery, "celery": .celery, "celeri": .celery, "sedano": .celery, "sellerie": .celery, "aipo": .celery,
        "mostaza": .mustard, "mustard": .mustard, "moutarde": .mustard, "senape": .mustard, "senf": .mustard, "mostarda": .mustard,
        "sesamo": .sesame, "sesame": .sesame, "granos de sesamo": .sesame, "sesam": .sesame,
        "sulfitos": .sulphites, "sulphites": .sulphites, "sulfites": .sulphites, "solfiti": .sulphites, "sulfite": .sulphites, "dioxido de azufre y sulfitos": .sulphites, "dioxido de azufre": .sulphites,
        "altramuces": .lupin, "altramuz": .lupin, "lupin": .lupin, "lupini": .lupin, "lupinen": .lupin,
        "moluscos": .molluscs, "molluscs": .molluscs, "mollusks": .molluscs, "mollusques": .molluscs, "molluschi": .molluscs, "weichtiere": .molluscs,
    ]

    static let dietaryNames: [String: DietaryMark] = [
        "vegetariano": .vegetarian, "vegetariana": .vegetarian, "vegetarian": .vegetarian, "vegetarien": .vegetarian, "vegetarisch": .vegetarian, "suitable for vegetarians": .vegetarian, "opcion vegetariana": .vegetarian,
        "vegano": .vegan, "vegana": .vegan, "vegan": .vegan, "plant based": .vegan, "opcion vegana": .vegan,
        "sin gluten": .glutenFree, "gluten free": .glutenFree, "senza glutine": .glutenFree, "sans gluten": .glutenFree, "glutenfrei": .glutenFree, "sem gluten": .glutenFree,
        "sin lactosa": .dairyFree, "dairy free": .dairyFree, "lactose free": .dairyFree, "sans lactose": .dairyFree,
        "picante": .spicy, "spicy": .spicy, "hot": .spicy, "piccante": .spicy, "epice": .spicy, "scharf": .spicy,
        "halal": .halal, "kosher": .kosher, "ecologico": .organic, "organic": .organic, "bio": .organic,
    ]

    /// Codes with a widely shared meaning, used only when the menu has no conflicting legend.
    static let conventionalMarks: [String: DietaryMark] = [
        "v": .vegetarian, "veg": .vegetarian, "vg": .vegan, "ve": .vegan, "vgn": .vegan, "gf": .glutenFree, "sg": .glutenFree, "df": .dairyFree,
        "vegan": .vegan, "vegano": .vegan, "vegana": .vegan, "vegetarian": .vegetarian, "vegetariano": .vegetarian, "vegetariana": .vegetarian, "gluten free": .glutenFree, "sin gluten": .glutenFree,
        "picante": .spicy, "spicy": .spicy, "halal": .halal,
    ]

    static let symbolMarks: [Character: DietaryMark] = ["🌱": .vegetarian, "🌿": .vegetarian, "🍃": .vegetarian, "🥬": .vegetarian, "🌶": .spicy, "Ⓥ": .vegan]
}
