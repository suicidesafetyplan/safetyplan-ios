#!/usr/bin/env python3
"""Checks shared/strings and shared/guide. Exit code 1 if anything is wrong.

  check_strings.py                 every language
  check_strings.py de fr           only these (English is always checked)
  check_strings.py --only strings de    leave out the guide; or --only guide
  check_strings.py --strict        warnings count as errors

Warnings are things a person should look at but that can be right, such as "Print" being the same word in Danish.
"""
import argparse
import re
import sys
import unicodedata
from collections import Counter
from pathlib import Path

from strings_common import (CATEGORIES, EXACT, EXACT_ONE, KEY, PLACEHOLDER, PLURALS, SHARED, SOURCE, android_name,
                            base, forms, languages, load_json, names, order, value_of)

GROUPS = set("common plan section example editor contact crisis country feedback guide share import setup shortcut pdf "
             "instructions problem".split())
ARTICLES = "overview coping recovering safetyPlan suicidePrevention environment resources".split()
SECTIONS = set("warningSigns coping reasonsToLive contacts places environment other".split())
BLOCKS = {"paragraph": {"text"}, "openCrisis": set(), "heading": {"text"}, "bullets": {"items"},
          "numbered": {"items"}, "note": {"text"}, "planSection": {"section"}, "link": {"text", "url"}}
NON_LATIN = set("ar he fa ur ps sd ckb ug yi dv ru uk be bg mk sr kk ky mn tg el hy ka hi bn mr ne gu pa or as ta te kn "
                "ml si th lo km my am ti ja ko zh yue bo dz".split())
# Names that stay as they are in every language.
KEEP = re.compile(r"findahelpline\.com|WhatsApp|LGBTQ\+?|PDF|MoodTools|Find A Helpline|Now Matters Now|International Association for Suicide Prevention|IASP|HelpGuide|Metanoia|wikiHow|OK|https?://\S+", re.I)
MUST_KEEP = re.compile(r"findahelpline\.com|https?://\S+|\S+@\S+\.\S+")
# A translation may write these as digits: "ten minutes" is naturally 10分 in Japanese.
SPELLED = {word: str(number) for number, word in enumerate(
    "one two three four five six seven eight nine ten eleven twelve".split(), 1)}
# Words that several languages written in Latin letters share with English. Others, such as "Save", get a warning.
COGNATES = set("plan version import guide name police ambulance contact contacts instructions crisis notes open text "
               "park".split())
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f\ufffd\ufeff]")

errors, warnings = [], []


def digits(text):
    """Numbers in the text, written with 0-9 whatever digits it uses."""
    plain = "".join(str(unicodedata.digit(c)) if c.isdigit() else c for c in PLACEHOLDER.sub(" ", text))
    return sorted(re.findall(r"[0-9]+", plain))


def words(text):
    return re.findall(r"[^\W\d_]+", KEEP.sub(" ", PLACEHOLDER.sub(" ", text)))


def is_latin(word):
    return all("LATIN" in unicodedata.name(c, "") for c in word)


def check_text(where, text, lang):
    """Rules for any single piece of text, English included."""
    if not isinstance(text, str) or not text.strip():
        errors.append(f"{where}: empty or not text")
        return False
    if text != text.strip():
        errors.append(f"{where}: starts or ends with a space or line break")
    if CONTROL.search(text):
        errors.append(f"{where}: broken or invisible control character")
    if re.search(r"[{}]", PLACEHOLDER.sub("", text)):
        errors.append(f"{where}: stray {{ or }}")
    if "  " in text:
        warnings.append(f"{where}: two spaces in a row")
    if unicodedata.normalize("NFC", text) != text:
        warnings.append(f"{where}: not in composed Unicode form (NFC)")
    return True


