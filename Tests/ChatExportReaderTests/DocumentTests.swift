// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ChatExportReader

@Suite struct ClaudeDocuments {
    /// A chat whose assistant messages each hold one tool call.
    private func chat(_ calls: [[String: Any]]) throws -> ChatExport.Conversation {
        try readOne(Claude.chat([Claude.message("0", after: Claude.root, "human", [Claude.text("Write it up.")])] + calls.enumerated().map { place, call in
            Claude.message("\(place + 1)", after: "\(place)", "assistant", [call, Claude.text("Done.")], at: "2026-11-02T08:0\(place + 1):00Z")
        }))
    }

    private let created = Claude.tool("artifacts", ["command": "create", "id": "ch1", "title": "Chapter one", "type": "text/markdown", "content": "The tide was out. The lamps were dark."])

    @Test func anArtifactIsADocumentByTheAssistant() throws {
        let c = try chat([created])
        #expect(c.assistantDocuments == [.init(id: "ch1", title: "Chapter one", type: "text/markdown", text: "The tide was out. The lamps were dark.", messageID: "1", date: Date(timeIntervalSince1970: 1_793_606_460))])
        #expect(c.attachedDocuments.isEmpty && c.leftOut.isEmpty)
        #expect(c.texts == ["Write it up.", "Done."])
    }

    @Test func itIsReadAsItStoodAtTheEnd() throws {
        let c = try chat([created, Claude.tool("artifacts", ["command": "update", "id": "ch1", "old_str": "dark", "new_str": "lit"]), Claude.tool("artifacts", ["command": "update", "id": "ch1", "old_str": "The tide", "new_str": "The sea"])])
        let d = try #require(c.assistantDocuments.first)
        #expect(d.text == "The sea was out. The lamps were lit." && d.versions == 3 && d.changesNotApplied == 0 && d.messageID == "3")
        let rewritten = try chat([created, Claude.tool("artifacts", ["command": "rewrite", "id": "ch1", "title": "Chapter 1", "content": "All new."])])
        #expect(rewritten.assistantDocuments.map(\.text) == ["All new."] && rewritten.assistantDocuments[0].title == "Chapter 1" && rewritten.assistantDocuments[0].type == "text/markdown")
    }

    @Test func aChangeThatDoesNotFitIsSaid() throws {
        let c = try chat([created, Claude.tool("artifacts", ["command": "update", "id": "ch1", "old_str": "words that are not there", "new_str": "x"]), Claude.tool("artifacts", ["command": "update", "id": "gone", "old_str": "a", "new_str": "b"])])
        #expect(c.assistantDocuments.map(\.text) == ["The tide was out. The lamps were dark."] && c.assistantDocuments[0].changesNotApplied == 1 && c.assistantDocuments[0].versions == 1)
        #expect(c.report == ["documentChange 2 Chapter one"])
    }

    @Test func filesItWroteAreDocumentsToo() throws {
        let c = try chat([Claude.tool("create_file", ["path": "/out/ch2.md", "file_text": "Ines waits. Ines sleeps."]), Claude.tool("Edit", ["file_path": "/out/ch2.md", "old_string": "Ines", "new_string": "Tomas", "replace_all": true]),
                          Claude.tool("Write", ["file_path": "/out/count.py", "content": "print(1)"]), Claude.tool("str_replace", ["path": "/uploads/draft.md", "old_str": "a", "new_str": "b"])])
        #expect(c.assistantDocuments.map(\.title) == ["ch2.md", "count.py"] && c.assistantDocuments.map(\.isCode) == [false, true])
        #expect(c.assistantDocuments[0].text == "Tomas waits. Tomas sleeps.")
        #expect(c.report == ["toolStep 1 str_replace"])
    }

