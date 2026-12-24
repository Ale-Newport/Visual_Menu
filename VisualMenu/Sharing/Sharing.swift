import CoreTransferable
import MenuCore
import SwiftUI
import UniformTypeIdentifiers

/// Shares one dish as a picture card with its credit.
struct ShareDishButton: View {
    let dish: DishRecord

    @Environment(AppServices.self) private var services

    var body: some View {
        // Restaurant photos stay out: the app does not know whether they may be passed on.
        let image = dish.image.flatMap { $0.allowsSharing ? $0 : nil }
        let picture = image.flatMap { services.photos.cached($0, pixels: 1200) ?? services.photos.cached($0, pixels: 700) }
        let card = SharedDish(name: dish.displayName, price: dish.priceText, details: dish.displayDetails, place: dish.menu?.name, picture: picture, credit: image.map(Credit.line))
        ShareLink(item: card, preview: SharePreview(dish.displayName, image: picture.map { Image(uiImage: $0) } ?? Image(systemName: "fork.knife"))) {
            Label("Share Dish", systemImage: "square.and.arrow.up")
        }
    }
}

/// Shares the whole menu as a PDF.
struct ShareMenuButton: View {
    let menu: MenuRecord

    @Environment(AppServices.self) private var services

    var body: some View {
        ShareLink(item: SharedMenu { try await MenuPDF.write(menu, photos: services.photos) }, preview: SharePreview(menu.displayTitle, image: Image(systemName: "menucard"))) {
            Label("Share as PDF", systemImage: "square.and.arrow.up")
        }
    }
}

enum Credit {
    static func line(for image: DishImage) -> String {
        let origin = String(localized: SourcePresentation(image).title)
        return [origin, image.author, image.license, image.source == .representative ? image.provider : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

struct SharedDish: Transferable, Sendable {
    var name: String
    var price: String?
    var details: String?
    var place: String?
    var picture: UIImage?
    var credit: String?

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { dish in try await dish.jpeg() }
            .suggestedFileName { $0.name + ".jpg" }
    }

    enum ExportError: Error { case renderingFailed }

    @MainActor
    func jpeg() throws -> Data {
        let renderer = ImageRenderer(content: SharedDishCard(dish: self))
        renderer.scale = 3
        guard let data = renderer.uiImage?.jpegData(compressionQuality: 0.9) else { throw ExportError.renderingFailed }
        return data
    }
}

private struct SharedDishCard: View {
    let dish: SharedDish

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let picture = dish.picture {
                    Color.clear.overlay { Image(uiImage: picture).resizable().scaledToFill() }.clipped()
                } else {
                    PlaceholderArt(seed: dish.name, symbol: DishSymbol.symbol(name: dish.name, isBeverage: false))
                }
            }
            .frame(width: 360, height: 300)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: dish.name).font(.menu(.title2, weight: .bold))
                    Spacer()
                    if let price = dish.price { Text(verbatim: price).font(.menu(.title3)) }
                }
                if let details = dish.details { Text(verbatim: details).font(.menu(.body)).foregroundStyle(.quiet) }
                if let place = dish.place { Text(verbatim: place).font(.footnote).foregroundStyle(.quiet) }
                if let credit = dish.credit { Text(verbatim: credit).font(.caption2).foregroundStyle(.quiet).padding(.top, 4) }
            }
            .padding(18)
        }
        .frame(width: 360)
        .background(.white)
        .environment(\.colorScheme, .light)
    }
}

/// Prepared on demand, when the person has picked where to send it.
struct SharedMenu: Transferable {
    let export: @MainActor @Sendable () async throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { shared in
            SentTransferredFile(try await shared.export())
        }
    }
}

/// Lays the visual menu out on A4 pages.
enum MenuPDF {
    private static let page = CGSize(width: 595, height: 842)

    struct Entry {
        var dish: DishRecord
        var picture: UIImage?
        var credit: String?
    }

