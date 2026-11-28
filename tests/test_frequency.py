import pytest
from mdict_utils.base.writemdict import MDictWriter

from touitsu.core.catalog import scan_catalog
from touitsu.core.frequency import (
    build_frequency_index,
    frequency_map,
    frequency_reference,
    rank_by_frequency,
)
from touitsu.core.mdxio import ensure_key_index


def test_rank_by_frequency():
    items = [{"key": "テスト"}, {"key": "猫"}, {"key": "根子"}]
    freq = {"猫": 10, "てすと": 2}  # 根子 absent -> 0; テスト normalizes to てすと
    ranked = rank_by_frequency(items, freq, lambda x: x["key"])
    assert [r["key"] for r in ranked] == ["猫", "テスト", "根子"]


def test_build_frequency_coverage(tmp_path):
    root = tmp_path / "dicts"
    # two dictionaries sharing 猫; 犬 only in one
    for name, entries in [
        ("A", {"猫": "cat", "犬": "dog"}),
        ("B", {"猫": "cat", "鳥": "bird"}),
    ]:
        d = root / name
        d.mkdir(parents=True)
        with open(d / f"{name}.mdx", "wb") as f:
            MDictWriter(entries, title=name, description="").write(f)
    catalog_db = str(tmp_path / "catalog.db")
    rows = scan_catalog([str(root)], catalog_db)
    index_dir = str(tmp_path / "index")
    for r in rows:
        ensure_key_index(r["mdx_path"], index_dir)
    out = str(tmp_path / "frequency.db")
    stats = build_frequency_index(index_dir, catalog_db, out)
    assert stats["dicts"] == 2
    fmap = frequency_map(out)
    assert fmap["猫"] == 2  # in both dictionaries
    assert fmap["犬"] == 1
    assert fmap["鳥"] == 1


def test_frequency_reference_structure(tmp_path):
    from touitsu.core.frequency import frequency_reference

    root = tmp_path / "dicts"
    d = root / "A"
    d.mkdir(parents=True)
    with open(d / "A.mdx", "wb") as f:
        MDictWriter({"猫": "cat"}, title="A", description="").write(f)
    catalog_db = str(tmp_path / "catalog.db")
    rows = scan_catalog([str(root)], catalog_db)
    index_dir = str(tmp_path / "index")
    for r in rows:
        ensure_key_index(r["mdx_path"], index_dir)
    freq_db = str(tmp_path / "frequency.db")
    build_frequency_index(index_dir, catalog_db, freq_db)
    refs = frequency_reference(["猫"], freq_db, index_dir, catalog_db)
    assert len(refs) == 1
    item = refs[0]
    assert item["headword"] == "猫"
    assert item["count"] == 1
    assert item["dict_id"] == rows[0]["id"]
    assert item["source_anchor"] == f"{rows[0]['id']}:猫"

def test_import_corpus_and_reference(tmp_path):
    from touitsu.core.frequency import corpus_map, corpus_status, import_corpus, rank_by_corpus

    freq_db = str(tmp_path / "frequency.db")
    corpus = tmp_path / "corpus.tsv"
    corpus.write_text("word\tcount\trank\n猫\t100\t1\n犬\t50\t2\n猫\t20\t1\n", encoding="utf-8")
    stats = import_corpus(str(corpus), freq_db)
    assert stats["words"] == 2
    fmap = corpus_map(freq_db)
    assert fmap["猫"]["count"] == 120
    assert fmap["猫"]["rank"] == 1
    assert corpus_status(freq_db)["words"] == 2

    refs = frequency_reference(["猫", "鳥"], freq_db, str(tmp_path / "index"), str(tmp_path / "catalog.db"))
    cat = next(x for x in refs if x["headword"] == "猫")
    bird = next(x for x in refs if x["headword"] == "鳥")
    assert cat["corpus_count"] == 120
    assert cat["corpus_rank"] == 1
    assert bird["corpus_count"] == 0

    ranked = rank_by_corpus(
        [{"key": "鳥"}, {"key": "犬"}, {"key": "猫"}], fmap, lambda x: x["key"]
    )
    assert [x["key"] for x in ranked] == ["猫", "犬", "鳥"]


def test_rebuild_frequency_preserves_corpus(tmp_path):
    from touitsu.core.frequency import corpus_map, import_corpus

    root = tmp_path / "dicts"
    d = root / "A"
    d.mkdir(parents=True)
    with open(d / "A.mdx", "wb") as f:
        MDictWriter({"猫": "cat"}, title="A", description="").write(f)
    catalog_db = str(tmp_path / "catalog.db")
    scan_catalog([str(root)], catalog_db)
    freq_db = str(tmp_path / "frequency.db")
    corpus = tmp_path / "corpus.tsv"
    corpus.write_text("猫\t100\t1\n", encoding="utf-8")
    import_corpus(str(corpus), freq_db)
    build_frequency_index(str(tmp_path / "index"), catalog_db, freq_db)
    assert corpus_map(freq_db)["猫"]["count"] == 100
