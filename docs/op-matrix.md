# 操作 → 原子 op → API → 测试

> 更新：2026-11-27 ｜ 目标：每个用户可见操作都能追溯；新增操作必须补一行与测试。

| 用户操作 | 原子 op / 核心 | REST | 测试 |
|---|---|---|---|
| 查词 | `lookup.lookup_exact` + `japanese.deinflect` | `GET /api/lookup` | `test_lookup.py`, `test_api.py`, `test_deinflect.py` |
| 候选 | 索引 exact/prefix/readings + deinflect | `GET /api/suggest` | `test_suggest.py` |
| 收录度 | `frequency.frequency_reference` | `GET /api/ranking/frequency` | `test_frequency.py` |
| 扫描文件夹 | `catalog.scan_folder` | `POST /api/scan` | `test_import.py`, `test_api.py` |
| 导入 | `catalog.import_from_folder` | `POST /api/import` | `test_import.py`, `test_api.py` |
| 启用/禁用 | `catalog.batch_toggle` | `POST /api/dictionaries/batch` | `test_import.py`, `test_api.py` |
| 编辑标签/分组 | `catalog.update_dictionary` | `POST /api/dictionaries/{id}` | `test_api.py`, `test_catalog.py` |
| 新建标签 | `tags.create_tag` | `POST /api/tags` | `test_tags.py` |
| 删除/归档 | `catalog.delete_dictionaries` | `POST /api/dictionaries/delete` | `test_catalog.py`, `test_api.py` |
| 恢复/允许重发现 | `catalog.restore_dictionaries` / `allow_rediscover` | `POST /api/dictionaries/restore` / `allow-rediscover` | `test_catalog.py` |
| 诊断 | `repair.diagnose_dictionary` | `POST /api/jobs/repair/diagnose/{id}` | `test_jobs.py`, `test_repair.py` |
| 修复 | `repair.repair_dictionary` | `POST /api/jobs/repair/{id}` | `test_repair.py`, `test_jobs.py` |
| 索引 | `mdxio.ensure_key_index` | `POST /api/jobs/index` | `test_mdxio.py`, `test_index_migration.py` |
| 读音 | `readings.build_reading_index` | `POST /api/jobs/readings` | `test_readings.py` |
| 收录度重建 | `frequency.build_frequency_index` | `POST /api/jobs/frequency` | `test_frequency.py` |
| 存储迁移 | `migrate.plan/apply/rollback` | `POST /api/migrate` | `test_migrate.py` |
| 配对 | `network.SessionStore` / `PairLimiter` | `POST /api/pair` | `test_network.py` |
| 目录选择 | `fsbrowse.roots/list_dir` | `GET /api/fs/roots`, `/api/fs/list` | `test_fsbrowse.py` |
| iframe/资源安全 | `web/lib/frame.js` + `/api/resource` | — | `frame.test.js`, `test_api.py` |
| 并置布局 | `web/lib/masonry.js` | — | `masonry.test.js` |
| 收录度条 | `web/lib/frequency.js` | — | `frequency.test.js` |
