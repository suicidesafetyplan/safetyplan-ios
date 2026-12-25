#!/usr/bin/env python3
"""Tests build_strings.py and check_strings.py with made-up languages: python3 test_strings_tools.py

When Apple's xcstringstool and Android's aapt2 are on this computer, the output is also compiled and read back.
"""
import contextlib
import io
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import build_strings
import check_strings
from strings_common import android_qualifier

ENGLISH = {
    "common.appName": {"text": "Safety Plan"},
    "common.iconName": {"text": "Safety Plan"},
    "common.quotes": {"text": "It’s \"here\" & it's <b>there</b>", "note": "Quotes & signs"},
    "common.percent": {"text": "100% sure, 50% done"},
    "common.lines": {"text": "First line\n\n\nSecond\\line\tend"},
    "common.at": {"text": "@home"},
    "common.ask": {"text": "?why  two spaces"},
    "crisis.textKeyword": {"text": "Text {keyword} to {number}, 100% free"},
    "share.fileType": {"text": "Safety Plan file"},
    "shortcut.plan": {"text": "Plan"},
    "shortcut.crisis": {"text": "Call or text"},
    "import.fileCount": {"plural": {"one": "{count} entry", "other": "{count} entries, 100% read"}},
}
RUSSIAN = {
    "common.appName": "План",
    "common.iconName": "План",
    "common.quotes": "Кавычки \"тут\" & it's <тут>",
    "common.percent": "100% да, 50% нет",
    "common.lines": "Первая\n\n\nВторая\\строка\tконец",
    "common.at": "@дом",
    "common.ask": "?почему  два",
    "crisis.textKeyword": "На {number} отправьте {keyword}, 100% бесплатно",
    "share.fileType": "Файл плана",
    "shortcut.plan": "План",
    "shortcut.crisis": "Связь",
    "import.fileCount": {"one": "{count} запись, 100%", "few": "{count} записи, 100%", "many": "{count} записей, 100%",
                         "other": "{count} записи, 100%"},
}
ARABIC = {key: value if isinstance(value, dict) else re.sub(r"[A-Za-zА-яё]+(?![^{]*})", "كلمة", value)
          for key, value in RUSSIAN.items()}
ARABIC["import.fileCount"] = {"zero": "لا عناصر ٪١٠٠", "one": "عنصر واحد ٪١٠٠", "two": "عنصران ٪١٠٠",
                              "few": "{count} عناصر ٪١٠٠", "many": "{count} عنصرًا ٪١٠٠", "other": "{count} عنصر ٪١٠٠"}
GUIDE = {"articles": [{"id": i, "title": "Title here now", "headline": "Headline here now", "blocks": [
    {"type": "paragraph", "text": "Wait for 24 hours."}, {"type": "openCrisis"},
    {"type": "bullets", "items": ["First of these", "Second of these"]},
    {"type": "planSection", "section": "coping"},
    {"type": "link", "text": "A page to read", "url": "https://example.org/a"}]} for i in check_strings.ARTICLES]}
GUIDE_RU = json.loads(json.dumps(GUIDE).replace("Title here now", "Название").replace("Headline here now", "Заголовок")
                      .replace("Wait for 24 hours.", "Подождите 24 часа.").replace("First of these", "Первое")
                      .replace("Second of these", "Второе").replace("A page to read", "Страница"))


def sdk_tool(name):
    root = Path(os.environ.get("ANDROID_HOME", Path.home() / "Library/Android/sdk")) / "build-tools"
    found = sorted(root.glob(f"*/{name}"))
    return found[-1] if found else None


def sdk_platform():
    root = Path(os.environ.get("ANDROID_HOME", Path.home() / "Library/Android/sdk")) / "platforms"
    found = sorted(root.glob("*/android.jar"))
    return found[-1] if found else None


