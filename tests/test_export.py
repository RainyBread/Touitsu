import csv
import io
import zipfile

import pytest
from mdict_utils.base.writemdict import MDictWriter

from touitsu.core import export
from touitsu.core.mdxio import ensure_key_index


@pytest.fixture()
def export_dict(tmp_path):
    root = tmp_path / "dict"
    root.mkdir()
    mdx = root / "Export.mdx"
    mdd = root / "Export.mdd"
    entries = {
        "猫": '<a href="sound://audio/neko.mp3">play</a><br>ねこ<br>cat',
        "犬": "dog",
        "ひきあげる": "to raise",
    }
    with open(mdx, "wb") as f:
        MDictWriter(entries, title="Export", description="").write(f)
    with open(mdd, "wb") as f:
        MDictWriter(
            {"\\audio\\neko.mp3": b"FAKE_MP3"},
            title="r", description="", is_mdd=True,
        ).write(f)
    return {
        "id": "exportdict",
        "name": "Export",
        "mdx_path": str(mdx),
        "mdd_path": str(mdd),
        "mdd_paths": [str(mdd)],
        "dir": str(root),
        "tags": ["ja_zh", "grammar"],
    }


def test_anki_csv_export(export_dict, tmp_path):
    result = export.anki_export(
        [{"dict_id": "exportdict", "key": "猫"}, {"dict_id": "exportdict", "key": "ひきあげる"}],
        [export_dict],
        str(tmp_path / "index"),
    )
    assert result["media_type"].startswith("text/csv")
    assert result["notes"] == 2
    text = result["content"].decode("utf-8-sig")
    rows = list(csv.DictReader(io.StringIO(text)))
    assert rows[0]["Word"] == "猫"
    assert "cat" in rows[0]["Definition"]
    assert rows[1]["Reading"] == "ひきあげる"
    assert rows[0]["Tags"] == "ja_zh grammar"


def test_anki_zip_includes_audio(export_dict, tmp_path):
    result = export.anki_export(
        [{"dict_id": "exportdict", "key": "猫"}],
        [export_dict],
        str(tmp_path / "index"),
        include_audio=True,
    )
    assert result["media_type"] == "application/zip"
    assert result["audio"] == 1
    with zipfile.ZipFile(io.BytesIO(result["content"])) as zf:
        names = zf.namelist()
        assert "anki.csv" in names
        assert "README.txt" in names
        media = [n for n in names if n.startswith("media/")]
        assert media and media[0].endswith(".mp3")
        with zf.open(media[0]) as f:
            assert f.read() == b"FAKE_MP3"
        csv_text = zf.read("anki.csv").decode("utf-8-sig")
        assert "[sound:" in csv_text


def test_anki_export_empty_and_invalid(export_dict, tmp_path):
    with pytest.raises(ValueError, match="没有选择"):
        export.anki_export([], [export_dict], str(tmp_path / "index"))
    with pytest.raises(ValueError, match="没有有效"):
        export.anki_export([{"dict_id": "", "key": ""}], [export_dict], str(tmp_path / "index"))


def test_export_reading_uses_built_reading_table(export_dict, tmp_path):
    # Seed a readings table directly; export must not invoke UniDic just to read it.
    db = ensure_key_index(export_dict["mdx_path"], str(tmp_path / "index"))
    import sqlite3
    con = sqlite3.connect(db)
    con.execute("CREATE TABLE IF NOT EXISTS readings(key TEXT PRIMARY KEY, reading_norm TEXT)")
    con.execute("INSERT OR REPLACE INTO readings VALUES(?,?)", ("猫", "ねこ"))
    con.commit()
    con.close()
    result = export.anki_export(
        [{"dict_id": "exportdict", "key": "猫"}],
        [export_dict],
        str(tmp_path / "index"),
    )
    rows = list(csv.DictReader(io.StringIO(result["content"].decode("utf-8-sig"))))
    assert rows[0]["Reading"] == "ねこ"
