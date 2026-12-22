# Touitsu 划词助手（Edge 扩展）

> 更新日期：2026-12-09 ｜ 版本：0.1.2 ｜ 状态：已实现

在任意网页选中日文文本时，复刻 Touitsu 站内的划词浮层：

- **查词按钮**：`查 「前 12 字」`
- **音调胶囊**：默认「变形」——按活用形显示表层读音 + 推导音调数字，音调核假名标红；音调单位在助词后断句（`ように`、`ならない`、`なって`、`いる`），重复音调分别显示，已知 0 调照常显示 `[0]`；展开词带顶部可切「原形 / 变形」
- **可展开词带**：内容词可点、助词/助动词弱化、标点作为不可点击连接词、活用「活」标记
- **词条 Peek**：点击词带内容词就地预览释义，可切换词典、复制读音
- **查词页**：点击按钮或「打开完整词条」在专用标签页打开本地 Touitsu 应用

扩展不内置词典数据，所有查询都交给本机运行的 Touitsu 服务。

## 前置条件

1. 已安装并启动 Touitsu 本地服务：
   - Windows 双击 `start.bat`，或
   - `python -m touitsu serve --open`
2. 默认服务地址：`http://127.0.0.1:8765`。
3. 音调胶囊需要 UniDic（`fugashi` 后端）。没有 UniDic 时只显示查词按钮，不影响查词。

## 安装（加载已解压扩展）

1. 打开 Edge：`edge://extensions/`。
2. 打开左下角「开发人员模式」。
3. 点击「加载解压缩的扩展」，选择本目录 `edge-plugin/`。
4. 建议把扩展固定到工具栏，方便查看连接状态和设置。

无需构建、无需 `npm install`；生成文件（vendor/overlay-styles/icons）已生成并随扩展提供。

## 使用

1. 在任意日文网页选中文本。
2. 浮层出现在选区上方（空间不足时翻到下方）：
   - 蓝色「查」按钮：打开/复用查词标签页；
   - 音调胶囊：显示读音与音调，点击展开词带；
   - 词带顶部「音调」右侧的「原形 / 变形」切换：默认变形，选择会持久化；
   - 词带内容词：点击打开 Peek。
3. `Esc` 依次关闭 Peek → 词带 → 浮层；滚动页面、点击外部或重新选区也会关闭。
4. 查词标签页默认复用同一个；可在设置中改为每次新开。

### 版本配对

- 插件 0.1.2 需要主项目包含 `?q=` 深链（2026-12-03 起）与 `punct`/活用形音调所需字段（2026-12-09 起）。旧版 `web/` 只打开应用首页，不会自动查询。
- 插件依赖现有 API：`/api/network`、`/api/pitch`、`/api/peek`；`/api/pitch` 现在包含 `punct` 与 `c_type`/`c_form`，浮层按与站内相同的规则推导表层音调与助词断句。
- 插件独立版本 0.1.2，不随主项目 `pyproject.toml` 版本变化。

### 与站内行为的已知差异

- Peek 使用全部已启用词典，不携带站内的标签/分组筛选。
- 扩展浮层只出现在普通网页；Touitsu 应用本身继续使用自带划词浮层，不会叠加。
- 查词页通过深链 `/?q=词&trim=1` 打开，结果页与站内完全一致。

## 设置

扩展弹窗提供三个开关；设置页还可修改本地服务地址、默认音调显示模式与浮层外观（跟随系统 / 浅色 / 深色）并测试连接：

| 设置 | 默认 | 说明 |
|---|---|---|
| 启用划词浮层 | 开 | 关闭后不监听选区 |
| 显示音调胶囊与词带 | 开 | 依赖 `/api/pitch` 与 UniDic |
| 复用同一个查词标签页 | 开 | 关闭后每次新开 |
| 默认音调显示模式 | 变形 | 展开词带时可随时切换；另可选「原形」 |
| 划词浮层外观 | 跟随系统 | 可选浅色（和纸）或深色（墨夜），独立于网页底色 |
| 服务地址 | `http://127.0.0.1:8765` | 仅允许 `127.0.0.1` / `localhost` 的 HTTP 地址 |

「测试连接」会依次探测 `/api/network` 与 `/api/pitch`，可区分「服务未启动」「UniDic 不可用」「重 GET 被 403 拒绝」。

## 权限与隐私

