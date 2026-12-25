import CoreText
import UIKit

/// A clean page, or several, to print or give to someone. Core Text lays out the lines, so every script works,
/// and the words stay real text that can be selected and read aloud.
struct PlanPDF {
    /// One line of text and where it goes.
    struct Line {
        var line: CTLine
        /// The start of the baseline, from the top left of the page.
        var origin: CGPoint
    }

    struct Page { var lines: [Line] = [] }

    let pages: [Page]
    let size: CGSize
    private let footer: Style
    private let title: String
    private let isRightToLeft: Bool

    static let margin: CGFloat = 54
    /// Room for "Page 1 of 2" at the bottom.
    private static let footerHeight: CGFloat = 30

    /// US Letter where people use it, A4 everywhere else.
    static func paper(for region: String?) -> CGSize {
        let letter: Set = ["US", "CA", "MX", "PH", "CL", "CO", "VE", "CR", "GT", "PA", "PR", "DO", "NI", "SV"]
        return region.map(letter.contains) == true ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)
    }

    init(_ document: PlanDocument, size: CGSize, isRightToLeft: Bool) {
        self.size = size
        self.isRightToLeft = isRightToLeft
        title = localized("pdf.title")
        let quiet = UIColor(white: 0.32, alpha: 1), blue = UIColor(red: 0x1C / 255, green: 0x40 / 255, blue: 0x6F / 255, alpha: 1)
        let style = { (font: CGFloat, weight: UIFont.Weight, color: UIColor, before: CGFloat) in
            Style(size: font, weight: weight, color: color, before: before, isRightToLeft: isRightToLeft)
        }
        let heading = style(14, .semibold, blue, 18), small = style(10.5, .regular, quiet, 1), empty = style(12, .regular, quiet, 5)
        var own = style(12.5, .regular, .black, 5)
        own.isOwn = true
        footer = style(9.5, .regular, quiet, 0)

        var blocks = [Block(title, style(24, .bold, .black, 0))]
        if let updated = document.updated {
            blocks.append(Block(localized("pdf.updated", updated.formatted(date: .long, time: .omitted)), small))
        }
        for part in document.parts {
            blocks.append(Block(part.title, heading, keepsWithNext: true))
            if part.entries.isEmpty { blocks.append(Block(localized("pdf.emptySection"), empty)) }
            for entry in part.entries {
                blocks.append(Block(entry.text, own, keepsWithNext: entry.phone != nil))
                if let phone = entry.phone { blocks.append(Block(phone.isolated, style(12, .regular, .black, 1))) }
            }
        }
        blocks.append(Block(document.crisisTitle, heading, keepsWithNext: !document.numbers.isEmpty))
        // The crisis numbers are all in one place, never split over two pages.
        for number in document.numbers {
            blocks.append(Block(number.title, style(12.5, .semibold, .black, 6), keepsWithNext: true))
            for detail in number.details { blocks.append(Block(detail, style(12, .regular, .black, 2), keepsWithNext: true)) }
        }
        blocks[blocks.count - 1].keepsWithNext = false
        pages = Self.layOut(blocks, size: size)
    }

    // MARK: Layout

    private struct Style {
        var size: CGFloat
        var weight: UIFont.Weight
        var color: UIColor
        /// Space above.
        var before: CGFloat
        var isRightToLeft: Bool
        var isOwn = false

        func text(_ text: String) -> NSAttributedString {
            var font = UIFont.systemFont(ofSize: size, weight: weight)
            if isOwn, OwnWords.hasSerif(text), let serif = font.fontDescriptor.withDesign(.serif) { font = UIFont(descriptor: serif, size: size) }
            let paragraph = NSMutableParagraphStyle()
            // Everything starts at the same side, while each entry runs in its own direction.
            paragraph.alignment = isRightToLeft ? .right : .left
            paragraph.baseWritingDirection = .natural
            return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        }
    }

    private struct Block {
        var text: NSAttributedString
        var before: CGFloat
        /// Never the last thing on a page.
        var keepsWithNext: Bool

        init(_ text: String, _ style: Style, keepsWithNext: Bool = false) {
            self.text = style.text(text)
            before = style.before
            self.keepsWithNext = keepsWithNext
        }

        struct Measured {
            var line: CTLine
            var x: CGFloat
            var ascent: CGFloat
            var height: CGFloat
        }

        func lines(width: CGFloat) -> [Measured] {
            guard text.length > 0 else { return [] }
            let box = CGRect(x: 0, y: 0, width: width, height: 1_000_000)
            let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(text), CFRange(), CGPath(rect: box, transform: nil), nil)
            let lines = CTFrameGetLines(frame) as? [CTLine] ?? []
            var origins = [CGPoint](repeating: .zero, count: lines.count)
            CTFrameGetLineOrigins(frame, CFRange(), &origins)
            return zip(lines, origins).map { line, origin in
                var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
                CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
                return Measured(line: line, x: origin.x, ascent: ascent, height: (ascent + descent + leading) * 1.12)
            }
        }
    }

    private static func layOut(_ blocks: [Block], size: CGSize) -> [Page] {
        let width = size.width - margin * 2, bottom = size.height - margin - footerHeight
        let measured = blocks.map { $0.lines(width: width) }
        var pages = [Page()], y = margin
        for (index, block) in blocks.enumerated() {
            let lines = measured[index]
            guard let first = lines.first else { continue }
            // A heading, a name and its number, or the first two lines of a long entry stay together.
            var together = block.before + lines.prefix(block.keepsWithNext ? lines.count : lines.count <= 3 ? 3 : 2).reduce(0) { $0 + $1.height }
            var next = index
            while blocks[next].keepsWithNext, next + 1 < blocks.count {
                next += 1
                together += blocks[next].before + measured[next].prefix(blocks[next].keepsWithNext ? .max : 2).reduce(0) { $0 + $1.height }
            }
            let isTop = pages[pages.count - 1].lines.isEmpty
            if !isTop, y + min(together, bottom - margin) > bottom || y + block.before + first.height > bottom {
                pages.append(Page())
                y = margin
            } else if !isTop {
                y += block.before
            }
            for line in lines {
                if y + line.height > bottom, !pages[pages.count - 1].lines.isEmpty {
                    pages.append(Page())
                    y = margin
                }
                pages[pages.count - 1].lines.append(Line(line: line.line, origin: CGPoint(x: margin + line.x, y: y + line.ascent)))
                y += line.height
            }
        }
        return pages
    }

    // MARK: Drawing

    func data() -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: localized("common.appName")]
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size), format: format).pdfData { context in
            for (index, page) in pages.enumerated() {
                context.beginPage()
                for line in page.lines { draw(line, in: context.cgContext) }
                guard pages.count > 1 else { continue }
                let text = footer.text(localized("pdf.pageOf", String(index + 1), String(pages.count)))
                let line = CTLineCreateWithAttributedString(text)
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                draw(Line(line: line, origin: CGPoint(x: (size.width - width) / 2, y: size.height - Self.margin)), in: context.cgContext)
            }
        }
    }

    private func draw(_ line: Line, in context: CGContext) {
        context.saveGState()
        context.textMatrix = .identity
        // Core Text draws from the bottom up.
        context.translateBy(x: line.origin.x, y: line.origin.y)
        context.scaleBy(x: 1, y: -1)
        context.textPosition = .zero
        CTLineDraw(line.line, context)
        context.restoreGState()
    }

    // MARK: File

    private static var folder: URL { URL.temporaryDirectory.appending(path: "PDF") }

    /// Writes the file to print or share. `cleanUp()` removes it.
    func write() throws -> URL {
        Self.cleanUp()
        let url = Self.folder.appending(path: localized("pdf.fileName") + ".pdf")
        try SafeFile.writeToDisk(data(), to: url)
        return url
    }

    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}
