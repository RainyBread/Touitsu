# Touitsu 实现演进记录（Changelog）

> 本文件记录 Touitsu 从早期原型到多端工作台的阶段性实现快照（原位于 `docs/README.md`），用于追溯功能演进与历史决策。

---

## 2026-12-18

### Japanese Editorial 视觉升级与三阶段体验闭环（Phase 1–3）
- **设计系统与深色模式修复（Phase 1）**：[web/tokens.css](../web/tokens.css) 升级为 **Japanese Editorial（日式编辑书桌）** 色板（和纸暖白 `#F9F8F5` / 墨夜暖黑 `#141311` / 绀青 `#2B59C3` / 朱红音调核 `#C43B3B`）；新增 `--font-family-ja` / `--font-family-ja-serif` 并落地 `--font-family-mono`；[web/style.css](../web/style.css) 实现零硬编码 hex 色值，彻底修复深色模式下 `.content-hit mark`、划词胶囊与词带可读性；并置词头簇去外框改为左侧 `3px` 色带；宽屏为右侧 `#side-index` 预留安全留白并补齐 `768–1100px` 平板断点。
- **核心查词交互升级（Phase 2）**：
  - 新增纯逻辑模块 [web/lib/peekpos.js](../web/lib/peekpos.js)（配 5 项回归单测），解决网页放大/拥挤时悬停词单中间卡片 Peek 遮挡并抢走指针焦点的问题（四向自动翻转 + 动态 `maxHeight` + 指针避让）。
  - 合并搜索控制台双折叠为单一 **「筛选 (N)」** 两态开关；结果视图切换（并置/列表/星图）直接复用 `state.lastResultData` 零延迟重绘；合并全局 `Escape` 优先级关闭栈并防护方向键误触；为全部动态日文 DOM 节点注入 `lang="ja"`。
- **体验闭环与 Edge 扩展对齐（Phase 3）**：
  - 顶栏 `⚙ 设置` 新增后台任务呼吸指示点，词典导入 Toast 提供「查看进度」一键直达设置「数据维护」分区；设置抽屉新增顶部快速分区锚点。
  - 局域网已配对会话取消高频阻塞式 `window.confirm`（高危操作保留各自显式确认）；命令面板补齐星图/设置/筛选/全部折叠；异步写操作统一接入 `withBusyButton` 防连点保护。
  - Edge 扩展同步 Japanese Editorial 明暗色板与暗色划词浮层，清理 Popup 底部重复设置按钮，并在 Options 新增「默认音调显示模式（变形 / 原形）」预设。
- **文档体系重构**：精简 [README.md](../README.md) 为产品首页，建立 `docs/user-guide/` 与 `docs/developer/architecture.md`，独立出本 `CHANGELOG.md`。
- **Android Flutter 与 Edge 扩展同步升级**：
  - Flutter `TouitsuTokens`/`TouitsuPalette` 对齐 Japanese Editorial 色板与圆角，新增 `subtle`/`borderStrong`/`accentPitch`/`accentInflect`；修复 `SelectionLayer`、正文搜索 `<mark>` 高亮、`PitchStrip` 与 `ExplorePage` 的深色硬编码。搜索页合并为单一「筛选 (N)」两态并默认收起（展开区限高 34%/280px）；并置词头簇去外框、左置 3px 绀青色带；今日词单关闭后新增「展开今日词单 / 类语探索」入口；设置弹窗增加外观/搜索/UniDic/数据维护锚点；外接键盘支持 `Esc` 分层关闭与 `/` 聚焦搜索框。
  - Edge 扩展 `position.js` 在上下均无法容纳浮层栈时选出较宽松一侧并返回 `maxHeight` 动态限高（`main.js` 仅压缩 Peek 主体内部滚动），防止遮住选区；新增 `overlayTheme`（跟随系统/浅色/深色）设置并在 Shadow DOM 支持明暗强制切换；`sync-vendor.mjs` 生成 `shared/tokens.css` 供 Popup/Options/Offline 复用，三处不再手写色板；`/api/pitch` 失败时在查词按钮 title 给出原因提示。
  - **词单 Peek 超时反馈**：`web/app.js` 为今日词单悬停 Peek 的 `/api/peek` 请求增加 12 秒超时与错误态；超时/HTTP 失败/断网不再永久停留在「载入大意…」，而是显示原因与「重试 / 直接查询」入口。
  - **智能查询慢的排查结论**：该现象不是 HTML/CSS 大更新引入。直接 `curl /api/lookup` 也需约 50–68 秒；启用词典已达 52 部，超过后端 `lookup._READER_CACHE_SIZE = 40`，导致每次查询都在 52 个 `LazyMDict` 之间发生 LRU 抖动（实测缓存 40 时第二轮 49.8 秒，调至 80 后第二轮 0.10 秒）。
  - **动态 reader 缓存修复**：新增 `lookup.ensure_reader_cache_capacity()`（按启用词典数 + 16 增长、下限 40、不缩小），服务端预热与 `get_dicts()` 均会刷新容量；Flutter `LookupService` 同步动态扩容。实测修复后 `/api/lookup` 与 `/api/peek` 约 0.13–0.28 秒。Flutter 划词 Peek 与 Edge `/api/peek` 同步为 12 秒超时，并为超时给出「本地词典可能仍在建立索引或刚载入」提示与重试入口。

---

## 2026-12-11

