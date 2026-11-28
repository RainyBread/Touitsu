# 可测验收指标

> 更新：2026-11-27 ｜ 替代“文档已交付”的口径；每次发布按此表记录结果。

| 指标 | 目标 | 验证 |
|---|---|---|
| 死控件 | 0 | `docs/ui-audit.md` 无红行；逐个点击/键盘检查 |
| 按键 → 弹窗 P95 | ≤ 基线 + 100ms | 同机 20 次打开详情/设置，Performance API/DevTools 记录 |
| 异步布局位移 | CLS ≤ 0.1 | 候选收录度异步返回、iframe 高度变化、masonry 重排；PerformanceObserver |
| 非 2xx 成功 toast | 0 | 模拟 401/500/超时，确认只显示失败 |
| 诊断进度 | 阶段 + 已扫描/总数；可取消 | 大词典实测（如 100 万词条） |
| 并置 | 行优先 masonry；同 key 有引导 | 同一查询 row/column A/B 截图与顺序对比 |
| 删除 | 源文件存在；重启不复活；可恢复 | pytest + 手工重启 |
| MDX 格式 | v2 GBK/GB18030、脚本词条、多 CSS、MDD 大小写混用、多分卷（重复 key 样本待补） | `pytest` 真实/生成样本 |
| 安全 | 脚本不执行；父页无 `stripHtml`；资源不越界；scan 401；公网 bind 拒绝；配对退避 | `pytest` + 浏览器恶意样本 |
| 冷启动 | 新 clone 双击 start.bat → 向导导入 → 查词 | 临时 data_dir 手工走查 |
| 旧端点 | UI 无调用；Deprecation/Sunset 头存在 | `curl -i` + 代码搜索 |
| MDX 修复手册 | `R-01…R-14` 每条有诊断/修复/验证命令 | [mdx/verification.md](mdx/verification.md) |
| 清洗配置泛化 | 3 本特征不同的配置；第三本只改配置跑通 | 目标契约；`clean` runner 未实现前不得标通过 |
| 真实资产 | 默认关闭；固定快照；不写正文/路径 | `MDX_REAL_ASSETS=1` + `tests/test_real_assets.py` |

## 基线记录

在实施前后各记录一次：

```
date: 2026-11-27
version/commit: working tree (plan approved)
key→dialog P95: not yet measured (template)
CLS (suggest/iframe/masonry): fixed-width coverage bar; browser smoke no visible jump
dead controls: headless smoke of settings/manage/search; no console exceptions
non-2xx toast: request wrappers reject; manual 401 checks pending
notes: UI smoke covered setup/settings/manage multi-select/dict detail/search suggest/result CSP.
       Index-heavy first suggest on a 31-dictionary cold data dir can be slow; import/onboarding jobs should build indexes first.
```

## 2026-11-27 搜索体验补充验收

| 指标 | 目标 | 验证 |
|---|---|---|
| 标签并集 | 单词只在 A 词典、同时选 A/B 标签仍返回 | `tests/test_api.py::test_lookup_union_across_dictionaries` |
| 无结果历史 | 查询前后 history/recents 不变 | 浏览器 smoke / 纯逻辑检查 |
| 选区回退 | `猫が好き` → `猫`；全失败才 toast | `tests/test_trim.py` + `test_api.py::test_lookup_selection_trim_fallback` |
| 自动查询 | 默认关；开启后 400ms、≥2 字触发；不写历史 | 浏览器 smoke（inline + 浮层两种） |
| 候选/结果 | 候选展开时结果降权；自动查询成功折叠候选 | 浏览器 computed class/`results-muted` |
| 选词滚动 | 选候选后 `scrollY` 差 ≤50px | CDP：滚到中部 → 点候选 → 读 scrollY |
| sticky 控制台 | 滚动 >160px 紧凑；结果卡片无 sticky | CDP computed style；`.cluster-head position:static` |
| 侧边索引 | <6 唯一词隐藏；点击跳到词条；对比度 ≥4.5 | CDP DOM + computed color |
| 390px | `scrollWidth==clientWidth`；三 tab 可达；高级设置可完整展开 | CDP 390×844 |
| 前缀/后缀 | 查询计划 `SEARCH` 非 `SCAN`；热 API 目标 <300ms | `tests/test_lookup_plans.py` + 31 部实测（prefix≈0.34s，suffix≈0.28s） |
| 索引 v3 | reverse 列/索引存在；旧库迁移保留 readings | `tests/test_mdxio.py` |
| 测试词 | 快照脱敏、分层；刷新脚本可重复；真资产需 env | `pytest tests/test_corpus.py`；`MDX_REAL_ASSETS=1`（兼容 `TOUITSU_REAL_ASSETS=1`） |

### 2026-11-27 补充基线

```
prefix あ (31 dicts, limit 20/dict): 0.34–0.39s warm; first cold 11.45s (OS/file cache + HTML assembly)
suffix ねこ (31 dicts, limit 20/dict): 0.24–0.32s warm
smart exact 猫: ~0.11s warm
prefix/suffix index only (1.09M keys): 0.1–7ms after range/reverse index; plans verified SEARCH
390×844: docW=clientW=390; tabs visible; advanced display:none by default
```

## MDX 修复/清洗验收

- 修复手册与命令：[mdx/repair-playbook.md](mdx/repair-playbook.md)；验证命令：[mdx/verification.md](mdx/verification.md)。
- `R-01…R-14` 每类至少一条可复制命令；版本/加密/LZO/链环/截断必须失败或 unsupported，不能写成自动修复。
- 配置驱动泛化：`cleaning-config-schema.md` 目标契约 + 第三本只改配置的验收清单；`clean` runner 未实现前记录为“未验收”。
- 真实资产回归：`MDX_REAL_ASSETS=1`（兼容 `TOUITSU_REAL_ASSETS=1`）+ `TOUITSU_DATA_DIR=data`；快照刷新用 `scripts/refresh_test_words.py`，默认不扫描本机 MDX。
