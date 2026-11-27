# API 参考（本地优先）

> 更新：2026-11-27 ｜ 除 `/api/pair` 外，非 GET `/api` 写请求在局域网远端需要配对会话；本机写免配对。旧同步端点标记 Deprecation，2027-01-31 删除。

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
- `POST /api/priority {ordered_ids}`；`POST /api/rescan`。
- `GET /api/config`；`POST /api/config {source_roots}`（保留其它键）。
- `GET /api/info/{id}`；`GET /api/compat/{id}`。

## 搜索 / 候选 / 收录度

- `GET /api/lookup?q=&tags=&tag_mode=&groups=&dicts=&use_deinflect=&mode=full|prefix|suffix`
  - 返回 `results[{html,snippet,matched_via}]` 与 `errors`。
- `GET /api/suggest?q=&limit=&tags=&tag_mode=&groups=&dicts=`
  - 返回 `items[{key,kind:exact|reading|deinflect|prefix,dict_count,dict_name,trace}]`、`total_enabled`、`errors`。
- `GET /api/ranking/frequency?words=<newline>&q=&limit=`
  - `enabled/built/built_at/items[{headword,count}]/total_enabled`；不参与排序。

## Job / 长操作

- `POST /api/jobs/repair/diagnose/{id}` -> `{job_id}`
- `POST /api/jobs/repair/{id} {ops,allow_large?}` -> `{job_id}`
- `POST /api/jobs/index {ids?}`；`POST /api/jobs/readings {ids?}`；`POST /api/jobs/frequency`
- `GET /api/jobs?active=1`；`GET /api/jobs/{id}`；`POST /api/jobs/{id}/cancel`
- Job 同一时间只跑一个重任务（409）；进度 `phase/done/total/percent`。

## 设置 / 存储

- `GET /api/setup/status`：Python/平台/fugashi/UniDic/源根/词典/索引/读音/收录度/网络。
- `POST /api/setup/unidic {path}`：校验 sys.dic/dicrc 并保存。
- `POST /api/migrate {action: dry-run|apply|rollback}`：备份/迁移/回滚。
- `GET /api/index/status`：每词典索引/读音/过期。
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
