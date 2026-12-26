// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ChatExportReader

@Suite struct ClaudeVersions {
    private let edited: [Any] = [
        Claude.message("1", after: Claude.root, "human", [Claude.text("Make Ines the villain.")], at: "2026-11-02T08:00:00Z"),
        Claude.message("2", after: "1", "assistant", [Claude.text("Ines burned the lamps.")], at: "2026-11-02T08:01:00Z"),
        Claude.message("3", after: Claude.root, "human", [Claude.text("Make Tomas the villain.")], at: "2026-11-02T08:02:00Z"),
        Claude.message("4", after: "3", "assistant", [Claude.text("Tomas burned the lamps.")], at: "2026-11-02T08:03:00Z"),
    ]

    @Test func anEditedQuestionIsReadAsItWasLastAsked() throws {
        let c = try readOne(Claude.chat(edited))
        #expect(c.texts == ["Make Tomas the villain.", "Tomas burned the lamps."])
        #expect(c.turns.map(\.messageNumber) == [3, 4] && c.turns.map(\.messageID) == ["3", "4"])
        #expect(c.report == ["otherVersion 2"])
        #expect(c.warnings.isEmpty && !c.mayBeIncomplete)
    }

    @Test func theNewestAnswerCountsAndNotTheLastInTheFile() throws {
        let c = try readOne(Claude.chat([edited[0], Claude.message("late", after: "1", "assistant", [Claude.text("The newest answer.")], at: "2026-11-02T09:00:00Z"), edited[1]]))
        #expect(c.texts == ["Make Ines the villain.", "The newest answer."])
    }

    @Test func anExportThatNamesTheLastMessageShownIsBelieved() throws {
        #expect(try readOne(Claude.chat(edited, ["current_leaf_message_uuid": "2"])).texts == ["Make Ines the villain.", "Ines burned the lamps."])
        let wrong = try readOne(Claude.chat(edited, ["current_leaf_message_uuid": "gone"]))
        #expect(wrong.texts == ["Make Tomas the villain.", "Tomas burned the lamps."] && wrong.warnings == [.endingGuessed])
    }

    @Test func exportsWithoutLinksAreReadInTheirOrder() throws {
        let c = try readOne(Claude.chat((1...4).map { Claude.message("\($0)", after: nil, $0 % 2 == 1 ? "human" : "assistant", [Claude.text("line \($0)")]) }))
        #expect(c.texts == ["line 1", "line 2", "line 3", "line 4"])
        #expect(c.leftOut.isEmpty && c.warnings.isEmpty)
    }

    @Test func aChatContinuedAfterLinksCameInKeepsItsOldPart() throws {
        let c = try readOne(Claude.chat([Claude.message("1", after: nil, "human", [Claude.text("old question")]), Claude.message("2", after: nil, "assistant", [Claude.text("old answer")]),
                                         Claude.message("3", after: "2", "human", [Claude.text("new question")], at: "2026-11-03T08:00:00Z")]))
        #expect(c.texts == ["old question", "old answer", "new question"])
    }

    @Test func aMissingMessageInTheMiddleIsBridgedAndSaid() throws {
        let c = try readOne(Claude.chat([edited[0], edited[1], Claude.message("5", after: "lost", "human", [Claude.text("Later.")], at: "2026-11-02T09:00:00Z")]))
        #expect(c.texts == ["Make Ines the villain.", "Ines burned the lamps.", "Later."])
        #expect(c.warnings == [.messageMissing] && c.mayBeIncomplete)
    }

    @Test func anEditRightAfterAMissingMessageIsStillAnEdit() throws {
        let c = try readOne(Claude.chat([
            Claude.message("1", after: Claude.root, "human", [Claude.text("Q")]), NSNull(),
            Claude.message("3", after: "lost", "human", [Claude.text("Make Ines the villain.")]), Claude.message("4", after: "3", "assistant", [Claude.text("Ines burned the lamps.")]),
            Claude.message("5", after: "lost", "human", [Claude.text("Make Tomas the villain.")]), Claude.message("6", after: "5", "assistant", [Claude.text("Tomas burned the lamps.")], at: "2026-11-02T09:00:00Z"),
        ]))
        #expect(c.texts == ["Q", "Make Tomas the villain.", "Tomas burned the lamps."])
        #expect(c.report == ["unreadableMessage 1", "otherVersion 2"] && c.warnings == [.messageMissing])
    }

