"""Config-driven dictionary build pipeline (roadmap M4, executable subset)."""
from .pipeline import (
    BuildEntry,
    build_dictionary,
    pack_mdx,
    parse_source,
    to_intermediate,
    verify_pack,
)

__all__ = [
    "BuildEntry",
    "build_dictionary",
    "pack_mdx",
    "parse_source",
    "to_intermediate",
    "verify_pack",
]
