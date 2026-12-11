# 可测验收指标

> 更新：2026-12-10 ｜ 替代“文档已交付”的口径；每次发布按此表记录结果。

| 指标 | 目标 | 验证 |
|---|---|---|
| 死控件 | 0 | `docs/ui-audit.md` 无红行；逐个点击/键盘检查 |
| 按键 → 弹窗 P95 | ≤ 基线 + 100ms | 同机 20 次打开详情/设置，Performance API/DevTools 记录 |
| 异步布局位移 | CLS ≤ 0.1 | 候选收录度异步返回、iframe 高度变化、masonry 重排；PerformanceObserver |
| 非 2xx 成功 toast | 0 | 模拟 401/500/超时，确认只显示失败 |
| 诊断进度 | 阶段 + 已扫描/总数；可取消 | 大词典实测（如 100 万词条） |
| 并置 | 行优先 masonry；同 key 有引导 | 同一查询 row/column A/B 截图与顺序对比 |
| 删除 | 源文件存在；重启不复活；可恢复 | pytest + 手工重启 |
| MDX 格式 | v2 GBK/GB18030、脚本词条、多 CSS、MDD 大小写混用、多分卷（重复 key 样本待补） | `pytest` 真实/生成样本 |
| 安全 | 脚本不执行；父页无 `stripHtml`；资源不越界；scan 401；公网 bind 拒绝；配对退避 | `pytest` + 浏览器恶意样本 |
| 冷启动 | 新 clone 双击 start.bat → 向导导入 → 查词 | 临时 data_dir 手工走查 |
| 旧端点 | UI 无调用；Deprecation/Sunset 头存在 | `curl -i` + 代码搜索 |
| MDX 修复手册 | `R-01…R-14` 每条有诊断/修复/验证命令 | [mdx/verification.md](mdx/verification.md) |
| 清洗配置泛化 | 3 本特征不同的配置；第三本只改配置跑通 | 目标契约；`clean` runner 未实现前不得标通过 |
| 真实资产 | 默认关闭；固定快照；不写正文/路径 | `MDX_REAL_ASSETS=1` + `tests/test_real_assets.py` |

## 基线记录

在实施前后各记录一次：

```
date: 2026-11-27
version/commit: working tree (plan approved)
key→dialog P95: not yet measured (template)
CLS (suggest/iframe/masonry): fixed-width coverage bar; browser smoke no visible jump
dead controls: headless smoke of settings/manage/search; no console exceptions
non-2xx toast: request wrappers reject; manual 401 checks pending
notes: UI smoke covered setup/settings/manage multi-select/dict detail/search suggest/result CSP.
       Index-heavy first suggest on a 31-dictionary cold data dir can be slow; import/onboarding jobs should build indexes first.
```

## 2026-11-27 搜索体验补充验收

| 指标 | 目标 | 验证 |
|---|---|---|
| 标签并集 | 单词只在 A 词典、同时选 A/B 标签仍返回 | `tests/test_api.py::test_lookup_union_across_dictionaries` |
| 无结果历史 | 查询前后 history/recents 不变 | 浏览器 smoke / 纯逻辑检查 |
| 选区回退 | `猫が好き` → `猫`；全失败才 toast | `tests/test_trim.py` + `test_api.py::test_lookup_selection_trim_fallback` |
| 自动查询 | 默认关；开启后 400ms、≥2 字触发；不写历史 | 浏览器 smoke（inline + 浮层两种） |
| 候选/结果 | 候选展开时结果降权；自动查询成功折叠候选 | 浏览器 computed class/`results-muted` |
| 选词滚动 | 选候选后 `scrollY` 差 ≤50px | CDP：滚到中部 → 点候选 → 读 scrollY |
| sticky 控制台 | 由 sentinel 触发；`overflow-anchor:none`；短页/贴顶/会钳制滚动时不进入；滚轮可连续跨过边界 | CDP 真实 wheel 轨迹 |
| 侧边索引 | 仅并置；≤1/列表/星图隐藏；无底框右对齐 `词-`；可收起；cluster 点击定位；滚动实时高亮 | CDP DOM/rect/class + 浏览器滚动 smoke |
| 390px | `scrollWidth==clientWidth`；三 tab 可达；高级设置可完整展开 | CDP 390×844 |
| 前缀/后缀 | 查询计划 `SEARCH` 非 `SCAN`；热 API 目标 <300ms | `tests/test_lookup_plans.py` + 31 部实测（prefix≈0.34s，suffix≈0.28s） |
| 索引 v3 | reverse 列/索引存在；旧库迁移保留 readings | `tests/test_mdxio.py` |
| 测试词 | 快照脱敏、分层；刷新脚本可重复；真资产需 env | `pytest tests/test_corpus.py`；`MDX_REAL_ASSETS=1`（兼容 `TOUITSU_REAL_ASSETS=1`） |

## 2026-11-28 交互回归

