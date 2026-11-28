# 释义正文检索（FTS5）

> 更新：2026-11-28 ｜ 状态：首版已实现（懒建、不阻塞普通查词）
> 关联：[search-experience.md](search-experience.md)、[api.md](api.md)、[operation-logic.md](operation-logic.md)

- **省了谁的一步**：找「某个说法在哪本词典的释义里出现过」时，不用先猜词头或逐本打开。
- **表达什么关系**：正文命中仍是“词条结果”，不是独立的文档列表；点击结果回到词条卡片。
- **不读的代价**：容易把 FTS 和「智能」词头匹配混成一个模式，导致慢查询拖垮主路径。

## 一、边界

- 「智能」只查词头/读音/活用，不搜正文；「正文」是独立模式，开启后走 `/api/search/content`。
- 正文索引是**每本词典独立的 SQLite FTS5 DB**：`data/index/<dict_id>.content.db`，不写入 `.keys.db`。
- 不在查询请求里即时建索引；未建立/已过期时返回 `missing_index`，由用户点击建立，走 job。
- 普通查词、候选、读音索引、收录度都不读取正文索引；正文索引缺失不会影响它们。

## 二、索引与查询

- 表：`entries_fts(key UNINDEXED, body, tokenize='trigram')`。
- 建索引时读取每个唯一 key 的全部记录，`<hr>` 连接，去 HTML 后写入；`@@@LINK` 重定向不单独建正文。
- 3 字及以上使用 FTS5 trigram 子串匹配；1–2 字使用有界 `LIKE` 回退，并在结果里标记 `short_query=true`（中文/日文短词可用，但会慢一些）。
- `snippet` 只返回转义后的文本 + `<mark>`；不会把词典原始 HTML 注入父页面。
- 源 MDX 的 mtime/size/path 存在 `meta`；变化后索引标记 stale，不会静默返回旧正文。

## 三、API / UI

```text
GET  /api/content/status
POST /api/jobs/content       {"ids": ["..."]?}
GET  /api/search/content?q=&tags=&groups=&dicts=&limit=5
```

`/api/search/content` 返回：

```json
{
  "results": [{"dict_id":"…","key":"…","html":"…","content_snippet":"…<mark>…</mark>…"}],
  "missing_index": [{"dict_id":"…","name":"…"}],
  "short_query": false,
  "errors": []
}
```

UI：

- 匹配模式新增「正文」。
- 有结果时在卡片头部下方显示命中片段；结果仍是普通词条卡片。
- 缺失索引显示在搜索控制台的提示条，按钮「建立正文索引」启动 job；完成后自动重跑当前查询。
- 设置 → 数据维护显示正文索引就绪数，并提供「建立正文索引」。

## 四、验收

```bash
PYTHONPATH=src python -m pytest -q tests/test_content.py tests/test_content_api.py
```

覆盖：缺索引报 missing、构建/重建、3+ 字 FTS、1–2 字回退、源变化变 stale、API job 后搜索、正文 snippet 与 HTML 结果。
