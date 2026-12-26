// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

// Builds the invented exports the tests read. The shapes follow what open-source readers of these exports describe; nobody's conversation is in here.
import Foundation
import Testing
@testable import ChatExportReader

func json(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value) }

/// Reads one conversation, the way an app would.
func readOne(_ conversation: [String: Any]) throws -> ChatExport.Conversation {
    let reading = try ChatExport.read(json: json([conversation]))
    #expect(reading.skipped.isEmpty)
    return try #require(reading.conversations.first)
}

extension ChatExport.Conversation {
    var texts: [String] { turns.map(\.text) }
    /// What was left out, as "kind count name name", for one comparison.
    var report: [String] { leftOut.map { ([$0.kind.rawValue, String($0.count)] + $0.names).joined(separator: " ") } }
}

enum Claude {
    static let root = "00000000-0000-4000-8000-000000000000"

    static func text(_ s: String) -> [String: Any] { ["type": "text", "text": s] }
    static func tool(_ name: String, _ input: [String: Any], id: String? = nil) -> [String: Any] {
        var block: [String: Any] = ["type": "tool_use", "name": name, "input": input]
        if let id { block["id"] = id }
        return block
    }

    /// `after` is the id of the message it answers; nil leaves the link out, as exports before 2026 did.
    static func message(_ id: String?, after: String?, _ sender: String?, _ content: Any?, at: String = "2026-11-02T08:00:00.000000Z", _ extra: [String: Any] = [:]) -> [String: Any] {
        var m: [String: Any] = ["created_at": at]
        if let id { m["uuid"] = id }
        if let after { m["parent_message_uuid"] = after }
        if let sender { m["sender"] = sender }
        if let content { m["content"] = content }
        return m.merging(extra) { _, new in new }
    }

    static func chat(_ messages: [Any], _ extra: [String: Any] = [:]) -> [String: Any] { ["uuid": "c", "name": "Harbour", "chat_messages": messages].merging(extra) { _, new in new } }
}

enum GPT {
    static func text(_ s: String) -> [String: Any] { ["content_type": "text", "parts": [s]] }

    /// One entry of the mapping. `after` nil is the first; `at` nil leaves the time empty.
    static func node(_ id: String, after: String?, _ role: String?, _ content: Any?, at: Double? = 1_790_000_000, to recipient: String? = "all", _ metadata: [String: Any] = [:]) -> (String, Any) {
        var message: [String: Any] = ["id": id, "metadata": metadata, "create_time": at ?? NSNull()]
        if let role { message["author"] = ["role": role] }
        if let content { message["content"] = content }
        if let recipient { message["recipient"] = recipient }
        return (id, ["id": id, "parent": after ?? NSNull(), "message": message] as [String: Any])
    }

    /// `children` adds the lists of children that exports held until 2026.
    static func chat(_ nodes: [(String, Any)], current: String?, children: [String: [String]] = [:]) -> [String: Any] {
        var mapping = Dictionary(uniqueKeysWithValues: nodes)
        for (id, list) in children { if var node = mapping[id] as? [String: Any] { node["children"] = list; mapping[id] = node } }
        var c: [String: Any] = ["conversation_id": "g", "title": "Harbour", "mapping": mapping]
        if let current { c["current_node"] = current }
        return c
    }
}