| 问题 | 验收 | 验证 |
|---|---|---|
| 拖到右邻居不换位 | 卡片右半区 drop 走 `moveAfter`；左侧仍走 `moveBefore` | `library.test.js::moveAfter supports dropping on a right neighbor` |
| `file://` 图片 404 | `file://images/x.png` 改写为 MDD 成员 `images/x.png` | `test_api.py::test_rewrite_file_scheme_resources_to_mdd_members`；真实资源 HTTP 200 |
| 紧凑边界 | 收缩前按高度差预判余量；钳制即恢复 `scrollY`；可滚动高度 100–725px 扫描（10px/50px 滚轮步进）全部能到底，0 回退/0 卡死；回顶正常展开 | CDP `Input.dispatchMouseEvent` wheel，1280×800 与 390×844，共 70 次页高扫描 |
| 复制出脚本/标签 | 桥接脚本置于 `<head>`；未闭合 `script/style` 尾部丢弃；复制前克隆并剔除脚本/样式 | `frame.test.js` + 浏览器 copy 回调 |
| 侧边索引 | ≤1/星图隐藏；无底框、右对齐 `词-`；可收起；滚动高亮 | CDP DOM/computed style |
| 侧边跳转 | cluster/list 均按控制台底边瞬间定位；iframe 内只滚动自身 | CDP `scrollY` + target `rect.top` |
| 分组/单词典混排 | 默认分组=源根目录名；仅多部共享分组进「分组」，单部在「单词典」 | CDP DOM + `test_catalog.py` |
| 输入框焦点错位 | focus 使用内描边，不改变 border box | computed style |
| 候选滚动/点击 | hover 不滚动候选；只调列表 `scrollTop`；mousedown 保留输入焦点后点击可查询 | CDP 真实鼠标事件 |
| Wikitionary 样式 | 完整 `<style>` 保留，未闭合 style 尾部才丢弃 | `frame.test.js` + srcdoc 检查 |
| 音调丢失 | 显式选择但缺失的 MeCab 后端回退 fugashi；pitch 卡片恢复 | `test_readings.py` fallback + `/api/pitch` 200 |
| 选中读音胶囊 | 设置默认关；开启后白底黑字位于「查」上方；默认变形：按音调单位显示表层读音+推导核（`助けて[2]`、`食べさせられた[5]`、`働かされた[0]`、`食べていなかった` → `たべて[1]　いなかった[2]`）；音调单位在助词后断句（`ようにならない` → `ように[1]　ならない[2]`，`なっている` → `なって[1]　いる[0]`），重复单位分别显示；展开词带顶部「原形/变形」切换并持久化；原形模式 `kanaBase+aType`（`たべる[2]`、`そうちょう[0]`）；音调核假名标红（0 不标；`3,0` 取 3；小假名同拍）；覆盖全部内容词；选中文字无字数上限；小胶囊最多前50个音调单位（超出`…`），展开词带显示全部；长内容换行；无内容词/无 UniDic 隐藏；点击胶囊不清选区 | `pitch.test.js`（accentSegments/labelPartsInflected/inflectedSegments）/`searchstate.test.js` + `test_pitch.py`；CDP 149字选区触发、小胶囊50 bracket、词带60 token；红=rgb(198,40,40) |
| 词带与 Peek | 点胶囊（含边缘留白）展开；内容词 chip、助词弱化、标点 `.sel-punct` 不可点击（连续合并）、活用“活”标记；chip 读音音调核假名标红（0 不标；多值取第一个）；派生核落在助动词时连接词内标红但不重复数字；单击内容词原地 Peek，Peek 不写历史；打开完整词条才记录；卡内下拉切换词典即时换义；Peek 内滚动不关闭气泡；未找到→直接查询；Esc 顺序关 Peek→词带→气泡；390px 不溢出 | `pitch.test.js` + CDP 真实点击/滚动（父页）与 `.tok-reading .pitch-hit` 检查 |
| Peek API | 返回 `results[]` + `default_dict_id`；默认优先 ja_zh/dual→ja_ja→…→pitch；纯文本 `snippet`；未找到 `results=[]` | `test_api.py::test_peek_*`、`test_peek_rank_*` |
| 候选新鲜度 | 输入变化后旧候选标 stale；Enter/↑↓/点击不使用旧项；Enter 搜索当前文本；提交后 pending suggest 不再弹回 | CDP 输入「猫」→改「犬」→立即 Enter；候选返回后 Enter 仍选首候选 |
| 查词轨迹树 | 会话内父子/分支；点节点跳回；历史外的分支可重新打开；Esc/外部/滚动关闭；刷新清空 | `trail.test.js` + CDP 查询/分支/跳转 |

## 2026-12-01 连续查词验收

