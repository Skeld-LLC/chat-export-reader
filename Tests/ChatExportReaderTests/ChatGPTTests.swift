// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ChatExportReader

@Suite struct ChatGPTContent {
    private func heard(_ words: String?, _ direction: String, pointer: String = "audio_asset_pointer") -> [String: Any] {
        ["content_type": "multimodal_text", "parts": (words.map { [["content_type": "audio_transcription", "text": $0, "direction": direction]] } ?? []) + [["content_type": pointer, "asset_pointer": "sediment://x"]]]
    }

    @Test func aVoiceChatIsRead() throws {
        let c = try readOne(GPT.chat([GPT.node("u", after: nil, "user", heard("Who lights the lamps?", "in", pointer: "real_time_user_audio_video_asset_pointer")),
                                      GPT.node("a", after: "u", "assistant", heard("Ines lights them at dusk.", "out"))], current: "a"))
        #expect(c.texts == ["Who lights the lamps?", "Ines lights them at dusk."])
        #expect(c.turns.map(\.speaker) == [.author, .assistant] && c.turns.allSatisfy(\.spoken))
        #expect(c.report == ["recording 2"] && !c.mayBeIncomplete)
    }

    @Test func speechWithoutWordsIsReported() throws {
        let c = try readOne(GPT.chat([GPT.node("u", after: nil, "user", heard(nil, "in")), GPT.node("a", after: "u", "assistant", heard("", "out"))], current: "a"))
        #expect(c.turns.isEmpty && c.report == ["speechWithoutWords 2"] && c.mayBeIncomplete)
    }

    @Test func aPicturesDescriptionIsNotSpeech() throws {
        let c = try readOne(GPT.chat([GPT.node("u", after: nil, "user", ["content_type": "multimodal_text", "parts": [["content_type": "image_asset_pointer", "asset_pointer": "sediment://p", "text": "a harbour"], "Where is this?"]])], current: "u"))
        #expect(c.texts == ["Where is this?"] && !c.turns[0].spoken && c.report == ["picture 1"])
    }

    @Test func whatTheAssistantTellsItsToolsIsNotATurn() throws {
        let c = try readOne(GPT.chat([
            GPT.node("u", after: nil, "user", GPT.text("Remember that my dog is called Biscuit.")),
            GPT.node("b", after: "u", "assistant", GPT.text("User's dog is called Biscuit."), to: "bio"),
            GPT.node("t", after: "b", "tool", GPT.text("Model set context updated.")),
            GPT.node("d", after: "t", "assistant", GPT.text("{\"prompt\":\"a lighthouse\"}"), to: "dalle.text2im"),
            GPT.node("a", after: "d", "assistant", GPT.text("Noted."), to: nil),
        ], current: "a"))
        #expect(c.texts == ["Remember that my dog is called Biscuit.", "Noted."])
        #expect(c.report == ["toolStep 3 bio dalle.text2im"])
    }

    @Test func uploadsAreNamed() throws {
        let uploads: [String: Any] = ["attachments": [["id": "f1", "name": "chapter-one.docx", "mime_type": "application/msword"], ["id": "f2", "name": "harbour.png", "mime_type": "image/png"], ["id": "f3"]]]
        let picture: [String: Any] = ["content_type": "multimodal_text", "parts": [["content_type": "image_asset_pointer", "asset_pointer": "sediment://f2"], "Read my draft."]]
        let c = try readOne(GPT.chat([GPT.node("u", after: nil, "user", picture, uploads)], current: "u"))
        #expect(c.texts == ["Read my draft."])
        #expect(c.report == ["picture 1 harbour.png", "file 2 chapter-one.docx"])
    }

    @Test func picturesAToolMadeAreCounted() throws {
        let c = try readOne(GPT.chat([
            GPT.node("u", after: nil, "user", GPT.text("Draw the harbour.")),
            GPT.node("t", after: "u", "tool", ["content_type": "multimodal_text", "parts": [["content_type": "image_asset_pointer"], ["content_type": "image_asset_pointer"]]]),
            GPT.node("x", after: "t", "tool", ["content_type": "execution_output", "text": ""], ["aggregate_result": ["messages": [["message_type": "image"], ["message_type": "stream"]]]]),
            GPT.node("a", after: "x", "assistant", GPT.text("There you go.")),
        ], current: "a"))
        #expect(c.report == ["picture 3", "toolStep 2"])
    }

