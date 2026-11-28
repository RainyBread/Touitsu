# MDX 格式要点与当前实现边界

> 更新：2026-11-28 ｜ 状态：格式说明 + 当前实现边界；不代表已支持全部变体
> 关联：[README.md](README.md)、[repair-playbook.md](repair-playbook.md)、[../mdx-support.md](../mdx-support.md)

- **省了谁的一步**：省掉“先猜格式、再猜损坏点”的一步；先确认版本/编码/压缩/加密，再谈清洗。
- **表达什么关系**：文件结构（header → key block → record block）决定哪些问题能在读取层解决，哪些必须明确报错。
- **不读的代价**：把版本/加密/LZO 问题当成 HTML 脏数据去“修”，会把损坏写进新文件，或误删合法内容。

> 事实基线：Touitsu 的读取依赖 `mdict-utils`（`readmdict.py`/`writemdict.py`）；下文标注“当前”时，指本仓库现有代码行为，而不是 MDX 规范的无限承诺。

## 一、总体布局

一个 MDX 文件由以下部分组成：

```text
[4 bytes header_size, big-endian]
[header bytes, UTF-16LE, 以 00 00 结尾]
[4 bytes adler32 of header, little-endian]
[key section]        # v1/v2: 计数 + key block info + key blocks
[record section]     # 记录块
```

- 路径一律用 `<MDX_PATH>`/`<OUTPUT_MDX>` 占位；不要把这些占位符替换成本机私有路径后提交文档。
- `record` 的偏移由 key block 的 key_id 指向；不要把“词条数”误当成“文件行数”。

## 二、Header

### 2.1 字段

| 字段 | 说明 | 常见陷阱 |
|---|---|---|
| `<Title>` / `<Description>` | 词典标题/描述 | 文件编码与正文字符集不一致时，标题可能先乱码 |
| `<Encoding>` | `UTF-8` / `UTF-16` / `GBK` / `GB2312` / `BIG5` 等 | `GBK`/`GB2312` 在读取层通常升级为 `GB18030`；不代表正文没有非法字节 |
| `Encrypted` | `No` / `Yes` / 数字标志 | `2` 常表示 key info 加密（可由读取器处理）；`1` 或需要用户 key/passcode 时不可当作“普通词典” |
| `GeneratedByEngineVersion` | `1.2` / `2.0` / `3.0`（部分商业变体更高） | 本仓库不承诺 4.x 商业变体；未知版本必须明确报错/停手 |
| `RequiredEngineVersion` | 生成器要求的最低引擎 | 高于当前支持范围时不要猜测解析 |
| `<StyleSheet>` | MDict 数字样式：每 3 行一组（编号/开始标签/结束标签） | 修复输出为 MDict 2.0 时可能丢失；不要把 StyleSheet 当成普通 CSS |
| `UUID` | MDict 3.0 的加密派生来源 | v3 加密块需要 xxhash；缺失依赖时明确报错 |

### 2.2 Header 编码陷阱

- header 文本按 **UTF-16LE** 读取；以 `00 00` 结尾。
- header 的 adler32 是 **little-endian**；key/record 块内校验通常是 **big-endian**。混用会让“看起来能打开”的文件在块校验处失败。
- `<Encoding>` 是**正文/key** 的编码，不是 header 的编码。
- 读取层对非法字节常用 `errors="ignore"`/`replace`；这会让“能打开”不等于“内容正确”。修复前必须抽样比对，并记录 warning。

### 2.3 诊断命令（只读，不打印正文）

```bash
python - <<'PY'
from mdict_utils.base.readmdict import MDX
m = MDX("<MDX_PATH>")
h = m.header
def s(k):
    return h.get(k.encode(), b"").decode("latin1", "replace")
print({
    "version": s("GeneratedByEngineVersion"),
    "required": s("RequiredEngineVersion"),
    "encoding": s("Encoding"),
    "encrypted": s("Encrypted"),
    "has_stylesheet": bool(h.get(b"StyleSheet")),
    "entries": len(m),
    "read_encoding": m._encoding,
    "encrypt_flag": m._encrypt,
})
PY
```