| 指标 | 目标 | 验证 |
|---|---|---|
| 输入解析 | 半角/全角空格、制表、换行分隔；`"New York"`/`“New York”` 引号保护；连续重复合并；空段丢弃；上限 10 | `web/lib/batch.test.js` |
| 自动回退 | 显式 Enter/查询且整串零结果时直接建批次，无确认；不渲染整串无结果页 | CDP `猫 犬 鳥` → 状态 `连续查词 1/3「猫」` |
| 整串优先 | 含空格真实词条（如 `New York`）有结果时不拆批 | CDP：5 条结果，状态无「连续查词」，历史新增 `New York` |
| 不预加载 | 建批后仅请求整串与第一个词；`犬`、`鳥` 只在按 → 时请求 | CDP `performance` lookup 列表：`猫 犬 鳥` + `猫`，无 `犬`/`鳥` |
| 首词与历史 | 历史一次写入 `猫/犬/鳥`，索引在 `猫`；轨迹为同批并列节点，当前 `猫` | CDP：`history.index=0`、`trail` 三个同 `batchId` 节点 |
| 批次导航 | 底部 →/← 到下一个/上一个词时才查询；批次内跳转不截断后续词 | CDP：→ 到 `犬`/`鳥`；`犬` 节点跳转后仍可 → 到 `鳥` |
| 无结果停留 | 当前词无结果时停在当前词；批次与前进键保留；轨迹标「未找到」 | CDP `あああああ 猫` → 无结果状态；→ 到 `猫` 正常；轨迹 `.trail-miss` |
| 引号/全角 | `"New York" 猫` 解析为两个词；单个 `"New York"` 去引号按单查 | CDP 批次首词 `New York` 5 条；全角空格解析测试 |
| 强制入口 | `Ctrl+Enter` 跳过整串查询直接建批；只请求首词 | CDP `猫 犬`：新增 lookup 数为 1 |
| 上限 | 11 个词不建批，保留普通无结果并提示分批 | CDP：批次/历史不变，状态含「超过 10 个上限」 |
| 范围 | 正文 FTS、自动查询不建批 | CDP：正文零结果无批次；自动查询零结果无批次 |
| 重复词 | `猫 犬 猫` 点击第一个 `猫` 节点聚焦第一个节点而非最后同名节点 | CDP：`currentId`=首节点 ID |
| 390px | 文档无横向溢出；面包屑当前词自动滚入可见；批次与前进键可用 | CDP 390×844：`scrollWidth==clientWidth`；面包屑可横向滚动 |
| 回归 | 单查、历史、轨迹、词带/Peek 不变 | Node 116 passed；Python 未改 |

## 2026-12-03 今日词单验收

