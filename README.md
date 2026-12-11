# Touitsu 統一辞書

Windows 本地优先的日语阅读与词汇工作台：用自己的 MDX/MDD 词典查词、并置对比、听音调、划词、导出 Anki；词典库管理、诊断/修复与 Agent 接口是支撑能力。Web/Edge 与 Android Flutter 客户端提供同一套本地词典阅读能力，源文件只读。

> 设计文档见 [docs/](docs/README.md)。本 README 面向运行、导入与故障排查。
> Android 平板客户端见 [flutter-app/README.md](flutter-app/README.md)（独立构建，复用 `data/` 中的词典/索引约定）。

## 30 秒启动（Windows，已配置）

这里的 30 秒只覆盖**已经完成首次配置**的日常启动；首次配置（安装依赖、导入词典、建立索引，以及可选的 UniDic）通常需要约 10–20 分钟。

1. 安装 Python 3.11+（安装时勾选“Add Python to PATH”）。
2. 双击仓库根目录的 **`start.bat`**。
3. 浏览器打开 `http://127.0.0.1:8765`，按首次向导添加词典。

`start.bat` 只安装基础依赖并启动服务，**不会**在冷启动时编译 fugashi/下载 UniDic；UniDic 读音与音调是推荐增强，缺少时基础查词不受影响。

手动启动：

```powershell
py -3.11 -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e .
python -m touitsu serve --open
```

也可以使用 `touitsu serve --open` 或 `uvicorn touitsu.api.asgi:app --host 127.0.0.1 --port 8765`。

## Edge 划词扩展（可选）

`edge-plugin/` 是 Microsoft Edge（Chromium MV3）扩展，把站内的「查词按钮 + 音调胶囊 + 可展开词带 + 词条 Peek」带到任意网页；实际查词通过 `/?q=词&trim=1` 深链在专用标签页打开本应用。

1. 先启动本地服务（`start.bat` 或 `python -m touitsu serve`）。
2. 打开 `edge://extensions/` → 开启「开发人员模式」→「加载解压缩的扩展」→ 选择 `edge-plugin/`。
3. 在任意日文网页选中文本即可。插件设置可控制划词开关、音调胶囊、是否复用同一个查词标签页与服务端口。

扩展不内置词典/UniDic，必须配合本地服务；权限只覆盖 `127.0.0.1`/`localhost`，选区不会上传。安装、设计、测试与限制详见 [edge-plugin/README.md](edge-plugin/README.md)。

## 图标资源

`IconDesign.jpg` 是三端共用图标源：Windows/Web 使用 `web/favicon.ico`、`web/icons/` 与 `web/site.webmanifest`；Edge 扩展使用 `edge-plugin/icons/`；Android 使用 `flutter-app/assets/icon/` 与 `flutter_launcher_icons` 生成的 mipmap。修改源图后运行：

```bash
python scripts/generate_icons.py
cd flutter-app && dart run flutter_launcher_icons
```

## 首次使用

### 1. 添加词典

- 顶部「词典库」→「添加词典」→「选择文件夹…」。
- 选择包含 `.mdx` 的文件夹（可含子文件夹）；服务端只读扫描。
- 预览会显示名称、标签、**分组（词典源根目录名，如 mdicts / mdict2）**、冲突。
- 勾选后导入；「加入词典源」默认不勾选，勾选后会把**整根目录**（包括未勾选的词典）注册为源，下次启动自动扫描。
- 导入后可后台建立索引；首次查询也会自动补建。

### 2. 词典库

- 默认卡片只显示启用开关；点「多选」进入批量模式，出现「启用所选 / 禁用所选 / 删除所选 / 全选 / 取消」。
- 点卡片名称打开详情：可读标签 chip（可新建自定义标签）、**分组名**、来源、索引/读音状态、兼容性检查。
- **移除**只从当前词典库归档，不删除磁盘上的 `.mdx/.mdd/.css`；标签/分组/启用/优先级可在设置中恢复。启动重扫不会把已移除词典自动加回来。
- 标签决定词典库层板与查词筛选；查词页「词典范围」下拉把**分组（多部词典）**与**单词典**分成两个 optgroup，分组默认取词典源根目录名（如 mdicts / mdict2），不再按每本词典自己的文件夹名制造单词典分组。

