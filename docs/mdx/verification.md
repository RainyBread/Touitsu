# 修复与清洗验证

> 更新：2026-11-28 ｜ 状态：可执行验证集；真实资产回归默认关闭
> 关联：[repair-playbook.md](repair-playbook.md)、[cleaning-pipeline.md](cleaning-pipeline.md)、[../acceptance.md](../acceptance.md)

- **省了谁的一步**：省掉“改完感觉可以”的一步；用计数、索引计划、抽样和固定快照证明行为变化。
- **表达什么关系**：每条 `R-xx` 修复 ↔ 一条可执行验证 ↔ 一个可观测指标（计数/计划/P95/可达率）。
- **不读的代价**：可能把“输出文件生成了”当成“修复成功”，或把商业词典/加密文件带进仓库。

> 命令约定：`<MDX_PATH>`、`<OUTPUT_MDX>`、`<DICT_ID>`、`<RESOURCE_NAME>` 为占位符；路径不写死。先激活已 `pip install -e .` 的 venv。

## 一、修复前后最小对照

```bash
# 1) 源文件只读指纹（分块读取，避免大文件爆内存）
python - <<'PY'
import hashlib, sys
p = "<MDX_PATH>"
h = hashlib.sha256()
with open(p, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
print("source_sha256", h.hexdigest())
PY

# 2) 诊断（记录 duplicate_keys / 空格 / 死链 / 空词条）
python -m touitsu diagnose "<MDX_PATH>" > before.json

# 3) 修复输出新文件（源文件不动）
python -m touitsu repair-cmd "<MDX_PATH>" \
  --ops fix_entry_links,drop_empty \
  --output-dir data/repair

# 4) 对输出再诊断
python -m touitsu diagnose "<OUTPUT_MDX>" > after.json
```

预期：`source_sha256` 在修复前后不变；`after.json` 的 `entry_links_with_spaces`/`empty_entries` 下降；`dead_entry_links` 若仍有，必须保留并在结果/警告中可见。

## 二、链接可达率与 `@@@LINK` 抽样

不打印正文，只输出计数：

```bash
python - <<'PY'
import re
from touitsu.core.mdxio import LazyMDict
r = LazyMDict("<MDX_PATH>")
keys = set(r.keys())
entry_links = dead = aliases = missing_alias = cycles = 0
for i, key in enumerate(r.keys()):
    if i % 7:  # 固定步进抽样；全量时去掉
        continue
    body = (r.get_html(key) or [""])[0]
    for m in re.finditer(r"""href=([\"'])entry://(.*?)\1""", body, re.I):
        entry_links += 1
        target = re.split(r"#", m.group(2), 1)[0].strip()
        if target not in keys:
            dead += 1
    if body.strip().startswith("@@@LINK="):
        aliases += 1
        target = body.strip()[len("@@@LINK="):].strip()
        seen = set()
        while target.startswith("@@@LINK=") or target not in keys:
            if target in seen:
                cycles += 1
                break
            seen.add(target)
            if target not in keys:
                missing_alias += 1
                break
            target = r.get_html(target)[0].strip()[len("@@@LINK="):].strip()
print({
    "sampled_entry_links": entry_links,
    "dead_entry_links": dead,
    "sampled_aliases": aliases,
    "missing_alias_targets": missing_alias,
    "alias_cycles": cycles,
})
PY
```

预期：修复后空格链接/死链计数不高于修复前；环/缺失目标必须在报告中出现，而不是被“成功”吞掉。当前读取器的 `@@@LINK` 深度硬上限是 5；若要验证 16 层目标契约，先实现 visited set。

## 三、重复 key 报告

```bash
python -m touitsu diagnose "<MDX_PATH>" | python -c "import json,sys; d=json.load(sys.stdin); print('duplicate_keys', d.get('duplicate_keys')); print([(f['id'],f['count']) for f in d['findings']])"
```

预期：`duplicate_keys` 与画像/索引统计同量级；修复后下降或保持（取决于策略）；不得在未报告的情况下静默改变总数。

目标策略验收（`first/longest/concat/keep_all`）在 `clean` runner 落地后执行；当前只能验证“first + 合并”的现有行为。

## 四、资源缺失与 MDD 映射

```bash
python - <<'PY'
from touitsu.core.compat import inspect_compatibility
r = inspect_compatibility("<MDX_PATH>", sample=120)
print([(i["type"], i["count"]) for i in r["issues"]])
PY
```

本地服务运行时：

```bash
curl -s -o /dev/null -w "%{http_code}\n" \
  "http://127.0.0.1:8765/api/resource/<DICT_ID>?name=<RESOURCE_NAME>"
```

预期：已知存在的资源 200；缺失资源 404 或按目标配置出现占位；`compat` 的图片/音频计数与抽样一致。当前没有统一缺失清单，不能声称“资源完整”。

## 五、索引计划与 P95（与 v2 第 6 节对齐）

### 5.1 `EXPLAIN QUERY PLAN`

```bash
python -m pytest tests/test_lookup_plans.py -q
```

预期：prefix/suffix 查询计划包含 `SEARCH`，不包含 `SCAN keys`；`key_rev`/`key_norm_rev` 索引存在。测试使用合成索引，不读取本机词典。

手工检查（只读）：

