#!/usr/bin/env python3
"""Checks every store listing in shared/store against the length limits of the App Store and Google Play."""
import json
import pathlib
import sys

LIMITS = {
    "appStore": {"name": 30, "subtitle": 30, "keywords": 100, "promotionalText": 170, "description": 4000, "releaseNotes": 4000},
    "googlePlay": {"title": 30, "shortDescription": 80, "fullDescription": 4000, "releaseNotes": 500},
}

problems = []
files = sorted((pathlib.Path(__file__).parent.parent / "store").glob("*.json"))
for file in files:
    listing = json.loads(file.read_text(encoding="utf-8"))
    for store, limits in LIMITS.items():
        texts = listing.get(store, {})
        problems += [f"{file.name}: {store} has unknown {key}" for key in texts.keys() - limits.keys()]
        for key, limit in limits.items():
            length = len(texts.get(key, "").strip())
            if not length:
                problems.append(f"{file.name}: {store}.{key} is missing")
            elif length > limit:
                problems.append(f"{file.name}: {store}.{key} has {length} characters, and {limit} is the most")
    if ", " in listing.get("appStore", {}).get("keywords", ""):
        problems.append(f"{file.name}: keywords need no space after a comma")
    # Apple joins words from the name, subtitle and keywords into phrases. A word in two of them only counts as the weaker one.
    name, subtitle, keywords = (listing.get("appStore", {}).get(key, "").casefold() for key in ("name", "subtitle", "keywords"))
    name, subtitle = ({word.strip(".,:;&()!?،؛፦፤") for word in text.split()} for text in (name, subtitle))
    keywords = keywords.split(",")
    repeated = {word for word in name & subtitle if len(word) > 2} | (name | subtitle) & set(keywords) | {word for word in keywords if keywords.count(word) > 1}
    if repeated:
        problems.append(f"{file.name}: name, subtitle and keywords repeat {', '.join(sorted(repeated))}")
print("\n".join(problems) or f"good. {len(files)} listing(s)")
sys.exit(bool(problems))
