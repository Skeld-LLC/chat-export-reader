// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ChatExportReader

@Suite struct HalfCharacters {
    private func file(_ text: String) -> Data { Data(#"[{"uuid":"good","chat_messages":[{"sender":"human","text":"fine"}]},{"uuid":"bad","chat_messages":[{"sender":"human","text":"\#(text)"}]}]"#.utf8) }

    @Test(arguments: [#"cut \ud83d here"#, #"cut \udd25 here"#, #"cut \uD83D here"#]) func halfAnEmojiDoesNotCostTheFile(text: String) throws {
        let r = try ChatExport.read(json: file(text))
        #expect(r.conversations.map(\.texts) == [["fine"], ["cut \u{FFFD} here"]])
        #expect(r.repairedCharacters == 1)
        #expect(r.conversations.map(\.warnings) == [[], [.charactersReplaced]])
    }

    @Test func rawHalvesAreRepairedToo() throws {
        var data = file("cut @ here")
        let place = try #require(data.firstIndex(of: UInt8(ascii: "@")))
        data.replaceSubrange(place...place, with: [0xED, 0xA0, 0xBD])
        #expect(try ChatExport.read(json: data).conversations[1].texts == ["cut \u{FFFD} here"])
    }

    @Test func wholeCharactersAndBackslashesAreLeftAlone() throws {
        let r = try ChatExport.read(json: file(#"\ud83d\udd25 \\ud83d \ud83d \" \u00e9 \n end"#))
        #expect(r.conversations[1].texts == ["🔥 \\ud83d \u{FFFD} \" é \n end"] && r.repairedCharacters == 1)
        let whole = try ChatExport.read(json: file(#"\ud83d\udd25 \\ud83d"#))
        #expect(whole.conversations[1].texts == ["🔥 \\ud83d"] && whole.repairedCharacters == 0 && whole.conversations[1].warnings.isEmpty)
    }

    @Test func aReplacementCharacterThatWasAlwaysThereIsNoDamage() throws {
        let r = try ChatExport.read(json: file("was \u{FFFD} here"))
        #expect(r.conversations[1].texts == ["was \u{FFFD} here"] && r.repairedCharacters == 0 && r.conversations[1].warnings.isEmpty)
    }

    @Test func aCutFileIsStillNotJSON() {
        for text in [#"[{"uuid":"a","text":"\ud83d"#, #"[{"uuid":"\ud8"#, "[\"\\"] { #expect(throws: ChatExport.FileProblem.notJSON) { try ChatExport.read(json: Data(text.utf8)) } }
    }

    @Test func aByteOrderMarkAndANulAreRead() throws {
        #expect(try ChatExport.read(json: Data([0xEF, 0xBB, 0xBF]) + file("x")).conversations.count == 2)
        #expect(try ChatExport.read(json: file(#"a\u0000b"#)).conversations[1].texts == ["a\0b"])
    }
}

@Suite struct SplitExports {
    private func part(_ ids: String...) throws -> Data { try json(ids.map { Claude.chat([Claude.message("1", after: Claude.root, "human", [Claude.text($0)])], ["uuid": $0]) }) }

    @Test func thePartsAreFoundInOrder() {
        let names = ["export/user.json", "export/conversations-10.json", "export/Conversations-2.json", "__MACOSX/export/conversations-2.json", "export/._conversations-2.json", "conversations.html",
                     "export/conversations-000.json", "projects/conversation.json", "shared_conversations.json"]
        #expect(ChatExport.conversationFiles(among: names, path: { $0 }) == ["export/conversations-000.json", "export/Conversations-2.json", "export/conversations-10.json"])
        #expect(ChatExport.conversationFiles(among: ["conversations.json", "users.json"], path: { $0 }) == ["conversations.json"])
    }

    @Test func thePartsAreReadAsOneAndADamagedOneIsNamed() throws {
        let files: [(String, Data?)] = [("0", try part("a", "b")), ("1", Data("cut".utf8)), ("2", Data("[]".utf8)), ("3", nil), ("4", try json([["uuid": "x"], ["chat_messages": []]]) ), ("5", try part("c"))]
        let r = try ChatExport.read(files: files, path: \.0, load: \.1)
        #expect(r.conversations.map(\.id) == ["a", "b", "c"] && r.entries == 5)
        #expect(r.skippedFiles == [.init(path: "1", problem: .notJSON), .init(path: "3", problem: .couldNotBeOpened)])
        #expect(r.skipped.map(\.problem) == [.noMessages, .noID])
    }

    @Test func whenNoPartCanBeReadTheFirstRealProblemIsThrown() {
        #expect(throws: ChatExport.FileProblem.notJSON) { try ChatExport.read(files: ["[]", "cut", "{}"], path: { $0 }, load: { Data($0.utf8) }) }
        #expect(throws: ChatExport.FileProblem.empty) { try ChatExport.read(files: ["[]", "[]"], path: { $0 }, load: { Data($0.utf8) }) }
        #expect(throws: ChatExport.FileProblem.notAnExport) { try ChatExport.read(files: [String](), path: { $0 }, load: { Data($0.utf8) }) }
    }

    @Test func progressCountsFilesWhenThereAreSeveralAndACancelStopsInsideOne() throws {
        final class Count: @unchecked Sendable { var begun: [Int] = []; var before = 0; var after = 0 }
        struct Stop: Error {}
        let two = [try part("a", "b", "c"), try part("d")], count = Count(), single = Count(), stopping = Count()
        _ = try ChatExport.read(files: two, path: { _ in "" }, progress: .init(begin: { count.begun.append($0) }, afterEach: { count.after += 1 }), load: { $0 })
        #expect(count.begun == [2] && count.after == 2)
        _ = try ChatExport.read(files: [two[0]], path: { _ in "" }, progress: .init(begin: { single.begun.append($0) }, afterEach: { single.after += 1 }), load: { $0 })
        #expect(single.begun == [3] && single.after == 3)
        #expect(throws: Stop.self) { try ChatExport.read(files: two, path: { _ in "" }, progress: .init(beforeEach: { stopping.before += 1; if stopping.before == 3 { throw Stop() } }), load: { $0 }) }
        struct Broken: Error {}
        #expect(throws: Broken.self) { try ChatExport.read(files: two, path: { _ in "" }, load: { _ in throw Broken() }) }
    }
}

@Suite struct MixedFiles {
    @Test func eachConversationIsReadAsItsOwnService() throws {
        let r = try ChatExport.read(json: json([Claude.chat([Claude.message("1", after: Claude.root, "human", [Claude.text("hi")])]), GPT.chat([GPT.node("u", after: nil, "user", GPT.text("Q"))], current: "u"), ["hello": 1]]))
        #expect(r.flavour == .claude && r.conversations.map(\.flavour) == [.claude, .chatgpt] && r.conversations.map(\.texts) == [["hi"], ["Q"]])
        #expect(r.skipped.map(\.problem) == [.noMessages])
    }
}
