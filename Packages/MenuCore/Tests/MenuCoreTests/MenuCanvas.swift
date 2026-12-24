import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation

/// Hands out fonts one at a time. Tests run in parallel, and the font service can stall when they all ask at once.
enum FontShelf {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var fonts: [String: CTFont] = [:]

    static func font(_ name: String, size: CGFloat) -> CTFont {
        lock.withLock {
            // One lookup by name is enough; other sizes are copies that need no service.
            let base = fonts[name] ?? CTFontCreateWithName(name as CFString, 40, nil)
            fonts[name] = base
            return CTFontCreateCopyWithAttributes(base, size, nil, nil)
        }
    }
}

/// Draws printed-looking menus so recognition tests run against real pixels rather than canned text.
struct MenuCanvas {
    enum Alignment { case left, center, right }

    let size: CGSize
    private let context: CGContext

    init(width: Int = 1500, height: Int = 2100, paper: CGFloat = 0.98) {
        size = CGSize(width: width, height: height)
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: paper, green: paper, blue: paper * 0.97, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
    }

    @discardableResult
    func text(_ string: String, x: CGFloat, y: CGFloat, size fontSize: CGFloat = 40, font: String = "Georgia", align: Alignment = .left, gray: CGFloat = 0.1) -> CGFloat {
        let attributes = [kCTFontAttributeName: FontShelf.font(font, size: fontSize), kCTForegroundColorAttributeName: CGColor(gray: gray, alpha: 1)] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, string as CFString, attributes)!)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let origin = switch align {
        case .left: x
        case .center: x - width / 2
        case .right: x - width
        }
        context.textPosition = CGPoint(x: origin, y: size.height - y)
        CTLineDraw(line, context)
        return width
    }

    /// A name with its price at the right edge, optionally joined by dot leaders.
    func item(_ name: String, _ price: String, left: CGFloat, right: CGFloat, y: CGFloat, size: CGFloat = 40, font: String = "Georgia-Bold", leaders: Bool = false) {
        let nameWidth = text(name, x: left, y: y, size: size, font: font)
        let priceWidth = text(price, x: right, y: y, size: size, font: font, align: .right)
        if leaders {
            var x = left + nameWidth + 16
            while x < right - priceWidth - 20 {
                text(".", x: x, y: y, size: size, font: "Georgia")
                x += size * 0.4
            }
        }
    }

    var image: CGImage { context.makeImage()! }
}

/// Camera problems reproduced with Core Image.
enum Degradation {
    private static let context = CIContext()

    static func blur(_ image: CGImage, radius: Float) -> CGImage {
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = CIImage(cgImage: image).clampedToExtent()
        filter.radius = radius
        return render(filter.outputImage!, like: image)
    }

    static func lowLight(_ image: CGImage) -> CGImage {
        let exposure = CIFilter.exposureAdjust()
        exposure.inputImage = CIImage(cgImage: image)
        exposure.ev = -2.4
        let noise = CIFilter.randomGenerator().outputImage!.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.03, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.03, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0.03, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
        let blend = CIFilter.additionCompositing()
        blend.inputImage = noise
        blend.backgroundImage = exposure.outputImage
        return render(blend.outputImage!, like: image)
    }

    static func glare(_ image: CGImage) -> CGImage {
        let gradient = CIFilter.radialGradient()
        gradient.center = CGPoint(x: CGFloat(image.width) * 0.7, y: CGFloat(image.height) * 0.75)
        gradient.radius0 = 40
        gradient.radius1 = Float(image.width) * 0.45
        gradient.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 0.72)
        gradient.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: 0)
        return render(gradient.outputImage!.composited(over: CIImage(cgImage: image)), like: image)
    }

    static func rotate(_ image: CGImage, degrees: Double) -> CGImage {
        let rotated = CIImage(cgImage: image).transformed(by: CGAffineTransform(rotationAngle: degrees * .pi / 180))
        let background = CIImage(color: CIColor(red: 0.98, green: 0.98, blue: 0.95)).cropped(to: rotated.extent)
        let output = rotated.composited(over: background)
        return context.createCGImage(output, from: output.extent)!
    }

    /// Bends the page the way an open booklet curves.
    static func curve(_ image: CGImage) -> CGImage {
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for x in 0..<image.width {
            let offset = pow(Double(x) / Double(image.width) - 0.5, 2) * 4 * 40
            guard let strip = image.cropping(to: CGRect(x: x, y: 0, width: 1, height: image.height)) else { continue }
            context.draw(strip, in: CGRect(x: Double(x), y: offset - 20, width: 1, height: Double(image.height)))
        }
        return context.makeImage()!
    }

    /// Places the page in perspective on a dark table.
    static func onTable(_ image: CGImage) -> CGImage {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let filter = CIFilter.perspectiveTransform()
        filter.inputImage = CIImage(cgImage: image)
        filter.topLeft = CGPoint(x: width * 0.24, y: height * 1.02)
        filter.topRight = CGPoint(x: width * 1.02, y: height * 0.96)
        filter.bottomRight = CGPoint(x: width * 1.12, y: height * 0.14)
        filter.bottomLeft = CGPoint(x: width * 0.12, y: height * 0.1)
        let canvas = CGRect(x: 0, y: 0, width: width * 1.25, height: height * 1.15)
        let table = CIImage(color: CIColor(red: 0.23, green: 0.15, blue: 0.1)).cropped(to: canvas)
        return context.createCGImage(filter.outputImage!.composited(over: table), from: canvas)!
    }

    private static func render(_ output: CIImage, like image: CGImage) -> CGImage {
        context.createCGImage(output, from: CGRect(x: 0, y: 0, width: image.width, height: image.height))!
    }
}

