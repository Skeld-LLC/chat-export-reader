// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// ChatGPT: a tree of messages (`mapping`), where `current_node` names the last one on screen. Tools take part as messages: the assistant writes to a
/// tool (`recipient`), and the tool answers with a message of its own.
enum ChatGPTReader: ServiceReader {
    static let flavour = ChatExport.Flavour.chatgpt

    static func recognises(_ entry: [String: Any]) -> Bool { entry["mapping"] != nil }

    static func read(_ entry: [String: Any]) throws -> ChatExport.Conversation {
        guard let mapping = entry["mapping"] as? [String: Any] else { throw ChatExport.ConversationProblem.noMessages }
        guard let id = (entry["conversation_id"] as? String) ?? (entry["id"] as? String) else { throw ChatExport.ConversationProblem.noID }
        var tally = Tally()
        let messages = mapping.compactMapValues { $0 as? [String: Any] }
        tally.add(.unreadableMessage, mapping.count - messages.count)

        let (path, warnings, others) = shownPath(messages, lastShown: entry["current_node"] as? String)
        let beforeThinking = messagesBeforeThinking(messages)
        var turns: [ChatExport.Turn] = []
        var documents = AssistantDocuments()
        for node in path {
            // The tree's first node holds no message.
            guard let content = messages[node]?["message"], !(content is NSNull) else { continue }
            guard let message = content as? [String: Any] else { tally.add(.unreadableMessage); continue }
            if let turn = turn(message, id: node, beforeThinking: beforeThinking.contains(node), documents: &documents, tally: &tally) { turns.append(turn) }
        }
        for (kind, ids) in [(ChatExport.LeftOut.Kind.otherVersion, others.otherVersions), (.unplacedMessage, others.unplaced)] {
            tally.add(kind, ids.filter { holdsMore(than: documents, messages[$0]?["message"], id: $0, beforeThinking: beforeThinking.contains($0)) }.count)
        }
        return ChatExport.Conversation(flavour: flavour, id: id, title: Value.nonEmpty(entry["title"] as? String), createdAt: Value.epoch(entry["create_time"]),
                                       updatedAt: Value.epoch(entry["update_time"]), turns: turns, assistantDocuments: documents.list, leftOut: tally.list, warnings: warnings)
    }

    /// The path that was on screen. Without a `current_node` that is in the file, it is the one to the newest ending.
    private static func shownPath(_ messages: [String: [String: Any]], lastShown: String?) -> ([String], [ChatExport.Warning], (otherVersions: Set<String>, unplaced: Set<String>)) {
        let times = messages.compactMapValues { Value.epoch(($0["message"] as? [String: Any])?["create_time"]) }
        let order = Dictionary(uniqueKeysWithValues: times.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.enumerated().map { ($0.element.key, $0.offset) })
        // Exports used to list each message's children as well, which can mend a missing link.
        var children: [String: String] = [:]
        for (id, node) in messages.sorted(by: { $0.key < $1.key }) {
            for case let child as String in node["children"] as? [Any] ?? [] { children[child] = id }
        }
        // Where the tree has its empty first node, a message with an empty link has lost it. Where it has none, those are first messages.
        let hasFirstNode = messages.values.contains { !($0["parent"] is String) && isFirstNode($0) }
        let tree = MessageTree(messages.map { id, node in
            let parent = node["parent"] as? String ?? (hasFirstNode && !isFirstNode(node) ? "the message before \(id)" : nil)
            return MessageTree.Node(id: id, parent: parent, time: times[id], order: order[id])
        }, children: children)
        let named = lastShown.flatMap { tree.contains($0) ? $0 : nil }
        guard let end = named ?? tree.newestEnding else { return ([], lastShown == nil ? [] : [.endingGuessed], ([], [])) }
        let path = tree.path(endingAt: end)
        let guessed = named == nil && (lastShown != nil || tree.endings.count > 1)
        return (path.ids, path.warnings + (guessed ? [.endingGuessed] : []), tree.rest(besides: path))
    }

    /// The node every tree starts with: one without a message, or with the service's own.
    private static func isFirstNode(_ node: [String: Any]) -> Bool {
        guard let message = node["message"] as? [String: Any] else { return true }
        return (message["author"] as? [String: Any])?["role"] as? String == "system"
    }

    // MARK: One message

