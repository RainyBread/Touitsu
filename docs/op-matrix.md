# 操作 → 原子 op → API → 测试

> 更新：2026-12-03 ｜ 目标：每个用户可见操作都能追溯；新增操作必须补一行与测试。

| 用户操作 | 原子 op / 核心 | REST | 测试 |
|---|---|---|---|
| 查词 | `lookup.lookup_exact` + `japanese.deinflect` | `GET /api/lookup` | `test_lookup.py`, `test_api.py`, `test_deinflect.py` |
| 候选 | 索引 exact/prefix/readings + deinflect | `GET /api/suggest` | `test_suggest.py` |
| 收录度/语料参考 | `frequency.frequency_reference` | `GET /api/ranking/frequency` | `test_frequency.py` |
| 语料词频导入 | `frequency.import_corpus` | `POST /api/jobs/frequency/import` | `test_frequency.py`, `test_api.py` |
| 语料排序 | `frequency.rank_by_corpus` | 配置 `ranking.frequency.corpus_sort` | `test_frequency.py` |
| 扫描文件夹 | `catalog.scan_folder` | `POST /api/scan` | `test_import.py`, `test_api.py` |
| 导入 | `catalog.import_from_folder` | `POST /api/import` | `test_import.py`, `test_api.py` |
| 启用/禁用 | `catalog.batch_toggle` | `POST /api/dictionaries/batch` | `test_import.py`, `test_api.py` |
| 编辑标签/分组 | `catalog.update_dictionary` | `POST /api/dictionaries/{id}` | `test_api.py`, `test_catalog.py` |
| 新建标签 | `tags.create_tag` | `POST /api/tags` | `test_tags.py` |
| 删除/归档 | `catalog.delete_dictionaries` | `POST /api/dictionaries/delete` | `test_catalog.py`, `test_api.py` |
| 恢复/允许重发现 | `catalog.restore_dictionaries` / `allow_rediscover` | `POST /api/dictionaries/restore` / `allow-rediscover` | `test_catalog.py` |
| 诊断 | `repair.diagnose_dictionary` | `POST /api/jobs/repair/diagnose/{id}` | `test_jobs.py`, `test_repair.py` |
| 修复 | `repair.repair_dictionary` | `POST /api/jobs/repair/{id}` | `test_repair.py`, `test_jobs.py` |
| 制作：解析源 | `build.parse_source` | —（CLI `touitsu build`） | `test_build.py` |
| 制作：中间层 | `build.to_intermediate` | — | `test_build.py` |
| 制作：打包 | `build.pack_mdx` | — | `test_build.py` |
| 制作：校验 | `build.verify_pack` | — | `test_build.py` |
| 制作：端到端 | `build.build_dictionary` | — | `test_build.py` |
| 正文索引 | `content.content_status` / `build_content_index` | `GET /api/content/status`；`POST /api/jobs/content` | `test_content.py`, `test_content_api.py` |
| 正文查询 | `content.search_content` | `GET /api/search/content` | `test_content.py`, `test_content_api.py` |
| Anki 导出 | `export.anki_export` | `POST /api/export/anki` | `test_export.py`, `test_content_api.py` |
| Agent 批量清单 | `agent.list_entries` | MCP `call_op` | `test_agent.py`, `test_mcp.py` |
| MCP 工具层 | `mcp.list_ops` / `mcp.call_op` | stdio `touitsu mcp` | `test_mcp.py` |
| 索引 | `mdxio.ensure_key_index` | `POST /api/jobs/index` | `test_mdxio.py`, `test_index_migration.py` |
| 读音 | `readings.build_reading_index` | `POST /api/jobs/readings` | `test_readings.py` |
| 收录度重建 | `frequency.build_frequency_index` | `POST /api/jobs/frequency` | `test_frequency.py` |
| 存储迁移 | `migrate.plan/apply/rollback` | `POST /api/migrate` | `test_migrate.py` |
| 配对 | `network.SessionStore` / `PairLimiter` | `POST /api/pair` | `test_network.py` |
| 目录选择 | `fsbrowse.roots/list_dir` | `GET /api/fs/roots`, `/api/fs/list` | `test_fsbrowse.py` |
| iframe/资源安全 | `web/lib/frame.js` + `/api/resource` | — | `frame.test.js`, `test_api.py` |
| 并置布局 | `web/lib/masonry.js` | — | `masonry.test.js` |
| 收录度条 | `web/lib/frequency.js` | — | `frequency.test.js` |
| 标签单选/多选 | `catalog.tags_match`（并集）+ `web/lib/tags.js` | `GET /api/lookup`/`suggest`（`tag_mode=any`） | `test_api.py`, `test_catalog.py`, `tags.test.js` |
| 选区递归回退 | `readings.short_units` + `trim.trim_candidates` | `GET /api/lookup?trim=true` | `test_trim.py`, `test_api.py` |
| 自动查询/行内候选 | `web/lib/searchstate.js` + `app.js` | —（纯前端状态） | `searchstate.test.js`、浏览器 smoke |
| 历史后退/前进 | `web/lib/history.js` | — | `history.test.js`、浏览器 smoke |
| 词典排序 | `catalog.set_priority` | `POST /api/priority` | `test_import.py` |
| 索引 v3 / 后方优化 | `mdxio.upgrade_index_schema` / `build_key_index` | `GET /api/index/status` | `test_mdxio.py`, `test_lookup_plans.py` |
| 侧边单词索引 | `web/lib/resultindex.js` + iframe `scroll-entry` | — | `resultindex.test.js`、浏览器 smoke |
| 测试词快照 | `core/testcorpus.py` | —（显式脚本） | `test_corpus.py` |
| UniDic 后端 | `core/tokenizer.py` | `GET /api/setup/status` | `test_readings.py`, `test_pitch.py` |
| 今日词单构建 | `recommend.build_pool`（类语 entry:// + 前后缀 + 收录度） | `POST /api/jobs/recommend`、`GET /api/recommend/status` | `test_recommend.py` |
| 今日词单选择/刷新 | `recommend.select_today`（日期+rotation+familiar） | `GET /api/recommend/today` | `test_recommend.py`、浏览器 smoke |
| 类语探索 | `recommend.explore`（种子分页+类型/关键词） | `GET /api/recommend/explore` | `test_recommend.py`、浏览器 CDP |
| 今日词单书架/导出 | `web/app.js` shelf + 现有 Anki 导出 | —（复用 `POST /api/export/anki`） | 浏览器 CDP |
