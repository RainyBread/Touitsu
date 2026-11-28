import json
from pathlib import Path

import pytest

from touitsu.core.build import (
    BuildEntry,
    build_dictionary,
    pack_mdx,
    parse_source,
    to_intermediate,
    verify_pack,
)
from touitsu.core.lookup import lookup_exact
from touitsu.core.ops import OPS


def test_build_ops_registered():
    assert {
        "parse_source",
        "to_intermediate",
        "pack_mdx",
        "verify_pack",
        "build_dictionary",
    } <= set(OPS)


def test_parse_jsonl_kaikki_like(tmp_path):
    src = tmp_path / "words.jsonl"
    rows = [
        {
            "word": "猫",
            "pos": "noun",
            "sounds": [{"ipa": "/neko/"}],
            "senses": [{"glosses": ["cat"], "examples": [{"text": "猫が好き"}]}],
            "forms": [{"form": "ねこ"}],
        },
        {"headword": "犬", "gloss": "dog"},
    ]
    src.write_text(
        "\n".join(json.dumps(r, ensure_ascii=False) for r in rows),
        encoding="utf-8",
    )
    entries = parse_source(str(src))
    assert [e.key for e in entries] == ["猫", "犬"]
    assert "cat" in entries[0].html
    assert "/neko/" in entries[0].html
    assert entries[0].aliases == ["ねこ"]
    assert "dog" in entries[1].html


def test_build_jsonl_roundtrip_and_alias(tmp_path):
    src = tmp_path / "words.jsonl"
    rows = [
        {"word": "猫", "definition": "cat", "aliases": ["ねこ", "ネコ"]},
        {"word": "犬", "definition": "dog"},
    ]
    src.write_text(
        "\n".join(json.dumps(r, ensure_ascii=False) for r in rows),
        encoding="utf-8",
    )
    original = src.read_bytes()
    out = tmp_path / "built.mdx"
    result = build_dictionary(str(src), output_path=str(out), title="BuildTest")
    assert result["source_unchanged"] is True
    assert src.read_bytes() == original
    assert result["verify"]["ok"] is True
    assert result["verify"]["total_entries"] == 4  # 2 words + 2 aliases
    assert result["verify"]["aliases"] == 2
    assert lookup_exact(str(out), "猫", str(tmp_path / "index"))[0]["html"].find("cat") >= 0
    # alias resolves through @@@LINK
    assert "cat" in lookup_exact(str(out), "ねこ", str(tmp_path / "index"))[0]["html"]


def test_build_csv_with_configured_columns(tmp_path):
    src = tmp_path / "words.csv"
    src.write_text(
        "head,body\n猫,<b>cat</b>\n犬,<b>dog</b>\n",
        encoding="utf-8",
    )
    out = tmp_path / "csv.mdx"
    result = build_dictionary(
        str(src),
        output_path=str(out),
        key_column="head",
        html_column="body",
    )
    assert result["parsed_entries"] == 2
    assert result["verify"]["ok"] is True
    html = lookup_exact(str(out), "猫", str(tmp_path / "index"))[0]["html"]
    assert "<b>cat</b>" in html
    assert 'data-source-anchor="words.csv:2"' in html


def test_build_html_fragment_contract(tmp_path):
    src = tmp_path / "entry.html"
    src.write_text(
        '<html><body><h1>猫</h1><p>cat</p></body></html>',
        encoding="utf-8",
    )
    out = tmp_path / "html.mdx"
    result = build_dictionary(str(src), output_path=str(out))
    assert result["parsed_entries"] == 1
    assert result["verify"]["ok"] is True
    assert "cat" in lookup_exact(str(out), "猫", str(tmp_path / "index"))[0]["html"]


def test_parse_html_directory_mixes_multi_and_single_entry_files(tmp_path):
    src = tmp_path / "htmls"
    src.mkdir()
    (src / "a.html").write_text(
        '<div data-key="猫"><p>cat</p></div><div data-key="犬"><p>dog</p></div>',
        encoding="utf-8",
    )
    (src / "b.html").write_text("<h1>鳥</h1><p>bird</p>", encoding="utf-8")
    entries = parse_source(str(src))
    assert [e.key for e in entries] == ["猫", "犬", "鳥"]


def test_merge_and_alias_collision_rules():
    entries = [
        BuildEntry("猫", "<p>first</p>", ["neko"]),
        BuildEntry("猫", "<p>second</p>"),
        BuildEntry("neko", "<p>real word</p>"),
    ]
    merged = to_intermediate(entries)
    assert "<p>first</p>" in merged["猫"]
    assert "<p>second</p>" in merged["猫"]
    assert merged["neko"] == "<p>real word</p>"


def test_alias_conflict_is_rejected():
    entries = [
        BuildEntry("猫", "<p>cat</p>", ["neko"]),
        BuildEntry("犬", "<p>dog</p>", ["neko"]),
    ]
    with pytest.raises(ValueError, match="别名冲突"):
        to_intermediate(entries)


def test_pack_refuses_to_overwrite_and_verify_dead_links(tmp_path):
    entries = {"猫": '<a href="entry://missing">x</a> cat'}
    out = tmp_path / "dead.mdx"
    pack_mdx(entries, str(out))
    with pytest.raises(FileExistsError):
        pack_mdx(entries, str(out))
    verify = verify_pack(str(out), expected_entries=1)
    assert verify["ok"] is False
    assert verify["dead_entry_links"] == 1


def test_build_output_must_differ_from_source(tmp_path):
    src = tmp_path / "words.jsonl"
    src.write_text('{"word":"猫","definition":"cat"}\n', encoding="utf-8")
    with pytest.raises(ValueError, match="输出路径不能与源文件相同"):
        build_dictionary(str(src), output_path=str(src))
