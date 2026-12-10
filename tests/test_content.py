import os
from pathlib import Path

import pytest
from mdict_utils.base.writemdict import MDictWriter

from touitsu.core import content


@pytest.fixture()
def content_mdx(tmp_path):
    p = tmp_path / "content.mdx"
    entries = {
        "猫": "<p>猫が好きです。cat</p>",
        "犬": "<p>犬と散歩に行く</p>",
        "鳥": "<p>空を飛ぶ</p>",
        "ねこ": "@@@LINK=猫",
    }
    with open(p, "wb") as f:
        MDictWriter(entries, title="Content", description="").write(f)
    return p


def test_content_index_lifecycle(content_mdx, tmp_path):
    idx = tmp_path / "index"
    before = content.content_status(str(content_mdx), str(idx))
    assert before["indexed"] is False
    with pytest.raises(content.ContentIndexMissing):
        content.search_content(str(content_mdx), str(idx), "猫が好")

    built = content.build_content_index(str(content_mdx), str(idx))
    assert built["entries"] == 3  # redirects are not indexed
    assert built["skipped_redirects"] == 1
    after = content.content_status(str(content_mdx), str(idx))
    assert after["indexed"] is True
    assert after["current"] is True

    hit = content.search_content(str(content_mdx), str(idx), "猫が好")
    assert hit["items"][0]["key"] == "猫"
    assert "<mark>" in hit["items"][0]["snippet"]
    assert hit["short_query"] is False
    # Four characters also use the FTS path; the status hint must stay off.
    longer = content.search_content(str(content_mdx), str(idx), "猫が好き")
    assert longer["short_query"] is False

    short = content.search_content(str(content_mdx), str(idx), "猫")
    assert short["items"][0]["key"] == "猫"
    assert short["short_query"] is True

    # A changed source is marked stale and must not silently return old text.
    st = content_mdx.stat()
    os.utime(content_mdx, (st.st_atime, st.st_mtime + 10))
    stale = content.content_status(str(content_mdx), str(idx))
    assert stale["current"] is False
    with pytest.raises(content.ContentIndexMissing):
        content.search_content(str(content_mdx), str(idx), "猫が好")


def test_rebuild_all_content_reports_overall_percent(monkeypatch):
    percents = []

    def fake_build(mdx_path, index_dir, progress=None, cancel=None, force=False):
        if progress:
            progress("建立正文索引", 0, 10, 0.0)
            progress("建立正文索引", 10, 10, 100.0)
        return {"entries": 10, "path": "x", "skipped": False}

    monkeypatch.setattr(content, "build_content_index", fake_build)
    dicts = [
        {"id": "a", "name": "A", "mdx_path": "a.mdx"},
        {"id": "b", "name": "B", "mdx_path": "b.mdx"},
    ]
    content.rebuild_all_content(
        dicts, "index",
        progress=lambda phase, done, total, percent=None: percents.append(percent),
    )
    assert percents, "progress was never reported"
    assert percents[-1] == 100.0
    # The first dictionary may contribute at most half of the job; it must
    # never report 100% while the second dictionary is still pending.
    first_half = percents[: percents.index(100.0)]
    assert first_half
    assert max(first_half) <= 50.0
    assert percents.count(100.0) >= 1