    @Test func anEmptyLinkInTheMiddleIsBridgedAndSaid() throws {
        let cut: [String: Any] = Claude.message("3", after: nil, "human", [Claude.text("Later.")], at: "2026-11-02T09:00:00Z", ["parent_message_uuid": NSNull()])
        let c = try readOne(Claude.chat([edited[0], edited[1], cut]))
        #expect(c.texts == ["Make Ines the villain.", "Ines burned the lamps.", "Later."] && c.warnings == [.messageMissing])
        // Where the first message has an empty link as well, that is how the export writes a first message, and the two are versions of it.
        let first = try readOne(Claude.chat([Claude.message("1", after: nil, "human", [Claude.text("Sooner.")], ["parent_message_uuid": NSNull()]), Claude.message("2", after: "1", "assistant", [Claude.text("Yes.")]), cut]))
        #expect(first.texts == ["Later."] && first.report == ["otherVersion 2"] && first.warnings.isEmpty)
    }

    @Test func aReplacedMessageWithoutWordsIsCountedToo() throws {
        func answer(_ id: String, _ content: [Any], _ extra: [String: Any] = [:]) -> [String: Any] { Claude.message(id, after: "q", "assistant", content, extra) }
        let c = try readOne(Claude.chat([
            Claude.message("q", after: Claude.root, "human", [Claude.text("Write chapter one.")]),
            answer("artifact", [Claude.tool("artifacts", ["command": "create", "id": "ch1", "type": "text/markdown", "content": "The tide was out."])]),
            answer("change", [Claude.tool("artifacts", ["command": "update", "id": "ch0", "old_str": "a", "new_str": "b"])]), answer("picture", [["type": "image"]]),
            answer("search", [["type": "thinking"], Claude.tool("web_search", [:])]), answer("nothing", []),
            Claude.message("map", after: Claude.root, "human", [], ["files": [["file_uuid": "f", "file_name": "map.png"]]]),
            Claude.message("draft", after: Claude.root, "human", [], ["attachments": [["file_name": "draft.md", "extracted_content": "My chapter."]]]),
            Claude.message("a", after: "q", "assistant", [Claude.text("No.")], at: "2026-11-02T09:00:00Z"),
        ]))
        #expect(c.texts == ["Write chapter one.", "No."] && c.assistantDocuments.isEmpty)
        #expect(c.report == ["otherVersion 5"], "the artifact, the change, the picture, the map and the draft; not the search or the empty one")
    }

    @Test func aMissingBeginningIsSaid() throws {
        let c = try readOne(Claude.chat([Claude.message("5", after: "lost", "human", [Claude.text("Later.")]), Claude.message("6", after: "5", "assistant", [Claude.text("Yes.")])]))
        #expect(c.texts == ["Later.", "Yes."] && c.warnings == [.beginningMissing])
    }

    @Test func aDocumentAttachedToAnEditedQuestionIsKept() throws {
        func ask(_ id: String, _ text: String, _ at: String, _ files: [String: String]) -> [String: Any] {
            Claude.message(id, after: Claude.root, "human", [Claude.text(text)], at: at, ["attachments": files.sorted { $0.key < $1.key }.map { ["file_name": $0.key, "extracted_content": $0.value] }])
        }
        let c = try readOne(Claude.chat([ask("1", "Read these.", "2026-11-02T08:00:00Z", ["a.md": "Chapter one.", "b.md": "Chapter two."]), ask("2", "Read this.", "2026-11-02T08:01:00Z", ["a.md": "Chapter one."])]))
        #expect(c.texts == ["Read this."])
        #expect(c.attachedDocuments.map(\.text) == ["Chapter one.", "Chapter two."])
        #expect(c.attachedDocuments.map(\.fromOtherVersion) == [false, true])
        #expect(c.attachedDocuments.map(\.messageID) == ["2", "1"])
    }
}

