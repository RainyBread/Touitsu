# 清洗配置契约（每本词典只改配置）

> 更新：2026-11-28 ｜ 状态：目标配置契约；当前仅部分字段有运行时等价物
> 关联：[cleaning-pipeline.md](cleaning-pipeline.md)、[dictionary-profiles.md](dictionary-profiles.md)、[verification.md](verification.md)

- **省了谁的一步**：省掉为每本词典写一段清洗脚本的一步；词典差异集中在 JSON，管线代码保持稳定。
- **表达什么关系**：配置项 ↔ 管线阶段 ↔ 画像列 ↔ 修复条目 `R-xx`；任何“某本词典特殊”的理由都必须落到字段上。
- **不读的代价**：容易把一次性脚本伪装成管线；或把商业词典的特殊需求写进代码分支，无法审计。

> **诚实边界**：本文定义的是**目标配置契约**。当前已实现的等价物只有 `repair-cmd` 的 `fix_entry_links/drop_empty`、读取层的 header/编码、渲染层的 sandbox/CSP/资源重写、以及索引/查询。完整 `clean` runner 尚未实现；不要声称这些字段都已生效。

## 一、根对象

```json
{
  "version": 1,
  "dictionary": {},
  "skip": [],
  "load": {},
  "encoding": {},
  "keys": {},
  "dedupe": {},
  "links": {},
  "resources": {},
  "html": {},
  "validation": {},
  "export": {},
  "report": {}
}
```

| 字段 | 类型 | 默认 | 取值/约束 | 影响 |
|---|---|---|---|---|
| `version` | int | 1 | 必须为 1 | 配置版本；未知版本拒绝运行 |
| `dictionary.name` | string | — | 必填，建议用可读名 | 报告标识；不要写本机路径 |
| `dictionary.license` | string | `"unknown"` | SPDX/短名/`commercial` | 报告与再分发判断 |
| `dictionary.redistribute` | bool | false | 商业词典必须 false | 导出/分享前的硬门 |
| `dictionary.trusted` | bool | false | 仅可信词典可 true | `html.mode=compat` 的前置 |
| `skip` | array | `[]` | 只能包含 `dedupe`/`links`/`resources`/`html` | 跳过阶段 4–7；1/2/8/9/10 不可跳过 |
| `load.reader` | string | `"mdict-utils"` | `mdict-utils` 或 `pyglossary`（后者仅诊断） | 解析差异必须报告 |
| `load.allow_partial` | bool | false | 不得为 true 用于正式导出 | 截断/校验失败时禁止“部分成功” |

## 二、阶段 2：解码与规范化

```json
"encoding": {
  "source": "header",
  "target": "utf-8",
  "strip_bom": true,
  "normalization": "NFC",
  "errors": "strict",
  "confidence_floor": 0.98
}
```

| 字段 | 默认 | 取值 | 影响 |
|---|---|---|---|
| `source` | `header` | `header`/`utf-8`/`gb18030`/`utf-16le` | 覆盖误标 header；必须记录理由 |
| `target` | `utf-8` | `utf-8` | 导出统一 UTF-8 |
| `strip_bom` | true | bool | 去 BOM |
| `normalization` | `NFC` | `NFC`/`NFKC`/`none` | NFKC 会改全半角；查词索引可单独用 NFKC |
| `errors` | `strict` | `strict`/`replace` | `replace` 必须 warning，不得静默 |
| `confidence_floor` | 0.98 | 0–1 | 低于阈值停手，不猜编码 |

## 三、阶段 3：key 规范化

```json
"keys": {
  "trim": true,
  "collapse_whitespace": false,
  "case": "preserve",
  "normalization": "NFC",
  "store_original": true,
  "index_normalization": "NFKC_hiragana_casefold"
}
```

| 字段 | 默认 | 取值 | 影响 |
|---|---|---|---|
| `trim` | true | bool | 去首尾空白；当前 `norm_key` 已 strip |
| `collapse_whitespace` | false | bool | 连续空白折叠；默认关，避免破坏短语 |
| `case` | `preserve` | `preserve`/`fold` | 英文/罗马字可 fold；日文默认 preserve |
| `normalization` | `NFC` | `NFC`/`NFKC`/`none` | 导出 key 的规范化 |
| `store_original` | true | bool | 原 key 必须保留；不得用规范 key 覆盖 |
| `index_normalization` | 当前全局策略 | 字符串 | 仅索引/查询列；当前实现为 NFKC+片假名→平假名+casefold+strip |

