# 设计 Token 与标签注册表

> 更新日期：2026-12-18 ｜ 状态：已落地（`web/tokens.css` + `core/tags.py`；已升级为 **Japanese Editorial 日式编辑书桌** 体系）
> 关联：[design-principles.md](design-principles.md)、[operation-logic.md](operation-logic.md)
> 原则：三层结构「基础 → 语义 → 组件」，界面只消费语义/组件 token，**不硬编码色值/间距**。

## 一、三层结构

- **基础 token**：原始值（灰阶、品牌色、语义色、字体、间距、圆角、阴影、层级、动效）。
- **语义 token**：角色映射（`bg.page`、`text.primary`、`border.default`、`state.success`…）。深色主题只重映射此层。
- **组件 token**： usage 映射（搜索框、分段控件、chip、词典卡片、分组容器、结果展开、空状态）。

落地文件：`web/tokens.css`（CSS 变量）；`web/style.css` 仅引用 `var(--…)`（零硬编码 hex）。

三端同步：Flutter 客户端在 [flutter-app/lib/ui/theme/tokens.dart](../flutter-app/lib/ui/theme/tokens.dart) 镜像同一套 `TouitsuPalette`；Edge 扩展通过 [edge-plugin/scripts/sync-vendor.mjs](../edge-plugin/scripts/sync-vendor.mjs) 从 `web/tokens.css` 自动生成 `shared/tokens.css` 与划词浮层样式，禁止各端手写色板。

## 二、基础 token（Japanese Editorial 现行值）

### 颜色
| Token | 值 | 用途 |
|---|---|---|
| `color.gray.0` | `#FFFFFF` | 卡片/表面底色 |
| `color.gray.50` | `#F9F8F5` | 和纸暖白页面底色 |
| `color.gray.100` | `#F2F0EA` | 弱分隔/辅助表面（`bg.subtle`） |
| `color.gray.150` | `#EAE7DF` | 悬停底色（`bg.surfaceHover`） |
| `color.gray.200` | `#E6E3DC` | 默认细边框（`border.default`） |
| `color.gray.300` | `#CFCBC1` | 强边框/输入框边框（`border.strong`） |
| `color.gray.400` | `#8A867E` | 占位符/次要图标 |
| `color.gray.600` | `#5A5751` | 次要文字 |
| `color.gray.800` | `#2A2825` | 深灰强调 |
| `color.gray.900` | `#1C1B19` | 墨黑主文字/标题 |
| `color.brand.500` | `#2B59C3` | 绀青主色/选中/焦点（Hover `#2147A0`） |
| `color.brand.50` | `#EDF2FC` | 选中背景/轻提示 |
| `color.success.500` | `#267A52` | 启用/成功 |
| `color.warning.500` | `#B86E00` | 冲突/活用「活」角标 |
| `color.danger.500` | `#C43B3B` | 删除/错误/音调核朱红 |

### 字体 / 间距 / 圆角 / 阴影 / 动效
- 字体栈：
  - UI 中文：`--font-family-base`（`Noto Sans SC`, `Microsoft YaHei UI`, system-ui）
  - 日文正文/假名：`--font-family-ja`（`Hiragino Kaku Gothic ProN`, `Yu Gothic UI`, `Noto Sans JP`, `Meiryo`），配合 DOM `lang="ja"`
  - 日文词头：`--font-family-ja-serif`（`Hiragino Mincho ProN`, `Yu Mincho`, `Noto Serif JP`），用于 `≥18px` 词头与副标
  - 等宽字体：`--font-family-mono`（`JetBrains Mono`, `Cascadia Mono`, `Consolas`），用于路径与覆盖度数值
- 间距 4px 基数：`space.1=4 … space.10=40`。
- 圆角：`sm=3 / md=6 / lg=8 / xl=10 / full=999`。
- 阴影：`sm / md / lg`；层级 `z.sticky-sub=900 / float=950 / dropdown=1000 / sticky=1100 / modal=1200 / popover=1250 / toast=1300`。
- 动效：`fast=120ms / base=180ms / slow=240ms`，`easing=cubic-bezier(.2,0,0,1)`；遵守 `prefers-reduced-motion`。

