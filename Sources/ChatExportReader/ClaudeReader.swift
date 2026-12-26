// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Claude: a list of messages, each with content blocks. Since 2026 every message names the one it answers (`parent_message_uuid`); exports from
/// before that have no such links and are read in the file's order.
enum ClaudeReader: ServiceReader {
    static let flavour = ChatExport.Flavour.claude

    static func recognises(_ entry: [String: Any]) -> Bool { entry["chat_messages"] != nil }

    /// What the first messages name as the one before them.
    private static let roots: Set<String> = ["00000000-0000-4000-8000-000000000000", "00000000-0000-0000-0000-000000000000"]

    /// One message, with an id that is unique in the conversation.
    private struct Message {
        var key: String
        var number: Int
        var raw: [String: Any]
        var uuid: String? { raw["uuid"] as? String }
        var date: Date? { Value.date(raw["created_at"]) }
        var sender: String? { raw["sender"] as? String }
        /// The words, and whether any were spoken.
        var text: String
        var spoken: Bool
    }

    static func read(_ entry: [String: Any]) throws -> ChatExport.Conversation {
        guard let list = entry["chat_messages"] as? [Any] else { throw ChatExport.ConversationProblem.noMessages }
        guard let id = entry["uuid"] as? String else { throw ChatExport.ConversationProblem.noID }
        var tally = Tally()
        var messages: [Message] = []
        var keys = Set<String>()
        for (index, item) in list.enumerated() {
            guard let raw = item as? [String: Any] else { tally.add(.unreadableMessage); continue }
            var key = raw["uuid"] as? String ?? "#\(index)"
            if !keys.insert(key).inserted { key = "#\(index)"; keys.insert(key) }
            let (text, spoken) = words(of: raw)
            messages.append(Message(key: key, number: index + 1, raw: raw, text: text, spoken: spoken))
        }

        let (shown, others, warnings) = shownMessages(messages, lastShown: entry["current_leaf_message_uuid"] as? String)
        var turns: [ChatExport.Turn] = []
        var attached: [ChatExport.AttachedDocument] = []
        var documents = AssistantDocuments()
        let failed = failedToolCalls(in: messages)
        for message in shown {
            let speaker: ChatExport.Speaker? = ["human": .author, "user": .author, "assistant": .assistant][message.sender ?? ""]
            if let sender = message.sender, speaker == nil { tally.add(.otherSpeaker, name: sender); continue }
            // Without a sender its words are nobody's. What came with it still says whose it is: only a person attaches a file, only the assistant writes a document.
            attached += attachments(of: message, tally: &tally)
            blocks(of: message, failed: failed, documents: &documents, tally: &tally)
            guard let speaker else { tally.add(.unreadableMessage); continue }
            guard !message.text.isEmpty else { continue }
            turns.append(ChatExport.Turn(speaker: speaker, date: message.date, text: message.text, spoken: message.spoken, messageNumber: message.number, messageID: message.uuid))
        }

        for (kind, keys) in [(ChatExport.LeftOut.Kind.otherVersion, others.otherVersions), (.unplacedMessage, others.unplaced)] {
            tally.add(kind, messages.filter { keys.contains($0.key) && holdsMore(than: documents, $0, failed: failed) }.count)
        }

        // The author's own document is never lost with a question they edited: one that is not attached to the conversation as shown is kept, and says so.
        let shownKeys = Set(shown.map(\.key))
        for message in messages where !shownKeys.contains(message.key) {
            var ignored = Tally()
            for var document in attachments(of: message, tally: &ignored) where !attached.contains(where: { $0.text == document.text }) {
                document.fromOtherVersion = true
                attached.append(document)
            }
        }
        return ChatExport.Conversation(flavour: flavour, id: id, title: Value.nonEmpty(entry["name"] as? String), createdAt: Value.date(entry["created_at"]),
                                       updatedAt: Value.date(entry["updated_at"]), turns: turns, attachedDocuments: attached, assistantDocuments: documents.list,
                                       leftOut: tally.list, warnings: warnings)
    }

