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
