# Underscore is the placeholder

- **Standard:** The character _ is a reserved keyword meaning a blank that must be filled. It is never a word separator in names, headers or filenames.
- **Applies to:** Every name: camelCase for words; _ only where something is still to be filled in.
- **Function (input → output):** my_note.record → myNote.record
- **Check / run:** `texlua tools/corridor/standards_check.lua "{path}"` → a list of names that break it (exit 1 if any)
- **Set in:** memory /topics/naming-conventions.md, /areas/behavioral-standards.md (2026-12-01); https://claude.ai/chat/777561e9-8d60-4517-83b2-89ba6485082f (2026-12-01/02)