def compare(where, text, english, lang, same_ok=False):
    """Rules for a translation against the English text."""
    if not check_text(where, text, lang):
        return
    source_digits, found = digits(english), digits(text)
    spelled = Counter(SPELLED[w] for w in re.findall(r"[a-z]+", english.lower()) if w in SPELLED)
    extra = Counter(found) - Counter(source_digits) - spelled
    if Counter(source_digits) - Counter(found) or (source_digits and extra):
        errors.append(f"{where}: numbers changed: {source_digits} became {found}")
    elif extra:
        warnings.append(f"{where}: has a number the English does not: {sorted(extra.elements())}")
    if text.count("\n") != english.count("\n"):
        errors.append(f"{where}: line breaks differ from the English")
    for name in set(MUST_KEEP.findall(english)):
        if name not in text:
            errors.append(f"{where}: must contain {name} unchanged")
    if where.endswith(": common.iconName") and len(text) > 12:
        errors.append(f"{where}: {len(text)} characters, and phones cut the name under the icon off after 12")
    if not words(english) or where.endswith((": common.appName", ": common.iconName")):  # the app's name may stay in English
        return
    non_latin = base(lang) in NON_LATIN and "Latn" not in lang
    if text.casefold() == english.casefold():
        if not non_latin and {w.lower() for w in words(english)} <= COGNATES:
            return
        kind = warnings if same_ok or (len(words(english)) < 2 and not non_latin) else errors
        kind.append(f"{where}: same as the English: {english[:60]!r}")
    elif non_latin:
        latin = [w for w in words(text) if is_latin(w)]
        if len(latin) == len(words(text)):
            errors.append(f"{where}: no {lang} letters: {text[:60]!r}")
        elif latin:
            warnings.append(f"{where}: Latin words left: {' '.join(latin)[:60]}")


def check_english(entries):
    seen = {}
    for key, entry in entries.items():
        where = f"en: {key}"
        if not KEY.fullmatch(key) or key.split(".")[0] not in GROUPS:
            errors.append(f"{where}: key is not in the agreed form or group")
        if seen.setdefault(android_name(key), key) != key:
            errors.append(f"{where}: same Android name as {seen[android_name(key)]}")
        if not isinstance(entry, dict) or len({"text", "plural"} & set(entry)) != 1 or set(entry) - {"text", "plural", "note"}:
            errors.append(f"{where}: needs text or plural, and may have a note")
            continue
        value = value_of(entry)
        for category, text in forms(value):
            check_text(f"{where}{'.' + category if category else ''}", text, SOURCE)
        if isinstance(value, dict):
            if set(value) != {"one", "other"}:
                errors.append(f"{where}: English plurals need one and other")
            elif names(value["other"]) != ["count"]:
                errors.append(f"{where}: a plural must use {{count}} and no other placeholder")
        elif "count" in names(str(value)):
            errors.append(f"{where}: {{count}} is only for plurals")


def check_language(lang, entries, english):
    for key in english:
        if key not in entries:
            errors.append(f"{lang}: {key}: missing")
    for key, entry in entries.items():
        where = f"{lang}: {key}"
        if key not in english:
            errors.append(f"{where}: not in the English file")
            continue
        source, value = english[key], entry
        if isinstance(value, dict) != isinstance(source, dict):
            errors.append(f"{where}: must be {'a plural' if isinstance(source, dict) else 'plain text'}")
            continue
        if isinstance(value, dict):
            check_plural(where, value, source, lang)
        else:
            compare(where, value, source, lang)
            if isinstance(value, str) and sorted(PLACEHOLDER.findall(value)) != sorted(PLACEHOLDER.findall(source)):
                errors.append(f"{where}: placeholders {sorted(names(value))}, expected {sorted(names(source))}")


def check_plural(where, value, source, lang):
    code = base(lang)
    if code not in PLURALS:
        warnings.append(f"{where}: plural rules for {code} are not in strings_common.py")
    needed, allowed = PLURALS.get(code, ({"other"}, set(CATEGORIES)))
    for category in sorted(needed - set(value)):
        errors.append(f"{where}: plural form missing: {category}")
    for category in sorted(set(value) - needed - allowed):
        errors.append(f"{where}: plural form not used in {lang}: {category}")
    for category, text in value.items():
        compare(f"{where}.{category}", text, source["other"], lang)
        found = PLACEHOLDER.findall(str(text))
        may_omit = code in (EXACT_ONE if category == "one" else EXACT.get(category, set()))
        if found != ["count"] and not (may_omit and not found):
            errors.append(f"{where}.{category}: must contain {{count}} once and no other placeholder")


