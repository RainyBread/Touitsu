# API 参考（本地优先）

> 更新：2026-12-03 ｜ 除 `/api/pair` 外，非 GET `/api` 写请求在局域网远端需要配对会话；本机写免配对。旧同步端点标记 Deprecation，2027-01-31 删除。

## 扩展请求与 fetch metadata（Edge）

- 服务端没有 JSON API 的 CORS 中间件；扩展的所有 API 请求必须由**后台 Service Worker** 发出（`host_permissions` 覆盖 localhost），请求携带 `Sec-Fetch-Site: none`，可读取响应。
- **内容脚本直接 fetch** 会以页面源发出、携带 `Sec-Fetch-Site: cross-site`；`/api/lookup`、`/api/pitch` 属于重 GET，会返回 403。插件不得从内容脚本直连 API。
- `/api/peek` 不属于重 GET；`tests/test_api.py::test_peek_is_not_heavy_guarded` 锁定其可跨站读取，防止未来误加守卫导致扩展失效。
- 查词页可由扩展用 `/?q=词&trim=1` 深链打开；`web/app.js` 在 `loadDicts()` 后调用 `doSearch(word, {record:true, fromSelection:true, trim, keepScroll:true})`。`trim` 缺省时按精确查询打开（Peek 的「打开完整词条」）。
- 契约测试：`test_pitch_guard_blocks_cross_site`、`test_pitch_guard_allows_extension_service_worker`、`test_pitch_guard_ignores_forged_client_header`、`test_lookup_guard_blocks_cross_site`、`test_peek_is_not_heavy_guarded`。

