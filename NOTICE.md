# Third-party notices

Tinycast Mini is a fork of Tinycast © 2026 Abue Ammar (<https://github.com/abue-ammar/tinycast>).
Both are licensed under the GNU Affero General Public License v3 (see [LICENSE](LICENSE)). The fork
removes features and network access; the changes are recorded in this repository's history. It
also redistributes the third-party material recorded below, under the terms stated for each.

## File Search: the disk index

Search Files' index follows the design of **fsearch** by Noah Dunnagan,
<https://github.com/noahdunnagan/fsearch>, which is MIT licensed. Tinycast's implementation is its
own Swift, but its architecture follows that project: the `getattrlistbulk` crawl, the
block-ordered index with interned names, folder-only fields and parents taken from block starts,
live updates from FSEvents as a dead-entry bitset plus an overlay, and building the index out of
process so its memory is returned. The files that follow it:

- `Tinycast/Features/FileSearch/Service/`: `FileIndexCrawler.swift`, `FileIndexSnapshot.swift`,
  `FileIndex.swift`, `FileSystemWatcher.swift` and `FileIndexer.swift`
- `Tinycast/Features/FileSearch/Helper/FileIndexHelper.swift`

Its licence notice:

```
MIT License

Copyright (c) 2026 Noah Dunnagan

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