### Peek / 意志形与规则审核
- 变形模式 Peek 新增 segment `lookup`，假名变形词按 `kanaBase` 查原形（如 `たべ→たべる`、`いっ→いう`、`し→する`、`こ→くる`），未命中回退表层；Web / Edge / Flutter 同源。
- 意志形确认采用倒数第二拍 `N−1`，补全多类动词回归测试；修复意志形接 `と`/`か` 等助词时核误用词典形 `aType` 的问题（如 `なしとげようと[5]`）。
- 基于新明解 rule 41/83/89 与 UniDic 建立候选规则审查表（[pitch-inflection-rule-candidates.md](pitch-inflection-rule-candidates.md)），审核落地平板规则命令形取末拍（`IMP-01`），`IMP-02`/`VOL-01` 补回归测试。

### Android 平板移植回归
- 词条内按住约 100ms 进入自绘划词（由 `LongPressGestureRecognizer` accept 后触发 `__touitsuBeginAt`），锁定页面滚动并实时显示跨行闭区间选区，松手显示查词与音调气泡；快速滑动保持滚动，多指取消。
- 侧边索引按键逐视口滚动到目标 `GlobalKey`，并在 WebView 异步展开期间持续钉住目标。
- 长词条提供顶部「展开完整词条」，展开后由外层列表滚动；键索引、正文、读音、收录度与今日词单共用维护队列串行执行，降低内存峰值。
- 三端统一使用仓库根目录 `IconDesign.jpg` 作为图标源。

---

## 2026-12-10

### 新人模拟与回归修复
- 活用候选按启用词典覆盖度排序；Anki 导出跟随 `@@@LINK` 别名并导出全部音频。
- 同资源后台任务改为 FIFO 排队；正文进度按整体词典数/词条重算；UniDic `auto` 不再被误报为回退。
- 导入预览增加全选/全不选/仅未导入/反选；词典源默认不勾选并提示整根目录语义。
- 结果首屏 40 条窗口化 + 加载更多；移动端标签换行与 44px 触控目标；iframe 选区补 `selectionchange`/`touchend`。
- 详见 [acceptance.md](acceptance.md) 2026-12-10 记录。

---

## 2026-12-09

### 活用形音调与标点支持
- 划词读音胶囊默认切换为 **「变形」** 模式，按 UniDic `aType` + `cType`/`cForm` + 助动词链推导表层核（`助けて[2]`、`食べさせられた[5]`、`働かされた[0]`）。
- 音调单位在助词后断句，非自立动词另起单位，代名詞纳入内容词，已知 0 调显示 `[0]`；展开词带顶部提供「原形 / 变形」切换并持久化；标点作为不可点击 `.sel-punct` 连接词显示。
- `/api/pitch` 新增 `punct` 字段；Edge 扩展升级至 `0.1.2` 对齐上述能力。详见 [pitch-accent-inflection.md](pitch-accent-inflection.md)。

---

## 2026-12-03

### 今日词单、类语探索与 Edge 扩展
- **今日词单**：后台 job 基于用户启用词典与索引生成 `data/recommend.db`，空态展示 2×5 书架，支持悬停 420ms 大意 Peek、换一批与导出 Anki。
- **类语探索**：复用词群池按种子行分页展示关系词（每页 12 行），支持类型/关键词筛选与实时读取类语词典回退。
- **选区读音上限调整**：取消选中文字 40 字触发上限；小胶囊最多展示前 50 个单位，展开词带展示全部。
- **Edge 划词扩展**：`edge-plugin/` 移植站内四级划词浮层，通过 `/?q=词&trim=1` 深链在专用标签页打开本应用。

---

## 2026-12-01

### 连续查词（Batch）
- 支持空格/全角空格/制表/换行分隔多词（引号保护含空格短语，上限 10 词），整串零结果自动回退，`Ctrl+Enter` 强制触发；整批写入历史与轨迹并列组，按需查询切换。

---

## 2026-11-30

### 可展开词带、就地 Peek 与查词轨迹树
- 选中读音胶囊升级为可展开词带，音调核假名标红；单击内容词就地 Peek（不写历史、可切词典）。
- 面包屑当前词打开会话内查词轨迹树（保留分支，刷新清空）。
- 候选未更新时 `Enter` 搜索当前文本，不再选中旧候选。

---

## 2026-11-28

### MDX 知识库、正文检索、Anki、语料词频、M4/M5 首版
- 新增 [mdx/](mdx/README.md) 格式/画像/修复/清洗/验证知识库。
- 落地释义正文 FTS5 检索（[content-search.md](content-search.md)）、Anki CSV/ZIP 导出（[anki-export.md](anki-export.md)）、语料词频导入（[frequency.md](frequency.md)）、M4 CLI 制作管线（[build-pipeline.md](build-pipeline.md)）与 M5 MCP stdio 服务（[mcp.md](mcp.md)）。

---

## 2026-11-27

### 安全隔离、书架重构与首次体验基准
- **安全与数据**：iframe sandbox + 双模式 CSP、LAN 配对短期 HttpOnly 会话、分组=词典源根目录名、tombstone 归档恢复、索引按 `dict_id` 迁移备份与回滚。
- **交互与性能**：行优先 Masonry 并置默认、多选批量操作、文件夹浏览器、sticky 搜索控制台与紧凑态、单词级侧边索引、前方/后方区间查询（schema v3 反向键）。详见 [ux-review-2026-11-27.md](ux-review-2026-11-27.md)。

---

## 2026-11-26

### 初始内核与基础阅读器
- 离线原子操作内核（mdxio 懒加载、SQLite 键索引、`@@@LINK` 跟随、日语活用还原、catalog 扫描）；FastAPI 层；Web 阅读器（P1 卡片测高、P2 三层 Token + 标签注册表、P3 标签多选、P4 三匹配模式）。
