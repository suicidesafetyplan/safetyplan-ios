import Foundation

/// Turns a number as people write it into one a phone can dial, and builds the links.
/// The rules are shared with the Android app: `shared/fixtures/phone-numbers.json`.
nonisolated enum PhoneNumber {

    /// The digits to dial, with a leading + if there was one. Nil when there is nothing safe to call:
    /// show the number as written and let people copy it.
    ///
    /// - Digits of any script become 0–9. Spaces, dashes, brackets and other marks are dropped.
    /// - After the first digit, a letter, `#`, `,`, `;` or `*` ends the number (an extension).
    /// - A number spelled with letters is dialed in full ("1-800-273-TALK", "1300 MHCALL").
    /// - "(0)" is dropped from an international number ("+44 (0)20 …").
    /// - A number that starts with `*` or `#` is a phone code. Without its star it would call someone else.
    /// - More than 15 digits are two numbers, not one.
    static func dial(_ written: String?) -> String? {
        parse(written)?.dial
    }

    private struct Parsed {
        var dial: String
        /// What follows the number, such as "x204".
        var rest: String
    }

    private static func parse(_ written: String?) -> Parsed? {
        guard let written else { return nil }
        let scalars = Array(written.unicodeScalars)
        guard let start = scalars.firstIndex(where: { digit($0) != nil || isPlus($0) }) else { return nil }
        for index in scalars.indices.prefix(start) where scalars[index] == "*" || scalars[index] == "#" {
            if index + 1 < scalars.count, digit(scalars[index + 1]) != nil { return nil }
        }

        var number = scalars[start...].map { scalar in digit(scalar).map { Unicode.Scalar(UInt8(48 + $0)) } ?? scalar }
        if isPlus(number[0]) || number.starts(with: ["0", "0"]) {
            while let zero = number.indices.first(where: { number[$0...].starts(with: ["(", "0", ")"]) }) {
                number.removeSubrange(zero..<zero + 3)
            }
        }

        if let spelled = spelledNumber(number) { return spelled }

        var dial = "", digits = 0, end = number.count
        for (index, scalar) in number.enumerated() {
            if ("0"..."9").contains(scalar) {
                dial.unicodeScalars.append(scalar)
                digits += 1
            } else if isPlus(scalar) {
                if dial.isEmpty { dial = "+" }
            } else if digits > 0, "#*,;".unicodeScalars.contains(scalar) || isLetter(scalar) {
                end = index
                break
            }
        }
        // Words with a stray digit ("flat 4") are a note. "15" and "911" alone are numbers.
        guard digits >= (scalars.contains(where: isLetter) ? 3 : 1), !isTooLong(dial) else { return nil }
        var rest = String.UnicodeScalarView()
        rest.append(contentsOf: number[end...])
        return Parsed(dial: dial, rest: String(rest))
    }

    /// Longer than any number in the world: two numbers in one field. Together they would call someone else.
    private static func isTooLong(_ dial: String) -> Bool {
        let prefix = ["+", "00", "011"].first(where: dial.hasPrefix) ?? ""
        return dial.count - prefix.count > 15
    }

    /// A number partly written in letters, as on a phone's keypad. Only where the letters must be part of the number:
    /// after a free-call prefix with most of the number still missing, or as the last four of a US-style number
    /// ("212-555-HELP"). Anything else after the digits is a word or an extension.
    private static func spelledNumber(_ number: [Unicode.Scalar]) -> Parsed? {
        // The number without its spaces, dashes, dots and brackets, and where each character came from.
        var compact = "", places: [Int] = []
        for (index, scalar) in number.enumerated() {
            if scalar.isASCII, scalar.properties.isAlphabetic || digit(scalar) != nil || (scalar == "+" && index == 0) {
                compact.unicodeScalars.append(scalar)
                places.append(index)
            } else if !(scalar.properties.isWhitespace || scalar.properties.generalCategory == .dashPunctuation
                        || ".()/".unicodeScalars.contains(scalar)) {
                break
            }
        }
        compact = compact.uppercased()

        var length = 0
        if let prefix = compact.firstMatch(of: /^(?:(?:\+?1|001)?8(?:00|33|44|55|66|77|88)|0800|0808|0508|1300)/) {
            let word = compact[prefix.range.upperBound...].prefix(7)
            if word.count >= 6, word.filter(\.isLetter).count >= 4, word.prefix(while: \.isNumber).count <= 3,
               word.firstMatch(of: /^[0-9]*(?:X|EXT)[0-9]/) == nil {
                length = prefix.output.count + word.count
            }
        }
        if length == 0 {
            var text = String.UnicodeScalarView()
            text.append(contentsOf: number)
            let usStyle = /^(?:\+?1[-. ]?)?\(?[2-9][0-9]{2}\)?[-. ]?[0-9]{3}[-.][A-Z]{4}(?![A-Za-z0-9])/
            if let match = String(text).firstMatch(of: usStyle) {
                length = match.output.filter { $0.isLetter || $0.isNumber || $0 == "+" }.count
            }
        }
        guard length > 0 else { return nil }

        let keys: [Character: Character] = Dictionary(uniqueKeysWithValues: zip(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "22233344455566677778889999"))
        var rest = String.UnicodeScalarView()
        rest.append(contentsOf: number[(places[length - 1] + 1)...])
        return Parsed(dial: String(compact.prefix(length).map { keys[$0] ?? $0 }), rest: String(rest))
    }

    private static func digit(_ scalar: Unicode.Scalar) -> Int? {
        guard scalar.properties.numericType == .decimal, let value = scalar.properties.numericValue else { return nil }
        return Int(value)
    }

    private static func isPlus(_ scalar: Unicode.Scalar) -> Bool { scalar == "+" || scalar == "\u{FF0B}" }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }

    /// Whether two written numbers are the same one: the same digits and the same extension.
    /// Numbers that can't be dialed are compared as text.
    static func isSame(_ first: String?, _ second: String?) -> Bool { key(first) == key(second) }

    private static func key(_ written: String?) -> String {
        guard let parsed = parse(written) else { return "text:" + PlanText.key(written ?? "") }
        return parsed.dial + "|" + PlanText.key(parsed.rest)
    }

    // MARK: Links

    /// `tel:` link for a number as written.
    static func callURL(_ written: String?) -> URL? { dial(written).flatMap { callURL(dial: $0) } }

    /// `sms:` link for a number as written.
    static func textURL(_ written: String?) -> URL? { dial(written).flatMap { textURL(dial: $0, message: nil) } }

    /// `tel:` link for digits that are already clean, as in the hotline file.
    static func callURL(dial: String) -> URL? { URL(string: "tel:" + dial) }

    /// `sms:` link, with the word a service asks for already typed. People press Send themselves.
    /// "?&body=" is the one spelling that every version of Messages reads.
    static func textURL(dial: String, message: String?) -> URL? {
        guard let message, !message.isEmpty else { return URL(string: "sms:" + dial) }
        guard let body = message.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "sms:\(dial)?&body=\(body)")
    }

    /// WhatsApp chat link. WhatsApp wants the country code and no plus.
    static func whatsAppURL(dial: String, message: String?) -> URL? {
        var link = "https://wa.me/" + dial.filter { $0 != "+" }
        if let message, !message.isEmpty, let text = message.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
            link += "?text=" + text
        }
        return URL(string: link)
    }
}
