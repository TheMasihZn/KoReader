# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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
            self.assertEqual(languages.selected(q), ["pes", "eng", "ita", "arb", "tur"])
            languages.select(["ita", "deu", "pes"], q)                  # German is not one of his: dropped
            self.assertEqual(languages.selected(q), ["ita", "pes"])

    def test_phoneticsKeepsEveryLanguage(self):
        fake = {"pes": [(0.1, 0.05, "s"), (0.15, 0.05, "ɒ"), (0.2, 0.05, "l"), (0.25, 0.05, "ɒ"), (0.3, 0.05, "m")],
                "eng": [(0.1, 0.05, "s"), (0.15, 0.05, "a"), (0.2, 0.05, "l"), (0.25, 0.05, "a"), (0.3, 0.05, "m")]}
        text = phonetics.toPhonetics(Path("salam.wav"), lambda wav, lang: fake[lang], ["pes", "eng"])
        header, by_lang = phonetics.readPhonetics(text)
        self.assertEqual(header["default"], "pes")
        self.assertEqual([p for _, _, p in by_lang["eng"]], ["s", "a", "l", "a", "m"])   # nothing lost
        self.assertEqual(ipaToText.toText(by_lang["pes"]), "سالام")                     # starter table

    def test_pausesBecomeSpaces(self):
        phones = [(0.0, 0.05, "b"), (0.05, 0.05, "æ"), (0.1, 0.05, "d"), (0.6, 0.05, "æ"), (0.65, 0.05, "z")]
        self.assertEqual(ipaToText.toText(phones), "بد از")


if __name__ == "__main__":
    unittest.main()


class IpaWordTests(unittest.TestCase):
    def setUp(self):
        import ipaWords
        self.w = ipaWords
        self.lex = ipaWords.Lexicons()
        self.lex.add("pes", "سلام\t/sælɒːm/\nسال\t/sɒːl/\nلام\t/lɒːm/")
        self.lex.add("eng", "salami\t/səˈlɑmi/\nsal\t/sæl/")
        self.lex.add("ita", "salame\t/saˈlame/")

    def test_spanThenWidened(self):
        phones = ["s", "æ", "l", "ɒ", "m"]
        found = self.w.candidates(phones, 2, 5, self.lex, ["pes", "eng", "ita"])   # "lɒm"
        words = [(c["language"], c["word"], c["widened"]) for c in found]
        self.assertEqual(words[0], ("pes", "لام", 0))                 # the stretch itself
        self.assertIn(("pes", "سلام", 2), words)                      # two phones before included
        self.assertIn(("eng", "sal", 2), [(c["language"], c["word"], c["widened"]) for c in
                                          self.w.candidates(phones, 2, 3, self.lex, ["pes", "eng"])])

    def test_onlyHisLanguagesAndPriority(self):
        phones = ["s", "æ", "l"]
        found = self.w.candidates(phones, 0, 3, self.lex, ["eng", "pes"])
        self.assertEqual(found[0]["language"], "eng")                 # his order decides
        self.assertEqual(self.w.candidates(["s", "a", "l", "a", "m", "e"], 0, 6, self.lex, ["pes"]), [])  # Italian not selected

    def test_everyChoice(self):
        choices = self.w.everyChoice(["s", "æ", "l", "ɒ", "m"], self.lex, ["pes", "eng"])
        self.assertIn("سلام", [c["word"] for c in choices])
        self.assertIn("sal", [c["word"] for c in choices])


class LiveTests(unittest.TestCase):
    def test_answersAfterEachPause(self):
        import numpy as np
        import liveIpa
        rate, block = liveIpa.RATE, liveIpa.BLOCK
        t = np.arange(rate) / rate
        speech = 0.3 * np.sin(2 * np.pi * 220 * t)            # 1 s of "speech"
        quiet = np.zeros(rate)                                 # 1 s pause
        stream = np.concatenate([speech, quiet, speech[: rate // 2], quiet])
        blocks = [stream[i:i + block] for i in range(0, len(stream), block)]
        heard = []
        liveIpa.run(blocks, lambda wav, lang: [(0, 0.1, "s"), (0.1, 0.1, "ɒ")], ["pes"], None, show=heard.append)
        self.assertEqual(heard, ["[1] /s ɒ/", "[2] /s ɒ/"])    # two utterances, two answers
