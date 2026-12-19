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

## Not done yet

- Allosaurus is not installed or run here (PyTorch is too heavy for this sandbox); tested with a stand-in recognizer.
- Running it inside UniOS (an app that records and shows the `.phonetics` and the Persian text) comes after the
  recognizer works on the laptop or in Colab.
