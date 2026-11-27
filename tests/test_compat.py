import pytest
from mdict_utils.base.writemdict import MDictWriter

from touitsu.core.compat import inspect_compatibility


@pytest.fixture()
def media_mdx(tmp_path):
    entries = {
        "猫": '<img src="x.png"><style>body{color:red}</style>',
        "犬": '<audio src="y.mp3"></audio><svg></svg>',
        "鳥": "plain text",
        "魚": '@media (prefers-color-scheme: dark){body{background:#000}}',
    }
    p = tmp_path / "media.mdx"
    with open(p, "wb") as f:
        MDictWriter(entries, title="M", description="").write(f)
    return p


def test_inspect_detects_risks(media_mdx):
    report = inspect_compatibility(str(media_mdx), sample=10)
    types = {i["type"] for i in report["issues"]}
    assert "img" in types
    assert "audio" in types
    assert "svg" in types
    assert "inline_style" in types
    assert "dark_media" in types
    assert report["sampled"] == 4


def test_inspect_clean(tmp_path):
    p = tmp_path / "clean.mdx"
    with open(p, "wb") as f:
        MDictWriter({"猫": "plain"}, title="C", description="").write(f)
    report = inspect_compatibility(str(p))
    assert report["issues"] == []