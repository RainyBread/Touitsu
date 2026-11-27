import json
from pathlib import Path

from mdict_utils.base.writemdict import MDictWriter

from touitsu.core import testcorpus
from touitsu.core.lookup import lookup_exact, lookup_prefix, lookup_suffix

CORPUS = Path(__file__).with_name("data") / "test_words.json"


def test_snapshot_is_valid_and_deidentified():
    data = json.loads(CORPUS.read_text(encoding="utf-8"))
    assert not testcorpus.validate_corpus(data)
    assert len(data["words"]) >= 20
    raw = CORPUS.read_text(encoding="utf-8")
    assert "mdx" not in raw.lower()
    assert "\\\\" not in raw and "/" not in raw
    scripts = {w["script"] for w in data["words"]}
    assert {"kana", "kanji", "mixed"} <= scripts
    assert any(w["duplicate_key"] for w in data["words"])


def test_snapshot_words_roundtrip_through_synthetic_mdx(tmp_path):
    data = json.loads(CORPUS.read_text(encoding="utf-8"))
    entries = {
        w["word"]: f"fixture entry for {w['word']}" for w in data["words"]
    }
    mdx = tmp_path / "corpus.mdx"
    with open(mdx, "wb") as f:
        MDictWriter(entries, title="Corpus", description="").write(f)
    index = tmp_path / "index"
    for word in list(entries)[:30]:
        assert lookup_exact(str(mdx), word, str(index))
    sample = next(iter(entries))
    assert sample in lookup_prefix(str(mdx), sample[:1], str(index))
    assert sample in lookup_suffix(str(mdx), sample[-1:], str(index))


def test_sampler_covers_strata_and_dedupes():
    dictionaries = [
        ("a", ["猫", "ねこ", "猫", "abc", "東京タワー"]),
        ("b", ["犬", "いぬ", "123", "漢字"]),
    ]
    words = testcorpus.sample_words(dictionaries, per_dict=4, max_words=20)
    assert len({w["word"] for w in words}) == len(words)
    assert all("source_bucket" in w and "path" not in w for w in words)
    assert len({w["script"] for w in words}) >= 2