## 四、阶段 4：去重

```json
"dedupe": {
  "strategy": "first",
  "report_collisions": true,
  "max_samples": 20,
  "require_human_review_above": 1000
}
```

| 字段 | 默认 | 取值 | 影响 |
|---|---|---|---|
| `strategy` | `first` | `first`/`longest`/`concat`/`keep_all` | 当前可执行 only first + 合并；其余目标 |
| `report_collisions` | true | bool | 输出重复 key 数/样例（样例默认不写正文） |
| `max_samples` | 20 | 0–100 | 报告样例数；不要复制释义 |
| `require_human_review_above` | 1000 | int | 超过阈值要求人工确认策略 |

## 五、阶段 5：链接

```json
"links": {
  "link_prefix_max_depth": 16,
  "cycle": "error",
  "entry_anchor": "preserve",
  "external": "keep",
  "rewrite_entry_spaces": true,
  "report": true
}
```

| 字段 | 默认 | 取值 | 影响 |
|---|---|---|---|
| `link_prefix_max_depth` | 16 | 1–16 | 目标上限；当前读取硬上限 5 |
| `cycle` | `error` | `error`/`break` | 目标要求报告；当前无 visited set |
| `entry_anchor` | `preserve` | `preserve`/`strip` | 目标；当前渲染会丢 `#anchor` |
| `external` | `keep` | `keep`/`drop` | 外链默认保留；渲染仍受 CSP |
| `rewrite_entry_spaces` | true | bool | 对应 `fix_entry_links` 的去空格 |
| `report` | true | bool | 断链/环/超深计数 |

## 六、阶段 6：资源

```json
"resources": {
  "mdd": "all_volumes",
  "case_insensitive": true,
  "missing": "placeholder",
  "placeholder": "〔资源缺失〕",
  "copy_to_output": false,
  "report": true
}
```

| 字段 | 默认 | 取值 | 影响 |
|---|---|---|---|
| `mdd` | `all_volumes` | `all_volumes`/`first`/`none` | 多分卷查找；`none` 时缺失必须报告 |
| `case_insensitive` | true | bool | 与当前查找一致 |
| `missing` | `placeholder` | `placeholder`/`keep`/`drop` | 当前渲染是 404；占位为目标 |
| `placeholder` | `〔资源缺失〕` | 短文本 | 不得包含版权正文 |
| `copy_to_output` | false | bool | MDD 体积大；默认不复制 |
| `report` | true | bool | 缺失资源计数/清单 |

## 七、阶段 7：HTML

```json
"html": {
  "mode": "strict",
  "drop_scripts": true,
  "strip_event_attrs": true,
  "allow_tags": ["a","b","i","u","ruby","rt","rp","span","div","p","br","hr","img","audio","video","source","table","tr","td","th","ul","ol","li","style"],
  "allow_attrs": ["href","src","srcset","poster","style","class","id","title","alt","width","height","colspan","rowspan"],
  "scope_css": true,
  "external": false
}
```

| 字段 | 默认 | 取值 | 影响 |
|---|---|---|---|
| `mode` | `strict` | `strict`/`compat`/`off` | 当前渲染严格/兼容；`off` 不应默认 |
| `drop_scripts` | true | bool | 严格模式必须 true |
| `strip_event_attrs` | true | bool | 移除 `on*` |
| `allow_tags` | 标记集合 | 数组 | 目标 allowlist；当前是 denylist |
| `allow_attrs` | 标记集合 | 数组 | 目标 allowlist；`style` 的作用域需隔离 |
| `scope_css` | true | bool | iframe 隔离/前缀；当前 iframe |
| `external` | false | bool | 外部资源默认关；仅 https |

## 八、阶段 8：校验

```json
"validation": {
  "require_headword": true,
  "require_body": false,
  "min_body_chars": 0,
  "sample_size": 120,
  "link_reachability_sample": 200,
  "max_error_rate": 0.01
}
```

| 字段 | 默认 | 取值 | 影响 |
|---|---|---|---|
| `require_headword` | true | bool | 空 key 失败 |
| `require_body` | false | bool | 是否要求正文非空（别名例外） |
| `min_body_chars` | 0 | int | 过短正文告警阈值 |
| `sample_size` | 120 | 1–1000 | 抽样对比 |
| `link_reachability_sample` | 200 | 0–1000 | 链接可达率抽样 |
| `max_error_rate` | 0.01 | 0–1 | 超过则校验失败 |

