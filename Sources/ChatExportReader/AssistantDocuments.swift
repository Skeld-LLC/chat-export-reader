// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Follows the documents an assistant writes and changes through one conversation. The export holds each step, never the result, so the steps
/// are applied in order. A change that cannot be applied leaves the text as it was, and is counted on the document and in the tally.
struct AssistantDocuments {
    /// The message a step came with.
    struct Moment { var messageID: String?; var date: Date? }

    private var documents: [String: ChatExport.AssistantDocument] = [:]
    private var order: [String] = []
    /// The document written or changed last: ChatGPT's changes do not say which document they are for.
    private(set) var latest: String?
    /// How many times something was written or changed, or should have been.
    private(set) var steps = 0

    /// Documents that hold text, in the order they were started.
    var list: [ChatExport.AssistantDocument] { order.compactMap { documents[$0] }.filter { Value.nonEmpty($0.text) != nil } }

    func contains(_ id: String) -> Bool { documents[id] != nil }

    /// A new document, or a new version of the whole text of one that exists.
    mutating func write(id: String, title: String?, type: String?, isCode: Bool, text: String, at moment: Moment) {
        latest = id
        steps += 1
        guard var document = documents[id] else {
            order.append(id)
            documents[id] = ChatExport.AssistantDocument(id: id, title: Value.nonEmpty(title), type: type, isCode: isCode, text: text, messageID: moment.messageID, date: moment.date)
            return
        }
        document.title = Value.nonEmpty(title) ?? document.title
        if let type { document.type = type; document.isCode = isCode }
        document.text = text
        document.versions += 1
        document.messageID = moment.messageID; document.date = moment.date
        documents[id] = document
    }

    /// One step made of changes to parts of the text. Each change returns the new text, or nil when it does not fit the text it finds.
    mutating func change(id: String?, title: String? = nil, at moment: Moment, tally: inout Tally, _ changes: [(String) -> String?]) {
        steps += 1
        guard let id, var document = documents[id] else { return tally.add(.documentChange, max(changes.count, 1), name: Value.nonEmpty(title)) }
        latest = id
        document.title = Value.nonEmpty(title) ?? document.title
        var applied = 0
        for change in changes {
            if let text = change(document.text) { document.text = text; applied += 1 }
        }
        if applied > 0 { document.versions += 1; document.messageID = moment.messageID; document.date = moment.date }
        let failed = max(changes.count, 1) - applied
        document.changesNotApplied += failed
        tally.add(.documentChange, failed, name: document.title)
        documents[id] = document
    }
}

/// The two ways an assistant changes part of a text.
enum TextChange {
    /// Claude: exact words, replaced where they are found.
    static func words(_ old: String?, with new: String?, everywhere: Bool, in text: String) -> String? {
        guard let old, let new, !old.isEmpty, let found = text.range(of: old, options: .literal) else { return nil }
        return everywhere ? text.replacingOccurrences(of: old, with: new, options: .literal) : text.replacingCharacters(in: found, with: new)
    }

    /// ChatGPT: a search pattern and what to put in its place. OpenAI does not say how they are written. They are read as Python's, so `\1`, `\g<1>`
    /// and `\g<name>` stand for a part of what was found, and `$1` is a price.
    static func pattern(_ pattern: String?, with replacement: String?, everywhere: Bool, in text: String) -> String? {
        guard let pattern, let replacement, !pattern.isEmpty else { return nil }
        // The usual change: the whole text, written again.
        if [".*", "^.*$", #"[\s\S]*"#, #"^[\s\S]*$"#, "(?s).*", "(?s)^.*$"].contains(pattern) { return replacement }
        guard let expression = try? NSRegularExpression(pattern: inFoundationsDialect(pattern)) else {
            return words(pattern, with: replacement, everywhere: everywhere, in: text)              // plain words that are no valid pattern
        }
        var matches: [NSTextCheckingResult] = []
        // A pattern can take longer than anyone would wait. The expression reports as it searches; after that many reports it is given up.
        var reports = 0
        expression.enumerateMatches(in: text, options: .reportProgress, range: NSRange(text.startIndex..., in: text)) { match, flags, stop in
            if let match { matches.append(match); if !everywhere { stop.pointee = true } }
            else if flags.contains(.progress) { reports += 1; if reports > longestSearch { matches = []; stop.pointee = true } }
        }
        guard !matches.isEmpty else { return nil }
        let result = NSMutableString(string: text)
        for match in matches.reversed() { result.replaceCharacters(in: match.range, with: filled(replacement, from: match, of: text, pattern: pattern)) }
        return result as String
    }

    static let longestSearch = 2_000

    /// Python writes a named part `(?P<name>…)` and names it again as `(?P=name)`.
    private static func inFoundationsDialect(_ pattern: String) -> String {
        pattern.replacingOccurrences(of: "(?P<", with: "(?<").replacingOccurrences(of: #"\(\?P=(\w+)\)"#, with: #"\\k<$1>"#, options: .regularExpression)
    }

    private static let reference = try! NSRegularExpression(pattern: #"\\g<(\w+)>|\\([1-9]\d?)"#)

    private static func filled(_ replacement: String, from match: NSTextCheckingResult, of text: String, pattern: String) -> String {
        let whole = replacement as NSString
        let result = NSMutableString(string: replacement)
        for found in reference.matches(in: replacement, range: NSRange(location: 0, length: whole.length)).reversed() {
            guard let named = (1...2).map({ found.range(at: $0) }).first(where: { $0.location != NSNotFound }) else { continue }
            let name = whole.substring(with: named)
            let range: NSRange
            if let group = Int(name) {
                guard group < match.numberOfRanges else { continue }                                // not a part of this pattern: the characters are meant
                range = match.range(at: group)
            } else {
                guard pattern.contains("(?P<\(name)>") || pattern.contains("(?<\(name)>") else { continue }
                range = match.range(withName: name)
            }
            result.replaceCharacters(in: found.range, with: range.location == NSNotFound ? "" : (text as NSString).substring(with: range))
        }
        return result as String
    }
}
