# 词典制作管线（M4 首版）

> 更新：2026-11-28 ｜ 状态：可执行首版（JSONL/JSON/CSV/TSV/HTML → MDX）
> 关联：[roadmap.md](roadmap.md)、[mdx/cleaning-pipeline.md](mdx/cleaning-pipeline.md)、[op-matrix.md](op-matrix.md)

- **省了谁的一步**：不用为每一种源格式写一份一次性打包脚本；解析、合并、打包、校验走同一条管线。
- **表达什么关系**：源格式只是入口，`BuildEntry` 是中间层，MDX 是出口；修复工作台与制作管线共享同一套 key/`@@@LINK`/`entry://` 语义。
- **不读的代价**：容易把源字段、别名碰撞或死链带进成品词典，直到导入后才在查词页发现。

## 一、命令

```bash
touitsu build words.jsonl -o data/build/words.mdx --title "My Words"
touitsu build words.csv -o data/build/words.mdx \
  --key-column head --html-column body
touitsu build entries/ -o data/build/entries.mdx --format auto
```

常用选项：

| 选项 | 默认 | 说明 |
|---|---|---|
| `--format` | `auto` | `auto/jsonl/json/csv/tsv/html`；目录模式逐文件自动识别 |
| `--key-column` | 自动 | JSON 字段或 CSV 列名；留空时按 `word/headword/title/key` |
| `--html-column` | 自动 | CSV 的 HTML 列；留空时把其余列渲染成 `<dl>` |
| `--html-selector` | `[data-key]` | HTML 源中每个词条元素的选择器 |
| `--merge` | `merge` | 重复 key：`merge`（`<hr>` 合并）/`first`/`error` |
| `--emit-aliases` | 开 | 把别名写成 `@@@LINK=<key>` |
| `--overwrite` | 关 | 已存在输出时默认失败，避免误覆盖成品 |

命令输出 JSON，含 `parsed_entries`、`entries`、`verify`、`source_sha256` 与 `source_unchanged`。`verify.ok=false` 时 CLI 退出码为 1。

## 二、源格式契约

### JSONL / NDJSON

每行一个对象：

```json
{"word":"猫","pos":"noun","senses":[{"glosses":["cat"]}],"aliases":["ねこ"]}
```

支持的常用字段：

- 词头：`word` / `headword` / `term` / `title` / `key`，或 `--key-column`。
- 正文：`html` / `body` / `content` / `definition_html` / `definition` / `meaning` / `gloss`。
- kaikki/Wiktionary 风格：`pos`、`senses[].glosses`、`senses[].examples`、`sounds[].ipa`、`etymology_text`。
- 别名：`aliases` / `alias` / `redirects` / `alt_forms` / `forms[].form`。

JSON 数组、`{"entries":[...]}`、`{"data":[...]}` 也可直接作为 `.json` 源。

### CSV / TSV

```csv
head,body
猫,<b>cat</b>
犬,<b>dog</b>
```

```bash
touitsu build words.csv --key-column head --html-column body
```

没有 `--html-column` 时，除主键外的列会渲染成 `<dl><dt>列名</dt><dd>值</dd>…`。带引号、内含换行的字段按标准 CSV 解析。

### HTML

默认把每个 `[data-key]` 元素视为一个词条：

```html
<article data-key="猫" data-aliases="ねこ,ネコ"><p>cat</p></article>
```

没有匹配元素时，整个文件按一个词条处理：key 依次取 `data-key`/`data-headword`/`data-word`/`id`、第一个 `h1/h2/h3`、文件名；正文取 `<main>` 或 `<body>`。目录模式递归读取 `.html/.htm`，每个文件可各自包含多个 `[data-key]` 元素。

## 三、中间层与合并规则

```python
BuildEntry(key, html, aliases, source_anchor)
```

- key 只做首尾空白清理；不做 NFKC/大小写/片假名转换，避免把源数据的中文、罗马字或符号误合并。
- 正文为空直接报错，不静默产出空词条。
- 重复 key 默认 `<hr>` 合并；`first` 保留第一条；`error` 拒绝。
- 别名在真实词头之后写入：真实词头优先于同名的 `@@@LINK`，不会出现“重定向覆盖正文”。
- 两个不同词头声明同一别名时直接报错；不猜测优先级。
- `source_anchor` 写入 `<div class="touitsu-built" data-source-anchor="…">`，用于回溯源文件行/文件名，不写入本机绝对路径。

## 四、打包与校验

`pack_mdx` 使用 `mdict_utils.writemdict.MDictWriter`：

- 先写同目录临时文件，成功后 `os.replace`；失败清理临时文件。
- 默认不覆盖已有输出；`--overwrite` 显式允许。
- 输出为 MDict 2.0；v3 输入/输出映射不在首版范围。
- 不复制 `.mdd`/CSS：首版只制作文本词条，音频/图片资源需后续资源打包步骤。

`verify_pack` 重新打开成品：

- 词条数是否等于中间层数量；
- `entry://` 死链数；
- 空词条数；
- `@@@LINK` 别名数。

`source_sha256` 在构建前后对源文件（或源目录内文件，排除输出本身）计算 SHA-256；`source_unchanged` 为两者一致。

## 五、当前边界

- 没有 REST/API 与 UI 入口；当前是 CLI + 原子 op。大批量任务后续接入 job/API。
- 没有 MDD/CSS 资源打包；没有音频/图片复制。
- 没有与修复工作台的 `repair.load_entries` 完全统一为同一个对象模型；目前共享 key/`@@@LINK`/链接校验语义，`BuildEntry` 是制作侧的轻量中间层。
- 没有 kaikki 全字段映射（例如复杂模板、词源模板、多语言 section）；未映射字段不会伪装成已支持。
- 不自动清洗源 HTML；如果源正文自带脚本/外链，成品仍受阅读器严格模式/CSP 约束。
- 内容许可由源数据决定；构建不会改变许可证，也不会把商业词典内容写入仓库。

## 六、验收

```bash
PYTHONPATH=src python -m pytest -q tests/test_build.py
```

覆盖：

- JSONL kaikki 风格渲染与 `forms` 别名；
- JSONL → MDX → `lookup_exact` 回读；
- CSV 指定列与源锚点；
- HTML 单文件回退；
- 重复 key 合并、别名与真实词头冲突；
- 输出已存在拒绝覆盖、死链校验失败、输出路径不得等于源文件。
