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
def frequency(index_dir: str = "data/index", catalog_db: str = "data/catalog.db", output_db: str = "data/frequency.db"):
    """Build word-frequency (dictionary-coverage) index for ranking."""
    from .core import frequency as fq

    typer.echo(json.dumps(fq.build_frequency_index(index_dir, catalog_db, output_db), ensure_ascii=False))


if __name__ == "__main__":
    app()