/// Menus with known contents, drawn once: many tests asking the font service at the same moment can stall it.
enum MenuFixtures {
    static let brief: CGImage = {
        let canvas = MenuCanvas()
        canvas.text("Casa Marisol", x: 750, y: 190, size: 96, align: .center)
        canvas.text("STARTERS", x: 140, y: 380, size: 54, font: "Georgia-Bold")
        canvas.text("Croquetas de jamón ibérico — 9.50€", x: 140, y: 480, size: 44)
        canvas.text("Traditional creamy ham croquettes.", x: 140, y: 540, size: 34, font: "Georgia-Italic", gray: 0.3)
        canvas.text("MAIN COURSES", x: 140, y: 720, size: 54, font: "Georgia-Bold")
        canvas.text("Solomillo de ternera — 24€", x: 140, y: 820, size: 44)
        canvas.text("Grilled beef tenderloin with potatoes.", x: 140, y: 880, size: 34, font: "Georgia-Italic", gray: 0.3)
        return canvas.image
    }()

    /// Two columns, dot leaders, comma decimals, Spanish allergen legend.
    static let twoColumns: CGImage = {
        let canvas = MenuCanvas(width: 2000, height: 2200)
        canvas.text("Taberna El Drago", x: 1000, y: 170, size: 100, align: .center)
        func column(_ x: CGFloat, _ sections: [(String, [(String, String, String?)])]) {
            var y: CGFloat = 380
            for (title, dishes) in sections {
                canvas.text(title, x: x, y: y, size: 52, font: "Georgia-Bold")
                y += 80
                for (name, price, details) in dishes {
                    canvas.item(name, price, left: x, right: x + 800, y: y, size: 38, leaders: true)
                    y += 48
                    if let details { canvas.text(details, x: x, y: y, size: 29, font: "Georgia-Italic", gray: 0.3); y += 44 }
                    y += 34
                }
                y += 60
            }
        }
        column(120, [
            ("Entrantes", [("Papas arrugadas (V)", "6,50 €", "Con mojo rojo y mojo verde"), ("Queso asado", "8,90 €", "Queso de cabra, miel de palma"), ("Gofio escaldado", "5,00 €", nil)]),
            ("Ensaladas", [("Ensalada canaria", "9,00 €", "Aguacate, tomate, millo y atún"), ("Tomate aliñado", "7,50 €", nil)]),
        ])
        column(1080, [
            ("Pescados", [("Vieja a la plancha (4)", "18,00 €", "Con papas y ensalada"), ("Pulpo a la gallega (14)", "16,50 €", nil)]),
            ("Carnes", [("Ropa vieja (9)", "12,00 €", "Garbanzos, carne mechada y papas"), ("Conejo en salmorejo", "14,50 €", "Receta de la isla")]),
        ])
        canvas.text("4. Pescado   9. Apio   14. Moluscos", x: 120, y: 2060, size: 30)
        canvas.text("(V) Vegetariano. IGIC incluido.", x: 120, y: 2110, size: 30)
        return canvas.image
    }()

    static let unpriced: CGImage = {
        let canvas = MenuCanvas()
        canvas.text("Dinner", x: 750, y: 180, size: 80, align: .center)
        var y: CGFloat = 340
        for (name, details) in [("Roast Chicken", "with lemon, thyme and new potatoes"), ("Mushroom Risotto", "porcini, parmesan, parsley"), ("Baked Cod", "with white beans and chorizo"), ("Lamb Tagine", "apricots, almonds, couscous")] {
            canvas.text(name, x: 140, y: y, size: 48, font: "Georgia-Bold")
            canvas.text(details, x: 140, y: y + 58, size: 34, gray: 0.3)
            y += 170
        }
        return canvas.image
    }()

    /// Price printed on the last line of each description.
    static let trailingPrices: CGImage = {
        let canvas = MenuCanvas()
        canvas.text("Mains", x: 140, y: 200, size: 64, font: "Georgia-Bold")
        var y: CGFloat = 330
        for (name, first, second) in [
            ("Fish and Chips", "Beer battered haddock, triple cooked chips,", "mushy peas, tartare sauce  £15.50"),
            ("Steak and Ale Pie", "Slow braised beef in shortcrust pastry,", "mash and seasonal greens  £16.00"),
            ("Beetroot Burger", "Pickled red onion, vegan mayo,", "toasted bun and fries  £13.50"),
        ] {
            canvas.text(name, x: 140, y: y, size: 46, font: "Georgia-Bold")
            canvas.text(first, x: 140, y: y + 58, size: 34, gray: 0.25)
            canvas.text(second, x: 140, y: y + 106, size: 34, gray: 0.25)
            y += 230
        }
        return canvas.image
    }()

    static func long(dishes count: Int) -> CGImage {
        let canvas = MenuCanvas(width: 1600, height: 200 + count * 62)
        for index in 0..<count {
            canvas.item("\(longNames[index % longNames.count]) \(longSuffixes[index / longNames.count % longSuffixes.count])", "\(5 + index % 30),50 €", left: 120, right: 1480, y: CGFloat(140 + index * 62), size: 34)
        }
        return canvas.image
    }

    static let longNames = ["Paella", "Fideuá", "Lasaña", "Croquetas", "Empanada", "Ensalada", "Hamburguesa", "Merluza", "Bacalao", "Entrecot", "Pizza", "Tosta"]
    static let longSuffixes = ["mixta", "de verduras", "de la huerta", "con queso", "al horno", "picante", "de setas", "marinera", "ahumada", "trufada"]
}
