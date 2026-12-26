// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Claude and ChatGPT conversation exports, read into conversations with turns. What was said is read, typed or spoken; what is left out is
/// listed by kind in `Conversation.leftOut`. One damaged message costs that message, one damaged conversation costs that
/// conversation, and the rest of the file is still read.
/// The reader writes no wording of its own for people to read: an app words its errors, headings and notes on top.
///
/// `Model.swift` holds what a reading is made of. Each service has its own small reader (`ClaudeReader`, `ChatGPTReader`) that returns the same
/// `Conversation`; a third service is one more `ServiceReader` in `services`.
public enum ChatExport {
    static var services: [any ServiceReader.Type] { [ClaudeReader.self, ChatGPTReader.self] }

    /// The service of a parsed JSON value: the first element that is a conversation decides; an element that is not one does not hide the rest.
    public static func detect(_ json: Any) -> Flavour? {
        guard let array = json as? [Any] else { return nil }
        for case let item as [String: Any] in array {
            if let service = service(of: item) { return service.flavour }
        }
        return nil
    }

    private static func service(of entry: [String: Any]) -> (any ServiceReader.Type)? { services.first { $0.recognises(entry) } }

    /// Reads one file. Throws a `FileProblem` when there is nothing in it to read; an error thrown by `progress.beforeEach` is passed on. Every
    /// other problem skips one conversation and is listed in `skipped`, even when no conversation could be read.
    public static func read(json data: Data, progress: Progress? = nil) throws -> Reading {
        let (object, repaired) = try JSONText.parse(data)
        if let array = object as? [Any], array.isEmpty { throw FileProblem.empty }
        guard let flavour = detect(object), let items = object as? [Any] else { throw FileProblem.notAnExport }
        var reading = Reading(flavour: flavour, entries: items.count, repairedCharacters: repaired)
        progress?.begin(items.count)
        for item in items {
            try progress?.beforeEach()
            defer { progress?.afterEach() }
            guard let entry = item as? [String: Any] else {
                reading.skipped.append(Skipped(problem: .notAConversation))
                continue
            }
            // An entry no service recognizes is read as the file's own service, which knows what is missing.
            let reader = service(of: entry) ?? services.first { $0.flavour == flavour } ?? ClaudeReader.self
            do {
                var conversation = try reader.read(entry)
                if repaired > 0, conversation.holdsReplacementCharacter { conversation.warnings.append(.charactersReplaced) }
                reading.conversations.append(conversation)
            } catch let problem as ConversationProblem {
                reading.skipped.append(Skipped(title: Value.nonEmpty((entry["name"] as? String) ?? (entry["title"] as? String)),
                                               id: (entry["uuid"] as? String) ?? (entry["conversation_id"] as? String) ?? (entry["id"] as? String), problem: problem))
            }
        }
        return reading
    }

    // MARK: Exports in several files

    /// The conversation files among the entries of an export (a zip's or a folder's), in reading order: `conversations.json`, or the parts
    /// `conversations-000.json`, `conversations-001.json` and so on that large exports come in. Opening the zip is the app's.
    public static func conversationFiles<File>(among files: [File], path: (File) -> String) -> [File] {
        files.map { (file: $0, path: path($0)) }.filter { entry in
            let parts = entry.path.split(separator: "/")
            guard let name = parts.last?.lowercased(), parts.first != "__MACOSX" else { return false }
            return name.hasPrefix("conversations") && name.hasSuffix(".json")
        }.sorted { $0.path.compare($1.path, options: [.numeric, .caseInsensitive]) == .orderedAscending }.map(\.file)
    }

    /// Reads the parts of one export as one reading. `load` is called for one file at a time, so only one is in memory; it returns nil for a
    /// file the app could not open, and an error it throws stops the reading. A part that cannot be read is listed in `skippedFiles` and the
    /// others are read; an empty part is not a problem when another holds conversations. Throws the first part's problem when no part could be read.
    ///
    /// With one file, progress counts conversations; with several it counts files. `beforeEach` is called before every conversation either way.
    public static func read<File>(files: [File], path: (File) -> String, progress: Progress? = nil, load: (File) throws -> Data?) throws -> Reading {
        guard !files.isEmpty else { throw FileProblem.notAnExport }
        let several = files.count > 1
        var whole: Reading?
        var skipped: [SkippedFile] = []
        var firstProblem: FileProblem?
        if several { progress?.begin(files.count) }
        for file in files {
            try progress?.beforeEach()
            defer { if several { progress?.afterEach() } }
            do {
                guard let data = try load(file) else { throw FileProblem.couldNotBeOpened }
                let part = try read(json: data, progress: several ? progress.map { Progress(beforeEach: $0.beforeEach) } : progress)
                if whole == nil { whole = part } else { whole?.append(part) }
            } catch let problem as FileProblem {
                if firstProblem == nil || firstProblem == .empty { firstProblem = problem }
                if problem != .empty { skipped.append(SkippedFile(path: path(file), problem: problem)) }
            }
        }
        guard var reading = whole else { throw firstProblem ?? .empty }
        reading.skippedFiles = skipped
        return reading
    }
}

/// Reads one service's conversations. A reader never throws for one message: it counts the message and goes on.
protocol ServiceReader {
    static var flavour: ChatExport.Flavour { get }
    /// Whether an entry of the file's list is this service's conversation, however damaged.
    static func recognises(_ entry: [String: Any]) -> Bool
    /// Throws a `ConversationProblem` when the conversation has no id or no messages to read.
    static func read(_ entry: [String: Any]) throws -> ChatExport.Conversation
}
