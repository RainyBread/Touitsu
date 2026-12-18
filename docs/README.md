# Touitsu 文档导航

> 更新日期：2026-12-18 ｜ 适用范围：Touitsu 日语阅读与词汇工作台（Web + Edge 扩展 + Android Flutter）

本目录按受众分为**用户使用指南**、**开发者文档**、**设计与决策规范**以及**历史审计与演进记录**。

---

## 1. 用户使用指南（面向普通用户）

| 文档 | 内容说明 |
|---|---|
| [user-guide/getting-started.md](user-guide/getting-started.md) | 安装、启动、导入第一批词典与配置 UniDic 读音/音调 |
| [user-guide/search-and-reading.md](user-guide/search-and-reading.md) | 搜索模式、多词典并置阅读、划词音调/词带/Peek、连续查词、今日词单、类语探索与快捷键 |
| [user-guide/library-and-repair.md](user-guide/library-and-repair.md) | 词典库管理、脚本安全模式、诊断修复、数据备份迁移与局域网访问 |
| [user-guide/faq.md](user-guide/faq.md) | 启动、词典样式、音调、局域网与 Edge 扩展常见故障排查 |
| [anki-export.md](anki-export.md) | 导出 Anki CSV 与可选 MDD 音频 ZIP 的字段与限制 |
| [frequency.md](frequency.md) | 词典收录度与自定义语料词频导入、排序说明 |
| [../edge-plugin/README.md](../edge-plugin/README.md) | Microsoft Edge 划词扩展的安装、使用、隐私边界与测试 |
| [../flutter-app/README.md](../flutter-app/README.md) | Android 平板离线客户端的功能、导入与构建说明 |

---

## 2. 开发者文档（面向贡献者与维护者）

| 文档 | 内容说明 |
|---|---|
| [developer/architecture.md](developer/architecture.md) | 系统架构图、目录结构、开发与测试命令、图标生成 |
| [api.md](api.md) | REST API 端点、鉴权/局域网配对、后台 Job 与 Edge 扩展契约 |
| [op-matrix.md](op-matrix.md) | 用户操作 → 原子 op → REST API → 测试文件映射矩阵 |
| [maintenance-principles.md](maintenance-principles.md) | 工程维护原则与落地检查清单 |
| [build-pipeline.md](build-pipeline.md) | M4 CLI 制作词典管线（JSONL/CSV/HTML → MDX） |
| [mcp.md](mcp.md) | M5 MCP stdio 服务接入与 AI Agent 批量任务 |
| [content-search.md](content-search.md) | 释义正文 FTS5 索引机制、回退扫描与性能边界 |
| [mdx-support.md](mdx-support.md) | MDX/MDD/CSS 支持矩阵与 iframe 安全边界 |
| [mdx/README.md](mdx/README.md) | MDX 格式笔记、词典画像、修复手册、清洗管线与验证知识库（7 份） |
| [pitch-accent-inflection.md](pitch-accent-inflection.md) | 活用形音调推导规则（UniDic、助动词链、例外与回退） |
| [pitch-inflection-rule-candidates.md](pitch-inflection-rule-candidates.md) | 活用形音调候选规则人工审核表 |

---

## 3. 设计与产品决策规范

| 文档 | 一句话摘要 | 当前状态 |
|---|---|---|
| [design-principles.md](design-principles.md) | 「书桌与有索引的书架」「星图探索」核心设计原则与反模式 | 设计方向（部分待实现） |
| [design-tokens.md](design-tokens.md) | 基础/语义/组件三层 Token、标签注册表、深色映射与测高基线 | 已落地 |
| [search-experience.md](search-experience.md) | 候选、并置、划词、词带/Peek、连续查词、今日词单、类语探索与星图规范 | 核心已实现 |
| [side-panels.md](side-panels.md) | 侧栏/抽屉/轨道/侧边单词索引的职责边界与移动端降级 | 部分已实现（常驻侧栏待实现） |
| [operation-logic.md](operation-logic.md) | 主路径、匹配模式、标签多选、词典库与卡片高度修复验收 | 核心已实现 |
| [mdx-hot-add.md](mdx-hot-add.md) | MDX 热添加全链路、增量索引与冲突处理规范 | 首版已实现 |
| [open-questions.md](open-questions.md) | 仍需产品确认的决策项与新组件职责登记 | 待确认 |
| [roadmap.md](roadmap.md) | 路线图、竞品缺口剩余项与已知限制 | 持续更新 |

---

## 4. 演进记录与历史审计

| 文档 | 内容说明 |
|---|---|
| [CHANGELOG.md](CHANGELOG.md) | 2026-11-26 至今的完整阶段实现快照与演进记录 |
| [setup.md](setup.md) | 图形化冷启动 8 步原子验收清单 |
| [ui-audit.md](ui-audit.md) | UI 控件 / 文案 / 安全审计基线 |
| [acceptance.md](acceptance.md) | 可测验收指标与多轮回归记录 |
| [ux-review-2026-11-27.md](ux-review-2026-11-27.md) | 2026-11-27 首次体验与响应时间基准结论 |

---

## 5. 统一术语表

| 术语 | 含义 |
|---|---|
| **词典** | 一部 `.mdx` / `.mdd` 词典资源（dictionary） |
| **词条** | 词典中的一个词头及其释义（entry / headword） |
| **候选词** | 输入阶段建议列表中的待选项（suggestion） |
| **结果卡片** | 查词后每部词典的可折叠展示单元（result card） |
| **匹配模式** | 智能 / 前方 / 后方 / 正文 四种查询方式 |
| **标签注册表** | 内部标签 id（如 `ja_zh`）→ 用户可读名称/颜色的映射 |
| **相关词典簇** | 同一词头在多部词典中的结果并置成的组（cluster） |
| **词带 / Peek** | 点击划词音调胶囊展开的分词带，及单击内容词弹出的就地大意预览 |
| **热添加** | 运行时扫描并挂载新词典，不重启服务、不打断当前查词 |

## 6. 文档维护约定

1. 每份文档顶部标注更新日期；结论变更时保留历史追溯并注明更新，不静默删改。
2. 界面与用户文档一律使用可读名称（如「日中」），内部字段（如 `ja_zh`）仅出现在配置与代码层。
3. 用户操作说明统一维护在 `docs/user-guide/`，避免在 README、设计规范与验收文档中多处重复。
