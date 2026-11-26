# 迁移到 Cloudflare Pages（静态查询站）

> 更新日期：2026-11-26 ｜ 状态：准备中（关键项已确认：仅开放许可词典 / FlexSearch+JSON / 首版省略音频）
> 目标：把 Touitsu 作为**静态网页**部署到 Cloudflare Pages，供他人在线查词。

## 一、根本约束：静态 vs 现有架构

现有 Touitsu = **Python FastAPI 后端**（mdict_utils 读 mdx/mdd、SQLite 索引、修复/热添加/读音构建/MeCab）+ 无构建前端。
Cloudflare Pages = **纯静态托管**（HTML/JS/CSS/资产），**不能跑 Python**。Pages Functions 只跑 JS，且有体积/时长限制。

因此迁移不是「搬上去」，而是**架构拆分**：

| 能力 | 本地工作站（保留） | 静态查询站（新增） |
|---|---|---|
| 查词（精确/前缀/后方/读音） | ✅ | ✅ 客户端检索 |
| 音频/图片渲染 | ✅ | ✅ 静态资产（受体积限制） |
| 修复工作台 / 热添加 / 配置根 | ✅ | ❌ 本地专属 |
| 读音索引构建（MeCab/UniDic） | ✅ 构建期 | ❌ 预构建进索引 |
| 词典库管理 / 标签编辑 | ✅ | ❌ 只读 |
| AI Agent（M5 MCP） | ✅ | ❌（或另接 Workers AI） |

## 二、版权红线（必须先确认）

当前收藏多为**商业词典**（広辞苑6、大辞林4、NHK アクセント、三省堂、研究社、講談社、小学館等）。**公开部署供他人查询极可能侵权**。
可自由再分发的仅：**Wiktionary（kaikki，CC-BY-SA）**、**JMdict/JMnedict（CC-BY-SA）** 等开放数据。

→ **待确认（阻塞项）**：公开站包含哪些词典？强烈建议仅开放许可词典；商业词典留本地。

## 三、目标架构（静态）

```
本地 Python 导出管线（build_static.py）
  选定词典 mdx → 解析词条 → 导出 JSON 分片 + 客户端检索索引
  mdd 资源 → 抽取音频/图片为静态资产（按需，受体积限制）
  读音/标签/分类 → 预构建进 JSON
        ↓
静态前端（web/ 复用 + 客户端检索引擎）
  FlexSearch/Lunr 内存索引  或  SQLite-wasm（sql.js）查 keys.db
  词条 JSON 懒加载分片；音频/图片走静态路径
        ↓
Cloudflare Pages（wrangler pages deploy / Git 集成）
```

### 检索引擎选项（待确认）
- **A. FlexSearch/Lunr + JSON 分片**：纯 JS、轻、快；词头索引内存化，释义按词头懒加载 JSON。适合中小词典。
- **B. SQLite-wasm（sql.js）**：复用现有 keys.db schema，客户端 SQL；包体较大（~1MB wasm），但迁移成本低、支持复杂查询。
- 暂定 A（轻量、Pages 友好）；大词典/全文检索倾向 B。

### 体积限制（Cloudflare Pages）
- 单文件 ≤ 25 MiB；文件数 ≤ 20,000；站点总量有限。
- mdd 音频可达数百 MB → **不能全量上线**。方案：仅开放词典的音频、或压缩/外链、或省略音频。→ 待确认。
- 大词典 JSON 需分片（按词头首字/哈希），懒加载。

## 四、操作步骤（确认后执行）

1. **选定公开词典**（版权确认）→ 写入 `data/static_roots.json`。
2. **导出管线** `PYTHONPATH=src python -m touitsu.cli export-static --out dist/`：
   - 解析选定 mdx → `dist/data/<dict>/<shard>.json`（词条）+ `dist/index/<dict>.json`（词头+读音+分类索引）。
   - 抽取所需 mdd 资源 → `dist/assets/`（限体积）。
   - 生成 `dist/manifest.json`（词典清单/分类/标签显示映射）。
3. **静态前端**：复用 `web/`，新增客户端检索适配层（替换 `/api/*` fetch 为本地索引查询）；只读模式隐藏修复/词典库管理/热添加。
4. **本地预览**：`npx serve dist` 或 `python -m http.server` 验证查词/音频/星图。
5. **部署**：
   - 方式一（CLI）：`npm i -g wrangler` → `wrangler login` → `wrangler pages deploy dist --project-name=touitsu`。
   - 方式二（Git 集成）：Cloudflare Dashboard → Pages → 连接仓库 → 构建命令设为导出脚本 → 输出目录 `dist`。
6. **自定义域名/访问控制**（可选）：Pages 自定义域；如需限制访问用 Cloudflare Access。

## 五、迁移准备清单（代码层）

- [ ] 版权确认 → 公开词典白名单。
- [ ] `core/export_static.py`：mdx→JSON 分片 + 索引 + manifest（原子 op，pytest）。
- [ ] 前端检索适配层：`web/lib/static-search.js`（UMD，node 可测），统一 `search()` 接口，本地/静态两套后端可切换。
- [ ] 只读模式开关：隐藏本地专属功能。
- [ ] 资源路径重写：静态模式下 `sound://`/`entry://`/img → 静态资产路径。
- [ ] 体积预算与分片策略；音频取舍。
- [ ] `dist/` 构建产物（gitignore）；部署脚本/文档。

## 六、待确认（见 open-questions）

公开词典范围（版权）、检索引擎 A/B、音频处理、是否含全文检索、只读站是否保留星图/并置、部署方式（CLI/Git）。