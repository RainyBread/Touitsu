# MDX 修复手册（症状 → 诊断 → 修复 → 验证）

> 更新：2026-11-28 ｜ 状态：可直接执行的条目与明确边界；不支持项不提供“自动修复”
> 关联：[format-notes.md](format-notes.md)、[dictionary-profiles.md](dictionary-profiles.md)、[verification.md](verification.md)

- **省了谁的一步**：省掉从零写一次性脚本、或在错误层级反复试错的一步。
- **表达什么关系**：每个 `R-xx` 都是一个可复现的因果链；修复前必须有诊断证据，修复后必须有可复制验证。
- **不读的代价**：可能把加密/版本/LZO/链环问题当成“HTML 脏”去重写，导致输出看似成功但内容已损坏。

> 通用约定：`<MDX_PATH>`、`<OUTPUT_MDX>` 是占位符；所有命令在仓库根目录、已 `pip install -e .` 的 venv 中运行。修复只写新文件，源文件只读。**先备份**；商业词典遵守许可证，禁止再分发。

## R-01 版本或 header 不受支持

**症状**：打开即 `struct.error`/`Unknown block type`/`GeneratedByEngineVersion` 为 `4.x` 或空；条目数明显不对；`mdict-utils` 把未知版本当 v3 读取。

**诊断**

```bash
python - <<'PY'
from mdict_utils.base.readmdict import MDX
m = MDX("<MDX_PATH>")
h = m.header
for k in ("GeneratedByEngineVersion", "RequiredEngineVersion", "Encoding", "Encrypted"):
    print(k, "=", h.get(k.encode(), b"").decode("latin1", "replace"))
print("entries", len(m))
PY
```

预期：`1.2`/`2.0`/`3.0`，`entries > 0`。若版本未知，**停手**，不要跑 `repair-cmd`。

**修复**

- `3.0`：确认已安装 `xxhash`（v3 UUID 加密派生需要）；仍失败则按 unsupported 记录。
- `4.x`/商业变体：使用厂商/授权工具处理；Touitsu 不猜测块布局。把结果记入画像的“已知问题”，不要写成“已支持”。
- 不要用 `python -O` 绕过 assert；那会把校验失败变成静默读错。

**验证**

```bash
python -m touitsu diagnose "<MDX_PATH>"
```

预期：能给出可读 JSON；若仍抛异常，保留错误文本，停止修复。

**当前边界**：结构上支持 v1/v2/v3 的读取；不承诺 4.x；v3 写入仍降级到 v2。

## R-02 编码误判

**症状**：标题/词头乱码、替换字符 `�`、key 与查询对不上；header `Encoding=GBK/GB2312`，实际混入非法字节；UTF-16 无 BOM。

**诊断**

```bash
python - <<'PY'
from mdict_utils.base.readmdict import MDX
m = MDX("<MDX_PATH>")
print("header encoding =", m.header.get(b"Encoding", b"").decode("latin1", "replace"))
print("reader encoding =", m._encoding)
print("entries =", len(m))
# 只统计 key 数量，不打印正文
print("keys =", len(m.keys()))
PY
```

预期：reader encoding 与 header 一致（GBK/GB2312 通常映射到 GB18030；v3 强制 UTF-8）。如果 key 数量正常但显示乱码，先做抽样比对，不要直接重打包。

**修复**

- 优先用正确的读取编码；修复输出由 writer 以 UTF-8/GBK 重新编码，**不要把乱码字符串当原文写回**。
- 当前 `repair-cmd` 不提供编码选择参数；编码不明时先停手，记录为 unsupported/待样本。
- UTF-16 无 BOM 的启发式判定置信度低时，必须抽样人工确认；无法确认就不自动转换。

**验证**

```bash
python -m touitsu search "<KNOWN_KEY>" "<OUTPUT_MDX>" --index-dir data/index
python -m touitsu diagnose "<OUTPUT_MDX>"
```

