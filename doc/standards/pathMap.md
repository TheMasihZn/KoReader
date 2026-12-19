# Reference table across OS versions

- **Standard:** A file in the first-level Q (Q/pathMap.jsonl, append-only) maps every move from one OS version to the next (Q3500 became Q3400), so the LLM can search an older version in one unified namespace.
- **Applies to:** Whenever Q's move a layer.
- **Function (input → output):** {"version":"0.7","from":"Q3500","to":"Q3400"}
- **Check / run:** `texlua tools/corridor/dotpath_test.lua` → tests pass
- **Set in:** memory /areas/dotted-paths.md; this chat, voice, 2026-12-19
