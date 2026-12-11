from scripts.pitch_rule_audit import aria_nucleus


def test_aria_nucleus_parses_fall_and_heiban():
    assert aria_nucleus("ナケ＼") == 2
    assert aria_nucleus("ハタラケ＼") == 4
    assert aria_nucleus("タベ＼ル") == 2
    assert aria_nucleus("タベヨ＼ー") == 3
    assert aria_nucleus("ハタ￣ラコ＼ー") == 4
    assert aria_nucleus("ナク￣") == 0
    assert aria_nucleus("アビ（ヨ＼ー）") == 3


def test_aria_nucleus_handles_devoiced_and_unparseable_labels():
    assert aria_nucleus("{キ}（テ＼）") == 2
    assert aria_nucleus("オヨ＼ク°") == 2
    assert aria_nucleus("音调图") is None
    assert aria_nucleus("") is None