## 三、语义 token（映射）

| 语义 | 映射 | 用途 |
|---|---|---|
| `bg.page` | gray.50 | 页面背景 |
| `bg.surface` | gray.0 | 卡片/面板 |
| `bg.surfaceHover` | gray.100 | 卡片悬停 |
| `bg.selected` | brand.50 | 已选标签/选中分组 |
| `text.primary` | gray.900 | 标题/词条 |
| `text.secondary` | gray.600 | 释义/辅助 |
| `text.placeholder` | gray.400 | 搜索占位 |
| `text.onBrand` | `#FFFFFF` | 主按钮文字 |
| `border.default` | gray.200 | 卡片/输入边框 |
| `border.focus` | brand.500 | 焦点环 |
| `state.success/warning/danger` | 对应语义色 | 启用/重复/错误 |
| `focus.ring` | `0 0 0 2px brand.50, 0 0 0 4px brand.500` | 键盘焦点 |

**深色主题**（`:root[data-theme="dark"]`，墨夜暖黑，仅重映射语义层）：`bg.page→#141311`、`bg.surface→#1C1B18`、`bg.subtle→#24221E`、`text.primary→#EDEBE6`、`border.default→#2C2A25`、`border.focus→#6B94F2`、`accent.pitch→#EF6C6C`、`state.success→#4CC38A`、`state.warning→#E5A445` 等，并同步重映射深色轮廓阴影。

## 四、组件 token（节选）

| 组件 | 关键 token |
|---|---|
| 搜索框 | 高 40px（紧凑 36）、`radius.lg`、`font.size.lg`、聚焦 `border.focus` + 1px 内描边（不改变 border box） |
| 分段控件 | 高 32px、`radius.md`、默认 gray.100、选中 `bg.surface`+`shadow.sm` |
| 标签 chip | 高 28px、`radius.full`、内边距 8/12、默认标签浅底+标签色字、选中标签色底+白字 |
| 词典卡片 | `bg.surface`、`radius.md`、内边距 16、悬停 hover+`shadow.sm`、禁用 opacity .56 |
| 分组容器 | 标题 sm/semibold/secondary、组距 24、卡片横排间距 12、`flex-wrap`、卡片最小宽 240 |
| 结果展开 | 外层最大高度固定（`--result-max-height:75vh`）+ `overflow:auto`、展开 180ms |
| 空状态/提示 | 标题 lg/semibold、说明 sm/secondary、主按钮 brand.500、错误 danger 图标+可操作文案 |

## 五、标签注册表（internal → 显示）

**UI 永不显示内部字段**；未知标签走 `unknown` 兜底。落地：`core/tags.py`（默认 + `data/tag_display.json` 覆盖）、`web/lib/tags.js`（`displayTag()` 纯函数）、`GET/POST /api/tags`。

| 内部 id | 显示名 | 色值 | 浅底 | order |
|---|---|---|---|---|
| `ja_zh` | 日中 | `#D64545` | `#FDECEC` | 10 |
| `zh_ja` | 中日 | `#2F6FED` | `#EAF1FE` | 20 |
| `ja_ja` | 日日 | `#1F9D55` | `#E8F6EE` | 30 |
| `dual` | 双解 | `#0E7C86` | `#E6F4F5` | 40 |
| `grammar` | 语法 | `#8A5CF6` | `#F2EDFE` | 50 |
| `pitch` | 音调 | `#C77700` | `#FFF3E0` | 60 |
| `thesaurus` | 类语 | `#B5479A` | `#F8EDF5` | 70 |
| `kanji` | 汉字 | `#5C6673` | `#EEF0F3` | 80 |
| `etymology` | 语源 | `#7A6A2F` | `#F3F0E2` | 90 |
| `other` | 其他 | `#5C6673` | `#EEF0F3` | 100 |
| `unknown` | 未分类 | `#5C6673` | `#EEF0F3` | 999 |

- 注册表字段：`label / color / bg / order`；`set_tag_display_mapping()` 校验颜色为 `#RGB/#RRGGBB`、label 非空，错误可操作。
- chip 内必须有可读文字，不只靠颜色区分；文字与底色对比度 ≥ 4.5:1。
- 运行时由 API 下发，UI 经 `displayTag()` 解析后以 `--chip-color/--chip-bg` 内联注入；未知 id 永不回显为 label。

