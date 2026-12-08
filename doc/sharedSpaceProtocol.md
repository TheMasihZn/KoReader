# sharedSpace protocol (v0, draft)

Every KOReader instance, on any device (the two instances on one phone too), talks to the others
**only through one shared space**: a Git repository in the cloud (which can also be self-hosted on
the laptop). No direct device-to-device or instance-to-instance links.

## Layout of the shared space

```
sessions/<instanceId>/presence.json        who I am, last seen, what I can do
sessions/<instanceId>/settings.json        my settings, every key with its own timestamp
sessions/<instanceId>/snapshots/<t>.record  my snapshots, append-only, never edited
messages/<fromId>/<toId or all>/<t>.json    anything one instance wants to tell another
```

`instanceId` = device name + app id, e.g. `Fold5.1-koreader` and `Fold5.1-inputOutputVisualizer`.
`t` = Unix time in ms.

## Handshake (runs on start, on resume, every few minutes, and on demand)

1. **Pull** the shared space.
2. **Hello:** write my `presence.json` (instanceId, device, app, version, lastSeen, capabilities).
3. **Find peers:** read every other `presence.json`. A peer whose lastSeen is recent is "awake".
4. **Equalize settings:** for each key, the newest timestamp wins across all instances; each
   instance applies the winners locally. Keys can be marked local-only (screen size, DPI…).
5. **Equalize memory:** snapshots and logs are append-only, so the union of all of them is
   the shared memory. Nothing is ever overwritten or deleted.
6. **Ack:** write a message to each peer: "equalized at t, settings hash H".
7. **Push.** If the push is rejected because someone pushed first, pull and repeat from 3.

Two instances are **equal** when their settings hashes match and each has every snapshot
the other has.

## Transport (decided per device)

- Git over the GitHub contents API (HTTPS, pure Lua: works on Android and the Kindle without a git binary), or
- a `git` binary where one exists (laptop, Termux).
- Google Drive as a mirror of the same layout (needs OAuth; not in KOReader's cloud storage plugin yet).
