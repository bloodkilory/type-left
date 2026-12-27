<p align="center"><img src="TypeLeft/Resources/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Type Left macOS 打字机风格小说写作应用图标"></p>
<h1 align="center">Type Left</h1>
<p align="center"><b>免费开源的打字机风格 macOS 小说写作应用</b><br>A typewriter-style novel writing app for macOS — no cursor, just ink, curled paper, and a moving desk lamp.</p>
<p align="center">
<img src="https://img.shields.io/badge/macOS-15%2B-161618?logo=apple&logoColor=white" alt="macOS 15+">
<img src="https://img.shields.io/badge/Universal-Apple%20Silicon%20%2B%20Intel-4f8699" alt="Universal binary">
<img src="https://img.shields.io/badge/Swift-6%20Native-f5a631?logo=swift&logoColor=white" alt="Native Swift">
<a href="https://github.com/bloodkilory/type-left/releases/latest"><img src="https://img.shields.io/badge/Release-v0.1.0-f5a631" alt="Latest Release v0.1.0"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-3ad16c" alt="GPL-3.0 License"></a>
</p>
<p align="center"><a href="README.md">中文</a> · <a href="README.en.md">English</a> · <a href="https://bloodkilory.github.io/type-left/">官方主页（含外观试搭）</a> · <a href="#界面预览">实机截图</a> · <a href="#安装">下载安装</a> · <a href="#功能">功能</a> · <a href="#常见问题">常见问题</a></p>

<p align="center">
<a href="docs/screenshot-night.jpg"><img src="docs/screenshot-night.jpg" width="840" alt="Type Left 黑夜模式实机截图：朱漆灯头、流苏挂饰与跟随打字头的台灯"></a>
<br><sub>macOS 实机截图：黑夜模式下的朱漆灯头与流苏挂饰，温暖的台灯照亮卷曲纸面，绿灯常亮表示已保存</sub>
</p>

---

**Type Left** 是一个为写小说和长文而做的 macOS 写作应用，完全采用原生 Swift 构建，**GPL-3.0 开源免费**，纯本地存储、无账号、无云同步、无遥测。

画面里没有闪烁的光标，位置由打字头来指：每敲一个字，打字头向上把字“打”在纸上，再横移到下一格；写满一行，纸往上走一行，纸的上半截像卷在滚筒上一样向后弯过去。夜里有一盏跟着打字头移动的台灯，白天整张纸均匀明亮。