| 指标 | 目标 | 验证 |
|---|---|---|
| 数据来源 | 只从启用词典/键索引/读音/收录度抽取；无预置词表/主题；无类语时明确失败 | `tests/test_recommend.py::test_build_requires_thesaurus`；源码检查 |
| 构建 | 类语 `entry://` + 前后缀词族；目标同词典可解析；出链交集过滤跨类目链接；只写 `data/recommend.db` | 合成类语词典 build 测试；本机 31 部：174 seeds、4217 relations、约 23s（类语51/双解45/国语36/语源26/日中16） |
| 词典类型轮换 | 种子来自类语/国语/日中/双解/语源等多类型代表词典；熟悉/新词群按日期+rotation 轮换类型；新行优先不同类型 | `_pick_seed_sources`/`_new_candidates` 单测；本机 rot 0–2 输出类型 |
| POS 过滤 | UniDic POS 过滤功能词（接续/助词/代名词等）与固有名詞；词族/关系卡片均过滤；无 UniDic 时降级放行 | `test_pos_filter_rejects_function_words_and_proper_nouns`；本机类语行不再出现 そして/それから/此方/固有名 |
| 学习词典范围 | 前后缀词族与 Anki 释义优先使用最多 4 部学习型词典（日中/双解优先，其次国语） | `test_seed_sources_and_references_prefer_word_dictionary_types`；本机 4 部参考 |
| 每日选择 | 同日+rotation 稳定；2 组×5 词；两行不重复；换 rotation 变化；familiar 优先最近查询 | `test_build_pool_and_select_two_clusters` + API 测试 |
| API | `GET /api/recommend/today`、`/explore`、`/status`、`POST /api/jobs/recommend`；池未就绪返回 ready=false | `test_recommend_api_status_today_and_job`（含 explore 分页/类型/搜索） |
| 启动 | 启动默认收起控制台但保留面包屑/视图行，词单首屏可见；不发起 `/api/lookup`；无池时自动后台构建并显示进度；不阻塞搜索 | CDP：`console-collapsed`、nav-bar display flex、crumb 可见；shelf visible、首屏 lookup=0；删除池后自动构建，进度→2 行×5 卡 |
| 控制台底部间距 | 展开/紧凑/收起三态下，面包屑与视图 tab 到控制台底边一致（12px 内边距 + 1px 边框）；状态/正文索引提示在导航行上方；移动端不溢出 | CDP 1200/390：`console.bottom - nav.bottom` 均为 13px，`navIsLast=true`，390px `scrollWidth==clientWidth` |
| 类语探索 | 「类语探索」/命令面板（Ctrl+K）打开；12 行/页、上一页/下一页替换内容，每行全部关系词，不受 10 词限制；类型/关键词筛选（种子命中整行，相关词命中仅匹配卡）；卡片点击；Esc/关闭 | CDP：第1/15页 12 行 314 卡，下一页 12 行，无加载更多；来る→1 行/仅大暑来る，なる→5 行无无关词 |
| 类语探索历史 | 打开写入「类语探索」历史/轨迹；点卡查词后 ← 恢复覆盖层；收起后箭头或面包屑 ▾ 轨迹节点恢复；页码/筛选/滚动保留 | CDP：history [类语探索, 一致]；← 恢复 marker/page/rows；轨迹节点重开 |
| 类语搜索匹配 | 词形/读音/活用均可搜；精确词形/读音优先；纯假名不做任意子串（3 字以上前缀），汉字/混写保留子串；池内无结果时实时读取类语词典并标记 live | `test_recommend.py`：`q=せつない`→切ない、`q=切なく`→切ない、live API；本机 174 池外查询 せつない→切ない（28 词），なる→实时成る/鸣る类词群 |
| 类语实时回退 | 只读类语索引/条目，复用出链交集/POS 过滤，最多 28 词；不重建池、不写源文件；非 thesaurus 类型不回退；首次查询可缓存 | `live_explore`/API 测试；本机 せつない 首次约 3.7s，重复命中 LRU |
| UI | 空态书架 + 搜索行「今日词单」按钮（替代剪贴板）唯一可见入口；标题只「今日词单」；输入/查询收起；命令面板重开；2×5；卡片只显示词/书写读音，不显示来源类型/收录度；卡片查词 | CDP：按钮开关、卡片点击、历史/结果、无 chip、无剪贴板按钮；标题文本；卡片无来源/收录度元素 |
| 卡片读音 | UniDic 书写假名（非 pron）：`急造の`→`きゅうぞう[0]の`、`後天性`→`こうてんせい`；音调数字+红核；0 不红；其余读音正常文字色不标蓝；无 UniDic 不显示读音 | `pitch.test.js::writingParts*`；CDP `.recommend-card-reading` 颜色 / `.pitch-hit` computed color |
| 悬停 Peek | 词单/探索卡片悬停停顿约 420ms 显示大意 Peek（纯文本、可切换词典/详细查询、不写历史），移开隐藏；触屏/粗指针不触发；无原生 `title`；直接点击仍查词。词带 chip/连接词保持无 title | CDP：card.title=""，悬停 420ms 后 `#recommend-peek` 可见，mouseleave 后隐藏；直接点击进入查询；`sel-token` title 为空 |
| 换一批 / 重建 | rotation 持久化；stale 显示重建；不重建索引 | CDP：rotation 0→1 文案与词表变化；单测 stale 签名 |
| Anki | 今日 10 词复用 `/api/export/anki`，每卡来源 dict/key（优先学习型词典） | 实测 10 notes、CSV 6488 bytes |
| 390px | 文档无横向溢出；两列卡片；长读音换行；展开控制台/高级设置/类语探索也不溢出 | CDP 390×844：scrollWidth=clientWidth；grid 2 列；`#group-select` max-width；explore 两列 |
| 边界 | 不扫正文/不建全量图/不联网/不做 SRS；源文件不动；派生数据只在 data/ | 代码检查 + 构建测试 |
| 回归 | 今日词单不改变单查/连续查词/词带/Peek/轨迹 | Node 121 passed；Python 187 passed, 1 skipped |

## 2026-12-03 Edge 划词扩展验收

> 自动化（Node 26 项、API 契约 5 项）已通过；Edge 实机手测按 `edge-plugin/docs/development.md` 第 5 节执行并在此记录结果。

| 指标 | 目标 | 验证 |
|---|---|---|
| 清单与权限 | MV3；版本与 package.json 一致；仅 `storage` + 本机 host；无 `tabs`/`scripting`/WAR | `cd edge-plugin && npm test`（manifest.test.js） |
| vendor 同步 | `web/lib/pitch.js`、`searchstate.js` 与扩展副本逐字一致；生成 CSS 无漂移 | `npm test`（vendor.test.js）；`node scripts/sync-vendor.mjs --check` |
| 网络路径 | pitch/peek 均由 Service Worker 发出；`Sec-Fetch-Site: none`、200、无 preflight；内容脚本不直连 | DevTools Network + `tests/test_api.py` 契约测试 |
| 重 GET 守卫 | cross-site 的 `/api/pitch`、`/api/lookup` → 403；cross-site 的 `/api/peek` → 200 | `tests/test_api.py` 5 项 |
| 浮层还原 | 气泡前 12 字截断但查全量；默认变形（`食べさせられた[5]`）、词带顶部「原形 / 变形」切换并持久化；标点 `.sel-punct` 不可点击、连续合并；50 音调单位上限；词带全量/助词弱化/派生核连接词标红/活 badge；Peek 切换词典 | `edge-plugin/dev/fixture.html`、`csp.html`、`iframe-child.html` 手测 + CDP 实测 |
| 交互 | Esc 分层；滚动/外部点击/新选区关闭；快速选区只显示最后一次结果；输入框/可编辑区不触发 | `dev/editable.html` + 手测 |
| 查词页 | 默认复用同一标签页；关闭后新建；关闭复用后每次新开；`?q=&trim=1` 自动查询；应用页无扩展浮层 | 手测 + Web 深链 |
| 降级 | 停服务：胶囊隐藏、Peek 错误卡、popup 离线、查词离线页；无 UniDic：仅气泡；403：设置页可诊断 | 手测 + 设置页「测试连接」 |

