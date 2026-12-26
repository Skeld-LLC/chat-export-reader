// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// The messages of a conversation as the exports link them. An edited question or a retried answer starts another branch at the message before
/// it, and the export keeps every branch. What was on screen is one path, from the first message to the last one shown.
struct MessageTree {
    struct Node {
        var id: String
        var parent: String?
        var time: Date?
        /// Its place in the order the messages were written, as well as the export tells: used where a link is broken, and to choose between equal times.
        var order: Int?
    }

    struct Path {
        /// From the first message to the last.
        var ids: [String]
        var warnings: [ChatExport.Warning] = []
    }

    private var nodes: [String: Node]
    /// Nodes whose parent is not in the file and was replaced by the best guess.
    private var rejoined: Set<String> = []
    /// What stands in for each parent that is not in the file. Two messages that name the same one are versions of each other, so they are joined to the same place.
    private var bridges: [String: String] = [:]
    /// Every message that another one names as its parent. Joining a message that nothing follows can't make a loop.
    private var followed: Set<String>

    /// `children`: the parent a message has according to its parent's own list, in exports that hold such lists.
    init(_ list: [Node], children: [String: String] = [:]) {
        nodes = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        followed = Set(list.compactMap(\.parent))
        let ordered = nodes.values.filter { $0.order != nil }.sorted { ($0.order!, $0.id) < ($1.order!, $1.id) }
        // The first message has nothing before it. Others that name the same missing parent are other versions of the first message.
        let start = ordered.first?.parent
        for (place, node) in ordered.enumerated() where place > 0 && node.parent != start { rejoin(node, before: ordered[place - 1].id, children: children) }
        // By id: `list` can come from a dictionary, whose order changes from run to run.
        for node in list.filter({ $0.order == nil }).sorted(by: { $0.id < $1.id }) { rejoin(node, before: nil, children: children) }
    }

    private mutating func rejoin(_ node: Node, before previous: String?, children: [String: String]) {
        guard let parent = node.parent, nodes[parent] == nil else { return }
        guard let found = [children[node.id], children[parent], bridges[parent], previous].compactMap({ $0 }).first(where: {
            nodes[$0] != nil && $0 != node.id && !(followed.contains(node.id) && walk(from: $0).ids.contains(node.id))
        }) else { return }
        nodes[node.id]?.parent = found
        rejoined.insert(node.id)
        followed.insert(found)
        if bridges[parent] == nil { bridges[parent] = found }
    }

    func contains(_ id: String) -> Bool { nodes[id] != nil }

    /// The ids from `id` up to where the links end, and what they end at: nil at a first message, else the id that is not in the file, or a loop.
    private func walk(from id: String) -> (ids: [String], end: End) {
        var ids: [String] = []
        var seen = Set<String>()
        var cursor: String? = id
        while let current = cursor {
            guard let node = nodes[current] else { return (ids, .missing(current)) }
            guard seen.insert(current).inserted else { return (ids, .loop) }
            ids.append(current)
            cursor = node.parent
        }
        return (ids, .start)
    }

    private enum End: Equatable { case start, missing(String), loop }

    func path(endingAt id: String) -> Path {
        let (ids, end) = walk(from: id)
        var warnings: [ChatExport.Warning] = []
        if end != .start { warnings.append(.beginningMissing) }
        if ids.contains(where: rejoined.contains) { warnings.append(.messageMissing) }
        return Path(ids: ids.reversed(), warnings: warnings)
    }

    /// The messages nothing follows.
    var endings: [String] {
        let followed = Set(nodes.values.compactMap(\.parent))
        return nodes.keys.filter { !followed.contains($0) }
    }

    /// The ending written last. The same file always gives the same answer: equal times go to the later in order, then to the id.
    var newestEnding: String? {
        let endings = endings
        return (endings.isEmpty ? Array(nodes.keys) : endings).map { id -> (time: Date, order: Int, id: String) in
            let node = nodes[id]!
            // An ending with no time of its own is as new as the message it follows.
            let time = node.time ?? walk(from: id).ids.lazy.compactMap { nodes[$0]?.time }.first
            return (time ?? .distantPast, node.order ?? -1, id)
        }.max { $0 < $1 }?.id
    }

    /// The messages that are not on the path: those on another branch of the same conversation, and those nothing connects to it.
    func rest(besides path: Path) -> (otherVersions: Set<String>, unplaced: Set<String>) {
        let shown = Set(path.ids)
        let start = path.ids.first.flatMap { nodes[$0]?.parent }
        var known: [String: Bool] = [:]                       // whether a message off the path belongs to the same conversation
        for id in nodes.keys where !shown.contains(id) && known[id] == nil {
            var chain: [String] = []
            var seen = Set<String>()
            var cursor: String? = id
            var belongs = false
            while true {
                guard let current = cursor, let node = nodes[current] else { belongs = cursor == start; break }
                if shown.contains(current) { belongs = true; break }
                if let answer = known[current] { belongs = answer; break }
                guard seen.insert(current).inserted else { break }
                chain.append(current)
                cursor = node.parent
            }
            for link in chain { known[link] = belongs }
        }
        return (Set(known.filter(\.value).keys), Set(known.filter { !$0.value }.keys))
    }
}
