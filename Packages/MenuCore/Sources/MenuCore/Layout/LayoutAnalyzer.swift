import CoreGraphics
import Foundation

/// A visual row: everything printed on the same baseline inside one column.
struct LayoutRow: Hashable, Sendable {
    var segments: [TextLine]
    var page: Int
    /// Rectangle in isotropic page units (height = 1).
    var rect: CGRect
    /// Original unit-space rectangle, for pointing back at the scan.
    var region: CGRect
    /// Column headings such as "CH" and "G" that sit above this row's prices, in reading order of those prices.
    var priceLabels: [String?] = []
    /// A line such as "Natural cocoa base" printed over a table of sizes, which introduces it.
    var introducesSizes = false

    /// Estimated type size of the row's text. Box heights vary with ascenders and noise, so for
    /// longer strings the average character width is blended in.
    var typeSize: CGFloat {
        let text = segments.filter { !PriceParser.isPriceOnly($0.text) }
        guard let widest = (text.isEmpty ? segments : text).max(by: { $0.rect.width < $1.rect.width }) else { return 0 }
        let characters = widest.text.count
        guard characters >= 6, !widest.text.contains("...") else { return widest.rect.height }
        let letters = widest.text.filter(\.isLetter)
        // Scripts without capitals have square characters whose height is already dependable.
        guard letters.contains(where: { $0.isUppercase || $0.isLowercase }) else { return widest.rect.height }
        let isUppercase = letters.allSatisfy { !$0.isLowercase }
        let fromWidth = widest.rect.width / CGFloat(characters) * (isUppercase ? 1.75 : 2.4)
        return widest.rect.height * 0.4 + min(fromWidth, widest.rect.height * 1.6) * 0.6
    }
}

struct LayoutColumn: Hashable, Sendable {
    var rows: [LayoutRow]
}

/// Rebuilds reading order from loose text lines: deskewing, columns, bands and rows.
enum LayoutAnalyzer {
    private struct Item {
        var line: TextLine
        var original: CGRect
        var isPrice: Bool
        var rect: CGRect { line.rect }
        /// Size initials belong to the price column they head.
        var isPriceColumnContent: Bool { isPrice || LayoutAnalyzer.isSizeHeading(line.text) }
    }

    static func columns(in page: RecognizedPage) -> [LayoutColumn] {
        let items = withoutArtefacts(deskewed(page))
        guard !items.isEmpty else { return [] }
        return arrange(items).map { LayoutColumn(rows: rows(from: $0, page: page.index)) }.filter { !$0.rows.isEmpty }
    }

    // MARK: Geometry

    private static func deskewed(_ page: RecognizedPage) -> [Item] {
        let aspect = max(page.aspectRatio, 0.05)
        // Long lines give the most reliable baseline angle.
        let angles = page.lines.filter { $0.rect.width > 0.15 }.map(\.angle).sorted()
        // Lines that disagree mean curved paper, where rotating the page would do more harm than good.
        let spread = angles.isEmpty ? 0 : angles[angles.count * 3 / 4] - angles[angles.count / 4]
        let angle = angles.isEmpty || spread > 0.035 ? 0 : angles[angles.count / 2]
        let center = CGPoint(x: aspect / 2, y: 0.5)
        return page.lines.compactMap { line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            var rect = CGRect(x: line.rect.minX * aspect, y: line.rect.minY, width: line.rect.width * aspect, height: line.rect.height)
            if abs(angle) > 0.003 {
                let dx = rect.midX - center.x, dy = rect.midY - center.y
                let mid = CGPoint(x: center.x + dx * cos(-angle) - dy * sin(-angle), y: center.y + dx * sin(-angle) + dy * cos(-angle))
                // A tilted line's bounding box is inflated by its own length.
                let height = max(rect.height - rect.width * abs(sin(angle)), rect.height * 0.35)
                rect = CGRect(x: mid.x - rect.width / 2, y: mid.y - height / 2, width: rect.width, height: height)
            }
            var adjusted = line
            adjusted.text = text
            adjusted.rect = rect
            return Item(line: adjusted, original: line.rect, isPrice: PriceParser.isPriceOnly(text))
        }
    }

