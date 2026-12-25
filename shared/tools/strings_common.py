"""Shared by build_strings.py and check_strings.py. Python 3 standard library only."""
import json
import re
from pathlib import Path

SHARED = Path(__file__).resolve().parent.parent
SOURCE = "en"
PLACEHOLDER = re.compile(r"\{([a-z][A-Za-z0-9]*)\}")
KEY = re.compile(r"[a-z][A-Za-z0-9]*(\.[A-Za-z0-9]+)+")
CATEGORIES = ("zero", "one", "two", "few", "many", "other")

# CLDR plural categories that whole numbers can use, as (needed, also allowed).
# "other" is always needed: both platforms fall back to it.
_ONE = ({"one", "other"}, set())
_ROMANCE = ({"one", "other"}, {"many"})
_EAST_SLAVIC = ({"one", "few", "many", "other"}, set())
_SOUTH_SLAVIC = ({"one", "few", "other"}, set())
_WEST_SLAVIC = ({"one", "few", "other"}, {"many"})
_NONE = ({"other"}, set())
PLURALS = {
    **{c: _NONE for c in "ja ko zh yue vi th lo km my id ms jv su bo dz ig yo wo to".split()},
    **{c: _ONE for c in (
        "en de nl fy lb af sv da nb nn no is fo fi et hu tr az tk uz ug kk ky mn el bg mk sq eu gl ka hy "
        "hi bn gu pa mr ne or as kn ml ta te si ur sd ps fa ku ckb "
        "sw am ti om so ha zu xh ss st nso tn ts ve nr sn ny ak ee ln mg rm fil tl").split()},
    **{c: _ROMANCE for c in "es fr it pt ca".split()},
    **{c: _EAST_SLAVIC for c in "ru uk be pl".split()},
    **{c: _SOUTH_SLAVIC for c in "sr hr bs ro mo".split()},
    **{c: _WEST_SLAVIC for c in "cs sk lt".split()},
    "sl": ({"one", "two", "few", "other"}, set()),
    "lv": ({"zero", "one", "other"}, set()),
    "he": ({"one", "two", "other"}, {"many"}),
    "ar": (set(CATEGORIES), set()),
    "cy": (set(CATEGORIES), set()),
    "mt": ({"one", "few", "many", "other"}, {"two"}),
    "ga": ({"one", "two", "few", "many", "other"}, set()),
    "gd": ({"one", "two", "few", "other"}, set()),
}
# Languages whose "one" form is used for 1 and nothing else, so it may leave out {count}.
EXACT_ONE = set(
    "en de nl fy lb af sv da nb nn no fo fi et hu tr az tk uz ug kk ky mn el bg sq eu gl ka mr ne or ml ta te ur sd "
    "ps ku ckb sw om so ha xh ss st tn ts ve nr sn ny ee rm es it ca pl cs sk ro mo sl he ar cy mt ga".split())
EXACT = {"two": {"ar", "he", "cy", "ga", "mt"}, "zero": {"ar", "cy"}}

RTL = {"ar", "he", "fa", "ur", "ps", "sd", "ckb", "ug", "yi", "dv"}


def base(lang):
    return lang.split("-")[0]


def _no_duplicates(pairs):
    out = {}
    for key, value in pairs:
        if key in out:
            raise ValueError(f"key appears twice: {key}")
        out[key] = value
    return out


def load_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"), object_pairs_hook=_no_duplicates)
    except ValueError as error:
        raise ValueError(f"{path}: {error}") from None


def languages(folder):
    """Language tags that have a file in the folder, English first."""
    tags = sorted(p.stem for p in Path(folder).glob("*.json"))
    return [t for t in tags if t == SOURCE] + [t for t in tags if t != SOURCE]


def value_of(entry):
    """An entry from en.json or another language, as a string or a {category: text} dict."""
    if isinstance(entry, dict):
        if "text" in entry:
            return entry["text"]
        if "plural" in entry:
            return entry["plural"]
    return entry


def forms(value):
    """[(category or None, text)]"""
    return list(value.items()) if isinstance(value, dict) else [(None, value)]


def names(text):
    """Placeholder names in order of first appearance."""
    return list(dict.fromkeys(PLACEHOLDER.findall(text)))


def order(english):
    """The argument order for a key: first appearance in the English text."""
    return names(english["other"] if isinstance(english, dict) else english)


def android_name(key):
    return key.replace(".", "_")


def android_qualifier(lang):
    """BCP-47 tag to Android folder suffix: he -> iw, pt-BR -> pt-rBR, zh-Hant -> b+zh+Hant."""
    if lang == SOURCE:
        return ""
    parts = lang.split("-")
    parts[0] = {"he": "iw", "id": "in", "yi": "ji", "tl": "fil"}.get(parts[0], parts[0])
    if len(parts) == 1:
        return "-" + parts[0]
    if len(parts) == 2 and re.fullmatch(r"[A-Z]{2}", parts[1]):
        return f"-{parts[0]}-r{parts[1]}"
    return "-b+" + "+".join(parts)
