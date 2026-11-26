from touitsu.core.japanese import katakana_to_hiragana, norm_key


def test_katakana_conversion():
    assert katakana_to_hiragana("ネコ") == "ねこ"
    assert katakana_to_hiragana("テスト") == "てすと"
    assert katakana_to_hiragana("引き上げる") == "引き上げる"


def test_norm_key():
    assert norm_key("ネコ") == "ねこ"
    assert norm_key("ＴＥＳＴ") == "test"
    assert norm_key(" ABC ") == "abc"