    /// Drops ornaments that were read as tiny, unsure text, and prices that were read twice.
    private static func withoutArtefacts(_ items: [Item]) -> [Item] {
        guard items.count >= 4 else { return items }
        let heights = items.map(\.rect.height).sorted()
        let median = heights[heights.count / 2]
        let strangers = strayScripts(in: items)
        return items.filter { item in
            if strangers.contains(item.line.text) { return false }
            if item.line.confidence <= 0.5 {
                if item.rect.height < median * 0.45 { return false }
                if !item.line.text.contains(where: { $0.isLetter || $0.isNumber }) { return false }
            }
            guard item.isPrice else { return true }
            let price = item.line.text.filter { !$0.isWhitespace }
            return !items.contains { other in
                !other.isPrice && other.line.text.filter { !$0.isWhitespace }.hasSuffix(price)
                    && other.rect.insetBy(dx: -median * 0.3, dy: -median * 0.3).contains(CGPoint(x: item.rect.midX, y: item.rect.midY))
            }
        }
    }

    /// Rows of stars and flourishes are read as a few Chinese or Arabic characters. On a page that is otherwise in
    /// the Latin alphabet they are not dishes. Bilingual menus have far more than a few, so they are left alone.
    private static func strayScripts(in items: [Item]) -> Set<String> {
        let lettered = items.map(\.line.text).filter { $0.contains(where: \.isLetter) }
        let foreign = lettered.filter { text in !text.contains { $0.isUppercase || $0.isLowercase } }
        guard lettered.count >= 10, Double(foreign.count) <= Double(lettered.count) * 0.12 else { return [] }
        return Set(foreign)
    }

    static func isSizeHeading(_ text: String) -> Bool {
        text.count <= 9 && MenuLexicon.sizeHeadings.contains(TextNormalizer.fold(text))
    }

    // MARK: Columns

    private static func arrange(_ items: [Item]) -> [[Item]] {
        let gutters = textGutters(in: items)
        if !gutters.isEmpty { return split(items, at: gutters) }

        // A page may mix a single-column block with a multi-column one, so retry per band.
        let bands = horizontalBands(items)
        guard bands.count > 1 else { return [items] }
        var result: [[Item]] = []
        var plain: [Item] = []
        for band in bands {
            let gutters = band.count >= 6 ? textGutters(in: band) : []
            if gutters.isEmpty {
                plain += band
            } else {
                if !plain.isEmpty { result.append(plain); plain = [] }
                result += split(band, at: gutters)
            }
        }
        if !plain.isEmpty { result.append(plain) }
        return result
    }

    /// Vertical whitespace that separates blocks of text, ignoring the gap before a price column.
    private static func textGutters(in items: [Item]) -> [CGFloat] {
        guard items.count >= 6 else { return [] }
        let minX = items.map(\.rect.minX).min()!, maxX = items.map(\.rect.maxX).max()!
        let width = maxX - minX
        guard width > 0 else { return [] }
        let binCount = 240
        var coverage = [Int](repeating: 0, count: binCount)
        for item in items {
            let inset = min(item.rect.width * 0.02, width * 0.004)
            let low = Int((item.rect.minX + inset - minX) / width * CGFloat(binCount))
            let high = Int((item.rect.maxX - inset - minX) / width * CGFloat(binCount))
            for bin in max(0, low)...max(0, min(binCount - 1, max(low, high))) { coverage[bin] += 1 }
        }
        let tolerance = max(1, Int(Double(items.count) * 0.07))
        var gaps: [ClosedRange<Int>] = []
        var start: Int?
        for bin in 0...binCount {
            if bin < binCount, coverage[bin] <= tolerance {
                start = start ?? bin
            } else if let begin = start {
                if bin - begin >= 3, begin > 0, bin < binCount { gaps.append(begin...(bin - 1)) }
                start = nil
            }
        }
        guard !gaps.isEmpty else { return [] }

        let centers = gaps.map { minX + (CGFloat($0.lowerBound + $0.upperBound + 1) / 2) / CGFloat(binCount) * width }
        let edges = [minX - 1] + centers + [maxX + 1]
        struct Strip { var text = 0; var price = 0; var minY = CGFloat.infinity; var maxY = -CGFloat.infinity; var left: CGFloat = 0 }
        var strips: [Strip] = []
        for index in 0..<(edges.count - 1) {
            var strip = Strip()
            strip.left = edges[index]
            for item in items where item.rect.midX >= edges[index] && item.rect.midX < edges[index + 1] {
                // Lines that cross the boundary are headings spanning columns, not strip content.
                if index > 0, item.rect.minX < edges[index] - width * 0.02 { continue }
                if index < edges.count - 2, item.rect.maxX > edges[index + 1] + width * 0.02 { continue }
                if item.isPriceColumnContent { strip.price += 1 } else { strip.text += 1 }
                strip.minY = min(strip.minY, item.rect.minY)
                strip.maxY = max(strip.maxY, item.rect.maxY)
            }
            strips.append(strip)
        }

        func isColumn(_ strip: Strip) -> Bool {
            strip.text >= 3 && Double(strip.text) / Double(strip.text + strip.price) > 0.35
        }
        var kept: [CGFloat] = []
        var hasColumnOnLeft = isColumn(strips[0])
        var previous = strips[0]
        for index in 1..<strips.count {
            let strip = strips[index]
            guard isColumn(strip) else { continue }
            if hasColumnOnLeft {
                let overlap = min(previous.maxY, strip.maxY) - max(previous.minY, strip.minY)
                let shorter = min(previous.maxY - previous.minY, strip.maxY - strip.minY)
                if shorter > 0, overlap / shorter > 0.3 { kept.append(strip.left) }
            }
            hasColumnOnLeft = true
            previous = strip
        }
        return kept
    }

