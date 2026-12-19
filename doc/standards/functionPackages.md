# Functions are packages of same-name files, as .zip

- **Standard:** Every format and function says why it exists: same-name files .description and .functionality (plus its code, input and output); the package ends in .zip so ordinary phones open it as a zip. They live in Q/functions and are read before every app is built.
- **Applies to:** Q/functions, Chat to app.
- **Function (input → output):** vibrate.function.zip → vibrate.description, vibrate.functionality, vibrate.lua
- **Check / run:** `texlua tools/corridor/chattoapp_test.lua` → tests pass
- **Set in:** memory /areas/skill-format.md (2026-11-29, 2026-12-19); this chat, voice, 2026-12-19
