from pathlib import Path

import pytest

from touitsu.core.pitch import accent_data

UNIDIC = Path(__file__).resolve().parents[2] / "unidic-cwj-202512"
pytestmark = pytest.mark.skipif(not UNIDIC.is_dir(), reason="UniDic not available")
fugashi = pytest.importorskip("fugashi")


def test_accent_data_cat():
    data = accent_data("猫")
    assert data["available"] is True
    m = data["morphemes"][0]
    assert m["pron"] == "ネコ"
    assert m["nucleus"] == 1  # 頭高


def test_accent_data_hashi():
    data = accent_data("橋")
    assert data["morphemes"][0]["nucleus"] == 2  # 尾高


def test_accent_data_empty():
    data = accent_data("")
    assert data["morphemes"] == []