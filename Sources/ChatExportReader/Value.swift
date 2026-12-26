// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Dates and text as exports write them.
enum Value {
    /// An ISO 8601 date, with or without fractional seconds.
    static func date(_ any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return (try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(s, strategy: Date.ISO8601FormatStyle()))
    }

    /// Seconds since 1970 as a number. A value outside years 1000 to 9999 is a damaged date, not a date: it is left out.
    static func epoch(_ any: Any?) -> Date? {
        guard !isTrueOrFalse(any) else { return nil }
        let seconds: Double
        if let d = any as? Double { seconds = d } else if let i = any as? Int { seconds = Double(i) } else { return nil }
        guard seconds.isFinite, seconds > -30_610_224_000, seconds < 253_402_300_799 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// A JSON `true` also answers to being the number 1, so its own type is asked for.
    private static func isTrueOrFalse(_ any: Any?) -> Bool {
        guard let any else { return false }
        return type(of: any) == Bool.self || (any as? NSNumber).map { String(cString: $0.objCType) == "c" } ?? false
    }

    static func nonEmpty(_ s: String?) -> String? { s.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } }

    /// The text of one message: its parts joined by a blank line and trimmed at both ends.
    static func text(_ parts: [String]) -> String { parts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines) }

    static func isPicture(fileName: String?, mimeType: String? = nil) -> Bool {
        if let mimeType { return mimeType.lowercased().hasPrefix("image/") }
        return ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tif", "tiff", "bmp", "svg", "avif"].contains(((fileName ?? "") as NSString).pathExtension.lowercased())
    }

    /// Whether a file's name says it holds writing and not code.
    static func isWriting(fileName: String) -> Bool { ["", "md", "markdown", "txt", "text", "rtf", "org", "rst", "fountain", "tex"].contains((fileName as NSString).pathExtension.lowercased()) }
}
