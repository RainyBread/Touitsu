from __future__ import annotations

import unicodedata

_KATAKANA_START = 0x30A1
_HIRAGANA_START = 0x3041
_OFFSET = _KATAKANA_START - _HIRAGANA_START


def katakana_to_hiragana(text: str) -> str:
    out = []
    for ch in text:
        code = ord(ch)
        if _KATAKANA_START <= code <= 0x30F6:
            out.append(chr(code - _OFFSET))
        else:
            out.append(ch)
    return "".join(out)


def norm_key(text: str) -> str:
    """Normalize a lookup key: NFKC, katakana -> hiragana, casefold."""
    text = unicodedata.normalize("NFKC", text)
    text = katakana_to_hiragana(text)
    return text.casefold().strip()


# Rule tuple: (suffix, replacement, reason, tier, priority, min_stem)
# tier 0 = irregular/suppletive, 1 = row-specific, 2 = class-generic,
# 3 = loose/auxiliary/copula. Lower tier wins before suffix length.
_Rule = tuple[str, str, str, int, int, int]
_RULES: list[_Rule] = []


def _add(suffix: str, repl: str, reason: str, tier: int = 2, priority: int = 100, min_stem: int = 1) -> None:
    if suffix:
        _RULES.append((suffix, repl, reason, tier, priority, min_stem))


_EXACT_SURU = {
    "した": "する", "して": "する", "しろ": "する", "せよ": "する",
    "される": "する", "させる": "する", "させられる": "する",
}

# ---- irregular / suppletive (tier 0) ----
for _s, _r, _name in [
    ("行った", "行く", "行く促音過去"),
    ("行って", "行く", "行く促音て形"),
    ("行っている", "行く", "行くている"),
    ("行っていた", "行く", "行くていた"),
    ("行っています", "行く", "行くています"),
    ("行っていました", "行く", "行くていました"),
    ("いった", "いく", "いく促音過去"),
    ("いって", "いく", "いく促音て形"),
    ("来させる", "来る", "来る使役"),
    ("来させられる", "来る", "来る使役受身"),
    ("来い", "来る", "来る命令"),
    ("こさせる", "くる", "くる使役"),
    ("こさせられる", "くる", "くる使役受身"),
    ("こい", "くる", "くる命令"),
    ("よかった", "いい", "いい過去"),
    ("よくない", "いい", "いい否定"),
    ("よくなかった", "いい", "いい否定過去"),
    ("よくて", "いい", "いいて形"),
    ("よければ", "いい", "いい仮定"),
    ("よく", "いい", "いい連用"),
]:
    # Whole-word irregulars (e.g. 行った/よかった) need min_stem=0.
    _add(_s, _r, _name, 0, 1, 0)

