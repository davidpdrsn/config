import XCTest

struct Shown {
    private let texts: [String]
    private let names: Set<String>

    private static let textsListed = 40
    private static let lettersListed = 80

    init(_ frontToBack: [any XCUIElementSnapshot], on screen: CGRect) {
        var texts: [String] = []
        var names: Set<String> = []
        func read(_ element: any XCUIElementSnapshot) {
            if element.elementType == .key { return }
            if !element.frame.isEmpty, element.frame.intersects(screen) {
                names.insert(element.identifier)
                for text in [element.label, element.value as? String ?? ""] where !text.isEmpty && texts.last != text {
                    texts.append(text)
                }
            }
            element.children.forEach(read)
        }
        frontToBack.forEach(read)
        self.texts = texts
        self.names = names
    }

    func first(with text: String) -> String? {
        texts.first { $0.contains(text) } ?? (names.contains(text) ? text : nil)
    }

    var listed: String {
        var seen: Set<String> = []
        let distinct = texts.filter { seen.insert($0).inserted }
        let lines = distinct.prefix(Shown.textsListed).map { "  " + $0.replacingOccurrences(of: "\n", with: " ").prefix(Shown.lettersListed) }
        let more = distinct.count > lines.count ? ["  and \(distinct.count - lines.count) more texts"] : []
        return lines.isEmpty ? "The screen shows no text" : (["The screen shows:"] + lines + more).joined(separator: "\n")
    }
}

struct Change {
    let area: CGRect

    private static let tallestCaret = 70.0
    private static let widestCaret = 5.0

    init?(from before: Data, to after: Data) {
        guard let before = Picture(png: before), let after = Picture(png: after), before.width == after.width, before.height == after.height
        else { return nil }
        let rows = (0..<after.height).filter { after.row($0) != before.row($0) }
        guard let top = rows.first, let bottom = rows.last else { return nil }
        let isTall = Double(bottom - top + 1) / after.scale > Change.tallestCaret
        let columns = isTall ? 0..<after.width : after.columnsThatDiffer(from: before, in: rows)
        area = CGRect(
            x: Double(columns.lowerBound) / after.scale,
            y: Double(top) / after.scale,
            width: Double(columns.count) / after.scale,
            height: Double(bottom - top + 1) / after.scale
        )
    }

    var isABlinkingCaret: Bool {
        area.width <= Change.widestCaret && area.height <= Change.tallestCaret
    }
}

private extension CGRect {
    var described: String {
        "\(Int(width.rounded(.up))) x \(Int(height.rounded(.up))) points at \(Int(minX)), \(Int(minY))"
    }
}

private struct Picture {
    let width: Int
    let height: Int
    let scale: Double
    private let pixels: Data
    private let rowBytes: Int

    init?(png: Data) {
        guard let drawn = UIImage(data: png)?.cgImage, drawn.bitsPerPixel == 32, let pixels = drawn.dataProvider?.data as Data? else { return nil }
        self.pixels = pixels
        width = drawn.width
        height = drawn.height
        rowBytes = drawn.bytesPerRow
        scale = UIScreen.main.scale
    }

    func row(_ index: Int) -> Data {
        pixels[index * rowBytes..<(index + 1) * rowBytes]
    }

    func columnsThatDiffer(from other: Picture, in rows: [Int]) -> Range<Int> {
        var first = width
        var last = -1
        for row in rows {
            self.row(row).withUnsafeBytes { own in
                other.row(row).withUnsafeBytes { others in
                    let differs = { (column: Int) in
                        own.loadUnaligned(fromByteOffset: column * 4, as: UInt32.self) != others.loadUnaligned(fromByteOffset: column * 4, as: UInt32.self)
                    }
                    if let left = (0..<first).first(where: differs) { first = left }
                    if let right = (last + 1..<width).last(where: differs) { last = right }
                }
            }
        }
        return first < last + 1 ? first..<last + 1 : 0..<width
    }
}

extension Device {
    func waits(for text: String, seconds: Double) -> Reply {
        let shows = polls(seconds) { $0.first(with: text) != nil }
        return shows ? .done : .failure("\"\(text)\" didn't show within \(seconds) s. \(whatTheScreenShows)")
    }

    func waitsUntilGone(_ text: String, seconds: Double) -> Reply {
        var found = ""
        let gone = polls(seconds) {
            guard let shown = $0.first(with: text) else { return true }
            found = shown
            return false
        }
        return gone ? .done : .failure("\"\(text)\" still showed after \(seconds) s, in \"\(found)\"")
    }

    private var whatTheScreenShows: String {
        (try? shown())?.listed ?? "The app shows nothing that can be read"
    }

    private func polls(_ seconds: Double, until holds: (Shown) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            if let shown = try? shown(), holds(shown) { return true }
            if Date() >= deadline { return false }
        }
    }

    private func screenshot() -> Data {
        XCUIScreen.main.screenshot().pngRepresentation
    }

    func waitsUntilStill(for still: Double, seconds: Double) -> Reply {
        let deadline = Date().addingTimeInterval(seconds)
        var last = screenshot()
        var lastChange: Change?
        var stillSince = Date()
        while true {
            let taken = Date()
            let next = screenshot()
            let change = next == last ? nil : Change(from: last, to: next)
            last = next
            if let change, !change.isABlinkingCaret {
                lastChange = change
                stillSince = taken
            } else if taken.timeIntervalSince(stillSince) >= still {
                return .done
            }
            if taken >= deadline { break }
        }
        let place = lastChange.map { " It last changed in \($0.area.described)." } ?? ""
        return .failure("""
            the screen wasn't still for \(still) s within \(seconds) s.\(place) A spinner never is, \
            so wait for a text with wait-for or wait-gone instead. \(whatTheScreenShows)
            """)
    }
}
