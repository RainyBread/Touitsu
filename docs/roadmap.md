# 未完成计划与路线图

> 更新日期：2026-11-28 ｜ 状态：M4 首版已实现，其余逐项标注依赖与验收
> 汇总本次会话提出但尚未完成的计划，供后续排期。已完成项见 [README.md](README.md) 实现快照；待确认决策见 [open-questions.md](open-questions.md)。
> 约束沿用：仅写入 Touitsu；词典源文件只读；原子操作先测试后暴露；UI 不暴露内部字段。

## 已完成（2026-11-27 搜索/性能轮）

- 标签单选/多选 + 并集语义；无结果不写历史；选区 UniDic 短单位递归回退；选词不回顶部。
- 底部左右历史键；sticky 搜索控制台 + 紧凑态；行内候选/自动查询（默认关）；侧边单词索引。
- 前方/后方/读音前方索引区间查询 + schema v3 反向键；长活用候选批量解析。
- 脱敏测试词快照 + 显式刷新脚本 + env-gated 真实资产回归。
- 基准 P0/P1 快修（Enter 首候选、移动端 390px、配置源根、修复链接、查询错误态、索引 job 假成功、cluster 计数）。
- 制作管线 M4 首版（JSONL/JSON/CSV/TSV/HTML → MDX）；释义正文 FTS5；Anki CSV/ZIP 导出；MCP stdio 首版；真实语料词频导入/可选排序（2026-11-28）。
- 详见 [ux-review-2026-11-27.md](ux-review-2026-11-27.md) 与 [acceptance.md](acceptance.md)。

## 一、剩余里程碑

### M4 · 制作管线（阅读↔创作闭环）
- **范围**：把源格式解析、统一中间层、MDX 打包、成品校验收敛到 `core/build/`；支持 kaikki/Wiktionary JSONL、JSON、CSV/TSV、HTML 等源 → `BuildEntry` → mdx 打包。
- **原子 op**：`parse_source` / `to_intermediate` / `pack_mdx` / `verify_pack` / `build_dictionary`。
- **验收**：给定一份 JSONL 源，产出可被查词/星图正常渲染的 mdx；打包后 `verify_pack` 重开校验条目数与链接；源文件只读。
- **依赖**：`mdict_utils.writer`；修复内核的 key/`@@@LINK`/`entry://` 语义。
- **状态**：**首版完成（2026-11-28）**，见 [build-pipeline.md](build-pipeline.md)。
  - 已实现：JSONL/JSON/CSV/TSV/HTML 解析；kaikki 常用字段渲染；别名 `@@@LINK`；重复 key 合并策略；输出不覆盖；重开校验；源 SHA-256 前后比对；CLI `touitsu build` 与 5 个原子 op。
  - 未实现：REST/API 与 UI 入口、MDD/CSS/资源打包、与 `repair.load_entries` 完全统一的对象模型、kaikki 全字段/模板映射、大文件作业进度。

### M5 · MCP server（AI Agent 工具层）
- **范围**：把 `core/ops.OPS` 注册的原子操作经 MCP 暴露给 Qoder/Claude 等 Agent；支撑立项初衷 #4「N1 语法清单 + 例句 + 索引」类批量任务。
- **原子 op**：`list_ops` / `call_op`（带 schema 校验）；只读优先，写操作要求显式 `confirm=true`。
- **验收**：Agent 经 MCP 完成「按标签/前缀筛选词条 → 导出清单 + 首义项 + source_anchor」批量任务；不绕过原子操作契约。
- **依赖**：`ops.py` 注册表稳定；标签/收录度/读音索引就绪。
- **状态**：**stdio 首版完成（2026-11-28）**，见 [mcp.md](mcp.md)。
  - 已实现：`touitsu mcp`；`initialize/tools/list/call/ping`；`list_ops` 暴露读写分类与 schema；`call_op` 必填/未知参数/类型校验；写操作 confirm 闸门；`list_entries` 批量读 op；stdio 换行 JSON-RPC。
  - 未实现：resources/prompts、HTTP/SSE/OAuth、远程 MCP、job 进度通知、MCP 客户端侧写操作确认 UI、词条级 JLPT 标签解析。

## 二、竞品功能缺口（剩余）