# ---- godan rows ----
# final, a-row, i-row, e-row, o-row
_GODAN = [
    ("う", "わ", "い", "え", "お"),
    ("く", "か", "き", "け", "こ"),
    ("ぐ", "が", "ぎ", "げ", "ご"),
    ("す", "さ", "し", "せ", "そ"),
    ("つ", "た", "ち", "て", "と"),
    ("ぬ", "な", "に", "ね", "の"),
    ("ぶ", "ば", "び", "べ", "ぼ"),
    ("む", "ま", "み", "め", "も"),
    ("る", "ら", "り", "れ", "ろ"),
]
_TE = {
    "う": "って", "つ": "って", "る": "って",
    "む": "んで", "ぬ": "んで", "ぶ": "んで",
    "く": "いて", "ぐ": "いで", "す": "して",
}
_TA = {
    "う": "った", "つ": "った", "る": "った",
    "む": "んだ", "ぬ": "んだ", "ぶ": "んだ",
    "く": "いた", "ぐ": "いだ", "す": "した",
}
for _u, _a, _i, _e, _o in _GODAN:
    # polite
    _add(_i + "ます", _u, f"五段{_u}ます", 1, 10)
    _add(_i + "ません", _u, f"五段{_u}ません", 1, 11)
    _add(_i + "ました", _u, f"五段{_u}ました", 1, 12)
    _add(_i + "ませんでした", _u, f"五段{_u}ませんでした", 1, 13)
    _add(_i + "ましょう", _u, f"五段{_u}ましょう", 1, 14)
    # negatives
    _add(_a + "ない", _u, f"五段{_u}ない", 1, 20)
    _add(_a + "なかった", _u, f"五段{_u}なかった", 1, 21)
    _add(_a + "なくて", _u, f"五段{_u}なくて", 1, 22)
    _add(_a + "なければ", _u, f"五段{_u}なければ", 1, 23)
    _add(_a + "ないで", _u, f"五段{_u}ないで", 1, 24)
    _add(_a + "ず", _u, f"五段{_u}ず", 1, 25)
    _add(_a + "ぬ", _u, f"五段{_u}ぬ", 1, 26)
    # passive / causative
    _add(_a + "れる", _u, f"五段{_u}受身", 1, 30)
    _add(_a + "れます", _u, f"五段{_u}受身ます", 1, 31)
    _add(_a + "せる", _u, f"五段{_u}使役", 1, 32)
    _add(_a + "せます", _u, f"五段{_u}使役ます", 1, 33)
    _add(_a + "せられる", _u, f"五段{_u}使役受身", 1, 34)
    # volitional / conditional / imperative / potential
    _add(_o + "う", _u, f"五段{_u}意向", 1, 40)
    _add(_e + "ば", _u, f"五段{_u}仮定", 1, 41)
    _add(_e, _u, f"五段{_u}命令", 3, 70)
    _add(_e + "る", _u, f"五段{_u}可能", 1, 42)
    _add(_e + "ます", _u, f"五段{_u}可能ます", 1, 43)
    # te / ta
    _te = _TE[_u]
    _ta = _TA[_u]
    _add(_te, _u, f"五段{_u}て形", 1, 50)
    _add(_ta, _u, f"五段{_u}過去", 1, 51)
    _add(_te + "いる", _u, f"五段{_u}ている", 1, 52)
    _add(_te + "いた", _u, f"五段{_u}ていた", 1, 53)
    _add(_te + "います", _u, f"五段{_u}ています", 1, 54)
    _add(_te + "いました", _u, f"五段{_u}ていました", 1, 55)
    _add(_te + "いない", _u, f"五段{_u}ていない", 1, 56)
    _add(_te + "おく", _u, f"五段{_u}ておく", 3, 60)
    _add(_te + "しまう", _u, f"五段{_u}てしまう", 3, 61)
    _add(_te + "みる", _u, f"五段{_u}てみる", 3, 62)
    # desiderative / while / appearance / too much / easy-hard
    _add(_i + "たい", _u, f"五段{_u}たい", 1, 44)
    _add(_i + "たかった", _u, f"五段{_u}たかった", 1, 45)
    _add(_i + "たくない", _u, f"五段{_u}たくない", 1, 46)
    _add(_i + "ながら", _u, f"五段{_u}ながら", 2, 80)
    _add(_i + "そう", _u, f"五段{_u}そう", 2, 81)
    _add(_i + "すぎる", _u, f"五段{_u}すぎる", 2, 82)
    _add(_i + "やすい", _u, f"五段{_u}やすい", 2, 83)
    _add(_i + "にくい", _u, f"五段{_u}にくい", 2, 84)

# ---- ichidan ----
# Ichidan stems end in an i/e-row kana (食べ, 見, 起き); an a-row stem
# before the same suffix is the godan negative/causative stem (書か, 話さ).
# Remember these suffixes so deinflect() can reject that class mismatch.
_ICHIDAN_SUFFIXES: set[str] = set()
for _s, _r, _name, _tier, _pri in [
    ("ます", "る", "一段ます", 1, 10),
    ("ません", "る", "一段ません", 1, 11),
    ("ました", "る", "一段ました", 1, 12),
    ("ませんでした", "る", "一段ませんでした", 1, 13),
    ("ましょう", "る", "一段ましょう", 1, 14),
    ("ない", "る", "一段ない", 1, 20),
    ("なかった", "る", "一段なかった", 1, 21),
    ("なくて", "る", "一段なくて", 1, 22),
    ("なければ", "る", "一段なければ", 1, 23),
    ("ないで", "る", "一段ないで", 1, 24),
    ("た", "る", "一段過去", 1, 50),
    ("て", "る", "一段て形", 1, 51),
    ("たら", "る", "一段たら", 2, 52),
    ("たり", "る", "一段たり", 2, 53),
    ("ている", "る", "一段ている", 2, 54),
    ("ていた", "る", "一段ていた", 2, 55),
    ("ています", "る", "一段ています", 2, 56),
    ("ていました", "る", "一段ていました", 2, 57),
    ("れば", "る", "一段仮定", 2, 60),
    ("ろ", "る", "一段命令", 3, 70),
    ("よ", "る", "一段命令", 3, 71),
    ("よう", "る", "一段意向", 2, 61),
    ("られる", "る", "一段受身/可能", 2, 30),
    ("させる", "る", "一段使役", 2, 32),
    ("させられる", "る", "一段使役受身", 2, 33),
    ("れる", "る", "ら抜き可能", 3, 90),
    ("たい", "る", "一段たい", 2, 44),
    ("たかった", "る", "一段たかった", 2, 45),
    ("たくない", "る", "一段たくない", 2, 46),
    ("ながら", "る", "一段ながら", 2, 80),
    ("そう", "る", "一段そう", 2, 81),
    ("すぎる", "る", "一段すぎる", 2, 82),
    ("やすい", "る", "一段やすい", 2, 83),
    ("にくい", "る", "一段にくい", 2, 84),
]:
    _add(_s, _r, _name, _tier, _pri)
    _ICHIDAN_SUFFIXES.add(_s)

