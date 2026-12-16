<p align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128.png" width="96" alt="Reader 白鲸图标">
</p>

# Reader

面向 Apple Silicon Mac 的本地电子书阅读器。鼠标移入窗口可查看工具栏、章节和进度，移出后隐藏控件与边框。普通模式和透明模式共用同一套阅读操作。

## 开始阅读

1. 在书库右上角导入一本或多本书。书库按最近打开时间排序，可按书名、作者或译者搜索。
2. 点击书名继续阅读。左右方向键或 Page Up、Page Down 翻页。文本模式下，下一页尽量保留上一页最后一整行。
3. 在顶部点击「字」调整字号、字色和透明度。拖动书名区域移动窗口，拖动底部进度条跳转。
4. 在书库点击「…」或右键点击书目，编辑图书信息、管理图片备注或移除书目。移除书目会保留原文件。

### 格式支持

| 格式 | 阅读方式 | 目录来源 |
| --- | --- | --- |
| TXT | 自动换行，可调字号 | 识别常见章节标题 |
| EPUB | WebKit 排版 | 书内 NCX 目录 |
| MOBI、AZW3 | 通过本机 Calibre 临时转换为 EPUB | 转换后的 NCX 目录 |
| PDF | 原版排版或提取文字重排 | PDF 书签 |

仅 MOBI、AZW3 需要安装 [Calibre](https://calibre-ebook.com/download_osx)。Reader 会在 Calibre 应用包、`/opt/homebrew/bin` 和 `/usr/local/bin` 中查找 `ebook-convert`。扫描版 PDF 没有可提取的文字时，请使用原版排版。

### 图片备注

在书库或阅读窗口选择「图片备注」，可为每本书链接多张本地图片。使用左右方向键切换图片，双击放大或适应窗口，按 Esc 关闭。图片移动后，可用「重新链接」更新路径。

### 快捷键

| 快捷键 | 操作 |
| --- | --- |
| ⌘ ⇧ H | 返回书库 |
| ⌘ [ | 返回跳转前的位置 |
| ⌘ F | 全文检索 |
| ⌘ T | 目录 |
| ⌘ ⇧ I | 图片备注 |
| ⌘ ⇧ T | 切换透明模式 |
| ⌘ ⌥ [ / ] | 不透明度减小或增加 10%，范围 50% 至 100% |
| ⌘ − / = | 字号减小或增加 1，范围 12 至 42 |

## 数据与备份

书库、阅读进度和图片链接保存在 `~/Library/Application Support/Reader/` 下，分别对应 `library_catalog.json`、`reading_progress.json`、`image_notes.json`。书籍和图片按本地路径关联。迁移时请同时备份原书、图片及上述目录，并尽量保持路径不变。

## 开发

需要 Apple Silicon、macOS 14 或更高版本和完整的 Xcode。仓库包含共享工程和方案，直接用 Xcode 打开 `Reader.xcodeproj` 并运行 `Reader` 即可。

```sh
# 运行独立单元测试、构建 Release，并验证本地签名与资源
./Scripts/check.sh
```

默认输出为 `build/DerivedData/Build/Products/Release/Reader.app`，可通过 `DERIVED_DATA_PATH` 指定构建目录。脚本不覆盖已安装的应用。Release 使用本地临时签名，公开分发前需另行签名和公证。

### 项目结构

| 目录 | 职责 |
| --- | --- |
| `Sources/App` | 应用入口、依赖组装、菜单、路由和窗口管理 |
| `Sources/Core` | 数据模型、格式导入和本地存储 |
| `Sources/Features` | 书库、图片备注、阅读控件、导航和各格式渲染器 |
| `Resources` | 应用图标和 WebKit 阅读脚本 |
| `Scripts` | 构建检查、图标原稿和生成工具 |
| `Tests` | 使用临时目录与生成样本的独立测试 |

工程配置以 `project.yml` 为准。增删源文件或调整目标后，使用 XcodeGen 重新生成工程，将配置和工程变更一起提交。日常构建无需安装 XcodeGen。

```sh
xcodegen generate
# 仅在更换图标原稿后运行
swift Scripts/generate_app_icon.swift
```
