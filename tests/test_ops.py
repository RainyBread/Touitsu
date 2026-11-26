import touitsu.core.lookup  # noqa: F401  (registers ops)
from touitsu.core.ops import OPS


def test_ops_registered():
    expected = {
        "dictionary_info",
        "lookup_exact",
        "lookup_prefix",
        "get_resource",
    }
    assert expected <= set(OPS)


def test_ops_schema():
    for spec in OPS.values():
        schema = spec.schema()
        assert schema["name"] == spec.name
        assert schema["description"]
        for pname, p in schema["parameters"].items():
            assert "type" in p
            assert isinstance(p["required"], bool)


def test_ops_callable(sample_mdx, index_dir):
    res = OPS["lookup_exact"].fn(str(sample_mdx), "猫", str(index_dir))
    assert res and res[0]["key"] == "猫"