### 2026-12-03 记录

- 自动化：`python -m pytest` 192 passed / 1 skipped；`edge-plugin/npm test` 26 passed；既有 `web/lib/*.test.js` 114 passed。
- 无头 Edge 158 加载已解压扩展（fixture 经 `http://127.0.0.1:8899` 提供）：
  - 选区「感動させる」显示音调胶囊 `かんどう[0]　する[0]` 与气泡「查 「感動させる」」，气泡前 12 字截断逻辑与站内一致；
  - 点击胶囊展开词带（感動/さ/せる，内容词带 `活` 标记），点击内容词打开 Peek，词典下拉与纯文本首义正常；
  - 服务端日志确认 `/api/pitch`、`/api/peek` 均 200；扩展请求未触发 403；
  - 点击气泡创建 `http://127.0.0.1:8765/?q=…&trim=1` 标签页；第二次查词更新同一标签页 URL（复用成功）；
  - 应用页 `query=取り扱う`、18 条结果、17 部词典；页面存在站内 `#sel-pop`，但无扩展 `touitsu-sel-root`（自禁用生效）；
  - 设置页「测试连接」返回「连接成功；模式 off；3 ms；UniDic 音调可用」。
  - `dev/csp.html`（`style-src 'self'`）：选区「選んだ文章」触发浮层；构造样式表生效（`.sel-bubble` 背景 rgb(47,111,237)，胶囊白底黑字）。
- 未覆盖：真实第三方站点（TLS 线上页面）、跨域 iframe 裁剪、无 UniDic/无服务降级、`reuseLookupTab=false` 分支；发布前按 `edge-plugin/docs/development.md` 第 5 节补齐。

### 2026-12-09 补充记录（浮层对齐）

- 自动化：`edge-plugin/npm test` 27 passed；`node scripts/sync-vendor.mjs --check` 通过；主项目 Python 194 passed / 1 skipped，`web/lib/*.test.js` 131 passed。
- 无头 Edge 158 加 `--disable-features=DisableLoadExtensionCommandLineSwitch` 加载未打包扩展，fixture 经 `http://127.0.0.1:8800` 提供：
  - 选区「食べさせられた」→ 默认胶囊 `たべさせられた[5]`，词带展开，顶部「音调」右侧「原形 / 变形」，当前变形；
  - 切原形 → `たべる[2]`，保持展开；切回变形 → `[5]`；切原形后刷新页面，重新选区仍为 `たべる[2]`（持久化）；
  - 选区「猫が、好き。「そう」と思った。」→ 词带标点 `、`、`。「`、`」`、`。`，不可点击；胶囊 `ねこが[1]　すき[2]　そうと[1]　おもった[2]`（助词并入前一个单位）；
  - 计算样式：切换组背景 `rgb(238, 240, 243)`，活动按钮 22px/12px、白底、`rgb(23, 27, 32)`，标点 `rgb(102, 102, 102)`；与站内 token 一致。

### 2026-12-10 新人模拟修复记录

- 自动化：主项目 `python -m pytest` 206 passed / 1 skipped；`web/lib/*.test.js` 135 passed；`edge-plugin/npm test` 28 passed。
- 关键回归：活用候选按词典覆盖度排序（食べた/食べます/食べなかった/食べさせられなかった 首候选=食べる）；Anki 导出解析 `@@@LINK` 并导出全部音频；同资源任务排队而非 409；正文索引进度按整体重算；UniDic `auto` 不再被误报为回退；配对 cookie 增加绝对 `Expires`；探索单字查询触发实时类语回退。
- 规模：结果首屏默认渲染 40 条（按整词群截断），「加载更多」按页扩展；侧边索引点击可自动扩展窗口。
- 移动：390 px 高级标签改为整行换行 + 44 px 触控目标；iframe 选区桥接增加 `selectionchange`/`touchend`。

### 2026-12-11 Android 移植回归记录

