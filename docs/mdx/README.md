# MDX 词典修复与清洗知识库

> 更新：2026-11-28 ｜ 对应 v2 计划第 6 节「文档与验收」 ｜ 状态：格式/画像/手册已落地；清洗管线为配置契约 + 当前可执行子集
> 关联：[../mdx-support.md](../mdx-support.md)、[../acceptance.md](../acceptance.md)、[../api.md](../api.md)、[../ux-review-2026-11-27.md](../ux-review-2026-11-27.md)

## 三个问题（每份文档的门槛）

- **这份文档省了谁的一步？** 省掉修复者反复猜测“这个 MDX 是版本问题、编码问题还是链接问题”的一步；先按症状定位，再执行命令。
- **它表达什么关系？** 格式结构 → 词典画像 → 症状/诊断/修复/验证 → 配置驱动的固定阶段管线。
- **读者不读它的代价是什么？** 可能把“版本不支持/加密/缺 LZO/链环”误判为“清洗不够”，从而静默读错、写出损坏的新词典，或违反商业词典的再分发限制。

## 阅读顺序

1. [format-notes.md](format-notes.md)：先理解 header、key block、record block、压缩/加密、链接与重复 key。
2. [dictionary-profiles.md](dictionary-profiles.md)：看具体词典的格式、key、内容、许可证与已知问题。
3. [repair-playbook.md](repair-playbook.md)：按 `R-xx` 条目执行“症状 → 诊断 → 修复 → 验证”。
4. [cleaning-pipeline.md](cleaning-pipeline.md)：把单点修复抽象为固定阶段；明确哪些阶段已实现、哪些是目标契约。
5. [cleaning-config-schema.md](cleaning-config-schema.md)：每本词典的配置项、默认值、取值与三份样例。
6. [verification.md](verification.md)：索引计划、P95、链接/去重/资源抽样、真实资产回归。

## 与 v2 计划的对应

- v2 第 6 节要求“文档即验收”：每类修复有命令、有预期、有失败边界。本文档组用 `R-xx` 把修复与 `verification.md` 的验证命令一一对应。
- v2 的索引约束（`key_rev` 的 BINARY collation、迁移期后缀回退、`schema_version=3`）以 [../mdx-support.md](../mdx-support.md) 的“索引格式 v3”为准；本文不重复实现细节，只引用验收。
- v2 的安全边界（iframe sandbox/CSP、`/api/resource` containment、脚本默认禁止）以 [../mdx-support.md](../mdx-support.md) 与 [../api.md](../api.md) 为准。

## 当前可执行子集（诚实边界）

已能直接运行：

```bash
# 诊断：重复 key、空格/死链、空词条、链接总数
python -m touitsu diagnose "<MDX_PATH>"

# 修复：只写新 mdx；源文件只读。当前算子：fix_entry_links / drop_empty
python -m touitsu repair-cmd "<MDX_PATH>" \
  --ops fix_entry_links,drop_empty \
  --output-dir data/repair

# 查词/前缀验证（需先建索引或让首次查询懒建）
python -m touitsu search "<WORD>" "<OUTPUT_MDX>" --index-dir data/index
python -m touitsu prefix "<PREFIX>" "<OUTPUT_MDX>" --index-dir data/index --limit 20
```

仍属目标契约、尚未提供统一 CLI 的：完整白名单 HTML 清洗、MDD 缺失占位、JSONL/CSV 导出、配置驱动的第三本词典一键跑通。本文明确区分“已实现”与“目标”，不把规划写成现状。

## 不写入仓库的内容

- 不写本机绝对路径、MDX/MDD 哈希外的定位信息、配对 token、词典正文/例句/释义。
- 画像只记录词典名称、格式属性、计数与问题类型；商业词典明确标注“禁止再分发”。
- 结构示例只保留极短 header/链接片段，不复述受版权保护的词条。

## 最小故障分流

| 看到的现象 | 先看 |
|---|---|
| 打不开、`GeneratedByEngineVersion` 异常、块校验失败 | [format-notes](format-notes.md) + [R-01](repair-playbook.md#r-01-版本或-header-不受支持) |
| 乱码、替换字符、key 对不上 | [R-02](repair-playbook.md#r-02-编码误判) |
| `LZO compression is not supported` | [R-03](repair-playbook.md#r-03-lzo-缺失) |
| `Encrypted=1` / 需要密码 | [R-04](repair-playbook.md#r-04-需要密码或-drm) |
| 加载到一半报错、尾部条目丢失 | [R-05](repair-playbook.md#r-05-截断或块校验失败) |
| 同词头多张卡、修复后条目变少 | [R-06](repair-playbook.md#r-06-重复-key) |
| 跳转空白、链环、别名找不到 | [R-07](repair-playbook.md#r-07-link-链断裂或成环) |
| `entry:// 猫 ` 带空格、锚点丢失 | [R-08](repair-playbook.md#r-08-entry-链接空格与锚点) |
| 样式全丢/只认同名 CSS | [R-12](repair-playbook.md#r-12-cssmdd-css-与多-css) |
| 图片/音频 404 | [R-11](repair-playbook.md#r-11-资源缺失或-mdd-映射失败) |
