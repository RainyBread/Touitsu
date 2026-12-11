from touitsu.core.japanese import deinflect


def candidates(word):
    return {r["word"] for r in deinflect(word)}


def test_ichidan():
    assert "食べる" in candidates("食べなかった")
    assert "食べる" in candidates("食べます")
    assert "見る" in candidates("見て")


def test_godan():
    assert "書く" in candidates("書きました")
    assert "買う" in candidates("買わない")
    assert "泳ぐ" in candidates("泳いだ")
    assert "話す" in candidates("話した")
    assert "死ぬ" in candidates("死んで")
    assert "呼ぶ" in candidates("呼ばれる")
    assert "読む" in candidates("読ませる")


def test_adjective():
    assert "高い" in candidates("高かった")
    assert "高い" in candidates("高くない")


def test_suru_kuru():
    assert "勉強する" in candidates("勉強します")
    assert "くる" in candidates("こなかった")


def test_original_included():
    res = deinflect("猫")
    assert res[0] == {"word": "猫", "trace": []}


def test_japanese_common_forms():
    cases = {
        "買って": "買う",
        "待って": "待つ",
        "取って": "取る",
        "書いて": "書く",
        "泳いで": "泳ぐ",
        "話して": "話す",
        "死んで": "死ぬ",
        "読んだ": "読む",
        "書きません": "書く",
        "書きませんでした": "書く",
        "食べさせる": "食べる",
        "食べさせられる": "食べる",
        "書かせる": "書く",
        "書かせられる": "書く",
        "話させる": "話す",
        "行かせる": "行く",
        "書ける": "書く",
        "食べれる": "食べる",
        "静かだった": "静か",
        "学生です": "学生",
        "猫じゃない": "猫",
        "よかった": "いい",
        "高そう": "高い",
        "書きたい": "書く",
        "行っている": "行く",
    }
    for inflected, base in cases.items():
        words = [r["word"] for r in deinflect(inflected)]
        assert base in words, f"{inflected}: {words}"


def test_false_positive_order():
    assert deinflect("行った")[1]["word"] == "行く"
    assert deinflect("した")[1]["word"] == "する"
    assert deinflect("静かだった")[1]["word"] == "静か"
    assert deinflect("よかった")[1]["word"] == "いい"


def test_causative_auxiliary_chain_keeps_base_first():
    assert deinflect("食べさせられなかった")[1]["word"] == "食べる"
    assert deinflect("食べさせませんでした")[1]["word"] == "食べる"
    assert deinflect("書かせなかった")[1]["word"] == "書く"
    assert deinflect("行かせられなかった")[1]["word"] == "行く"


def test_auxiliary_tail_is_not_reinflected_as_godan():
    # なかった is ない + た. Its った must never be peeled off as a godan
    # past ending (なかう/なかっる), and なくて must not become なくる.
    for word in ("食べさせなかった", "食べなかった", "書かなかった"):
        words = [r["word"] for r in deinflect(word)]
        assert "食べる" in words or "書く" in words
        assert not any(w.endswith("なかう") for w in words), (word, words)
        assert not any("なかっる" in w for w in words), (word, words)
    assert "なくる" not in [r["word"] for r in deinflect("なくて")]
    assert "書かる" not in [r["word"] for r in deinflect("書かなかった")]
    assert "高かう" not in [r["word"] for r in deinflect("高かった")]


def test_polite_ichidan_precedes_ambiguous_godan_potential():
    # 食べます can be read as ichidan 食べる+ます or as a potential form of
    # 食ぶ. The former is the common reading and must lead the list.
    words = [r["word"] for r in deinflect("食べます")]
    assert words.index("食べる") < words.index("食ぶ")
    # Ordinary godan polite forms must not be displaced by a bogus ichidan
    # hypothesis; 書きます should still lead with 書く.
    assert deinflect("書きます")[1]["word"] == "書く"