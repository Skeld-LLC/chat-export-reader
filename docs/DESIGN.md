# Design

What was chosen, and why.

## One path through the conversation

Both services export every version of an edited question or a retried answer. The turns are one path, from the first message to the last one shown. Mixing versions would put words next to each other that never stood there. The other versions are counted as `.otherVersion`.

ChatGPT names the last message shown (`current_node`). Claude does not, so it is the message written last. That is wrong for somebody who went back to an older version and wrote nothing after it. If an export does name it (`current_leaf_message_uuid`), that is believed.

There is one exception. A document the author attached to a question they later edited is returned, marked `fromOtherVersion`. It is the author's own text and may be nowhere else.

Every message on another version counts, also one that was only a picture, an artifact or a canvas. Messages with nothing but bookkeeping in them do not.

## A broken link is bridged

A message can name one that is not in the file. It is then joined to the message whose list holds it, or else to the one written just before it, and the conversation gets the warning `.messageMissing`. A ChatGPT message without a time can only be joined through such a list. Without one the reading starts there, with the warning `.beginningMissing`, and the messages before it are counted as `.unplacedMessage`. Stopping there would lose everything before the gap without a word.

Two messages that name the same missing one are versions of each other and are joined to the same place, so an edit right after a gap is still an edit. An empty link where the export has a proper first message is a broken link too.

## What the assistant wrote beside the chat is a type of its own

Artifacts, files and canvases come back as `AssistantDocument`, apart from `AttachedDocument`. An app for writers must not take the assistant's text for the author's, and two types make that mistake hard to make.

- Only the last version is returned, with the number of versions. A change that cannot be applied is counted and not guessed at.
- An artifact without an id is a document of its own, so it can't replace another. A change without an id goes to the document written last.
- ChatGPT's changes to a canvas are a search pattern and a replacement. OpenAI does not say how they are written. They are read as Python's: `\1` and `\g<name>` stand for a part of what was found, and `$1` is a price. Reading `$1` as a part too would change amounts of money in a text.
- A pattern that takes too long to search is given up and counted.

## What is left out is a list by kind

Version 0.1.0 gave two numbers. They could not tell a lost voice message from the assistant's thinking, so a chat in which nothing was lost looked damaged. Now each kind has its own count, names where the export has them, and a mark for bookkeeping that nobody would miss. Tools are named once each, because some tools put words on screen and an app may want to say so.

## Unknown content is named

Content of a type this version does not know is reported by the service's own name for it, and the conversation says it may be incomplete. The author's words in it are still read, because losing them is worse than reading too much. The assistant's are not, because they could be a note it did not show.

A message without a sender keeps what came with it. Its words are nobody's, but only a person attaches a file and only the assistant writes an artifact.

## ChatGPT's notes, buttons and codes

- An unmarked text right before a step of thinking is taken for the assistant's note to itself. A message the export says is no such note is believed, and so is one that ended the assistant's turn (`end_turn`), because a scheduled task can answer and then think again. An answer made of program code is read in the plain version beside it. Both follow convoviz 2.0.1. Neither has been seen in a real export here. An answer that is followed by thinking and is not marked as the end of the turn is lost this way. It is counted as thinking, without a warning.
- Citation codes are for ChatGPT's own app. They are not words, and they stand in the middle of sentences, so they are taken out of the assistant's text and counted. The author's text is not touched. Words behind a code (a link's label, a place's name) stay. The addresses behind the citations are not read.

## Half characters are repaired only when the file cannot be read otherwise

A file is first parsed as it is. If that fails, lone halves of a character are replaced with U+FFFD, and the reading says how many. Any other damage to the JSON is still `.notJSON`, because guessing at it could change words.

## Finding the parts belongs here, opening the zip does not

Which files hold conversations and in what order is knowledge about the export. Opening a zip is not, and an app has its own way. `read(files:)` asks for one file at a time, so only one is in memory.

## The whole file is parsed in memory

Foundation has no JSON reader that works in pieces, and writing one is a bigger risk than the memory. Large ChatGPT exports come in parts, and the parts are read one at a time. The README has measurements.

## Kinds, warnings and problems are structs with named values

Adding a case to a public enum breaks every app that switches over it. These lists will grow, because the services change their exports without notice.

## Known limits

- No real export has been read. The Claude format is known from further away than ChatGPT's: the notes of convoviz say that its own support for Claude was written without a real Claude export.
- The path of a Claude conversation is a guess when there are several (above).
- Claude exports from before 2026 have no links between messages. They are read in the file's order, and other versions in them cannot be told apart.
- An unmarked ChatGPT answer right before a step of thinking is taken for a note (above).
- The README lists what is not read.