### 3. 修复词典

- 选择词典 →「诊断」：按词条显示阶段和 `已扫描 x / y 词条`，可取消、失败可重试。
- 勾选修复算子 →「修复并打包」：生成新 mdx 到 `data/repair/`（带时间戳，源文件只读不改），并自动校验、显示 warnings。
- 大词典会先做词条数预检；超过上限需要显式确认。

### 4. UniDic（推荐增强，可选安装）

读音索引和音调需要：

1. 在 `.venv` 中执行 `pip install fugashi`；
2. 从 [官方 UniDic 页面](https://clrd.ninjal.ac.jp/unidic/) 获取编译版 UniDic；
3. 打开「设置」→「UniDic」→「选择 UniDic 文件夹…」（需含 `sys.dic`/`dicrc`）；
4. 点「构建全部读音」，在设置内查看进度。

**fugashi 本身就是 MeCab 的 Python 绑定**；查询热路径不会启动 `mecab` 命令行。设置里显示实际词典路径、当前后端与版本；也可选 `mecab-python3`（可选依赖）作为诊断/兼容后端；若显式选择的绑定不可用，读音/音调会回退到另一个可用绑定。缺少 fugashi/UniDic 时只提示“可选增强不可用”，不阻塞基础查词。

### 5. 制作词典（CLI，M4 首版）

```bash
touitsu build words.jsonl -o data/build/words.mdx --title "My Words"
touitsu build words.csv -o data/build/words.mdx --key-column head --html-column body
touitsu build entries/ -o data/build/entries.mdx --format auto
```

支持 JSONL/JSON、CSV/TSV、HTML；别名写成 `@@@LINK`，重复 key 默认合并，输出已存在默认拒绝，构建后自动重开校验条目数与 `entry://` 死链。源文件只读，源 SHA-256 前后比对。当前不打包 MDD/CSS，也没有 API/UI 入口；详见 [docs/build-pipeline.md](docs/build-pipeline.md)。

### 6. MCP（AI Agent）

```bash
touitsu mcp --data-dir data
```

stdio MCP server，暴露 `list_ops` / `call_op`；只读 op 直接执行，写 op 必须显式 `confirm=true`。配套 `list_entries` 支持按词典标签、分组、单词典、词头前缀批量列出词条、首义项与 `source_anchor`，供 Agent 生成清单。详见 [docs/mcp.md](docs/mcp.md)。

### 7. 语料词频（可选）

```bash
touitsu corpus-import corpus.tsv --freq-db data/frequency.db --source my-corpus
```

支持 TSV/CSV/JSONL 的 `word/count/rank`。导入后候选参考条优先显示语料排名与次数；设置中可开启「按语料词频排序」。重建收录度索引会保留语料表，缺失词回退收录度。仓库不附带语料。详见 [docs/frequency.md](docs/frequency.md)。

## 数据与只读约束

- 源词典目录只读；Touitsu 只写自己的 `data/`。
- `data/` 已 gitignore，包含：
  - `catalog.db`：词典注册、标签/分组/启用/优先级、归档与 tombstone；
  - `index/*.keys.db`：每部词典的 SQLite 键索引（+ 可选读音表）；
  - `readings_cache.db`、`frequency.db`：跨词典读音缓存、收录度与可导入语料词频；
  - `config.json`、`tag_display.json`、`pairing.json`、`repair/`、`backups/`。
- **注意**：`catalog.db` 的用户编辑、标签覆盖、config、pairing、归档与修复输出并非全部能由源词典重建；请备份 `data/`。
- 存储迁移：设置 → 数据维护 →「存储迁移检查 / 执行迁移（自动备份）/ 回滚最近迁移」。索引改名与 catalog schema 迁移会先备份 `data/backups/<timestamp>/`，失败保留旧索引。

## 搜索行为

- 「智能」= 词头精确 + 规范化（大小写/片假名）+ 读音索引 + 活用还原；**不搜释义正文**。
- 「正文」= 独立的释义全文检索；首次使用在提示条点击「建立正文索引」，走后台 job，不阻塞普通查词。索引按词典保存在 `data/index/<id>.content.db`，3 字以上使用 FTS5 trigram，1–2 字使用回退扫描。
- 候选分区：精确 / 读音 / 活用还原 / 前方匹配；支持 ↑↓、Enter、Esc。候选可见且**属于当前输入**时 Enter 选中首候选；输入已变化但新候选未返回时，Enter 搜索当前文本，不会回到上一个词的候选。
- 标签选择：**单选 / 多选**。单选点击一个标签即替换其他；多选点击开关。标签过滤始终是**并集**：单词在任一所选标签的词典中出现就会显示，不要求同时在多部词典出现。
- 无结果查询不写入历史/最近查询，也不推进查询轨迹；清空标签/换模式后的重跑同样不写。
- 从词条里划词查词时，先查完整文本；失败则按 UniDic 短单位递归去掉末尾 token，再查。成功后输入框显示缩减后的词并只记这一条历史；全部失败才弹出失败气泡。选词/候选后保持当前滚动位置，不自动回到页面顶部。
- 设置 → 搜索可开启「选中文字显示日语读音」（默认关闭）：选中文字后，在「查…」气泡上方显示白底黑字胶囊。默认按**变形**显示表层读音与推导音调（`助けて` → `たすけて[2]`、`食べさせられた` → `たべさせられた[5]`、`働かされた` → `はたらかされた[0]`）；展开词带顶部可在「原形 / 变形」间切换并持久化，原形模式仍显示 UniDic 的 `kanaBase + aType`（如 `たべる[2]`、`そうちょう[0]`）。音调单位在助词后断句（`ようにならない` → `ように[1]　ならない[2]`、`なっている` → `なって[1]　いる[0]`）：内容词 + 后续助词/助动词为一个单位，非自立动词另起单位，代名詞也参与；重复单位/音调分别显示；已知 0 调单位在胶囊与词带头 chip 显示 `[0]`，只有音调不确定时不标。各单位以全角空格分隔；音调核假名标红（`0` 不标红，多值取第一个）；长内容自动换行。选中文字**不设触发字数上限**；小胶囊最多显示前 50 个音调单位，超出以 `…` 提示；展开词带显示全部分词与音调。规则与例外见 [docs/pitch-accent-inflection.md](docs/pitch-accent-inflection.md)。需要可用的 UniDic/fugashi，缺少时只显示「查…」气泡。
- 点击音调胶囊（含边缘留白）展开「词带」：内容词可点，chip 读音中的音调核假名同样标红；助词/助动词以弱化连接词显示；标点作为不可点击的 `.sel-punct` 连接词显示（连续标点合并），因此可以直接在词带里读带标点的句子；活用形带“活”标记。词带顶部有「原形 / 变形」切换，默认变形；派生核落在助动词上时（如 ません 的 せ、られる 的 れ）也在连接词内标红。单击内容词就地 Peek（词头/读音/音调/首义/词典），Peek 不写历史，点「打开完整词条」才进入结果页。Peek 内可滚动（不会因内部滚动关闭），并可用卡内下拉切换词典；默认优先日中/双解，其次国语，再语法/类语/音调。面包屑当前词的 `▾` 打开本次会话的查词轨迹树（分支保留、刷新清空、不持久化）。
- 底部左下/右下是查询历史的上一条/下一条（顶部箭头已移除）；键盘 `←/→` 在非输入框状态切换，`Alt+←/→` 保留。
- 连续查词：搜索框输入 `猫 犬 鳥`（半角/全角空格、制表、换行分隔；`"New York"` 引号保留含空格短语），整串无结果时**自动**转为连续查词，不需要确认。整串本身命中（如真实含空格词条 `New York`）时仍按普通查询处理。批次从第一个词开始显示，整批词进入本次历史并成为轨迹树的「连续查词 · N 个」并列组；底部 ←/→ 依次查看，切换时才查询该词，不预加载。某个词无结果时停在该词，可按 → 继续；无结果词仍保留在历史/轨迹。`Ctrl+Enter`/`⌘+Enter` 可强制连续查词（即使整串有结果）；正文模式与自动查询不触发；最多 10 个词，超过时提示分批。
- 今日词单：启动默认收起搜索控制台，空态显示只带标题的「今日词单」书架（熟悉 / 新词群两行 × 5 词）；全部来自**用户启用词典与已建索引**（类语 `entry://` 关系、词头前后缀词族、收录度），种子会在类语/国语/日中/双解/语源等词典类型间轮换，并用 UniDic POS 过滤功能词与专名；不预置词表、不硬编码主题。卡片只显示词与 UniDic 的**书写假名**（`kana`/`kanaBase`，不是发音），按胶囊方式显示音调数字，并把音调核假名标红（0 不标），其余读音保持正常文字色（浅色主题为黑）；不显示来源类型/收录度。悬停停顿约 420ms 显示大意 Peek（可切换词典/详细查询），无原生标题提示；直接点击立即查词。搜索栏的「今日词单」按钮（替代剪贴板按钮）与命令面板（Ctrl+K）可随时重开；首次打开在后台构建 `data/recommend.db`（进度可查、可重建，不阻塞搜索）；同一天保持稳定，「换一批」轮换下一组。卡片也可把 10 词导出到现有 Anki CSV/ZIP 管线。源词典只读；没有类语/索引时降级提示，不伪造推荐。
- 类语探索：今日词单标题栏「类语探索」或命令面板（Ctrl+K）打开只读探索模式；按词群行展示池中每个种子的关系词（每行最多 28 个），每页 12 行，用上一页/下一页翻页，不受 10 词限制；支持来源类型/关键词筛选（关键词按词形/读音/活用匹配，精确优先；纯假名按词形/读音精确匹配、3 字以上允许前缀，汉字/混写保留子串；种子命中显示整行，相关词命中只显示匹配词）。池内没有结果时按需实时读取启用类语词典的单条 `entry://` 关系（复用出链交集/POS 过滤，只读、最多 28 词；例如 せつない→切ない、切なく→切ない），不重建池、不写源文件。卡片沿用书写读音/音调红核，不显示来源/收录度；悬停停顿显示大意 Peek，直接点击查词。探索作为「类语探索」节点进入面包屑历史：可用底部箭头或轨迹展开菜单恢复页码、筛选和滚动位置。不是原始类语全量词条浏览。
- 自动开始查询（默认关闭）：输入停顿 400ms 且长度 ≥2 才触发，自动查询不写历史；行内候选面板（默认关闭）位于搜索框与最近查询之间，有固定最大高度、内部滚动、可整体收起；两个开关都在设置 → 搜索中。
- 搜索相关控件组成 sticky 搜索控制台；页面下滑后收成紧凑态，结果卡片本身不 sticky；紧凑态禁止滚动锚定抢滚动。收缩会缩短文档，进入前先用上次测得的收缩高度差预判滚动余量，不够则不切换；必须切换测量时若浏览器已钳制 `scrollY`，在同一帧恢复原位置，保证边界处滚轮的每一步都不会被回退。短结果页/接近底部不进入紧凑态。结果唯一词 ≥2 且为并置视图时，右侧显示无底框单词索引（词右对齐、带 `-`，可收起/展开；列表和星图隐藏）；滚动阅读时按当前词条即时高亮。
- 每个词典卡片头部的「Anki」导出当前卡片的词条为 CSV；设置 → Anki 导出可开启音频 ZIP（`anki.csv` + `media/`）。只读已建读音索引，不临时启动 UniDic。
- 候选右侧默认「收录度」= 多少部已启用词典收录该词头（不是语料词频）；可导入 TSV/CSV/JSONL 语料词频，开启「按语料词频排序」后候选/结果按语料 rank 排序，缺失词回退收录度。异步更新，不改变行高。
- 并置视图默认行优先 masonry；同一词头簇可整体折叠，工具栏「全部收起/展开」。
- 词典脚本默认**严格禁止**（sandbox + CSP 剥离脚本/事件）；需要时在设置中显式切到兼容模式，或对单部词典覆盖。
- 前方/后方匹配使用索引区间查询；后方索引为 schema v3 反向键列，旧索引会回退并在后台升级。基准与改进记录见 [docs/ux-review-2026-11-27.md](docs/ux-review-2026-11-27.md)。

## LAN / 手机访问

- 设置 → 网络与连接：本机 / 局域网 / 关闭；修改后需重启。
- 局域网模式启动时终端打印主 token；手机打开 `http://<LAN-IP>:8765`，输入 token 配对。
- 配对成功后签发短期 HttpOnly 会话（12h），浏览器不保存主 token；服务重启后需重新配对。
- 远程写操作需要配对会话；**不支持公网暴露/HTTPS 高级 API**。LAN 读请求开放，敏感操作（scan/fs/config/jobs 写）需会话。

## 测试

先安装测试依赖（`httpx` 为 TestClient 所需）：

```bash
pip install -e .[dev]
```

```bash
python -m pytest
node --test web/lib/commands.test.js web/lib/graph.test.js web/lib/history.test.js \
  web/lib/library.test.js web/lib/measure.test.js web/lib/pitch.test.js \
  web/lib/searchstate.test.js web/lib/tags.test.js web/lib/frame.test.js \
  web/lib/masonry.test.js web/lib/frequency.test.js web/lib/resultindex.test.js \
  web/lib/compact.test.js web/lib/trail.test.js web/lib/batch.test.js \
  web/lib/resultpage.test.js
```

（Windows 下请显式列出测试文件；需要 Node 20+。没有 Node 时不影响运行，只是前端纯逻辑测试不可用。）

Edge 扩展测试（无 npm 依赖，生成文件随仓库提供）：

```bash
cd edge-plugin
npm test
```

测试词快照：`tests/data/test_words.json` 是脱敏的词头快照（只含词、脚本/长度/重复 key 分层与匿名来源桶，不含路径/词典名/释义），pytest 用它构造合成词典做回归。需要显式刷新时：

```bash
python scripts/refresh_test_words.py --catalog data/catalog.db
python scripts/refresh_test_words.py --check tests/data/test_words.json
```

真实 MDX 资产回归默认跳过；需要时：

```bash
MDX_REAL_ASSETS=1 TOUITSU_DATA_DIR=data python -m pytest tests/test_real_assets.py
```

## 故障排查

| 现象 | 处理 |
|---|---|
| `start.bat` 提示找不到 Python | 安装 Python 3.11+ 并勾选 PATH；或 `py -3.11` 可用 |
| 端口 8765 被占用 | 关闭占用进程，或 `python -m touitsu serve --port 8766 --open` |
| 扫描提示“目录不存在/未发现 .mdx” | 确认路径是本机路径、包含 `.mdx`；可在目录浏览器中逐级进入 |
| 词典没有样式 | 确认 CSS 与 mdx 同目录或位于 mdd；在词典详情运行兼容性检查；外部资源默认关闭，可在设置放行 https |
| 词典脚本不执行 | 这是默认严格模式；确认可信后在设置切兼容模式或单词典覆盖 |
| 读音/音调不可用 | `pip install fugashi`，设置中选择 UniDic 文件夹（含 sys.dic/dicrc） |
| 词典库移除后重启又出现 | 旧版本无 tombstone；升级后使用“已移除词典”恢复/允许重新发现，或检查 data 备份 |
| 更新后设置项/按钮没出现，或划词气泡消失 | 浏览器缓存了旧的 app.js；`Ctrl+F5` 强制刷新一次。新版静态资源带 `?v=`，服务器对非 API 响应返回 `Cache-Control: no-cache`，之后正常刷新会重新校验 |
| 选中读音胶囊不显示 | 设置 → 搜索开启“选中文字显示日语读音”；需要可用的 UniDic/fugashi；助词等无内容词不显示。选中查词本身仍可用 |
| 局域网手机打不开 | 检查防火墙、IP、`network.mode=lan`；应用不广播 mDNS，`.local` 仅建议名 |
| Edge 扩展选中后没有「查」按钮 | 确认扩展已启用、当前站点允许内容脚本（PDF 查看器/扩展商店不支持）、设置中划词开关为开，必要时刷新页面 |
| Edge 扩展只有按钮没有音调胶囊 | 本地服务未启动、UniDic 不可用，或 `/api/pitch` 被 403；在扩展设置「测试连接」查看具体原因 |
| Edge 扩展点击查词打开离线说明页 | 本地服务未启动或端口不对；启动后点「重试」，或在扩展设置修正服务地址 |
| Edge 扩展开启查词页但没有自动查询 | 本地 `web/` 版本过旧，缺少 `?q=` 深链；更新主项目后刷新 |

## 工程结构

```
Touitsu/
├── src/touitsu/
│   ├── core/            # 原子操作：mdxio/lookup/japanese/catalog/tags/config/repair/jobs/...
│   ├── api/             # FastAPI：server.py（factory）+ asgi.py（uvicorn 入口）
│   └── cli.py           # typer CLI
├── web/                 # 无构建前端（classic scripts + UMD 纯逻辑）
│   ├── tokens.css / style.css
│   ├── lib/*.js         # frame/masonry/frequency/tags/searchstate/...（node 可测）
│   └── app.js
├── edge-plugin/         # Edge MV3 划词扩展（无构建、独立版本 0.1.2）
├── tests/
├── data/                # 运行时产物（gitignore）
└── docs/
```

## 原子操作与维护

每个核心能力尽量以纯函数/`@atomic` op 暴露，并配 pytest；UI 只调用 API。维护原则、支持矩阵与验收指标：

- [docs/maintenance-principles.md](docs/maintenance-principles.md)
- [docs/build-pipeline.md](docs/build-pipeline.md)
- [docs/content-search.md](docs/content-search.md)
- [docs/anki-export.md](docs/anki-export.md)
- [docs/mcp.md](docs/mcp.md)
- [docs/frequency.md](docs/frequency.md)
- [docs/mdx-support.md](docs/mdx-support.md)
- [docs/setup.md](docs/setup.md)
- [docs/api.md](docs/api.md)
- [docs/acceptance.md](docs/acceptance.md)

## 已知边界

- **不承诺 100% MDX/HTML/CSS 还原**：加密 DRM、异常编码、缺失资源、脚本依赖型词典、浏览器差异仍有限制；以兼容性体检和明确报错为准。
- 正文检索需要先建立索引；1–2 字查询使用回退扫描，超大词典上可能较慢。Anki 导出不生成 `.apkg`，也不直接调用 AnkiConnect。
- 本仓库不附带词典或 UniDic，请自备并遵守各自许可。
- Edge 扩展同样不内置词典，必须依赖本地服务；iframe、PDF 查看器、canvas 与可编辑区等场景存在浮层限制，详见 [edge-plugin/README.md](edge-plugin/README.md)。
- 当前支持源码/editable 安装；不承诺 wheel 包含 `web/`。
- 不要用 `python -O` 启动（mdict-utils 的完整性校验依赖 assert）。
