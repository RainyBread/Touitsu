from __future__ import annotations

import json

import typer

from .core import catalog, lookup

app = typer.Typer(help="Touitsu offline dictionary operations")


@app.command()
def search(word: str, mdx_path: str, index_dir: str = "data/index"):
    """Look up a headword in one mdx."""
    for r in lookup.lookup_exact(mdx_path, word, index_dir):
        typer.echo(f"== {r['key']} ==")
        typer.echo(r["html"])


@app.command()
def prefix(word: str, mdx_path: str, index_dir: str = "data/index", limit: int = 30):
    """List headwords starting with a prefix."""
    for k in lookup.lookup_prefix(mdx_path, word, index_dir, limit):
        typer.echo(k)


@app.command()
def deinflect(word: str):
    """Show dictionary-form candidates for an inflected word."""
    for r in lookup.deinflect_word(word):
        typer.echo(f"{r['word']}  {' → '.join(r['trace'])}")


@app.command()
def scan(source_dirs: list[str], catalog_db: str = "data/catalog.db"):
    """Register dictionaries from source folders (read-only)."""
    rows = catalog.scan_catalog(source_dirs, catalog_db)
    typer.echo(f"{len(rows)} dictionaries registered")


@app.command()
def ls(catalog_db: str = "data/catalog.db"):
    """List registered dictionaries."""
    for d in catalog.list_dictionaries(catalog_db):
        flag = "on " if d["enabled"] else "off"
        typer.echo(f"[{flag}] {d['name']}  {','.join(d['tags'])}")


@app.command()
def readings(
    mdx_path: str = typer.Argument(None),
    index_dir: str = "data/index",
    all_dicts: bool = typer.Option(False, "--all", help="Build for all enabled dictionaries"),
    catalog_db: str = "data/catalog.db",
):
    """Build UniDic kanji->kana reading index (one mdx, or --all)."""
    from .core import readings as rd

    if all_dicts:
        for d in catalog.list_dictionaries(catalog_db):
            if d["enabled"]:
                stats = rd.build_reading_index(d["mdx_path"], index_dir, cache_db="data/readings_cache.db")
                typer.echo(f"{d['name']}: +{stats['added']} (total {stats['total_readings']})")
    elif mdx_path:
        stats = rd.build_reading_index(mdx_path, index_dir, cache_db="data/readings_cache.db")
        typer.echo(f"+{stats['added']} (total {stats['total_readings']})")
    else:
        typer.echo("provide an mdx path or --all")
        raise typer.Exit(1)


@app.command()
def diagnose(mdx_path: str):
    """Report repairable issues in a dictionary (read-only)."""
    from .core import repair

    typer.echo(json.dumps(repair.diagnose_dictionary(mdx_path), ensure_ascii=False, indent=2))


@app.command()
def repair_cmd(
    mdx_path: str,
    ops: str = "fix_entry_links",
    output_dir: str = "data/repair",
):
    """Repair a dictionary into a NEW mdx (source untouched)."""
    from .core import repair as rp

    res = rp.repair_dictionary(mdx_path, ops.split(","), output_dir)
    typer.echo(json.dumps(
        {k: res[k] for k in ("output_path", "stats", "entries_before", "entries_after")},
        ensure_ascii=False, indent=2,
    ))


@app.command()
def build(
    source: str,
    output_path: str = typer.Option("", "--output", "-o", help="输出 mdx 路径；留空则写入 data/build/"),
    output_dir: str = "data/build",
    fmt: str = typer.Option("auto", "--format", help="auto/jsonl/json/csv/tsv/html"),
    key_column: str = "",
    html_column: str = "",
    html_selector: str = "[data-key]",
    encoding: str = "utf-8",
    title: str = "",
    description: str = "",
    merge: str = "merge",
    emit_aliases: bool = True,
    overwrite: bool = False,
):
    """Build a new mdx from JSONL/JSON/CSV/TSV/HTML (source read-only)."""
    from .core import build as bd

    res = bd.build_dictionary(
        source,
        output_path=output_path,
        output_dir=output_dir,
        fmt=fmt,
        key_column=key_column,
        html_column=html_column,
        html_selector=html_selector,
        encoding=encoding,
        title=title,
        description=description,
        merge=merge,
        emit_aliases=emit_aliases,
        overwrite=overwrite,
    )
    typer.echo(json.dumps(res, ensure_ascii=False, indent=2))
    if not res.get("verify", {}).get("ok"):
        raise typer.Exit(1)