    @Test func aChatWithThinkingHasNothingWorthTelling() throws {
        let c = try readOne(GPT.chat([
            GPT.node("s", after: nil, "system", GPT.text("")),
            GPT.node("i", after: "s", "user", ["content_type": "user_editable_context", "user_profile": "A novelist."]),
            GPT.node("m", after: "i", "assistant", ["content_type": "model_editable_context", "model_set_context": ""]),
            GPT.node("u", after: "m", "user", GPT.text("Q")),
            GPT.node("n", after: "u", "assistant", GPT.text("Let me look."), ["is_thinking_preamble_message": true]),
            GPT.node("t", after: "n", "assistant", ["content_type": "thoughts", "thoughts": [["content": "c"]]]),
            GPT.node("k", after: "t", "assistant", ["content_type": "code", "language": "python", "text": "1 + 1"]),
            GPT.node("r", after: "k", "assistant", ["content_type": "reasoning_recap", "content": "Thought for 5s"]),
            GPT.node("a", after: "r", "assistant", GPT.text("A")),
        ], current: "a"))
        #expect(c.texts == ["Q", "A"])
        #expect(c.report == ["toolStep 1", "reasoning 3", "background 2"])
        #expect(c.leftOut.allSatisfy(\.kind.isBookkeeping) && !c.mayBeIncomplete)
    }

    /// Exports of 2026 no longer mark the notes between two steps of thinking.
    @Test func aNoteBetweenStepsOfThinkingIsNotAnAnswer() throws {
        func chat(_ metadata: [String: Any]) throws -> ChatExport.Conversation {
            try readOne(GPT.chat([
                GPT.node("u", after: nil, "user", GPT.text("When is high tide?")), GPT.node("h", after: "u", "assistant", ["content_type": "thoughts"]),
                GPT.node("n", after: "h", "assistant", GPT.text("I'll check the tables first."), metadata), GPT.node("t", after: "n", "assistant", ["content_type": "reasoning_recap"]),
                GPT.node("a", after: "t", "assistant", GPT.text("At six.")), GPT.node("u2", after: "a", "user", GPT.text("And low tide?")),
            ], current: "u2"))
        }
        #expect(try chat([:]).texts == ["When is high tide?", "At six.", "And low tide?"] && chat([:]).report == ["reasoning 3"])
        #expect(try chat(["is_thinking_preamble_message": false]).texts.contains("I'll check the tables first."), "an export that says it is none is believed")

        // A scheduled task answers every day, with no question in between.
        for (ended, texts) in [(true, ["Monday: high tide at six.", "Tuesday: at seven."]), (false, ["Tuesday: at seven."])] {
            var monday = GPT.node("m", after: nil, "assistant", GPT.text("Monday: high tide at six.")).1 as! [String: Any]
            monday["message"] = (monday["message"] as! [String: Any]).merging(["end_turn": ended]) { _, new in new }
            #expect(try readOne(GPT.chat([("m", monday), GPT.node("t", after: "m", "assistant", ["content_type": "thoughts"]), GPT.node("a", after: "t", "assistant", GPT.text("Tuesday: at seven."))], current: "a")).texts == texts)
        }
    }

    @Test func anAnswerWithButtonsIsReadAsItsWords() throws {
        let content: [String: Any] = ["content_type": "multimodal_text", "parts": ["<box>{DIL.useState(0)}</box>", ["content_type": "image_asset_pointer"]]]
        func answer(_ words: String) throws -> ChatExport.Conversation {
            try readOne(GPT.chat([GPT.node("a", after: nil, "assistant", content, ["model_dil_v2": ["fallbackMarkdown": words]])], current: "a"))
        }
        #expect(try answer("**High tide** is <escape><</escape> 6 m.").texts == ["**High tide** is < 6 m."] && answer("Six.").report == ["picture 1"])
        #expect(try answer(" ").texts == ["<box>{DIL.useState(0)}</box>"])
    }

    @Test func wordsAreFoundWhereverTheMessageKeepsThem() throws {
        #expect(try readOne(GPT.chat([GPT.node("u", after: nil, "user", ["content_type": "text", "text": "words here"])], current: "u")).texts == ["words here"])
        #expect(try readOne(GPT.chat([GPT.node("u", after: nil, "user", "words here")], current: "u")).texts == ["words here"])
        #expect(try readOne(GPT.chat([GPT.node("u", after: nil, "user", ["content_type": "multimodal_text", "parts": [["content_type": "text", "text": "words here"]]])], current: "u")).texts == ["words here"])
        let new = try readOne(GPT.chat([GPT.node("u", after: nil, "user", ["content_type": "new_kind", "parts": ["words here"]])], current: "u"))
        #expect(new.texts == ["words here"] && new.report == ["unknownContent 1 new_kind"], "the author's words are read, and the type is still named")
    }

