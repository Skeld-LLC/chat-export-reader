// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

// Kinds, warnings and problems are structs with named values, not enums, so that a later version can add one without breaking an app's build.
// An app that switches over them needs a `default`.

extension ChatExport {
    /// The service an export came from.
    public struct Flavour: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let claude = Flavour(rawValue: "claude")
        public static let chatgpt = Flavour(rawValue: "chatgpt")
    }

    public enum Speaker: Sendable, Equatable { case author, assistant }

    /// One turn of the conversation as shown, with its text as exported (parts joined by a blank line, trimmed at both ends). Two things are
    /// taken out of a text: ChatGPT's citation marks, which are codes and not words and are counted as `.citation`, and the sentence that Claude's
    /// export puts in place of a block it cannot show, which is not counted.
    public struct Turn: Sendable, Equatable {
        public var speaker: Speaker
        public var date: Date?
        public var text: String
        /// Whether any of the text was spoken: it is then the service's transcript, not what someone typed.
        public var spoken: Bool
        /// Claude only: the message's position among all messages of the conversation, counting from 1, including messages with no text.
        public var messageNumber: Int?
        /// The message's id in the export, when it has one.
        public var messageID: String?
        public init(speaker: Speaker, date: Date?, text: String, spoken: Bool = false, messageNumber: Int? = nil, messageID: String? = nil) {
            self.speaker = speaker; self.date = date; self.text = text; self.spoken = spoken; self.messageNumber = messageNumber; self.messageID = messageID
        }
    }

    /// Claude only: a document the author attached, with the text the export extracted from it.
    public struct AttachedDocument: Sendable, Equatable {
        /// The file's name, nil when the export gives none (or only white space).
        public var fileName: String?
        public var text: String
        /// The message it came with: its position among all messages (from 1), its uuid when the export has one, and its date.
        public var messageNumber: Int
        public var messageID: String?
        public var date: Date?
        /// Its place in that message's attachment list, from 0.
        public var index: Int
        /// True when it came with a message the author edited afterwards, and is not attached to the conversation as shown.
        public var fromOtherVersion: Bool
        public init(fileName: String?, text: String, messageNumber: Int, messageID: String? = nil, date: Date? = nil, index: Int = 0, fromOtherVersion: Bool = false) {
            self.fileName = fileName; self.text = text; self.messageNumber = messageNumber; self.messageID = messageID; self.date = date; self.index = index
            self.fromOtherVersion = fromOtherVersion
        }
    }

    /// A document the ASSISTANT wrote beside the conversation: a Claude artifact or file, or a ChatGPT canvas, as it stood at the end. These are
    /// never the author's own words, which is why they are a type of their own.
    public struct AssistantDocument: Sendable, Equatable {
        /// Unique in its conversation, and the same in a later export: the artifact's id, the file's path, or the id of the message that made the canvas.
        public var id: String
        public var title: String?
        /// The service's own name for its type ("text/markdown", "document", "code/python"), when it gives one.
        public var type: String?
        /// Whether it is program code or a web page or drawing made of code, and not writing.
        public var isCode: Bool
        public var text: String
        /// The message that last changed it, and when.
        public var messageID: String?
        public var date: Date?
        /// How many times it was written or changed. Only the last version is in `text`.
        public var versions: Int
        /// Changes the export lists that could not be applied (also counted as `.documentChange`). Above 0, `text` may not be what was shown.
        public var changesNotApplied: Int
        public init(id: String, title: String?, type: String? = nil, isCode: Bool = false, text: String, messageID: String? = nil, date: Date? = nil, versions: Int = 1, changesNotApplied: Int = 0) {
            self.id = id; self.title = title; self.type = type; self.isCode = isCode; self.text = text; self.messageID = messageID; self.date = date
            self.versions = versions; self.changesNotApplied = changesNotApplied
        }
    }

    /// Something in a conversation that is not in its turns or documents: what kind, how many, and their names where the export has names.
    public struct LeftOut: Sendable, Equatable {
        public struct Kind: RawRepresentable, Hashable, Sendable {
            public var rawValue: String
            public init(rawValue: String) { self.rawValue = rawValue }

            /// Pictures, attached or made by the assistant.
            public static let picture = Kind(rawValue: "picture")
            /// Files the export names without their text.
            public static let file = Kind(rawValue: "file")
            /// Speech the export has no words for.
            public static let speechWithoutWords = Kind(rawValue: "speechWithoutWords")
            /// Messages that belong to an edited question or a retried answer, not to the conversation as shown.
            public static let otherVersion = Kind(rawValue: "otherVersion")
            /// Messages the export does not connect to the rest.
            public static let unplacedMessage = Kind(rawValue: "unplacedMessage")
            /// Messages too damaged to read: not a message, or not saying who wrote it.
            public static let unreadableMessage = Kind(rawValue: "unreadableMessage")
            /// Messages from someone who is neither the author nor the assistant. `names` holds what the export calls them.
            public static let otherSpeaker = Kind(rawValue: "otherSpeaker")
            /// Changes to an assistant's document that could not be applied. `names` holds the documents' titles.
            public static let documentChange = Kind(rawValue: "documentChange")
            /// Content of a type this version does not know. `names` holds the types.
            public static let unknownContent = Kind(rawValue: "unknownContent")
            /// Links from a text to its sources.
            public static let citation = Kind(rawValue: "citation")
            /// Bookkeeping: recordings whose words were read.
            public static let recording = Kind(rawValue: "recording")
            /// Bookkeeping: what the assistant sent to its tools, and what they answered. `names` holds each tool once.
            public static let toolStep = Kind(rawValue: "toolStep")
            /// Bookkeeping: the assistant's thinking.
            public static let reasoning = Kind(rawValue: "reasoning")
            /// Bookkeeping: instructions and context the service added and does not show.
            public static let background = Kind(rawValue: "background")

            /// The order kinds are listed in, which is also the order an app would tell a person about them.
            static let known: [Kind] = [.speechWithoutWords, .unreadableMessage, .unplacedMessage, .otherSpeaker, .unknownContent, .documentChange, .picture, .file,
                                        .otherVersion, .citation, .recording, .toolStep, .reasoning, .background]
            /// True for what an ordinary conversation is full of and nobody would miss. An app can leave these out of what it tells a person.
            public var isBookkeeping: Bool { [.recording, .toolStep, .reasoning, .background].contains(self) }
            /// True when words of the conversation may be lost with it.
            var mayHoldWords: Bool { [.speechWithoutWords, .unreadableMessage, .unplacedMessage, .otherSpeaker, .unknownContent].contains(self) }
        }
        public var kind: Kind
        public var count: Int
        /// In the order they appear, for the ones that have a name; so there can be fewer names than `count`.
        public var names: [String]
        public init(kind: Kind, count: Int, names: [String] = []) { self.kind = kind; self.count = count; self.names = names }
    }

    /// Something about a whole conversation that makes its turns less certain.
    public struct Warning: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// The conversation starts at a message that answers one the file does not hold.
        public static let beginningMissing = Warning(rawValue: "beginningMissing")
        /// A link between two messages is broken, mostly because one in the middle is not in the file. They were joined by the export's other links, or by
        /// their order.
        public static let messageMissing = Warning(rawValue: "messageMissing")
        /// The export does not say, or says wrongly, which of several endings was on screen. The newest was read.
        public static let endingGuessed = Warning(rawValue: "endingGuessed")
        /// Half characters (usually a cut emoji) made the file unreadable and were replaced with U+FFFD; this conversation holds that character.
        public static let charactersReplaced = Warning(rawValue: "charactersReplaced")
    }

    public struct Conversation: Sendable, Equatable {
        public var flavour: Flavour
        /// Claude's `uuid`, or ChatGPT's `conversation_id` (else `id`).
        public var id: String
        /// The export's own title, nil when it is missing or only white space.
        public var title: String?
        public var createdAt: Date?
        public var updatedAt: Date?
        /// The turns with text, in order, of the one path that was read: for ChatGPT the one last shown, for Claude the one written last. Other versions of edited questions and retried answers, tool
        /// messages and hidden messages are not turns; they are in `leftOut`.
        public var turns: [Turn]
        public var attachedDocuments: [AttachedDocument]
        /// Documents the assistant wrote, in the order it started them.
        public var assistantDocuments: [AssistantDocument]
        /// What is not in the turns or documents, one entry for each kind.
        public var leftOut: [LeftOut]
        public var warnings: [Warning]

        public init(flavour: Flavour, id: String, title: String? = nil, createdAt: Date? = nil, updatedAt: Date? = nil, turns: [Turn] = [], attachedDocuments: [AttachedDocument] = [],
                    assistantDocuments: [AssistantDocument] = [], leftOut: [LeftOut] = [], warnings: [Warning] = []) {
            self.flavour = flavour; self.id = id; self.title = title; self.createdAt = createdAt; self.updatedAt = updatedAt; self.turns = turns
            self.attachedDocuments = attachedDocuments; self.assistantDocuments = assistantDocuments; self.leftOut = leftOut; self.warnings = warnings
        }

        /// The first author turn's text, for an app that names an untitled conversation by its first words.
        public var firstAuthorText: String? { turns.first { $0.speaker == .author }?.text }

        /// How many of one kind were left out.
        public func count(_ kind: LeftOut.Kind) -> Int { leftOut.first { $0.kind == kind }?.count ?? 0 }

        /// True when something that was said may be missing from `turns`, or the turns may not be the ones that were on screen.
        public var mayBeIncomplete: Bool { !warnings.isEmpty || leftOut.contains { $0.kind.mayHoldWords } }

        var holdsReplacementCharacter: Bool {
            ([title].compactMap { $0 } + turns.map(\.text) + attachedDocuments.map(\.text) + assistantDocuments.map(\.text)).contains { $0.unicodeScalars.contains("\u{FFFD}") }
        }
    }

    /// Why a whole file could not be read.
    public struct FileProblem: RawRepresentable, Hashable, Sendable, Error {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// The file is not JSON.
        public static let notJSON = FileProblem(rawValue: "notJSON")
        /// The file is an empty list.
        public static let empty = FileProblem(rawValue: "empty")
        /// The file is JSON, but not a list holding a Claude or ChatGPT conversation; or there was no file to read.
        public static let notAnExport = FileProblem(rawValue: "notAnExport")
        /// `load` returned nil for it.
        public static let couldNotBeOpened = FileProblem(rawValue: "couldNotBeOpened")
    }

    /// Why one conversation could not be read.
    public struct ConversationProblem: RawRepresentable, Hashable, Sendable, Error {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// The entry of the list is not an object.
        public static let notAConversation = ConversationProblem(rawValue: "notAConversation")
        /// It has no id of its own (Claude's `uuid`; ChatGPT's `conversation_id` or `id`).
        public static let noID = ConversationProblem(rawValue: "noID")
        /// It has no list of messages (Claude's `chat_messages`; ChatGPT's `mapping`).
        public static let noMessages = ConversationProblem(rawValue: "noMessages")
    }

    /// A conversation that could not be read. `title` and `id` are what the entry says, when it says it.
    public struct Skipped: Sendable, Equatable {
        public var title: String?
        public var id: String?
        public var problem: ConversationProblem
        public init(title: String? = nil, id: String? = nil, problem: ConversationProblem) { self.title = title; self.id = id; self.problem = problem }
    }

    /// One file of a split export that could not be read.
    public struct SkippedFile: Sendable, Equatable {
        public var path: String
        public var problem: FileProblem
        public init(path: String, problem: FileProblem) { self.path = path; self.problem = problem }
    }

    public struct Reading: Sendable, Equatable {
        /// The service of the first conversation. Every `Conversation` says its own.
        public var flavour: Flavour
        /// How many entries the file's list holds; for a split export, all files together.
        public var entries: Int
        public var conversations: [Conversation]
        /// In the order the entries are in the file.
        public var skipped: [Skipped]
        /// Only from `read(files:)`.
        public var skippedFiles: [SkippedFile]
        /// Half characters replaced with U+FFFD because Foundation's JSON reader does not accept them. The conversations that hold one have a warning.
        public var repairedCharacters: Int
        public init(flavour: Flavour, entries: Int, conversations: [Conversation] = [], skipped: [Skipped] = [], skippedFiles: [SkippedFile] = [], repairedCharacters: Int = 0) {
            self.flavour = flavour; self.entries = entries; self.conversations = conversations; self.skipped = skipped; self.skippedFiles = skippedFiles
            self.repairedCharacters = repairedCharacters
        }

        mutating func append(_ part: Reading) {
            entries += part.entries; conversations += part.conversations; skipped += part.skipped; repairedCharacters += part.repairedCharacters
        }
    }

    /// Progress for a long file: `begin` once with the number of entries, then `beforeEach` (which may throw to stop, for a cancel) and
    /// `afterEach` around every entry.
    public struct Progress: Sendable {
        public var begin: @Sendable (Int) -> Void
        public var beforeEach: @Sendable () throws -> Void
        public var afterEach: @Sendable () -> Void
        public init(begin: @escaping @Sendable (Int) -> Void = { _ in }, beforeEach: @escaping @Sendable () throws -> Void = {}, afterEach: @escaping @Sendable () -> Void = {}) {
            self.begin = begin; self.beforeEach = beforeEach; self.afterEach = afterEach
        }
    }
}

