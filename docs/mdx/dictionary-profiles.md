# 词典特征画像

> 更新：2026-11-28 ｜ 状态：画像样本（本地观测 + 上游说明）；计数会随词典版本变化
> 关联：[format-notes.md](format-notes.md)、[repair-playbook.md](repair-playbook.md)、[cleaning-config-schema.md](cleaning-config-schema.md)

- **省了谁的一步**：省掉“拿到一本新 MDX 先猜它属于哪类坑”的一步；先看画像，再选修复条目与配置。
- **表达什么关系**：把“格式特征 / key 特征 / 内容特征 / 已知问题”映射到配置项；画像不是广告页。
- **不读的代价**：容易把商业词典的 DRM/许可证问题当成技术清洗问题，或把高重复率词典的合并策略用错。

## 一、读数口径

- **本地观测**：`data/catalog.db` 与派生索引的只读统计；`记录数` 是索引中的 record 数，`重复 key` 是同一 key 出现 >1 次的 key 数，不是唯一词条数。
- **内容特征**：`compat.inspect_compatibility(sample=120)` 的抽样计数；不是全量，不能外推为“每一条都如此”。
- **不记录**：本机绝对路径、词条正文、例句、释义、token、哈希外的定位信息。
- **许可证**：只写上游公开声明与保守判断；再分发前必须复核上游 LICENSE/NOTICE。商业词典一律标注“禁止再分发”，本文档不提供绕过 DRM 的方法。

## 二、总表