@app.command()
def frequency(index_dir: str = "data/index", catalog_db: str = "data/catalog.db", output_db: str = "data/frequency.db"):
    """Build word-frequency (dictionary-coverage) index for ranking."""
    from .core import frequency as fq

    typer.echo(json.dumps(fq.build_frequency_index(index_dir, catalog_db, output_db), ensure_ascii=False))


@app.command()
def corpus_import(
    corpus_path: str,
    freq_db: str = "data/frequency.db",
    source: str = "",
    encoding: str = "utf-8",
):
    """Import a user-supplied corpus frequency list (TSV/CSV/JSONL)."""
    from .core.frequency import import_corpus

    typer.echo(json.dumps(
        import_corpus(corpus_path, freq_db, source=source, encoding=encoding),
        ensure_ascii=False, indent=2,
    ))


@app.command()
def migrate(
    action: str = typer.Option("dry-run", help="dry-run | apply | rollback"),
    data_dir: str = "data",
):
    """Upgrade/rollback catalog schema, groups and index names (with backup)."""
    from .core import migrate as mg

    if action == "dry-run":
        typer.echo(json.dumps(mg.plan(data_dir), ensure_ascii=False, indent=2))
    elif action == "apply":
        typer.echo(json.dumps(mg.apply(data_dir), ensure_ascii=False, indent=2))
    elif action == "rollback":
        typer.echo(json.dumps(mg.rollback(data_dir), ensure_ascii=False, indent=2))
    else:
        typer.echo("action 仅支持 dry-run/apply/rollback")
        raise typer.Exit(2)


@app.command()
def mcp(data_dir: str = "data"):
    """Run the MCP stdio server (tools: list_ops / call_op)."""
    from .mcp import run_stdio

    run_stdio(data_dir=data_dir)


@app.command()
def serve(
    port: int = 8765,
    data_dir: str = "data",
    host: str = typer.Option(None, help="覆盖绑定地址"),
    open_browser: bool = typer.Option(False, "--open", help="启动后打开浏览器"),
):
    """Start the server per network mode (localhost/lan/off) and print access info."""
    import uvicorn
    import webbrowser
    import threading
    from pathlib import Path as _P
    from .core import config as cfg, network
    from .api.server import create_app

    config_path = str(_P(data_dir) / "config.json")
    net = cfg.get_config(config_path)["network"]
    mode = net["mode"]
    bind = host or network.resolve_bind(mode)
    if mode != "lan" and bind not in ("127.0.0.1", "localhost", "::1"):
        typer.echo("拒绝启动：非局域网模式不允许绑定公网地址；如需局域网访问请把 network.mode 设为 lan。")
        raise typer.Exit(2)
    app = create_app(data_dir=data_dir)
    if mode == "lan":
        addr = network.lan_address()
        token = network.get_pairing_token(data_dir)
        typer.echo(f"模式: 局域网 (bind {bind}:{port})")
        if addr:
            typer.echo(f"局域网地址: http://{addr}:{port}")
        typer.echo(f"mDNS 名: http://{net['mdns_name']}.local:{port}（需系统/路由支持）")
        typer.echo(f"配对 token（写操作配对）: {token}")
        typer.echo("移动端默认只读；写操作需配对会话。不支持公网暴露/HTTPS 高级 API。")
    else:
        typer.echo(f"模式: {mode} (bind {bind}:{port})")
        typer.echo(f"本地地址: http://127.0.0.1:{port}")
    if open_browser:
        threading.Timer(1.2, lambda: webbrowser.open(f"http://127.0.0.1:{port}")).start()
    uvicorn.run(app, host=bind, port=port)


if __name__ == "__main__":
    app()