from touitsu.core.trim import trim_candidates


def test_trim_candidates_removes_last_token_recursively():
    assert trim_candidates("猫が好き", ["猫", "が", "好き"]) == [
        "猫が好き", "猫が", "猫",
    ]


def test_trim_candidates_skips_punctuation_and_duplicates():
    assert trim_candidates("猫。", ["猫", "。"]) == ["猫。", "猫"]


def test_trim_candidates_empty():
    assert trim_candidates("", []) == []