# ---- suru ----
for _s, _name, _pri in [
    ("します", "するます", 10), ("しません", "するません", 11),
    ("しました", "するました", 12), ("しませんでした", "するませんでした", 13),
    ("しましょう", "するましょう", 14), ("しない", "するない", 20),
    ("しなかった", "するなかった", 21), ("しなくて", "するなくて", 22),
    ("しなければ", "するなければ", 23), ("しないで", "するないで", 24),
    ("して", "するて形", 50), ("した", "する過去", 51),
    ("しよう", "する意向", 40), ("すれば", "する仮定", 41),
    ("しろ", "する命令", 70), ("せよ", "する命令", 71),
    ("される", "する受身", 30), ("させる", "する使役", 32),
    ("させられる", "する使役受身", 33), ("しています", "するています", 56),
    ("していた", "するていた", 55), ("したい", "するたい", 44),
    ("しながら", "するながら", 80), ("しそう", "するそう", 81),
    ("しすぎる", "するすぎる", 82),
]:
    _add(_s, "する", _name, 1 if _s in ("しろ", "せよ") else 2, _pri)

# ---- kuru (kana and kanji surfaces where needed) ----
for _s, _r, _name, _pri in [
    ("きます", "くる", "くるます", 10), ("きません", "くる", "くるません", 11),
    ("きました", "くる", "くるました", 12), ("きませんでした", "くる", "くるませんでした", 13),
    ("こない", "くる", "くるない", 20), ("こなかった", "くる", "くるなかった", 21),
    ("こなくて", "くる", "くるなくて", 22), ("こなければ", "くる", "くるなければ", 23),
    ("きて", "くる", "くるて形", 50), ("きた", "くる", "くる過去", 51),
    ("こよう", "くる", "くる意向", 40), ("くれば", "くる", "くる仮定", 41),
    ("こられる", "くる", "くる受身", 30), ("こさせる", "くる", "くる使役", 32),
    ("こさせられる", "くる", "くる使役受身", 33), ("こい", "くる", "くる命令", 70),
    ("きています", "くる", "くることができる", 56),
]:
    _add(_s, _r, _name, 0 if _s in ("こさせる", "こさせられる", "こい") else 1, _pri, 0)

# ---- i-adjective ----
for _s, _r, _name, _tier, _pri in [
    ("かった", "い", "い形容詞過去", 1, 10),
    ("くなかった", "い", "い形容詞否定過去", 1, 11),
    ("くない", "い", "い形容詞否定", 1, 12),
    ("くて", "い", "い形容詞て形", 1, 13),
    ("ければ", "い", "い形容詞仮定", 2, 20),
    ("かったら", "い", "い形容詞たら", 2, 21),
    ("かったり", "い", "い形容詞たり", 2, 22),
    ("く", "い", "い形容詞連用", 2, 30),
    ("そう", "い", "い形容詞そう", 1, 5),
    ("さ", "い", "い形容詞名詞化", 3, 41),
    ("すぎる", "い", "い形容詞すぎる", 3, 42),
]:
    _add(_s, _r, _name, _tier, _pri)

