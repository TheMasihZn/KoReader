# LLMs commit on their own branch, he pushes

- **Standard:** Claude and Gemini never push to GitHub: each commits locally on claude/… or gemini/…; Claude delivers its commits as a git bundle; he pushes by hand.
- **Applies to:** Every code change by an LLM.
- **Function (input → output):** claude/touchChannels → touchChannels.bundle
- **Check / run:** `git fetch {bundle} {branch}:{branch} && git push origin {branch}` → the branch on GitHub
- **Set in:** memory preferences (2026-12-09)