## 九、阶段 9–10：导出与报告

```json
"export": {
  "mdx_version": "2.0",
  "encoding": "UTF-8",
  "compression": "zlib",
  "jsonl": false,
  "csv": false,
  "copy_css": true
},
"report": {
  "path": "reports/<dictionary-name>.json",
  "include_samples": false,
  "include_key_samples": false
}
```

| 字段 | 默认 | 取值 | 影响 |
|---|---|---|---|
| `mdx_version` | `2.0` | `1.2`/`2.0` | writer 当前只支持这两个；v3 输入降级 |
| `encoding` | `UTF-8` | `UTF-8`/`GBK`/`BIG5`/`UTF-16` | writer 支持范围 |
| `compression` | `zlib` | `zlib`/`none`/`lzo` | LZO 需依赖；当前修复默认 writer |
| `jsonl`/`csv` | false | bool | 目标快照；当前无统一导出 CLI |
| `copy_css` | true | bool | 修复复制 CSS + manifest，不默认复制 MDD |
| `report.include_samples` | false | bool | 默认不写正文/样例 |

## 十、三份完整样例（脱敏，不含正文/路径）

### 10.1 Wikitionary 派生（开放许可证，内联样式/深色媒体）

```json
{
  "version": 1,
  "dictionary": {"name": "wiktionary-derived", "license": "CC-BY-SA-4.0", "redistribute": true, "trusted": false},
  "skip": ["resources"],
  "load": {"reader": "mdict-utils", "allow_partial": false},
  "encoding": {"source": "header", "target": "utf-8", "strip_bom": true, "normalization": "NFC", "errors": "strict", "confidence_floor": 0.98},
  "keys": {"trim": true, "collapse_whitespace": false, "case": "preserve", "normalization": "NFC", "store_original": true, "index_normalization": "NFKC_hiragana_casefold"},
  "dedupe": {"strategy": "keep_all", "report_collisions": true, "max_samples": 20, "require_human_review_above": 1000},
  "links": {"link_prefix_max_depth": 16, "cycle": "error", "entry_anchor": "preserve", "external": "keep", "rewrite_entry_spaces": true, "report": true},
  "resources": {"mdd": "none", "case_insensitive": true, "missing": "keep", "placeholder": "〔资源缺失〕", "copy_to_output": false, "report": true},
  "html": {"mode": "strict", "drop_scripts": true, "strip_event_attrs": true, "allow_tags": ["a","b","i","u","ruby","rt","rp","span","div","p","br","hr","img","table","tr","td","th","ul","ol","li","style"], "allow_attrs": ["href","src","srcset","poster","style","class","id","title"], "scope_css": true, "external": false},
  "validation": {"require_headword": true, "require_body": false, "min_body_chars": 0, "sample_size": 120, "link_reachability_sample": 200, "max_error_rate": 0.01},
  "export": {"mdx_version": "2.0", "encoding": "UTF-8", "compression": "zlib", "jsonl": true, "csv": false, "copy_css": true},
  "report": {"path": "reports/wiktionary-derived.json", "include_samples": false, "include_key_samples": false}
}
```

### 10.2 JMdict / Jitendex 派生（无 MDD，重复 key 需保留）

```json
{
  "version": 1,
  "dictionary": {"name": "jmdict-derived", "license": "CC-BY-SA-4.0", "redistribute": true, "trusted": false},
  "skip": ["resources"],
  "load": {"reader": "mdict-utils", "allow_partial": false},
  "encoding": {"source": "header", "target": "utf-8", "strip_bom": true, "normalization": "NFC", "errors": "strict", "confidence_floor": 0.98},
  "keys": {"trim": true, "collapse_whitespace": false, "case": "preserve", "normalization": "NFC", "store_original": true, "index_normalization": "NFKC_hiragana_casefold"},
  "dedupe": {"strategy": "keep_all", "report_collisions": true, "max_samples": 20, "require_human_review_above": 1000},
  "links": {"link_prefix_max_depth": 16, "cycle": "error", "entry_anchor": "preserve", "external": "keep", "rewrite_entry_spaces": true, "report": true},
  "resources": {"mdd": "none", "case_insensitive": true, "missing": "keep", "placeholder": "〔资源缺失〕", "copy_to_output": false, "report": true},
  "html": {"mode": "strict", "drop_scripts": true, "strip_event_attrs": true, "allow_tags": ["a","b","i","u","ruby","rt","rp","span","div","p","br","hr","img","audio","source","table","tr","td","th","ul","ol","li","style"], "allow_attrs": ["href","src","srcset","poster","style","class","id","title","alt"], "scope_css": true, "external": false},
  "validation": {"require_headword": true, "require_body": false, "min_body_chars": 0, "sample_size": 120, "link_reachability_sample": 200, "max_error_rate": 0.01},
  "export": {"mdx_version": "2.0", "encoding": "UTF-8", "compression": "zlib", "jsonl": true, "csv": false, "copy_css": true},
  "report": {"path": "reports/jmdict-derived.json", "include_samples": false, "include_key_samples": false}
}
```

