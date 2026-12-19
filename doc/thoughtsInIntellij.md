# Threads of thought in IntelliJ's Git log

Stated by Masih on 2026-12-19. Labels: [MASIH] his rule, [KNOWN] established, [GUESS] not measured yet, [OPEN] his decision.

[MASIH] An IntelliJ plugin, installed by itself on the IntelliJ on his phones because it sits in Q, that uses the same
UI git uses to show what happened to a repository (what merged with what, why it was forked) to show the processes
of thought and of the LLM, and the `.record` footprint they left: in what order it was saved, thought and done.

## How

1. The OS's LLM writes its threads (apps/kos/actionfile `Threads`) as `Q/threads/<name>.threads.jsonl`
   (`Threads:serialize()`).
2. `tools/corridor/threadsToGit.py` turns them into a **real git history**: every step a commit on its thread's
   branch, one thought = one file (name = the command's title, content = the chat or record that made it), a branch
   starts from its origin's latest commit, a merge is a merge commit back into the origin.
3. So IntelliJ's own Git log draws the tree with **no new UI**: open `Q/thoughts/<name>` and look at Git → Log.
   (`git log --graph --all` shows the same.)
4. The plugin (`tools/intellijThoughts/`, menu Tools → **UniOS: Show Thoughts**) runs step 2 for every threads file
   and opens the result.

## Status

- [KNOWN] Steps 1–3 are built and tested here (`tools/corridor/test_threadsToGit.py`).
- The plugin is a skeleton, **not built**: it needs the IntelliJ Platform Gradle plugin and an IDE download.
- [GUESS] It calls `python3`, which IntelliJ on Android may not have; then the conversion moves into Kotlin.
- [OPEN] Installing by itself from Q: IntelliJ loads plugins from its own `plugins` folder; on the IntelliJ that runs
  on his phone, that folder's path is still to be found, then Q's copy is linked or synced there.
