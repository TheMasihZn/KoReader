# Every app is installable by pasting

- **Standard:** Every app Claude writes is in fenced blocks whose first line is unios-file: <app>/<file>; pasting the reply (App installer, clipboard or the search bar) installs it into the menu and Q.
- **Applies to:** Every reply that contains an app.
- **Function (input → output):** <!-- unios-file: entropyDice/index.html -->
- **Check / run:** `texlua tools/corridor/pasteinstall_test.lua` → tests pass
- **Set in:** doc/touchChannels.md; this chat, voice, 2026-12-19