[下载 v0.1.0 通用版 (.dmg)](https://github.com/bloodkilory/type-left/releases/latest) · [打开官方主页在线试搭材质](https://bloodkilory.github.io/type-left/) · [English Documentation](README.en.md)

## 界面预览

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshot-night.jpg"><img src="docs/screenshot-night.jpg" alt="Type Left 黑夜模式"></a>
      <br><b>黑夜模式 · 随行台灯</b><br>
      <sub>台灯紧随打字头照亮当前行，可调亮度、扩散角度和照射范围；打字时底部控件自动隐藏，右上角安静显示本章字数。</sub>
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshot-day.jpg"><img src="docs/screenshot-day.jpg" alt="Type Left 白天模式与外观面板"></a>
      <br><b>白天模式 · 13 种材质与物理挂饰</b><br>
      <sub>整张纸铺满柔和日光，右侧外观面板可随时切换 13 种灯头材质、4 种晃动挂饰与 5 种纸张色调。</sub>
    </td>
  </tr>
</table>

## 功能

- **写作与书架**：书 → 章节两级目录，可新建、改名、拖动排序、删除；右上角显示本章字数（中文按字、英文按词）。
- **自动保存与旧稿备份**：停手约一秒写盘，连续打字至少每 8 秒存一次，切章、切到别的应用、退出时立即保存；每章每天第一次保存前留一份旧稿。灯头上的绿灯亮着表示已经存好。
- **打开 txt**：菜单“打开文本文件…”（`⌘O`）、拖进窗口、或在访达里用“打开方式”。自动识别编码（UTF-8、GBK/GB18030、UTF-16、Big5），整理段落和标点，按“第X章”“楔子”这类标题拆章，开头的短标题行当书名。原文件不改动。
- **导出**：导出本章或全书为纯文本。
- **台灯与昼夜模式**：黑夜模式下可调灯光强度、扩散角度和照射范围；底部控件打字时自动隐藏；`⌘L` 一键切换白天/黑夜。
- **外观**：13 种灯头材质（墨黑、青瓷、朱漆、青花、胡桃木、黄铜、竹编、月白、西屋卡塔米、PEI、锆马、钛马、超导），4 种挂饰（流苏、铜铃、银杏叶、月牙），5 种纸色（米白、素白、豆青、藕粉、牛皮纸）。挂饰会随滚纸、打字晃动。
- **打字声**：合成的击键声、空格声和回车声，可在“写作”菜单里关掉。
- **语言**：简体中文和英文，跟随系统语言。

## 安装

**系统要求：macOS 15.0 或更新**，安装包包含 Apple Silicon 与 Intel 通用二进制（约 5.6 MB）。

1. 前往 **[GitHub Releases](https://github.com/bloodkilory/type-left/releases/latest)** 下载 `Type-Left-0.1.0-universal.dmg`。
2. 打开 DMG，将 **Type Left.app** 拖入 **Applications（应用程序）** 文件夹。
3. **首次打开说明**：安装包已使用 Apple Developer ID 证书签名，暂未经过 Apple 公证；如首次打开时系统提示无法验证开发者，在「系统设置 → 隐私与安全性」中点击「仍要打开」即可。

校验安装包完整性（SHA-256）：

```sh
shasum -a 256 ~/Downloads/Type-Left-0.1.0-universal.dmg
# bb78c457335169d442684356a63ee426dd162569ad208376f351ea9592ebc418
```

## 常用快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘N` / `⇧⌘N` | 新建章节 / 新建一本书 |
| `⌘O` | 打开文本文件…（自动识别编码与拆章） |
| `⇧⌘E` | 导出全书为纯文本 |
| `⌃⌘S` | 打开或收起目录面板 |
| `⌥⌘↑` / `⌥⌘↓` | 上一章 / 下一章 |
| `⌘L` | 切换黑夜 / 白天模式 |
| `⌘+` / `⌘-` / `⌘0` | 放大 / 缩小 / 恢复默认字号 |

## 从源码构建

需要 Xcode 26 或更新（用到了 Swift 6.2 的默认主线程隔离），以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。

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
| `docs` | 官方双语 GitHub Pages 主页与实机截图 |

## 美术素材与翻译

- **美术素材**：灯头材质、挂饰、滑轨、导字板和纸张纹理的原图由 Google Flow 生成，放在 `Art/flow`。处理成应用里用的贴图的脚本在 `Tools/`（`prepare_head.swift`、`prepare_cutout.swift`、`prepare_paper.swift`），提示词模板写在这些脚本的文件头里。其余图形（灯光、纸面明暗、图标等）由代码绘制。
- **翻译**：界面文字在 `TypeLeft/Resources/Localizable.xcstrings`（String Catalog，源语言是简体中文）。要加一种语言，用 Xcode 打开它添加即可。

## 常见问题

### 没有光标，怎么修改前面写过的内容？
直接点击正文任意位置或使用方向键移动，导字板和台灯会跟着滑到新位置。

### 导入现有 txt 小说会修改原文件吗？
不会。应用会把内容读入自己的书稿目录并完成编码识别与拆章，原文件保持原样。

### 支持繁体中文界面吗？
目前提供简体中文和英文两种界面；系统语言为其他语言（包括繁体中文）时默认显示英文。

## 作者的其他本地优先工具

写完稿件或拍完参考图，不想经过聊天软件或网盘在 Mac、Windows 和手机之间倒腾？可以试试 **[Pullet](https://getpullet.com/zh-hans/?ref=gh_typeleft)**：免注册、本地加密的四端局域网消息与文件直传工具，局域网基础功能永久免费无广告。

更新动态与演示短片：[Bluesky](https://bsky.app/profile/miravalebuilds.bsky.social) · [YouTube](https://www.youtube.com/@miravalebuilds)

## 许可证

[GNU General Public License v3.0](LICENSE)
