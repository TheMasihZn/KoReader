# Any chat becomes an app to UniOS standards

- **Standard:** A pasted chat goes to the OS's LLM after the standards and what Q already has; the program comes back to these standards and is installed into the menu and Q.
- **Applies to:** Overview search bar, App installer.
- **Function (input → output):** paste a ChatGPT chat → Make an app from this chat
- **Check / run:** `texlua tools/corridor/chattoapp_test.lua` → tests pass
- **Set in:** doc/chatToApp.md; this chat, voice, 2026-12-19