    private static func split(_ items: [Item], at gutters: [CGFloat]) -> [[Item]] {
        let minX = items.map(\.rect.minX).min()!, maxX = items.map(\.rect.maxX).max()!
        let margin = (maxX - minX) * 0.02
        let heights = items.map(\.rect.height).sorted()
        let medianHeight = heights[heights.count / 2]

        func columnIndex(_ x: CGFloat) -> Int { gutters.count { $0 <= x } }
        func isSpanning(_ item: Item) -> Bool {
            gutters.contains { item.rect.minX < $0 - margin && item.rect.maxX > $0 + margin }
        }

        var spanning: [Item] = [], regular: [Item] = []
        for item in items {
            // A line merged across two columns still belongs to the column where it starts.
            let isHeading = item.rect.height > medianHeight * 1.15 || !PriceParser.parse(item.line.text).hasPrice
            if isSpanning(item), isHeading { spanning.append(item) } else { regular.append(item) }
        }
        spanning.sort { $0.rect.midY < $1.rect.midY }

        var result: [[Item]] = []
        func emit(from top: CGFloat, to bottom: CGFloat) {
            let band = regular.filter { $0.rect.midY >= top && $0.rect.midY < bottom }
            guard !band.isEmpty else { return }
            for column in 0...gutters.count {
                let content = band.filter { columnIndex(isSpanning($0) ? $0.rect.minX : $0.rect.midX) == column }
                if !content.isEmpty { result.append(content) }
            }
        }
        var top = -CGFloat.infinity
        for item in spanning {
            emit(from: top, to: item.rect.midY)
            result.append([item])
            top = item.rect.midY
        }
        emit(from: top, to: .infinity)
        return result
    }

    private static func horizontalBands(_ items: [Item]) -> [[Item]] {
        let sorted = items.sorted { $0.rect.minY < $1.rect.minY }
        let heights = items.map(\.rect.height).sorted()
        let medianHeight = heights[heights.count / 2]
        var bands: [[Item]] = [[sorted[0]]]
        var bottom = sorted[0].rect.maxY
        for item in sorted.dropFirst() {
            if item.rect.minY - bottom > medianHeight * 0.9 { bands.append([item]) } else { bands[bands.count - 1].append(item) }
            bottom = max(bottom, item.rect.maxY)
        }
        // Neighbouring bands with the same column structure belong together.
        var merged: [[Item]] = []
        for band in bands {
            if let last = merged.last {
                let joined = last + band
                let lastHasColumns = !textGutters(in: last).isEmpty
                if lastHasColumns == !textGutters(in: joined).isEmpty, lastHasColumns || textGutters(in: band).isEmpty {
                    merged[merged.count - 1] = joined
                    continue
                }
            }
            merged.append(band)
        }
        return merged
    }

    // MARK: Rows

