import pytest
from mdict_utils.base.writemdict import MDictWriter


ENTRIES = {
    "引き上げる": "<ruby>引<rt>ひ</rt></ruby>き<ruby>上<rt>あ</rt></ruby>げる<br>to raise",
    "ひきあげる": " kana entry ",
    "猫": "ねこ<br>cat",
    "ネコ": "katakana entry",
    "テスト": "test entry",
}


@pytest.fixture()
def sample_mdx(tmp_path):
    path = tmp_path / "sample.mdx"
    writer = MDictWriter(ENTRIES, title="Sample", description="fixture dictionary")
    with open(path, "wb") as f:
        writer.write(f)
    return path


@pytest.fixture()
def sample_mdd(tmp_path):
    path = tmp_path / "sample.mdd"
    resources = {
        "\\audio\\neko.mp3": b"FAKE_MP3_BYTES",
        "\\pic\\cat.png": b"FAKE_PNG_BYTES",
        "\\style.css": b"body{color:red}",
    }
    writer = MDictWriter(resources, title="res", description="", is_mdd=True)
    with open(path, "wb") as f:
        writer.write(f)
    return path


@pytest.fixture()
def index_dir(tmp_path):
    d = tmp_path / "index"
    d.mkdir()
    return d