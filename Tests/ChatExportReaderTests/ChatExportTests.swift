// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

// Every export here is invented.
import Foundation
import Testing
@testable import ChatExportReader

private func claudeMessage(_ sender: String, _ text: String, at: String = "2026-03-03T10:14:00Z", extra: [String: Any] = [:]) -> [String: Any] {
    var m: [String: Any] = ["uuid": UUID().uuidString, "sender": sender, "created_at": at, "content": [["type": "text", "text": text]]]
    for (k, v) in extra { m[k] = v }
    return m
}

@Suite struct ClaudeExports {
    @Test func turnsKeepTheirSpeakersDatesAndText() throws {
        let r = try ChatExport.read(json: json([["uuid": "c1", "name": "The lamps", "created_at": "2026-03-03T10:00:00Z", "updated_at": "2026-03-03T11:00:00.250Z",
                                                  "chat_messages": [claudeMessage("human", "  Who lights the lamps?  "), claudeMessage("assistant", "Ines does.", at: "2026-03-03T10:15:00.500Z")]]]))
        #expect(r.flavour == .claude && r.entries == 1 && r.skipped.isEmpty)
        let c = try #require(r.conversations.first)
        #expect(c.id == "c1" && c.title == "The lamps")
        #expect(c.turns.map(\.speaker) == [.author, .assistant])
        #expect(c.turns.map(\.text) == ["Who lights the lamps?", "Ines does."])
        #expect(c.turns[0].date == Date(timeIntervalSince1970: 1_772_532_840))
        #expect(c.turns[1].date == Date(timeIntervalSince1970: 1_772_532_900.5))
        #expect(c.updatedAt == Date(timeIntervalSince1970: 1_772_535_600.25))
        #expect(c.firstAuthorText == "Who lights the lamps?")
    }

    @Test func whatIsNotTextIsCountedAndAMessageWithNoTextIsNoTurn() throws {
        let image: [String: Any] = ["uuid": "m2", "sender": "human", "created_at": "2026-03-03T10:14:00Z", "content": [["type": "image"], ["type": "tool_use"]],
                                    "files": [["file_name": "a.png"]], "attachments": ["not a record", ["file_name": "empty.txt", "extracted_content": "  \n"]]]
        let r = try ChatExport.read(json: json([["uuid": "c1", "chat_messages": [image, claudeMessage("assistant", "Seen.")]]]))
        let c = try #require(r.conversations.first)
        #expect(c.turns.count == 1 && c.turns[0].messageNumber == 2)
        #expect(c.report == ["picture 2 a.png", "file 2 empty.txt", "toolStep 1"])
        #expect(c.title == nil && c.firstAuthorText == nil)
    }

    @Test func attachedDocumentsCarryTheirTextAndWhereTheyCameFrom() throws {
        let m = claudeMessage("human", "Here is my draft.", extra: ["uuid": "m1", "attachments": [["file_name": " ", "extracted_content": "Chapter one."], ["file_name": "notes.md", "extracted_content": "Notes."]]])
        let c = try #require(try ChatExport.read(json: json([["uuid": "c1", "chat_messages": [m]]])).conversations.first)
        #expect(c.attachedDocuments.map(\.fileName) == [nil, "notes.md"])
        #expect(c.attachedDocuments.map(\.index) == [0, 1])
        #expect(c.attachedDocuments.allSatisfy { $0.messageNumber == 1 && $0.messageID == "m1" })
        #expect(c.attachedDocuments[0].text == "Chapter one.")
    }

    @Test func theOldShapeWithTextOnTheMessageIsRead() throws {
        let c = try #require(try ChatExport.read(json: json([["uuid": "c1", "chat_messages": [["sender": "human", "text": "Plain text field."]]]])).conversations.first)
        #expect(c.turns.map(\.text) == ["Plain text field."])
    }

