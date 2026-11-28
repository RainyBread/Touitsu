# 收录度与真实语料词频

> 更新：2026-11-28 ｜ 状态：语料导入/参考/可选排序已实现；语料不随仓库分发
> 关联：[search-experience.md](search-experience.md)、[api.md](api.md)、[open-questions.md](open-questions.md)

- **省了谁的一步**：常用词优先不必靠人工拖词典，也不用把语料数据硬编码进前端。
- **表达什么关系**：`收录度` = 多少部已启用词典包含该词头；`语料词频` = 用户导入语料中的次数/排名。两者是不同事实，不能混成一个数字。
- **不读的代价**：容易把收录度误当语料词频，或让一次重建收录度索引覆盖用户导入的语料。

## 一、数据模型

`data/frequency.db` 中有两个互不覆盖的表：

| 表 | 字段 | 来源 |
|---|---|---|
| `freq` | `word_norm`, `dict_count` | 词典键索引聚合；重建时刷新 |
| `corpus` | `word_norm`, `count`, `rank`, `source` | 用户导入；重建收录度时保留 |
| `meta` | `built_at`, `total_dicts`, `words`, `corpus_source`, `corpus_updated_at` | 状态 |

- 键统一经 `norm_key` 规范化（NFKC、片假名→平假名、casefold、去空白）。
- 同一词在语料中多次出现时 count 相加，rank 取最小值。
- 没有提供 rank 时按 count 降序补排名；显式 rank 优先。
- 同 source 再次导入时替换该 source 的行，不会累积旧数据。

## 二、导入格式

推荐 TSV：

```tsv
word	count	rank
猫	100	1
犬	50	2
```

也支持：

- CSV 带表头：`word,count,rank`、`term,frequency`、`headword` 等字段别名；
- JSONL/JSON：`{"word":"猫","count":100,"rank":1}`，或数组/`{"entries":[...]}`；
- 纯文本：`word<TAB>count[<TAB>rank]`，或空白分隔；单列时 count=1。

CLI：

```bash
touitsu corpus-import corpus.tsv --freq-db data/frequency.db --source my-corpus
```

API（异步 job）：

```text
POST /api/jobs/frequency/import
{"path": "corpus.tsv", "source": "my-corpus"}
```

设置 → 数据维护也提供路径输入与「导入语料词频」按钮。文件只读；不做联网下载。

## 三、显示与排序

- API `GET /api/ranking/frequency` 的每项新增：
  `corpus_count`、`corpus_rank`、`corpus_source`，以及顶层 `corpus` 状态。
- 候选参考条：有语料命中时显示 `#排名 · 次数`，否则回退 `N/M 部收录`。
- 设置 `ranking.frequency.corpus_sort=true` 后：
  - 候选在同一 kind 内按语料 rank/count 排序；
  - 前方/后方结果按语料 rank/count 排序；
  - 智能精确命中的 kind 顺序不变；无语料/无命中时保持原顺序。
- 收录度仍是默认回退，不因一次性语料导入而删除。

## 四、边界

- 仓库不附带语料，也不抓取网络语料；许可证由用户自行确认。
- 没有词形还原/分词统计；语料词头必须能被 `norm_key` 对应到现有词头，否则只是未被命中，不会被猜测。
- 排序只覆盖候选和头词结果，不改变正文 FTS 的 bm25 排序。
- 大语料导入当前是单事务 SQLite 写入；没有分批进度百分比，job 仍可取消（在导入开始/结束边界）。
- 不是语言模型词频，不代表语料库的统计显著性。

## 五、验收

```bash
PYTHONPATH=src python -m pytest -q tests/test_frequency.py tests/test_api.py
```

覆盖：收录度聚合、语料 TSV 导入/去重/rank、reference 字段、`rank_by_corpus` 稳定排序、重建收录度保留 corpus、API job 与状态。
