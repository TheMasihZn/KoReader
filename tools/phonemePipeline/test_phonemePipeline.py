"""Tests: python3 -m unittest discover -s tools/phonemePipeline"""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ipaToText  # noqa: E402
import languages  # noqa: E402
import phonetics  # noqa: E402


class PipelineTests(unittest.TestCase):
    def test_onlyHisLanguagesInPriority(self):
        with tempfile.TemporaryDirectory() as q:
            self.assertEqual(languages.selected(q), ["fas", "eng", "ita", "arb", "tur"])
            languages.select(["ita", "deu", "fas"], q)                  # German is not one of his: dropped
            self.assertEqual(languages.selected(q), ["ita", "fas"])

    def test_phoneticsKeepsEveryLanguage(self):
        fake = {"fas": [(0.1, 0.05, "s"), (0.15, 0.05, "ɒ"), (0.2, 0.05, "l"), (0.25, 0.05, "ɒ"), (0.3, 0.05, "m")],
                "eng": [(0.1, 0.05, "s"), (0.15, 0.05, "a"), (0.2, 0.05, "l"), (0.25, 0.05, "a"), (0.3, 0.05, "m")]}
        text = phonetics.toPhonetics(Path("salam.wav"), lambda wav, lang: fake[lang], ["fas", "eng"])
        header, by_lang = phonetics.readPhonetics(text)
        self.assertEqual(header["default"], "fas")
        self.assertEqual([p for _, _, p in by_lang["eng"]], ["s", "a", "l", "a", "m"])   # nothing lost
        self.assertEqual(ipaToText.toText(by_lang["fas"]), "سالام")                     # starter table

    def test_pausesBecomeSpaces(self):
        phones = [(0.0, 0.05, "b"), (0.05, 0.05, "æ"), (0.1, 0.05, "d"), (0.6, 0.05, "æ"), (0.65, 0.05, "z")]
        self.assertEqual(ipaToText.toText(phones), "بد از")


if __name__ == "__main__":
    unittest.main()