## 六、可访问性与交互 token

1. 点击目标：桌面最小 28×28，推荐 32×32（`--tap-target:32px`）；移动 ≥ 44×44。
2. 焦点可见：所有可交互元素有焦点反馈；文本输入/select/textarea 使用 `inset` 描边，不改变 border box，不只靠 hover。
3. 对比度：正文/背景 ≥ 4.5:1，大字号 ≥ 3:1，标签文字/chip 底 ≥ 4.5:1。
4. 禁用态：opacity .56 且保留文字对比度。
5. 动效降级：`prefers-reduced-motion` 关闭非必要动画（token 时长归零）。
6. 键盘：标签多选支持 Ctrl/Cmd、Shift、全选/清空；匹配模式方向键切换（待实现 P3）。

## 七、落地与验收

- 先定义 20–30 个核心语义 token；浅/深只切语义映射；组件不直接引用色值。✅ 首版已建。
- 验收检查：是否仍有硬编码颜色/间距、是否出现内部标签字段、同一页面是否重复入口、卡片展开是否稳定、键盘焦点是否完整。
- 追溯：旧 `style.css` 硬编码（`--bg/--panel/--ink/--accent/--line`）已替换为 token；保留为历史基线，新结论以本文件为准。

## 八、侧栏书架 / 相关性 / 热添加组件 token（待实现 P5/P6）

界面只消费语义/组件 token；分类与标签只显示用户可读名称（经标签注册表），不暴露 `ja_zh` 等内部字段。

| 组件 | 属性 | Token 映射 |
|---|---|---|
| 分类层板（shelf） | 层板标题 | `font.size.sm` / `font.weight.semibold` / `text.secondary` |
| | 层板间距 | `space.6` |
| | 层板内卡片横排间距 | `space.3`，`flex-wrap`，卡片最小宽 `--card-min-width:240px` |
| | 展开动画 | `motion.duration.base`，max-height/固定高度+内滚（不依赖高度测量循环） |
| | 折叠把手点击区 | ≥ `--tap-target:32px` |
| 分类色带（category band） | 色带颜色 | 取该分类标签注册表 `color`；浅底取 `bg` |
| | 色带高度 | `space.1`（4px）细带，置于层板标题侧 |
| 相关性连线/色带（relevance cue） | 连线色 | `border.default` 细线；强相关用分类 `color` 同色系 |
| | 共享词条 chip | 同分类 `bg`/`color`，`radius.full` |
| 相关词典簇（cluster） | 簇容器 | `bg.surface`、`radius.lg`、`border.default`、内边距 `space.4` |
| | 簇内并置 | 横向 grid/flex，最多 N 栏（N 待确认），窄屏纵向 |
| | 簇标题 | `font.size.sm` / `text.secondary` |
| 热添加高亮（hot-add highlight） | 新书描边 | `state.success` 描边 + `bg.selected` 渐隐，`motion.duration.slow` 一次性 |
| | 「新书上架」提示 | `state.success` 图标 + 可读文案 |
| 冲突标记（conflict badge） | 标记色 | `state.warning` 色带 + 可读文案（重名/同源） |
| | 动作 | 覆盖/并存/忽略（`link-btn`） |

- 深色主题：上述组件随语义层重映射自动适配，不新增硬编码。
- 可访问性：色带/连线不只靠颜色区分，必有可读文字或形状；对比度遵循第六节。
- 落地：归入 P5（层板/热添加高亮/冲突标记）与 P6（相关性连线/相关词典簇）。

## 九、星图 / 探索模式组件 token（待实现，先只读原型）

