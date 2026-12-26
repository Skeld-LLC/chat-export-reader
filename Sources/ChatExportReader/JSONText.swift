// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Parsing, with one repair. Exports can hold half a character: an emoji is two halves in JSON, and a service that cuts a text by length can cut
/// between them. Foundation's JSON reader does not accept the half, so one cut emoji would cost every conversation in the file.
enum JSONText {
    /// The parsed value and how many half characters were replaced with U+FFFD to get it (0 for almost every file, which is parsed as it is).
    static func parse(_ data: Data) throws -> (object: Any, repaired: Int) {
        if let object = try? JSONSerialization.jsonObject(with: data) { return (object, 0) }
        let (fixed, count) = replacingHalfCharacters(in: data)
        guard count > 0, let object = try? JSONSerialization.jsonObject(with: fixed) else { throw ChatExport.FileProblem.notJSON }
        return (object, count)
    }

    /// Replaces `\ud83d` without its other half, and the same half written as raw bytes, with U+FFFD. Both replacements are as long as what they
    /// replace, so nothing moves.
    static func replacingHalfCharacters(in data: Data) -> (Data, Int) {
        var bytes = [UInt8](data)
        var count = 0
        var i = 0
        while i < bytes.count {
            if bytes[i] == UInt8(ascii: "\\") {
                guard let unit = escapedUnit(bytes, at: i) else { i += 2; continue }          // \n, \" and a literal backslash are two bytes
                if (0xD800..<0xDC00).contains(unit), let next = escapedUnit(bytes, at: i + 6), (0xDC00..<0xE000).contains(next) { i += 12; continue }
                if (0xD800..<0xE000).contains(unit) { bytes.replaceSubrange(i..<(i + 6), with: Array(#"\ufffd"#.utf8)); count += 1 }
                i += 6
            } else if bytes[i] == 0xED, i + 2 < bytes.count, (0xA0...0xBF).contains(bytes[i + 1]), (0x80...0xBF).contains(bytes[i + 2]) {
                bytes[i] = 0xEF; bytes[i + 1] = 0xBF; bytes[i + 2] = 0xBD
                count += 1
                i += 3
            } else { i += 1 }
        }
        return (Data(bytes), count)
    }

    /// The value of a `\uXXXX` that starts at `i`.
    private static func escapedUnit(_ bytes: [UInt8], at i: Int) -> UInt32? {
        guard i + 5 < bytes.count, bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") else { return nil }
        var value: UInt32 = 0
        for byte in bytes[(i + 2)...(i + 5)] {
            guard let digit = Character(UnicodeScalar(byte)).hexDigitValue else { return nil }
            value = value << 4 | UInt32(digit)
        }
        return value
    }
}
