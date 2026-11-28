import pytest

from touitsu.core.config import get_config, set_config, validate_root


def test_get_config_defaults(tmp_path):
    cfg = get_config(str(tmp_path / "config.json"))
    assert isinstance(cfg["source_roots"], list)
    assert len(cfg["source_roots"]) >= 1


def test_validate_root(tmp_path):
    good = tmp_path / "good"
    good.mkdir()
    (good / "a.mdx").write_bytes(b"")
    assert validate_root(str(good))["ok"] is True
    assert validate_root(str(good))["mdx_count"] == 1
    assert validate_root(str(tmp_path / "missing"))["ok"] is False
    empty = tmp_path / "empty"
    empty.mkdir()
    assert "未发现" in validate_root(str(empty))["error"]


def test_set_config_roundtrip(tmp_path):
    good = tmp_path / "good"
    good.mkdir()
    (good / "a.mdx").write_bytes(b"")
    cfg = str(tmp_path / "config.json")
    set_config(cfg, [str(good)])
    assert get_config(cfg)["source_roots"] == [str(good)]


def test_set_config_rejects_invalid(tmp_path):
    cfg = str(tmp_path / "config.json")
    with pytest.raises(ValueError, match="目录不存在"):
        set_config(cfg, [str(tmp_path / "missing")])


def test_defaults_frequency_off_and_network_localhost(tmp_path):
    from touitsu.core.config import get_config

    cfg = get_config(str(tmp_path / "config.json"))
    assert cfg["ranking"]["frequency"]["enabled"] is False
    assert cfg["ranking"]["frequency"]["corpus_sort"] is False
    assert cfg["network"]["mode"] == "localhost"


def test_set_config_preserves_other_settings(tmp_path):
    good = tmp_path / "good"
    good.mkdir()
    (good / "a.mdx").write_bytes(b"")
    cfg = str(tmp_path / "config.json")
    from touitsu.core.config import set_setting

    set_setting(cfg, "network.mode", "lan")
    set_setting(cfg, "ranking.frequency.enabled", True)
    set_config(cfg, [str(good)])
    full = get_config(cfg)
    assert full["source_roots"] == [str(good)]
    assert full["network"]["mode"] == "lan"
    assert full["ranking"]["frequency"]["enabled"] is True


def test_set_setting(tmp_path):
    from touitsu.core.config import get_config, set_setting

    cfg = str(tmp_path / "config.json")
    set_setting(cfg, "ranking.frequency.enabled", True)
    set_setting(cfg, "ranking.frequency.corpus_sort", True)
    assert get_config(cfg)["ranking"]["frequency"]["enabled"] is True
    assert get_config(cfg)["ranking"]["frequency"]["corpus_sort"] is True
    set_setting(cfg, "network.mode", "lan")
    assert get_config(cfg)["network"]["mode"] == "lan"
    with pytest.raises(ValueError):
        set_setting(cfg, "network.mode", "public")
    with pytest.raises(ValueError):
        set_setting(cfg, "ranking.frequency.enabled", "yes")
    set_setting(cfg, "security.allow_external_resources", True)
    set_setting(cfg, "unidic.path", "D:/unidic")
    set_setting(cfg, "search.masonry_mode", "column")
    full = get_config(cfg)
    assert full["security"]["allow_external_resources"] is True
    assert full["unidic"]["path"] == "D:/unidic"
    assert full["search"]["masonry_mode"] == "column"
    with pytest.raises(ValueError):
        set_setting(cfg, "search.masonry_mode", "diagonal")

def test_set_config_ignores_stale_existing_roots_but_rejects_new_missing(tmp_path):
    good = tmp_path / "good"
    good.mkdir()
    (good / "a.mdx").write_bytes(b"")
    cfg = str(tmp_path / "config.json")
    # Seed an invalid legacy root as if it came from the default config.
    import json
    from pathlib import Path
    Path(cfg).write_text(json.dumps({"source_roots": [str(tmp_path / "missing")]}), encoding="utf-8")
    warnings = []
    set_config(cfg, [str(tmp_path / "missing"), str(good)], warnings_out=warnings)
    assert get_config(cfg)["source_roots"] == [str(good)]
    assert warnings
    with pytest.raises(ValueError, match="目录不存在"):
        set_config(cfg, [str(tmp_path / "new-missing")])


def test_unidic_backend_validation(tmp_path):
    from touitsu.core.config import set_setting
    cfg = str(tmp_path / "config.json")
    set_setting(cfg, "unidic.backend", "fugashi")
    assert get_config(cfg)["unidic"]["backend"] == "fugashi"
    with pytest.raises(ValueError):
        set_setting(cfg, "unidic.backend", "cli")