## 认证 / 网络

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/network` | 运行模式、配对状态、LAN 地址/建议 mDNS |
| POST | `/api/pair` | **唯一未认证写例外**：`{token}` 换短期 HttpOnly 会话；限速/失败退避 |
| GET | `/api/pair/status` | 当前会话是否有效 |
| POST | `/api/pair/logout` | 清会话 |
| POST | `/api/pair/rotate` | 本机/主 token 轮换；清所有会话 |
| GET | `/api/pair/token` | 仅本机查看主 token |

主 token 也可通过 `X-Touitsu-Token` 头供 CLI/API 使用；浏览器不存储主 token。

## 词典 / 导入 / 删除

- `GET /api/dictionaries`：列表（含 tags/groups/css_paths/mdd_paths/allow_scripts/available/missing）。
- `POST /api/scan {path}`：只读扫描预览（局域网远端需要配对会话）。
- `POST /api/import {folder, ids, conflict}`：服务端重新扫描校验后导入；`conflict` = skip/overwrite/coexist。
- `POST /api/dictionaries/{id}`：`{tags?, groups?, enabled?, allow_scripts?}`。
- `POST /api/dictionaries/batch {ids, enabled}`。
- `GET /api/dictionaries/removed`；`POST /api/dictionaries/delete {ids, cleanup_indexes?, hard?}`；`restore`；`allow-rediscover`。
- `POST /api/tags {label,color?,bg?}` 创建自定义标签；`POST /api/tags/{internal}` 改显示。
- `POST /api/priority {ordered_ids}`：重复 id 返回 400；`POST /api/rescan`。
- `GET /api/config`；`POST /api/config {source_roots}`（保留其它键；只对新增根严格校验，失效的旧根丢弃并返回 `warnings`）。
- `GET /api/info/{id}`；`GET /api/compat/{id}`。

## 搜索 / 候选 / 收录度

- `GET /api/lookup?q=&tags=&tag_mode=&groups=&dicts=&use_deinflect=&mode=full|prefix|suffix&trim=`
  - 标签过滤始终并集；`tag_mode=all` 仅作弃用别名（同样并集）。
  - `trim=true`：完整 q 无结果时按 UniDic 短单位移除末尾 token 递归重试；返回 `used_query`、`trimmed_from`、`trim_attempts`、`token_source`（`unidic|fallback`）。
  - 返回 `results[{html,snippet,matched_via}]` 与 `errors`；单部词典异常不拖垮整个请求。
  - prefix/suffix 每部默认上限 20 条，避免 31 部 × 50 条的组装超时。
- `GET /api/suggest?q=&limit=&tags=&tag_mode=&groups=&dicts=`
  - 返回 `items[{key,kind:exact|reading|deinflect|prefix,dict_count,dict_name,trace}]`、`total_enabled`、`errors`。
  - deinflect 候选一次性批量解析（不再截断前 5 个）；长使役受身可命中词典形。
- `GET /api/peek?q=&tags=&groups=&dicts=&limit=`
  - 轻量预览：按优先级遍历启用词典，返回最多 30 个命中 `results[{key,dict_id,dict_name,tags,snippet}]` 以及 `default_dict_id`。客户端在变形模式下会发送原形/原形读音作为 `q`（如 たべ→たべる）；未命中时客户端自行回退表层读音，API 语义不变。
  - 默认词典偏好：`ja_zh/dual`（日中/双解）→ `ja_ja`（国语）→ `zh_ja/汉字/语源/其他` → `grammar` → `thesaurus` → `pitch`；同层按词典 priority。读音/音调已由 `/api/pitch` 提供，所以音调词典排在最后。顶层 `key/dict_id/dict_name/tags/snippet` 仍返回默认项，兼容旧客户端。
  - `snippet` 为去脚本/样式的纯文本（默认 220 字，`limit` 限制 80–400）；不返回 HTML，父页面用 `textContent` 渲染。
  - 未命中或全部词典不可用：`found=false`、`snippet=""`、`results=[]`；单部词典异常不影响其它词典。
- `GET /api/pitch?q=`
  - UniDic 读音/音调提取；返回 `available`、`word`、`morphemes[{surface,lemma,pos1,pos2,pron,kana,pron_base,kana_base,nucleus,accent,punct}]`。
  - `kana_base`/`pron_base` 为原形假名/发音；`accent` 保留 `0,5` 这类 UniDic 多值，`nucleus` 仅在可解析为纯整数时有值（供音调曲线使用）；`c_type`/`c_form` 供词带判断活用形（非终止形显示“活”）。
  - `aType` 是**词典形**音调核；划词胶囊默认按 `c_type`/`c_form` 与后续助动词推导表层核（如 助けて[2]、食べさせられた[5]），规则见 [pitch-accent-inflection.md](pitch-accent-inflection.md)。原形模式仍直接使用 `kana_base + accent`。
  - `punct=true` 表示 `pos1=補助記号` 的标点 token；这类 token 没有 `kana/pron`，但保留 `surface`，展开词带将其渲染为不可点击连接词。
  - 缺 fugashi/UniDic 时 `available=false`、`morphemes=[]`；不影响基础查词。
- `GET /api/recommend/status`
  - 今日词单池状态：`ready/built/stale/seeds/relations/built_at/pool_version/building/job`。`stale` 表示词典标签/启用状态、源文件、索引或 coverage/readings 缓存相对建池时已变化。
- `GET /api/recommend/today?day=YYYY-MM-DD&rotation=N&familiar=猫,犬`
  - 返回确定性的 2 组 × 5 词：`clusters[{kind:familiar|new, seed, words[{word,key,reading,coverage,kind:thesaurus|compound,dict_id,morphemes}]}]`。
  - `seed.tag` 是该行的来源词典类型（`thesaurus/ja_ja/ja_zh/dual/etymology` 等），供筛选/轮换使用；两行会按日期+rotation 轮换类型；候选词已用 UniDic POS 过滤功能词/固有名詞。前端只把种子词作行标题，不显示来源类型/收录度标签。
  - `reading` 是 UniDic 的**书写假名**（`kana`/`kanaBase`），不是发音；`morphemes[{kana,kana_base,pos1,accent,nucleus}]` 供前端按胶囊方式标音调数字/红色音调核。UniDic 不可用时 `reading=null`、`morphemes=[]`，不回退到发音。`dict_id/key` 供 Anki 导出优先使用学习型词典。
  - 池未就绪时返回 `ready=false` + 池状态；不阻塞普通查询。`rotation` 只换批次，不重建池。
  - 今日词单/探索卡片悬停停顿显示大意 Peek（复用 `GET /api/peek` 的全部命中与默认项，纯文本、不写历史；可切换词典/详细查询）；词带小词的点击 Peek 同样复用该端点。
- `GET /api/recommend/explore?type=&q=&offset=0&limit=12`
  - 类语探索：按种子词群分页；每行返回 `seed` 与关系词（池内最多 28），`limit` 为种子行数（1–12，默认 12，前端用上一页/下一页），不受今日 10 词限制；`total/types` 用于分页与筛选。
  - `type` 为来源词典类型（dual/ja_zh/ja_ja/thesaurus/etymology）；`q` 按词形、读音和活用候选匹配种子或相关词：精确词形/读音优先于子串；纯假名按词形/读音精确匹配（3 字以上允许前缀），汉字/混写保留子串。命中种子返回整行，仅命中相关词时只返回匹配的 `words`。
  - 池内没有匹配且 `q` 非空时，端点会实时读取已启用类语词典的 `entry://` 关系（复用出链交集/POS 过滤，最多 28 词，只读、不重建池、不写源文件），返回最佳一组并在响应中标记 `live=true`；`type` 非 thesaurus 时不做实时回退。返回卡片同样带书写读音/morphemes。
