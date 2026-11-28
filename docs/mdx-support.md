# MDX / MDD / CSS 支持矩阵

> 更新：2026-11-27 ｜ **不承诺 100% 还原**。目标：标准格式尽量正确读取；未知/损坏格式明确报错；绝不静默读错。

## 读取

| 能力 | 状态 | 说明 |
|---|---|---|
| MDX 2.0 UTF-8 | ✅ 有测试 | 主力格式 |
| MDX 2.0 GB18030/GBK | ✅ 有测试 | 按 header Encoding 解码 |
| MDX 3.0 | ⚠️ 结构支持，待真实样本 | mdict-utils 支持；本仓库测试样本有限 |
| MDX 1.2 | ⚠️ 结构支持，待真实样本 | 依赖 LZO/加密情况 |
| UTF-16 header/正文 | ⚠️ 视 header 而定 | 错误编码可能替换字符并在体检 warning |
| 重复 key / 多记录 key | ✅ 代码支持；重复 key 样本待补 | 查询返回多段；修复会合并并 warning |
| `@@@LINK` 重定向 | ✅ | 最多 5 层 |
| 加密（需密码/DRM） | ❌ 明确不支持 | 体检标记 unsupported；不静默 |
| LZO 压缩 | ⚠️ 需可选 `python-lzo` | 未默认安装 |
| `python -O` 启动 | ❌ 不建议 | mdict-utils 依赖 assert 校验 |

## 资源

| 能力 | 状态 | 说明 |
|---|---|---|
| 外部 CSS（任意文件名） | ✅ | 不再只认同名 css；链接保留并重写 |
| 多 CSS | ✅ | 无链接时按确定顺序注入；有可解析链接不重复注入 |
| CSS 在 MDD 内 | ✅ | 从各 MDD 卷读取并重写 `url()`/`@import` |
| 多分卷 MDD（`.1.mdd` 等） | ✅ | catalog `mdd_paths`，资源查找遍历所有卷 |
| 图片/音频/视频/字体 | ✅ | 通过 `/api/resource`；字体带 CORS/CORP |
| `sound://` / `entry://` | ✅ | 音频播放、应用内跳查 |
| `srcset`/`poster`/`audio`/`video`/`source` | ✅ | 相对 URL 重写 |
| 内联 `<style>`/`style=` 的 url() | ✅ | 重写到资源端点 |
| 外网资源 | ⚠️ 默认关闭 | 设置可开（仅 https）；关闭时 CSP 限制 |
| 主动内容 `.html/.js/.pdf` | ❌ 默认拒绝 | 防止同源脚本；脚本兼容模式仍需显式确认 |
| SVG | ✅ 作为图片 | `nosniff` + SVG 响应 CSP sandbox |

## HTML 渲染与脚本

- iframe：`sandbox="allow-scripts"`，不加 `allow-same-origin`；CSP meta 在 head 最前。
- 严格模式（默认）：CSP `script-src 'nonce-<bridge>'`；剥离词典 `<script>`/`on*=`/`javascript:`/iframe/object/embed；只运行自有桥接脚本。
- 兼容模式（显式）：`script-src 'unsafe-inline' <origin> https:`，`connect-src <origin> https:`；不使用 nonce（避免 CSP3 忽略 unsafe-inline）；外部资源仍需单独开关。
- 父页面不使用词典 HTML `innerHTML`；星图摘要使用后端纯文本 `snippet` + `textContent`。

## 已知限制

- 加密 DRM、需要专用阅读器的脚本/JS 词典、缺失的外部素材、浏览器差异无法保证。
- 修复输出为 MDict 2.0；v3 输入会降级，StyleSheet/substyle/重复 key 可能丢失并 warning；不默认复制 MDD（体积大），只复制 CSS + manifest。
- MDD 分卷与文件大小写混用依赖实际文件；资源缺失会在兼容性体检中报告。
- HTML/CSS 是启发式重写，不保证所有畸形标记 100% 正确；以实际词典验收为准。

## 索引格式 v3（2026-11-27）

- 键索引新增 `key_rev` / `key_norm_rev` 反向列与索引，用于后方匹配的区间查询；`meta.schema_version=3`。
- 旧 v2/legacy 索引仍可用于精确/前方查询；后方查询先回退 LIKE，并在后台单工作者队列中复制/升级。
- `GET /api/index/status` 暴露 `schema_version`、`reverse_ready`、`legacy`；设置 → 数据维护可手动重建全部索引。
- 升级失败保留旧索引；成功通过临时库 + `os.replace` 原子替换，readings 行保留。

## 修复/清洗知识库

- 格式细节、词典画像、R-01…R-14 手册、清洗配置与验证命令见 [mdx/README.md](mdx/README.md)。
- 支持矩阵仍是“能力边界”；具体修复的失败/降级行为以 [mdx/repair-playbook.md](mdx/repair-playbook.md) 为准。