/// Counts what is left out while a conversation is read.
struct Tally {
    private var counts: [ChatExport.LeftOut.Kind: Int] = [:]
    private var names: [ChatExport.LeftOut.Kind: [String]] = [:]

    mutating func add(_ kind: ChatExport.LeftOut.Kind, _ count: Int = 1, name: String? = nil) { add(kind, count, names: [name].compactMap { $0 }) }

    mutating func add(_ kind: ChatExport.LeftOut.Kind, _ count: Int, names new: [String]) {
        guard count > 0 else { return }
        counts[kind, default: 0] += count
        names[kind, default: []] += new
    }

    /// One step of a tool. A conversation can hold hundreds, so each name is kept once.
    mutating func addTool(_ name: String?) {
        let name = Value.nonEmpty(name)
        add(.toolStep, name: name.flatMap { names[.toolStep]?.contains($0) == true ? nil : $0 })
    }

    /// Whether there is nothing in it that a person might miss.
    var isBookkeeping: Bool { counts.keys.allSatisfy(\.isBookkeeping) }

    var list: [ChatExport.LeftOut] {
        ChatExport.LeftOut.Kind.known.compactMap { kind in counts[kind].map { ChatExport.LeftOut(kind: kind, count: $0, names: names[kind] ?? []) } }
    }
}
