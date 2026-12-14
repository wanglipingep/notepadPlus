<div align="center">

<img src="NotepadPlus/Assets.xcassets/AppIcon.appiconset/AppIcon-wanglp.png" width="96" height="96" alt="NotepadPlus macOS App Icon" />

# NotepadPlus

**写给 Mac 的原生文本与代码编辑器 · Native Notepad++ Alternative for macOS**

[![Latest Release](https://img.shields.io/github/v/release/wanglipingep/notepadPlus?label=Release&color=1f883d)](https://github.com/wanglipingep/notepadPlus/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon%20%26%20Intel)-0d6efd)](#下载与安装v2913--build-34)
[![Built With](https://img.shields.io/badge/SwiftUI-Mac%20Catalyst-F05138)](#从源码构建与测试)
[![Offline](https://img.shields.io/badge/100%25%20Offline-No%20Signup-2ea043)](#核心能力一览)
[![Downloads](https://img.shields.io/github/downloads/wanglipingep/notepadPlus/total?label=Downloads&color=6f42c1)](https://github.com/wanglipingep/notepadPlus/releases)

**[⬇️ 下载最新 Universal DMG (v2.9.13)](https://github.com/wanglipingep/notepadPlus/releases/latest)** ·
**[✨ 官网与交互式动画指南](https://wanglp.cn:8081/notepadplus/)** ·
**[📝 完整更新日志](NotepadPlus/CHANGELOG.md)** ·
**[🌐 English Overview](#-english-overview)**

</div>

---

**NotepadPlus** 是一款基于 **SwiftUI + Mac Catalyst** 打造的原生 **macOS** 桌面文本与代码编辑器（同时原生支持 **Apple Silicon** 与 **Intel Mac**），灵感源自 Windows 经典编辑器 [Notepad++](https://github.com/notepad-plus-plus/notepad-plus-plus)。

内置 **JSON 彩虹括号与 JSONPath**、**SQL 词法高亮与格式化校验**、**Markdown 实时双向同步预览**、**Smart Highlighting 选中词自动高亮**、**只读保护与日志 `tail -f` 实时监控**、**查找提取匹配行与书签行批量操作**、**列模式编辑** 及 **并排字符级文件比对**，100% 本地离线运行，无需登录，后台几乎零耗电。

<div align="center">
  <img src="docs/screenshots/notepadplus-overview.jpg" alt="NotepadPlus macOS 实机界面：左侧多层级文档分组、中间代码高亮编辑器、右侧 Markdown 双向同步实时预览" width="960" />
  <br />
  <sub>Obsidian 深色主题 · 多层级文档分组 + 源码高亮 + Markdown 双向同步预览</sub>
</div>

---

## 核心能力一览

### 🔥 专项增强与高频排障

| 能力模块 | 核心特性 |
| --- | --- |
| **JSON 专项增强** | 粘贴即自动识别 JSON；单遍视口高亮、**彩虹嵌套括号**与独立 `null` 配色；光标落括号时状态栏提示跨行匹配并一键跳转/选中括号块；支持格式化、压缩、按键排序、转义/反转义、流式复制当前 **JSONPath**、统一 JSON 面板（工具与校验 / JSONPath 查询 / JSON 树）。 |
| **SQL 工具集** | 粘贴自动识别 SQL；独立 `SQLCore` 单遍词法高亮；一键 **SQL 格式化**、**单行压缩**、**关键字大/小写转换**、**引号与括号结构校验** 以及函数/表大纲提取。 |
| **Markdown 实时预览** | 分栏/全屏实时预览，采用局部 DOM 增量刷新与缓存块节点滚动同步，多套主题风格切换，支持直接选中复制渲染文本。 |
| **日志监控 & 只读保护** | 一键开启 **只读保护** 防止查看线上配置/日志时误改；本地磁盘文件支持 **`tail -f` 实时监控**，静默后台追新并自动滚动到底部。 |
| **查找提取 & 书签批量操作** | `⌘F` 查找栏支持一键 **标为书签** 与 **提取匹配行到新标签页**；底部书签面板支持 **复制书签行 / 删除书签行 / 仅保留书签行 / 反转书签 / 清空**。 |
| **Smart Highlighting** | 双击或选中任意单词，自动在当前视口内以柔和浅青色高亮所有相同匹配项（整词边界识别），无需打开查找框即可追踪变量引用。 |

### ⚡ 性能架构与顺手细节

- **数 MB 大文件顺滑滚动**：语法高亮、搜索高亮、括号匹配与 Smart Highlighting 均按当前视口增量更新并合并调度，搭配单遍 UTF-8 行起始索引，猛拉滚动条不回跳、不卡顿。
- **6 标签 LRU 视图秒切**：保留最近访问的 6 个编辑器实例，切回大文件标签瞬间恢复离开时的滚动位置、TextKit 布局缓存与原生撤销栈。
- **快捷编码与批量行处理**：内置 **Base64 编解码**（兼容 URL-safe / 无 `=` 填充 JWT 格式）、**URL 编解码**、**行首/行尾批量添加…**、全文 **删除空行**、行排序/去重、以及 `⇧⌘U` **驼峰转换**（`orgName` → `org_name` → `org-name` → `ORG_NAME` → `ORG-NAME`）。
- **列模式编辑与并排文件比对**：`⌘⌥C` 或按住 `Option` 拖选建立矩形选区，多行同步输入/粘贴/删除；内置并排字符级文件比对（`辅助工具 → 文件比对…`），支持折叠未变行、上下差异跳转与复制 Unified Patch。
- **顺手的标签栏与多层级文档分组**：非激活标签直接点 `×` 即可关闭；标签右键支持关闭左侧/右侧标签（保留固定标签）、复制文件名/完整路径、**`⇧⌘T` 恢复刚关闭的标签页**；支持无限层级文档分组与自动会话快照防误删。
- **10 套主题与高对比度深浅色界面**：支持跟随系统、浅色、深色、Obsidian、Dracula、Nord、Solarized、Monokai、GitHub 与自定义配色；标题栏保留可定制的个性化签名。

---

## 🎬 交互式功能使用演示

访问官网交互指南 👉 **[https://wanglp.cn:8081/notepadplus/](https://wanglp.cn:8081/notepadplus/)** 可直接点击体验 7 大高频场景的逐步动画演示：

| # | 高频场景 | 快捷入口 |
| --- | --- | --- |
| 01 | **JSON 彩虹括号与 JSONPath** | 右键菜单 / 底部 `JSON` 面板 / 状态栏括号胶囊 |
| 02 | **SQL 词法高亮与格式化工具集** | 右键菜单 / 辅助工具 → `SQL` / `⇧⌘P` 命令面板 |
| 03 | **选中词自动高亮（Smart Highlighting）** | 双击或框选单词即生效（偏好设置可开关） |
| 04 | **查找提取匹配行 & 书签批量操作** | `⌘F` 查找栏「标为书签 / 提取匹配行」+ 底部书签面板 |
| 05 | **只读保护与日志实时 Tail 监控** | 底部状态栏 `只读` / `Tail` 按钮，或标签页右键菜单 |
| 06 | **列模式同步编辑** | `⌘⌥C` 切换列模式，或按住 `Option` 拖动选区 |
| 07 | **驼峰转换与并排文件比对** | `⇧⌘U` 循环切换命名风格；`辅助工具 → 文件比对…` |

---

## 下载与安装（v2.9.13 · Build 34）

- **GitHub Releases（推荐）**：前往 **[Releases 页面](https://github.com/wanglipingep/notepadPlus/releases/latest)** 下载 `NotepadPlus-2.9.13-universal.dmg`
- **官网直链**：[https://wanglp.cn:8081/notepadplus/download/](https://wanglp.cn:8081/notepadplus/download/)
- **仓库内安装包**：[`dist/NotepadPlus-2.9.13-universal.dmg`](dist/NotepadPlus-2.9.13-universal.dmg)
- **SHA-256**：`e9922c8b850c35094d729318c318d1429d48307aeba22c35ac4e847035a14a3c`

### 安装步骤

1. 下载并打开 `NotepadPlus-2.9.13-universal.dmg`（支持 **macOS 14.0+**，**Apple Silicon & Intel Universal**）。
2. 将 **NotepadPlus.app** 拖入 **Applications（应用程序）** 文件夹。
3. 复制完成后，从「应用程序」启动 NotepadPlus。
4. 当前分发包采用本地临时签名（未经过 Apple Developer ID 公证），首次打开如遇系统拦截提示，请参考安装包内的「安装说明.txt」。

> 完整历史变更请查看 [`NotepadPlus/CHANGELOG.md`](NotepadPlus/CHANGELOG.md)；Mac App Store 发布准备资料位于 [`AppStore/README.md`](AppStore/README.md)。

---

<details>
<summary><strong>🔍 查找与替换引擎说明（普通 / 扩展 / 正则表达式）</strong></summary>

按 `⌘F` 打开查找栏，按替换快捷键聚焦替换框；查询条件、搜索模式和循环选项在关闭查找栏或切换标签后自动保留。

- **普通模式**：按原文精确查找和替换，`$1`、反斜杠等均按字面字符处理。
- **扩展模式**：查找与替换均支持 `\n`、`\r`、`\t`、`\\`、`\0`、`\xHH`、`\uHHHH` 及二进制/八进制/十进制字符码。
- **正则表达式（Apple ICU）**：支持捕获组、前后查找、行首 `^`、行尾 `$` 与「点号匹配换行」；替换支持 `$1`、`\1`、`${1}`、`$+{name}`、`$0`、`$&`、`$$`。
- **选区限定**：开启「在选区中」后，查找、计数、高亮、替换与提取均仅作用于选区范围；支持点击「选中文本作为替换」自动转义特殊字符。
- **工作区多文件查找（`⇧⌘F`）**：支持在当前文档、所有打开文档、文件夹工作区三种范围中查找与确认后批量替换。
- 交互行为参考 Notepad++ 官方 [FindReplaceDlg.cpp](https://github.com/notepad-plus-plus/notepad-plus-plus/blob/master/PowerEditor/src/ScintillaComponent/FindReplaceDlg.cpp) 与[官方搜索手册](https://npp-user-manual.org/docs/searching/)。

</details>

---

## 从源码构建与测试

### 在 Xcode 中运行桌面应用

1. 请直接打开 `NotepadPlus.xcodeproj`（不要将仓库根目录或 `Package.swift` 当作应用工程打开，`Package.swift` 仅暴露核心逻辑供单元测试使用）。
2. Scheme 选择 `NotepadPlus`，运行目标选择 `My Mac (Mac Catalyst)`。
3. 点击 **Run** 或按 `⌘R` 启动。

### 运行自动化测试与回归脚本

```sh
# SwiftPM 核心单元测试（搜索、JSON/SQL/Markdown、行操作、书签、会话恢复等 127 项用例）
swift test

# 工作区模型与权限恢复集成回归（隔离临时目录，不影响用户生产数据）
bash Distribution/test-workspace.sh

# Markdown WebKit 预览渲染与滚动同步回归
bash Distribution/test-markdown-preview.sh
```

更多验证边界记录见 [`Distribution/VALIDATION-2.7.md`](Distribution/VALIDATION-2.7.md)。

---

## 🌐 English Overview

**NotepadPlus** is an independent, native **macOS** text and source-code editor (**Apple Silicon & Intel Universal**, macOS 14+) built with **SwiftUI** and **Mac Catalyst**, inspired by the fast, practical desktop workflow of [Notepad++](https://github.com/notepad-plus-plus/notepad-plus-plus).

### Key Highlights

- **Fast Large-File Editing**: Viewport-scoped syntax/search/bracket/smart highlighting, shared UTF-8 line-start indexing, and a 6-tab LRU view pool that preserves exact scroll offsets and native undo stacks when switching large files.
- **JSON, SQL & Markdown Power Tools**: Auto-detection for pasted JSON/SQL, rainbow brackets with off-screen match jump, streaming JSONPath copy, unified JSON tools/path/tree panel; SQL formatting, minification, keyword casing & structure validation; live Markdown split/fullscreen preview with incremental DOM updates and bidirectional scroll sync.
- **Notepad++ Productivity Workflow**: Smart Highlighting on word selection, per-document Read-Only lock, live `tail -f` log monitoring, Find-bar bookmark marking & extract matching lines to new tab, Bookmark panel batch operations (copy/delete/keep-only/invert), Base64 & URL encode/decode, batch line prefix/suffix, `⌘⌥C` rectangular column mode, `⇧⌘U` camel/snake/kebab case cycling, side-by-side intra-line diff, and `⇧⌘T` reopen closed tabs.
- **Privacy & Offline First**: 100% local and offline, no accounts, no telemetry, multi-level document groups with automatic session snapshots, UTF-8/UTF-16/ISO-8859-1 encoding and LF/CRLF/CR line-ending conversion.

### Platform Boundary

This project is a native Mac Catalyst implementation built on Apple frameworks rather than a direct port of Windows Notepad++ (Win32/C++/Scintilla/DLL plugins). No upstream Notepad++ source code or trademarked artwork is included in this repository.

---

## 联系与反馈

- 官网与演示：[https://wanglp.cn:8081/notepadplus/](https://wanglp.cn:8081/notepadplus/)
- 开发者邮箱：wanglipingep@126.com
- 问题反馈与功能建议：欢迎在 [GitHub Issues](https://github.com/wanglipingep/notepadPlus/issues) 提交
