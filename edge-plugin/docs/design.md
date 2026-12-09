# Edge 划词助手设计

> 更新日期：2026-12-09 ｜ 状态：已实现 ｜ 版本：0.1.2

## 1. 目标与边界

把 Touitsu 站内的「选区 → 查词按钮 → 音调胶囊 → 可展开词带 → 词条 Peek」移植到任意网页，同时不在第三方页面内渲染完整词典结果。

- 依赖本机 Touitsu 服务；不内置 MDX/SQLite/UniDic 数据。
- 查词复用现有网页：扩展打开 `http://127.0.0.1:8765/?q=词&trim=1`，结果渲染与站内一致。
- 插件代码全部位于 `edge-plugin/`；主项目只增加深链引导与 API 契约测试。

## 2. 架构

```text
网页 (任意站点)
  content/main.js  ── chrome.runtime.sendMessage ──▶  background/service-worker.js
    │  封闭 Shadow DOM 浮层                              │  fetch (host_permissions)
    │  vendor/pitch.js 渲染读音/分词                      ▼
    │                                              http://127.0.0.1:8765
    │                                                  /api/pitch
    │                                                  /api/peek
    │                                                  /api/network
    │
    └── lookup.open ──▶ 复用/新建标签页 ──▶ /?q=词&trim=1 (web/app.js 深链)
```

### 为什么必须走后台

- 内容脚本的网络请求归属页面源。对 `127.0.0.1` 而言是跨源请求，需要 CORS；服务端也没有为 JSON API 开放 CORS。
- `/api/pitch`、`/api/lookup` 属于「重 GET」，服务端会拒绝 `Sec-Fetch-Site: cross-site`（`src/touitsu/api/server.py:465-474`）。
- 扩展 Service Worker 的请求由扩展自身发起，携带 `Sec-Fetch-Site: none`，且 `host_permissions` 覆盖 localhost 后可跨源读取响应。
- `/api/peek` 不属于重 GET，但仍统一走后台，避免内容脚本的 CORS 差异。

## 3. 内容脚本与浮层

### 3.1 选区检测

- `document` 捕获阶段监听 `mouseup`；要求 `isTrusted`、左键。
- 通过 `composedPath()` 排除浮层自身；检查 `INPUT/TEXTAREA/SELECT/[contenteditable]/designMode`。
- `setTimeout(..., 0)` 后读取 `window.getSelection()`，使用 `vendor/searchstate.js` 的 `cleanSelection`（折叠空白、拒绝空文本、不设长度上限）。
- 零宽选区回退到 `mouseup` 坐标。
- 不监听页面 `postMessage`，不响应合成事件。

### 3.2 Shadow DOM

- 自定义元素 `touitsu-sel-root`，`attachShadow({mode:"closed"})`，挂到 `document.documentElement`。
- host 使用 `position:fixed; z-index:2147483647; pointer-events:none`，所有属性 `!important`。
- 结构复刻 `web/index.html:318-322`：`.sel-peek` → `.sel-reading` → `.sel-bubble`。
- 所有文本使用 `textContent`；封闭 Shadow 防止页面脚本读取 Peek 内容。

### 3.3 样式

- `content/overlay.css` 手工移植 `web/style.css:519-617`，并补充 `.primary-btn`、`.link-btn`、`.hidden`、`box-sizing`；0.1.1 起同步 `.sel-ribbon-head`、`.sel-pitch-mode`、`.sel-punct`、`.sel-connector .tok-reading`。
- `scripts/sync-vendor.mjs` 把 `web/tokens.css` 的 `:root` 改写为 `.sel-pop`，与 overlay.css 拼接生成 `content/overlay-styles.js`。
- 内容脚本用 `new CSSStyleSheet().replaceSync()` + `adoptedStyleSheets` 注入；构造样式表绕过页面 `style-src` CSP。旧环境回退 `<style>`。
- `.sel-pop` 先 `all: initial`，再恢复 flex/fixed、字体、颜色与 pointer-events；设计 token 作为自定义属性不受 `all` 重置。
- 胶囊保持原版白底黑字（站内深色模式也不重映射）；Peek 使用语义 token。

### 3.4 行为一致性