| 组件 | 属性 | Token 映射 |
|---|---|---|
| 中心节点（center node） | 背景/描边 | `bg.selected` / `border.focus`，`radius.full` |
| 分类节点 | 色带 | 取分类标签注册表 `color`/`bg` |
| 词典节点 | 背景/边框 | `bg.surface` / `border.default`，`radius.md` |
| 聚合节点「+N」 | 样式 | `bg.surfaceHover` / `text.secondary`，`radius.full`，可读文字「+N 部」 |
| 边（edge） | 强相关 | 线宽 2px、不透明度 1、`border.focus` 或分类色 |
| | 弱相关 | 线宽 1px、不透明度 0.35、`border.default`；极弱省略 |
| | 跳转来源边 | 虚线（dashed）、`text.placeholder` |
| 缩略摘要浮层（thumbnail） | 容器 | `bg.surface`、`shadow.md`、`radius.md`、内边距 `space.3` |
| | 内容 | 词典名 `font.size.sm`/semibold + 词性 `xs`/secondary + 首义项 `sm` + 高亮 `bg.selected` |
| | 定位 | 跟随节点，不遮挡边；`z.dropdown` |
| 层级动画 | 逐层时长 | `motion.duration.base`（180ms）/层，层间 stagger `motion.duration.fast` |
| | 缓动 | `motion.easing.standard`；边在节点后浮现 |
| 焦点环 | 节点键盘焦点 | `focus.ring` |

- **卡片高度阈值 token**：`--result-max-height: 75vh`（现有）；新增语义「内容高度 ≤ 阈值 → 完全展开、`overflow: hidden`（无滚动条）；> 阈值 → 限高 + `overflow: auto`」。短卡片不得出现多余滚动条。
- **卡片高度测量基线（实测钉死）**：iframe 高度必须等于**文档完整滚动高度** `documentElement.scrollHeight`（含 body 外边距）+ `2px` 余量。
  - 病因：旧实现测 `body.scrollHeight`（不含 body 外边距），比文档实际滚动高度少约 `16px`（body 默认 margin 8px×2），导致短词条也出现内部滚动条；且 iframe 元素的 `overflow:hidden` 不能抑制 iframe **内部文档**的滚动条。
  - 修复前实测基线：查「猫」20 部结果中，4 部短词条（内容 < 400px）误触发滚动条，frame 与 content 高度差 ≈ 16px。
  - 修复后验收：内容 ≤ 阈值的词条 iframe 内部 `scrollHeight ≤ clientHeight`（无滚动条）；仅超阈值卡片内滚。
- 动效遵循 `prefers-reduced-motion`：关闭逐层生长动画，直接呈现最终布局。
- 深色主题随语义层重映射；节点/边不只靠颜色区分（聚合节点有「+N」文字，强/弱有线宽差异）。
- 落地：先只读原型（确定性径向布局 + 节点阈值），归入后续探索模式里程碑。

## 十、2026-11-27 新增组件 token

| 组件 | 关键 token |
|---|---|
| Job 进度条 | 高 8px、`radius.full`、底 `bg.surfaceHover`、填充 `border.focus`；文本 `font.size.sm`/`text.secondary` |
| 候选收录度/语料条 | 固定宽 92px 容器、条 34×6px；高/中/低/零分别 `state.success`/`border.focus`/`state.warning`/`border.default`；有语料时文本 `#排名 · 次数`，否则 `N/M 部收录`；`tabular-nums` |
| 行优先 masonry | `grid-auto-rows:8px`、`gap:space.3`、卡片 `grid-row-end: span`；列优先仅 A/B/降级 |
| 词典详情/设置抽屉 | 复用 `entry-panel`：`bg.surface`、`shadow.lg`、宽 min(560px,94vw)、`z.modal` |
| 布局折叠 | `motion.duration.base`，`prefers-reduced-motion` 归零；状态记忆 localStorage |

## 十一、优先组件池 token（少按钮、多空间）

组件池见 design-principles 十二。每个组件只消费语义/组件 token；引入前须过三问自检（省了哪一步/表达什么关系/收起是否安静），并在 open-questions 登记职责边界与降级形态。

