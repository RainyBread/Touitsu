from touitsu.core import lookup


def test_reader_cache_capacity_prevents_lru_thrash(monkeypatch):
    lookup._READER_CACHE.clear()
    monkeypatch.setattr(lookup, "_READER_CACHE_SIZE", 40)
    opened = []

    class FakeReader:
        def __init__(self, path):
            opened.append(path)

    monkeypatch.setattr(lookup, "LazyMDict", FakeReader)
    paths = [f"C:/fake/dict_{i}.mdx" for i in range(52)]
    try:
        # Reproduce the old fixed-40 behaviour: 52 enabled dictionaries thrash.
        for path in paths:
            lookup.get_reader(path)
        assert len(lookup._READER_CACHE) == 40

        assert lookup.ensure_reader_cache_capacity(52) == 68
        for path in paths:
            lookup.get_reader(path)
        opened_after_fill = len(opened)

        # With the grown cache, repeated scans over all 52 dictionaries reuse
        # every reader: no LazyMDict rebuilds at all.
        for _ in range(2):
            for path in paths:
                lookup.get_reader(path)
        assert len(opened) == opened_after_fill
        # Capacity never shrinks when the filtered dictionary set is smaller.
        assert lookup.ensure_reader_cache_capacity(5) == 68
    finally:
        lookup._READER_CACHE.clear()