    /// The messages of the conversation as it was last shown. The export keeps the versions an edit or a retry replaced, and does not say which
    /// ending was on screen, so it is the one written last.
    private static func shownMessages(_ messages: [Message], lastShown: String?) -> (shown: [Message], others: (otherVersions: Set<String>, unplaced: Set<String>), warnings: [ChatExport.Warning]) {
        guard messages.contains(where: { $0.raw["parent_message_uuid"] is String }) else { return (messages, ([], []), []) }
        // A first message names one of the roots. An export where the first has an empty link uses that for a root; in any other it is a broken link.
        let emptyIsARoot = messages.first?.raw["parent_message_uuid"] is NSNull
        var nodes: [MessageTree.Node] = []
        for message in messages {
            // A message from before links existed answers the one in front of it.
            var parent = message.raw["parent_message_uuid"] == nil ? nodes.last?.id : message.raw["parent_message_uuid"] as? String
            if let id = parent, roots.contains(id) { parent = nil }
            else if parent == nil, message.raw["parent_message_uuid"] != nil, !emptyIsARoot { parent = "the message before \(message.key)" }
            nodes.append(MessageTree.Node(id: message.key, parent: parent, time: message.date, order: message.number))
        }
        let tree = MessageTree(nodes)
        let named = lastShown.flatMap { tree.contains($0) ? $0 : nil }
        guard let end = named ?? tree.newestEnding else { return (messages, ([], []), []) }
        let path = tree.path(endingAt: end)
        let byKey = Dictionary(uniqueKeysWithValues: messages.map { ($0.key, $0) })
        return (path.ids.compactMap { byKey[$0] }, tree.rest(besides: path), path.warnings + (lastShown != nil && named == nil && !roots.contains(lastShown!) ? [.endingGuessed] : []))
    }

    /// Whether a message off the path holds anything a person might miss: words, a picture, a file, a document or a change to one.
    private static func holdsMore(than documents: AssistantDocuments, _ message: Message, failed: Set<String>) -> Bool {
        if !message.text.isEmpty { return true }
        var tally = Tally(), changed = documents
        let attached = attachments(of: message, tally: &tally)
        blocks(of: message, failed: failed, documents: &changed, tally: &tally)
        return !attached.isEmpty || changed.steps > documents.steps || !tally.isBookkeeping
    }

    // MARK: Words

    /// Typed text and speech, from the message's blocks; or from the message itself when its blocks hold no words, as in older exports.
    private static func words(of raw: [String: Any]) -> (text: String, spoken: Bool) {
        var parts: [String] = []
        var spoken = false
        if let whole = raw["content"] as? String { parts.append(whole) }
        for case let block as [String: Any] in raw["content"] as? [Any] ?? [] {
            switch block["type"] as? String {
            case "text": if let text = block["text"] as? String { parts.append(text) }
            case "voice_note": if let text = speech(in: block) { parts.append(text); spoken = true }
            default: break
            }
        }
        let text = Value.text(parts)
        if !text.isEmpty { return (text, spoken) }
        return (Value.text([(raw["text"] as? String ?? "").replacingOccurrences(of: notSupported, with: "")]), false)
    }

    /// What the message's own `text` says in place of a block that is not text. Nobody wrote it.
    private static let notSupported = "```\nThis block is not supported on your current device yet.\n```"

    private static func speech(in block: [String: Any]) -> String? { Value.nonEmpty(block["text"] as? String) ?? Value.nonEmpty(block["transcript"] as? String) }

    // MARK: Files

    /// The attached documents with text. Files without it are counted once each, also when the export lists one in two or three places.
    private static func attachments(of message: Message, tally: inout Tally) -> [ChatExport.AttachedDocument] {
        var found: [ChatExport.AttachedDocument] = []
        var listed: [String] = []                                      // names already accounted for, one for each file
        func countMissing(_ name: String?) { tally.add(Value.isPicture(fileName: name) ? .picture : .file, name: name) }
        for (index, item) in (message.raw["attachments"] as? [Any] ?? []).enumerated() {
            let item = item as? [String: Any]
            let name = Value.nonEmpty(item?["file_name"] as? String)
            if let name { listed.append(name) }
            if let text = Value.nonEmpty(item?["extracted_content"] as? String) {
                found.append(ChatExport.AttachedDocument(fileName: name, text: text, messageNumber: message.number, messageID: message.uuid, date: message.date, index: index))
            } else { countMissing(name) }
        }
        var ids = Set<String>()
        for item in (message.raw["files"] as? [Any] ?? []) + (message.raw["files_v2"] as? [Any] ?? []) {
            let item = item as? [String: Any]
            let name = Value.nonEmpty(item?["file_name"] as? String)
            if let id = (item?["file_uuid"] ?? item?["uuid"]) as? String ?? name, !ids.insert(id).inserted { continue }
            if let name, let place = listed.firstIndex(of: name) { listed.remove(at: place); continue }
            countMissing(name)
        }
        return found
    }

