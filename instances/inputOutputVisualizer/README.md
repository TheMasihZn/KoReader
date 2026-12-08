# inputOutputVisualizer

Android app that watches every notification on the device and draws an **input → output map**.

- **Input layer 1 — accessibility** (`NotificationWatcher`): notification and toast events, plus which app comes to the front.
- **Input layer 2 — notification listener** (`NotificationListener`): full detail of every notification (title, text, big text, inbox lines, sub text, category, channel, group, action buttons, ongoing flag) and *why* it was removed (tap, dismissed, cancelled by app, timeout, snoozed…).
- **Linker**: joins records into chains: posted → updated → removed → app opened.
- **List**: one row per chain, newest first; tap for every field, detail by detail.
- **Map**: time on x, one lane per *device · app*. A tapped notification visibly jumps from its app's lane to the lane of the app it opened. Pinch = zoom time, drag = move, tap = details.
- **Devices**: Export writes this device's log to `Downloads/inputOutputVisualizer/`. Import another device's export and it joins the same map in its own lanes.

The log is append-only JSON lines (`events.jsonl`): lines are only added, never changed or deleted.

## Build
Every push builds the APK on GitHub Actions and publishes it as a release.
Latest APK: `https://github.com/TheMasihZn/inputOutputVisualizer/releases/latest/download/inputOutputVisualizer.apk`
