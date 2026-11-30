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
    assert m["kana_base"] == "ネコ"
    assert m["lemma"] == "猫"
    assert m["pos1"] == "名詞"
    assert m["accent"] == "1"


def test_accent_data_restores_base_form_reading_and_pitch():
    # The UI shows the dictionary form, not the inflected surface.
    m = accent_data("食べさせられた")["morphemes"][0]
    assert m["lemma"] == "食べる"
    assert m["kana_base"] == "タベル"
    assert m["accent"] == "2"
    assert m["c_form"] == "未然形-一般"
    assert accent_data("走った")["morphemes"][0]["kana_base"] == "ハシル"
    assert accent_data("美しかった")["morphemes"][0]["kana_base"] == "ウツクシイ"
    # A dictionary-form kana surface with a kanji lemma is not "inflected".
    assert accent_data("ある")["morphemes"][0]["c_form"].startswith("終止形")


def test_accent_data_keeps_multi_value_accent():
    # UniDic represents some words with more than one accepted accent.
    m = accent_data("取り扱う")["morphemes"][0]
    assert m["accent"] == "0,5"
    assert m["nucleus"] is None


def test_accent_data_hashi():
    data = accent_data("橋")
    assert data["morphemes"][0]["nucleus"] == 2  # 尾高


def test_accent_data_empty():
    data = accent_data("")
    assert data["morphemes"] == []