class ToolsTest(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        self.write(ru=RUSSIAN, ar=ARABIC)

    def write(self, english=ENGLISH, guides=None, **translations):
        guides = {"en": GUIDE, "ru": GUIDE_RU, "ar": json.loads(
            re.sub(r"[А-Яа-яё]+", "كلمة", json.dumps(GUIDE_RU, ensure_ascii=False)))} if guides is None else guides
        shutil.rmtree(self.dir / "shared", ignore_errors=True)
        for kind, files in (("strings", {"en": english, **translations}), ("guide", guides)):
            (self.dir / "shared" / kind).mkdir(parents=True)
            for lang, data in files.items():
                path = self.dir / "shared" / kind / f"{lang.replace('_', '-')}.json"
                path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")

    def build(self, *extra):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = build_strings.main(["--shared", str(self.dir / "shared"), "--ios", str(self.dir / "ios"),
                                       "--android", str(self.dir / "res"), *extra])
        return code, out.getvalue()

    def check(self, *extra):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = check_strings.main(["--shared", str(self.dir / "shared"), *extra])
        return code, out.getvalue()

    def assertProblem(self, words, **changes):
        self.write(**{"ru": RUSSIAN, "ar": ARABIC, **changes})
        code, out = self.check()
        self.assertEqual(code, 1, out)
        self.assertIn(words, "\n".join(l for l in out.splitlines() if l.startswith("ERROR")))

    # check_strings.py
    def test_good_files_pass(self):
        code, out = self.check()
        self.assertEqual(code, 0, out)

    def test_problems_are_found(self):
        def ru(**changed):
            return {"ru": {**RUSSIAN, **{k.replace("_", "."): v for k, v in changed.items()}}}
        self.assertProblem("missing", ru={k: v for k, v in RUSSIAN.items() if k != "common.at"})
        self.assertProblem("not in the English file", **ru(common_new="Да"))
        self.assertProblem("placeholders", **ru(crisis_textKeyword="Отправьте {keyword}, 100%"))
        self.assertProblem("placeholders", **ru(crisis_textKeyword="{keyword} {keyword} {number}, 100% да"))
        self.assertProblem("numbers changed", **ru(common_percent="100% да, 60% нет"))
        self.assertProblem("same as the English", **ru(share_fileType="Safety Plan file"))
        self.assertProblem("no ru letters", **ru(shortcut_crisis="Zvonok"))
        self.assertProblem("empty", **ru(shortcut_crisis=" "))
        self.assertProblem("line breaks", **ru(common_lines="Первая Вторая"))
        self.assertProblem("plural form missing: many", ru={**RUSSIAN, "import.fileCount": {
            "one": "{count} запись", "few": "{count} записи", "other": "{count} записи"}})
        self.assertProblem("plural form not used", ru={**RUSSIAN, "import.fileCount": {
            **RUSSIAN["import.fileCount"], "two": "{count} записи"}})
        # In Russian "one" is also 21 and 31, so it can't leave the number out.
        self.assertProblem("must contain {count}", ru={**RUSSIAN, "import.fileCount": {
            **RUSSIAN["import.fileCount"], "one": "одна запись"}})
        self.assertProblem("must be a plural", **ru(import_fileCount="записи"))

    def test_spelled_out_numbers_may_become_digits(self):
        def result(english, text, lang="ja"):
            check_strings.errors.clear()
            check_strings.warnings.clear()
            check_strings.compare("x", text, english, lang)
            return len(check_strings.errors), len(check_strings.warnings)
        self.assertEqual(result("Write for ten minutes", "10分間書く"), (0, 0))
        self.assertEqual(result("Write for ten minutes", "十分間書く"), (0, 0))
        self.assertEqual(result("Write for ten minutes", "20分間書く"), (0, 1))
        self.assertEqual(result("Wait 24 hours, then ten minutes", "24時間と10分待つ"), (0, 0))
        self.assertEqual(result("Wait 24 hours, then ten minutes", "10分待つ"), (1, 0))
        self.assertEqual(result("Wait 24 hours, then ten minutes", "24時間と20分待つ"), (1, 0))
        self.assertEqual(result("Find A Helpline and Now Matters Now", "Find A HelplineとNow Matters Now"), (0, 0))

    def test_words_shared_with_english(self):
        for text, lang, expected in (("Plan", "de", (0, 0)), ("Plan", "sr-Latn", (0, 0)), ("Plan", "sr", (1, 0)),
                                     ("Save", "de", (0, 1)), ("Save", "sr-Latn", (0, 1)), ("Warning Signs", "de", (1, 0))):
            check_strings.errors.clear()
            check_strings.warnings.clear()
            check_strings.compare("x", text, text, lang)
            self.assertEqual((len(check_strings.errors), len(check_strings.warnings)), expected, (text, lang))

    def test_guide_problems_are_found(self):
        def changed(edit):
            guide = json.loads(json.dumps(GUIDE_RU))
            edit(guide["articles"])
            return {"en": GUIDE, "ru": guide, "ar": GUIDE_RU}
        for words, edit in {
            "structure differs": lambda a: a[1]["blocks"].pop(),
            "articles must be": lambda a: a.pop(),
            "unknown type": lambda a: a[0]["blocks"][0].update(type="quote"),
            "numbers changed": lambda a: a[0]["blocks"][0].update(text="Подождите 48 часов."),
            "same as the English": lambda a: a[0]["blocks"][0].update(text="Wait for 24 hours."),
        }.items():
            self.assertProblem(words, guides=changed(edit))
        self.assertProblem("structure differs", guides=changed(lambda a: a[2]["blocks"][4].update(url="https://example.org/b")))
        self.assertProblem("structure differs", guides=changed(lambda a: a[2]["blocks"][2]["items"].pop()))
        self.assertProblem("no guide file", guides={"en": GUIDE, "ru": GUIDE_RU})

    def test_repeated_key(self):
        path = self.dir / "shared/strings/ru.json"
        path.write_text('{"common.at": "@дом", "common.at": "@дом"}', encoding="utf-8")
        self.assertIn("key appears twice", self.check()[1])

    # build_strings.py
    def test_android_folders(self):
        for lang, folder in {"en": "", "he": "-iw", "id": "-in", "fil": "-fil", "tl": "-fil", "nb": "-nb", "pt-BR": "-pt-rBR",
                             "zh-Hans": "-b+zh+Hans", "sr-Latn": "-b+sr+Latn", "es-419": "-b+es+419"}.items():
            self.assertEqual(android_qualifier(lang), folder)

    def test_android_text(self):
        self.build()
        xml = (self.dir / "res/values-ru/strings.xml").read_text(encoding="utf-8")
        self.assertIn('<string name="crisis_textKeyword">На %2$s отправьте %1$s, 100%% бесплатно</string>', xml)
        self.assertIn("Кавычки \\\"тут\\\" &amp; it\\'s &lt;тут&gt;", xml)
        self.assertIn('<item quantity="few">%1$d записи, 100%%</item>', xml)
        self.assertIn('formatted="false">100% да, 50% нет<', xml)

    def test_second_build_changes_nothing_and_stale_files_go(self):
        self.build()
        self.assertEqual(self.build("--check")[0], 0)
        self.write(ru=RUSSIAN, guides={"en": GUIDE, "ru": GUIDE_RU})
        self.assertEqual(self.build("--check")[0], 1)
        self.build()
        self.assertFalse((self.dir / "res/values-ar/strings.xml").exists())
        self.assertFalse((self.dir / "ios/ar.lproj/guide.json").exists())
        self.assertTrue((self.dir / "ios/ru.lproj/guide.json").exists())

    def test_missing_translation(self):
        self.write(ru={k: v for k, v in RUSSIAN.items() if k != "shortcut.plan"})
        with self.assertRaises(SystemExit):
            self.build()
        self.build("--allow-missing")
        catalog = json.loads((self.dir / "ios/Localizable.xcstrings").read_text(encoding="utf-8"))
        self.assertEqual(catalog["strings"]["shortcut.plan"]["localizations"]["ru"]["stringUnit"]["value"], "Plan")

    def test_hand_written_file_is_kept(self):
        path = self.dir / "res/values/strings.xml"
        path.parent.mkdir(parents=True)
        path.write_text("<resources/>")
        with self.assertRaises(SystemExit):
            self.build()
        self.assertEqual(path.read_text(), "<resources/>")

    @unittest.skipUnless(shutil.which("xcrun") and shutil.which("plutil"), "needs Xcode")
    def test_compiles_for_ios(self):
        self.build()
        out = self.dir / "compiled"
        out.mkdir()
        for name in ("Localizable", "InfoPlist"):
            subprocess.run(["xcrun", "xcstringstool", "compile", str(self.dir / f"ios/{name}.xcstrings"),
                            "--output-directory", str(out)], check=True, capture_output=True)

        def read(lang, name):
            path = out / f"{lang}.lproj" / name
            return json.loads(subprocess.run(["plutil", "-convert", "json", "-o", "-", str(path)],
                                             check=True, capture_output=True).stdout)
        strings = read("ru", "Localizable.strings")
        self.assertEqual(strings["crisis.textKeyword"], "На %2$@ отправьте %1$@, 100%% бесплатно")
        for key in ("common.quotes", "common.percent", "common.lines", "common.at", "common.ask"):
            self.assertEqual(strings[key], RUSSIAN[key])
            self.assertEqual(read("ar", "Localizable.strings")[key], ARABIC[key])
        self.assertEqual(read("ru", "InfoPlist.strings")["CFBundleDisplayName"], "План")
        # Read back through Foundation, as the app does.
        script = self.dir / "read.swift"
        script.write_text("""import Foundation
let bundle = Bundle(path: CommandLine.arguments[1])!
for (lang, id) in [("en", "en_US"), ("ru", "ru_RU"), ("ar", "ar_AE")] {
    let part = Bundle(path: bundle.path(forResource: lang, ofType: "lproj")!)!
    for n in [0, 1, 2, 3, 5, 21, 100] {
        let format = part.localizedString(forKey: "import.fileCount", value: nil, table: nil)
        print(lang, n, String(format: format, locale: Locale(identifier: id), n), separator: "|")
    }
    print(lang, "text", String(format: part.localizedString(forKey: "crisis.textKeyword", value: nil, table: nil), "HOME", "741"), separator: "|")
}
""", encoding="utf-8")
        run = subprocess.run(["xcrun", "swift", str(script), str(out)], capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)
        for line in ("en|1|1 entry", "en|2|2 entries, 100% read", "ru|1|1 запись, 100%", "ru|3|3 записи, 100%",
                     "ru|5|5 записей, 100%", "ru|21|21 запись, 100%", "ar|2|عنصران ٪١٠٠", "ru|text|На 741 отправьте HOME, 100% бесплатно"):
            self.assertIn(line, run.stdout.splitlines(), run.stdout)

    @unittest.skipUnless(sdk_tool("aapt2") and sdk_platform(), "needs the Android SDK")
    def test_compiles_for_android(self):
        self.write(ru=RUSSIAN, ar=ARABIC, he=ARABIC, sr_Latn=RUSSIAN, zh_Hant=RUSSIAN, pt_BR=RUSSIAN, fil=RUSSIAN)
        self.build()
        aapt2, archive, apk = str(sdk_tool("aapt2")), self.dir / "res.zip", self.dir / "out.apk"
        manifest = self.dir / "AndroidManifest.xml"
        manifest.write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="test.strings">'
                            '<application android:localeConfig="@xml/locales_config"/></manifest>')
        subprocess.run([aapt2, "compile", "--dir", str(self.dir / "res"), "-o", str(archive)], check=True, capture_output=True)
        subprocess.run([aapt2, "link", "-I", str(sdk_platform()), "--manifest", str(manifest), "-o", str(apk),
                        "--min-sdk-version", "26", str(archive)], check=True, capture_output=True)
        dump = subprocess.run([aapt2, "dump", "resources", str(apk)], check=True, capture_output=True, text=True).stdout
        for value in (RUSSIAN["common.quotes"], RUSSIAN["common.percent"], RUSSIAN["common.lines"], RUSSIAN["common.at"],
                      RUSSIAN["common.ask"], ARABIC["common.quotes"], "На %2$s отправьте %1$s, 100%% бесплатно", "few=\"%1$d записи, 100%%\""):
            self.assertIn(value, dump.replace("\n      ", "\n"))  # the dump indents every line
        for config in ("(iw)", "(ar)", "(fil)", "(pt-rBR)", "(b+sr+Latn)", "(b+zh+Hant)"):
            self.assertIn(config, dump)


if __name__ == "__main__":
    unittest.main()
