# Anki / CSV 导出

> 更新：2026-11-28 ｜ 状态：首版已实现（CSV；可选音频 ZIP）
> 关联：[api.md](api.md)、[search-experience.md](search-experience.md)、[roadmap.md](roadmap.md)

- **省了谁的一步**：查词后不用手工复制词头、读音和释义，再粘到卡片模板。
- **表达什么关系**：导出的是**当前结果卡片**的词条，不改变词典、索引或查询历史。
- **不读的代价**：容易把整本词典一次性导出，或把带样式的 HTML 直接塞进 Anki 字段。

## 一、使用

在每个词条卡片的「复制」旁点击 **Anki**：

- 设置 → Anki 导出关闭“包含音频”：下载 UTF-8 CSV。
- 开启“包含音频”：下载 ZIP，内含 `anki.csv`、`media/` 与 `README.txt`。

CSV 字段固定为：

| 字段 | 内容 |
|---|---|
| `Word` | 词头 |
| `Reading` | 已建读音索引中的 kana；纯假名词头直接使用；无索引时留空 |
| `Definition` | HTML 去标签后的可读文本，最多 12000 字 |
| `Dictionary` | 词典名 |
| `Tags` | 词典标签，空格分隔 |
| `Audio` | `[sound:…]`；无音频或未开启音频时为空 |

## 二、音频

- 只处理词条 HTML 中出现的第一处 `sound://…` 或 `<audio>/<source src>`。
- 从同名 MDD 或词典目录读取资源；文件名做安全化与短哈希，ZIP 内放入 `media/`。
- 单次导出上限 500 条、音频总量上限 50MB；超出时跳过音频，不会截断 CSV。
- ZIP 解压后把 `media/` 内文件放到 Anki `collection.media`，或按 Anki 的媒体导入流程处理；`anki.csv` 的 `Audio` 字段已使用 `[sound:filename]`。

## 三、API

```text
POST /api/export/anki
{
  "items": [{"dict_id": "...", "key": "猫"}],
  "include_audio": false
}
```

- 无音频：`text/csv; charset=utf-8`，文件名 `touitsu-anki-<timestamp>.csv`。
- 有音频：`application/zip`，文件名 `touitsu-anki-<timestamp>.zip`。
- 响应头 `X-Touitsu-Notes`、`X-Touitsu-Audio` 供 UI 显示数量。
- 空选择/无效词条返回 400；不会写回源词典。

## 四、当前边界

- 不直接调用 AnkiConnect，也不生成 `.apkg`；首版是 CSV/ZIP，避免引入 Anki 运行时依赖。
- 读音只读已建读音索引，**不会**为了导出临时启动 UniDic；需要读音时先在设置中建立读音索引。
- 不导出图片/样式/例句音频之外的资源；释义是纯文本，强调和排版会丢失。
- 不自动去重不同词典的同名词条；当前按选中卡片的 `(dict_id, key)` 导出。
