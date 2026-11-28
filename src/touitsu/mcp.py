"""Minimal MCP stdio server exposing Touitsu's atomic OPS.

The server intentionally has no SDK dependency: MCP stdio is JSON-RPC 2.0
messages (one JSON object per line), which is small enough to keep the local
Windows install self-contained. It exposes two tools:

- ``list_ops``: discover registered atomic operations and their JSON schema.
- ``call_op``: call one op by name; read-only ops run directly, write ops need
  an explicit ``confirm: true`` argument.

The protocol surface is deliberately narrow (tools + ping). Resources, prompts
and OAuth are not claimed.
"""
from __future__ import annotations

import ast
import base64
import json
import sys
from dataclasses import asdict, is_dataclass
from pathlib import Path
from typing import Any, IO

from .core.ops import OPS, OpSpec

SERVER_NAME = "touitsu"
SERVER_VERSION = "0.0.1"
DEFAULT_PROTOCOL = "2025-06-18"
_SUPPORTED_PROTOCOLS = {"2024-11-05", "2025-03-26", "2025-06-18"}
_CALLABLE_PARAMS = {"progress", "cancel"}
_JSON_TYPES = {
    "str": "string",
    "int": "integer",
    "float": "number",
    "bool": "boolean",
    "list": "array",
    "dict": "object",
    "NoneType": "null",
    "None": "null",
}

# Read-only operations are safe to call without confirmation. Anything not
# listed here is treated as a write and requires confirm=true; new ops fail
# closed instead of silently becoming remotely writable.
READ_ONLY_OPS = frozenset({
    "accent_data",
    "anki_export",
    "content_status",
    "deinflect_word",
    "diagnose_dictionary",
    "dictionary_info",
    "exact_keys",
    "exact_keys_many",
    "frequency_reference",
    "get_config",
    "get_resource",
    "get_storage_version",
    "get_tag_display",
    "inspect_compatibility",
    "list_dictionaries",
    "list_dir",
    "list_entries",
    "list_removed",
    "lookup_by_mode",
    "lookup_exact",
    "lookup_prefix",
    "lookup_suffix",
    "parse_source",
    "roots",
    "scan_folder",
    "search_content",
    "to_intermediate",
    "validate_root",
    "verify_pack",
    "verify_repair",
})


def load_ops() -> None:
    """Import modules so their @atomic functions register in OPS."""
    from .core import (  # noqa: F401
        agent,
        build,
        catalog,
        compat,
        config,
        content,
        export,
        frequency,
        fsbrowse,
        lookup,
        migrate,
        network,
        pitch,
        readings,
        repair,
        tags,
    )


def _default_value(raw: str) -> Any:
    try:
        return ast.literal_eval(raw)
    except (ValueError, SyntaxError):
        return raw


def _json_schema_type(type_name: str) -> str | None:
    if "|" in type_name:
        return None
    return _JSON_TYPES.get(type_name, None)


def _public_params(spec: OpSpec) -> dict[str, dict]:
    out = {}
    for name, param in spec.params.items():
        if name in _CALLABLE_PARAMS or str(param.get("type", "")).startswith("Callable"):
            continue
        type_name = str(param.get("type"))
        item = {
            "type": type_name,
            "required": bool(param.get("required")),
        }
        if "default" in param:
            item["default"] = _default_value(str(param["default"]))
        out[name] = item
    return out


def _op_tool_schema(spec: OpSpec) -> dict:
    props = {}
    required = []
    for name, param in _public_params(spec).items():
        schema_type = _json_schema_type(param["type"])
        item = {"type": schema_type} if schema_type else {}
        if "default" in param:
            item["default"] = param["default"]
        props[name] = item
        if param["required"]:
            required.append(name)
    return {
        "type": "object",
        "properties": props,
        "required": required,
        "additionalProperties": False,
    }


def list_ops_payload() -> dict:
    load_ops()
    ops = []
    for name in sorted(OPS):
        spec = OPS[name]
        ops.append({
            "name": name,
            "description": spec.description,
            "read_only": name in READ_ONLY_OPS,
            "requires_confirmation": name not in READ_ONLY_OPS,
            "parameters": _public_params(spec),
            "input_schema": _op_tool_schema(spec),
        })
    return {
        "ops": ops,
        "count": len(ops),
        "server": {"name": SERVER_NAME, "version": SERVER_VERSION},
    }


def _jsonable(value: Any) -> Any:
    if is_dataclass(value):
        return _jsonable(asdict(value))
    if isinstance(value, Path):
        return str(value)
    if isinstance(value, bytes):
        return {
            "type": "bytes",
            "encoding": "base64",
            "size": len(value),
            "data": base64.b64encode(value).decode("ascii"),
        }
    if isinstance(value, dict):
        return {str(k): _jsonable(v) for k, v in value.items()}
    if isinstance(value, (list, tuple, set)):
        return [_jsonable(v) for v in value]
    return value


def _type_matches(type_name: str, value: Any) -> bool:
    if value is None:
        return type_name in ("None", "NoneType", "Any", "Optional") or "None" in type_name
    base = type_name.split("[", 1)[0].strip()
    if "|" in type_name:
        return any(_type_matches(part.strip(), value) for part in type_name.split("|"))
    if base in ("Any", "object"):
        return True
    if base == "str":
        return isinstance(value, str)
    if base == "int":
        return isinstance(value, int) and not isinstance(value, bool)
    if base == "float":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if base == "bool":
        return isinstance(value, bool)
    if base in ("list", "List", "tuple", "set"):
        return isinstance(value, (list, tuple, set))
    if base in ("dict", "Dict", "Mapping"):
        return isinstance(value, dict)
    # Unknown/opaque types (Path, dataclasses) are passed through; the op's
    # own validation remains authoritative.
    return True


