import pytest

from touitsu.core.tags import (
    UNKNOWN,
    create_tag,
    display_for,
    get_tag_display,
    set_tag_display_mapping,
)


def test_defaults_cover_known_tags():
    reg = get_tag_display()
    for internal in ["ja_zh", "zh_ja", "ja_ja", "dual", "grammar", "pitch"]:
        assert reg[internal]["label"]
        assert reg[internal]["color"].startswith("#")


def test_display_never_leaks_internal_id():
    reg = get_tag_display()
    assert display_for("ja_zh", reg)["label"] == "日中"
    # unknown internal id must fall back, never echo the raw id
    out = display_for("some_internal_field", reg)
    assert out["label"] != "some_internal_field"
    assert out["label"] == reg[UNKNOWN]["label"]


def test_set_mapping_persists(tmp_path):
    cfg = str(tmp_path / "tag_display.json")
    set_tag_display_mapping(cfg, "ja_zh", label="日中词典", color="#AA0000")
    reg = get_tag_display(cfg)
    assert reg["ja_zh"]["label"] == "日中词典"
    assert reg["ja_zh"]["color"] == "#AA0000"
    # untouched fields keep defaults
    assert reg["ja_zh"]["bg"] == "#FDECEC"


def test_set_mapping_validates_color(tmp_path):
    cfg = str(tmp_path / "tag_display.json")
    with pytest.raises(ValueError):
        set_tag_display_mapping(cfg, "ja_zh", color="red")
    with pytest.raises(ValueError):
        set_tag_display_mapping(cfg, "ja_zh", bg="#GGGGGG")
    with pytest.raises(ValueError):
        set_tag_display_mapping(cfg, "", label="x")
    with pytest.raises(ValueError):
        set_tag_display_mapping(cfg, "ja_zh", label="   ")


def test_unknown_override_gets_fallback_base(tmp_path):
    cfg = str(tmp_path / "tag_display.json")
    set_tag_display_mapping(cfg, "custom_tag", label="自定义", color="#123456")
    reg = get_tag_display(cfg)
    assert reg["custom_tag"]["label"] == "自定义"
    assert reg["custom_tag"]["bg"]  # fallback bg present


def test_corrupt_config_falls_back(tmp_path):
    cfg = tmp_path / "tag_display.json"
    cfg.write_text("{ not json", encoding="utf-8")
    reg = get_tag_display(str(cfg))
    assert reg["ja_zh"]["label"] == "日中"


def test_create_custom_tag_is_hidden_and_reusable(tmp_path):
    cfg = str(tmp_path / "tag_display.json")
    tag = create_tag(cfg, "惯用语")
    assert tag["id"].startswith("custom_")
    assert tag["label"] == "惯用语"
    assert tag["id"] not in {v["label"] for v in get_tag_display(cfg).values()}
    again = create_tag(cfg, "惯用语")
    assert again["id"] == tag["id"]
    with pytest.raises(ValueError):
        create_tag(cfg, "   ")