预期：能看到 version/encoding/encrypted/entries。若这里已经抛 `UnicodeDecodeError`、`AssertionError` 或 `struct.error`，先按 [R-01](repair-playbook.md#r-01-版本或-header-不受支持)/[R-05](repair-playbook.md#r-05-截断或块校验失败) 处理，不要直接跑修复。

## 三、Key / Record Block（v1 / v2）

### 3.1 v1 与 v2 的数字宽度

| 版本 | 数字宽度 | 计数区 |
|---|---:|---|
| < 2.0 | 4 bytes | `num_key_blocks, num_entries, key_block_info_size, key_block_size` |
| ≥ 2.0 | 8 bytes | 额外包含 `key_block_info_decomp_size`，并有 4-byte adler32 |

- v1 的 key block info 不压缩；v2 的 key block info 以 `02 00 00 00` 开头，随后 4-byte adler32 + zlib 数据。
- key block 本身按块压缩；块头低 4 位是压缩类型，高 4 位是加密类型，见第四节。
- key 文本以 `\x00` 结尾；`UTF-16` 用 `\x00\x00` 分隔，宽度按 2 字节计算。
- `key_id` 指向 record 的累计偏移，不是“第几条”。

### 3.2 当前读取行为

- `LazyMDict` 在初始化时解析 header 与 key list，不一次性解压全部 record；适合百万级词条。
- 重复 key 会保留多个 span；`get_html(key)` 返回全部记录；`get_resource` 只取第一个匹配（MDD 资源通常不应重复）。
- 截断/块大小不一致会抛异常；当前没有“猜长度继续”的恢复逻辑。

## 四、MDict 3.0 的块布局

v3 不再使用 v1/v2 的“计数 + key block info”布局，而是顺序块：

| 块类型 | 含义 |
|---|---|
| `0x01000000` | record data |
| `0x02000000` | record index |
| `0x03000000` | key data |
| `0x04000000` | key index |

- v3 强制 UTF-8；块头仍包含压缩/加密标志与 adler32。
- 若 header 有 `UUID`，加密 key 由 UUID 两半的 xxhash64 派生；缺少 `xxhash` 时读取器会明确失败。
- **当前边界**：Touitsu 没有为 4.x 商业变体写专用解析器；`mdict-utils` 若把未知版本当 v3 读取，可能出现错误结果。修复前必须记录版本并做抽样；不支持就停手，不要用“修复”掩盖。

## 五、压缩与加密

### 5.1 块头

```text
block[0:4]  little-endian info:
  bits 0..3   compression: 0=none, 1=LZO, 2=zlib
  bits 4..7   encryption: 0=none, 1=fast XOR, 2=Salsa20
  bits 8..15  encryption_size
block[4:8]  adler32 (big-endian)
block[8:]   payload
```

- **zlib**：最常见；payload 以 `0x78` 开头是强提示，但不能只靠首字节判断。
- **LZO**：需要可选依赖 `python-lzo`；缺失时读取器报 `LZO compression is not supported`。不要把它描述成“自动降级”。
- **none**：低 4 位为 0；仍要做长度/校验检查。

### 5.2 `Encrypted` 的三种现实

| header 值 | 常见含义 | 当前处理 |
|---|---|---|
| `No` / 缺省 | 不加密 | 正常读取 |
| `2` | key info 加密（常见于“禁止导出文本”的商业词典） | `mdict-utils` 可用内置 fast/Salsa 路径读取一部分；仍可能受其它保护影响 |
| `Yes` / `1` | record 加密，通常需要生成器 key/passcode | **不作为已支持能力**；没有 key 时明确失败 |

- 不要把“能打开”当成“可再分发”；商业词典的许可证优先于技术可读性。
- 当前 API 不提供密码输入；需要专用阅读器/DRM 的词典应在画像中标注 `unsupported`。

## 六、`@@@LINK=` 重定向

- record 以 `@@@LINK=` 开头时，值是目标 key；读取层可跟随到目标正文。
- 当前 `lookup._resolve_link` 的深度上限是 **5**；超过后返回原始链接文本，不继续解析。目标不存在时也返回原始链接。
- **没有显式 visited set**：环 A→B→A 会因深度上限停下，但不是“检测并报告环”。修复/诊断时应把环、超深、末端缺失分别计入报告。
- 建议目标契约：最大深度 ≤16 + visited set；当前 5 是保守实现，不要把它写成 16。
- 语义：`@@@LINK=` 是别名/重定向，不是正文内容；修复时不要把它当普通 HTML 清洗。

## 七、`entry://` 链接与锚点

- `entry://<key>` 是词典内部跳转；当前渲染重写会把 `entry://` 目标写入 `data-entry`，由父页处理跳查。
- 当前重写会 **丢弃 `#anchor`**（`split("#")[0]`）；锚点定位尚不支持。文档和验收必须写明这个限制。
- `entry:// 猫 `（前后空格）是真实存在的坏链接；修复算子先 trim，再尝试别名/直接 key。
- 目标 key 不存在时，当前修复会“去掉空格但不伪造目标”，并在 `stats.unresolved` 中计数；不自动删除正文或伪造词条。
- 不要把“链接含空格”简单等同“死链”；两者分别计数，见 [R-08](repair-playbook.md#r-08-entry-链接空格与锚点)。

## 八、重复 key

- MDX 允许同一 key 对应多条 record（常见于多读音、多版本释义、转换器重复写入）。
- 当前索引表 `keys(key, key_norm, idx, key_rev, key_norm_rev, PRIMARY KEY(key, idx))` 保留重复；查询返回 `DISTINCT key`，正文读取返回该 key 的全部记录。
- 当前 `repair.load_entries()` 对重复 key **保留第一条**，写回时自然合并；`diagnose_dictionary` 会报告 `duplicate_keys` 数量，`repair_dictionary` 在重打包 warning 中使用该数量（本轮已修正 pre-dedupe 计数）。
- 目标契约提供 `dedupe.strategy = first | longest | concat | keep_all`；当前可执行的只有“first + 重打包合并”，不要声称支持四种策略。

## 九、Key 规范化与大小写

- 当前 `japanese.norm_key()`：NFKC（不是仅 NFC）、片假名→平假名、`casefold()`、首尾 `strip()`。
- 这适合“假名/大小写/全半角不敏感”的查词，但会改变 key 的原始形态；导出时必须保留原 key，索引只存规范化列。
- 大小写策略应按词典配置：英文/罗马字词典可折叠，日文汉字/假名词典通常保留。当前实现是全局规范化，不做 per-dictionary override；这是目标配置项。
- 连续空白折叠、首尾空白策略当前没有独立配置；修复前用报告统计，不要静默批量改写。

## 十、HTML、CSS 与资源

- 词典正文是任意 HTML；当前渲染在 iframe 中隔离，严格模式用 sandbox + CSP + 正则 denylist 剥离 `<script>`/`on*=`/`javascript:` 等，**不是完整 allowlist**。兼容模式才放行脚本，且需显式确认。
- 当前 `rewrite_html` 会重写 `img/srcset/poster/audio/video/source/style/style=` 和 `entry://`/`sound://`；外部 CSS/MDD CSS 也重写 `url()`/`@import`。
- 当前资源缺失会得到 404/破图，没有统一的占位图与“缺失资源报告”；`compat` 只抽样统计图片/音频/SVG/内联样式/深色媒体/webfont。
- MDD 资源按路径大小写不敏感查找，支持分卷；但同名/多卷/缺失仍需抽样验证。
- **不要把 HTML denylist 写成 allowlist**；目标配置见 [cleaning-config-schema.md](cleaning-config-schema.md) 的 `html.mode/allow_tags`。

## 十一、截断、损坏与 `python -O`

- `mdict-utils` 用 `assert` 检查 header/块 adler32；`python -O` 会移除这些检查，导致静默读错。Touitsu 明确不建议 `python -O`。
- 截断/压缩长度不符通常表现为 `struct.error`、`AssertionError`、`zlib.error` 或空结果；当前没有 partial recovery。
- 先备份源文件；在副本上诊断；修复输出必须是新文件，源文件只读。

## 十二、相关修复条目

| 格式点 | 修复条目 |
|---|---|
| 未知版本/4.x/header 异常 | [R-01](repair-playbook.md#r-01-版本或-header-不受支持) |
| 编码/解码 | [R-02](repair-playbook.md#r-02-编码误判) |
| LZO | [R-03](repair-playbook.md#r-03-lzo-缺失) |
| 加密/passcode | [R-04](repair-playbook.md#r-04-需要密码或-drm) |
| 截断/校验 | [R-05](repair-playbook.md#r-05-截断或块校验失败) |
| 重复 key | [R-06](repair-playbook.md#r-06-重复-key) |
| `@@@LINK` | [R-07](repair-playbook.md#r-07-link-链断裂或成环) |
| `entry://` | [R-08](repair-playbook.md#r-08-entry-链接空格与锚点) |
| key 规范化 | [R-09](repair-playbook.md#r-09-key-规范化) |
| HTML | [R-10](repair-playbook.md#r-10-html-主动内容) |
| 资源 | [R-11](repair-playbook.md#r-11-资源缺失或-mdd-映射失败) |
| CSS | [R-12](repair-playbook.md#r-12-cssmdd-css-与多-css) |
