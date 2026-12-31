#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Makes sentences with their QUI commands to train the small command model.

    python3 tools/commandModel/generate.py <MASSIVE data folder> <out.jsonl> [count] [seed]

One line: {"prompt": …, "answer": …}. The prompt is the one that apps/kos/quisentence.lua sends (QuiSentence.compact):
the names that exist, then the sentence. Which names exist changes from line to line, so the model learns to read them
and not to know them by heart. Talk that is no command comes from MASSIVE (Amazon, CC BY 4.0), its train part only.
"""
import json
import random
import re
import sys
from pathlib import Path

from phrases import APPS, FRAMES, ITEMS, LAST, LISTS, NUMBERS, OWN, PLACES, TALK, UNKNOWN

HERE = Path(__file__).resolve().parent
LANGS = {"en": "en-US", "fa": "fa-IR", "it": "it-IT", "de": "de-DE"}
WEIGHTS = {"en": 3, "fa": 5, "it": 2, "de": 2}
ITEM_SLOTS = {"event_name", "food_type", "drink_type", "meal_type", "business_name", "movie_name", "song_name"}

# how often each kind of command appears
KINDS = {"open": 14, "openp": 20, "close": 11, "add": 20, "remove": 9, "last": 3, "show": 7, "back": 6, "backto": 4,
         "snapshot": 5, "sync": 5, "resume": 5, "two": 14, "no": 5, "unknown": 6, "talk": 6, "massive": 28}

OWN_NAMES = dict(name.split("=") for name in OWN.split("|"))
# what "show …" means for a list is another command, so a list is never opened with these words
SHOWS = re.compile(r"\b(show|see|need|give|want|where|mostra|mostrami|vedere|dammi|zeig|sehen)\b|نشون|ببینم|بیار|لازم|می‌خوام|^\{a\}$")

TITLES = {}
for line in (HERE / "apps.tsv").read_text(encoding="utf-8").splitlines():
    app, title = line.split("\t")
    TITLES[app] = title


def key(text):
    return re.sub(r"[\W_]+", " ", text.lower()).strip()


def world(r):
    """The names that exist this time."""
    apps = r.sample(sorted(TITLES), len(TITLES) if r.random() < 0.45 else r.randint(4, 24))
    own = r.sample(sorted(OWN_NAMES), r.choice([0, 1, 2, 3, 4, 6, 8]))
    lists = {}
    for name in own[4:]:
        lists[name] = (OWN_NAMES[name], r.randint(1, 12))
    for name in r.sample(sorted(LISTS), r.randint(1, 5)):
        title = LISTS[name][0] if r.random() < 0.7 else r.choice([name.title(), LISTS[name][1]["fa"].split("|")[0]])
        lists[name] = (title, r.randint(1, 12))
    snapshots = ["%04d" % n for n in range(r.choice([0, 1, 1, 2, 3, 6]))]
    if snapshots and r.random() < 0.3:
        snapshots = ["%04d" % r.randint(0, 9999) for _ in snapshots]
    titles = {a: TITLES[a] for a in apps}
    titles.update((name, OWN_NAMES[name]) for name in own[:4])
    return {"apps": titles, "own": own, "lists": lists, "snapshots": sorted(set(snapshots))}


def prompt(w, sentence):
    def named(name, title):
        return name if key(name) == key(title).replace(" ", "") else name + "=" + title
    lines = ["apps: " + ", ".join(named(a, w["apps"][a]) for a in sorted(w["apps"])),
             "lists: " + ", ".join("%s=%s (%d)" % (n, t, c) for n, (t, c) in sorted(w["lists"].items())),
             "snapshots: " + ", ".join(w["snapshots"]), "say: " + sentence]
    return "\n".join(lines)


class Maker:
    def __init__(self, massive, seed):
        self.r = random.Random(seed)
        self.items, self.other = {}, {}
        for lang, code in LANGS.items():
            items, other = set(ITEMS[lang].split("|")), []
            for line in open(Path(massive) / (code + ".jsonl"), encoding="utf-8"):
                row = json.loads(line)
                if row["partition"] != "train":
                    continue
                if not row["intent"].startswith("lists_"):  # weather, music, alarms, questions…: nothing for QUI
                    other.append(row["utt"])
                for slot, value in re.findall(r"\[(\w+) : ([^\]]+)\]", row["annot_utt"]):
                    if slot in ITEM_SLOTS and 2 < len(value) < 60:
                        items.add(value.strip())
            self.items[lang] = [sorted(set(ITEMS[lang].split("|"))), sorted(items)]
            self.other[lang] = other

    def pick(self, text):
        return self.r.choice(text.split("|"))

    def app_name(self, lang, app):
        ways = APPS.get(app, {}).get(lang)
        # the English title is said in every language, and Persian speakers often say the English word
        if not ways or self.r.random() < 0.15:
            return TITLES[app] if self.r.random() < 0.7 else TITLES[app].lower()
        return self.pick(ways)

    def list_name(self, lang, name, w):
        if name in OWN_NAMES or self.r.random() < 0.2:
            return w["lists"][name][0]
        return self.pick(LISTS[name][1][lang])

    def number(self, lang, n):
        return self.pick(NUMBERS[lang][n - 1])

    def one(self, lang, kind, w):
        """(sentence, command) or None when these names do not allow it."""
        r, frames = self.r, FRAMES[lang]
        app = r.choice([a for a in w["apps"] if a in APPS or r.random() < 0.3] or sorted(w["apps"]))
        name = r.choice(sorted(w["lists"]))
        count = w["lists"][name][1]
        said = {"l": self.list_name(lang, name, w)}
        if kind in ("open", "openp", "close") and r.random() < 0.15:
            app, said["a"] = name, said["l"]
            if kind == "open":
                frames = {"open": "|".join(f for f in frames["open"].split("|") if not SHOWS.search(f))}
        else:
            said["a"] = self.app_name(lang, app) if app in TITLES else w["apps"][app]
        if kind == "open":
            if app == "snapshot" and r.random() < 0.5:
                return None
            return self.fill(frames[kind], said), "panel open " + app
        if kind == "openp":
            place = r.choice(["left", "right", "bottom", "left", "right", "bottom", "float", "tile"])
            said["p"] = self.pick(PLACES[lang][place])
            return self.fill(frames[kind], said), "panel open %s %s" % (app, place)
        if kind == "close":
            return self.fill(frames[kind], said), "panel close " + app
        if kind == "add":
            said["i"] = r.choice(self.items[lang][r.random() < 0.6])
            return self.fill(frames[kind], said), "delta %s + %s" % (name, said["i"])
        if kind == "remove":
            n = r.randint(1, min(count, 10))
            said["n"] = self.number(lang, n)
            return self.fill(frames[kind], said), "delta %s - %d" % (name, n)
        if kind == "last":
            said["n"] = self.pick(LAST[lang])
            return self.fill(frames["remove"], said), "delta %s - %d" % (name, count)
        if kind == "show":
            return self.fill(frames[kind], said), "show " + name
        if kind == "backto":
            if not w["snapshots"]:
                return None
            said["s"] = r.choice(w["snapshots"])
            return self.fill(frames[kind], said), "back " + said["s"]
        if kind in ("back", "snapshot", "sync", "resume"):
            return self.pick(frames[kind]), kind
        if kind == "no":
            return self.fill(frames[kind], said), "none"
        if kind == "unknown":
            said["a"] = self.pick(UNKNOWN[lang])
            return self.fill(r.choice([frames["open"], frames["close"]]), said), "none"
        if kind == "talk":
            return self.pick(TALK[lang]), "none"
        if kind == "massive":
            return r.choice(self.other[lang]), "none"
        raise ValueError(kind)

    def fill(self, frames, said):
        text = self.pick(frames)
        return re.sub(r"\{(\w)\}", lambda m: said[m[1]], text)

    def example(self):
        r = self.r
        lang = r.choices(list(WEIGHTS), list(WEIGHTS.values()))[0]
        w = world(r)
        kind = r.choices(list(KINDS), list(KINDS.values()))[0]
        if kind == "two":
            kinds = r.choice([("openp", "openp"), ("openp", "openp"), ("close", "open"), ("open", "close"), ("close", "openp"),
                              ("open", "open"), ("snapshot", "sync"), ("add", "sync"), ("close", "close"), ("snapshot", "close")])
            parts = [self.one(lang, k, w) for k in kinds]
            if None in parts or parts[0][1] == parts[1][1]:
                return None
            sentence, answer = self.pick(FRAMES[lang]["join"]).join(p[0] for p in parts), "\n".join(p[1] for p in parts)
        else:
            made = self.one(lang, kind, w)
            if not made:
                return None
            sentence, answer = made
        if r.random() < 0.5:
            sentence = sentence[0].upper() + sentence[1:]
        if r.random() < 0.3 and sentence[-1].isalnum() and "+" not in answer:
            sentence += r.choice([".", "!", ".", "؟" if lang == "fa" and answer == "none" else "."])
        if lang == "fa" and "+" not in answer and r.random() < 0.25:  # spoken: the "ra" grows onto the word
            sentence = re.sub(r"(?<=[بپتثجچحخدذرزژسشصضطظعغفقکگلمن]) (رو|را)(?= )", "و", sentence)
        if lang == "fa" and "+" not in answer and r.random() < 0.3:
            sentence = sentence.translate(str.maketrans("0123456789", "۰۱۲۳۴۵۶۷۸۹"))
        if lang == "fa" and r.random() < 0.35:  # written without the half space, or with a space for it
            sep = r.choice(["", " "])
            sentence, answer = sentence.replace("\u200c", sep), answer.replace("\u200c", sep)
        return {"prompt": prompt(w, sentence), "answer": answer, "say": sentence}


def main():
    massive, out = sys.argv[1], sys.argv[2]
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 20000
    maker = Maker(massive, int(sys.argv[4]) if len(sys.argv) > 4 else 1)
    held = {key(line.split("\t")[0]) for f in HERE.glob("held*.tsv") for line in open(f, encoding="utf-8")}
    seen, left_out = {}, 0
    with open(out, "w", encoding="utf-8") as f:
        while sum(seen.values()) < count:
            e = maker.example()
            if not e:
                continue
            say = key(e.pop("say"))
            if say in held:
                left_out += 1
                continue
            if seen.get(say, 0) >= 12:  # short fixed sentences such as "undo"
                continue
            seen[say] = seen.get(say, 0) + 1
            f.write(json.dumps(e, ensure_ascii=False) + "\n")
    print("%d lines, %d different sentences; left out because they measure the model: %d" % (count, len(seen), left_out))


if __name__ == "__main__":
    main()