- 自动化：`flutter analyze` 无问题；`flutter test --concurrency=1` 85 passed / 1 skipped（MeCab 宿主 native 跳过）；新增维护队列顺序/异常释放、桥接脚本静态检查、2500+ key 读音流式写入、双词典收录度累加、自定义标签显示、开关关闭态对比度测试。
- 无头 Edge / Android Chrome（触控模拟）：按住 100ms 后自绘选区立即出现并锁定页面；跨行拖到第二段首字后，松手上报的文本同时包含起点「猫」与终点「辞」，原生 `getSelection` 为空；双指触控不产生选区；快速滑动不产生选区；`__touitsuClearSelection` 清除覆盖层和锁定类。Android Chrome 单独加载桥接脚本正常，排除了 JS 逻辑问题。
- 真机失效根因（代码确认）：`WebViewWidget` 位于 `ListView` 内且未提供 `gestureRecognizers` 时，Flutter PlatformView 会把指针序列缓存到 gesture arena 决出胜者；静止长按要等 `touchend` 才 sweep，WebView 直到松手才收到 `touchstart`，桥接的 100ms 定时器没有机会运行。修复：给 `WebViewWidget` 增加 100ms `LongPressGestureRecognizer` 与 `TapGestureRecognizer`，长按 accept 后由 Flutter 调用 `__touitsuBeginAt` 启动选区（不依赖 touchstart 重放），host 模式关闭 JS 二次等待；普通快速滑动仍由外层列表滚动。
- 代码级修复：键索引/正文/读音/收录度/今日词单串行维护；正文构建改为从 key 索引流式读取 span，不再二次加载整本 key 段；读音索引用临时库原子替换；收录度改为 SQLite 流式聚合；`auto` 查询时高级控制台可展开；标签切换按卡片 key 重建并 reload WebView；侧边索引在 `ScrollMetricsNotification` 期间持续对齐目标。三端图标统一由 `IconDesign.jpg` 生成（Web/Windows、Edge、Android adaptive/legacy）。
- 未验收：真机 Flutter PlatformView 的 accept 后事件转发、120ms 按住松手是否被误判为选区、链接点击、滚动、多指/IME/音频，以及 APK 构建（本轮 `flutter build apk --debug` 因 sqlite3 native asset 下载失败被阻断）。

### 2026-12-11 Peek 原形查询与意志形回归

- 自动化：`flutter analyze` 无问题；`flutter test --concurrency=1` 88 passed / 1 skipped；`node --test web/lib/*.test.js` 138 passed；`edge-plugin npm test` 28 passed；`tests/test_pitch.py` + `tests/test_pitch_rule_audit.py` 9 passed。
- Task 1：segment 新增 `lookup`，变形假名词按 `kanaBase` 取原形读音（たべ→たべる、いっ→いう、し→する、こ→くる）；Peek 先查 lookup，未命中回退 surface。web/Edge/Flutter 同步。
- Task 2：确认意志形 `N−1` 已正确（なしとげよう[5]、書こう[2]、食べよう[3]、しよう[2]、働こう[4]、浴びよう[3]），补 web/Flutter 回归测试；未改算法。
- Task 3：新增 [pitch-inflection-rule-candidates.md](pitch-inflection-rule-candidates.md) 候选规则审查表（含 rule 41/83/89 本地来源、UniDic 证据、外部佐证）；**未审核前未写入新规则**。新增只读审计脚本 `scripts/pitch_rule_audit.py` 与 2 个解析测试；本地输出在 ignored `data/pitch-audit/`。

### 2026-12-11 命令形音调规则（审核后落地）

- 审核结论：`IMP-01` / `IMP-02` / `VOL-01` approved；`CNT-01` / `KUR-01` / `ADJ-01` / `AUX-01` / `ATYPE-01` deferred；`CMP-01` / `UNK-01` omitted（`UNK-01` 并入 `VOL-01`）。
- 规则：平板（`A=0`）规则命令形取末拍 `N`。`泣け[2]`、`働け[4]`、`置け[2]`、`笑え[3]`、`浴びろ[3]`、`並べろ[4]`、`寝ろ[2]`、`しろ[2]`、`せよ[1]`。
- UniDic 潜在形歧义：单独的 泣け/働け/笑え 常被标成下一段潜在动词的连用形（lemma 泣く/働く/笑う，`kanaBase` ナケル…）。引擎分开“形式识别”和“规则套用”：只有单词音调单位且 `surface` 末拍=lemma 末拍 e 段、`kanaBase` 拍数=`surface`+1、lemma 非 kana+る一段 才标为 `potential-or-imperative`；`aType=0` 套 rule 41，`aType>0` 保留连用推导。泣け[2]、働け[4]、笑え[3]、買え[2]。
- 上下文优先：`泣けない`（泣け 未然形 + ない）→ なけない[0]，`泣けて`（泣け 連用形 + て）→ なけて[0]，`働けて` → はたらけて[0]；同一单位内的后续助词/助动词使引擎走否定/て规则，不套 IMP-01。真一段 浴び[0]、食べ[1]、いれ[0] 不提升。
- 仅规则形生效：五段词干末拍转 e 段、一段 `…る→…ろ`、`する` 的 `しろ/せよ`。`来い[1]`（有核）、`くれ[0]`、`ください[0]`、`なさい[0]`、`いらっしゃい[0]`、融合形 `泣けよ[0]` 均保持原值；`aType` 缺失时不猜。
- 有核命令形保持 `A`：`読め[1]`、`見ろ[1]`、`起きろ[2]`、`来い[1]`、`泳げ[2]`、`喜べ[3]`。
- 意志形 + 助词修正：意志形词头后接 `と`/`か`/`が`/`とも` 时，核仍取意志形本身 `N−1`，不随助词右移、也不用词典形 `aType`：なしとげようと[5]（修复前 [4]）、書こうと[2]、置こうと[2]、食べようと[3]、しようと[2]、働こうと[4]、浴びようと[3]、たすけましょうか[5]、食べさせようと[5]。
- 本地来源：新明解 rule 41 表1（ナケ＼[2]、ハタラケ＼[4]、アビロ＼[3]、シロ＼[2]、セ＼ヨ[1]）。
- 自动化：`flutter analyze` 无问题；`flutter test --concurrency=1` 95 passed / 1 skipped；`node --test web/lib/*.test.js` 145 passed；`edge-plugin npm test` 28 passed；`tests/test_pitch.py` + `tests/test_pitch_rule_audit.py` 9 passed。

