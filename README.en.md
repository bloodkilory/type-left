<p align="center"><img src="TypeLeft/Resources/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Type Left macOS typewriter-style novel writing app icon"></p>
<h1 align="center">Type Left</h1>
<p align="center"><b>Free &amp; open-source typewriter-style novel writing app for macOS.</b><br>No blinking cursor — just a physical type guide, curled paper, and a desk lamp that moves with you.</p>
<p align="center">
<img src="https://img.shields.io/badge/macOS-15%2B-161618?logo=apple&logoColor=white" alt="macOS 15+">
<img src="https://img.shields.io/badge/Universal-Apple%20Silicon%20%2B%20Intel-4f8699" alt="Universal binary">
<img src="https://img.shields.io/badge/Swift-6%20Native-f5a631?logo=swift&logoColor=white" alt="Native Swift">
<a href="https://github.com/bloodkilory/type-left/releases/latest"><img src="https://img.shields.io/badge/Release-v0.1.0-f5a631" alt="Latest Release v0.1.0"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-3ad16c" alt="GPL-3.0 License"></a>
</p>
<p align="center"><a href="README.md">中文</a> · <a href="README.en.md">English</a> · <a href="https://bloodkilory.github.io/type-left/en/">Website (Try Materials)</a> · <a href="#screenshots">Screenshots</a> · <a href="#installation">Download</a> · <a href="#features">Features</a> · <a href="#faq">FAQ</a></p>

<p align="center">
<a href="docs/screenshot-en-1.jpg"><img src="docs/screenshot-en-1.jpg" width="840" alt="Type Left night mode macOS screenshot with cinnabar lacquer lamp head, tassel charm, and desk lamp on curled paper"></a>
<br><sub>Real macOS capture: night mode with the cinnabar lacquer lamp head, swinging tassel charm, and green saved LED</sub>
</p>

---

**Type Left** is a native Swift writing app for macOS made for novels and long drafts — **GPL-3.0 open source**, local-first, with no accounts, no cloud lock-in, and no telemetry.

There is no cursor. The type guide shows where you are: each key you press makes it strike upward and "type" the character onto the paper, then step to the next space. When a line is full the paper advances, and its upper part curls back as if wrapped around a platen. At night a desk lamp follows the type guide across the page; in the day the whole sheet is evenly lit.