```bash
python - <<'PY'
import sqlite3
from touitsu.core.lookup import _PREFIX_SQL, _SUFFIX_REV_SQL
p = "<INDEX_DB_PATH>"
con = sqlite3.connect(f"file:{p}?mode=ro", uri=True)
for name, sql, args in [
    ("prefix", _PREFIX_SQL, ("あ", "あ\U0010FFFF", "あ", "あ\U0010FFFF", 20)),
    ("suffix", _SUFFIX_REV_SQL, ("こ", "こ\U0010FFFF", "こ", "こ\U0010FFFF", 20)),
]:
    print(name)
    for row in con.execute("EXPLAIN QUERY PLAN " + sql, args):
        print(" ", row[-1])
con.close()
PY
```

### 5.2 P95（热请求）

```bash
python - <<'PY'
import subprocess, time, statistics
url = "http://127.0.0.1:8765/api/lookup?q=%E3%81%82&mode=prefix"
xs = []
for _ in range(20):
    t = time.perf_counter()
    subprocess.run(["curl", "-s", "-o", "/dev/null", url], check=True)
    xs.append((time.perf_counter() - t) * 1000)
xs.sort()
p95 = xs[max(0, int(len(xs) * 0.95) - 1)]
print({"n": len(xs), "p50_ms": round(statistics.median(xs), 1), "p95_ms": round(p95, 1), "max_ms": round(max(xs), 1)})
PY
```

预期：热请求 P95 与 `docs/acceptance.md` 的基线比较；冷启动/首次组装单独记录，不混入热 P95。当前参考（31 部、prefix/suffix 每部 20 条）：prefix `あ` ≈0.34–0.39s，suffix `ねこ` ≈0.24–0.32s；首次冷启动可能显著更慢。

## 六、去重、HTML、CSS 的抽样人工对照

- **去重**：从碰撞报告取最多 5 个 key，分别在源/输出查一次，确认保留策略符合配置；不复制释义到文档/工单。
- **HTML**：严格模式下用含 `<script>`/`onerror` 的样本确认不执行；兼容模式需显式确认并记录风险。
- **CSS**：查询含外部 CSS/MDD CSS 的样本，检查 iframe 内实际生效、Network 200、无重复 `<link>`；CSS 名不同/大小写混用要单独抽样。

## 七、真实资产回归（默认关闭）

```bash
MDX_REAL_ASSETS=1 TOUITSU_DATA_DIR=data \
  python -m pytest tests/test_real_assets.py -q
```

- 只读真实资产；测试索引写到临时目录。
- 默认跳过；CI 不自动扫描本机 MDX。
- 兼容旧变量名 `TOUITSU_REAL_ASSETS=1`。

### 7.1 脱敏测试词快照

```bash
python scripts/refresh_test_words.py --catalog data/catalog.db
python scripts/refresh_test_words.py --check tests/data/test_words.json
```

- 快照只含词、script/长度桶/重复 key/匿名来源桶；不含路径、词典名、释义。
- 抽样使用确定性步进（固定顺序），不是随机抽样；若未来引入随机抽样，必须把 seed 写入快照元数据并在 CI 固定。
- 不用每次 pytest 扫描本机 MDX；刷新是显式动作。

预期：`--check` 输出 OK；`git diff` 只出现脱敏词表变化。

## 八、修复条目验收对照

| 修复 | 验证 |
|---|---|
| [R-01 版本](repair-playbook.md#r-01-版本或-header-不受支持) | header 命令 + `diagnose` 失败即停 |
| [R-02 编码](repair-playbook.md#r-02-编码误判) | header/reader encoding + 已知 key 查询 |
| [R-03 LZO](repair-playbook.md#r-03-lzo-缺失) | `import lzo` + 条目数 |
| [R-04 加密](repair-playbook.md#r-04-需要密码或-drm) | 明确 unsupported，不生成输出 |
| [R-05 截断](repair-playbook.md#r-05-截断或块校验失败) | SHA-256 + `diagnose` |
| [R-06 重复](repair-playbook.md#r-06-重复-key) | duplicate_keys + 抽样查询 |
| [R-07 链](repair-playbook.md#r-07-link-链断裂或成环) | 抽样计数 + 别名查询 |
| [R-08 entry](repair-playbook.md#r-08-entry-链接空格与锚点) | 修复前后 `entry_links_with_spaces` |
| [R-09 key](repair-playbook.md#r-09-key-规范化) | `norm_key` + search/prefix |
| [R-10 HTML](repair-playbook.md#r-10-html-主动内容) | iframe sandbox/CSP + compat 计数 |
| [R-11 资源](repair-playbook.md#r-11-资源缺失或-mdd-映射失败) | `/api/resource` 状态码 + compat |
| [R-12 CSS](repair-playbook.md#r-12-cssmdd-css-与多-css) | computed style/Network + diagnose |
| [R-13 空词条](repair-playbook.md#r-13-空词条) | `empty_entries` 前后 |
| [R-14 输出降级](repair-playbook.md#r-14-修复输出降级重复合并stylesheet-丢失) | warnings/manifest + 源 SHA |

## 九、失败判据（必须明确）

- 版本不支持 / 加密需要 key / LZO 缺失 / 链环 / 截断：**失败或 unsupported**，不是“自动修复成功”。
- 输出生成但有 warning（v3→v2、重复合并、MDD 未复制）：报告必须保留；导入前重新诊断。
- 真实资产回归未开启时，不能把合成样本通过当成真实词典兼容性通过。