@Suite struct ClaudeContent {
    private func one(_ content: Any?, _ extra: [String: Any] = [:]) throws -> ChatExport.Conversation { try readOne(Claude.chat([Claude.message("1", after: Claude.root, "human", content, extra)])) }

    @Test(arguments: ["text", "transcript"]) func aVoiceNoteIsATurn(field: String) throws {
        let c = try one([["type": "voice_note", "title": "Note", field: "Who lights the lamps?"]])
        #expect(c.texts == ["Who lights the lamps?"] && c.turns[0].spoken)
        #expect(c.report == ["recording 1"] && !c.mayBeIncomplete)
    }

    @Test func aVoiceNoteWithoutWordsIsReported() throws {
        let c = try one([["type": "voice_note", "title": "Note", "text": " "]])
        #expect(c.turns.isEmpty && c.report == ["speechWithoutWords 1"] && c.mayBeIncomplete)
    }

    @Test func wordsAreFoundWhereverTheMessageKeepsThem() throws {
        #expect(try one("words here").texts == ["words here"])
        #expect(try one([Claude.text("")], ["text": "words here"]).texts == ["words here"])
        #expect(try one([Claude.tool("web_search", [:])], ["text": "words here"]).texts == ["words here"])
        #expect(try one([Claude.text("the blocks")], ["text": "the message"]).texts == ["the blocks"])
        #expect(try one(nil, ["text": "words here"]).texts == ["words here"])
    }

    @Test func theServicesOwnPlaceholderIsNotATurn() throws {
        #expect(try one([Claude.tool("web_search", [:])], ["text": "```\nThis block is not supported on your current device yet.\n```"]).turns.isEmpty)
    }

    @Test func aChatWithThinkingAndToolsHasNothingWorthTelling() throws {
        let c = try readOne(Claude.chat([
            Claude.message("1", after: Claude.root, "human", [Claude.text("When is high tide?")]),
            Claude.message("2", after: "1", "assistant", [["type": "thinking", "thinking": "hm"], ["type": "token_budget"], Claude.tool("web_search", [:]), ["type": "tool_result", "content": []], Claude.tool("web_search", [:]), Claude.text("At six.")]),
        ]))
        #expect(c.texts == ["When is high tide?", "At six."])
        #expect(c.report == ["toolStep 3 web_search", "reasoning 1", "background 1"])
        #expect(c.leftOut.allSatisfy(\.kind.isBookkeeping) && !c.mayBeIncomplete)
    }

    @Test func contentOfAnUnknownTypeIsNamed() throws {
        let c = try one([Claude.text("Look."), ["type": "hologram"], NSNull()])
        #expect(c.texts == ["Look."] && c.report == ["unknownContent 2 hologram"] && c.mayBeIncomplete)
    }

    @Test func eachFileIsCountedOnceWhereverItIsListed() throws {
        let c = try one([Claude.text("Read these.")], [
            "attachments": [["file_name": "notes.md", "extracted_content": "The notes."], ["file_name": "scan.pdf", "extracted_content": ""]],
            "files": [["file_name": "notes.md", "file_uuid": "f1"], ["file_name": "scan.pdf", "file_uuid": "f2"], ["file_name": "photo.jpg", "file_uuid": "f3"]],
            "files_v2": [["file_name": "photo.jpg", "file_uuid": "f3"], ["file_name": "map.png", "file_uuid": "f4"]],
        ])
        #expect(c.attachedDocuments.map(\.fileName) == ["notes.md"])
        #expect(c.report == ["picture 2 photo.jpg map.png", "file 1 scan.pdf"])
    }