    @Test func artifactsWithoutAnIDDoNotReplaceEachOther() throws {
        func create(_ title: String?, _ text: String) -> [String: Any] { Claude.tool("artifacts", ["command": "create", "content": text].merging(title.map { ["title": $0] } ?? [:]) { a, _ in a }) }
        let c = try chat([create(nil, "First."), create("Draft", "Second."), create("Draft", "Third."), Claude.tool("artifacts", ["command": "update", "old_str": "Third", "new_str": "Fourth"])])
        #expect(c.assistantDocuments.map(\.text) == ["First.", "Second.", "Fourth."] && c.assistantDocuments.map(\.versions) == [1, 1, 2])
        #expect(Set(c.assistantDocuments.map(\.id)).count == 3)
        let together = try readOne(Claude.chat([Claude.message("1", after: Claude.root, "assistant", [create(nil, "First."), create(nil, "Second.")])]))
        #expect(together.assistantDocuments.map(\.text) == ["First.", "Second."])
    }

    @Test func aStepThatFailedChangesNothing() throws {
        let c = try readOne(Claude.chat([Claude.message("1", after: Claude.root, "assistant", [
            Claude.tool("create_file", ["path": "/out/a.md", "file_text": "Never saved."], id: "t1"), ["type": "tool_result", "tool_use_id": "t1", "is_error": true, "content": []]])]))
        #expect(c.assistantDocuments.isEmpty && c.report == ["toolStep 2 create_file"])
    }

    @Test func aFileItHandedOverWithoutItsTextIsNamed() throws {
        let c = try readOne(Claude.chat([Claude.message("1", after: Claude.root, "assistant", [
            Claude.tool("create_file", ["path": "/out/a.md", "file_text": "Here."]),
            ["type": "tool_result", "content": [["type": "local_resource", "file_path": "/out/a.md", "name": "a.md"], ["type": "local_resource", "file_path": "/out/book.docx"], ["type": "local_resource", "name": "cover.png"]]]])]))
        #expect(c.report == ["picture 1 cover.png", "file 1 book.docx", "toolStep 1"])
    }

    @Test func codeIsToldFromWriting() throws {
        func isCode(_ input: [String: Any]) throws -> Bool? { try chat([Claude.tool("artifacts", input.merging(["id": "a", "content": "x"]) { a, _ in a })]).assistantDocuments.first?.isCode }
        #expect(try isCode(["type": "text/markdown"]) == false && isCode(["type": "text/plain"]) == false && isCode([:]) == false)
        #expect(try isCode(["type": "application/vnd.ant.code", "language": "swift"]) == true && isCode(["type": "text/html"]) == true && isCode(["language": "swift"]) == true)
    }

    @Test func aDocumentOfAnotherVersionIsNotRead() throws {
        let c = try readOne(Claude.chat([Claude.message("1", after: Claude.root, "human", [Claude.text("Write.")]), Claude.message("2", after: "1", "assistant", [created, Claude.text("Old.")], at: "2026-11-02T08:01:00Z"),
                                         Claude.message("3", after: "1", "assistant", [Claude.text("New.")], at: "2026-11-02T08:02:00Z")]))
        #expect(c.assistantDocuments.isEmpty && c.report == ["otherVersion 1"])
    }
}

@Suite struct ChatGPTDocuments {
    private func payload(_ value: [String: Any]) throws -> String { String(decoding: try json(value), as: UTF8.self) }

    private func chat(_ steps: [(tool: String, content: [String: Any])]) throws -> ChatExport.Conversation {
        try readOne(GPT.chat([GPT.node("0", after: nil, "user", GPT.text("Write the harbour scene."))] + steps.enumerated().map { place, step in
            GPT.node("\(place + 1)", after: "\(place)", "assistant", step.content, at: 1_790_000_001 + Double(place), to: step.tool)
        }, current: "\(steps.count)"))
    }

    private func created(_ text: String = "The tide was out.") throws -> (tool: String, content: [String: Any]) {
        ("canmore.create_textdoc", ["content_type": "code", "language": "json", "text": try payload(["name": "harbour", "type": "document", "content": text])])
    }

    private func changed(_ updates: [[String: Any]]) throws -> (tool: String, content: [String: Any]) { ("canmore.update_textdoc", ["content_type": "code", "text": try payload(["updates": updates])]) }