def validate_arguments(spec: OpSpec, arguments: dict) -> None:
    if not isinstance(arguments, dict):
        raise ValueError("arguments 必须是对象")
    params = _public_params(spec)
    unknown = sorted(set(arguments) - set(params))
    if unknown:
        raise ValueError(f"{spec.name} 不接受参数：{', '.join(unknown)}")
    for name, param in params.items():
        if param["required"] and name not in arguments:
            raise ValueError(f"{spec.name} 缺少必填参数：{name}")
        if name in arguments and not _type_matches(param["type"], arguments[name]):
            raise ValueError(
                f"{spec.name}.{name} 需要 {param['type']}，收到 {type(arguments[name]).__name__}"
            )


def call_op(name: str, arguments: dict | None = None, confirm: bool = False) -> Any:
    load_ops()
    spec = OPS.get(name)
    if spec is None:
        raise ValueError(f"未知原子操作：{name}")
    args = {} if arguments is None else arguments
    validate_arguments(spec, args)
    if name not in READ_ONLY_OPS and not confirm:
        raise PermissionError(
            f"{name} 是写操作：请显式传 confirm=true（本机 stdio 会话）"
        )
    return spec.fn(**args)


def _text_result(value: Any, is_error: bool = False) -> dict:
    text = json.dumps(_jsonable(value), ensure_ascii=False, indent=2)
    return {
        "content": [{"type": "text", "text": text}],
        "isError": bool(is_error),
    }


def _error(req_id: Any, code: int, message: str, data: Any = None) -> dict:
    err = {"code": code, "message": message}
    if data is not None:
        err["data"] = data
    return {"jsonrpc": "2.0", "id": req_id, "error": err}


def _ok(req_id: Any, result: Any) -> dict:
    return {"jsonrpc": "2.0", "id": req_id, "result": result}


def handle_request(message: dict) -> dict | None:
    """Handle one JSON-RPC message; None means a notification (no response)."""
    if not isinstance(message, dict):
        return _error(None, -32600, "Invalid Request")
    req_id = message.get("id")
    method = message.get("method")
    if message.get("jsonrpc") != "2.0" or not isinstance(method, str):
        return _error(req_id, -32600, "Invalid Request")
    if method == "notifications/initialized" or method == "notifications/cancelled":
        return None
    if method == "initialize":
        params = message.get("params") or {}
        requested = str(params.get("protocolVersion") or "")
        protocol = requested if requested in _SUPPORTED_PROTOCOLS else DEFAULT_PROTOCOL
        return _ok(req_id, {
            "protocolVersion": protocol,
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
        })
    if method == "ping":
        return _ok(req_id, {})
    if method == "tools/list":
        return _ok(req_id, {
            "tools": [
                {
                    "name": "list_ops",
                    "description": "List Touitsu atomic operations, read/write classification and JSON schemas.",
                    "inputSchema": {
                        "type": "object", "properties": {}, "additionalProperties": False,
                    },
                },
                {
                    "name": "call_op",
                    "description": "Call one Touitsu atomic op. Write ops require confirm=true.",
                    "inputSchema": {
                        "type": "object",
                        "properties": {
                            "name": {"type": "string"},
                            "arguments": {"type": "object", "default": {}},
                            "confirm": {"type": "boolean", "default": False},
                        },
                        "required": ["name"],
                        "additionalProperties": False,
                    },
                },
            ]
        })
    if method == "tools/call":
        params = message.get("params") or {}
        tool = params.get("name")
        args = params.get("arguments") or {}
        try:
            if tool == "list_ops":
                return _ok(req_id, _text_result(list_ops_payload()))
            if tool == "call_op":
                if not isinstance(args, dict):
                    raise ValueError("arguments 必须是对象")
                op_name = args.get("name")
                if not isinstance(op_name, str) or not op_name:
                    raise ValueError("缺少 name")
                value = call_op(
                    op_name,
                    args.get("arguments") or {},
                    confirm=bool(args.get("confirm")),
                )
                return _ok(req_id, _text_result(value))
            return _error(req_id, -32602, f"未知工具：{tool}")
        except Exception as exc:
            return _ok(req_id, _text_result({"error": str(exc)}, is_error=True))
    if method == "shutdown":
        return _ok(req_id, {})
    return _error(req_id, -32601, f"Method not found: {method}")


def run_stdio(
    data_dir: str = "data",
    instream: IO[str] | None = None,
    outstream: IO[str] | None = None,
) -> None:
    """Run the newline-delimited JSON-RPC loop. ``data_dir`` is reserved for
    future path defaults; tools currently take explicit paths."""
    del data_dir  # explicit paths keep the protocol stateless and testable
    instream = instream or sys.stdin
    outstream = outstream or sys.stdout
    for line in instream:
        line = (line or "").strip()
        if not line:
            continue
        try:
            message = json.loads(line)
        except json.JSONDecodeError as exc:
            response = _error(None, -32700, f"Parse error: {exc.msg}")
        else:
            try:
                response = handle_request(message)
            except Exception as exc:  # never let one bad call kill the server
                response = _error(message.get("id") if isinstance(message, dict) else None, -32603, str(exc))
        if response is not None:
            outstream.write(json.dumps(response, ensure_ascii=False, separators=(",", ":")) + "\n")
            outstream.flush()
