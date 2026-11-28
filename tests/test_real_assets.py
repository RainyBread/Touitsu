"""Opt-in real-MDX regression.

Never runs by default: set MDX_REAL_ASSETS=1 (or TOUITSU_REAL_ASSETS=1) and TOUITSU_DATA_DIR to the
app data directory (catalog.db + indexes). Reads only; writes nothing outside
a temporary index directory.
"""
import os
from pathlib import Path

import pytest

pytestmark = pytest.mark.skipif(
    os.environ.get("MDX_REAL_ASSETS") != "1"
    and os.environ.get("TOUITSU_REAL_ASSETS") != "1",
    reason="set MDX_REAL_ASSETS=1 (and TOUITSU_DATA_DIR) for real MDX regression",
)


def test_real_asset_snapshot_words_are_searchable(tmp_path):
    from touitsu.core import catalog
    from touitsu.core.lookup import lookup_exact
    from touitsu.core.mdxio import LazyMDict

    data_dir = Path(os.environ.get("TOUITSU_DATA_DIR", "data"))
    db = data_dir / "catalog.db"
    if not db.exists():
        pytest.skip("catalog.db not found")
    dictionaries = catalog.list_dictionaries_readonly(str(db))
    assert dictionaries
    index_dir = tmp_path / "index"
    checked = 0
    for d in dictionaries[:3]:
        path = d.get("mdx_path")
        if not path or not Path(path).exists():
            continue
        keys = [k for k in LazyMDict(path).keys()[:50] if k and not k.startswith("@@@LINK=")]
        for key in keys[:3]:
            assert lookup_exact(path, key, str(index_dir))
            checked += 1
    assert checked > 0
