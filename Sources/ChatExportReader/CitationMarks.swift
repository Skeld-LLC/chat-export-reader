// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// ChatGPT writes codes into its answers that its own app turns into links, names and small panels: `\u{E200}cite\u{E202}turn0search3\u{E201}`, and
/// in older chats `【11†source】`. In a text read anywhere else they are noise in the middle of a sentence, so they are taken out and counted.
/// Where a code stands for words that were on screen (a place's name, a link's label), the words stay.
enum CitationMarks {
    private static let open: UnicodeScalar = "\u{E200}", close: UnicodeScalar = "\u{E201}", separator: UnicodeScalar = "\u{E202}"
    private static let oldOpen: UnicodeScalar = "【", oldClose: UnicodeScalar = "】", oldSeparator: UnicodeScalar = "†"

    static func removed(from text: String, tally: inout Tally) -> String {
        guard text.unicodeScalars.contains(where: { (0xE200...0xE204).contains($0.value) || $0 == oldOpen }) else { return text }
        let scalars = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        var i = 0
        while i < scalars.count {
            switch scalars[i] {
            case open:
                guard let end = scalars[(i + 1)...].firstIndex(where: { $0 == close || $0 == open }), scalars[end] == close else { result.append(scalars[i]); i += 1; continue }
                let words = words(for: scalars[(i + 1)..<end], tally: &tally)
                i = end + 1
                if words.isEmpty { mendGap(&result, before: scalars[i...]) } else { result.append(contentsOf: words.unicodeScalars) }
            case "\u{E203}", "\u{E204}":                      // around words a citation is about
                i += 1
            case oldOpen:
                guard let end = scalars[(i + 1)...].prefix(100).firstIndex(of: oldClose), isOldMark(scalars[(i + 1)..<end]) else { result.append(scalars[i]); i += 1; continue }
                tally.add(.citation)
                i = end + 1
                mendGap(&result, before: scalars[i...])
            default:
                result.append(scalars[i])
                i += 1
            }
        }
        return String(result)
    }

    /// `11†source` or `4:0†draft.docx`.
    private static func isOldMark(_ inside: ArraySlice<UnicodeScalar>) -> Bool {
        guard let dagger = inside.firstIndex(of: oldSeparator), dagger > inside.startIndex else { return false }
        return inside[..<dagger].allSatisfy { ("0"..."9").contains($0) || $0 == ":" }
    }

    /// The words a code stands for, empty when it stands for none.
    private static func words(for inside: ArraySlice<UnicodeScalar>, tally: inout Tally) -> String {
        let pieces = inside.split(separator: separator, omittingEmptySubsequences: true).map { String(String.UnicodeScalarView($0)) }
        let payload = pieces.dropFirst()
        switch pieces.first ?? "" {
        case "cite", "filecite", "navlist":
            tally.add(.citation)
        case "entity":                                        // ["city","Paris","capital of France"]
            if let list = payload.first.flatMap({ try? JSONSerialization.jsonObject(with: Data($0.utf8)) }) as? [Any], list.count > 1, let name = list[1] as? String { return name }
            tally.add(.unknownContent, name: "entity")
        case "url", "link":
            guard let label = payload.first else { return "" }
            if let address = payload.dropFirst().last, address.hasPrefix("http") { return "[\(label)](\(address))" }
            tally.add(.citation)
            return label
        case "image_group":
            tally.add(.picture)
        case let other:
            tally.add(.unknownContent, name: other)
        }
        return ""
    }

    /// Mends the text around a code that was taken out. `at six ‹code›.` becomes `at six.`: the space in front goes when what follows brings its own, or closes the sentence or a bracket. In front of a
    /// word, an opening quote or a dash it stays, and in front of another code it is that one's to close. Where the code was all that stood between two
    /// words, a space takes its place.
    private static func mendGap(_ result: inout String.UnicodeScalarView, before rest: ArraySlice<UnicodeScalar>) {
        guard let last = result.last else { return }
        guard last == " " else {
            if let next = rest.first, isInAWord(next), isInAWord(last) || closing.contains(last) || last.properties.generalCategory == .closePunctuation { result.append(" ") }
            return
        }
        // A quote or an emphasis mark opens or closes, and which one shows only behind it.
        guard let next = rest.first(where: { !["\u{E203}", "\u{E204}"].contains($0) && !canOpenOrClose($0) }) else { result.removeLast(); return }
        if next.properties.isWhitespace || next.properties.generalCategory == .closePunctuation || closing.contains(next) { result.removeLast() }
    }

    private static let closing: Set<UnicodeScalar> = [".", ",", ";", ":", "!", "?", "…", "。", "、", "，", "．", "；", "：", "！", "？"]

    /// A letter or a number, in a script that puts spaces between words.
    private static func isInAWord(_ scalar: UnicodeScalar) -> Bool { scalar.properties.isCased || scalar.properties.generalCategory == .decimalNumber }

    private static func canOpenOrClose(_ scalar: UnicodeScalar) -> Bool {
        [.initialPunctuation, .finalPunctuation].contains(scalar.properties.generalCategory) || ["\"", "'", "*", "_", "~", "`"].contains(scalar)
    }
}
