import AppKit

enum Mode: Int, CaseIterable {
    case write, source, read
    var title: String { ["Write", "Source", "Read"][rawValue] }
}

struct Span {
    let kind: Int
    let range: NSRange
    let value: String

    var heading: Int? {
        guard kind >= MM_H1 && kind <= MM_H6 else { return nil }
        return kind - MM_H1 + 1
    }
}

// The Rust callback borrows the payload. Copy it here, including the reader's
// plain text, before applying any of the UTF-16 ranges to AppKit.
final class Markdown {
    private(set) var text: String
    private(set) var spans: [Span] = []

    init(_ source: String, reading: Bool) {
        text = reading ? "" : source
        var utf8 = source
        utf8.withUTF8 { bytes in
            mm_paint(bytes.baseAddress, bytes.count, reading, Unmanaged.passUnretained(self).toOpaque()) {
                ptr, kind, start, len, data, count in
                let result = Unmanaged<Markdown>.fromOpaque(ptr!).takeUnretainedValue()
                let value = count == 0 ? "" : String(decoding: UnsafeBufferPointer(start: data, count: count), as: UTF8.self)
                if kind == MM_TEXT {
                    result.text = value
                } else {
                    result.spans.append(Span(kind: Int(kind), range: NSRange(location: start, length: len), value: value))
                }
            }
        }
    }
}

// Never hand arbitrary schemes from an untrusted document to Launch Services.
func webLink(_ value: String) -> URL? {
    guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return nil }
    if scheme == "mailto" && !url.path.isEmpty { return url }
    guard ["http", "https"].contains(scheme), let host = url.host, !host.isEmpty else { return nil }
    return url
}

struct Typography {
    let mode: Mode
    let scale: CGFloat

    var size: CGFloat {
        switch mode {
        case .write: return 17 * scale
        case .source: return 15 * scale
        case .read: return 20 * scale
        }
    }
    var font: NSFont {
        let system = NSFont.systemFont(ofSize: size)
        switch mode {
        case .write: return system
        case .source: return .monospacedSystemFont(ofSize: size, weight: .regular)
        case .read:
            let descriptor = system.fontDescriptor.withDesign(.serif) ?? system.fontDescriptor
            return NSFont(descriptor: descriptor, size: size) ?? system
        }
    }
    var paragraph: NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = size * (mode == .read ? 0.36 : 0.24)
        style.paragraphSpacing = mode == .read ? size * 0.84 : 0
        return style
    }
    var base: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: NSColor.textColor, .paragraphStyle: paragraph]
    }

    func apply(_ spans: [Span], to store: NSTextStorage) {
        // Reader spans close inside out. Apply block styles before inline
        // traits in both views so a heading can still contain italics or code.
        for span in spans {
            let r = span.range
            if let level = span.heading {
                let ratio: [CGFloat] = mode == .source ? [1.32, 1.2, 1.12, 1, 1, 1] : [1.9, 1.5, 1.27, 1.14, 1.06, 1]
                let pointSize = (size * ratio[level - 1]).rounded()
                let title: NSFont
                switch mode {
                case .source: title = .monospacedSystemFont(ofSize: pointSize, weight: .bold)
                case .write: title = .systemFont(ofSize: pointSize, weight: .bold)
                case .read:
                    let manager = NSFontManager.shared
                    title = manager.convert(manager.convert(font, toSize: pointSize), toHaveTrait: .boldFontMask)
                }
                let style = paragraph
                style.lineSpacing = scale * 3
                style.paragraphSpacingBefore = r.location == 0 ? 0 : size * (mode == .read ? 0.62 : 0.28)
                style.paragraphSpacing = mode == .read ? size * 0.6 : size * 0.24
                store.addAttributes([.font: title, .paragraphStyle: style], range: r)
            } else if span.kind == MM_QUOTE || span.kind == MM_ITEM {
                let style = paragraph
                if span.kind == MM_QUOTE {
                    style.headIndent = size * 1.25
                    style.firstLineHeadIndent = style.headIndent
                } else {
                    style.headIndent = size * 1.25
                    if mode == .read { style.paragraphSpacing = 7 * scale }
                }
                store.addAttribute(.paragraphStyle, value: style, range: r)
            }
        }
        for span in spans {
            let r = span.range
            switch span.kind {
            case MM_STRONG, MM_EMPHASIS:
                let trait: NSFontTraitMask = span.kind == MM_STRONG ? .boldFontMask : .italicFontMask
                store.enumerateAttribute(.font, in: r) { value, run, _ in
                    let f = NSFontManager.shared.convert(value as? NSFont ?? font, toHaveTrait: trait)
                    store.addAttribute(.font, value: f, range: run)
                }
            case MM_STRIKE:
                store.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: r)
            case MM_CODE, MM_BLOCK:
                let mono = NSFont.monospacedSystemFont(ofSize: mode == .source ? size : size * 0.88, weight: .regular)
                store.addAttributes([.font: mono, .backgroundColor: NSColor.quaternaryLabelColor], range: r)
            case MM_LINK:
                store.addAttributes([.foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue,
                                     .toolTip: span.value], range: r)
                if mode == .read, let url = webLink(span.value) {
                    store.addAttribute(.link, value: url, range: r)
                }
            default: break
            }
        }
    }
}
