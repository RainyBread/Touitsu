import io
import json

import pytest

from touitsu.mcp import (
    call_op,
    handle_request,
    list_ops_payload,
    run_stdio,
)


def test_initialize_and_tools_list():
    init = handle_request({
        "jsonrpc": "2.0", "id": 1, "method": "initialize",
        "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t"}},
    })
    assert init["result"]["protocolVersion"] == "2025-06-18"
    assert init["result"]["capabilities"]["tools"]["listChanged"] is False

    listed = handle_request({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    names = {t["name"] for t in listed["result"]["tools"]}
    assert {"list_ops", "call_op"} <= names


def test_list_ops_payload_includes_read_only_classification():
    payload = list_ops_payload()
    by_name = {op["name"]: op for op in payload["ops"]}
    assert by_name["lookup_exact"]["read_only"] is True
    assert by_name["set_priority"]["read_only"] is False
    assert by_name["set_priority"]["requires_confirmation"] is True
    assert "input_schema" in by_name["lookup_exact"]
    assert by_name["lookup_exact"]["input_schema"]["required"] == ["mdx_path", "word", "index_dir"]


def test_call_op_read_only_with_schema_validation(sample_mdx, index_dir):
    value = call_op(
        "lookup_exact",
        {"mdx_path": str(sample_mdx), "word": "猫", "index_dir": str(index_dir)},
    )
    assert value[0]["key"] == "猫"

    with pytest.raises(ValueError, match="缺少必填参数"):
        call_op("lookup_exact", {"mdx_path": str(sample_mdx), "word": "猫"})
    with pytest.raises(ValueError, match="不接受参数"):
        call_op("lookup_exact", {
            "mdx_path": str(sample_mdx), "word": "猫", "index_dir": str(index_dir),
            "nope": 1,
        })


def test_write_op_requires_confirmation(tmp_path):
    with pytest.raises(PermissionError, match="confirm=true"):
        call_op("set_storage_version", {
            "catalog_db": str(tmp_path / "catalog.db"), "version": 1,
        })


def test_tools_call_returns_json_text(sample_mdx, index_dir):
    response = handle_request({
        "jsonrpc": "2.0", "id": 3, "method": "tools/call",
        "params": {
            "name": "call_op",
            "arguments": {
                "name": "lookup_exact",
                "arguments": {
                    "mdx_path": str(sample_mdx),
                    "word": "猫",
                    "index_dir": str(index_dir),
                },
            },
        },
    })
    assert response["result"]["isError"] is False
    payload = json.loads(response["result"]["content"][0]["text"])
    assert payload[0]["key"] == "猫"

    write = handle_request({
        "jsonrpc": "2.0", "id": 4, "method": "tools/call",
        "params": {
            "name": "call_op",
            "arguments": {"name": "set_storage_version", "arguments": {
                "catalog_db": "x", "version": 1,
            }},
        },
    })
    assert write["result"]["isError"] is True
    assert "confirm=true" in write["result"]["content"][0]["text"]


def test_run_stdio_newline_protocol():
    inp = io.StringIO(
        json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}) + "\n"
        + json.dumps({"jsonrpc": "2.0", "id": 2, "method": "ping"}) + "\n"
    )
    out = io.StringIO()
    run_stdio(instream=inp, outstream=out)
    lines = [json.loads(line) for line in out.getvalue().splitlines()]
    assert lines[0]["id"] == 1
    assert lines[1]["result"] == {}
