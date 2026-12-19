# Every action is a .action

- **Standard:** Everything the LLM does is written as a .action: went back two Q's, typed this, waited, the output was this. A .chat resolves into several .actions; actions combine and replay (the steps are differences, replay integrates them).
- **Applies to:** The OS's LLM, scripts, the cursor frame.
- **Function (input → output):** {"n":1,"do":"go","address":"....Apps"}
- **Check / run:** `texlua tools/corridor/actionfile_test.lua` → tests pass
- **Set in:** this chat, voice, 2026-12-19
