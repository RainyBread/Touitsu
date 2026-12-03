# Touitsu 设计文档索引

> 更新日期：2026-12-03 ｜ 适用范围：Touitsu 日语词典工作站（查词页 + 词典库页）
> 本目录只做设计沉淀与追溯，**不驱动代码改动**；实现状态以各文档内标注为准。

## 文档入口

| 文档 | 一句话摘要 | 状态 |
|---|---|---|
| [design-principles.md](design-principles.md) | 「书桌/侧边组件」总体设计倾向与核心原则 | 设计方向（部分待实现） |
| [operation-logic.md](operation-logic.md) | 查词主路径、匹配模式、标签多选、词典库分组、文件夹扫描、卡片高度修复的操作逻辑与验收 | 部分已实现 |
| [design-tokens.md](design-tokens.md) | 基础/语义/组件三层 token、标签注册表、深色映射、可访问性、进度/收录度/masonry | 已落地 |
| [search-experience.md](search-experience.md) | 候选词分区、防抖异步、内联释义、多词典并列、划词跳转、词带/Peek、连续查词、今日词单、查词轨迹树、历史栈、频率权重、性能降级 | 部分已实现（词带/Peek/轨迹树 2026-11-30；连续查词 2026-12-01；今日词单 2026-12-03） |
| [side-panels.md](side-panels.md) | 侧栏/抽屉/轨道/上下文面板的职责边界、书架层板次序、相关性线索、状态记忆、桌面/移动降级、键盘可达性 | 部分已实现（设置/词典/词条抽屉；常驻侧栏待实现） |
| [mdx-hot-add.md](mdx-hot-add.md) | MDX 热添加全链路：扫描→元数据→注册→增量索引→热挂载层板→高亮；不重启/不打断、冲突处理、异常提示、索引迁移 | 已实现首版（2026-11-27） |
| [open-questions.md](open-questions.md) | 仍需产品确认的决策项 | 待确认 |
| [setup.md](setup.md) | 图形化冷启动、导入/索引/查词原子步骤与验收 | 已落地（2026-11-27） |
| [mdx-support.md](mdx-support.md) | MDX/MDD/CSS 支持矩阵、资源与脚本边界、不承诺 100% | 已落地（2026-11-27） |
| [mdx/README.md](mdx/README.md) | MDX 修复/画像/清洗知识库索引与阅读顺序；对应 v2 第 6 节 | 已落地（2026-11-28） |
| [mdx/format-notes.md](mdx/format-notes.md) | header/key block/record block/压缩/加密/链接/重复 key 的格式要点与当前边界 | 已落地（2026-11-28） |
| [mdx/dictionary-profiles.md](mdx/dictionary-profiles.md) | 词典许可证/来源/格式/key/内容特征画像（脱敏，无正文/路径） | 已落地（2026-11-28） |
| [mdx/repair-playbook.md](mdx/repair-playbook.md) | R-01…R-14：症状→诊断→修复→验证 | 已落地（2026-11-28） |
| [mdx/cleaning-pipeline.md](mdx/cleaning-pipeline.md) | 固定 10 阶段清洗管线、当前可执行子集与目标差距 | 已落地（2026-11-28） |
| [mdx/cleaning-config-schema.md](mdx/cleaning-config-schema.md) | 每本词典的配置项/默认值/三份完整样例 | 目标契约（runner 未实现） |
| [mdx/verification.md](mdx/verification.md) | 索引计划/P95/链接/去重/资源/真实资产回归 | 已落地（2026-11-28） |
| [build-pipeline.md](build-pipeline.md) | M4 制作管线：JSONL/JSON/CSV/TSV/HTML → 中间层 → MDX；别名、合并、校验与当前边界 | 首版已实现（2026-11-28） |
| [content-search.md](content-search.md) | 释义正文 FTS5：懒建索引、短查询回退、API/UI 与当前边界 | 首版已实现（2026-11-28） |
| [anki-export.md](anki-export.md) | 当前结果卡片导出 Anki CSV/ZIP、字段、音频与限制 | 首版已实现（2026-11-28） |
| [mcp.md](mcp.md) | M5 MCP stdio：list_ops/call_op、读写确认、参数校验与 Agent 批量任务 | 首版已实现（2026-11-28） |
| [frequency.md](frequency.md) | 收录度代理与真实语料词频：导入格式、回退、排序与边界 | 首版已实现（2026-11-28） |
| [maintenance-principles.md](maintenance-principles.md) | 维护原则与落地检查 | 已落地（2026-11-27） |
| [ui-audit.md](ui-audit.md) | 控件→行为→状态审计基线 | 已落地（2026-11-27） |
| [op-matrix.md](op-matrix.md) | 操作→原子 op→API→测试 | 已落地（2026-11-27） |
| [api.md](api.md) | 端点、鉴权、job、弃用时间表 | 已落地（2026-11-27） |
| [acceptance.md](acceptance.md) | 可测验收指标与基线模板 | 已落地（2026-11-27） |
| [ux-review-2026-11-27.md](ux-review-2026-11-27.md) | 首次体验/响应时间基准的结论、采纳项、延后项与复测口径 | 已落地（2026-11-27） |
| [roadmap.md](roadmap.md) | 未完成计划与路线图：M4/M5、竞品缺口剩余、设计方向待实现、待验证项、已知限制 | M4/M5 首版完成（2026-11-28） |

