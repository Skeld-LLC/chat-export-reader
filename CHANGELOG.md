# Changes

0.2.1 is the first public version. The versions before it were used only inside our own apps and can't be downloaded. Their entries stay because the reasons behind the code are in them.

What breaks comes first. A version that is out does not change, so an app can name an exact one.

## 0.2.1 (December 26, 2026)

- The first public version, under the Mozilla Public License 2.0.
- **The same file gives the same answer.** In a damaged ChatGPT export, when messages without a time named a message that is not in the file, the path and the warnings could differ from run to run. Such messages are now taken in the order of their ids. New test: `damagedChatsWithoutTimesReadTheSameEveryTime`.
- The rest of the code is the same as in 0.2.0, apart from the license notice at the top of each file and the wording of some comments.
- README: how to install the package, an example that runs as it stands, new measurements that say what was measured on which machine, and corrections. For a Claude chat it now says when the version that is read can be the wrong one.
- New: `docs/DESIGN.md` with the reasons behind the code, and `THIRD_PARTY.md` with the credit and the license of convoviz.
- Tests: one invented web address in `takingACodeOutJoinsNoWords` is now `https://example.com`. Nothing else in a test changed, apart from the wording of two comments.

## 0.2.0 (December 22, 2026)

Fixes from a code review and a design review of 0.1.0. An ordinary typed chat reads exactly as it did in 0.1.0. A chat that used to come out wrong (voice, edited, damaged, with tools or citation codes) now has other text, so an app that stores imported chats will see it as changed.

### Breaking

- `Conversation.nonTextParts` and `filesWithoutText` are gone. `Conversation.leftOut` lists what is not in the turns by kind, with a count and the names the export has. `count(.picture)` gives one number. `LeftOut.Kind.isBookkeeping` tells tool steps and thinking from things a person might miss.
- `Problem` is split. `FileProblem` is thrown for a whole file; `ConversationProblem` says why one conversation was skipped. The new names: `entryNotAConversation` is `.notAConversation`, `chatgptWithoutID` is `.noID`, `chatgptWithoutMapping` is `.noMessages`, and `claudeConversationShape` is `.noID` or `.noMessages`, whichever it was. `claudeMessageWithoutSender` is gone, because one bad message no longer costs its chat.
- `Flavour` is a struct with named values, like the new kinds, warnings and problems, so a later version can add one without breaking an app's build. A `switch` over it needs a `default`.
- `AttachedDocument` has `fromOtherVersion`.

### Fixed

- Voice chats come out with their words (ChatGPT and Claude), marked `Turn.spoken`. They were empty.
- An edited or retried Claude chat is read as one path, the one written last. Every version used to be mixed in. A document attached to a question that was edited afterwards is still returned.
- What ChatGPT writes to its tools (a memory it saves, a picture it asks for, a canvas) is no longer read as an answer to the author.
- ChatGPT uploads and the pictures it makes are reported. So are Claude's `files_v2`. A file the export lists twice is counted once.
- A ChatGPT chat whose last message is not in the file is read to its newest ending, where it came out empty. A missing message in the middle is bridged, where the chat was cut short. Both leave a warning on the conversation.
- Half an emoji no longer makes the whole file unreadable.
- One damaged message costs that message, not its chat.
- Without `current_node` and without times, the same file gives the same answer every time.
- Words are found where some messages keep them: a message's own `text` when its blocks are empty, content that is a plain string, a text without parts.
- What ChatGPT notes to itself right before a step of thinking is not read as an answer, also in 2026 exports, which no longer mark it.
- A ChatGPT answer with buttons or forms is read as its words, not as the program code it is made of.
- A message by someone who is neither the author nor the assistant is reported, not credited to the assistant. ChatGPT messages without an author are reported too.
- ChatGPT's citation codes are taken out of its answers and counted. A link's label and a place's name stay, and the words around a code are not joined.
- On a Mac, `true` where a date belongs is no longer 1970.

### Added

- `Conversation.assistantDocuments`: what the assistant wrote in Claude artifacts and files and in ChatGPT canvases, as it stood at the end. A type of its own, so it can't be taken for the author's words.
- `Conversation.warnings` and `mayBeIncomplete`.
- `ChatExport.conversationFiles(among:path:)` and `read(files:path:progress:load:)` for exports split over several files.
- `Turn.messageID`, `Reading.skippedFiles`, `Reading.repairedCharacters`, and public initializers on every type.
- A file that holds both services' chats is read whole.

### Tests

102, from 14. Four of the 14 were changed for the new names and lists. The damaged chat in `aDamagedConversationIsSkippedAndNamedAndTheRestRead` is now one whose messages are not a list, because a message without a sender no longer costs its chat; that case has a test of its own.

## 0.1.0 (December 13, 2026)

First version, taken out of an app of ours.