    @Test func contentOfAnUnknownTypeIsNamed() throws {
        let c = try readOne(GPT.chat([GPT.node("u", after: nil, "user", ["content_type": "multimodal_text", "parts": [["content_type": "hologram"], NSNull()]]), GPT.node("a", after: "u", "assistant", ["content_type": "smell"])], current: "a"))
        #expect(c.turns.isEmpty && c.report == ["unknownContent 3 hologram smell"] && c.mayBeIncomplete)
        let note = try readOne(GPT.chat([GPT.node("a", after: nil, "assistant", ["content_type": "private_plan", "parts": ["They seem upset; do not mention it."]])], current: "a"))
        #expect(note.turns.isEmpty && note.report == ["unknownContent 1 private_plan"], "it could be a note the assistant never showed")
    }
}

@Suite struct ChatGPTVersions {
    private func line(_ id: String, after: String?, at: Double? = 1_790_000_000, _ role: String = "user") -> (String, Any) { GPT.node(id, after: after, role, GPT.text(id), at: at) }

    @Test func otherVersionsAreCounted() throws {
        let c = try readOne(GPT.chat([line("q1", after: nil), line("a1", after: "q1", "assistant"), line("q2", after: nil), line("a2", after: "q2", "assistant"), line("a3", after: "q2", "assistant")], current: "a3"))
        #expect(c.texts == ["q2", "a3"] && c.report == ["otherVersion 3"] && c.warnings.isEmpty)
    }