    @Test func aDamagedConversationIsSkippedAndNamedAndTheRestRead() throws {
        let r = try ChatExport.read(json: json([["uuid": "bad", "name": "Broken", "chat_messages": "none"],
                                                 ["name": "No uuid", "chat_messages": []],
                                                 "a string",
                                                 ["uuid": "good", "chat_messages": [claudeMessage("human", "Fine.")]]]))
        #expect(r.conversations.map(\.id) == ["good"])
        #expect(r.skipped == [ChatExport.Skipped(title: "Broken", id: "bad", problem: .noMessages),
                              ChatExport.Skipped(title: "No uuid", id: nil, problem: .noID),
                              ChatExport.Skipped(title: nil, id: nil, problem: .notAConversation)])
    }
}

@Suite struct ChatGPTExports {
    private func node(_ id: String, parent: String?, children: [String], role: String?, parts: [Any]? = nil, at: Double = 1_700_000_000, hidden: Bool = false, contentType: String = "text") -> (String, [String: Any]) {
        var n: [String: Any] = ["id": id, "children": children]
        if let parent { n["parent"] = parent }
        if let role {
            var content: [String: Any] = ["content_type": contentType]
            if let parts { content["parts"] = parts }
            var message: [String: Any] = ["author": ["role": role], "content": content, "create_time": at]
            if hidden { message["metadata"] = ["is_visually_hidden_from_conversation": true] }
            n["message"] = message
        }
        return (id, n)
    }

    private func conversation(current: String?, _ nodes: [(String, [String: Any])]) -> [String: Any] {
        var c: [String: Any] = ["conversation_id": "g1", "title": "Harbour", "create_time": 1_700_000_000.0, "update_time": 1_700_000_100, "mapping": Dictionary(uniqueKeysWithValues: nodes)]
        if let current { c["current_node"] = current }
        return c
    }

    @Test func theShownPathIsReadAndAbandonedBranchesAreNot() throws {
        let nodes = [node("root", parent: nil, children: ["sys"], role: nil),
                     node("sys", parent: "root", children: ["u1"], role: "system", parts: ["You are helpful."]),
                     node("u1", parent: "sys", children: ["a-old", "a-new"], role: "user", parts: ["Who keeps the valve?"], at: 1_700_000_010),
                     node("a-old", parent: "u1", children: [], role: "assistant", parts: ["An abandoned answer."], at: 1_700_000_020),
                     node("a-new", parent: "u1", children: ["hidden"], role: "assistant", parts: ["The harbour master.", ["image": 1]], at: 1_700_000_030),
                     node("hidden", parent: "a-new", children: ["tool"], role: "user", parts: ["hidden"], hidden: true),
                     node("tool", parent: "hidden", children: [], role: "tool", parts: ["tool output"])]
        let r = try ChatExport.read(json: json([conversation(current: "tool", nodes)]))
        let c = try #require(r.conversations.first)
        #expect(r.flavour == .chatgpt && c.id == "g1" && c.title == "Harbour")
        #expect(c.turns.map(\.text) == ["Who keeps the valve?", "The harbour master."])
        #expect(c.turns.map(\.speaker) == [.author, .assistant])
        #expect(c.turns[0].date == Date(timeIntervalSince1970: 1_700_000_010))
        #expect(c.report == ["unknownContent 1", "otherVersion 1", "toolStep 1", "background 2"])
        #expect(c.updatedAt == Date(timeIntervalSince1970: 1_700_000_100))
    }

    @Test func withNoCurrentNodeTheLatestLeafIsTheEnd() throws {
        let nodes = [node("u1", parent: nil, children: ["a", "b"], role: "user", parts: ["Q"], at: 1),
                     node("a", parent: "u1", children: [], role: "assistant", parts: ["older"], at: 2),
                     node("b", parent: "u1", children: [], role: "assistant", parts: ["newer"], at: 3)]
        let c = try #require(try ChatExport.read(json: json([conversation(current: nil, nodes)])).conversations.first)
        #expect(c.turns.map(\.text) == ["Q", "newer"])
    }