- 气泡文案 `查 「前 12 字」`，完整选区保存在闭包。
- 胶囊请求 `/api/pitch`；`available:false` 或失败时静默隐藏。默认使用 `labelPartsInflected`/`inflectedSegments`（变形）；旧 vendor 缺少这些函数时回退原形。
- 变形音调单位按助词断句：`ようにならない` → `ように[1]　ならない[2]`，`なっている` → `なって[1]　いる[0]`；非自立动词另起单位；代名詞纳入内容词；重复单位/音调分别显示；已知 0 调在胶囊与词带 chip 都显示 `[0]`，只有音调不确定时不标。
- 词带：内容词按钮（surface/表层读音/音调核红色/活 badge），助词与助动词为弱化 `span`；派生核落在助动词时连接词内标红但不重复数字；标点为不可点击 `.sel-punct`，连续标点合并；胶囊最多 50 个音调单位并追加 `…`，词带不截断。
- 词带顶部「音调」右侧「原形 / 变形」切换：默认变形，选择写入扩展设置 `pitchMode`，刷新/重新选区后保留；原形模式用 `kanaBase + aType`。
- 定位复刻 `positionSelPop`：水平居中、8px clamp；优先上方，空间不足翻下方；异步更新后重算。
- Escape 分层关闭 Peek → 词带 → 气泡；页面滚动、外部 mousedown、新选区、`popstate/hashchange/pageshow`、设置关闭均会收起。
- 气泡查词带 `trim`；Peek「打开完整词条」不带 `trim`（与 `openSelPeekFull` 一致）。

### 3.5 iframe 与 SPA

- `all_frames:true`，每个帧各自渲染浮层；跨域 iframe 无法可靠换算坐标，浮层会被帧边界裁剪。
- `match_about_blank` 未开启，Touitsu 应用的 `srcdoc` 沙箱 iframe 不会注入。
- 页面事件监听挂在 document，SPA 路由变化不影响；Host 被移除后，下次选区会重新挂载。

## 4. 消息协议

统一信封：`{v:1, type, requestId?}`；响应 `{ok:true,data}` 或 `{ok:false,error:{code,message,status?}}`。

| 类型 | 方向 | 说明 |
|---|---|---|
| `pitch.request` | content → background | `q`；返回 `/api/pitch` JSON |
| `peek.request` | content → background | `q`；返回 `/api/peek` JSON |
| `request.cancel` | content → background | 按 `requestId` 中止请求 |
| `lookup.open` | content/pages → background | `word`、`trim`；打开/复用查词页或离线页 |
| `app.open` | popup/options → background | 打开应用首页 |
| `health.check` | popup/options → background | 可选 `probePitch`、`serverOrigin` |

- 后台仅接受 `sender.id === chrome.runtime.id`，只接受固定 API 路径，不接受任意 URL。
- 同一 `${tabId}:${frameId}:${kind}` 轨道的新请求会中止旧请求；内容脚本另有序列号防止过期响应覆盖。
- 超时：pitch 15s、peek 10s、health 2.5s、pitch 探测 8s、查词前健康检查 1.2s。
- 错误码：`invalid_request`、`invalid_server`、`network`、`timeout`、`http`、`forbidden`、`parse`、`cancelled`、`too_long`、`tab_error`、`extension_reloaded`。

## 5. 查词页与标签页复用

- 主项目 `web/app.js` 启动后等待 `loadDicts()`，读取 `?q`、`trim=1`，调用 `doSearch(word, {record:true, fromSelection:true, trim, keepScroll:true})`，并跳过推荐词单。
- 扩展在查词前用 `/api/network` 做 1.2s 健康检查；不可达时打开 `pages/offline.html`，提供启动说明与重试。
- 复用策略：`chrome.storage.session` 记录扩展创建的查词标签页 id；`chrome.tabs.query({url:"http://127.0.0.1/*"})` 后仅复用仍停留在当前 origin 的同一 id，否则新建。避免误用用户自己打开的 localhost 页面。
- 不申请 `tabs` 权限；URL 查询依赖已声明的 localhost host permission。

## 6. 设置与隐私

- 存储键 `touitsu.edge.settings.v1`（`chrome.storage.local`）。
- `serverOrigin` 只允许 `http://127.0.0.1[:port]` 或 `http://localhost[:port]`，拒绝路径、凭据、协议与其他主机；选区无法被发往任意外部服务器。
- 后台 fetch 使用 `credentials:"omit"`、`cache:"no-store"`、`Accept: application/json`，不携带自定义头，保持简单请求。
- 不注入远程代码；不申请 `tabs`/`scripting`/剪贴板权限。

## 7. 已知限制

- 无本地服务时只有气泡与离线说明页；无 UniDic 时无胶囊。
- 跨域 iframe 浮层被裁剪；父页面滚动不会关闭子帧浮层；`about:blank`/`srcdoc`/sandbox 帧不注入。
- 页面自身 Shadow DOM（尤其封闭 Shadow DOM）中的选区可能无法被 Selection API 读取；站点实现决定。
- PDF 查看器、canvas 编辑器、输入框/可编辑区无浮层；全屏与顶层弹层可能盖过浮层；`html` 上的 transform 可能破坏 fixed 定位。
- 封闭 Shadow DOM 不能阻止恶意页面移除/遮挡 host。
- 极长选区可能触及 HTTP 请求行长度限制；不静默截断。
- 旧版 `web/` 不支持深链时，查词页只会打开应用首页。