    @Test func aReplacedMessageWithoutWordsIsCountedToo() throws {
        let canvas: [String: Any] = ["content_type": "code", "text": #"{"name":"harbour","type":"document","content":"The tide was out."}"#]
        let c = try readOne(GPT.chat([
            line("q", after: nil, at: 1), GPT.node("canvas", after: "q", "assistant", canvas, at: 2, to: "canmore.create_textdoc"),
            GPT.node("drawn", after: "q", "tool", ["content_type": "multimodal_text", "parts": [["content_type": "image_asset_pointer"]]], at: 3),
            GPT.node("search", after: "q", "assistant", GPT.text("tides"), at: 4, to: "web.search"), GPT.node("thinking", after: "q", "assistant", ["content_type": "thoughts"], at: 5),
            ("empty", ["parent": "q", "message": NSNull()] as [String: Any]), ("broken", ["parent": "q", "message": "?"] as [String: Any]), line("a", after: "q", at: 6, "assistant"),
        ], current: "a"))
        #expect(c.texts == ["q", "a"] && c.assistantDocuments.isEmpty)
        #expect(c.report == ["otherVersion 3"], "the canvas, the picture and the broken one; not the search or the thinking")
    }

    @Test func aLastMessageThatIsNotInTheFileIsReplacedByTheNewest() throws {
        let c = try readOne(GPT.chat([line("q", after: nil, at: 1), line("old", after: "q", at: 2, "assistant"), line("new", after: "q", at: 3, "assistant")], current: "gone"))
        #expect(c.texts == ["q", "new"] && c.warnings == [.endingGuessed] && c.mayBeIncomplete)
    }

    @Test func withoutTimesTheAnswerIsStillTheSameEveryTime() throws {
        let chat = GPT.chat([line("q", after: nil, at: nil)] + ["one", "two", "three", "four"].map { line($0, after: "q", at: nil, "assistant") }, current: nil)
        #expect(try readOne(chat).texts == ["q", "two"])
        // A dictionary keeps its order within one run, so one chat could come out right by luck. Twenty can't.
        for n in 10...29 { #expect(try readOne(GPT.chat([line("q", after: nil, at: nil)] + (1...4).map { line("\(n)-\($0)", after: "q", at: nil, "assistant") }, current: nil)).texts == ["q", "\(n)-4"]) }
        #expect(try readOne(chat).warnings == [.endingGuessed])
    }

    @Test func anEndingWithoutATimeIsAsNewAsTheMessageItFollows() throws {
        let c = try readOne(GPT.chat([line("q", after: nil, at: 1), line("a", after: "q", at: 2, "assistant"), line("q2", after: "q", at: 3), line("a2", after: "q2", at: nil, "assistant")], current: nil))
        #expect(c.texts == ["q", "q2", "a2"])
    }

    @Test func oneEndingNeedsNoGuess() throws { #expect(try readOne(GPT.chat([line("q", after: nil), line("a", after: "q", "assistant")], current: nil)).warnings.isEmpty) }

    @Test func aMissingMessageInTheMiddleIsBridgedAndSaid() throws {
        let nodes = [line("q1", after: nil, at: 1), line("a1", after: "q1", at: 2, "assistant"), line("other", after: "q1", at: 5, "assistant"), line("q2", after: "lost", at: 6), line("a2", after: "q2", at: 7, "assistant")]
        let listed = try readOne(GPT.chat(nodes, current: "a2", children: ["a1": ["lost"]]))
        #expect(listed.texts == ["q1", "a1", "q2", "a2"] && listed.warnings == [.messageMissing] && listed.report == ["otherVersion 1"])
        let unlisted = try readOne(GPT.chat(nodes.filter { $0.0 != "other" }, current: "a2"))
        #expect(unlisted.texts == ["q1", "a1", "q2", "a2"] && unlisted.warnings == [.messageMissing])
    }

    @Test func anEditRightAfterAMissingMessageIsStillAnEdit() throws {
        let c = try readOne(GPT.chat([line("q", after: nil, at: 1), line("Ines did it?", after: "lost", at: 2), line("Yes.", after: "Ines did it?", at: 3, "assistant"),
                                      line("Tomas did it?", after: "lost", at: 4), line("No.", after: "Tomas did it?", at: 5, "assistant")], current: "No."))
        #expect(c.texts == ["q", "Tomas did it?", "No."] && c.report == ["otherVersion 2"] && c.warnings == [.messageMissing])
    }

    @Test func anEmptyLinkInTheMiddleIsBridgedAndSaid() throws {
        let nodes = [line("q1", after: "start", at: 1), line("a1", after: "q1", at: 2, "assistant"), line("q2", after: nil, at: 3), line("a2", after: "q2", at: 4, "assistant")]
        for start in [("start", ["parent": NSNull(), "message": NSNull()] as [String: Any] as Any), GPT.node("start", after: nil, "system", GPT.text(""), at: nil)] {
            let c = try readOne(GPT.chat([start] + nodes, current: "a2"))
            #expect(c.texts == ["q1", "a1", "q2", "a2"] && c.warnings == [.messageMissing] && c.leftOut.isEmpty)
        }
    }

    /// The export's lists say that "late" comes before "early", though it was written after.
    @Test func mendingLinksMakesNoLoop() throws {
        let nodes = [line("q", after: nil, at: 1), line("early", after: "lost", at: 2), line("late", after: "gone", at: 3)]
        #expect(try readOne(GPT.chat(nodes, current: "late", children: ["late": ["early"]])).texts == ["late"])
        #expect(try readOne(GPT.chat(nodes, current: "early", children: ["late": ["early"]])).texts == ["late", "early"])
    }

    @Test func messagesNothingPlacesAreCounted() throws {
        let c = try readOne(GPT.chat([line("q1", after: nil, at: 1), line("q2", after: "lost", at: nil), line("a2", after: "q2", at: nil, "assistant")], current: "a2"))
        #expect(c.texts == ["q2", "a2"] && c.warnings == [.beginningMissing] && c.report == ["unplacedMessage 1"])
    }

    @Test func damagedChatsWithoutTimesReadTheSameEveryTime() throws {
        // "start" lists x as its own, and x and y both name a message that is not in the file. A dictionary's order differs from one to the next, so read it often.
        for _ in 0..<60 {
            let c = try readOne(GPT.chat([line("start", after: nil, at: nil), line("x", after: "lost", at: nil), line("y", after: "lost", at: nil)], current: "y", children: ["start": ["x"]]))
            #expect(c.texts == ["start", "y"] && c.warnings == [.messageMissing] && c.report == ["otherVersion 1"])
        }
    }

    @Test func firstMessagesThatNameTheSameMissingOneAreVersionsOfEachOther() throws {
        let c = try readOne(GPT.chat([line("q1", after: "gone", at: 1), line("a1", after: "q1", at: 2, "assistant"), line("q2", after: "gone", at: 3), line("a2", after: "q2", at: 4, "assistant")], current: "a2"))
        #expect(c.texts == ["q2", "a2"])
        #expect(c.report == ["otherVersion 2"])
    }

    @Test func oneDamagedMessageCostsThatMessage() throws {
        let c = try readOne(GPT.chat([line("q", after: nil), line("a", after: "q", "assistant"), ("x", NSNull())], current: "a"))
        #expect(c.texts == ["q", "a"] && c.report == ["unreadableMessage 1"])
        let nobody = try readOne(GPT.chat([line("q", after: nil), GPT.node("n", after: "q", nil, GPT.text("said by nobody")), GPT.node("e", after: "n", "assistant", nil), GPT.node("k", after: "e", "critic", GPT.text("hm"))], current: "k"))
        #expect(nobody.texts == ["q"] && nobody.report == ["unreadableMessage 2", "otherSpeaker 1 critic"])
    }
}

@Suite struct Citations {
    private func cleaned(_ s: String) -> (String, ChatExport.Conversation?) {
        let c = try? readOne(GPT.chat([GPT.node("a", after: nil, "assistant", GPT.text(s))], current: "a"))
        return (c?.texts.first ?? "", c)
    }

    @Test func codesAreTakenOutAndCounted() {
        let (text, c) = cleaned("High tide is at six \u{E200}cite\u{E202}turn0search3\u{E202}turn0search4\u{E201}. Low tide is at noon.【4:0†tides.pdf】 Then it turns. \u{E200}cite\u{E202}turn0search1\u{E201}")
        #expect(text == "High tide is at six. Low tide is at noon. Then it turns.")
        #expect(c?.report == ["citation 3"] && c?.mayBeIncomplete == false)
    }

    @Test func wordsBehindACodeStay() {
        #expect(cleaned("Go to \u{E200}entity\u{E202}[\"city\",\"Porto\",\"a city\"]\u{E201} by \u{E200}url\u{E202}train\u{E202}https://example.com/t\u{E201}, not \u{E200}url\u{E202}bus\u{E202}turn0search1\u{E201}.").0 == "Go to Porto by [train](https://example.com/t), not bus.")
        #expect(cleaned("The \u{E203}tide\u{E204} turns.").0 == "The tide turns.")
    }

    /// The space in front of a code belongs to whatever comes next.
    @Test(arguments: [
        ("The mayor of ‹›\u{E200}entity\u{E202}[\"city\",\"Porto\"]\u{E201} spoke.", "The mayor of Porto spoke."), ("See ‹›\u{E200}url\u{E202}the notice\u{E202}https://example.com\u{E201}.", "See [the notice](https://example.com)."),
        ("He said ‹›\"No\" and left.", "He said \"No\" and left."), ("He said \"No ‹›\" and left.", "He said \"No\" and left."), ("He said ‹›“No”.", "He said “No”."), ("He said “No ‹›”.", "He said “No”."),
        ("Ines ‹›**never** left.", "Ines **never** left."), ("**Ines ‹›** left.", "**Ines** left."), ("**Ines ‹›**", "**Ines**"), ("\u{E203}At six ‹›\u{E204}.", "At six."), ("Tides ‹›(spring) rise.", "Tides (spring) rise."), ("(Tides ‹›) rise.", "(Tides) rise."),
        ("It rose ‹›— fast.", "It rose — fast."), ("At six ‹›‹›.", "At six."), ("At six ‹› and noon.", "At six and noon."), ("At six ‹›\u{E203}sharp\u{E204}.", "At six sharp."), ("At six ‹›\nNoon", "At six\nNoon"),
        ("Rise‹›and shine", "Rise and shine"), ("At six.‹›Then noon.", "At six. Then noon."), ("(Six)‹›Noon", "(Six) Noon"), ("Six‹›6‹›.", "Six 6."), ("At six‹›‹› and noon‹›.", "At six and noon."), ("彼は‹›言った", "彼は言った"),
    ]) func takingACodeOutJoinsNoWords(text: String, clean: String) {
        for code in ["\u{E200}cite\u{E202}turn0search1\u{E201}", "【4:0†tides.pdf】"] { #expect(cleaned(text.replacingOccurrences(of: "‹›", with: code)).0 == clean) }
    }

    @Test func aPanelIsNamed() { #expect(cleaned("Here: \u{E200}products\u{E202}{}\u{E201}").1?.report == ["unknownContent 1 products"]) }

    @Test func whatOnlyLooksLikeACodeStays() {
        for text in ["【12】 and 【注】 and 【a†b】", "cut \u{E200}cite\u{E202}turn0", "【", "\u{E200}"] { #expect(cleaned(text).0 == text) }
    }

    @Test func aCutCodeDoesNotTakeTheNextOneWithIt() {
        #expect(cleaned("At six \u{E200}cite\u{E202}cut and low at noon \u{E200}cite\u{E202}turn0search1\u{E201}.").0 == "At six \u{E200}cite\u{E202}cut and low at noon.")
    }

    @Test func theAuthorsTextIsLeftAlone() throws {
        let text = "I pasted this 【4:0†tides.pdf】"
        #expect(try readOne(GPT.chat([GPT.node("u", after: nil, "user", GPT.text(text))], current: "u")).texts == [text])
    }
}