    @Test func aLoopInTheMappingEnds() throws {
        let nodes = [node("a", parent: "b", children: ["b"], role: "user", parts: ["one"]), node("b", parent: "a", children: ["a"], role: "assistant", parts: ["two"])]
        let c = try #require(try ChatExport.read(json: json([conversation(current: "b", nodes)])).conversations.first)
        #expect(c.turns.map(\.text) == ["one", "two"])
    }

    @Test func contentWithoutPartsThatIsNotTextIsCounted() throws {
        let nodes = [node("u", parent: nil, children: [], role: "user", parts: nil, contentType: "multimodal_text")]
        let c = try #require(try ChatExport.read(json: json([conversation(current: "u", nodes)])).conversations.first)
        #expect(c.turns.isEmpty && c.report == ["unknownContent 1 multimodal_text"])
    }

    @Test func aDateOutsideYears1000To9999IsLeftOut() {
        #expect(Value.epoch(1e20) == nil)
        #expect(Value.epoch(-1e12) == nil)
        #expect(Value.epoch(Double.nan) == nil)
        #expect(Value.epoch(5) == Date(timeIntervalSince1970: 5))
        #expect(Value.epoch("5") == nil)
    }

    @Test func trueIsNotADate() throws {
        let object = try #require(try JSONSerialization.jsonObject(with: Data("[true, false, 1, 0.5]".utf8)) as? [Any])
        #expect(object.map { Value.epoch($0)?.timeIntervalSince1970 } == [nil, nil, 1, 0.5])
    }

    @Test func aConversationWithoutMappingOrIDIsSkipped() throws {
        let r = try ChatExport.read(json: json([["mapping": [:], "title": "No id"], ["id": "x", "title": "  "], conversation(current: nil, [node("u", parent: nil, children: [], role: "user", parts: ["hi"])])]))
        #expect(r.conversations.count == 1)
        #expect(r.skipped == [ChatExport.Skipped(title: "No id", id: nil, problem: .noID), ChatExport.Skipped(title: nil, id: "x", problem: .noMessages)])
    }
}

@Suite struct Files {
    @Test func whatIsNotAnExportSaysSo() throws {
        #expect(throws: ChatExport.FileProblem.notJSON) { try ChatExport.read(json: Data("not json".utf8)) }
        #expect(throws: ChatExport.FileProblem.empty) { try ChatExport.read(json: Data("[]".utf8)) }
        #expect(throws: ChatExport.FileProblem.notAnExport) { try ChatExport.read(json: Data(#"{"hello":"world"}"#.utf8)) }
        #expect(throws: ChatExport.FileProblem.notAnExport) { try ChatExport.read(json: Data(#"[1, "two"]"#.utf8)) }
    }

    @Test func theFirstConversationDecidesTheFlavour() {
        #expect(ChatExport.detect(["x", ["mapping": [:]], ["chat_messages": []]] as [Any]) == .chatgpt)
        #expect(ChatExport.detect([["chat_messages": []]] as [Any]) == .claude)
        #expect(ChatExport.detect(["chat_messages": []] as [String: Any]) == nil)
    }

    @Test func progressCountsEveryEntryAndACancelStops() throws {
        final class Count: @unchecked Sendable { var begun = 0; var before = 0; var after = 0 }
        let count = Count()
        let data = try json([["uuid": "a", "chat_messages": []], ["uuid": "b", "chat_messages": []], "x"])
        _ = try ChatExport.read(json: data, progress: .init(begin: { count.begun = $0 }, beforeEach: { count.before += 1 }, afterEach: { count.after += 1 }))
        #expect(count.begun == 3 && count.before == 3 && count.after == 3)
        struct Stop: Error {}
        let stopping = Count()
        #expect(throws: Stop.self) {
            try ChatExport.read(json: data, progress: .init(beforeEach: { stopping.before += 1; if stopping.before == 2 { throw Stop() } }))
        }
    }
}