[Download v0.1.0 (.dmg)](https://github.com/bloodkilory/type-left/releases/latest) · [Try the Interactive Material Preview](https://bloodkilory.github.io/type-left/en/) · [中文文档](README.md)

## Screenshots

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshot-en-1.jpg"><img src="docs/screenshot-en-1.jpg" alt="Type Left night mode"></a>
      <br><b>Night Mode · Moving Desk Lamp</b><br>
      <sub>The lamp tracks the type guide with adjustable brightness, spread, and reach. Bottom controls fade out while you type, and the corner shows a quiet word count.</sub>
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshot-en-2.jpg"><img src="docs/screenshot-en-2.jpg" alt="Type Left day mode with appearance panel"></a>
      <br><b>Day Mode · 13 Materials &amp; Swinging Charms</b><br>
      <sub>Even daylight across the whole sheet, with the Appearance panel to switch 13 lamp-head materials, 4 swinging charms, and 5 paper tones.</sub>
    </td>
  </tr>
</table>

## Features

- **Writing**: books and chapters you can create, rename, reorder and delete. The top-right corner shows the word count of the current chapter (each Chinese character counts as one, English is counted by words).
- **Autosave & daily snapshots**: saves about a second after you stop typing, at least every 8 seconds while you keep typing, and immediately when you switch chapters, switch to another app or quit. The first save of each chapter each day keeps a copy of the previous version. The green light on the lamp head means everything is saved.
- **Open .txt files**: File › Open Text File… (`⌘O`), drag a file into the window, or use Open With in Finder. Detects the encoding (UTF-8, GBK/GB18030, UTF-16, Big5), tidies paragraphs and punctuation, splits chapters at headings such as "Chapter 3" or "第三章", and takes a short first line as the book title. The original file isn't changed.
- **Export**: the current chapter or the whole book as plain text.
- **Desk lamp & day/night modes**: in night mode you can adjust its brightness, spread and reach. The controls at the bottom fade out while you type; press `⌘L` to toggle day and night.
- **Appearance**: 13 lamp-head materials (Ink Black, Celadon, Cinnabar Lacquer, Blue and White, Walnut, Brass, Woven Bamboo, Moon White, Westinghouse Micarta, PEI, Zircuti, Timascus, Superconductor), 4 charms (Tassel, Bell, Ginkgo Leaf, Crescent Moon) and 5 paper colors (Cream, White, Pea Green, Lotus Pink, Kraft). The charm swings when you scroll or type.
- **Typing sounds**: synthesized key, space-bar and carriage-return sounds; you can turn them off in the Writing menu.
- **Languages**: English and Simplified Chinese, following your system language.

## Installation

**Requires macOS 15.0 or later.** Ships as a Universal binary for Apple Silicon and Intel Macs (~5.6 MB).

1. Download `Type-Left-0.1.0-universal.dmg` from **[GitHub Releases](https://github.com/bloodkilory/type-left/releases/latest)**.
2. Open the DMG and drag **Type Left.app** into **Applications**.
3. **First launch note**: v0.1.0 is signed with an Apple Developer ID certificate but is not yet Apple-notarized. If macOS warns on first launch, allow it once in **System Settings › Privacy & Security › Open Anyway**.

Verify the checksum (SHA-256):

```sh
shasum -a 256 ~/Downloads/Type-Left-0.1.0-universal.dmg
# bb78c457335169d442684356a63ee426dd162569ad208376f351ea9592ebc418
```

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘N` / `⇧⌘N` | New chapter / New book |
| `⌘O` | Open text file… (auto encoding detection & chapter splitting) |
| `⇧⌘E` | Export whole book as plain text |
| `⌃⌘S` | Toggle contents sidebar |
| `⌥⌘↑` / `⌥⌘↓` | Previous / next chapter |
| `⌘L` | Toggle night / day mode |
| `⌘+` / `⌘-` / `⌘0` | Increase / decrease / reset font size |

## Building from Source

Needs Xcode 26 or later (the project uses Swift 6.2's default main-actor isolation) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen generate
open TypeLeft.xcodeproj
```

To build a release copy you can run directly at `dist/Type Left.app` (quit Type Left first):

```bash
Tools/make_dist.sh
```

To run the unit tests:

```bash
xcodebuild -project TypeLeft.xcodeproj -scheme TypeLeft -destination 'platform=macOS' test
```

The debug build is called "Type Left Debug" and has its own bundle identifier and preferences, separate from the release build.

## Where your manuscripts are stored

`~/Library/Application Support/TypeLeft`. Each chapter is a plain-text file, and each book's chapter list is in the `book.json` in its folder. File › Show Manuscripts in Finder opens it.

## Project layout

| Folder | Contents |
| --- | --- |
| `TypeLeft/App` | App entry point, menus, app state (bookshelf, saving, import and export) |
| `TypeLeft/Model` | Manuscript storage, word count, .txt import and tidying, settings |
| `TypeLeft/Editor` | The typewriter view: paper, lamp, the curled top of the paper, text drawing, rail and type guide, typing sounds |
| `TypeLeft/UI` | Top bar, bottom controls, contents panel, appearance panel |
| `TypeLeft/Resources` | Icon, lamp-head and charm textures, localized strings |
| `Art/flow` | Source images for the textures |
| `Tools` | Scripts for the icon, texture processing and packaging |
| `docs` | Bilingual GitHub Pages site and real screenshots |

## Art & Translations

- **Art**: The source images for the lamp-head materials, charms, rail, type guide and paper texture were generated with Google Flow and are kept in `Art/flow`. The scripts that turn them into the textures the app uses are in `Tools/` (`prepare_head.swift`, `prepare_cutout.swift`, `prepare_paper.swift`); the prompt templates are at the top of those scripts. Everything else (lighting, paper shading, the icon) is drawn in code.
- **Translations**: The interface text is in `TypeLeft/Resources/Localizable.xcstrings`, a String Catalog whose source language is Simplified Chinese. To add a language, open it in Xcode and add a localization.

## FAQ

### How do I edit earlier text without a blinking cursor?
Click anywhere on the sheet or use the arrow keys — the type guide and desk lamp slide right along with you.

### Does importing a .txt file change the original?
No. The app reads the content into its own manuscript folder, handles encoding detection and chapter splitting, and leaves the original file untouched.

## Also built with a local-first mindset

Need to move drafts, screenshots, or folders between macOS, Windows, iOS, and Android without signing into a cloud service? Take a look at **[Pullet](https://getpullet.com/en/?ref=gh_typeleft)** — zero-account LAN messaging, file transfer, desktop clipboard sync, and mobile Claude Code/Codex approvals (free forever on LAN).

Follow release notes, demos, and dev clips on [Bluesky](https://bsky.app/profile/miravalebuilds.bsky.social) and [YouTube](https://www.youtube.com/@miravalebuilds).

## License

[GNU General Public License v3.0](LICENSE)
