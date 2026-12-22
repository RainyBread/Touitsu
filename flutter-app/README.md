# Touitsu 統一辞書 · Android 平板版

Touitsu 的离线 Android 平板移植（Flutter）。词典与 UniDic 不内置，由用户导入；无 Python 服务、无局域网共享。

## 已实现功能

- **词典导入**：选择文件夹后递归批量发现 `.mdx`（自动识别同目录 CSS、`<stem>.mdd`、`<stem>.<n>.mdd`）；支持冲突预览、标签/分组、优先级、禁用/启用、移除/恢复。
- **文件访问**：优先申请“所有文件访问权限”，原位只读扫描；拒绝时回退系统 SAF 文件夹选择，把词典/UniDic 复制到应用私有目录。
- **UniDic**：递归查找同时含 `sys.dic` 与 `dicrc` 的编译版目录；MeCab 0.996 以 native asset 形式内置；缺 UniDic 时查词仍可用，仅读音/音调降级。
- **查词**：精确/规范化（NFKC、片假名→平假名、casefold）、读音索引、活用还原（五段/一段/サ変/カ変/形容词/助动词，486 条规则）、前方/后方匹配、正文检索（FTS5 trigram + 短查询回退）。
- **候选**：精确 / 读音 / 活用还原 / 前方匹配分区，覆盖面 `N/M 部收录`。
- **结果**：并置（可调 1–3 列）与列表视图；每部词典一个 WebView 渲染原始 MDX HTML/CSS；支持 `entry://` 跳转、MDD 图片/音频/CSS；严格脚本清洗 + CSP；卡片折叠、复制、Anki 导出。长词条超过卡片高度时出现“展开完整词条”，展开后由外层列表滚动，避免 WebView 内层滚动手势被抢占。
- **选词**：在词条上按住约 100ms 即进入划词（不依赖系统长按/选择手柄），锁定页面滚动并实时显示选区；支持跨行、包含首尾端点字符，松手才出现“查…”气泡与音调胶囊/词带。快速滑动仍是滚动；多指触控会取消本次选择。音调支持原形/变形、红核、平板 `[0]`、助词/标点、点击内容词 Peek、打开完整词条、复制读音。
- **历史**：会话内历史/面包屑/前后箭头；连续查词（多词、引号短语、最多 10 词）；最近查询持久化。
- **今日词单 / 类语探索**：移植推荐池构建、2×5 每日词单、换一批、类语探索分页/类型/关键词筛选、实时类语回退。
- **读音/正文索引**：后台 isolate 构建，进度/取消；共享读音缓存。键索引、正文、读音、收录度和今日词单共用维护队列串行执行，避免安卓上多个大 MDX/SQLite 任务同时占用内存；期间仍可查词。
- **Anki**：卡片/今日词单导出 CSV，可选 MDD 音频 ZIP；通过系统“另存为”保存。
- **设置**：主题、自动查询、选中文字读音、脚本兼容模式、外部 https 资源、UniDic、数据维护、已移除词典。
- **界面与主题**：对齐 Web 的 Japanese Editorial 设计系统（和纸暖白/墨夜深色、绀青主色、朱红音调核），划词词带与 Peek 全部消费语义色；搜索筛选统一为单一「筛选 (N)」两态按钮；外接键盘支持 `Esc` 分层关闭与 `/` 聚焦搜索框。

已按需求砍掉：局域网配对/共享、Edge 扩展、词典修复、MCP、构建流水线、语料词频导入/排序、星图、系统级 PROCESS_TEXT。

## 环境与构建

- Flutter 3.38.9 / Dart 3.10.8
- Android SDK 36、NDK 28.2、CMake（native assets 使用 NDK 编译 MeCab 与 SQLite）
- JDK 17+

```bash
cd flutter-app
flutter pub get
flutter test
flutter build apk --debug
```

首次构建会下载 SQLite 预编译资产/编译 MeCab（需网络；`sqlite3` 亦支持源码编译）。若提示 Android license 未接受，先运行 `flutter doctor --android-licenses`。

图标源为仓库根目录 `IconDesign.jpg`。生成 Android 主图后，由 `flutter_launcher_icons` 产出 legacy/adaptive mipmap：

```bash
python ../scripts/generate_icons.py
dart run flutter_launcher_icons
```

Web/Windows favicon、PWA manifest 与 Edge 扩展图标也由同一脚本刷新。

> 仓库内已 vendor `packages/mecab_native/`：基于 pub `mecab` 0.1.0（BSD，含 MeCab 0.996 源码），将 build hook 限定为 Android，并静态链接 `libc++`、补链 `libm`，以兼容 Windows 宿主测试与 Android 运行。

## 导入词典

1. 打开「词典库」→「添加词典」。
2. 已授权“所有文件访问”：点「浏览…」选择文件夹（或直接输入路径）→「扫描」；会递归发现所有 `.mdx`。
3. 未授权：点「系统文件夹选择（复制导入）」在系统选择器中选目录；应用把整个目录复制到私有存储后再扫描。
4. 勾选目标词典，选择冲突策略（跳过/覆盖/并存），导入。导入后自动后台建键索引（进度显示在搜索页/设置）。