预期：已知 key 能命中；输出中没有新的替换字符统计（当前工具不直接统计，需抽样文本比对）。

**当前边界**：读取层依赖 header/`mdict-utils`；没有独立的编码置信度分数，也没有 per-dictionary 编码覆盖配置。

## R-03 LZO 缺失

**症状**：`RuntimeError: LZO compression is not supported`；v1.2 或旧词典块压缩类型为 1。

**诊断**

```bash
python -c "import lzo; print('lzo', getattr(lzo, '__version__', 'unknown'))"
python - <<'PY'
from mdict_utils.base.readmdict import MDX
m = MDX("<MDX_PATH>")
print("version", m._version, "entries", len(m))
PY
```

**修复**

```bash
pip install python-lzo
```

Windows 无可用 wheel 时，构建工具链可能失败；这是环境问题，不要用“无压缩”猜测替代。仍失败则标注 unsupported，保留原始文件。

**验证**

```bash
python - <<'PY'
from mdict_utils.base.readmdict import MDX
m = MDX("<MDX_PATH>")
print(len(m), "entries")
PY
```

预期：不再抛 LZO 错误；条目数可读。

**当前边界**：`python-lzo` 是可选依赖，`start.bat` 不安装；缺失时明确报错，不自动降级。

## R-04 需要密码或 DRM

**症状**：`Encrypted=1`/`Yes`；读取器需要 key/passcode；`Salsa20` 相关错误；只能由厂商阅读器打开。

**诊断**

```bash
python - <<'PY'
from mdict_utils.base.readmdict import MDX
m = MDX("<MDX_PATH>")
print("encrypted =", m.header.get(b"Encrypted", b"?").decode("latin1", "replace"))
print("encrypt_flag =", m._encrypt)
PY
```

**修复**

- Touitsu 不提供密码/DRM 绕过，也没有密码输入 UI；这属于 **unsupported**。
- 仅在合法授权范围内用厂商工具导出；导出物仍需遵守许可证（商业词典通常禁止再分发）。
- `Encrypted=2` 只是 key info 加密标志，不代表可以合法再分发，也不保证所有保护都能读。

**验证**

- 不应产生输出文件；在画像中记 `unsupported`，并记录错误类型（不记录密钥/令牌）。
- 若已用授权工具导出，重新按 R-01/R-02 诊断，不得直接把“能打开”当“合规”。

**当前边界**：不支持 passcode 参数、不绕过 DRM；商业词典标记“禁止再分发”。

## R-05 截断或块校验失败

**症状**：`AssertionError`、`zlib.error`、`struct.error`、只能读到前一部分条目；文件传输中断/磁盘错误后出现。

**诊断**

```bash
python - <<'PY'
import hashlib, sys
p = "<MDX_PATH>"
h = hashlib.sha256()
with open(p, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
print("sha256", h.hexdigest())
PY
python -m touitsu diagnose "<MDX_PATH>"
```

**修复**

- 重新从原始来源复制/下载，校验 SHA-256；不要试图用“跳过损坏块/猜测长度”恢复正文。
- 当前没有 partial recovery；损坏文件应标记 unsupported，保留源文件供取证。
- 绝不能用 `python -O` 关闭校验。

**验证**

```bash
python -m touitsu diagnose "<MDX_PATH>"
```

预期：完整读取并输出 JSON；若仍异常，停止，不上传损坏样本到仓库（只记录错误类型/哈希）。

**当前边界**：`mdict-utils` 的 assert 是完整性检查；Touitsu 没有内置修复损坏块的能力。

## R-06 重复 key

**症状**：同一词头出现多张卡片/多条记录；修复后 `entries_before != entries_after`；索引 `record` 数与唯一 key 数不一致。

**诊断**

```bash
python -m touitsu diagnose "<MDX_PATH>"
```

看 `duplicate_keys` 与 `findings`。只读索引碰撞统计（不打印正文）：

