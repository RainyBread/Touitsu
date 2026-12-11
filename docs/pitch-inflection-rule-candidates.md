# 活用形音调规则候选表（人工审核门）

> 更新：2026-12-11 ｜ 状态：**待审核，尚未写入引擎**
> 目标：在 web / Edge / Flutter 三端补充并完善“变形”模式的音调标注。
> 规则来源优先级：本机《新明解日本語アクセント辞典 第2版》规则表/条目 > UniDic 字段 > 联网资料（仅佐证）。
> 本表只记录派生规则、词头/读音/核与来源编号；不包含词典正文、表格 HTML、音频或图片。审核通过前不得改 `pitch.js` / `pitch_engine.dart`。

## 0. 审核方法

逐条把 `状态` 改为 `approved` / `deferred` / `rejected` / `omitted`，并在 `备注` 写明理由。只有 `approved` 的规则才能进入实现；`deferred` 可后续补证据；`omitted` 不再追踪。

## 1. 候选规则

| ID | 形式 / 活用类 | 当前行为 | 建议规则 | 本地例证（词头/读音/核） | 本地来源 | UniDic 证据 | 外部佐证 | 风险 / 备注 | 状态 |
|---|---|---|---|---|---|---|---|---|---|---|
| IMP-01 | 平板动词命令形（五段/一段/サ変） | `A=0` 时保留 0 | `A>0` 保持 `A`；`A=0` 时取末拍 `N`；`する: しろ=N`，`せよ=N−1` | 泣け ナケ＼[2]；働け ハタラケ＼[4]；置け オケ＼[2]；浴びろ アビロ＼[3]；しろ シロ＼[2]；せよ セ＼ヨ[1] | `アクセント習得法則・41` 表1 命令形；条目 `ナク`/`ハタラク`/`オク`/`アビル`/`スル` | `cForm=命令形`；`cType=五段/一段/サ行変格`；`aType=0` | TUFS「動詞のアクセント」：命令形在规则表中；OJAD 可复核 | 低风险；首轮优先。需用 `surface≤lemma` 防止把「泣けよ」等融合形当裸命令形 | pending |
| IMP-02 | 有核动词命令形 | 保持 `A` | 保持 `A`（回归保护） | 読め ヨ＼メ[1]；見ろ ミ＼ロ[1]；起きろ オキ＼ロ[3] | rule 41 表1 命令形 | `aType>0` | OJAD/Wiktionary | 当前已正确；只补测试 | pending |
| VOL-01 | 意志形（う/よう、ましょう） | 已是 `N−1` | 保持 `N−1`（倒数第二拍） | なしとげよう[5]；書こう[2]；置こう[2]；食べよう[3]；しよう[2]；働こう[4]；浴びよう[3]；たすけましょう[5] | rule 41 表1 未然形；rule 83 表11/12 | `cForm=意志推量形`；`aType` 可为 0 或 >0 | CiNii「浮き上がり調」；OJAD；harumi | 当前已正确；只补回归测试。`aType` 缺失时仍按 `N−1`，是否保留为明确口径 | pending |
| CNT-01 | 单独连用形（平板五段/一段） | `A=0` 时 0 | 拟 `N`：泣き[2]、働き[4]、浴び[2]、食べ[2] | ナキ＼[2]；ハタラキ＼[4]；アビ＼[2]；タベ＼[2] | rule 41 表1 連用形 | `cForm=連用形-一般`，但 UniDic 常把单独形标成名词 | OJAD/Wiktionary | 中高风险：名词化/复合词误伤；仅在 `pos1=動詞` 且 corpus 统计后决定，可 deferred/omitted | pending |
| KUR-01 | カ変 来て/来た（音便形） | 来て[1] | 规则表给 きて[2]；来た需同表复核 | `{キ}（テ＼）[2]` | rule 41 表1 カ変連用形・音便形 | `cType=カ行変格`；`cForm=連用形-一般` + て | rule 41 | 涉及无声化（キ）和 `来た` 未定；建议先记录，暂不自动改 | pending |
| ADJ-01 | 形容词活用（高かった、美しくて等） | 近似“表层读音 + 词典形 A” | 待抽取 rule 52/84 表后逐条列 | 例待抽取；不先预设 | rule 52 表4；rule 84 表13 | `pos1=形容詞`；`cForm=連用形-促音便` 等 | OJAD | 工作量大；作为 Phase 2，审核后逐条决定，可暂不制作 | pending |
| AUX-01 | そうだ/ようだ/らしい/だろう/でしょう/みたい/まい/なさい/たがる | 多数保持当前核 | 逐个助动词按 rule 83/84 表抽取后决定 | 待抽取；不先预设 | rule 83 表11/12；rule 84 表13；rule 89 表14 | `pos1=助動詞`，`cType/cForm` | OJAD/三省堂 PDF | 中高风险，拆分逐条审核；可 deferred/omitted | pending |
| CMP-01 | 复合动词（rule 45） | 保守保留词典形 A | 按 rule 45 前部动词类型推导 | ナシトゲル（平板优先、[4] 变体）；カキヤム 等 | rule 45；条目 `ナシトゲル` | 复合动词 lemma/ aType；需识别前部动词 | rule 45 | 高复杂/易误伤，首轮建议 omitted，除非审核指定具体小类 | pending |
| ATYPE-01 | 多值 `aType` 优先序 | 取第一个数值 | 不全局重排；按词条/规则抽查后决定 | `用いる`：UniDic `3,0`，新明解首选 0；`取り扱う`：`0,5` 首选 0 | 条目 `用イル`/`取リ扱ウ`；rule 43/45 | `aType=3,0` / `0,5` | — | 数据质量项；不改动前先记录 | pending |
| UNK-01 | `aType` 缺失 | 普通形式不标；意志形仍 N−1 | 明确“意志形不依赖 A”的例外，其余保持不标 | 意志形规则见 VOL-01 | rule 41/83；现有文档 3.5 | `aType=*`/缺失 | — | 需人工确认是否保留意志形例外 | pending |