| 词典 | 许可证 / 可商用 | 来源 | 格式特征 | key / 内容特征 | 已知问题 / 修复条目 |
|---|---|---|---|---|---|
| ECDICT | MIT（代码/汇编数据；上游数据源混合，再分发复核） / 是（附复核） | `skywind3000/ECDICT` | 上游 CSV/SQLite；MDX 为社区转换，视转换器 | 英中；英文词条/短语；大小写与短语空格敏感 | 转换器差异、数据源归属；[R-09](repair-playbook.md#r-09-key-规范化)、[R-10](repair-playbook.md#r-10-html-主动内容) |
| Jitendex | CC BY-SA 4.0 / 是（署名 + 同许可证） | JMdict/EDRDG 派生 | 上游发布多种格式；MDX 需实测 | 日英；例句/音频/链接多；HTML 复杂 | 归属/同许可证；示例音频/外链缺失；[R-11](repair-playbook.md#r-11-资源缺失或-mdd-映射失败) |
| CC-CEDICT | CC BY-SA 4.0 / 是（署名 + 同许可证） | `cc-cedict.org` | 上游文本；MDX 视转换器 | 中英；繁体/简体/拼音；多音字 | 多音字与拼音 key；许可证；[R-09](repair-playbook.md#r-09-key-规范化) |
| Wiktionary 派生 | CC BY-SA 4.0 / GFDL（附条件） / 是（附条件） | Wiktionary dumps/社区转换 | 视转换器；常见 v2 UTF-8 | 多语言；模板化 HTML、内联样式、深色媒体 | 模板/外链/脚本残留；[R-10](repair-playbook.md#r-10-html-主动内容) |
| JMdict / EDICT 派生 | CC BY-SA 4.0 / 是（署名 + 同许可证） | EDRDG | 常见 v2 UTF-8；也可能 v3 | 日英；汉字/假名 key；重复 key 常见 | 归属；重复与读音；[R-06](repair-playbook.md#r-06-重复-key) |
| Tuttle（商业） | **商业，禁止再分发** / 否 | 商业出版 | 待合法样本；可能加密/专用 key | 日英/英日；排版复杂 | **不要尝试绕过 DRM**；只在授权范围内使用 |
| 大辞林4 | 商业，禁止再分发 / 否 | 商业出版 | v2 UTF-8；`Encrypted=No`；CSS×1 + MDD×1 | 1,086,308 records；重复 key 39,651 | 超大词典、重复 key；[R-06](repair-playbook.md#r-06-重复-key)、[R-05](repair-playbook.md#r-05-截断或块校验失败) |
| 大修館 明鏡国語辞典［第三版］ | 商业，禁止再分发 / 否 | 商业出版 | v2 UTF-8；CSS×2 + MDD×1 | 403,495 records；重复 key 18,523；图片/外字 SVG | 同词多读音、重复卡片；CSS/MDD；[R-06](repair-playbook.md#r-06-重复-key)、[R-12](repair-playbook.md#r-12-cssmdd-css-与多-css) |
| 広辞苑6 | 商业，禁止再分发 / 否 | 商业出版 | v2 UTF-8；`Encrypted=2`；CSS×1 + MDD×1 | 649,415 records；重复 key 4,979；图片 | key info 加密标志；商业限制；[R-04](repair-playbook.md#r-04-需要密码或-drm)、[R-11](repair-playbook.md#r-11-资源缺失或-mdd-映射失败) |
| 日本語大シソーラス第2版 | 商业，禁止再分发 / 否 | 商业出版 | v2 UTF-8；`Encrypted=2`；CSS×1，无 MDD | 625,609 records；重复 key 131,459 | 极高重复率；合并策略必须先报告；[R-06](repair-playbook.md#r-06-重复-key) |
| NHK日本語発音アクセント辞書 | 商业，禁止再分发 / 否 | 商业出版 | v2 UTF-8；`Encrypted=2`；CSS×1 + MDD×1 | 281,729 records；重复 key 15,788；抽样全部含图片 | 音调/图片；[R-11](repair-playbook.md#r-11-资源缺失或-mdd-映射失败) |
| 新明解アクセント 第2版 | 商业，禁止再分发 / 否 | 商业出版 | v2 UTF-8；CSS×1 + MDD×1 | 196,919 records；重复 key 0；抽样 38/120 含内联样式 | 内联样式与音调；[R-10](repair-playbook.md#r-10-html-主动内容) |
| 漢検漢字辞典v2 | 商业，禁止再分发 / 否 | 商业出版 | v2 UTF-8；CSS×2 + MDD×1 | 198,246 records；重复 key 12,547；图片 | 汉字多音/多记录；[R-06](repair-playbook.md#r-06-重复-key) |
| 日本語NET JLPT文法解説まとめ | 来源网站，再分发需确认 / 待复核 | 网站整理 | v2 UTF-8；`Encrypted=2`；CSS×1，无 MDD | 1,259 records；重复 key 100；外部 CSS + PNG | 小样本、重复 key；[R-06](repair-playbook.md#r-06-重复-key) |
| Wikitionary（本地样本） | CC BY-SA / GFDL，附条件 / 是（附条件） | Wiktionary 派生 | v2 UTF-8；`Encrypted=No`；无 CSS/MDD | 175,022 records；重复 key 0；抽样内含内联样式 + 深色媒体 | 模板 HTML、深色媒体；[R-10](repair-playbook.md#r-10-html-主动内容) |
| KDJCV | 待复核 / 待复核 | 本地观测，来源待补 | v2 UTF-8；`Encrypted=2`；CSS×1，无 MDD | 11,512 records；重复 key 0 | 来源/许可证待确认；[R-01](repair-playbook.md#r-01-版本或-header-不受支持) |
| vvlexicon | 待复核 / 待复核 | 本地观测，来源待补 | v2 UTF-8；CSS×1 + MDD×1 | 22,715 records；重复 key 2,123 | 重复 key；[R-06](repair-playbook.md#r-06-重复-key) |

> 本地计数来自 2026-11-28 的索引快照，仅用于画像；不要把它当发布承诺或词典质量排名。

## 三、逐本展开

### ECDICT

- **格式**：上游是 CSV/SQLite，不是 MDX；社区 MDX 的 header/压缩取决于转换器。先按 `<Encoding>` 与 version 检查，不要假设 UTF-8。
- **key**：英文词条、短语、派生形；大小写与短语空格需配置，不宜全局 casefold。
- **内容**：释义/词性/考试标签/频率字段；HTML 通常较轻，但转换器可能引入模板。
- **配置落点**：`keys.case=preserve`（或英文专用 `fold`）、`keys.collapse_ws=true`、`html.mode=strict`。
- **许可证**：MIT（汇编）；上游数据源混合，商业再分发前复核 NOTICE。

### Jitendex

- **格式**：上游多格式发布；若使用 MDX 转换，先记录 version/encoding/是否含 MDD。
- **key**：日文汉字/假名/英文索引；重复 key 与读音需报告。
- **内容**：例句、音频、链接、格式化 HTML 较多；严格模式可能影响交互，但默认安全优先。
- **配置落点**：`links.external=keep`、`resources.missing=placeholder`、`html.mode=strict`（需要交互才用 `compat`）。
- **许可证**：CC BY-SA 4.0；必须署名并以相同许可证共享派生数据。

### CC-CEDICT

- **格式**：上游文本；MDX 转换器可能把繁体/简体/拼音放在不同 key。
- **key**：多音字、拼音空格、繁体/简体；`norm_key` 的 NFKC 可能改变拼音大小写/全半角，需按词典配置。
- **内容**：中英释义较结构化；一般无 MDD。
- **配置落点**：`keys.case=preserve`、`keys.nfc=true`、`dedupe.strategy=first`。
- **许可证**：CC BY-SA 4.0；署名 + 同许可证。

### Wiktionary 派生

- **格式**：转换器差异大；可能 v2 UTF-8，也可能带内联样式/深色媒体。
- **key**：多语言、模板标题、重定向；重复 key 与 `@@@LINK` 都常见。
- **内容**：模板化 HTML、外链、内联 `<style>`；严格模式剥离脚本/事件，但模板可能影响排版。
- **配置落点**：`html.mode=strict`、`links.link_depth=16`、`resources.missing=placeholder`。
- **许可证**：CC BY-SA 4.0 / GFDL；保留归属与同许可证。

### JMdict / EDICT 派生

- **格式**：常见 v2 UTF-8；也可能 v3。先诊断 version/encoding。
- **key**：汉字/假名/罗马字；重复 key 常见（同词多读音/多义项）。
- **内容**：结构化释义、交叉引用、例句；通常无 MDD。
- **配置落点**：`dedupe.strategy=keep_all` 或 `concat`（需报告），`links.entry_anchors=preserve`（目标契约）。
- **许可证**：CC BY-SA 4.0；按 EDRDG 要求署名。

### Tuttle（商业）

- **格式**：未在仓库分发；不要用未授权样本做格式推测。
- **key/内容**：商业排版与音频资源可能受 DRM/专用 key 保护。
- **配置落点**：仅使用合法授权副本；`unsupported` 时不运行清洗，记录人工处理。
- **许可证**：商业，**禁止再分发**；本文档不提供绕过 DRM 的步骤。

### 大辞林4 / 明鏡 / 広辞苑6 / 日本語大シソーラス / NHK / 新明解 / 漢検

这些是本地观测到的商业日语词典，共同特征：

- v2 UTF-8；部分 `Encrypted=2`（key info 加密标志），不代表可以再分发。
- 记录数从 19 万到 108 万；重复 key 从 0 到 13 万；修复前必须先出碰撞报告。
- 内容常见图片、外字 SVG、CSS×2、MDD；样式/资源问题用 [R-11](repair-playbook.md#r-11-资源缺失或-mdd-映射失败)/[R-12](repair-playbook.md#r-12-cssmdd-css-与多-css)。
- 画像只用于读取与兼容性测试；商业词典正文不得进入测试快照或仓库。

#### 大辞林4

- 1,086,308 records、重复 key 39,651；v2 UTF-8、CSS×1 + MDD×1。最大风险是修复预检（35 万条上限）与重复合并；必须先抽样决定策略。

#### 明鏡国語辞典［第三版］

- 403,495 records、重复 key 18,523；CSS×2 + MDD×1；抽样含图片/外字 SVG。`猫` 等多读音词会表现为同 key 多条记录；用 R-06 报告，不要按“卡片数=词典数”推断。

#### 広辞苑6

- 649,415 records、重复 key 4,979；`Encrypted=2`、CSS×1 + MDD×1。`Encrypted=2` 是 key info 标志，不等于允许再分发；不得尝试绕过 DRM。

#### 日本語大シソーラス第2版

- 625,609 records、重复 key 131,459；CSS×1、无 MDD。极高重复率必须先生成碰撞报告，再决定 first/longest/concat/keep_all；当前只可执行 first+合并。

#### NHK日本語発音アクセント辞書

- 281,729 records、重复 key 15,788；图片抽样 120/120。音调/图片资源与重复读音是主要风险；验证需同时看资源 200 与音调条。

#### 新明解アクセント 第2版

- 196,919 records、重复 key 0；抽样 38/120 含内联样式。内联样式需 iframe 隔离与作用域检查；不要把它当全局 CSS。

#### 漢検漢字辞典v2

- 198,246 records、重复 key 12,547；CSS×2 + MDD×1；抽样图片。多音/多记录汉字的合并需抽样人工核对。

#### 日本語NET JLPT文法解説まとめ

- 1,259 records、重复 key 100；外部 CSS + PNG；来源网站，再分发需确认。小样本适合作为格式/链接修复的首个回归样本。

#### Wikitionary（本地样本）

- 175,022 records、重复 key 0；内联样式/深色媒体抽样 120/120；无 CSS/MDD。严格模式会剥离脚本但保留模板排版风险；需要 CSS 作用域与主题隔离。

#### KDJCV / vvlexicon

- KDJCV：11,512 records、重复 key 0、`Encrypted=2`；vvlexicon：22,715 records、重复 key 2,123、CSS+MDD。来源/许可证待复核，暂不纳入开放配置样例。

### 日本語NET / Wikitionary / KDJCV / vvlexicon

- 日本語NET：小样本（1,259 records，100 重复 key），外部 CSS + PNG；来源网站，再分发需确认。
- Wikitionary：175,022 records，0 重复 key；抽样内联样式/深色媒体；开放许可证附条件。
- KDJCV/vvlexicon：本地观测来源待补；先做许可证与格式复核，再决定是否纳入配置样例。

## 四、画像到配置的映射

| 画像列 | 配置字段 |
|---|---|
| 格式特征：version/encoding/encrypted | `load.reader`, `encoding.*`, `links.link_depth` |
| key 特征：大小写/空白/重复率 | `keys.*`, `dedupe.*` |
| 内容特征：HTML/资源/链接 | `html.*`, `resources.*`, `links.*` |
| 已知问题 | `validation.*` 与对应 `R-xx` |
| 许可证/可商用 | `dictionary.license`, `dictionary.redistribute` |

具体默认值与三份完整样例见 [cleaning-config-schema.md](cleaning-config-schema.md)。

## 五、许可证来源（核实日期 2026-11-28）

- ECDICT: <https://github.com/skywind3000/ECDICT>
- Jitendex: <https://github.com/Jitendex/Jitendex>
- CC-CEDICT: <https://cc-cedict.org/>
- JMdict/EDRDG: <https://www.edrdg.org/edrdg/licence.html>
- Wiktionary: <https://en.wiktionary.org/>

再分发前请以上游最新 LICENSE/NOTICE 为准；本文不构成法律意见。