```bash
python - <<'PY'
import sqlite3
from touitsu.core.mdxio import index_path_for, legacy_index_path_for
# 从 catalog 取路径的示例；实际可用 python -m touitsu diagnose 替代
p = "<INDEX_DB_PATH>"
con = sqlite3.connect(f"file:{p}?mode=ro", uri=True)
print("records", con.execute("select count(*) from keys").fetchone()[0])
print("dup_keys", con.execute(
    "select count(*) from (select key from keys group by key having count(*)>1)"
).fetchone()[0])
con.close()
PY
```

**修复**

- 先决定策略并用报告记录：`first`（当前修复默认，保留第一条）/ `longest` / `concat` / `keep_all`。**不要默认为“删重复”**。
- 当前 `repair-cmd` 的 `load_entries()` 保留第一条，写回时合并，并在重打包 warning 中使用 pre-dedupe 计数；`diagnose_dictionary` 报告 duplicate_keys。
- 高重复率词典（如本地观测的 13 万级重复 key）必须抽样人工核对，再决定策略；不要批量静默合并。

**验证**

```bash
python -m touitsu repair-cmd "<MDX_PATH>" --ops fix_entry_links --output-dir data/repair
python -m touitsu diagnose "<OUTPUT_MDX>"
python -m touitsu search "<KNOWN_WORD>" "<OUTPUT_MDX>" --index-dir data/index
```

预期：diagnose 的 `duplicate_keys` 下降；抽样查询仍能返回预期正文；manifest/warning 说明合并策略。

**当前边界**：配置化的四种去重策略是目标契约；当前可执行的是 first + 重打包合并。

## R-07 `@@@LINK` 链断裂或成环

**症状**：查询别名空白、跳转后回到原处、链末端没有正文；诊断中出现 `@@@LINK` 但目标不存在。

**诊断**（只统计数量，不打印正文）

```bash
python - <<'PY'
import re
from touitsu.core.mdxio import LazyMDict
r = LazyMDict("<MDX_PATH>")
keys = set(r.keys())
links = 0; missing = 0; max_depth = 0
for i, key in enumerate(r.keys()):
    if i % 7:  # 抽样；要全量时去掉
        continue
    body = (r.get_html(key) or [""])[0].strip()
    if not body.startswith("@@@LINK="):
        continue
    links += 1
    target = body[len("@@@LINK="):].strip()
    seen = set()
    depth = 0
    while target.startswith("@@@LINK=") or target not in keys:
        if target in seen or depth >= 16:
            break
        seen.add(target)
        if target not in keys:
            missing += 1
            break
        target = r.get_html(target)[0].strip()[len("@@@LINK="):].strip()
        depth += 1
    max_depth = max(max_depth, depth)
print({"sampled_links": links, "missing_targets": missing, "max_depth_seen": max_depth})
PY
```

**修复**

- 目标存在：保持/规范化 `@@@LINK=` 目标；不要在别名 record 上叠加正文。
- 目标缺失：补目标词条，或把别名改为直接 key；不能伪造释义。
- 环：报告并中断该链（目标契约：visited set + 深度 ≤16）；当前读取器 `_resolve_link` 的硬上限是 **5**，超过返回原链接，不做环检测。

**验证**

```bash
python -m touitsu search "<ALIAS_KEY>" "<OUTPUT_MDX>" --index-dir data/index
```

预期：返回目标正文而非 `@@@LINK=`/空白；失败时明确未解析原因。

**当前边界**：读取层不自动改写源文件；修复不提供链环自动中断/重写 CLI；不要声称“自动修复所有链”。

## R-08 `entry://` 链接空格与锚点

**症状**：`entry:// 猫 ` 带首尾空格；点击无反应；`#anchor` 丢失；诊断 `entry_links_with_spaces > 0` / `dead_entry_links > 0`。

**诊断**

```bash
python -m touitsu diagnose "<MDX_PATH>"
```

预期：`entry_links_with_spaces` 与 `dead_entry_links` 分开计数；samples 只用于定位，不复制正文。

**修复**

