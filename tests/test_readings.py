from pathlib import Path

import pytest

from touitsu.core.readings import (
    ReadingEngine,
    build_reading_index,
    has_kanji,
    reading_matches,
)
from touitsu.core.lookup import lookup_exact

UNIDIC = Path(__file__).resolve().parents[2] / "unidic-cwj-202512"
pytestmark = pytest.mark.skipif(
    not UNIDIC.is_dir(), reason="UniDic dictionary not available"
)
fugashi = pytest.importorskip("fugashi")


def test_has_kanji():
    assert has_kanji("猫")
    assert has_kanji("引き上げる")
    assert not has_kanji("ねこ")
    assert not has_kanji("テスト")


def test_reading_for(tmp_path):
    eng = ReadingEngine(cache_db=tmp_path / "cache.db")
    assert eng.reading_for("猫") == "ねこ"
    assert eng.reading_for("引き上げる") == "ひきあげる"
    assert eng.reading_for("食べる") == "たべる"
    assert eng.reading_for("ねこ") is None  # pure kana skipped
    eng.close()


def test_reading_cache_persists(tmp_path):
    cache = tmp_path / "cache.db"
    eng1 = ReadingEngine(cache_db=cache)
    eng1.reading_for("日本語")
    eng1.close()
    eng2 = ReadingEngine(cache_db=cache)
    assert eng2._cached("日本語") is not None
    eng2.close()


def test_build_and_lookup_by_reading(sample_mdx, index_dir, tmp_path):
    stats = build_reading_index(
        str(sample_mdx), str(index_dir), cache_db=tmp_path / "cache.db"
    )
    assert stats["total_readings"] >= 2  # 猫, 引き上げる
    # kana query now hits kanji headword via reading
    res = lookup_exact(str(sample_mdx), "ねこ", str(index_dir))
    keys = {r["key"] for r in res}
    assert "猫" in keys and "ネコ" in keys
    res2 = lookup_exact(str(sample_mdx), "ひきあげる", str(index_dir))
    assert "引き上げる" in {r["key"] for r in res2}


def test_reading_matches_empty_without_table(sample_mdx, index_dir):
    from touitsu.core.mdxio import ensure_key_index

    db = ensure_key_index(str(sample_mdx), str(index_dir))
    assert reading_matches(db, "ねこ") == []

def test_explicit_missing_mecab_backend_falls_back_to_fugashi(tmp_path):
    import pytest
    from touitsu.core import tokenizer
    from touitsu.core.readings import _DEFAULT_UNIDIC

    backends = tokenizer.available_backends()
    if not backends["fugashi"] or backends["mecab"]:
        pytest.skip("needs fugashi and no MeCab binding")
    if not (_DEFAULT_UNIDIC / "sys.dic").is_file():
        pytest.skip("UniDic not available")
    tagger = tokenizer.get_tokenizer(_DEFAULT_UNIDIC, tmp_path, backend="mecab")
    assert tagger.backend == "fugashi"
