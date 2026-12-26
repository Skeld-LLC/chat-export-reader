# Third-party material

What this package knows about the exports was learned mostly from two open-source readers, and from descriptions of exports. Their code was compared with this package's on December 26, 2026.

## convoviz

[convoviz](https://github.com/mohamed-chs/convoviz) 2.0.1, by Mohamed Cheikh Sidiya, MIT License.

The names of fields, content types and tools, what they mean, and several ways to handle them were learned from its code and its notes on the formats. It is written in Python and this package in Swift, and no file or function was copied. These short pieces follow it closely:

- the list of patterns that stand for a whole canvas, and the pattern that finds references in a replacement text (`TextChange` in `AssistantDocuments.swift`),
- the two ids that stand for "no message before this one" (`ClaudeReader.swift`),
- the pattern for `<escape>` (`ChatGPTReader.swift`),
- the example of a place's name in a comment (`CitationMarks.swift`), and the made-up content type "hologram" in the tests.

Its license:

```text
MIT License

Copyright (c) 2023 Mohamed Cheikh Sidiya

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## echomine

[echomine](https://pypi.org/project/echomine/) 1.5.0, by the Echomine contributors, GNU Affero General Public License 3.0 or later.

Only facts about the exports were learned from it, such as the names of fields. No code or text of it is in this package.
