#!/usr/bin/env python3
"""Puts the store text (shared/store) and pictures on Google Play, in every language.

    play_store.py --key KEY.json                    asks Google what is there now. Changes nothing.
    play_store.py --pictures build/store            checks everything on this Mac and says what would be sent
    play_store.py --pictures build/store --key KEY.json --send

--send adds them to "Changes not yet submitted for review" in Play Console. Nothing is reviewed or public until
someone sends it from there. Texts and pictures arrive together or, if anything fails, not at all. The build, its release notes and the forms are not part of this.
"""
import argparse
import base64
import json
import pathlib
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

PACKAGE = "com.moodtools.crisis.app"
HOST = "https://androidpublisher.googleapis.com"
STORE = pathlib.Path(__file__).parent.parent / "store"
LIMITS = {"title": 30, "shortDescription": 80, "fullDescription": 4000}
# Google's names, where they differ from ours.
CODES = {
    "bn": "bn-BD", "cs": "cs-CZ", "da": "da-DK", "de": "de-DE", "el": "el-GR", "en": "en-US", "es": "es-ES", "es-MX": "es-419",
    "fi": "fi-FI", "fr": "fr-FR", "he": "iw-IL", "hi": "hi-IN", "hu": "hu-HU", "is": "is-IS", "it": "it-IT", "ja": "ja-JP",
    "ko": "ko-KR", "mn": "mn-MN", "mr": "mr-IN", "nb": "no-NO", "ne": "ne-NP", "nl": "nl-NL", "pl": "pl-PL", "ru": "ru-RU",
    "si": "si-LK", "sv": "sv-SE", "ta": "ta-IN", "te": "te-IN", "tr": "tr-TR", "zh-Hans": "zh-CN", "zh-Hant": "zh-TW",
}
# Same words as another language, but pictures of their own.
WORDS_FROM = {"en-GB": "en", "en-AU": "en", "es-MX": "es"}


def collect(pictures):
    """Every language's text and pictures, and what is wrong with them."""
    listings, problems = {}, []
    for lang in sorted({f.stem for f in STORE.glob("*.json")} | WORDS_FROM.keys()):
        text = json.loads((STORE / f"{WORDS_FROM.get(lang, lang)}.json").read_text("utf-8"))["googlePlay"]
        text = {key: text.get(key, "").strip() for key in LIMITS}
        problems += [f"{lang}: {key} has {len(text[key])} characters" for key, most in LIMITS.items() if not 0 < len(text[key]) <= most]
        shots = sorted((pictures / lang / "android-phone").glob("*.png")) if pictures else []
        if pictures and not 2 <= len(shots) <= 8:
            problems.append(f"{lang}: {len(shots)} pictures; Google Play takes 2 to 8")
        for shot in shots:
            head = shot.read_bytes()[:26]
            width, height, _, color = struct.unpack(">IIBB", head[16:26])
            if color != 2 or not (320 <= width <= 3840 and 320 <= height <= 3840) or max(width, height) > 2 * min(width, height):
                problems.append(f"{lang}: {shot.name} is {width}x{height}, color type {color}")
            if shot.stat().st_size > 8_000_000:
                problems.append(f"{lang}: {shot.name} is over 8 MB")
        listings[CODES.get(lang, lang)] = (text, shots)
    return listings, problems


class Play:
    def __init__(self, key_file):
        key = json.loads(pathlib.Path(key_file).read_text("utf-8"))
        now = int(time.time())
        claims = {"iss": key["client_email"], "scope": "https://www.googleapis.com/auth/androidpublisher", "aud": key["token_uri"], "iat": now, "exp": now + 3600}
        if urllib.parse.urlparse(key["token_uri"]).hostname != "oauth2.googleapis.com":
            sys.exit("This isn't a Google service account key.")
        signed = b".".join(self._b64(json.dumps(part).encode()) for part in ({"alg": "RS256", "typ": "JWT"}, claims))
        # openssl reads the key from a file only this user can read, which is gone right after.
        with tempfile.NamedTemporaryFile("w") as pem:
            pem.write(key["private_key"])
            pem.flush()
            signature = subprocess.run(["openssl", "dgst", "-sha256", "-sign", pem.name], input=signed, capture_output=True, check=True).stdout
        form = {"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": (signed + b"." + self._b64(signature)).decode()}
        with urllib.request.urlopen(key["token_uri"], urllib.parse.urlencode(form).encode(), timeout=60) as answer:
            self.token = json.load(answer)["access_token"]

    @staticmethod
    def _b64(data):
        return base64.urlsafe_b64encode(data).rstrip(b"=")

    def ask(self, method, path, body=None, picture=None):
        address = f"{HOST}{'/upload' if picture else ''}/androidpublisher/v3/applications/{PACKAGE}/edits{path}"
        data = picture.read_bytes() if picture else json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(address, data, {"Authorization": f"Bearer {self.token}", "Content-Type": "image/png" if picture else "application/json"}, method=method)
        try:
            with urllib.request.urlopen(request, timeout=120) as answer:
                return json.loads(answer.read() or b"{}")
        except urllib.error.HTTPError as error:
            raise RuntimeError(f"Google said no to {method} {path}: {error.code} {error.read().decode(errors='replace')[:600]}") from None


def main():
    arguments = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    arguments.add_argument("--key", help="the service account's JSON key")
    arguments.add_argument("--pictures", type=pathlib.Path, help="folder with <language>/android-phone/*.png")
    arguments.add_argument("--send", action="store_true", help="really change the store page")
    options = arguments.parse_args()
    if options.send and not (options.key and options.pictures):
        arguments.error("--send needs --key and --pictures")

    listings, problems = collect(options.pictures)
    print("\n".join(problems) or f"Good: {len(listings)} languages, {sum(len(shots) for _, shots in listings.values())} pictures.")
    if problems:
        sys.exit(1)
    if not options.key:
        return

    play = Play(options.key)
    edit = play.ask("POST", "", {})["id"]  # A draft. Google forgets it unless it is committed.
    done = False
    try:
        there = {listing["language"]: listing for listing in play.ask("GET", f"/{edit}/listings").get("listings", [])}
        print(f"On Google Play now: {len(there)} languages: {', '.join(sorted(there))}")
        print(f"New: {', '.join(sorted(listings.keys() - there.keys())) or 'none'}")
        print(f"There but not here, left as they are: {', '.join(sorted(there.keys() - listings.keys())) or 'none'}")
        if not options.send:
            print("Nothing was changed.")
            return
        for number, (code, (text, shots)) in enumerate(listings.items(), 1):
            play.ask("PUT", f"/{edit}/listings/{code}", {"language": code, **text})
            play.ask("DELETE", f"/{edit}/listings/{code}/phoneScreenshots")
            for shot in shots:
                play.ask("POST", f"/{edit}/listings/{code}/phoneScreenshots?uploadType=media", picture=shot)
            print(f"{number}/{len(listings)} {code}", flush=True)
        play.ask("POST", f"/{edit}:validate")
        play.ask("POST", f"/{edit}:commit?changesNotSentForReview=true")  # Never sent for review from here.
        done = True
        print("Added. In Play Console, Publishing overview, send it for review.")
    finally:
        if not done:
            play.ask("DELETE", f"/{edit}")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as problem:
        sys.exit(str(problem))
