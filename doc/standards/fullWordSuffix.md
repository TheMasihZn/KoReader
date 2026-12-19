# Suffixes are whole words

- **Standard:** File suffixes are full words, like domain names, never abbreviations; a file can have several suffix parts (fridge.1.latex, x.data.csv).
- **Applies to:** Every new file type: .formula, .simulation, .action, .record.
- **Function (input → output):** face.png → face.picture (the original stays inside the package)
- **Check / run:** `texlua tools/corridor/standards_check.lua "{path}"` → fullWordSuffix warnings
- **Set in:** memory /areas/hearth-os-voice-notes.md (2026-11), /areas/memory-format.md