# ---- na-adjective / noun / copula (tier 3, single-char stems need >=2) ----
for _s, _r, _name, _pri in [
    ("だった", "", "形容動詞過去", 10),
    ("じゃない", "", "形容動詞否定", 11),
    ("ではない", "", "形容動詞否定", 12),
    ("じゃなかった", "", "形容動詞否定過去", 13),
    ("ではなかった", "", "形容動詞否定過去", 14),
    ("でした", "", "形容動詞過去敬体", 15),
    ("じゃありません", "", "形容動詞否定敬体", 16),
    ("ではありません", "", "形容動詞否定敬体", 17),
    ("じゃありませんでした", "", "形容動詞否定過去敬体", 18),
    ("ではありませんでした", "", "形容動詞否定過去敬体", 19),
    ("ならば", "", "形容動詞仮定", 20),
    ("なら", "", "形容動詞仮定", 21),
    ("だろう", "", "形容動詞推量", 22),
    ("でしょう", "", "形容動詞推量", 23),
    ("で", "", "形容動詞連用", 30),
    ("に", "", "形容動詞連用", 31),
    ("な", "", "形容動詞連体", 32),
    ("だ", "", "断定", 33),
    ("です", "", "丁寧断定", 34),
]:
    _add(_s, _r, _name, 1 if len(_s) >= 2 else 3, _pri, 1)


_A_ROW_TO_U = {
    "か": "く", "が": "ぐ", "さ": "す", "た": "つ", "な": "ぬ",
    "は": "ふ", "ば": "ぶ", "ま": "む", "ら": "る", "わ": "う",
}
_E_ROW = set("けげせぜてでねへべぺめれ")

# Sound-change endings belong to a lexical verb stem. They must not be
# applied inside an auxiliary/adjectival chain: なかった is ない + た, not a
# godan う past, so 食べさせなかった must never yield 食べさせなかう.
_GODAN_SOUND_CHANGE = set(_TA.values()) | set(_TE.values())
_AUXILIARY_CHAIN_ENDINGS = (
    "ませんでした", "ません", "ました", "ます",
    "なかった", "なくて", "ないで",
    "でした", "だった", "かった", "くなかった",
    "じゃなかった", "ではなかった",
)


def _inside_auxiliary_chain(word: str, suffix: str) -> bool:
    """True when ``suffix`` sits inside a longer auxiliary ending."""
    return any(
        len(aux) > len(suffix) and aux.endswith(suffix) and word.endswith(aux)
        for aux in _AUXILIARY_CHAIN_ENDINGS
    )


_CAUSATIVE_AUX_TAILS = (
    "ませんでした", "ません", "ました", "ます", "なかった", "た", "て",
    "れば", "たら", "たり",
)


def _causative_direct(word: str) -> tuple[str, str] | None:
    """Match a causative/passive suffix directly at ``word``'s end."""
    for suffix in (
        "させられる", "させられた", "させる", "させた",
        "させます", "させました", "させません", "させませんでした",
        "せられる", "せられた", "せる", "せた",
        "せます", "せました", "せません",
        # Bare stems left after stripping a tense/negative auxiliary.
        "させられ", "させ", "せられ", "せ",
    ):
        if not word.endswith(suffix) or len(word) <= len(suffix):
            continue
        prefix = word[: -len(suffix)]
        # A bare せ after さ is する's causative stem, not a godan-す stem
        # (させなかった must not become す).
        if suffix == "せ" and len(prefix) < 2:
            continue
        last = prefix[-1]
        if last in _A_ROW_TO_U:
            return prefix[:-1] + _A_ROW_TO_U[last], suffix
        if last in _E_ROW:
            return prefix + "る", suffix
    return None


def _causative_base(word: str) -> tuple[str, str] | None:
    """Disambiguate させる/させられる by the stem's final kana.

    Godan causative stems end in an a-row kana (書か+せる)；ichidan stems
    end in an e-row kana (食べ+させる). This is a small, high-value heuristic.

    The auxiliary chain after the causative (なかった, ませんでした, て, …)
    is stripped first so 食べさせられなかった resolves to 食べる as a
    tier-0 candidate, not only the shorter 食べさせられた form.
    """
    direct = _causative_direct(word)
    if direct:
        return direct
    for tail in _CAUSATIVE_AUX_TAILS:
        if not word.endswith(tail) or len(word) <= len(tail):
            continue
        direct = _causative_direct(word[: -len(tail)])
        if direct:
            base, matched = direct
            return base, matched + tail
    return None