```bash
python -m touitsu repair-cmd "<MDX_PATH>" \
  --ops fix_entry_links \
  --output-dir data/repair
```

当前行为：

- 首尾空白**无条件 trim**；能解析到 key/别名则改写；目标缺失时也会去空格，并计入 `unresolved`。
- 不伪造目标、不删除正文；结果摘要区分已修复/未修复。
- **锚点 `#...` 当前在渲染重写中被丢弃**（`entry://key#anchor` → `data-entry=key`）；修复手册不承诺锚点定位。

**验证**

```bash
python -m touitsu diagnose "<OUTPUT_MDX>"
```

预期：`entry_links_with_spaces` 降为 0（或明确列出未修复）；`dead_entry_links` 若仍存在，结果/警告必须保留，不能报“全部修复”。

**当前边界**：别名化/去空格已实现；锚点保留是目标契约，不是现状。

## R-09 Key 规范化

**症状**：假名/全半角/大小写/首尾空白导致 key 不命中；同一视觉词出现多个 key；索引 `key_norm` 与 `key` 不一致。

**诊断**

```bash
python - <<'PY'
from touitsu.core.japanese import norm_key
for s in ["  猫 ", "ネコ", "ＡＢＣ", "abc"]:
    print(repr(s), "->", repr(norm_key(s)))
PY
```

预期：NFKC、片假名→平假名、casefold、strip。注意它是 **NFKC**，会改变全半角；不是只做 NFC。

**修复**

- 原始 key 永远保留；规范化只用于索引/查询列。不要用 `norm_key` 直接覆盖导出词头。
- 按词典选择大小写策略：英文/罗马字可 fold；日文汉字/假名通常保留。
- 当前没有 per-dictionary 配置；目标契约见 `keys.*`（[cleaning-config-schema.md](cleaning-config-schema.md)）。当前修复不提供批量 key 重写。

**验证**

```bash
python -m touitsu search "ネコ" "<MDX_PATH>" --index-dir data/index
python -m touitsu prefix "ねこ" "<MDX_PATH>" --index-dir data/index --limit 5
```

预期：查询命中；原始 key 在输出中仍保持可读形态。

**当前边界**：全局 `norm_key` 已实现；per-dictionary 规范化未实现。

## R-10 HTML 主动内容

**症状**：词典正文含 `<script>`/`onerror`/`javascript:`；严格模式不执行；兼容模式需要显式确认；内容卡片样式可能受影响。

**诊断**

```bash
python - <<'PY'
from touitsu.core.compat import inspect_compatibility
r = inspect_compatibility("<MDX_PATH>", sample=120)
print([(i["type"], i["count"]) for i in r["issues"]])
PY
```

或本地 API：

```bash
curl -s "http://127.0.0.1:8765/api/compat/<DICT_ID>"
```

**修复**

- **默认严格**：iframe sandbox + CSP + 正则 denylist，剥离脚本/事件/`javascript:`；这不是完整 allowlist。
- 只有可信词典才在设置中开兼容模式或单词典 override；开启前确认风险。
- `repair-cmd` 本身不重写 HTML 正文；不要把它当 HTML sanitizer。目标白名单清洗见管线契约。

**验证**

- 浏览器：iframe `sandbox="allow-scripts"`（无 `allow-same-origin`），恶意 `<script>` 不执行；父页无词典 HTML `innerHTML`。
- `compat` 计数只说明风险样本，不证明全部安全。

**当前边界**：denylist + sandbox/CSP 已实现；完整 allowlist/属性白名单是目标。

## R-11 资源缺失或 MDD 映射失败

**症状**：图片/音频破图或 404；`compat` 有 `img/audio` 计数；MDD 分卷/大小写/路径不一致。

**诊断**

```bash
python - <<'PY'
from touitsu.core.compat import inspect_compatibility
print(inspect_compatibility("<MDX_PATH>", sample=120)["issues"])
PY
```

