# ChatExportReader

A Swift package that reads the conversation exports of Claude and ChatGPT (from each service's "export your data") into conversations with turns: who spoke, when, and what they said, typed or spoken. Foundation only, no dependencies.

**It has not read a real export yet.** What it knows about the two formats was learned from other people's open-source readers and from descriptions of exports, and every test is on invented files. Neither service documents its format, and both change it without notice. Try it on an export of your own before you rely on it: compare `leftOut` and `warnings` with what you see on screen. `unknownContent` is the first sign of a change.

## Install

```swift
dependencies: [
    .package(url: "https://github.com/Skeld-LLC/chat-export-reader", exact: "0.2.1"),
],
targets: [
    .target(name: "MyApp", dependencies: [.product(name: "ChatExportReader", package: "chat-export-reader")]),
]
```

In Xcode: File, Add Package Dependencies, then the same address. Swift 6 or later, macOS 13 or iOS 16 or later. It also builds on Linux, which is where the tests run.

## Use

```swift
import Foundation
import ChatExportReader

let data = try Data(contentsOf: URL(fileURLWithPath: "export/conversations.json"))
let reading = try ChatExport.read(json: data)        // throws a FileProblem when there is nothing to read
for conversation in reading.conversations {
    print(conversation.title ?? conversation.firstAuthorText ?? "Untitled")
    for turn in conversation.turns { print(turn.speaker, turn.date as Any, turn.text) }
    for left in conversation.leftOut where !left.kind.isBookkeeping { print("not read:", left.count, left.kind.rawValue, left.names) }
    if conversation.mayBeIncomplete { print("something may be missing:", conversation.warnings.map(\.rawValue)) }
}
for skipped in reading.skipped { print(skipped.title ?? "Untitled", skipped.problem.rawValue) }
```

Large ChatGPT exports come in parts (`conversations-000.json`, `conversations-001.json`). Open the zip your own way and hand over its entries, or the files of the unpacked folder. One part is in memory at a time:

```swift
let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: "export"), includingPropertiesForKeys: nil)
let parts = ChatExport.conversationFiles(among: files, path: \.path)
let whole = try ChatExport.read(files: parts, path: \.path) { try Data(contentsOf: $0) }
print(whole.conversations.count, "conversations,", whole.skippedFiles.count, "files that could not be read")
```

## How it reads

- **What is left out is listed.** What is not in the turns is in `leftOut`, by kind: pictures, files, speech without words, other versions, damaged messages, content of a type it does not know, and so on, with names where the export has them. Tool steps and the assistant's thinking are listed too, marked `isBookkeeping`, because ordinary chats are full of them.
- **One version of the conversation is read.** Both services keep every version of an edited question or a retried answer. One path is read, and the others are counted. ChatGPT says which path was on screen, and that one is read. Claude does not say, so it is the one written last. That is the wrong one for somebody who went back to an older version and wrote nothing after it. Claude exports from before 2026 have no links between messages. They are read in the file's order, and other versions in them cannot be told apart.
- **The assistant's writing is kept apart from the author's.** Claude's artifacts and files and ChatGPT's canvases come back as `assistantDocuments`, as they stood at the end. Documents the author attached to a Claude chat come back as `attachedDocuments` with their text. (ChatGPT exports give only the names of uploads.)
- **Damage costs as little as it can.** One bad message costs that message. A missing one, or an empty link, is bridged where the export allows it, and the conversation gets a warning. A conversation that cannot be read at all is in `skipped`, with its title and id when it has them. Half an emoji, which would make the whole file unreadable, is replaced with U+FFFD.
- **Text is as exported**, trimmed at both ends. Two things are taken out: ChatGPT's citation codes (`【4:0†tides.pdf】`), from the assistant's text only, and the sentence that Claude's export puts in place of a block it cannot show, which is not counted. An answer with buttons or forms is program code in the export; the plain version the export keeps beside it is read.
- **Dates are dates or nothing.** ISO 8601 with or without fractions for Claude; seconds since 1970 for ChatGPT, where a value outside the years 1000 to 9999 is left out as damaged.
- **The same file gives the same answer**, every time.
- **No wording of its own.** The app words every kind, warning and problem, and decides how turns are shown and how an untitled conversation is named. Kinds, warnings and problems are structs with named values, so a new one does not break an app's build.
- **Progress and cancel.** `begin` gets the number of conversations (or of files, for an export in parts), `beforeEach` may throw to stop, and `afterEach` counts.

[docs/DESIGN.md](docs/DESIGN.md) says why it works this way.

## What it does not do

- **It does not open the zip.** That is the app's part, and so is every word a person reads.
- **Not read:** pictures, recordings, files the export only names, web addresses behind citations, Claude's projects and memories (they come in files of their own), and files Claude made by running a program, such as Word documents.
- **Canvas changes made by hand** are not in what the assistant sent, so a canvas the author typed in may differ from what was on screen.
- **It is not made for little memory.** A file is parsed whole. The table shows what that cost on two invented exports of 1,000 plain chats with 40 messages each, measured on December 26, 2026 on Linux (a cloud machine with an Intel Xeon at 2.1 GHz, two processor cores, Swift 6.2, release build, three runs, other work going on beside it). Memory is the most the program used, with the file itself in it. There are no figures for a Mac or an iPhone.

| Invented export | Time | Memory |
|---|---|---|
| Claude, 102 MB | 2.2 to 2.6 seconds | 492 MB |
| ChatGPT, 101 MB | 3.3 to 4.9 seconds | 727 MB |

## Adding a service

One file in this package: an enum that adopts `ServiceReader` (is this entry yours, and read it into a `Conversation`), added to `ChatExport.services`. `MessageTree` finds the path that was shown for any export whose messages name the one before them.

## Other readers

Looked at on December 26, 2026:

- [convoviz](https://github.com/mohamed-chs/convoviz) 2.0.1 turns the exports of both services into Markdown notes. It is written in Python. Much of what this package knows about the formats was learned from its code and its notes on the formats.
- [echomine](https://pypi.org/project/echomine/) 1.5.0 is a library and a command for searching the exports of both. It is written in Python too.
- [ai-data-ownership](https://github.com/Ibragim1224/ai-data-ownership) is an iPhone app and a Swift package that look for personal data in exports, those of Claude and ChatGPT among them. Its license lets people read the code and not reuse it.

An app that wants to use one of the Python tools has to carry Python with it. This package is for Swift apps that don't want to. If you work in Python, or want finished Markdown files, take one of those.

## Tests

`swift test` runs 103 tests on invented exports. `.github/workflows/test.yml` runs them on Linux where GitHub Actions is turned on.

[CHANGELOG.md](CHANGELOG.md) says what changed.

## License

Copyright Skeld LLC.

This package is under the Mozilla Public License 2.0. The full text is in [LICENSE](LICENSE).

A few short pieces follow convoviz, which is under the MIT License. [THIRD_PARTY.md](THIRD_PARTY.md) names them and has its license.

Claude is a product of Anthropic, and ChatGPT of OpenAI. Neither company made or checked this package.