    static func write(_ menu: MenuRecord, photos: DishPhotos) async throws -> URL {
        let safeName = menu.displayTitle.replacing(/[\/:\\]/, with: "-")
        let folder = URL.temporaryDirectory.appending(path: "Share-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(safeName).pdf")

        // Rows are measured first so that no dish is cut by a page break.
        var rows: [(view: AnyView, height: CGFloat)] = [measured(PDFTitle(title: menu.displayTitle, date: menu.createdAt))]
        for section in menu.sections {
            let dishes = menu.dishes(in: section)
            guard !dishes.isEmpty else { continue }
            if let title = section.title { rows.append(measured(PDFHeading(title: MenuText.display(title)))) }
            for dish in dishes {
                try Task.checkCancellation()
                let image = dish.image.flatMap { $0.allowsSharing ? $0 : nil }
                var picture: UIImage?
                if let image { picture = await photos.load(image, pixels: 320) }
                rows.append(measured(PDFDish(entry: Entry(dish: dish, picture: picture, credit: picture == nil ? nil : image.map(Credit.line)))))
            }
        }
        rows.append(measured(PDFNotice()))

        var box = CGRect(origin: .zero, size: page)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        let margin: CGFloat = 40
        var pages: [[(view: AnyView, height: CGFloat)]] = [[]]
        var used: CGFloat = 0
        for row in rows {
            if used + row.height > page.height - margin * 2, !pages[pages.count - 1].isEmpty {
                pages.append([])
                used = 0
            }
            pages[pages.count - 1].append(row)
            used += row.height
        }
        for content in pages {
            let view = VStack(alignment: .leading, spacing: 0) { ForEach(content.indices, id: \.self) { content[$0].view } }
                .frame(width: page.width - margin * 2, alignment: .leading)
                .padding(margin)
                .frame(width: page.width, height: page.height, alignment: .top)
                .background(.white)
                .environment(\.colorScheme, .light)
            ImageRenderer(content: view).render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
            }
        }
        context.closePDF()
        return url
    }

    private static func measured(_ view: some View) -> (view: AnyView, height: CGFloat) {
        let sized = view.frame(width: page.width - 80, alignment: .leading).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: sized)
        var height: CGFloat = 0
        renderer.render { size, _ in height = size.height }
        return (AnyView(sized), height)
    }
}

private struct PDFTitle: View {
    let title: String
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.system(size: 28, weight: .bold, design: .serif))
            Text(date, format: .dateTime.day().month(.wide).year()).font(.system(size: 11)).foregroundStyle(.quiet)
        }
        .padding(.bottom, 16)
    }
}

private struct PDFHeading: View {
    let title: String
    var body: some View {
        Text(verbatim: title).font(.system(size: 18, weight: .bold, design: .serif)).padding(.top, 14).padding(.bottom, 8)
    }
}

private struct PDFDish: View {
    let entry: MenuPDF.Entry

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Group {
                if let picture = entry.picture {
                    Color.clear.overlay { Image(uiImage: picture).resizable().scaledToFill() }
                } else {
                    PlaceholderArt(seed: entry.dish.name, symbol: DishSymbol.symbol(name: entry.dish.name, isBeverage: false))
                }
            }
            .frame(width: 84, height: 72)
            .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: entry.dish.displayName).font(.system(size: 13, weight: .semibold, design: .serif))
                    Spacer()
                    if let price = entry.dish.priceText { Text(verbatim: price).font(.system(size: 13, design: .serif)) }
                }
                if let details = entry.dish.displayDetails { Text(verbatim: details).font(.system(size: 11, design: .serif)).foregroundStyle(.quiet) }
                if let credit = entry.credit { Text(verbatim: credit).font(.system(size: 7)).foregroundStyle(.quiet) }
            }
        }
        .padding(.bottom, 12)
    }
}

private struct PDFNotice: View {
    var body: some View {
        Text("Pictures show the kind of dish and may differ from what the restaurant serves. Prices are as scanned. For allergies, ask the staff.")
            .font(.system(size: 8))
            .foregroundStyle(.quiet)
            .padding(.top, 10)
    }
}
