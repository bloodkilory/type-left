# Type Left

中文 · [English](README.en.md)

一个打字机风格的 macOS 写作应用，主要为写小说而做。

没有光标，位置由打字头来指：每敲一个字，打字头向上把字“打”在纸上，再横移到下一格；写满一行，纸往上走一行，纸的上半截像卷在滚筒上一样向后弯过去。夜里有一盏跟着打字头移动的台灯，白天整张纸均匀明亮。

![黑夜模式](docs/screenshot-night.jpg)

![白天模式和外观面板](docs/screenshot-day.jpg)

## 功能

- **写作**：书 → 章节两级目录，可新建、改名、拖动排序、删除；右上角显示本章字数（中文按字、英文按词）。
- **自动保存**：停手约一秒写盘，连续打字至少每 8 秒存一次，切章、切到别的应用、退出时立即保存；每章每天第一次保存前留一份旧稿。灯头上的绿灯亮着表示已经存好。
- **打开 txt**：菜单“打开文本文件…”（⌘O）、拖进窗口、或在访达里用“打开方式”。自动识别编码（UTF-8、GBK/GB18030、UTF-16、Big5），整理段落和标点，按“第X章”“楔子”这类标题拆章，开头的短标题行当书名。原文件不改动。
- **导出**：导出本章或全书为纯文本。
- **台灯**：黑夜模式下可调灯光强度、扩散角度和照射范围；底部控件打字时自动隐藏。
- **外观**：13 种灯头材质（墨黑、青瓷、朱漆、青花、胡桃木、黄铜、竹编、月白、西屋卡塔米、PEI、锆马、钛马、超导），4 种挂饰（流苏、铜铃、银杏叶、月牙），5 种纸色。挂饰会随滚纸、打字晃动。
- **打字声**：合成的击键声、空格声和回车声，可在“写作”菜单里关掉。
- **语言**：简体中文和英文，跟随系统语言。

## 系统要求

- macOS 15 或更新
- 从源码构建需要 Xcode 26 或更新（用到了 Swift 6.2 的默认主线程隔离），以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）

## 构建

```bash
xcodegen generate
open TypeLeft.xcodeproj
```

打一个可以直接运行的发布版到 `dist/Type Left.app`（打包前先退出正在运行的 Type Left）：

```bash
Tools/make_dist.sh
```

运行单元测试：

```bash
xcodebuild -project TypeLeft.xcodeproj -scheme TypeLeft -destination 'platform=macOS' test
```

调试版的应用叫 “Type Left Debug”，标识和偏好设置都和正式版分开。

## 书稿存在哪里

`~/Library/Application Support/TypeLeft`，每一章是一个纯文本文件，书和章节的目录在各书文件夹的 `book.json` 里。菜单“文件 → 在 Finder 中显示书稿”可以直接打开。

## 项目结构

| 目录 | 内容 |
| --- | --- |
| `TypeLeft/App` | 应用入口、菜单、应用状态（书架、保存、导入导出） |
| `TypeLeft/Model` | 书稿读写、字数统计、txt 导入和排版、设置 |
| `TypeLeft/Editor` | 打字机画面：纸、灯光、纸的上卷、正文绘制、滑轨和打字头、打字声 |
| `TypeLeft/UI` | 顶栏、底部控件、目录面板、外观面板 |
| `TypeLeft/Resources` | 图标、灯头和挂饰等实物贴图、界面文字的翻译 |
| `Art/flow` | 实物贴图的原图 |
| `Tools` | 生成图标、处理贴图、打包的脚本 |

## 美术素材

灯头材质、挂饰、滑轨、导字板和纸张纹理的原图由 Google Flow 生成，放在 `Art/flow`。处理成应用里用的贴图的脚本在 `Tools/`（`prepare_head.swift`、`prepare_cutout.swift`、`prepare_paper.swift`），提示词模板写在这些脚本的文件头里。其余图形（灯光、纸面明暗、图标等）由代码绘制。

## 翻译

界面文字在 `TypeLeft/Resources/Localizable.xcstrings`（String Catalog，源语言是简体中文）。要加一种语言，用 Xcode 打开它添加即可。

## 许可证

[GNU General Public License v3.0](LICENSE)
