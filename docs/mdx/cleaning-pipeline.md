# 泛化清洗管线（固定阶段）

> 更新：2026-11-28 ｜ 状态：阶段契约 + 当前可执行子集；不是“所有阶段已实现”的声明
> 关联：[cleaning-config-schema.md](cleaning-config-schema.md)、[repair-playbook.md](repair-playbook.md)、[verification.md](verification.md)

- **省了谁的一步**：省掉为每本词典复制一段清洗脚本的一步；新增词典优先改配置，而不是改代码。
- **表达什么关系**：把单点修复（R-xx）组织成固定顺序的阶段；阶段可跳过，不可乱序、不可隐式改语义。
- **不读的代价**：容易在错误的阶段修错东西（例如先清 HTML 再去重，导致碰撞报告对不上），也容易把未实现阶段写成已支持。

## 一、固定阶段

```text
1 加载 → 2 解码/规范化 → 3 key 规范化 → 4 去重 → 5 链接解析
→ 6 资源解析 → 7 HTML 清洗 → 8 校验 → 9 导出 → 10 报告
```

| # | 阶段 | 输入 → 输出 | 失败策略 | 当前实现 |
|---|---|---|---|---|
| 1 | 加载 | `<MDX_PATH>` → header + key list + record reader | 版本/header/块校验失败：**停手**，不猜 | `mdxio.LazyMDict`（mdict-utils） |
| 2 | 解码/规范化 | 原始字节 → 统一 UTF-8 文本；去 BOM；NFC/NFKC | 编码置信度低：报告并停手；不静默替换 | 读取层按 header 解码；`norm_key` 用 NFKC；无独立置信度 |
| 3 | key 规范化 | 原 key + 规范化副本 | 配置非法：拒绝整份配置 | `norm_key` 全局；无 per-dictionary 配置 |
| 4 | 去重 | record 列表 → 记录 + 碰撞报告 | 策略未明确：只报告，不删 | `diagnose` 报告；`repair` first + 合并；策略配置为目标 |
| 5 | 链接解析 | `@@@LINK`/`entry://`/外链 → 可达链接 + 断链报告 | 环/超深/缺目标：明确报错，不伪造 | 读取层 `@@@LINK` 深度 5；`fix_entry_links` 去空格/别名；无环检测 |
| 6 | 资源解析 | `img/audio/video/source/style` → MDD/文件路径 + 缺失报告 | 缺失：占位或保留 404，必须在报告计数 | 渲染层重写 + 404；无占位/汇总报告 |
| 7 | HTML 清洗 | 正文 HTML → 安全 HTML | 不可识别标签：按配置丢弃/保留并报告 | 渲染时 sandbox/CSP + 正则 denylist；无 Python allowlist 清洗 |
| 8 | 校验 | 输出条目 → 必填字段、链接可达率、抽样对比 | 不达标：不导出/标失败 | `diagnose` + `verify_repair` 子集 |
| 9 | 导出 | 结构化 entries → 新 MDX/JSONL/CSV + 索引 | 写入失败：删除临时文件，保留源 | `repair-cmd` 新 MDX；无 JSONL/CSV |
| 10 | 报告 | 统计/警告/抽样 → manifest/JSON | 报告写失败：任务失败，不静默 | repair manifest + diagnose JSON；无统一报告 |

## 二、阶段之间的硬约束

1. **先诊断后修复**：阶段 2–7 的任何配置都必须先能通过阶段 1 与阶段 8 的最小校验。
2. **源文件只读**：所有阶段只读源 MDX/MDD；输出到新目录，失败保留源。
3. **原始 key 不可丢**：规范化只生成索引/查询副本；导出保留原 key（目标配置可显式覆盖）。
4. **报告先于删除**：去重/资源缺失/链接断链先出计数，再由配置决定是否删除/占位。
5. **脚本不硬编码词典**：词典差异只能进配置；管线代码不得出现“如果是某本词典就…”的分支。
6. **失败要可操作**：版本/加密/LZO/环/缺失依赖必须给出错误类型与下一步，而不是 `skip`。

## 三、当前可执行子集（与 v2 第 6 节对齐）

```bash
# 1–4/8/9/10 的现有子集：加载 + first 去重 + 链接/空词条修复 + 新 MDX + manifest
python -m touitsu diagnose "<MDX_PATH>"
python -m touitsu repair-cmd "<MDX_PATH>" \
  --ops fix_entry_links,drop_empty \
  --output-dir data/repair

# 5 的读取侧 + 8 的抽样：查询/诊断
python -m touitsu search "<WORD>" "<MDX_PATH>" --index-dir data/index
python -m touitsu prefix "<PREFIX>" "<MDX_PATH>" --index-dir data/index --limit 20
```

API/渲染子集：

```bash
curl -s "http://127.0.0.1:8765/api/compat/<DICT_ID>"
curl -s -o /dev/null -w "%{http_code}\n" \
  "http://127.0.0.1:8765/api/resource/<DICT_ID>?name=<RESOURCE_NAME>"
```

## 四、当前与目标的差距（不得混写）

| 能力 | 当前 | 目标契约 |
|---|---|---|
| 统一 `clean` CLI | 无 | `python -m touitsu clean --config <CONFIG> <MDX_PATH>` |
| 去重策略 | first + 合并 | first/longest/concat/keep_all + 碰撞报告 |
| `@@@LINK` 环检测 | 深度 5，环会停但不报告 | visited set + 深度 ≤16 + 环报告 |
| HTML allowlist | 渲染时 denylist | `html.allow_tags` + 属性白名单 + 作用域 CSS |
| 资源占位/报告 | 404 | placeholder/drop/keep + 缺失清单 |
| JSONL/CSV 导出 | 无 | 与 MDX 同源的快照 |
| 配置驱动第三本 | 无 runner | 只改配置跑通并通过校验 |

> 结论：**当前可执行的是“诊断 + 链接/空词条修复 + 索引/查询验证”子集**；完整管线是下一阶段实现契约，不要在发布说明中写成已完成。

## 五、阶段 1 的读取器选择

- **主路径**：`mdict-utils`（与当前运行时一致，支持 v1/v2/v3 读取、LZO 可选、zlib）。
- **诊断对照**：`pyglossary` 可在独立 venv 中尝试；仅用于对比“同一 MDX 的 key/record 数、编码、链接解析差异”，不作为运行时依赖。
- 对照结果只记录差异类型与计数，不复制正文；若两者结果不同，以能通过 R-01/R-05 诊断的一方为准，并记录版本/编码。

## 六、管线验收（配置泛化的判断）

1. 选择 A/B 两本已知词典写配置并跑通；
2. 选择**未参与设计**的第三本词典 C（格式/内容特征不同），只新增配置，不改管线代码；
3. 阶段 8 校验通过；阶段 10 报告包含 C 的统计/错误计数；
4. 若 C 失败，失败原因必须是配置可表达的（例如 `unsupported`/`missing_dependency`/`link_cycle`），而不是需要改代码。

当前没有 `clean` runner，因此这条验收是**目标契约**；不要用 `repair-cmd` 的局部成功冒充完整管线验收。配置字段见 [cleaning-config-schema.md](cleaning-config-schema.md)。