    /// Whether a message off the path holds anything a person might miss: words, a picture, a file, a canvas or a change to one.
    private static func holdsMore(than documents: AssistantDocuments, _ message: Any?, id: String, beforeThinking: Bool) -> Bool {
        guard let message, !(message is NSNull) else { return false }
        guard let message = message as? [String: Any] else { return true }
        var tally = Tally(), changed = documents
        let turn = turn(message, id: id, beforeThinking: beforeThinking, documents: &changed, tally: &tally)
        return turn != nil || changed.steps > documents.steps || !tally.isBookkeeping
    }

    /// The messages a step of thinking follows. Exports of 2026 no longer mark the assistant's notes to itself right before such a step, and this tells them
    /// from answers (convoviz does the same). One that ended the assistant's turn is an answer all the same: a scheduled task can
    /// think again right after it.
    private static func messagesBeforeThinking(_ messages: [String: [String: Any]]) -> Set<String> {
        Set(messages.values.compactMap { node in
            let type = ((node["message"] as? [String: Any])?["content"] as? [String: Any])?["content_type"] as? String
            return type.map(thinkingTypes.contains) == true ? node["parent"] as? String : nil
        })
    }

    /// The turn a message is, or nil with what it is instead added to the tally or the documents.
    private static func turn(_ message: [String: Any], id: String, beforeThinking: Bool, documents: inout AssistantDocuments, tally: inout Tally) -> ChatExport.Turn? {
        let metadata = message["metadata"] as? [String: Any] ?? [:]
        guard let role = (message["author"] as? [String: Any])?["role"] as? String else { tally.add(.unreadableMessage); return nil }
        // Some messages have their words where the content should be.
        let content = message["content"] as? [String: Any] ?? (message["content"] as? String).map { ["content_type": "text", "parts": [$0]] }
        guard var content else { tally.add(.unreadableMessage); return nil }
        var type = content["content_type"] as? String ?? "text"
        let date = Value.epoch(message["create_time"])

        if metadata["is_visually_hidden_from_conversation"] as? Bool == true || role == "system" || backgroundTypes.contains(type) {
            // Nearly every conversation starts with an empty system message, which is nothing at all.
            if !isEmpty(content, type) { tally.add(.background) }
            return nil
        }
        if role == "tool" {
            tally.addTool((message["author"] as? [String: Any])?["name"] as? String)
            tally.add(.picture, picturesMade(content, metadata))
            return nil
        }
        guard let speaker: ChatExport.Speaker = ["user": .author, "assistant": .assistant][role] else { tally.add(.otherSpeaker, name: role); return nil }
        if speaker == .assistant {
            if let recipient = message["recipient"] as? String, recipient != "all" {
                if !write(recipient, content, id: id, date: date, documents: &documents, tally: &tally) { tally.addTool(recipient) }
                return nil
            }
            let isNote = metadata["is_thinking_preamble_message"] as? Bool ?? (beforeThinking && type == "text" && message["end_turn"] as? Bool != true)
            if thinkingTypes.contains(type) || isNote { tally.add(.reasoning); return nil }
            if toolTypes.contains(type) { tally.add(.toolStep); return nil }
            if let words = Value.nonEmpty((metadata["model_dil_v2"] as? [String: Any])?["fallbackMarkdown"] as? String) {
                // An answer with buttons or forms is program code in the export, which keeps the same answer in words beside it.
                let plain = words.replacingOccurrences(of: #"<escape>([\s\S]*?)</escape>"#, with: "$1", options: .regularExpression)
                content["parts"] = [plain] + (content["parts"] as? [Any] ?? []).filter { !($0 is String) }
                type = "multimodal_text"
            }
        }

        var words = words(of: content, type: type, speaker: speaker, attachments: (metadata["attachments"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }, tally: &tally)
        if speaker == .assistant { words.parts = words.parts.map { CitationMarks.removed(from: $0, tally: &tally) } }
        let text = Value.text(words.parts)
        return text.isEmpty ? nil : ChatExport.Turn(speaker: speaker, date: date, text: text, spoken: words.spoken, messageID: id)
    }

    /// What the service tells the model about the person and the task. Never on screen.
    private static let backgroundTypes: Set<String> = ["user_editable_context", "model_editable_context"]
    private static let thinkingTypes: Set<String> = ["thoughts", "reasoning_recap"]
    /// Content that is a tool's, also when the message does not name one: code it runs, pages it opens and what comes back.
    private static let toolTypes: Set<String> = ["code", "execution_output", "tether_quote", "tether_browsing_code", "tether_browsing_display", "sonic_webpage", "system_error"]

    private static func isEmpty(_ content: [String: Any], _ type: String) -> Bool {
        guard type == "text" else { return false }
        return (content["parts"] as? [Any] ?? []).allSatisfy { ($0 as? String).map { Value.nonEmpty($0) == nil } ?? false } && Value.nonEmpty(content["text"] as? String) == nil
    }

    // MARK: Words and what comes with them

    /// Content of a type nobody has described yet is always named. The author's words in it are read; the assistant's could be a note it never showed.
    private static func words(of content: [String: Any], type: String, speaker: ChatExport.Speaker, attachments: [[String: Any]], tally: inout Tally) -> (parts: [String], spoken: Bool) {
        var texts: [String] = []
        var spoken = false, silent = false
        var recordings = 0, pictures = 0
        let known = type == "text" || type == "multimodal_text"
        if !known { tally.add(.unknownContent, name: type) }
        if let parts = content["parts"] as? [Any] {
            for part in parts where known || speaker == .author {
                if let text = part as? String { texts.append(text); continue }
                let part = part as? [String: Any]
                switch part?["content_type"] as? String {
                case "text":
                    if let text = part?["text"] as? String { texts.append(text) }
                case "audio_transcription":
                    if let text = Value.nonEmpty(part?["text"] as? String) { texts.append(text); spoken = true } else { silent = true }
                case "audio_asset_pointer", "real_time_user_audio_video_asset_pointer", "video_container_asset_pointer":
                    recordings += 1
                case "image_asset_pointer":
                    pictures += 1
                case let other:
                    tally.add(.unknownContent, name: other)
                }
            }
        } else if known, let text = content["text"] as? String {
            texts.append(text)
        } else if known {
            tally.add(.unknownContent, name: type)
        }
        // A recording without a transcript, or a transcript with nothing in it, is speech the export has no words for.
        if spoken { tally.add(.recording, recordings) } else if recordings > 0 || silent { tally.add(.speechWithoutWords, max(recordings, 1)) }

        // An uploaded picture is both a part of the message and in its list of uploads, which has its name.
        let uploads = attachments.map { (name: Value.nonEmpty($0["name"] as? String), isPicture: Value.isPicture(fileName: $0["name"] as? String, mimeType: Value.nonEmpty($0["mime_type"] as? String))) }
        let uploadedPictures = uploads.filter(\.isPicture)
        tally.add(.picture, max(pictures, uploadedPictures.count), names: uploadedPictures.compactMap(\.name))
        for upload in uploads where !upload.isPicture { tally.add(.file, name: upload.name) }
        return (texts, spoken)
    }

    /// Pictures in a tool's answer: ones it was asked to make, and charts drawn by code it ran.
    private static func picturesMade(_ content: [String: Any], _ metadata: [String: Any]) -> Int {
        let parts = (content["parts"] as? [Any] ?? []).filter { ($0 as? [String: Any])?["content_type"] as? String == "image_asset_pointer" }
        let drawn = ((metadata["aggregate_result"] as? [String: Any])?["messages"] as? [Any] ?? []).filter { ($0 as? [String: Any])?["message_type"] as? String == "image" }
        return parts.count + drawn.count
    }

    // MARK: Canvas

    /// Applies a message to the canvas tool. False when it is for any other tool. The payload is JSON, in `text` or, in exports of 2024, in `parts`.
    private static func write(_ recipient: String, _ content: [String: Any], id: String, date: Date?, documents: inout AssistantDocuments, tally: inout Tally) -> Bool {
        guard recipient == "canmore.create_textdoc" || recipient == "canmore.update_textdoc" else { return false }
        let payload = content["text"] as? String ?? (content["parts"] as? [Any] ?? []).compactMap { $0 as? String }.joined()
        let fields = (try? JSONText.parse(Data(payload.utf8)))?.object as? [String: Any]
        let moment = AssistantDocuments.Moment(messageID: id, date: date)
        if recipient == "canmore.create_textdoc" {
            guard let text = fields?["content"] as? String else { tally.add(.documentChange, name: Value.nonEmpty(fields?["name"] as? String)); return true }
            let type = fields?["type"] as? String
            documents.write(id: id, title: fields?["name"] as? String, type: type, isCode: type?.hasPrefix("code") ?? false, text: text, at: moment)
        } else {
            let updates = (fields?["updates"] as? [Any] ?? []).map { $0 as? [String: Any] }
            documents.change(id: documents.latest, at: moment, tally: &tally, updates.map { update in
                { TextChange.pattern(update?["pattern"] as? String, with: update?["replacement"] as? String, everywhere: update?["multiple"] as? Bool == true, in: $0) }
            })
        }
        return true
    }
}