## 实现状态图例

- **已实现**：代码已合入并通过测试（pytest / node --test / 浏览器实测）。
- **进行中**：代码已写但未提交或未完整验证。
- **待实现**：仅有设计，尚未动工。
- **待确认**：需产品拍板，见 open-questions.md。

## 当前实现快照（2026-11-27 修订）

- **安全**：iframe sandbox + 严格/兼容两套 CSP；父页面移除词典 HTML innerHTML；资源 containment/主动内容拦截；LAN scan 需配对；公网 bind 拒绝；配对改为短期 HttpOnly 会话 + 限速/退避；ASGI 工厂消除 import 副作用。
- **数据**：分组=词典源根目录名；tombstone/归档删除与恢复；多 CSS/多分卷 MDD；索引按 dict_id + legacy 迁移/备份/回滚；config 保留无关键。
- **长操作**：job + 诊断/修复进度/取消/校验；索引/读音/收录度 job；旧同步端点标 Deprecation。
- **内容**：类感知活用还原；候选精确/读音/活用/前方；收录度（覆盖度代理）固定尺度异步条。
- **交互**：多选模式/词典详情/自定义标签/分组文案/目录浏览器；行优先 masonry + 同 key 引导 + 折叠；主题太阳/月亮；设置抽屉/UniDic 引导/首次向导/start.bat。
- **2026-11-27 搜索体验补充**：标签单选/多选并集；无结果不记历史；UniDic 短单位选区回退；底部左右历史键；sticky 搜索控制台 + 紧凑态；行内候选/自动查询（默认关）；单词级侧边索引；前方/后方索引区间查询 + schema v3 反向键；脱敏测试词快照。详见 [ux-review-2026-11-27.md](ux-review-2026-11-27.md)。
- **2026-11-28 MDX 知识库**：新增 [mdx/](mdx/README.md)，把格式/词典画像/修复手册/清洗配置/验证固化；明确“可执行子集”与“目标契约”的边界。
- **2026-11-30 学习者流**：选中读音胶囊升级为可展开词带（内容词可点、助词弱化、活用“活”标记）；胶囊与展开词带的音调核假名标红（0 不标、多值取第一个）；单击内容词就地 Peek（纯文本首义，不写历史），卡内可切换词典并默认优先日中/双解，Peek 内滚动不会关闭气泡；面包屑当前词打开会话内查词轨迹树（分支保留、刷新清空）。`/api/peek` 返回全部命中与默认项；`pitch` 增加 `c_type/c_form`。候选未更新时 Enter 搜索当前文本，不再选中上一词的候选。详见 [search-experience.md](search-experience.md)。
- **2026-12-01 连续查词**：搜索框的空格/全角空格/制表/换行分隔词；整串零结果时自动回退，不再确认；引号保护含空格短语，上限 10 个词。从第一个词开始显示，整批词写入历史与轨迹并列组，底部 ←/→ 按需查询切换，不预加载；无结果词停在当前词并保留，可在轨迹中标记「未找到」。`Ctrl+Enter` 强制连续查词；正文模式/自动查询不触发。纯前端改动，无后端 API 变更。详见 [search-experience.md](search-experience.md)。
- **2026-12-03 今日词单**：从用户启用词典/键索引/读音/收录度抽取词群（类语 entry:// + 前后缀词族），后台 job 生成 `data/recommend.db`；启动默认收起控制台，空态显示只带标题的 2×5 书架（熟悉/新词群），卡片显示 UniDic 书写假名（正常文字色）+ 音调数字/红色音调核，悬停预览大意/切换词典/详细查询，直接点击查词；搜索行「今日词单」按钮（替代剪贴板）与命令面板重开，换一批/重建/导出 Anki；不预置词表或主题，不扫正文、不联网、不做 SRS。启动只读池，不发起 10 次词典查询。详见 [search-experience.md](search-experience.md)。