## 2. 首批建议

如果只批准低风险项，建议首批只做：

- `IMP-01`（平板命令形取末拍；含 `しろ`）
- `IMP-02` 的回归测试
- `VOL-01` 的回归测试与文档（不改算法）

`CNT-01`、`KUR-01`、`ADJ-01`、`AUX-01`、`CMP-01` 先不制作，等本轮审核或后续 corpus 统计。

## 3. 来源

本地：

- `E:\MyStorage\JapaneseDicts\mdicts\新明解日本語アクセント辞典 第2版\新明解アクセント 第2版.mdx`
  - rule 41（口語動詞の活用形，表1）
  - rule 83（動詞＋助動詞，表11/12）
  - rule 89（助動詞の活用形，表14）
  - rule 43/44/45/48/52/84
- `E:\MyStorage\JapaneseDicts\unidic-cwj-202512`：`cType`/`cForm`/`lemma`/`kanaBase`/`aType`；`aType` 是词典形核。

联网（可信度低于本地）：

- 三省堂《新明解日本語アクセント辞典 第2版》アクセント習得法則代表例： <https://dictionary.sanseido-publ.co.jp/wordpress/wp-content/themes/dictionaryandbeyond/pdf/ssd13468.pdf>
- TUFS「動詞のアクセント」： <http://www.tufs.ac.jp/st/personal/99/kawatsu/mgu/nihongo/accent_verb.pdf>
- CiNii「東京語話者に見られる文末の「浮き上がり調」について」： <https://cir.nii.ac.jp/crid/1050282677748674688>
- OJAD： <https://www.gavo.t.u-tokyo.ac.jp/ojad/>
- 意志形アクセント整理： <https://harumi.cc/grammar/verb/ikou/accent/>
- Wiktionary 成し遂げる： <https://zh.wiktionary.org/wiki/%E6%88%90%E3%81%97%E9%81%82%E3%81%92%E3%82%8B>

## 4. 审核后实现约束

- 只实现 `approved` 行；每行至少一个合成测试 token + 一个来源词例。
- web `web/lib/pitch.js` 为规范源；Flutter `pitch_engine.dart` 手工镜像；Edge 只使用 `edge-plugin/vendor/pitch.js` 同步副本。
- 不把新明解正文、表格 HTML、音频、图片写入仓库或测试。
- 每次规则变更同步更新 `docs/pitch-accent-inflection.md` 和 `docs/acceptance.md`。