    // MARK: Blocks that are not words

    private static func blocks(of message: Message, failed: Set<String>, documents: inout AssistantDocuments, tally: inout Tally) {
        for (index, item) in (message.raw["content"] as? [Any] ?? []).enumerated() {
            guard let block = item as? [String: Any], let type = block["type"] as? String else { tally.add(.unknownContent); continue }
            switch type {
            case "text": tally.add(.citation, (block["citations"] as? [Any])?.count ?? 0)
            case "voice_note": tally.add(speech(in: block) == nil ? .speechWithoutWords : .recording)
            case "thinking", "redacted_thinking": tally.add(.reasoning)
            case "token_budget", "injected_prompt_block": tally.add(.background)
            case "tool_use":
                let hasFailed = (block["id"] as? String).map(failed.contains) ?? false
                if hasFailed || !write(block, index, message, &documents, &tally) { tally.addTool(block["name"] as? String) }
            case "tool_result":
                tally.add(.toolStep)
                for case let made as [String: Any] in block["content"] as? [Any] ?? [] where made["type"] as? String == "local_resource" {
                    // A file it made and handed over. Its text is only in the export when it was written with one of the tools below.
                    let path = made["file_path"] as? String
                    if let path, documents.contains(path) { continue }
                    let name = Value.nonEmpty(made["name"] as? String) ?? path.map { ($0 as NSString).lastPathComponent }
                    tally.add(Value.isPicture(fileName: name) ? .picture : .file, name: name)
                }
            case "image": tally.add(.picture, name: Value.nonEmpty(block["file_name"] as? String))
            case "document": tally.add(.file, name: Value.nonEmpty(block["file_name"] as? String))
            default: tally.add(.unknownContent, name: type)
            }
        }
    }

    /// The calls whose answer says they failed: what they would have written was never there.
    private static func failedToolCalls(in messages: [Message]) -> Set<String> {
        var failed = Set<String>()
        for message in messages {
            for case let block as [String: Any] in message.raw["content"] as? [Any] ?? [] where block["type"] as? String == "tool_result" && block["is_error"] as? Bool == true {
                if let id = block["tool_use_id"] as? String { failed.insert(id) }
            }
        }
        return failed
    }

    /// Applies a tool call that writes a document. False when it is any other tool.
    private static func write(_ block: [String: Any], _ index: Int, _ message: Message, _ documents: inout AssistantDocuments, _ tally: inout Tally) -> Bool {
        let input = block["input"] as? [String: Any] ?? [:]
        func string(_ keys: String...) -> String? { keys.lazy.compactMap { input[$0] as? String }.first }
        let moment = AssistantDocuments.Moment(messageID: message.uuid, date: message.date)
        switch block["name"] as? String {
        case "artifacts":
            let title = string("title")
            // Without an id, a whole text is a document of its own, so that it can't take another's place. A change is for the one written last.
            let id = string("id")
            switch string("command") ?? "create" {
            case "update":
                documents.change(id: id ?? documents.latest, title: title, at: moment, tally: &tally, [{ TextChange.words(string("old_str"), with: string("new_str"), everywhere: false, in: $0) }])
            case "view":
                return false
            default:                                                   // create and rewrite both give the whole text
                guard let text = string("content") else { documents.change(id: id, title: title, at: moment, tally: &tally, []); break }
                let type = string("type")
                let isCode = type.map { !["text/markdown", "text/plain"].contains($0) } ?? (string("language") != nil)
                documents.write(id: id ?? "\(message.key)/\(index)", title: title, type: type, isCode: isCode, text: text, at: moment)
            }
        case "create_file", "Write":
            guard let path = string("path", "file_path"), let text = string("file_text", "content") else { return false }
            documents.write(id: path, title: (path as NSString).lastPathComponent, type: nil, isCode: !Value.isWriting(fileName: path), text: text, at: moment)
        case "str_replace", "Edit":
            // A change to a file whose text the export does not hold (one the author attached, say) is a tool step like any other.
            guard let path = string("path", "file_path"), documents.contains(path) else { return false }
            documents.change(id: path, at: moment, tally: &tally, [{
                TextChange.words(string("old_str", "old_string"), with: string("new_str", "new_string"), everywhere: input["replace_all"] as? Bool == true, in: $0)
            }])
        default:
            return false
        }
        return true
    }
}
