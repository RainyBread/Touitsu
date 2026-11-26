# Touitsu 統一辞書

Windows 本地优先的日语词典工作站：日语适配阅读器 + 元数据驱动的词典分类管理 + 诊断/修复/制作闭环 + AI Agent 工具层。四位一体，共享同一套**离线原子操作内核**。

> 设计文档见 [docs/](docs/README.md)。本 README 面向运行与工程结构。

## 快速开始

```bash
cd Touitsu
pip install -e .[dev]        # 或手动安装 mdict-utils beautifulsoup4 fastapi uvicorn typer pytest
# 启动服务（默认扫描同级 ../mdicts 与 ../mdict2，只读）
PYTHONPATH=src python -m uvicorn touitsu.api.server:app --host 127.0.0.1 --port 8765
# 浏览器打开 http://127.0.0.1:8765
```

测试：

```bash
python -m pytest                                   # 后端原子操作 + API
node --test web/lib/measure.test.js web/lib/tags.test.js web/lib/searchstate.test.js   # 前端纯逻辑
```

CLI（原子操作的另一种调用形态）：

```bash
PYTHONPATH=src python -m touitsu.cli search 猫 ../mdicts/広辞苑6/広辞苑6.mdx
PYTHONPATH=src python -m touitsu.cli ls
```

## 硬约束

- **仅写入 `Touitsu/`**；词典源文件（`../mdicts`、`../mdict2` 等）与 `make_dict/` 只读。
- 新增词典只需指定原始文件夹（见「词典热添加」），无需改代码。
- 界面不暴露内部标签字段（如 `ja_zh`），一律经标签注册表显示用户可读名（如「日中」）。

## 工程结构

```
Touitsu/
├── src/touitsu/
│   ├── core/            # 离线原子操作层（纯函数，pytest 验收后注册）
│   │   ├── ops.py       # @atomic 注册表：一次封装 → CLI/REST/MCP 三处可用
│   │   ├── mdxio.py     # 懒加载随机访问读取器 + SQLite 键索引
│   │   ├── lookup.py    # 查词：精确/前缀/后方/按模式 + @@@LINK 重定向 + 资源
│   │   ├── japanese.py  # 假名规范化 + 活用还原规则
│   │   ├── catalog.py   # 词典注册表：扫描/预览/导入/类型推断/批量/优先级
│   │   ├── tags.py      # 标签显示注册表（internal→label/color/bg/order）
│   │   └── config.py    # 源根目录配置与校验
│   ├── api/server.py    # FastAPI：REST 端点与原子操作一一对应
│   └── cli.py           # Typer CLI
├── web/                 # 无构建步骤前端（classic scripts + UMD 纯逻辑库）
│   ├── tokens.css       # 三层设计 token（基础/语义/组件）
│   ├── style.css        # 仅消费 token
│   ├── lib/*.js         # measure/tags/searchstate 纯逻辑（node 可测）
│   └── app.js           # DOM 装配
├── tests/               # pytest
├── data/                # 运行时产物（gitignore）：索引/注册表/配置
└── docs/                # 设计文档
```

## `data/` 与 `data/index` 说明

`data/` 存放**运行时派生产物**，全部可由原始词典重建，已 gitignore：

| 路径 | 内容 | 生成 |
|---|---|---|
| `data/index/*.keys.db` | 每部词典的 **SQLite 键索引**（+ 可选 `readings` 读音表） | `mdxio.ensure_key_index` / `readings.build_reading_index` |
| `data/catalog.db` | 词典注册表（id/名称/路径/标签/分组/启用/优先级） | `catalog.scan_catalog` / `import_dictionaries` |
| `data/tag_display.json` | 标签显示映射覆盖 | `tags.set_tag_display_mapping` |
| `data/config.json` | 源根目录列表 | `config.set_config` |
| `data/readings_cache.db` | 全局「词头→假名读音」缓存（跨词典共享） | `readings.ReadingEngine` |

### `data/index` 键索引

- **存储什么**：仅词头（headword），不含释义正文。表 `keys(key TEXT, key_norm TEXT, idx INTEGER)`，`key_norm` 为 NFKC + 片假名→平假名 + casefold 规范化键；`meta` 表记录源文件路径/mtime/size/条目数。
- **索引格式**：SQLite，`idx_keys_norm` 索引支持规范化前缀/后方匹配；主键 `(key, idx)` 容忍同名词头。
- **生成流程**：首次查词或启动预热时，`ensure_key_index` 比对源文件 mtime/size，过期则 `build_key_index` 流式遍历词头写入临时库再原子替换（`*.tmp` → `*.keys.db`）。
- **与原始词典的区别**：原始 mdx 是压缩的「索引+正文」二进制；键索引只抽取词头用于快速检索，**释义正文仍由 `LazyMDict` 按需从原 mdx 随机解码**（块级 LRU 缓存），因此索引体积小、不复制正文，数百 MB 的 mdd 音频也无需全量导出。
- **兼容性/迁移**：键索引 schema 稳定；新增词典增量建索引，不动旧库。catalog 的 `priority` 列为后加字段，`_connect` 检测缺失时 `ALTER TABLE` 自动迁移并按 rowid 回填。

## 词典热添加（P5）

「添加词典」→ 指定文件夹 → `POST /api/scan` 预览（含冲突标记）→ 勾选 `POST /api/import` → 注册 + 增量索引 → 侧栏热挂载。不重启、不清空当前查词状态。冲突可选 `skip`/`overwrite`/`coexist`。详见 [docs/mdx-hot-add.md](docs/mdx-hot-add.md)。

## 读音索引（UniDic，#6）

解决「汉字词头无法按假名检索」。用 fugashi + 编译版 UniDic CWJ（`../unidic-cwj-202512`）为含汉字的词头生成假名读音，写入键索引的 `readings(key, reading_norm)` 表；查词时 `lookup_exact` 同时匹配键、规范化键与读音。

- **MeCab 仅在显式构建时运行**；查词只读 SQLite，保持快速离线。
- 全局缓存 `data/readings_cache.db` 跨词典共享，常用词头只分析一次。
- 构建：`PYTHONPATH=src python -m touitsu.cli readings --all`（或单部 `readings <mdx>`）；API `POST /api/readings/build {dict_id}`。
- 依赖：`pip install fugashi`（`[readings]` extra）；缺失时查词自动降级为仅键匹配，不报错。

## 原子操作契约

每个核心能力是带类型签名的纯函数，经 pytest 验收后由 `@atomic` 注册进 `ops.OPS`，自动获得 CLI 子命令、REST 端点、（后续）MCP 工具三种调用形态。UI 只调用接口，不拼逻辑。

## 实现进度

- ✅ M0–M2 阅读器内核 / M1 词典库 / P1 卡片高度修复 / P2 token+标签注册表 / P3 标签多选+查词主路径 / P4 三匹配模式
- 🚧 P5 词典库文件管理器式重构 + 热添加 + 配置根（后端原子操作已就绪，UI 重构进行中）
- ⏳ P6 增强（书架次序/相关性/历史栈/快捷键/深色）；M3 修复工作台 / M4 制作管线 / M5 MCP server