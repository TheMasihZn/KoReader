# Chat to app: any chat becomes a UniOS app

Stated by Masih on 2026-12-19. Labels: [MASIH] his rule or definition, [KNOWN] established, [GUESS] not measured yet.

## Rule

[MASIH] Paste a chat (ChatGPT, Gemini, Claude, anything) into UniOS and the OS's own LLM takes it as the reference.
First the files and functions registered in the OS (in Q) are read and put at the start of the message to the LLM;
then the LLM continues the chat that led to a program and produces that program **to this OS's standards**; then
it is put in our menu and in Q, so every connected device gets it as a new app.

## How it works

1. **In:** the Overview search bar (paste the chat; a long paste without marked files offers **Make an app from this
   chat**), or App installer → **Make an app from a chat** (reads the clipboard). Then say what you want from it
   (empty = rebuild it as it is).
2. **Message to the LLM** (`frontend/apps/kos/chattoapp.lua`), in this order:
   1. UniOS's standards: a web micro-app (`<name>/index.html`, offline) or a KOReader app (`<name>.koplugin/`
      with `_meta.lua` + `main.lua`, AppWindow, dp/sp), and the `unios-file:` marker on every file;
   2. what the OS already has: every file in **`Q/functions/`** (name + first line) and the apps in `Q/microapps/`,
      so it reuses them instead of rewriting;
   3. the pasted chat as reference;
   4. what you want.
3. **LLM:** the one set up in Colab AI (Colab tunnel, Gemma/Ollama or any OpenAI-compatible server, or a Gemini key),
   through `Plugin:complete`. **Without one**, the whole prompt is copied: paste it into Claude, ChatGPT or Gemini,
   then paste the reply into the search bar.
4. **Out:** the reply goes through Paste to install (`pasteinstall.lua`): web apps to `Q/microapps/` (every device,
   opened at once), KOReader apps to the plugins folder (after a restart).

## Registering a function

[GUESS] Convention proposed here: one file per function in `Q/functions/`, its first line saying what it does, e.g.
`-- vibrate(level): vibrates the phone, level −2…2`. Everything in that folder is read before every build.

## Tests

`texlua tools/corridor/chattoapp_test.lua` (prompt order, Q context, a standards-following reply installs as is).
Not tested on a phone: the request to a real LLM.
