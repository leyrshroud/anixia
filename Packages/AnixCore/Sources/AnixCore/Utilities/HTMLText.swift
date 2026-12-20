import Foundation

/// Light-weight cleanup for the bits of HTML the Anixart API puts into plain-text fields
/// (release notes, descriptions, channel and collection texts): `<br>`, `<p>`, `<b>`, `<a>`,
/// entities such as `&quot;` or `&#171;`.
///
/// Only known HTML tags are removed, so user text like «I <3 it» or «a < b > c» survives.
public enum HTMLText {
    /// Tags the API is known to use. Anything else in angle brackets is treated as text.
    static let knownTags: Set<String> = [
        "a", "abbr", "b", "big", "blockquote", "br", "center", "code", "del", "div", "em",
        "font", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i", "ins", "li", "mark", "ol", "p",
        "pre", "q", "s", "small", "span", "strike", "strong", "sub", "sup", "u", "ul",
    ]

    /// One parsed piece of markup.
    public enum Token: Equatable, Sendable {
        case text(String)
        case lineBreak
        case paragraphBreak
        case listItem
        case tag(name: String, isClosing: Bool, href: URL?)
    }

    /// `true` when the string has a known tag or an entity worth decoding.
    public static func containsMarkup(_ input: String) -> Bool {
        guard input.contains("<") || input.contains("&") else { return false }
        return tokenize(input).contains { token in
            if case .text = token { return false }
            return true
        } || decodeEntities(input) != input
    }

    /// Plain text: line breaks kept, tags dropped, entities decoded, blank runs collapsed.
    public static func plain(_ input: String) -> String {
        guard input.contains("<") || input.contains("&") else {
            return input.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var output = ""
        for token in tokenize(input) {
            switch token {
            case .text(let text): output += text
            case .lineBreak: output += "\n"
            case .paragraphBreak: output += "\n\n"
            case .listItem: output += "\n• "
            case .tag: break
            }
        }
        return tidy(output)
    }

    /// Splits markup into text and structural tokens. Entities inside text are decoded.
    public static func tokenize(_ input: String) -> [Token] {
        let source = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard let regex = tagRegex else { return [.text(decodeEntities(source))] }

        var tokens: [Token] = []
        let ns = source as NSString
        var cursor = 0

        func appendText(_ raw: String) {
            guard !raw.isEmpty else { return }
            let decoded = decodeEntities(raw)
            if case .text(let previous)? = tokens.last {
                tokens[tokens.count - 1] = .text(previous + decoded)
            } else {
                tokens.append(.text(decoded))
            }
        }

        for match in regex.matches(in: source, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: match.range(at: 2)).lowercased()
            guard knownTags.contains(name) else { continue }

            if match.range.location > cursor {
                appendText(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            }
            cursor = match.range.location + match.range.length

            let isClosing = !ns.substring(with: match.range(at: 1)).isEmpty
            let attributes = match.range(at: 3).location == NSNotFound ? "" : ns.substring(with: match.range(at: 3))

            switch name {
            case "br":
                tokens.append(.lineBreak)
            case "p", "div", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "pre", "hr":
                if isClosing || name == "hr" { tokens.append(.paragraphBreak) } else if !tokens.isEmpty { tokens.append(.paragraphBreak) }
            case "li":
                if !isClosing { tokens.append(.listItem) }
            default:
                let href = (!isClosing && name == "a") ? hrefURL(in: attributes) : nil
                tokens.append(.tag(name: name, isClosing: isClosing, href: href))
            }
        }
        if cursor < ns.length {
            appendText(ns.substring(from: cursor))
        }
        return tokens
    }

    /// Decodes named and numeric (`&#171;`, `&#xAB;`) entities.
    public static func decodeEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        guard let regex = entityRegex else { return input }
        let ns = input as NSString
        var output = ""
        var cursor = 0
        for match in regex.matches(in: input, range: NSRange(location: 0, length: ns.length)) {
            let body = ns.substring(with: match.range(at: 1))
            guard let replacement = entityValue(body) else { continue }
            output += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            output += replacement
            cursor = match.range.location + match.range.length
        }
        output += ns.substring(from: cursor)
        return output
    }

    /// Trims every line, keeps at most one empty line in a row.
    public static func tidy(_ text: String) -> String {
        var lines: [String] = []
        var previousEmpty = false
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.replacingOccurrences(of: "\u{00A0}", with: " ")
                .trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !previousEmpty && !lines.isEmpty { lines.append("") }
                previousEmpty = true
            } else {
                lines.append(line)
                previousEmpty = false
            }
        }
        while lines.last == "" { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    // MARK: - Private

    private static let tagRegex = try? NSRegularExpression(
        pattern: #"<(/?)([a-zA-Z][a-zA-Z0-9]*)((?:\s+[^<>]*?)?)\s*/?>"#
    )

    private static let entityRegex = try? NSRegularExpression(
        pattern: #"&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z][a-zA-Z0-9]{1,15});"#
    )

    private static let namedEntities: [String: String] = [
        "nbsp": "\u{00A0}", "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
        "laquo": "«", "raquo": "»", "mdash": "—", "ndash": "–", "hellip": "…", "bull": "•",
        "middot": "·", "copy": "©", "reg": "®", "trade": "™", "deg": "°", "times": "×",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "bdquo": "„", "minus": "−",
        "shy": "",
    ]

    private static func entityValue(_ body: String) -> String? {
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value: UInt32?
            if digits.first == "x" || digits.first == "X" {
                value = UInt32(digits.dropFirst(), radix: 16)
            } else {
                value = UInt32(digits, radix: 10)
            }
            guard let value, let scalar = Unicode.Scalar(value) else { return nil }
            return String(Character(scalar))
        }
        return namedEntities[body] ?? namedEntities[body.lowercased()]
    }

    private static func hrefURL(in attributes: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: #"href\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#, options: .caseInsensitive) else {
            return nil
        }
        let ns = attributes as NSString
        guard let match = regex.firstMatch(in: attributes, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        for group in 1...3 where match.range(at: group).location != NSNotFound {
            let raw = decodeEntities(ns.substring(with: match.range(at: group)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: raw), url.scheme != nil {
                return url
            }
            return URL(string: raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw)
        }
        return nil
    }
}