### 2026-11-27 补充基线

```
prefix あ (31 dicts, limit 20/dict): 0.34–0.39s warm; first cold 11.45s (OS/file cache + HTML assembly)
suffix ねこ (31 dicts, limit 20/dict): 0.24–0.32s warm
smart exact 猫: ~0.11s warm
prefix/suffix index only (1.09M keys): 0.1–7ms after range/reverse index; plans verified SEARCH
390×844: docW=clientW=390; tabs visible; advanced display:none by default
```

## 2026-12-09 活用形音调与标点验收

| 指标 | 目标 | 验证 |
|---|---|---|
| 规则表 | 助ける/働く 全表一致；書く/話す/食べる/起きる/浴びる/する/来る/行く 抽查一致 | `web/lib/pitch.test.js`；规则文档 [pitch-accent-inflection.md](pitch-accent-inflection.md) |
| 助动词链 | 食べさせられた[5]、食べさせられる[6]、食べさせられない[6]、食べさせられなかった[6]、食べさせられます[7]、食べさせました[5]、働かされた[0]、書かされた[3]；`食べている` → `たべて[1]　いる[0]`；`食べていなかった` → `たべて[1]　いなかった[2]` | `pitch.test.js::inflected capsule walks ...`；CDP 实测 |
| ない形 / 连母音 | ならない[2]、帰らない[3]、出ない[1]、見ない[1]、来ない[1]；対して[1]、対し[1]、対したら[1]、愛して[1]、関して[1]、属して[2]、帰って[1] | `pitch.test.js::negative forms and 連母音 ...`；实际 UniDic token 复核 |
| 助词断句 / 重复 | `ようにならない` → `ように[1]　ならない[2]`；`なっている` → `なって[1]　いる[0]`；`ようになっている` → `ように[1]　なって[1]　いる[0]`；`猫を猫を` → `ねこを[1]　ねこを[1]`；`これはペンです` → `これは[0]　ぺんです[1]` | `pitch.test.js::pitch units split ...`；实际 UniDic token 复核 |
| 0 调 / 不确定 | 已知 0 调单位在胶囊与词带头 chip 都照常显示 `[0]`（`がっこうに[0]`、`いる[0]`、`これ[0]`）；只有 `aType` 缺失/无法解析时才不标数字（`なぞ`） | `pitch.test.js::known heiban units ...`；CDP 实测 chip 文本 |
| 默认模式 | 未设置时 `pitchMode=inflected`；旧 localStorage 无该键也按变形；`lemma` 可持久化 | `searchstate.test.js`；CDP localStorage |
| 词带切换 | 展开词带顶部「原形 / 变形」分段；切换后胶囊即时变化且保持展开；原形模式 `たべる[2]`，变形模式 `たべさせられた[5]`；刷新后保留 | CDP 点击/刷新 |
| 标点 | `/api/pitch` 保留 `補助記号`，`punct=true`、无 kana/pron；词带渲染 `.sel-punct`、不可点击、无音调；连续标点合并（`。「`）；胶囊只含内容词 | `test_pitch.py` 标点 2 项；CDP 选区「猫が、好き。「そう」と思った。」→ `、。「」。` |
| 布局 | 390×844 胶囊/词带不横向溢出；切换控件不挤压词带；红核仍为 rgb(198,40,40) | CDP 390×844：scrollWidth=clientWidth=390；bubble rect 在视口内 |
| Edge 同步 | `web/lib/pitch.js`、`searchstate.js` 与 `edge-plugin/vendor/` 逐字一致；扩展测试通过 | `edge-plugin`: `npm test` / `node scripts/sync-vendor.mjs --check` |

## 制作管线验收（M4 首版）