| 权限 | 用途 |
|---|---|
| `storage` | 保存开关与服务地址 |
| `host_permissions`：`http://127.0.0.1/*`、`http://localhost/*` | 访问本地 Touitsu API |

- 不申请 `tabs`（复用标签页依靠本地主机权限 + `chrome.tabs` 的公开方法）、不申请 `scripting`、不注入远程代码。
- 选区文本只发送到本机 Touitsu 服务；不会上传到任何外部站点。
- 浮层位于封闭 Shadow DOM；服务端/页面文本一律 `textContent` 注入。
- 打开查词页依赖本地 web 资源与 API，插件本身不缓存词典内容。

## 目录结构

```text
edge-plugin/
├─ manifest.json                  MV3 清单
├─ background/service-worker.js   唯一网络出口（pitch/peek/health/标签页）
├─ content/main.js                选区检测、Shadow DOM 浮层与交互
├─ content/overlay.css            选区浮层样式（移植自 web/style.css）
├─ content/overlay-styles.js      自动生成：tokens + overlay.css
├─ shared/                        protocol / settings / urls（UMD，Node 可测）+ tokens.css（自动生成）
├─ vendor/                        web/lib/pitch.js、searchstate.js 的生成副本
├─ popup/ options/ pages/         弹窗、设置页、离线说明页
├─ scripts/sync-vendor.mjs        vendor 与样式同步（--check / --write）
├─ scripts/make-icons.mjs         生成 PNG 图标（Node zlib，无依赖）
├─ test/                          node --test 测试
└─ dev/                           手动测试夹具（普通页/CSP/iframe/SPA/可编辑区）
```

详细架构见 [docs/design.md](docs/design.md)，开发流程见 [docs/development.md](docs/development.md)。

## 测试

```bash
cd edge-plugin
npm test                      # pretest 先检查生成文件是否漂移
node scripts/sync-vendor.mjs --check
```

主项目契约测试：

```bash
python -m pytest tests/test_api.py
```

手动验证请使用 `dev/` 下的页面，并在 `edge://extensions/` 打开 Service Worker 的 DevTools 确认：

- `/api/pitch` 请求来自 Service Worker，`Sec-Fetch-Site: none`，HTTP 200；
- 内容脚本不直接请求本地 API。

## 已知限制

- 必须运行本地 Touitsu 服务；无服务时只保留气泡与离线说明页，无 UniDic 时无音调胶囊。
- 跨域 iframe 中的浮层会被 iframe 边界裁剪，父页面滚动不会关闭子帧浮层；`about:blank`/`srcdoc`/sandbox 帧不注入。
- 页面自身 Shadow DOM（尤其封闭 Shadow DOM）中的选区可能无法被 Selection API 读取，取决于站点实现。
- PDF 查看器、canvas 编辑器、输入框/可编辑区无浮层；全屏元素、顶层弹层或 `html` 上的 transform 可能盖过/错位浮层。
- Peek 使用全部已启用词典，不携带站内标签/分组筛选。
- 极长选区可能触及 HTTP 请求行长度限制；插件不静默截断。
- 旧版本 `web/` 不支持 `?q=` 深链时，查词页只会打开应用首页，需要更新主项目。

## 故障排查

| 现象 | 处理 |
|---|---|
| 选中后没有「查」按钮 | 确认扩展已启用、当前站点允许内容脚本（Edge 附加组件商店/PDF 查看器不支持）、设置中划词开关为开 |
| 只有按钮没有胶囊 | 服务未启动、UniDic 未安装，或 `/api/pitch` 被 403；在设置页「测试连接」查看原因 |
| 点击查词打开离线说明页 | 本地服务未启动或端口不对；启动服务后点「重试」 |
| 查词页没有自动查询 | 本地 `web/` 版本过旧，缺少 `?q=` 深链；更新主项目后刷新 |
| 修改设置后页面无变化 | 刷新页面；扩展重新加载会使旧内容脚本失效 |

## 版本与发布

- 运行时版本源：`manifest.json`；`package.json` 镜像并由 `test/manifest.test.js` 断言一致。
- 变更记录：[CHANGELOG.md](CHANGELOG.md)。
- 发布标签：`edge-vX.Y.Z`；发布包放在被忽略的 `dist/`，仅包含运行时目录（manifest、background、content、shared、vendor、popup、options、pages、icons）。
- 修改 `web/lib/pitch.js`、`web/lib/searchstate.js`、`web/tokens.css` 或 `content/overlay.css` 后，运行 `npm run sync` 并提交生成文件。