def check_guide_shape(lang, guide):
    """Whether the file follows the agreed format. Returns False if it can't be compared further."""
    before = len(errors)
    if not isinstance(guide, dict) or set(guide) != {"articles"} or not isinstance(guide["articles"], list):
        errors.append(f"{lang} guide: must be an object with one list, articles")
        return False
    if [a.get("id") for a in guide["articles"]] != ARTICLES:
        errors.append(f"{lang} guide: articles must be, in order: {' '.join(ARTICLES)}")
    for article in guide["articles"]:
        name = f"{lang} guide: {article.get('id')}"
        if set(article) != {"id", "title", "headline", "blocks"}:
            errors.append(f"{name}: needs id, title, headline and blocks, nothing else")
            continue
        for number, block in enumerate(article["blocks"], 1):
            where, kind = f"{name}: block {number}", block.get("type")
            if kind not in BLOCKS:
                errors.append(f"{where}: unknown type {kind}")
            elif set(block) != BLOCKS[kind] | {"type"}:
                errors.append(f"{where}: {kind} needs exactly {sorted(BLOCKS[kind] | {'type'})}")
            elif "items" in block and (not isinstance(block["items"], list) or not block["items"]):
                errors.append(f"{where}: items must be a list with something in it")
            elif kind == "planSection" and block["section"] not in SECTIONS:
                errors.append(f"{where}: unknown section {block['section']}")
            elif kind == "link" and not block["url"].startswith("https://"):
                errors.append(f"{where}: link must start with https://")
    return len(errors) == before


def guide_texts(guide):
    """[(place, text, is a link title)] in reading order."""
    for article in guide["articles"]:
        yield f"{article['id']}: title", article["title"], False
        yield f"{article['id']}: headline", article["headline"], False
        for number, block in enumerate(article["blocks"], 1):
            for index, text in enumerate(block.get("items", [block["text"]] if "text" in block else []), 1):
                item = f" item {index}" if "items" in block else ""
                yield f"{article['id']}: block {number}{item}", text, block["type"] == "link"


def guide_shape(guide):
    for article in guide["articles"]:
        for number, block in enumerate(article["blocks"], 1):
            yield (article["id"], number, block["type"], len(block.get("items", [])), block.get("section"), block.get("url"))


def check_guide(lang, guide, english):
    if not check_guide_shape(lang, guide):
        return
    if lang == SOURCE:
        for place, text, _ in guide_texts(guide):
            check_text(f"en guide: {place}", text, lang)
        return
    ours, theirs = list(guide_shape(guide)), list(guide_shape(english))
    if ours != theirs:
        for mine, source in zip(ours, theirs):
            if mine != source:
                errors.append(f"{lang} guide: structure differs from the English at {source[0]} block {source[1]}: "
                              f"{mine[2:]} instead of {source[2:]}")
                break
        else:
            errors.append(f"{lang} guide: {len(ours)} blocks, the English has {len(theirs)}")
        return
    for (place, text, link), (_, source, _) in zip(guide_texts(guide), guide_texts(english)):
        compare(f"{lang} guide: {place}", text, source, lang, same_ok=link)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("languages", nargs="*")
    parser.add_argument("--shared", type=Path, default=SHARED, help="folder holding strings/ and guide/")
    parser.add_argument("--only", choices=["strings", "guide"])
    parser.add_argument("--strict", action="store_true", help="warnings count as errors")
    parser.add_argument("--quiet", action="store_true", help="don't list warnings")
    options = parser.parse_args(argv)
    errors.clear()
    warnings.clear()

    found = {kind: languages(options.shared / kind) for kind in ("strings", "guide")}
    every = found["strings"] + [lang for lang in found["guide"] if lang not in found["strings"]]
    chosen = options.languages or every
    for kind in ("strings", "guide"):
        if options.only and options.only != kind:
            continue
        for lang in chosen:
            if lang not in found[kind]:
                errors.append(f"{lang}: no {kind} file")
        try:
            source = load_json(options.shared / kind / f"{SOURCE}.json")
        except (OSError, ValueError) as error:
            errors.append(str(error))
            continue
        before = len(errors)
        if kind == "strings":
            check_english(source)
            source = {key: value_of(entry) for key, entry in source.items()}
        else:
            check_guide(SOURCE, source, None)
        if len(errors) > before:
            continue  # nothing can be compared with a broken English file
        for lang in chosen:
            if lang == SOURCE or lang not in found[kind]:
                continue
            try:
                data = load_json(options.shared / kind / f"{lang}.json")
            except ValueError as error:
                errors.append(str(error))
                continue
            (check_language if kind == "strings" else check_guide)(lang, data, source)

    if not options.quiet:
        for line in warnings:
            print(f"warning  {line}")
    for line in errors:
        print(f"ERROR    {line}")
    print(f"{len(chosen)} languages: {len(errors)} errors, {len(warnings)} warnings")
    return 1 if errors or (options.strict and warnings) else 0


if __name__ == "__main__":
    sys.exit(main())
