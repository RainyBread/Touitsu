# Touitsu 技术架构与开发指南

本指南面向项目贡献者与维护者，概述 Touitsu 的系统架构、目录结构、核心数据流、测试方法与日常开发规范。

---

## 1. 系统架构总览

Touitsu 采用**本地优先、源文件只读、原子操作分层**的架构设计：

```mermaid
flowchart LR
    MDX["源词典目录（只读）\n.mdx / .mdd / .css"] --> Core["Python Core\nsrc/touitsu/core/"]
    UniDic["UniDic 目录（可选）\nsys.dic / dicrc"] --> Core
    Core <--> Data["运行时数据 data/\ncatalog.db / *.keys.db / *.content.db\nreadings_cache.db / frequency.db / recommend.db"]
    Core --> API["FastAPI 服务\nsrc/touitsu/api/"]
    Core --> CLI["Typer CLI / MCP\ncli.py / mcp.py"]
    API <--> Web["Web 工作台\nweb/（无构建）"]
    API <--> Edge["Edge MV3 扩展\nedge-plugin/"]
    MDX -. 独立原生读取 .-> Flutter["Android Flutter 客户端\nflutter-app/"]
    UniDic -. 内置 MeCab .-> Flutter
```

### 核心设计约束
- **源文件只读**：源词典目录绝不写入；所有派生索引、配置、修复输出和备份统一落在 `data/`。
- **操作原子化**：核心逻辑以纯函数 / `@atomic` op 暴露（见 [op-matrix.md](../op-matrix.md)），UI 与 MCP 均通过统一接口调用。
- **不可信内容隔离**：第三方词典 HTML/CSS 全部在沙箱 `iframe`（默认无 `allow-same-origin` + 严格 CSP）中渲染，父页面不直接对词典正文执行 `innerHTML`。
- **无构建前端**：Web 端采用原生 HTML/CSS + 经典脚本 + UMD 纯逻辑模块（`web/lib/*.js`），无需打包即可运行，且纯逻辑可直接在 Node.js 中做单元测试。

---

## 2. 仓库目录结构

```text
Touitsu/
├── src/touitsu/
│   ├── core/            # 原子内核：mdxio / lookup / japanese / pitch / catalog / tags / repair / jobs / recommend / build ...
│   ├── api/             # FastAPI 应用工厂（server.py）与 ASGI 入口（asgi.py）
│   ├── cli.py           # Typer CLI（serve / build / corpus-import / mcp ...）
│   └── mcp.py           # M5 stdio MCP Server
├── web/                 # 无构建 Web 前端
│   ├── index.html       # 页面骨架与浮层/抽屉结构
│   ├── tokens.css       # 三层设计 Token（基础 / 语义 / 组件）与深色主题映射
│   ├── style.css        # 组件与响应式样式
│   ├── app.js           # 交互调度与 DOM 渲染
│   └── lib/*.js         # 17 个 UMD 纯逻辑模块及对应 *.test.js（Node 20+ 可直接测试）
├── edge-plugin/         # Microsoft Edge MV3 划词扩展（独立版本 0.1.2，无构建）
├── flutter-app/         # Android 平板离线客户端（Flutter + 内置 MeCab 0.996）
├── scripts/             # 辅助脚本（generate_icons.py、refresh_test_words.py 等）
├── tests/               # Python pytest 测试套件（含脱敏词头快照 tests/data/test_words.json）
├── data/                # 运行时数据目录（已 gitignore）
└── docs/                # 文档体系（用户指南 / 开发者文档 / 设计规范 / 审计记录）
```

---

## 3. 开发环境与测试

### 安装开发依赖

```powershell
py -3.11 -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e .[dev]
```

可选依赖组（见 [pyproject.toml](../../pyproject.toml)）：
- `.[readings]`：安装 `fugashi`（UniDic 读音与音调）
- `.[mecab]`：安装 `mecab-python3`（兼容/诊断后端）
- `.[lzo]`：安装 `python-lzo`（旧版 LZO 压缩 MDX 支持）

### 运行测试

1. **Python 后端与核心测试**：
   ```bash
   python -m pytest
   ```
2. **Web 前端纯逻辑测试**（需 Node 20+；Windows 下显式列出测试文件）：
   ```bash
   node --test web/lib/commands.test.js web/lib/graph.test.js web/lib/history.test.js \
     web/lib/library.test.js web/lib/measure.test.js web/lib/pitch.test.js \
     web/lib/searchstate.test.js web/lib/tags.test.js web/lib/frame.test.js \
     web/lib/masonry.test.js web/lib/frequency.test.js web/lib/resultindex.test.js \
     web/lib/compact.test.js web/lib/trail.test.js web/lib/batch.test.js \
     web/lib/resultpage.test.js web/lib/peekpos.test.js
   ```
3. **Edge 扩展测试**（无 npm 依赖）：
   ```bash
   cd edge-plugin
   npm test
   ```
4. **Android Flutter 测试与构建**：详见 [flutter-app/README.md](../../flutter-app/README.md)。
5. **真实 MDX 资产回归**（默认跳过，按需手动运行）：
   ```bash
   MDX_REAL_ASSETS=1 TOUITSU_DATA_DIR=data python -m pytest tests/test_real_assets.py
   ```
6. **刷新脱敏测试词快照**：
   ```bash
   python scripts/refresh_test_words.py --catalog data/catalog.db
   python scripts/refresh_test_words.py --check tests/data/test_words.json
   ```

---

## 4. 三端共用图标生成

仓库根目录的 `IconDesign.jpg` 是 Web、Edge 扩展与 Android 客户端的唯一图标源。修改源图后运行：

```bash
python scripts/generate_icons.py
cd flutter-app && dart run flutter_launcher_icons
```

---

## 5. 相关开发文档索引

- REST API 与鉴权/Edge 契约：[api.md](../api.md)
- 操作 → 原子 op → API → 测试矩阵：[op-matrix.md](../op-matrix.md)
- 维护原则与落地检查：[maintenance-principles.md](../maintenance-principles.md)
- CLI 制作词典管线（M4）：[build-pipeline.md](../build-pipeline.md)
- MCP Agent 接入（M5）：[mcp.md](../mcp.md)
- MDX 支持矩阵与安全边界：[mdx-support.md](../mdx-support.md) ｜ [MDX 知识库](../mdx/README.md)
- 活用形音调推导规则：[pitch-accent-inflection.md](../pitch-accent-inflection.md)