    @Test func twoFilesWithOneNameAreTwo() throws {
        let c = try one([Claude.text("Look.")], ["files": [["file_name": "image.png", "file_uuid": "a"], ["file_name": "image.png", "file_uuid": "b"]]])
        #expect(c.count(.picture) == 2)
    }

    @Test func sourcesOfAnAnswerAreCounted() throws {
        let c = try one([["type": "text", "text": "At six.", "citations": [["url": "https://example.com"], ["url": "https://example.org"]]]])
        #expect(c.texts == ["At six."] && c.report == ["citation 2"])
    }
}

@Suite struct ClaudeDamage {
    @Test func oneDamagedMessageCostsThatMessage() throws {
        var messages: [Any] = (1...200).map { Claude.message("\($0)", after: nil, $0 % 2 == 1 ? "human" : "assistant", [Claude.text("line \($0)")]) }
        messages[150] = NSNull()
        messages[151] = Claude.message("152", after: nil, nil, nil, ["text": "no sender"])
        let c = try readOne(Claude.chat(messages))
        #expect(c.turns.count == 198 && c.turns.last?.messageNumber == 200)
        #expect(c.report == ["unreadableMessage 2"] && c.mayBeIncomplete)
    }

    @Test func aDamagedMessageDoesNotBreakTheLinksAroundIt() throws {
        let c = try readOne(Claude.chat([Claude.message("1", after: Claude.root, "human", [Claude.text("Q")]), Claude.message("2", after: "1", nil, [Claude.text("?")]), Claude.message("3", after: "2", "human", [Claude.text("Q2")])]))
        #expect(c.texts == ["Q", "Q2"] && c.report == ["unreadableMessage 1"] && c.warnings.isEmpty)
    }

    @Test func whatCameWithAMessageWithoutASenderIsKept() throws {
        let c = try readOne(Claude.chat([
            Claude.message("1", after: Claude.root, nil, [Claude.text("Read this.")], ["attachments": [["file_name": "draft.md", "extracted_content": "My chapter."]]]),
            Claude.message("2", after: "1", nil, [Claude.tool("artifacts", ["command": "create", "id": "n", "title": "Notes", "content": "Its notes."])]),
        ]))
        #expect(c.turns.isEmpty && c.report == ["unreadableMessage 2"])
        #expect(c.attachedDocuments.map(\.text) == ["My chapter."] && c.assistantDocuments.map(\.text) == ["Its notes."])
    }

    /// Joining each message to the one before it looked back through the whole chat every time.
    @Test func aLongChatWithOnlyBrokenLinksIsReadInAMoment() throws {
        let chat = Claude.chat((1...20_000).map { Claude.message("\($0)", after: "lost \($0)", $0 % 2 == 1 ? "human" : "assistant", [Claude.text("line \($0)")]) })
        let start = Date()
        #expect(try readOne(chat).turns.count == 20_000)
        #expect(Date().timeIntervalSince(start) < 20)
    }

    @Test func someoneElseIsNotTheAssistant() throws {
        let c = try readOne(Claude.chat([Claude.message("1", after: Claude.root, "system", [Claude.text("Style: terse.")])]))
        #expect(c.turns.isEmpty && c.report == ["otherSpeaker 1 system"] && c.mayBeIncomplete)
    }

    @Test func messagesInALoopEnd() throws {
        let c = try readOne(Claude.chat([Claude.message("1", after: "2", "human", [Claude.text("one")]), Claude.message("2", after: "1", "assistant", [Claude.text("two")], at: "2026-11-02T09:00:00Z")]))
        #expect(c.texts == ["one", "two"] && c.warnings == [.beginningMissing])
    }

    @Test func twoMessagesWithOneIDAreBothAccountedFor() throws {
        let c = try readOne(Claude.chat([Claude.message("1", after: Claude.root, "human", [Claude.text("Q")]), Claude.message("1", after: Claude.root, "human", [Claude.text("Q again")])]))
        #expect(c.texts == ["Q again"] && c.count(.otherVersion) == 1)
    }
}