```bash
curl -s -o /dev/null -w "%{http_code}\n" \
  "http://127.0.0.1:8765/api/resource/<DICT_ID>?name=<RESOURCE_NAME>"
```

**修复**

- 确认 `.mdd` 与 `.mdx` 同名/分卷（`<stem>.mdd`、`<stem>.1.mdd`…），资源名大小写/斜杠按实际文件；Touitsu 查找大小写不敏感但不创造文件。
- 当前缺失资源返回 404/破图，**没有统一占位图/报告**；目标配置 `resources.missing=placeholder|drop|keep`。
- `repair-cmd` 默认不复制 MDD（体积），只复制 CSS + manifest；不要把“修复输出”误当完整可分发词典。

**验证**

- 查询含资源的样本，Network 中 `/api/resource/...` 为 200，图片/音频可加载。
- `compat` 的计数与资源报告抽样一致；缺失项必须能列出。

<a id="r-12-cssmdd-css-与多-css"></a>
## R-12 CSS、MDD CSS 与多 CSS

**症状**：样式全丢/只应用一个 CSS；MDD 内 CSS 不生效；`url(font)` 404；`<link>` 被删除或重复注入。

**诊断**

```bash
python - <<'PY'
from touitsu.core.compat import inspect_compatibility
r = inspect_compatibility("<MDX_PATH>", sample=120)
print([(i["type"], i["count"]) for i in r["issues"]])
PY
python -m touitsu ls --catalog-db data/catalog.db
```

**修复**

- 当前 `rewrite_html` 保留可解析 stylesheet `<link>`、多 CSS、MDD CSS，并重写 `url()`/`@import`；没有可解析 link 时按确定顺序注入 CSS。
- 修复输出复制同目录 CSS + manifest；MDD 不默认复制。CSS 在 MDD 中时，输出目录必须另带对应 MDD 或资源导出。
- 外部资源默认关闭；仅在设置放行 https。

**验证**

- 查询样本，iframe 内 computed style 生效；Network CSS/字体 200；无重复 `<link>`。
- `python -m touitsu diagnose "<OUTPUT_MDX>"` 与源诊断对比，CSS 相关 warning 应可解释。

## R-13 空词条

**症状**：诊断 `empty_entries > 0`；条目存在但正文为空；`@@@LINK=` 别名不应被误删。

**修复**

```bash
python -m touitsu repair-cmd "<MDX_PATH>" \
  --ops fix_entry_links,drop_empty \
  --output-dir data/repair
```

**验证**

```bash
python -m touitsu diagnose "<OUTPUT_MDX>"
```

预期：`empty_entries` 降为 0；别名条目仍保留；条目数变化与 `drop_empty` stats 一致。

## R-14 修复输出降级/重复合并/StyleSheet 丢失

**症状**：修复成功但输出是 MDict 2.0；v3 样式/StyleSheet/substyle 丢失；重复 key 合并；MDD 未复制；导入后显示异常。

**诊断**：查看修复结果 `warnings`/manifest；源文件 SHA-256 前后不变；输出 SHA-256 另行记录。

**修复/边界**

- `repair-cmd` 使用默认 `max_entries=350000` 预检；大辞林4 等百万级词典会被拒绝。需要 API `POST /api/jobs/repair/{id}` 的 `allow_large=true`（UI 尚未提供确认）或先拆分；不要绕过预检。
- 当前 writer 只支持 `1.2`/`2.0`，v3 输入降级；StyleSheet 可能丢失。
- 输出不默认复制 MDD；需要资源时手工带 MDD/CSS，或使用目标资源管线。
- 修复结果必须重新 `diagnose` + 抽样查询，不能仅凭“生成新 mdx”就导入。

**验证**

```bash
python -m touitsu diagnose "<OUTPUT_MDX>"
python -m touitsu search "<KNOWN_WORD>" "<OUTPUT_MDX>" --index-dir data/index
```

预期：warning 与输出行为一致；源文件哈希不变；抽样正文/链接可读。
