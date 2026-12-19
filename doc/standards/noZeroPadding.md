# No zero padding; name order is list order

- **Standard:** Records are numbered 1, 2, 3 without leading zeros (the initial state 0000 is the exception); names are lexicographically sortable keys so text order = true order.
- **Applies to:** Numbered records, snapshots, chats.
- **Function (input → output):** 0003.record → 3.record
- **Check / run:** `texlua tools/corridor/standards_check.lua "{path}"` → noZeroPadding problems
- **Set in:** memory /areas/memory-format.md (2026-11-29); https://claude.ai/chat/777561e9-8d60-4517-83b2-89ba6485082f (2026-12-01/02)
