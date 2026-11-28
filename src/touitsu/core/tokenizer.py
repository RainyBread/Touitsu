"""Small tokenizer abstraction over MeCab bindings.

fugashi is the primary backend; it is itself a Python binding for MeCab's
compiled UniDic dictionary. An optional ``mecab-python3`` backend exists for
diagnostics/compatibility, but query-time code never shells out to the
``mecab`` CLI (that would spawn a process per word and make reading builds
unusably slow).
"""
from __future__ import annotations

import importlib.util
from pathlib import Path


class Token:
    __slots__ = ("surface", "feature")

    def __init__(self, surface: str, feature):
        self.surface = surface
        self.feature = feature


class MecabFeature:
    """CSV feature fields with the attrs used by readings/pitch."""

    __slots__ = ("fields",)

    def __init__(self, text: str):
        self.fields = (text or "").split(",")

    def __len__(self):
        return len(self.fields)

    def __getitem__(self, i):
        return self.fields[i] if 0 <= i < len(self.fields) else None

    @property
    def pron(self):
        return self[10] if len(self.fields) > 10 else None

    @property
    def lForm(self):
        return self[6] if len(self.fields) > 6 else None

    @property
    def lemma(self):
        return self[7] if len(self.fields) > 7 else None

    @property
    def aType(self):
        return self[13] if len(self.fields) > 13 else None


class Tokenizer:
    def __init__(self, backend: str, tagger, version: str):
        self.backend = backend
        self.version = version
        self._tagger = tagger

    def __call__(self, text: str):
        if self.backend == "mecab":
            node = self._tagger.parseToNode(text)
            while node is not None:
                surface = node.surface or ""
                if surface:
                    yield Token(surface, MecabFeature(node.feature))
                node = node.next
            return
        for node in self._tagger(text):
            yield node

    def close(self):
        return None


def available_backends() -> dict:
    return {
        "fugashi": importlib.util.find_spec("fugashi") is not None,
        "mecab": importlib.util.find_spec("MeCab") is not None,
    }


def mecab_version() -> str | None:
    try:
        import MeCab  # type: ignore

        return str(getattr(MeCab, "VERSION", "") or "") or None
    except Exception:
        return None


def backend_version(backend: str | None = None) -> str | None:
    """Human-readable backend version; never starts the mecab CLI."""
    if backend == "mecab":
        return mecab_version()
    try:
        import importlib.metadata

        fv = importlib.metadata.version("fugashi")
        mv = mecab_version()
        return f"fugashi {fv}" + (f" / MeCab {mv}" if mv else "（MeCab 绑定）")
    except Exception:
        return mecab_version()


def get_tokenizer(
    unidic_dir: str | Path,
    mecabrc_dir: str | Path,
    backend: str = "auto",
) -> Tokenizer:
    unidic_dir = Path(unidic_dir)
    mecabrc_dir = Path(mecabrc_dir)
    if not unidic_dir.is_dir():
        raise ValueError(f"UniDic 目录不存在：{unidic_dir}")
    rc = mecabrc_dir / "mecabrc"
    rc.parent.mkdir(parents=True, exist_ok=True)
    if not rc.exists():
        rc.write_text("", encoding="utf-8")
    args = f'-d "{unidic_dir}" -r "{rc}"'
    if backend == "auto":
        choices = ["fugashi", "mecab"]
    elif backend in ("fugashi", "mecab"):
        # An explicitly selected optional backend that is not installed must
        # not make pitch/readings silently disappear. Try the other binding
        # before reporting unavailable; the actual backend is on Tokenizer.
        choices = [backend] + [b for b in ("fugashi", "mecab") if b != backend]
    else:
        choices = [backend]
    errors = []
    for name in choices:
        try:
            if name == "fugashi":
                import fugashi  # type: ignore

                tagger = fugashi.Tagger(args)
                return Tokenizer("fugashi", tagger, str(getattr(fugashi, "__version__", "") or ""))
            if name == "mecab":
                import MeCab  # type: ignore

                tagger = MeCab.Tagger(args)
                return Tokenizer("mecab", tagger, str(getattr(MeCab, "VERSION", "") or ""))
        except Exception as exc:  # ImportError, RuntimeError, OSError
            errors.append(f"{name}: {exc}")
    raise ValueError(
        "没有可用的 UniDic 分词后端（需要 fugashi；可选 mecab-python3）："
        + "；".join(errors)
    )