| 指标 | 目标 | 验证 |
|---|---|---|
| JSONL → MDX | 可被 `lookup_exact` 回读；正文/别名正确 | `tests/test_build.py::test_build_jsonl_roundtrip_and_alias` |
| kaikki 字段 | `senses/glosses`、`sounds.ipa`、`forms` 生成可读 HTML | `test_parse_jsonl_kaikki_like` |
| CSV/TSV | 可指定 key/HTML 列；无 HTML 列时渲染其余列 | `test_build_csv_with_configured_columns` |
| HTML | 单文件回退取标题；目录/`[data-key]` 多词条 | `test_build_html_fragment_contract` |
| 合并/别名 | 重复 key 按策略合并；真实词头优先于别名；别名冲突报错 | `test_merge_and_alias_collision_rules` |
| 校验 | 条目数、空词条、`entry://` 死链；输出存在时拒绝覆盖 | `test_pack_refuses_to_overwrite_and_verify_dead_links` |
| 源只读 | 构建前后源 SHA-256 一致；输出不得等于源 | `source_unchanged` + `test_build_output_must_differ_from_source` |
| 原子 op | 5 个 op 注册且有 schema | `test_build_ops_registered`、`test_ops_schema` |

已知未验收：REST/UI、MDD/CSS 资源打包、kaikki 全字段映射、与修复对象模型完全统一。

## MCP 工具层验收（M5 首版）

| 指标 | 目标 | 验证 |
|---|---|---|
| 协议握手 | initialize / tools/list / ping 可被 stdio 客户端调用 | `tests/test_mcp.py::test_initialize_and_tools_list`、`test_run_stdio_newline_protocol` |
| op 发现 | `list_ops` 返回全部 OPS、read/write 分类与 input schema | `test_list_ops_payload_includes_read_only_classification` |
| schema | 必填缺失、未知参数、类型错误被拒绝 | `test_call_op_read_only_with_schema_validation` |
| 写闸门 | 写 op 无 `confirm=true` 不执行 | `test_write_op_requires_confirmation`、`test_tools_call_returns_json_text` |
| 批量清单 | 按标签/前缀返回 key、首义项、source_anchor | `tests/test_agent.py` |
| 不绕过 op | `call_op` 只调用 `OPS[name].fn` | 代码检查 + 上述测试 |

未验收：MCP resources/prompts、HTTP/SSE/OAuth、远程配对、job 进度通知。

## 正文 FTS 与 Anki 导出验收

| 指标 | 目标 | 验证 |
|---|---|---|
| 正文索引缺失 | 不阻塞查询；API 返回 `missing_index` | `test_content_api.py::test_content_status_and_search_requires_index` |
| 懒建索引 | job 建立后可搜；3+ 字 trigram 命中 | `test_content_job_then_search` |
| 短查询 | 1–2 字走有界回退并标记 `short_query` | `test_content.py`、`test_content_api.py` |
| 源变化 | mtime 变化后索引 stale，不返回旧正文 | `test_content_index_lifecycle` |
| 索引清理 | 删除词典 cleanup 同时删除 `.content.db` | `catalog.delete_dictionaries` |
| Anki CSV | 字段/释义/标签/读音；无音频下载 CSV | `test_export.py`、`test_anki_export_api_csv_and_zip` |
| Anki 音频 | ZIP 含 `anki.csv`、`media/`、`README.txt`；`[sound:]` | `test_anki_zip_includes_audio` |
| 读音无 UniDic | 只读已建 readings；不临时启动 UniDic | `test_export_reading_uses_built_reading_table` |

## 语料词频验收

| 指标 | 目标 | 验证 |
|---|---|---|
| 导入/去重/排名 | TSV/CSV/JSONL 归一化；重复词 count 相加、rank 取最小 | `test_import_corpus_and_reference` |
| 参考字段 | `corpus_count/corpus_rank/source` 与收录度回退并存 | `test_frequency.py` |
| 重建保留 | 重建收录度不覆盖 corpus 表 | `test_rebuild_frequency_preserves_corpus` |
| 排序 | `rank_by_corpus` 稳定排序，缺失词保持原顺序 | `test_frequency.py` |
| API job | 导入 job 完成；`/api/corpus/status` 可读 | `test_api.py::test_corpus_import_job_and_status` |
| UI | 参考条显示排名/次数；无语料回退收录度 | `frequency.test.js` + 浏览器 smoke |

## MDX 修复/清洗验收

- 修复手册与命令：[mdx/repair-playbook.md](mdx/repair-playbook.md)；验证命令：[mdx/verification.md](mdx/verification.md)。
- `R-01…R-14` 每类至少一条可复制命令；版本/加密/LZO/链环/截断必须失败或 unsupported，不能写成自动修复。
- 配置驱动泛化：`cleaning-config-schema.md` 目标契约 + 第三本只改配置的验收清单；`clean` runner 未实现前记录为“未验收”。
- 真实资产回归：`MDX_REAL_ASSETS=1`（兼容 `TOUITSU_REAL_ASSETS=1`）+ `TOUITSU_DATA_DIR=data`；快照刷新用 `scripts/refresh_test_words.py`，默认不扫描本机 MDX。
