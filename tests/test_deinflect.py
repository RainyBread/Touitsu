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