源词典只读；移除只影响词典库注册，不删除源文件。

## 导入 UniDic

1. 设置 → UniDic →「选择 UniDic 文件夹」；应用会递归查找含 `sys.dic` 与 `dicrc` 的文件夹（多个候选项会列出）。
2. 未授权所有文件访问时用「系统选择（复制）」：选择 UniDic 所在目录，应用复制到私有存储。
3. 初始化成功会显示 `MeCab 0.996 已就绪 · N 字段`；随后可在设置中点「构建全部读音」生成假名→汉字读音索引。

要求：**编译版 UniDic**（`sys.dic`/`dicrc` 等），UTF-8；支持 29/26/17 字段布局。不支持 DRM/密码词典与 LZO 压缩。

## 使用提示

- 搜索框支持单词、活用形、假名；`猫 犬 鳥`（空格/全角空格/换行分隔）整串无结果时自动连续查词。
- 候选点击直接查询；`Ctrl+Enter`（外接键盘）可强制连续查词。
- 在词条文字上按住约 100ms 后拖动（快速滑动仍是滚动）→ 实时显示自绘选区，松手立即出现“查…”与音调胶囊；设置 → 搜索的“选中文字显示日语读音”默认开启；点胶囊展开词带，点内容词 Peek。
- 音调单位按最新规则在内容词/助词边界切分；平板/尾高/中高/头高；平板显示 `[0]`；红核为音调下降前最后一拍。
- “正文”匹配模式需要先建立正文索引（设置 → 数据维护 →「建立正文索引」）。

## 工程结构

```
flutter-app/
├── lib/
│   ├── core/
│   │   ├── mdict/       # MDX/MDD 解析（v2 为主，含 Encrypted=2/RIPEMD128）
│   │   ├── index/       # 键/读音/正文/收录度索引与后台任务、推荐池任务
│   │   ├── catalog/     # 词典目录、标签推断、扫描/导入/恢复
│   │   ├── search/      # 查词/候选/Peek、活用还原、批量、裁剪、正文搜索
│   │   ├── unidic/      # MeCab FFI、特征字段映射、worker isolate
│   │   ├── pitch/       # 音调纯逻辑（移植 web/lib/pitch.js @ a96e00b）
│   │   ├── content/     # 清洗/重写/桥接/只读 loopback 内容服务
│   │   ├── recommend/   # 今日词单/类语探索推荐池
│   │   ├── jobs/        # 维护任务串行队列（索引/词单内存互斥）
│   │   ├── export/      # Anki CSV/ZIP
│   │   └── storage/     # 路径守卫、直接/SAF 导入
│   ├── state/           # AppState / SearchController / UiState
│   ├── platform/        # Android StorageBridge MethodChannel
│   └── ui/              # 搜索/结果/选词/词典库/设置/今日/主题
├── android/             # MainActivity + StorageBridge.kt
├── packages/mecab_native/  # vendored MeCab native-assets 包
└── test/                # Dart 测试（pitch/索引/搜索/内容/推荐/Anki/维护队列/桥接）
```

## 测试

```bash
flutter analyze
flutter test --concurrency=1
```

宿主（Windows）测试使用真实用户词典路径时可按需设置；MeCab 的宿主 native 构建被限定为 Android，因此宿主上的 MeCab 集成测试会跳过；音调逻辑全部用纯 Dart 黄金测试覆盖。

Android 模拟器手工回归：

```bash
adb push <dict-folder> /sdcard/Download/TouitsuTest/
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell appops set com.touitsu.app MANAGE_EXTERNAL_STORAGE allow
```

## 已知边界

- MDX：v2.0 UTF-8/GB18030 为主；加密 key-info（`Encrypted=2`）已支持；LZO、Salsa20 块加密、DRM/密码词典首版明确报错。v1.2/v3.0 仅结构尽力支持。
- MDD/CSS：`api/resource` 等价安全路径；拒绝 dotfile/容器文件/`..`；CSS 从磁盘优先、再 MDD。
- 划词采用自绘选区：按住约 100ms 才锁定并开始，快速滑动仍是滚动；支持跨行和首尾端点闭区间。真机上的 WebView 触控与多指行为仍需继续回归。
- SAF 导入会复制文件（大词典耗时/占空间）；原位读取需要“所有文件访问权限”。
- 平板并置卡片使用 WebView；极多词典同时展开时内存占用上升，可折叠卡片或切换列表视图。长词条请使用“展开完整词条”；维护任务已串行化，但低内存真机仍建议避免同时展开大量卡片。
- 音调覆盖范围与桌面版一致：东京式、常用动词活用；形容词活用仍为近似；方言/句调超出范围。
- 只支持 Android；不含局域网共享。

## 许可证

- MeCab：BSD（见 `packages/mecab_native/LICENSE`）
- RIPEMD128 Dart 实现：来自 `mdict_flutter`（BSD-3-Clause，文件头保留声明）
- unorm_dart：MIT；SQLite：public domain；其余依赖遵循各自许可证。
- 本仓库不附带词典或 UniDic；请自备并遵守各自许可。
