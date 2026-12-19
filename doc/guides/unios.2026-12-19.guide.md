# UniOS — what was built on 2026-12-19, and how to use it

This guide is copied into `Q/docs/` by itself at every start, on every device. It is the user's guide and the
programmer's documentation of this update. Branch: `claude/touchChannels` of TheMasihZn/koreader.
Labels: **works** (built and tested), **untested on phone** (built, tested only on a computer), **next** (not built yet).

---

## 1. Getting the update

| How | What to do |
|---|---|
| Update button | Home → **Updates** → check online. The package comes from the `kos-update` channel. |
| New APK | The newest "All-in-one APK" release of IntellijCommunityAndroid (UniOS_android-arm64_….apk). Install over the old one. |
| By hand (Termux) | `git fetch <bundle> claude/touchChannels:claude/touchChannels` then `git push origin claude/touchChannels` |

---

## 2. Install apps by pasting — **untested on phone**

- **App installer → Paste an app**: paste a whole reply from Claude. Every code block whose first line is
  `unios-file: <app>/<file>` is installed.
- **App installer → Install from the clipboard**: the same, from what you copied.
- **Overview search bar**: paste there; the first result is **Install the apps in this paste**.
- Where it goes: `name.koplugin/…` → a KOReader app (after a restart); anything else → a web app in
  `Q/microapps/<name>/`, on every device, opened at `http://127.0.0.1:8790/<name>/`.
- Nothing is run while installing. Code: `frontend/apps/kos/pasteinstall.lua`.

## 3. Make an app from any chat — **untested on phone**

- Paste a chat (ChatGPT, Gemini, Claude…) into the search bar: **Make an app from this chat**. Or App installer →
  **Make an app from a chat** (from the clipboard). Then say what you want from it.
- The OS's LLM reads first: UniOS's standards, the function packages in `Q/functions`, the web apps in
  `Q/microapps`; then the chat; then your request. Its reply is installed (menu + Q).
- No LLM set up (Colab AI → Setup)? The whole prompt is copied: paste it into any chat, paste the reply back.
- Every run is saved as a `.action` in `Q/actions/`. Code: `frontend/apps/kos/chattoapp.lua`.

## 4. Function packages — **works** (reading), **next** (a packer)

A function = same-name files (`.description`, `.functionality`, its code…) in one **.zip**, so ordinary phones open
it as a zip. They live in `Q/functions/`. *Open question: which files besides .description and .functionality?*

## 5. Dotted paths and the cursor frame — **works**

- No slashes. Read forward in time from where the cursor is: **one dot = one layer forward, two dots = one back**.
  `Apps.Notes..Music` = into Apps, into Notes, back, into Music.
- Uppercase = folder; the first lowercase name is a file and the rest goes inside it. `Q7` = seven nested Q's.
  `-3.x` = three back, `+3.x` = three Q layers deeper.
- Every move appends to **one trail**; every stop makes a **record**; the trail reproduces the exact place.
- The **active directory** (your concept) drives the UI: the file browser goes there by itself.
- `Q/pathMap.jsonl` maps addresses between OS versions (`Q3500` → `Q3400`).
- Try it: `texlua tools/corridor/kospath.lua "....Music" "Q.Apps.Notes.Drafts"`.
- Code: `frontend/apps/kos/dotpath.lua`, `cursorframe.lua`.
- *Open questions: how a shadow file (leading dot) is written inside a path; how to write "from the first-level Q";
  whether a slash means anything.*

## 6. `.action` files and threads of thought — **works**

- Everything the LLM does is a `.action`: one JSON line per step (`go`, `type`, `wait`, `output`, `stop`).
- A `.chat` splits into one `.action` per command; actions combine (by time) and replay (state = sum of steps).
- Threads like git: branches start from their origin and merge back into it.
- **In IntelliJ's own Git log:** `tools/corridor/threadsToGit.py Q/threads/x.threads.jsonl Q/thoughts/x`
  makes a real git history (one thought = one file). The IntelliJ plugin (`tools/intellijThoughts/`) is a skeleton,
  **next**: it is not built yet, and the folder it installs itself from is still to be found.
- Code: `frontend/apps/kos/actionfile.lua`.

## 7. Standards — **works**

- 23 standards, one file each, in `doc/standards/`, and `doc/standards/standards.data.csv`
  (NAME, STANDARD, REASON CHAT, COMMAND, OUTPUT).
- Check names in Q: `texlua tools/corridor/standards_check.lua /sdcard/Q`.

## 8. Fingers, gaze, muscles (one track format) — **works** on a computer

- Any number of overlapping channels: touch, camera, gaze, muscle; each a `.record` written only on change.
- The **gaze channel is shared through Q** (one file per device, merged by time); every tap refines the gaze map.
- Fingers in any video: `python3 tools/touchChannels/handTrack.py video.mp4 --model hand_landmarker.task`.
- Gaze from the camera (laptop): `pip install mediapipe opencv-python`, model `face_landmarker.task`, then
  `python3 tools/touchChannels/gazeTrack.py --model face_landmarker.task`.
- Muscles: whole muscles in the order they contract (FACS for the face; limbs by joint angles).
- Glasses (eye camera + world camera): already carried by the format; hardware is **next**.
- Inside the APK (gaze as a phone service): **next**.

## 9. Speech in IPA — **works** on a computer

- Your languages, your priority, only yours: `Q/settings/speechLanguages.json` (`pes`, `eng`, `ita`, `arb`, `tur`).
- `python3 tools/phonemePipeline/liveIpa.py`: speak; when you pause, the IPA appears at once. Offline.
- `phonetics.py`: a recording → `.phonetics` (every language's reading kept).
- `ipaWords.py`: IPA → words in your languages, also with two phones before/after; **you choose**.
  `--fetch` downloads the dictionaries (Persian, English, Arabic) into `Q/lexicons/`.
- `ipaToText.py`: your IPA → Persian engine (a starter table inside; the engine is yours).
- Allosaurus (the recognizer) needs PyTorch: run it on the laptop first.

## 10. IPA as the official script — **untested on phone**

- **IPA keyboard**: Settings → Keyboard → keyboard layouts → **ipa**. Vowels on the second row, common consonants
  below; Shift and the symbol layers hold the rest and the marks (ː ˈ ˌ ʰ …).
- **Copy as IPA** (App installer → Copy as IPA: on): what you copy in UniOS becomes IPA, word by word, from the
  dictionaries in `Q/lexicons/`; a word with no entry stays as it is, inside ⟨ ⟩.

## 11. Not done yet (next)

- UI: floating back button (tiny, any corner or all four, variable alpha); transparent microphone layer;
  no search button; listening by itself.
- Transcription view with three guesses per word, underlined, editable at once.
- A small language model that works only in IPA.
- The open problems from 2026-12-16 (16 KB alignment, the "not a package" online-update error, Overview taps,
  white flash, IntelliJ restart loop) are **not fixed** in this update.

## 12. Tests (all pass on the computer)

`texlua tools/corridor/{pasteinstall,chattoapp,dotpath,actionfile,cursorframe,standards_check,toipa}_test.lua`,
`python3 -m unittest discover -s tools/touchChannels`, `python3 -m unittest discover -s tools/phonemePipeline`,
`python3 -m unittest tools/corridor/test_threadsToGit.py`.
