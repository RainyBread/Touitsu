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
