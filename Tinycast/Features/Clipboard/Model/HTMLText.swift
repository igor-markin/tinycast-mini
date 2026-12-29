import Foundation

/// Reads copied HTML as text without WebKit, which would fetch the images the markup names.
enum HTMLText {
    static func text(from html: String) -> String {
        var reader = Reader(source: Array(html.unicodeScalars))
        return reader.read()
    }

    private static let unread: Set<String> = ["head", "style", "script", "title", "template"]
    private static let blocks: Set<String> = [
        "address", "article", "aside", "blockquote", "dd", "div", "dl", "dt", "figure", "footer",
        "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "li", "main", "nav", "ol", "p",
        "pre", "section", "table", "tr", "ul"
    ]
    private static let entities: [String: Unicode.Scalar] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}",
        "copy": "©", "reg": "®", "trade": "™", "hellip": "…", "mdash": "—", "ndash": "–",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»",
        "bull": "•", "middot": "·", "euro": "€", "pound": "£", "yen": "¥", "cent": "¢",
        "sect": "§", "deg": "°", "times": "×", "divide": "÷", "larr": "←", "rarr": "→",
        "shy": "\u{AD}", "lrm": "\u{200E}", "rlm": "\u{200F}", "zwj": "\u{200D}", "zwnj": "\u{200C}"
    ]
    private static let longestEntity = 10

    private struct Reader {
        let source: [Unicode.Scalar]
        var index = 0
        var output = String.UnicodeScalarView()
        var atLineStart = true
        var owesSpace = false
        var preformattedDepth = 0
        /// Tags already found to have no end, so broken markup is not searched to the end twice.
        var unclosed: Set<String> = []

        mutating func read() -> String {
            while index < source.count {
                if source[index] == "<", startsTag {
                    readTag()
                } else if source[index] == "&", let scalar = readEntity() {
                    append(scalar)
                } else {
                    appendSource(source[index])
                    index += 1
                }
            }
            return String(output)
        }

        private var startsTag: Bool {
            guard index + 1 < source.count else { return false }
            let next = source[index + 1]
            return next == "/" || next == "!" || next == "?" || next.properties.isAlphabetic
        }

        private mutating func readTag() {
            if matches("<!--", at: index) {
                index = position(of: "-->", from: index + 4).map { $0 + 3 } ?? source.count
                return
            }
            index += 1
            let closes = source[index] == "/"
            if closes { index += 1 }
            var name = ""
            while index < source.count, source[index].isASCII,
                source[index].properties.isAlphabetic || ("0"..."9").contains(source[index])
            {
                name.unicodeScalars.append(source[index])
                index += 1
            }
            skipAttributes()
            apply(name.lowercased(), closes: closes)
        }

        /// A quoted attribute may hold a `>` of its own.
        private mutating func skipAttributes() {
            var quote: Unicode.Scalar?
            while index < source.count {
                let scalar = source[index]
                index += 1
                if let open = quote {
                    if scalar == open { quote = nil }
                } else if scalar == "\"" || scalar == "'" {
                    quote = scalar
                } else if scalar == ">" {
                    return
                }
            }
        }

        private mutating func apply(_ name: String, closes: Bool) {
            if HTMLText.unread.contains(name) {
                guard !closes, !unclosed.contains(name) else { return }
                if let end = position(of: "</" + name, from: index) {
                    index = end
                } else {
                    unclosed.insert(name)
                }
            } else if name == "br" {
                breakLine()
            } else if name == "td" || name == "th" {
                if !closes, !atLineStart { append("\t") }
            } else if HTMLText.blocks.contains(name) {
                if !atLineStart { breakLine() }
                if name == "pre" { preformattedDepth = max(0, preformattedDepth + (closes ? -1 : 1)) }
            }
        }

        private mutating func readEntity() -> Unicode.Scalar? {
            let start = index + 1
            let limit = min(source.count, start + HTMLText.longestEntity)
            guard start < limit, let end = source[start..<limit].firstIndex(of: ";") else { return nil }
            let name = String(String.UnicodeScalarView(source[start..<end]))
            let scalar: Unicode.Scalar?
            if name.hasPrefix("#x") || name.hasPrefix("#X") {
                scalar = UInt32(name.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }
            } else if name.hasPrefix("#") {
                scalar = UInt32(name.dropFirst()).flatMap { Unicode.Scalar($0) }
            } else {
                scalar = HTMLText.entities[name]
            }
            if scalar != nil { index = end + 1 }
            return scalar
        }

        private mutating func appendSource(_ scalar: Unicode.Scalar) {
            guard [" ", "\n", "\t", "\r", "\u{0C}"].contains(scalar) else { return append(scalar) }
            guard preformattedDepth > 0 else {
                owesSpace = !atLineStart
                return
            }
            if scalar == "\n" { breakLine() } else if scalar != "\r" { append(scalar) }
        }

        private mutating func append(_ scalar: Unicode.Scalar) {
            if owesSpace, scalar != "\t" { output.append(" ") }
            owesSpace = false
            output.append(scalar)
            atLineStart = false
        }

        private mutating func breakLine() {
            output.append("\n")
            atLineStart = true
            owesSpace = false
        }

        private func position(of text: String, from start: Int) -> Int? {
            guard start < source.count else { return nil }
            return (start..<source.count).first { source[$0] == text.unicodeScalars.first && matches(text, at: $0) }
        }

        private func matches(_ text: String, at start: Int) -> Bool {
            var position = start
            for scalar in text.unicodeScalars {
                guard position < source.count,
                    source[position] == scalar
                        || source[position].properties.lowercaseMapping == String(scalar)
                else { return false }
                position += 1
            }
            return true
        }
    }
}
