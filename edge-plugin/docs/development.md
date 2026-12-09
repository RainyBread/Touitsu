# Edge 划词助手开发指南

> 更新日期：2026-12-09 ｜ 版本：0.1.1

## 1. 环境

- Windows + Microsoft Edge（Chromium）。
- Node 20+（仅用于测试与生成脚本，无 npm 依赖，无需 `npm install`）。
- Python 3.11+ 与可运行的 Touitsu 本地服务（用于真实查词与音调）。

## 2. 本地加载

1. 启动服务：根目录 `start.bat`，或 `python -m touitsu serve --open`。
2. 打开 `edge://extensions/`，启用「开发人员模式」。
3. 「加载解压缩的扩展」选择 `edge-plugin/`。
4. 修改内容脚本后，在扩展页点击「重新加载」，并刷新目标网页（旧内容脚本会失效）。
5. Service Worker 调试：扩展页 →「Service Worker」→「检查」；Network 面板确认请求来自 worker。

## 3. 生成文件与同步

以下文件由脚本生成并纳入仓库，保证加载已解压扩展无需构建：

| 文件 | 来源 | 命令 |
|---|---|---|
| `vendor/pitch.js` | `web/lib/pitch.js` | `npm run sync` |
| `vendor/searchstate.js` | `web/lib/searchstate.js` | `npm run sync` |
| `content/overlay-styles.js` | `web/tokens.css` + `content/overlay.css` | `npm run sync` |
| `icons/icon*.png` | `scripts/make-icons.mjs` | `npm run icons` |

- 默认 `node scripts/sync-vendor.mjs --check` 只检查；漂移时非零退出。
- 修改 `web/tokens.css`、`web/style.css` 选区样式或 `web/lib/pitch.js` 后必须同步并提交。
- `content/overlay.css` 是手工移植文件，不被覆盖；样式源变化时人工对照。

## 4. 测试

```bash
cd edge-plugin
npm test
```

测试覆盖：

- `manifest.test.js`：MV3、版本镜像、权限白名单、内容脚本顺序、关键文件存在。
- `vendor.test.js`：vendor 与主项目逐字一致、生成 CSS 一致、pitch 读音/分词契约。
- `selection.test.js`：`cleanSelection` 空白/换行/长文本。
- `position.test.js`：上方/翻转/左右与垂直 clamp/零宽选区。
- `settings.test.js`：默认值、origin 回退、严格布尔、无 chrome 环境。
- `urls.test.js`：本机 origin 白名单、API/深链编码、标签页匹配。

主项目契约：

```bash
python -m pytest tests/test_api.py
```

## 5. 手动验收

使用 `dev/` 夹具：

| 文件 | 场景 |
|---|---|
| `dev/fixture.html` | 普通日文文章、同源 iframe、音调与分词 |
| `dev/csp.html` | 严格 CSP（验证构造样式表） |
| `dev/iframe-child.html` | iframe 内选区 |
| `dev/spa.html` | pushState 后继续划词 |
| `dev/editable.html` | textarea/contenteditable 不触发 |

检查清单：

1. 气泡前 12 字截断但查全量；胶囊读音还原、音调核红色、50 词上限 `…`。
2. 词带全量、助词弱化、`活` badge；Peek 加载/多词典切换/打开完整/复制/重试。
3. Escape 顺序；滚动/外部点击/新选区关闭；快速连续选区只显示最后一次结果。
4. 查词页默认复用同一标签；关闭标签后新建；关闭「复用」后每次新开；应用页自身无扩展浮层。
5. 停服务：气泡仍在、胶囊消失、Peek 错误卡、popup 离线、查词打开离线页。
6. Service Worker Network：pitch 为 `Sec-Fetch-Site: none`、200；若 403，按 `docs/design.md` 第 2 节排查。

## 6. 发布检查单

1. `npm test` 与 `python -m pytest tests/test_api.py` 全绿。
2. `node scripts/sync-vendor.mjs --check` 通过。
3. 更新 `manifest.json`、`package.json`、`CHANGELOG.md` 版本，并确认 `manifest.test.js` 版本断言通过。
4. 在 Edge 中重新加载扩展，跑一遍第 5 节手动清单。
5. 打包只包含运行时目录到 `dist/touitsu-edge-vX.Y.Z.zip`（`dist/` 已被根 `.gitignore` 忽略）。
6. 打标签 `edge-vX.Y.Z`。