    /// On curved or skewed paper a whole price column drifts up or down relative to the names.
    /// The drift is nearly constant, so the shift that lines up most prices restores the rows.
    private static func alignPrices(_ items: [Item]) -> [Item] {
        let texts = items.filter { !$0.isPrice }, prices = items.indices.filter { items[$0].isPrice }
        guard prices.count >= 3, texts.count >= 3 else { return items }
        let heights = texts.map(\.rect.height).sorted()
        let height = heights[heights.count / 2]
        var clusters: [[Int]] = []
        for index in prices.sorted(by: { items[$0].rect.midX < items[$1].rect.midX }) {
            if let last = clusters.last?.last, items[index].rect.midX - items[last].rect.midX < height * 2 { clusters[clusters.count - 1].append(index) } else { clusters.append([index]) }
        }
        var result = items
        for cluster in clusters where cluster.count >= 3 {
            func alignment(_ shift: CGFloat) -> CGFloat {
                cluster.reduce(0) { total, index in
                    let distance = texts.map { abs($0.rect.midY - items[index].rect.midY - shift) }.min() ?? .infinity
                    return total + exp(-pow(distance / (height * 0.3), 2))
                } / CGFloat(cluster.count) - abs(shift) / height * 0.2
            }
            let candidates = stride(from: -1.2, through: 1.2, by: 0.1).map { CGFloat($0) * height }
            guard let best = candidates.max(by: { alignment($0) < alignment($1) }), alignment(best) > alignment(0) + 0.08 else { continue }
            for index in cluster { result[index].line.rect.origin.y += best }
        }
        return result
    }

    private static func rows(from items: [Item], page: Int) -> [LayoutRow] {
        var groups: [[Item]] = []
        for item in alignPrices(items).sorted(by: { $0.rect.midY < $1.rect.midY }) {
            let candidates = groups.indices.suffix(4).filter { index in
                let group = groups[index]
                let collides = group.contains { min($0.rect.maxX, item.rect.maxX) - max($0.rect.minX, item.rect.minX) > min($0.rect.width, item.rect.width) * 0.25 }
                guard !collides else { return false }
                return group.contains { other in
                    let overlap = min(other.rect.maxY, item.rect.maxY) - max(other.rect.minY, item.rect.minY)
                    return overlap / min(other.rect.height, item.rect.height) > 0.45
                }
            }
            func distance(_ index: Int) -> CGFloat { abs(groups[index][0].rect.midY - item.rect.midY) }
            if let best = candidates.min(by: { distance($0) < distance($1) }) {
                groups[best].append(item)
            } else {
                groups.append([item])
            }
        }
        let rows = groups.map { group in
            let ordered = group.sorted { $0.rect.minX < $1.rect.minX }
            return LayoutRow(
                segments: ordered.map(\.line),
                page: page,
                rect: ordered.dropFirst().reduce(ordered[0].rect) { $0.union($1.rect) },
                region: ordered.dropFirst().reduce(ordered[0].original) { $0.union($1.original) }
            )
        }
        .sorted { $0.rect.midY < $1.rect.midY }
        return labellingPriceColumns(rows)
    }

    /// Reads "P  CH  M  G" above a price table and hands each initial to the prices printed under it.
    private static func labellingPriceColumns(_ rows: [LayoutRow]) -> [LayoutRow] {
        var headings: [(text: String, x: CGFloat)] = []
        var result: [LayoutRow] = []
        for var row in rows {
            let sizes = row.segments.filter { isSizeHeading($0.text) }
            if sizes.count >= 2 || sizes.count == 1 && row.segments.count == 1 && !headings.isEmpty {
                if sizes.count >= 2 { headings = sizes.map { ($0.text, $0.rect.midX) } }
                row.segments.removeAll { isSizeHeading($0.text) }
                if !row.segments.isEmpty { result.append(row) }
                if let last = result.last, !last.segments.contains(where: { PriceParser.parse($0.text).hasPrice }) { result[result.count - 1].introducesSizes = true }
                continue
            }
            if headings.count >= 2 {
                let spacing = zip(headings.dropFirst(), headings).map { $0.x - $1.x }.min() ?? 0
                row.priceLabels = row.segments.filter { PriceParser.isPriceOnly($0.text) || PriceParser.priceBesideNoise(in: $0.text) != nil }.map { segment in
                    // A price far from every heading stays unlabelled rather than guessed.
                    guard let nearest = headings.min(by: { abs($0.x - segment.rect.midX) < abs($1.x - segment.rect.midX) }), abs(nearest.x - segment.rect.midX) < spacing * 0.4 else { return nil }
                    return nearest.text
                }
            }
            result.append(row)
        }
        return result
    }
}