def deinflect(word: str, max_depth: int = 4, limit: int = 60) -> list[dict]:
    """Generate dictionary-form candidates for an inflected Japanese word.

    This is a class-aware suffix engine, not a POS tagger: candidates are
    hypotheses, ordered by tier (irregular > row-specific > generic > loose)
    and then by fewer steps/longer matched suffix. The caller resolves them
    against dictionary indexes; a candidate that does not exist is invisible.
    """
    original = (word or "").strip()
    if not original:
        return []
    normalized = norm_key(original)
    results: list[dict] = [{"word": original, "trace": []}]
    seen = {normalized}
    if normalized in _EXACT_SURU:
        exact = _EXACT_SURU[normalized]
        seen.add(exact)
        results.append({
            "word": exact,
            "trace": [f"{normalized}→{exact}（する活用）"],
            "_depth": 0,
            "_tier": 0,
            "_suffix": len(normalized),
            "_priority": 0,
        })
    causative = _causative_base(normalized)
    if causative:
        base, matched = causative
        if base not in seen:
            seen.add(base)
            results.append({
                "word": base,
                "trace": [f"{matched}→{base[-1]}（使役/使役受身·词干判定）"],
                "_depth": 0,
                "_tier": 0,
                "_suffix": len(matched),
                "_priority": 0,
            })
    frontier = [(normalized, [], 0)]
    for depth in range(1, max_depth + 1):
        next_frontier = []
        for current, trace, _ in frontier:
            for suffix, repl, reason, tier, priority, min_stem in _RULES:
                if not current.endswith(suffix):
                    continue
                # A sound-change ending (った/いた/…/って) belongs to a verb
                # stem, never to an auxiliary/adjectival chain. Likewise the
                # generic ichidan た/て must not be peeled off inside なかった,
                # なくて, でした, ….
                if suffix in _GODAN_SOUND_CHANGE and _inside_auxiliary_chain(
                    current, suffix
                ):
                    continue
                if suffix in ("た", "て") and (
                    _inside_auxiliary_chain(current, suffix)
                    or any(
                        current.endswith(other) and len(other) > len(suffix)
                        for other in _GODAN_SOUND_CHANGE
                    )
                ):
                    continue
                stem = current[: -len(suffix)]
                if len(stem) < min_stem:
                    continue
                if (
                    suffix in _ICHIDAN_SUFFIXES
                    and stem
                    and stem[-1] in _A_ROW_TO_U
                ):
                    continue
                cand = stem + repl
                if not cand or cand in seen:
                    continue
                seen.add(cand)
                new_trace = trace + [f"{suffix}→{repl}（{reason}）"]
                results.append({
                    "word": cand,
                    "trace": new_trace,
                    "_depth": depth,
                    "_tier": tier,
                    "_suffix": len(suffix),
                    "_priority": priority,
                })
                next_frontier.append((cand, new_trace, depth))
                if len(results) >= limit * 2:
                    break
            if len(results) >= limit * 2:
                break
        frontier = next_frontier
        if not frontier or len(results) >= limit * 2:
            break
    head = results[0]
    rest = sorted(
        results[1:],
        key=lambda r: (
            r["_tier"], r["_depth"], -r["_suffix"], r["_priority"], len(r["word"])
        ),
    )
    rest = _prefer_polite_ichidan(rest, normalized)
    rest = rest[: max(0, limit - 1)]
    cleaned = [head] + [{"word": r["word"], "trace": r["trace"]} for r in rest]
    return cleaned


def _prefer_polite_ichidan(candidates: list[dict], original: str) -> list[dict]:
    """Keep ambiguous godan potential-polite forms behind ichidan polite forms.

    ``食べます`` is both ichidan 食べる + ます and a godan-ぶ potential form
    (食ぶ + べます). The suffix rules cannot know which reading is intended, but
    the ichidan hypothesis is far more common for an e-row stem. Move only the
    potential-form hypotheses down; ordinary godan polite forms such as
    書きます→書く stay where their longer suffix put them.
    """
    polite = ("ます", "ました", "ません", "ませんでした", "ましょう")
    if not original.endswith(polite):
        return candidates

    def is_potential(cand: dict) -> bool:
        return any("可能" in step for step in cand.get("trace", []))

    if not any(is_potential(c) for c in candidates):
        return candidates
    if not any(not is_potential(c) for c in candidates):
        return candidates
    # Stable partition: ordinary hypotheses first, potential forms last.
    return [c for c in candidates if not is_potential(c)] + [
        c for c in candidates if is_potential(c)
    ]