### 10.3 商业日语词典（大辞林4；禁止再分发）

```json
{
  "version": 1,
  "dictionary": {"name": "commercial-ja-ja", "license": "commercial", "redistribute": false, "trusted": false},
  "skip": [],
  "load": {"reader": "mdict-utils", "allow_partial": false},
  "encoding": {"source": "header", "target": "utf-8", "strip_bom": true, "normalization": "NFC", "errors": "strict", "confidence_floor": 0.98},
  "keys": {"trim": true, "collapse_whitespace": false, "case": "preserve", "normalization": "NFC", "store_original": true, "index_normalization": "NFKC_hiragana_casefold"},
  "dedupe": {"strategy": "first", "report_collisions": true, "max_samples": 20, "require_human_review_above": 1000},
  "links": {"link_prefix_max_depth": 16, "cycle": "error", "entry_anchor": "strip", "external": "keep", "rewrite_entry_spaces": true, "report": true},
  "resources": {"mdd": "all_volumes", "case_insensitive": true, "missing": "placeholder", "placeholder": "〔资源缺失〕", "copy_to_output": false, "report": true},
  "html": {"mode": "strict", "drop_scripts": true, "strip_event_attrs": true, "allow_tags": ["a","b","i","u","ruby","rt","rp","span","div","p","br","hr","img","audio","video","source","table","tr","td","th","ul","ol","li","style"], "allow_attrs": ["href","src","srcset","poster","style","class","id","title","alt","width","height","colspan","rowspan"], "scope_css": true, "external": false},
  "validation": {"require_headword": true, "require_body": false, "min_body_chars": 0, "sample_size": 120, "link_reachability_sample": 200, "max_error_rate": 0.01},
  "export": {"mdx_version": "2.0", "encoding": "UTF-8", "compression": "zlib", "jsonl": false, "csv": false, "copy_css": true},
  "report": {"path": "reports/commercial-ja-ja.json", "include_samples": false, "include_key_samples": false}
}
```

> 商业样例只用于本地合法研究；`redistribute=false` 是硬门，任何导出/分享前必须人工复核许可证。不要把这三个样例称为“已跑通完整管线”的证明。

## 十一、配置校验与“只改配置跑通第三本”

配置校验（目标 runner；当前可人工按表检查）：

```bash
python - <<'PY'
import json
cfg = json.load(open("configs/<name>.json", encoding="utf-8"))
assert cfg["version"] == 1
assert isinstance(cfg["dictionary"]["redistribute"], bool)
assert cfg["load"]["reader"] in {"mdict-utils", "pyglossary"}
assert cfg["dedupe"]["strategy"] in {"first", "longest", "concat", "keep_all"}
assert cfg["html"]["mode"] in {"strict", "compat", "off"}
assert cfg["links"]["link_prefix_max_depth"] <= 16
print("config shape ok")
PY
```

“第三本词典”验收（目标 runner 尚未实现，先按此清单人工执行）：

1. 选一本未参与 A/B 设计的词典 C（格式/内容不同）；
2. 只新增 `configs/C.json`，不修改 `cleaning-pipeline` 代码；
3. 运行 `python -m touitsu clean --config configs/C.json "<MDX_PATH>"`（**规划命令**）；
4. 检查报告：阶段 8 通过；阶段 10 有 C 的计数/错误；失败原因是配置可表达的；
5. 如果必须改代码才能跑通，说明管线仍不够泛化，不要用“特殊词典”绕过。

在 `clean` runner 落地前，本条只能标记为**未验收**；当前可执行的是 `repair-cmd` 的局部子集。诚实记录比假装通过更重要。