    @Test func aCanvasIsADocumentByTheAssistant() throws {
        let c = try chat([created()])
        #expect(c.assistantDocuments == [.init(id: "1", title: "harbour", type: "document", text: "The tide was out.", messageID: "1", date: Date(timeIntervalSince1970: 1_790_000_001))])
        #expect(c.texts == ["Write the harbour scene."] && c.leftOut.isEmpty)
    }

    @Test func aCanvasFromAnExportOf2024IsNotAnAnswer() throws {
        let c = try chat([("canmore.create_textdoc", GPT.text(try payload(["name": "harbour", "type": "document", "content": "The tide was out."])))])
        #expect(c.assistantDocuments.map(\.text) == ["The tide was out."] && c.turns.count == 1)
    }

    @Test func itIsReadAsItStoodAtTheEnd() throws {
        #expect(try chat([created(), changed([["pattern": ".*", "multiple": false, "replacement": "Line one.\nLine two costs $5 and \\ more."]])]).assistantDocuments.map(\.text) == ["Line one.\nLine two costs $5 and \\ more."])
        let c = try chat([created("Ines waits. Ines sleeps."), changed([["pattern": "Ines (\\w+)", "multiple": true, "replacement": "Tomas \\1"], ["pattern": "waits", "replacement": "stands"]])])
        #expect(c.assistantDocuments.map(\.text) == ["Tomas stands. Tomas sleeps."] && c.assistantDocuments[0].versions == 2)
        #expect(try chat([created("a b a"), changed([["pattern": "a", "multiple": false, "replacement": "\\g<0>\\g<0>"]])]).assistantDocuments.map(\.text) == ["aa b a"])
        let named = [["pattern": "(?P<who>Ines|Tomas) and (?P=who)", "replacement": "\\g<who>, twice, \\g<else> \\9"]]
        #expect(try chat([created("Ines and Tomas. Tomas and Tomas."), changed(named)]).assistantDocuments.map(\.text) == ["Ines and Tomas. Tomas, twice, \\g<else> \\9."])
    }

    /// ChatGPT's changes are read as Python's, where a dollar sign is only that.
    @Test func aPriceIsNotAPartOfThePattern() throws {
        #expect(try chat([created("It costs little."), changed([["pattern": "(lit)tle", "replacement": "$5, a $1 or $0 for members"]])]).assistantDocuments.map(\.text) == ["It costs $5, a $1 or $0 for members."])
    }

    @Test func anEmptyCanvasIsNoDocument() throws { #expect(try chat([created(" \n")]).assistantDocuments.isEmpty) }

    @Test func aChangeThatDoesNotFitIsSaid() throws {
        let c = try chat([created(), changed([["pattern": "not there", "replacement": "x"], ["pattern": "out", "replacement": "in"], ["replacement": "x"]]), ("canmore.create_textdoc", ["content_type": "code", "text": "{cut"])])
        #expect(c.assistantDocuments.map(\.text) == ["The tide was in."] && c.assistantDocuments[0].changesNotApplied == 2)
        #expect(c.report == ["documentChange 3 harbour"])
        #expect(try chat([changed([["pattern": ".*", "replacement": "x"]])]).report == ["documentChange 1"])
    }

    @Test func wordsThatAreNoValidPatternAreReplacedAsWords() { #expect(TextChange.pattern("(out", with: "in", everywhere: false, in: "The tide (out)") == "The tide in)") }

    @Test func aPatternThatWouldTakeForeverIsGivenUp() {
        let start = Date()
        #expect(TextChange.pattern("(a+)+$", with: "x", everywhere: false, in: String(repeating: "a", count: 60) + "!") == nil)
        #expect(Date().timeIntervalSince(start) < 30)
    }

    @Test func commentsOnACanvasAreAToolStep() throws { #expect(try chat([created(), ("canmore.comment_textdoc", GPT.text("{}"))]).report == ["toolStep 1 canmore.comment_textdoc"]) }
}