## 历史快照（2026-11-26）

- **已实现**：离线原子操作内核（mdxio 懒加载随机访问、SQLite 键索引、精确/前缀/后方查词、`@@@LINK` 重定向跟随、日语活用还原、catalog 扫描注册与类型推断）；FastAPI 层；Web 阅读器（iframe 隔离渲染、`sound://`/`entry://` 重写、音频播放含 `.aac`、释义内跳查）；**P1 卡片高度修复**；**P2 三层 token + 标签注册表**（界面不暴露内部字段）；**P3 标签高效多选 + 查词主路径**（Ctrl/Shift/全选/反选/清空、任一·全部、已选 chip 栏、渐进披露、空态最近、状态持久化）；**P4 三匹配模式**（全文/前方/后方分段控件 + 持久化 + 重置 + 过期响应守卫）。
- **已实现首版（2026-11-27）**：P5 词典库文件管理器式重构（层板/多选/详情/删除归档/文件夹浏览器/配置根/README）；P6 部分（命令面板/历史/深色/无结果建议/并置折叠/主题跟随系统）。**仍待实现**：侧栏书架、相关性连线、完整虚拟滚动、星图交互增强。
- **设计方向（本轮新增）**：「有索引的书架」侧栏空间秩序（design-principles 七、side-panels 七–十）与 MDX 热添加规范（mdx-hot-add.md），均待实现。
- **设计方向（星图）**：「星图/探索模式」二维关系视图（design-principles 八、search-experience 十一、side-panels 十一、design-tokens 九）——并置默认、列表一键可切、图为第二层探索，确定性径向布局、缩略/完整分离、节点阈值聚合；当前只读原型。卡片高度阈值规则：低于阈值完全展开无滚动条。

## 统一术语

| 术语 | 含义 |
|---|---|
| 词典 | 一部 mdx/mdd 词典资源（dictionary） |
| 词条 | 词典中的一个词头及其释义（entry / headword） |
| 候选词 | 输入阶段建议列表中的待选项（suggestion） |
| 结果卡片 | 查词后每部词典的可折叠展示单元（result card） |
| 侧边组件 | 服务于上下文与比较的侧栏/抽屉/轨道/面板（side panel） |
| 匹配模式 | 智能 / 前方 / 后方 三种查询方式（match mode） |
| 标签注册表 | 内部标签 id → 显示名/颜色/底色/排序 的映射（tag registry） |
| 分类 | 词典按类型标签归成的用户可读类别（category），侧栏层板的组织单位 |
| 层板 | 侧栏书架中承载一个分类词典的横向单元（shelf） |
| 相关词典簇 | 同词条在多部相关词典的结果并置成的组（related dictionary cluster） |
| 相关性线索 | 表达词典相关性的空间/视觉手段：相邻、连线、色带、同色 chip（relevance cue） |
| 热添加 | 运行时新增词典并挂载到侧栏，不重启不打断（hot-add） |
| 增量索引 | 仅对新词典建索引、不动旧索引的构建方式（incremental index） |
| 中心节点 | 星图探索模式中代表查询词的中心节点（center node） |
| 层级 | 星图的分类→词典→词条摘要圈层（layer） |
| 边 | 星图中表达相关性的连线：共享词头/同分类/跳转来源（edge） |
| 聚合节点 | 超阈值时合并的「+N 部」节点（aggregate node） |
| 缩略摘要 | 节点跟随浮层：词典名+词性+首义项+高亮片段（thumbnail summary） |
| 完整词条 | 点击节点后在侧滑面板渲染的完整释义（full entry） |
| 探索模式 | 显式进入的二维关系视图；列表仍为默认主路径（exploration mode） |

## 维护约定

1. 每份文档顶部标注更新日期；结论变更时保留旧结论并注明「已更新 / 待确认」，不静默删除。
2. 界面与文档一律使用用户可读名称（如「日中」），内部字段（如 `ja_zh`）只出现在配置层与代码层。
3. 同一页面同一功能只保留一个入口；跨页面快捷跳转不在此限。