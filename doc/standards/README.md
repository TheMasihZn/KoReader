# Standards

Every standard Masih has set, one file each, extracted from our chats and memory on 2026-12-19.
`standards.data.csv` holds the same in one table, one row per standard:

| Column | What it holds |
|---|---|
| NAME | the standard's name (also its file name) |
| STANDARD | the standard's .md text: what it requires, where, function as input → output |
| REASON CHAT | where it was set: the chat (link and date) and the memory note it was filed in |
| COMMAND | a format string to paste into a terminal (`{path}`, `{address}`, `{here}` … are the blanks to fill) |
| OUTPUT | the file and what the command produces |

Honest limit: the reason column points to the chat and the memory note, not yet to a `.record`/`.chat` of the exact
message, because those chats are not saved as `.record` files yet. When they are, the column switches to them.