| 组件 | 关键 token | 收起/降级 |
|---|---|---|
| 可收起侧栏（collapsible sidebar） | `bg.surface`、`border.default`、宽 `space.10`×n、`z.sticky` | 收起为把手（≥`--tap-target`），记忆展开态 |
| 横向 chip 轨道（chip rail） | chip 高 `--chip-height`、`radius.full`、`gap space.2`、横向 `overflow-x:auto` | 窄屏横滑不换行；溢出渐隐提示 |
| 滑动分段控件（segmented） | 高 `--segment-height`、`radius.md`、选中 `bg.surface`+`shadow.sm` | 键盘方向键切换 |
| 抽屉/侧滑面板（drawer/slide-over） | `bg.surface`、`shadow.lg`、`z.modal`、宽 min(480px,92vw) | 移动端底部抽屉；Esc 关闭、焦点陷阱 |
| 分栏对比（split compare） | `gap space.3`、栏最小宽 280px、`flex-wrap` | 窄屏纵向折叠 |
| 径向关系图（radial graph） | 节点/边 token 见第九节 | 移动端纵向树；reduced-motion 直出 |
| 命令面板（command palette） | `bg.surface`、`shadow.lg`、`radius.lg`、`z.modal` | Ctrl+K 唤出，Esc 关闭 |
| 上下文浮层（context popover） | `bg.surface`、`shadow.md`、`radius.md`、`z.dropdown` | 点击外部/Esc 关闭，不常驻 |
| 聚合节点「+N」（aggregate） | `bg.surfaceHover`、`text.secondary`、`radius.full`、可读「+N 部」 | 点击展开子节点 |

- 动效统一 `motion.duration.fast/base`、`motion.easing.standard`；`prefers-reduced-motion` 归零。
- 焦点环 `focus.ring` 覆盖所有可交互组件；点击目标 ≥ `--tap-target`。
- 深色随语义层重映射；不新增硬编码色值/间距。
- 安静原则：侧板/浮层收起后不占视觉空间，主区保持默认克制密度。
## 十二、2026-11-27 搜索控制台 / 候选 / 侧边索引

| 组件 | 关键 token | 收起/降级 |
|---|---|---|
| sticky 搜索控制台 | `position:sticky; top:var(--header-h)`、`z.sticky`、`bg.page`、`border.default` | 由 `#console-sentinel` 触发；`overflow-anchor:none` 防止锚定抢滚动；短页/会钳制滚动时不进入；退出只在近顶部；手动收起记忆 `consoleCollapsed` |
| 底部历史键 | 44px 圆形、`bg.surface`、`border.default`、`shadow.md`、`z.sticky` | 仅搜索页显示；无历史隐藏；移动端 48px |
| 行内候选面板 | `bg.surface`、`border.default`、`radius.md`、`max-height:280px`、内部 `overflow:auto` | 整体收起仅留标题行；记忆 `suggestExpanded`；默认开关关闭时使用原浮层 |
| 候选/结果二选一 | 候选态结果 `opacity:.55`；自动查询成功折叠候选 | 候选手动展开时暂停自动查询；不播双进入动画 |
| 侧边单词索引 | 无底框/无边框/无阴影，190px、`max-height:70vh`；文字右对齐加尾随 `-`，`text-shadow` 保证可读 | 仅并置视图且唯一词 ≥2 显示；列表/星图隐藏；可收起为右侧把手；移动端 `min(200px,44vw)`、`max-height:56vh`；对比度 ≥4.5:1 |
| 单词锚点 | `.cluster[data-key]`、`.dict-section[data-resultKeys]`、iframe `entry-anchor` | list 视图用 iframe `scroll-entry` postMessage；折叠节先展开 |
| 索引 schema v3 | 反向键列/索引是数据层，不产生 UI 色值 | 旧索引回退 + 后台升级，设置显示就绪数 |

### 常驻组件三问（本轮的强制自检）

| 组件 | 省了哪一步 | 表达什么关系 | 收起是否安静 |
|---|---|---|---|
| 行内候选 | 不再把视线移到浮层外 | 输入 → 候选 → 结果的连续关系 | 收起后仅一行“候选 N” |
| sticky 控制台 | 不用滚回顶部改查询/切视图 | 搜索条件与结果同一上下文 | 滚动时只留搜索框 + 视图 tab 的紧凑态 |
| 侧边索引 | 不用长距离滚动找某个词 | 当前结果的单词级目录 | 仅并置视图；≤1 词/列表/星图不显示；可收起为把手；滚动联动高亮 |
