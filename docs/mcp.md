# MCP server（AI Agent 工具层，M5 首版）

> 更新：2026-11-28 ｜ 状态：stdio 首版已实现（tools：list_ops / call_op）
> 关联：[roadmap.md](roadmap.md)、[op-matrix.md](op-matrix.md)、[api.md](api.md)

- **省了谁的一步**：Agent 不用直接拼内部 Python 调用，也不用为每个 op 写一份适配代码。
- **表达什么关系**：MCP 是 `core.ops.OPS` 的一层窄接口；真正的读写契约仍在原子 op 内。
- **不读的代价**：容易让 Agent 绕过 schema、无意触发写操作，或把 CLI/HTTP 的特权复制进另一个入口。

## 一、启动

```bash
touitsu mcp --data-dir data
```

stdio 传输，一行一个 JSON-RPC 2.0 对象；不监听端口、不引入 MCP SDK 依赖。Claude Desktop / Qoder 等客户端配置示例（路径按本机替换）：

```json
{
  "mcpServers": {
    "touitsu": {
      "command": "touitsu",
      "args": ["mcp", "--data-dir", "data"]
    }
  }
}
```

`tools/list` 暴露两个工具：

| 工具 | 作用 |
|---|---|
| `list_ops` | 列出所有原子 op、描述、参数 schema、`read_only` / `requires_confirmation` |
| `call_op` | 调用一个原子 op：`{name, arguments, confirm?}` |

## 二、读写策略

- `READ_ONLY_OPS` 白名单直接执行；未列入白名单的 op **默认视为写操作**，必须 `confirm: true`。
- 写操作包括目录/标签/优先级/config/迁移/网络 token、修复/打包/建索引等。
- 本机 stdio 会话没有 HTTP 配对 cookie；确认参数是这一层的显式闸门。不要把 MCP server 暴露到公网。
- 结果按 JSON 文本返回；`bytes` 以 `{type:"bytes", encoding:"base64"}` 表示（例如 Anki ZIP），不会伪装成可读文本。

## 三、参数校验

- 必填参数缺失、未知参数、基础类型不匹配都返回工具错误；不会带病调用。
- `OpSpec.params` 的 `type` 转为 JSON Schema；`int | None` 等联合类型不强行标注单一类型，但调用时仍做运行时检查。
- `progress` / `cancel` 这类不可 JSON 化的回调参数不暴露给 MCP；op 使用默认值。

## 四、批量任务示例（M5 验收路径）

1. `list_ops` 找到 `list_entries`。
2. 按词典标签 + 词头前缀筛选：

```json
{
  "name": "list_entries",
  "arguments": {
    "catalog_db": "data/catalog.db",
    "index_dir": "data/index",
    "tags": "grammar",
    "prefix": "N",
    "limit": 200
  }
}
```

3. 每条结果包含：

```json
{
  "dict_id": "…",
  "dictionary": "…",
  "key": "N1文法…",
  "first_sense": "…",
  "source_anchor": "<dict_id>:<key>",
  "entry_link": "entry://<key>"
}
```

4. 需要完整释义时，用 `lookup_exact` 传 `mdx_path`/`key`/`index_dir`，或按 `source_anchor` 回到 UI/修复工作台。

> 说明：`tags` 是 catalog 的**词典级**标签（如 `grammar`），不是从正文解析出的每条 JLPT 等级标签；`prefix` 可用于筛 `N1`/`N2` 等词头。没有词条级 JLPT 标签时，不会假装已经解析。

## 五、当前边界

- 只有 tools + ping/initialize；没有 resources/prompts/采样/HTTP+SSE/OAuth。
- 不启动 FastAPI，也不读写配对会话；保护边界是“本机 stdio + 写操作 confirm”。
- MCP 工具返回的 `source_anchor` 是 Touitsu 内部定位串，不是 W3C 标准 ID。
- 长任务仍走同步 op 调用；job 进度/取消没有映射成 MCP progress notification。
- 没有自动把 `call_op` 的写操作做二次产品确认 UI；Agent 客户端需承担确认交互。

## 六、验收

```bash
PYTHONPATH=src python -m pytest -q tests/test_agent.py tests/test_mcp.py
```

覆盖：initialize/tools list、read-only 分类、schema 校验、只读调用、写操作确认、stdio 换行协议、`list_entries` 的标签/前缀/来源锚点。