- `POST /api/jobs/recommend`
  - 构建/重建 `data/recommend.db`：从类语/国语/日中/双解/语源等多类型代表词典抽样种子（UniDic POS 过滤功能词/固有名詞），只读启用类语词典与键/读音/收录度索引，抽取 `entry://` 关系与前后缀词族（最多 4 部学习型参考词典）；只写 `data/`，不写源词典、不存正文。与其他重任务共用单任务队列（409）。
- `GET /api/ranking/frequency?words=<newline>&q=&limit=`
  - `enabled/built/items[{headword,count,corpus_count,corpus_rank,corpus_source}]/total_enabled/corpus`；`corpus_sort` 指示是否启用语料排序。
- `GET /api/corpus/status`：语料词频 `built/words/source/updated_at`。
- `POST /api/jobs/frequency/import {path,source?}`：导入 TSV/CSV/JSONL 到 `frequency.db`；重建收录度保留 corpus 表。
- `GET /api/search/content?q=&tags=&groups=&dicts=&limit=`
  - 独立正文 FTS5 检索；返回 `results[{html,content_snippet}]`、`missing_index`、`short_query`、`errors`。
  - 未建/过期索引不报 500；由 UI 显示建立按钮，走 `POST /api/jobs/content`。
- `GET /api/content/status`：每词典正文索引 `indexed/current/stale/entries`。
- `POST /api/export/anki {items:[{dict_id,key}],include_audio}`：CSV 或音频 ZIP；响应头 `X-Touitsu-Notes`/`X-Touitsu-Audio`。

## Job / 长操作

- `POST /api/jobs/repair/diagnose/{id}` -> `{job_id}`
- `POST /api/jobs/repair/{id} {ops,allow_large?}` -> `{job_id}`
- `POST /api/jobs/index {ids?}`；`POST /api/jobs/readings {ids?}`；`POST /api/jobs/frequency`；`POST /api/jobs/content {ids?}`
- `GET /api/jobs?active=1`；`GET /api/jobs/{id}`；`POST /api/jobs/{id}/cancel`
- Job 同一时间只跑一个重任务（409）；进度 `phase/done/total/percent`。

## 设置 / 存储

- `GET /api/setup/status`：Python/平台/fugashi/MeCab/UniDic（实际路径、配置后端、实际后端、版本）/源根/词典/索引/读音/收录度/网络。
- `POST /api/setup/unidic {path, backend?}`：校验 sys.dic/dicrc 并保存；`backend` = auto/fugashi/mecab。
- `POST /api/migrate {action: dry-run|apply|rollback}`：备份/迁移/回滚。
- `GET /api/index/status`：每词典索引/读音/过期/`schema_version`/`reverse_ready`/`legacy`。
- `GET /api/fs/roots` / `GET /api/fs/list?path=`：本机/会话目录浏览器。

## 资源

- `GET /api/resource/{dict_id}?name=...`
  - 外部 CSS/MDD 多卷/图片/音频/字体；目录 containment；阻止源容器/HTML/JS/PDF；SVG 带 CSP；字体 CORS/CORP。

## 弃用

| 旧端点 | 替代 | 删除 |
|---|---|---|
| `GET /api/repair/diagnose/{id}` | `POST /api/jobs/repair/diagnose/{id}` | 2027-01-31 |
| `POST /api/repair/{id}` | `POST /api/jobs/repair/{id}` | 2027-01-31 |
| `POST /api/readings/build` | `POST /api/jobs/readings` | 2027-01-31 |
| `POST /api/frequency/build` | `POST /api/jobs/frequency` | 2027-01-31 |

响应带 `Deprecation: true` 与 `Sunset: Sat, 31 Jan 2027 00:00:00 GMT`。

## MCP（非 REST）

- `touitsu mcp --data-dir data` 提供 stdio MCP，工具为 `list_ops` / `call_op`；与 FastAPI 端点分离。
- 只读 op 直接调用，写 op 需 `confirm=true`；详见 [mcp.md](mcp.md)。

## 制作管线

- 当前只有 CLI `touitsu build` 与核心原子 op（`build.parse_source`/`to_intermediate`/`pack_mdx`/`verify_pack`）；尚无 REST 端点或 UI。
- 源格式、别名/合并与校验规则见 [build-pipeline.md](build-pipeline.md)。

## MDX 修复/兼容

- 修复/诊断 API 的行为、失败边界与验证命令见 [mdx/repair-playbook.md](mdx/repair-playbook.md) 与 [mdx/verification.md](mdx/verification.md)。
- `GET /api/compat/{id}` 只做抽样渲染风险统计，不保证全量；不能替代格式/编码/完整性诊断。
- 资源缺失当前返回 404；占位/缺失清单属于 [cleaning-config-schema.md](mdx/cleaning-config-schema.md) 的目标契约。
