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


if __name__ == "__main__":
    app()