| 项 | 范围 | 验收 | 状态 |
|---|---|---|---|
| Anki/卡片导出 | 查词后一键生成卡片（词头/释义/读音/音频），导出 CSV；可选音频 ZIP | 选定词条导出可在 Anki 导入；音频可选 | **首版完成（2026-11-28）**，见 [anki-export.md](anki-export.md)；AnkiConnect/.apkg 未实现 |
| 释义内容 FTS | 正文全文检索（FTS5），独立于「智能」词头匹配（#18 已确认单独立项） | 正文关键词命中并定位词条；懒建索引 + 迁移 | **首版完成（2026-11-28）**，见 [content-search.md](content-search.md)；1–2 字回退扫描 |
| 真实语料词频 | 以用户导入的语料词频叠加当前「收录度」覆盖度代理（#8） | 候选/参考排序可用真实词频；保留覆盖度回退 | **首版完成（2026-11-28）**，见 [frequency.md](frequency.md)；不附带语料/不联网抓取 |

## 三、设计方向待实现

| 项 | 范围 | 关联文档 | 状态 |
|---|---|---|---|
| 常驻侧栏书架 | 分类层板次序（默认序+拖拽）、命中浮起、收起记忆、桌面分栏/移动抽屉 | side-panels 七–十 | 待实现 |
| 相关性线索 | 同分类色带、共享词条连线、相关词典簇并置增强、「相关词典」轻轨 | search-experience 九/十 | 待实现 |
| 完整虚拟滚动 | 结果过多时分批渲染/虚拟滚动，避免长列表卡顿 | search-experience 五 | 待实现 |
| 星图交互增强 | 边语义完整（跳转来源虚线/同分类色带）、缩略摘要高亮匹配片段、与历史栈/面包屑联动、移动端纵向树降级 | design-principles 八、search-experience 十一 | 只读原型已就，增强待实现 |
| 节点固定位置 | 是否允许用户拖拽固定节点（#24，首版纯确定性） | design-principles 八 | 待确认 |

## 四、待验证项（本环境无法实测）

| 项 | 说明 | 验收 |
|---|---|---|
| 局域网真机 | 手机同网段查词/浏览词条/播放 MDD 音频；未配对写操作被拒；关闭局域网仅 localhost | 真机端到端通过（已用 TestClient 模拟远程验证守卫逻辑） |
| mDNS 解析 | `http://touitsu.local:8765` 实际解析依赖系统/路由 | 同网段设备可经 mDNS 名访问 |
| 兼容性全量巡检 | 当前采样 200 条/部，长尾问题可能漏检 | 全量或扩大采样巡检 + 回归 |
| 视觉像素走查 | 浏览器面板开启后的像素级/多分辨率走查（1920/2560、四角选区气泡） | 无重叠/溢出/裁剪 |
| 正式 P95/CLS | 本轮只做代表性 curl/CDP 复测；需 20 次以上、冷热分层、PerformanceObserver 的基线 | 记录 P95/CLS 并与基线比较 |
| 冷启动首个前方查询 | OS 文件缓存冷时首个 800+ 条 prefix 可达 11s（HTML 组装为主） | 明确首查 skeleton/分批渲染策略后再验收 |
| 侧边索引超长结果 | 371 个唯一词已可用，但未虚拟化；超长结果需要懒渲染/分组 | 1000+ 唯一词仍可操作，不阻塞主滚动 |

## 五、待确认决策（阻塞或影响实现）

见 [open-questions.md](open-questions.md) #1–7、#9–17、#19–25（仍为暂定）。重点：
- #1 匹配模式互斥/组合；#2 标签任一/全部默认；#3 侧栏默认展开态。
- #10 分栏上限；#13 分类次序；#14 命中浮起；#15 相关性判定依据。
- #19 星图展开深度；#20 节点阈值；#21 强/弱相关；#22 侧滑 vs 覆盖层；#23 移动降级；#24 节点固定。

## 六、已知限制与取舍

- **列表视图超宽屏正文行宽**：默认并置已用多栏 + 760px 卡片上限保证可读；手动切「列表」时单栏在 2560px 下行文偏长（未对 iframe 正文强制 `ch` 上限，以免破坏词典自带排版）。
- **选区气泡避让原生复制菜单**：选区上方优先 + 碰撞翻转 + 8px 安全边距；原生右键菜单位置因 OS 而异，未做像素级探测。
- **星图防重叠**：基于文本宽度的确定性半径扩张（非力导向）；极长词条名（>12 字）截断 + ellipsis。
- **读音/音调**：依赖 fugashi + 编译版 UniDic CWJ；`start.bat` 不安装/编译 fugashi，作为可选增强；缺失时优雅降级。
- **兼容性巡检为采样**：非全量；低频长尾可能漏检。

## 维护约定

- 完成一项后移入 README 实现快照并注明日期；本文件保留追溯，不静默删除。
- 新增计划须标注范围/验收/依赖/状态，并与 open-questions 的待确认项联动。