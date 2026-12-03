# Type Left

[中文](README.md) · English

A typewriter-style writing app for macOS, made for writing novels.

There is no cursor. The type guide shows where you are: each key you press makes it strike upward and "type" the character onto the paper, then step to the next space. When a line is full the paper advances, and its upper part curls back as if wrapped around a platen. At night a desk lamp follows the type guide across the page; in the day the whole sheet is evenly lit.

![Night mode](docs/screenshot-en-1.jpg)

![Day mode with the appearance panel](docs/screenshot-en-2.jpg)

## Features

- **Writing**: books and chapters you can create, rename, reorder and delete. The top-right corner shows the word count of the current chapter (each Chinese character counts as one, English is counted by words).
- **Autosave**: saves about a second after you stop typing, at least every 8 seconds while you keep typing, and immediately when you switch chapters, switch to another app or quit. The first save of each chapter each day keeps a copy of the previous version. The green light on the lamp head means everything is saved.
- **Open .txt files**: File › Open Text File… (⌘O), drag a file into the window, or use Open With in Finder. Detects the encoding (UTF-8, GBK/GB18030, UTF-16, Big5), tidies paragraphs and punctuation, splits chapters at headings such as "Chapter 3" or "第三章", and takes a short first line as the book title. The original file isn't changed.
- **Export**: the current chapter or the whole book as plain text.
- **Desk lamp**: in night mode you can adjust its brightness, spread and reach. The controls at the bottom fade out while you type.
- **Appearance**: 13 lamp-head materials (Ink Black, Celadon, Cinnabar Lacquer, Blue and White, Walnut, Brass, Woven Bamboo, Moon White, Westinghouse Micarta, PEI, Zircuti, Timascus, Superconductor), 4 charms (Tassel, Bell, Ginkgo Leaf, Crescent Moon) and 5 paper colors. The charm swings when you scroll or type.
- **Typing sounds**: synthesized key, space-bar and carriage-return sounds; you can turn them off in the Writing menu.
- **Languages**: English and Simplified Chinese, following your system language.

## Requirements

- macOS 15 or later
- Building from source needs Xcode 26 or later (the project uses Swift 6.2's default main-actor isolation) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Building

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

## Art

The source images for the lamp-head materials, charms, rail, type guide and paper texture were generated with Google Flow and are kept in `Art/flow`. The scripts that turn them into the textures the app uses are in `Tools/` (`prepare_head.swift`, `prepare_cutout.swift`, `prepare_paper.swift`); the prompt templates are at the top of those scripts. Everything else (lighting, paper shading, the icon) is drawn in code.

## Translations

The interface text is in `TypeLeft/Resources/Localizable.xcstrings`, a String Catalog whose source language is Simplified Chinese. To add a language, open it in Xcode and add a localization.

## License

[GNU General Public License v3.0](LICENSE)
