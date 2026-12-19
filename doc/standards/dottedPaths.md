# Dotted paths, read forward in time

- **Standard:** No slashes. A single dot steps one layer forward, a double dot one layer back; Uppercase = folder, the first lowercase name starts a file and the rest goes inside it; Q7 = seven nested Q's; -n/+n number forms; every move appends to one trail, every stop makes a record, so it is reproducible.
- **Applies to:** Every address in Q, in files and in the OS's LLM.
- **Function (input → output):** "Apps.Notes..Music" from Q → Q.Apps.Music
- **Check / run:** `texlua tools/corridor/kospath.lua "{address}" "{here}"` → active directory, selected, iterated form, folder on disk
- **Set in:** memory /areas/dotted-paths.md; this chat, voice, 2026-12-19
