# Speech → IPA → Persian text

Stated by Masih on 2026-12-19. Labels: [MASIH] his rule, [KNOWN] established, [GUESS] not measured yet.

## Rules

1. [MASIH] Languages are selectable, and the ones he knows come first; **only his languages are extracted**
   (Persian, English, Italian, some Arabic, some Turkish), in his priority order.
2. [MASIH] The AI network recognises **only the sounds** (phones) and never writes English text: it writes the
   script linguists use for speech (IPA).
3. [MASIH] A **separate engine, his own**, turns IPA into Persian text, for transcription.

## Pipeline

| Step | File | What it does |
|---|---|---|
| 1 | `tools/phonemePipeline/languages.py` | his languages; selection saved in `Q/settings/speechLanguages.json`, order = priority; any language he doesn't know is dropped |
| 2 | `tools/phonemePipeline/phonetics.py` | audio → `.phonetics`: one pass per selected language with that language's phone inventory; every reading kept (no loss), the first is the default |
| 3 | `tools/phonemePipeline/ipaToText.py` | IPA → Persian letters: **his engine**; the table inside is a starter so the pipeline runs end to end |

[KNOWN] Recognizer: Allosaurus, an open-source universal phone recognizer that writes IPA and can be limited to one
language's phone inventory (`pip install allosaurus`; needs PyTorch; the model downloads once).
[KNOWN] Persian script leaves short vowels out and has several letters for one sound (س ص ث …), so IPA → correct
spelling needs a dictionary or a model; the starter only picks the most common letter ("salɒm" → سالام, not سلام).
That choice is the job of his engine.

## Added the same evening

4. [MASIH] **The AI understands only IPA.** Which language a stretch of IPA is, and how it is written, is a
   separate step: `tools/phonemePipeline/ipaWords.py` offers, for a stretch of phones, the words it can be in his
   languages, and the words it becomes when up to two phones before and after are included, in his priority order;
   **he chooses**. Lexicons: open pronunciation dictionaries (open-dict-data/ipa-dict: Persian, English, Arabic;
   `python ipaWords.py --fetch` puts them in `Q/lexicons/`). Italian and Turkish lexicons are still to be found.
   Tested with the real Persian dictionary: `s æ l ɒ m` → سلام.
5. [MASIH] **Live, offline:** `tools/phonemePipeline/liveIpa.py` listens, waits until he stops speaking (a pause),
   then writes what he said in IPA at once, and keeps it in today's `.live.phonetics.jsonl`. No internet, no LLM:
   the recognizer runs on the device.
6. [MASIH] LATER: a small **singular language model** that works only in IPA (understands and generates IPA,
   whatever the language). Not trained yet; the recognizer and the word step are its first data.

[KNOWN] Allosaurus was installed and run here: its model loads, and Persian is code `pes` (not `fas`), English
`eng`, Italian `ita`, Arabic `arb`, Turkish `tur`. No real speech was available in this sandbox to show IPA output.

## Not done yet

- Real speech through Allosaurus (no recording here); on the Fold, Allosaurus needs PyTorch, which is heavy for
  Termux: [GUESS] run it on the laptop first and send the IPA to the phone through Q.
- Running it inside UniOS (an app that records and shows the `.phonetics` and the Persian text) comes after the
  recognizer works on the laptop or in Colab.
