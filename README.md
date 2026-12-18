# Touitsu 統一辞書

Windows 本地优先的日语阅读与词汇工作台：用你自己的 MDX / MDD 词典查词、多词典并置对比、分析活用音调、划词 Peek、导出 Anki；并提供词典库管理、MDX 诊断修复、CLI 制典与 MCP Agent 接口。

同一套本地词典阅读体验覆盖 **Web 工作台**、**Edge 划词扩展** 与 **Android 平板客户端**，且**源文件绝对只读**。

> **文档导航**：[安装与首次使用](docs/user-guide/getting-started.md) ｜ [查词与阅读指南](docs/user-guide/search-and-reading.md) ｜ [词典库与修复](docs/user-guide/library-and-repair.md) ｜ [开发者架构](docs/developer/architecture.md) ｜ [全部文档索引](docs/README.md)

---

## 为什么选择 Touitsu

- **多词典并置对比，而非纵向长龙**：默认行优先 Masonry 并置视图，主力词典始终排在首行左起，配合词头簇折叠与右侧单词索引，同时对比 10–30 部词典依然清晰。
- **不打断阅读的音调与释义探索**：结合 UniDic 自动推导活用形表层音调（助词断句、音调核标红），点击胶囊展开分词词带，单击内容词原地 Peek 大意，不切窗也不污染历史。
- **从自有词典生长的词汇发现**：空态展示基于你已启用词典与 `entry://` 关系生成的「今日词单」与「类语探索」，不预置词表、不联网、无账号。
- **本地优先与安全隔离**：源词典目录只读不改；词条在沙箱 `iframe` + 严格 CSP 中渲染，防止第三方词典样式污染或恶意脚本执行。

---

## 核心能力一览

| 能力模块 | 说明 | 详细文档 |
|---|---|---|
| **查词与搜索** | 智能查词（词头/读音/活用还原）、前方/后方区间查询、独立 FTS5 释义正文检索、连续查词（Batch） | [查词与阅读指南](docs/user-guide/search-and-reading.md) |
| **音调与划词** | UniDic 活用形音调推导（默认变形，可切原形）、可展开词带、就地 Peek、会话内查词轨迹树 | [音调规则](docs/pitch-accent-inflection.md) |
| **词汇探索与导出** | 今日词单（2×5 书架）、类语探索、径向星图、Anki CSV/ZIP（含音频）导出、自定义语料词频排序 | [Anki 导出](docs/anki-export.md) ｜ [语料词频](docs/frequency.md) |
| **词典库与维护** | 按标签分架管理、热添加、安全归档恢复（tombstone）、MDX 诊断修复、局域网配对访问 | [词典库与修复](docs/user-guide/library-and-repair.md) |
| **进阶与生态** | CLI 制作 MDX 词典（M4）、MCP stdio Agent 服务（M5） | [制作管线](docs/build-pipeline.md) ｜ [MCP 接入](docs/mcp.md) |

---

## 快速开始（Windows）

> **预期耗时**：首次配置（依赖、导入词典、建索引及可选 UniDic）约 10–20 分钟；完成配置后日常启动约 30 秒。

1. 安装 **Python 3.11+**（安装时勾选 **Add Python to PATH**）。
2. 双击仓库根目录的 **`start.bat`**（自动创建 `.venv`、安装基础依赖并启动服务）。
3. 浏览器打开 `http://127.0.0.1:8765`，按首次向导选择你的 `.mdx` 词典目录并导入，即可开始查词。

**命令行手动启动**：

```powershell
py -3.11 -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e .
python -m touitsu serve --open
```

> 完整的导入步骤、可选 UniDic 读音/音调配置（`pip install -e .[readings]`）以及无词典体验方式，请查看 **[安装与首次使用指南](docs/user-guide/getting-started.md)**。

---

## 三端客户端

| 客户端 | 定位 | 入口与说明 |
|---|---|---|
| **Web 工作台** | Windows 本地主工作台，支持局域网手机/平板浏览器配对访问 | 运行 `start.bat` 后访问 `http://127.0.0.1:8765` |
| **Edge 划词扩展** | Chromium MV3 扩展，把「查词 + 音调胶囊 + 词带 + Peek」带到任意网页（依赖本地服务，不上传选区） | [edge-plugin/README.md](edge-plugin/README.md) |
| **Android 平板版** | 离线 Flutter 客户端，内置 MeCab 0.996，独立运行无需 Python 服务 | [flutter-app/README.md](flutter-app/README.md) |

---

## 重要约束与已知边界

- **不附带词典或 UniDic**：本仓库不包含任何 `.mdx/.mdd` 词典或 UniDic 数据，请自备并遵守各自许可。
- **源文件只读，请备份 `data/`**：Touitsu 永不修改源词典；用户标签、排序、配置与修复产物保存在 `data/`（已 gitignore），请定期备份。
- **不承诺 100% MDX/HTML/CSS 还原**：加密 DRM、异常编码、缺失资源与强脚本依赖型词典存在限制，默认启用严格安全模式（可按需对可信词典开启兼容模式）。
- **其他边界**：正文检索需先建立索引；Anki 导出为 CSV/ZIP（不生成 `.apkg`）；局域网模式不支持公网暴露；请勿使用 `python -O` 启动。

---

## 开发者与贡献

架构图、目录结构、Python / Node.js / Edge 扩展测试命令与图标生成脚本，请查阅 **[技术架构与开发指南](docs/developer/architecture.md)**。  
常见问题与故障排查请见 **[FAQ](docs/user-guide/faq.md)**，版本演进记录请见 **[CHANGELOG](docs/CHANGELOG.md)**。
