#!/usr/bin/env python3
"""Builds the word -> emoji lists of the keyboards (function emojiSuggest) from Unicode CLDR annotations.

    tools/emojiIndex.py <folder with annotations-<lang>.json and emoji-test.txt> <out folder> [langs]
    WORDS=<folder with <lang>.tsv word lists> (IntellijCommunityAndroid app/src/main/assets/keyboard/words): the TOP most
    frequent words of each language are never replaced.

annotations-<lang>.json = cldr-json/cldr-annotations-full/annotations/<lang>/annotations.json
(https://github.com/unicode-org/cldr-json, Unicode License v3); emoji-test.txt = Unicode's emoji order (unicode-org/cldr
tools/cldr-code/src/main/resources/org/unicode/cldr/util/data/emoji/emoji-test.txt): faces and hearts come first, and
each emoji is written fully qualified (with U+FE0F where it needs it to show as a picture). Writes <out>/<lang>.tsv, one line per word:
    word<TAB>emoji emoji ...<TAB>sure
emojis best first (at most 4); sure = the one emoji that may replace the word, or empty.
"""
import json, os, sys

MAX = 4
# words that are names of an emoji but are too common in sentences to be swapped for it
KEEP_WORDS = {
    "en": {"one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "up", "back",
           "on", "end", "top", "soon", "free", "new", "ok", "cool", "id", "sos", "vs", "man", "woman", "person", "people",
           "family", "kiss", "couple", "baby", "child", "boy", "girl", "adult", "older", "hand", "eye", "eyes", "ear",
           "nose", "mouth", "tongue", "foot", "leg", "pen", "pencil", "link", "key", "lock", "bell", "check", "copy",
           "ring", "watch", "fire", "door", "bed", "phone", "keyboard", "mobile", "computer", "desktop", "mouse",
           "file", "folder", "page", "calendar", "clipboard", "scissors", "paperclip", "pushpin", "ledger", "memo",
           "bookmark", "label", "envelope", "inbox", "outbox", "package", "magnet", "wrench", "hammer", "gear", "chains",
           "toolbox", "ladder", "test", "shield", "bomb", "knife", "dagger", "pistol", "coffin", "prohibited", "dna",
           "japanese", "information", "parking", "radio", "shower", "toilet", "map", "compass", "receipt", "bricks",
           "rock", "wood", "hut", "house", "office", "bank", "hotel", "school", "hospital", "church", "mosque",
           "synagogue", "fog", "tent", "volcano", "sunrise", "night", "moon", "sun", "star", "cloud", "rainbow", "comet",
           "wave", "tornado", "drop", "snowflake", "trophy", "medal", "joker", "mahjong", "performing", "art", "thread",
           "yarn", "goggles", "lab", "crown", "purse", "handbag", "glasses", "necktie", "scarf", "gloves", "coat",
           "socks", "dress", "kimono", "sari", "bikini", "shorts", "jeans", "lipstick", "gem", "fax", "pager", "battery",
           "trackball", "abacus", "camera", "candle", "flashlight", "lantern", "notebook", "books", "newspaper",
           "coin", "dollar", "euro", "pound", "yen", "chart", "pick", "axe", "saw", "screwdriver", "nut", "bolt",
           "clamp", "balance", "probing", "cane", "hook", "syringe", "pill", "bandage", "stethoscope", "microbe",
           "chair", "couch", "window", "mirror", "plunger", "basket", "bucket", "soap", "sponge", "broom", "headstone",
           "moai", "placard", "identification", "atm", "loudspeaker", "megaphone", "postbox", "mailbox", "ballot",
           "pin", "hourglass", "stopwatch", "timer", "clock", "alarm", "zzz", "repeat", "shuffle", "play", "pause",
           "stop", "record", "eject", "cinema", "infinity", "recycling", "trident", "trade", "copyright", "registered",
           "plus", "minus", "divide", "multiply", "heavy", "mark", "question", "exclamation", "dollar", "wavy", "dash",
           "loop", "keycap", "ab", "abc", "abcd", "cl", "ng", "squared", "circle", "square", "triangle", "diamond",
           "flag", "flags", "chequered", "pirate", "transgender", "rainbow", "white", "black", "red", "blue", "green",
           "yellow", "orange", "purple", "brown", "grey", "gray", "pink", "light", "high", "low", "left", "right", "down",
           "game", "video", "joystick", "cancer", "crab", "bow", "bat", "date", "jam", "pound", "match", "trunk", "fan", "bank", "palm", "seal", "file", "mate", "ram", "bug", "scroll", "turkey", "cricket", "locked", "unlocked", "construction", "eraser", "dove", "sparkles", "slot", "puzzle", "teddy", "pinata", "nesting", "spade", "heart", "club"},
    "it": {"uno", "due", "tre", "quattro", "cinque", "sei", "sette", "otto", "nove", "dieci", "su", "giù", "fine",
           "presto", "nuovo", "gratis", "ok", "uomo", "donna", "persona", "persone", "famiglia", "bacio", "coppia",
           "bambino", "bambina", "mano", "occhio", "occhi", "orecchio", "naso", "bocca", "lingua", "piede", "gamba",
           "chiave", "lucchetto", "campana", "anello", "orologio", "fuoco", "porta", "letto", "telefono", "tastiera",
           "computer", "mouse", "file", "cartella", "pagina", "calendario", "forbici", "libro", "libri", "casa",
           "ufficio", "banca", "albergo", "scuola", "ospedale", "chiesa", "moschea", "sinagoga", "nebbia", "tenda",
           "notte", "luna", "sole", "stella", "nuvola", "arcobaleno", "onda", "goccia", "coppa", "medaglia", "corona",
           "borsa", "occhiali", "cravatta", "sciarpa", "guanti", "cappotto", "calzini", "vestito", "rossetto",
           "batteria", "candela", "torcia", "lanterna", "giornale", "moneta", "dollaro", "euro", "sterlina", "yen",
           "grafico", "sedia", "divano", "finestra", "specchio", "cestino", "sapone", "spugna", "scopa", "bandiera",
           "bianco", "nero", "rosso", "blu", "verde", "giallo", "arancione", "viola", "marrone", "grigio", "rosa",
           "sinistra", "destra", "alto", "basso", "più", "meno", "cerchio", "quadrato", "triangolo", "rombo", "cuore",
           "gioco", "videogioco", "case", "batteria", "squadra", "ancora", "pianta", "pesca", "tavola", "carta", "rete", "pila", "lima", "riso", "tasso", "ballerina", "america", "cilindro", "bara", "joystick", "puzzle", "picche", "fiori", "quadri", "cuori", "ciao"},
    "de": {"eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "oben", "unten", "ende",
           "neu", "gratis", "ok", "mann", "frau", "person", "leute", "familie", "kuss", "paar", "baby", "kind", "junge",
           "mädchen", "hand", "auge", "augen", "ohr", "nase", "mund", "zunge", "fuß", "bein", "schlüssel", "schloss",
           "glocke", "ring", "uhr", "feuer", "tür", "bett", "telefon", "tastatur", "computer", "maus", "datei", "ordner",
           "seite", "kalender", "schere", "buch", "bücher", "haus", "büro", "bank", "hotel", "schule", "krankenhaus",
           "kirche", "moschee", "synagoge", "nebel", "zelt", "nacht", "mond", "sonne", "stern", "wolke", "regenbogen",
           "welle", "tropfen", "pokal", "medaille", "krone", "tasche", "brille", "krawatte", "schal", "handschuhe",
           "mantel", "socken", "kleid", "lippenstift", "batterie", "kerze", "zeitung", "münze", "dollar", "euro", "pfund",
           "yen", "stuhl", "sofa", "fenster", "spiegel", "korb", "seife", "schwamm", "besen", "flagge", "weiß", "schwarz",
           "rot", "blau", "grün", "gelb", "orange", "lila", "braun", "grau", "rosa", "links", "rechts", "hoch", "tief",
           "plus", "minus", "kreis", "quadrat", "dreieck", "raute", "herz", "spiel", "puzzle", "hallo", "kreuz", "karo", "pik", "krebs", "leiter", "fliege", "pickel", "hahn", "creme", "kapsel", "masken", "kuchen"},
    "fa": {"یک", "دو", "سه", "چهار", "پنج", "شش", "هفت", "هشت", "نه", "ده", "بالا", "پایین", "پایان", "جدید", "رایگان",
           "مرد", "زن", "آدم", "شخص", "مردم", "خانواده", "بوسه", "زوج", "بچه", "کودک", "پسر", "دختر", "دست", "چشم", "گوش",
           "بینی", "دهان", "زبان", "پا", "قلم", "کلید", "قفل", "زنگ", "حلقه", "ساعت", "آتش", "در", "تخت", "تلفن",
           "صفحه‌کلید", "رایانه", "موس", "پرونده", "پوشه", "صفحه", "تقویم", "قیچی", "کتاب", "خانه", "دفتر", "بانک",
           "هتل", "مدرسه", "بیمارستان", "کلیسا", "مسجد", "کنیسه", "مه", "چادر", "شب", "ماه", "خورشید", "ستاره", "ابر",
           "رنگین‌کمان", "موج", "قطره", "جام", "مدال", "تاج", "کیف", "عینک", "کراوات", "شال", "دستکش", "کت", "جوراب",
           "لباس", "رژلب", "باتری", "شمع", "چراغ", "روزنامه", "سکه", "دلار", "یورو", "پوند", "ین", "نمودار", "صندلی",
           "مبل", "پنجره", "آینه", "سبد", "صابون", "اسفنج", "جارو", "پرچم", "سفید", "سیاه", "قرمز", "آبی", "سبز", "زرد",
           "نارنجی", "بنفش", "قهوه‌ای", "خاکستری", "صورتی", "چپ", "راست", "بلند", "کوتاه", "به‌علاوه", "منها", "دایره",
           "مربع", "مثلث", "لوزی", "قلب", "بازی", "پازل", "سلام", "کره", "تاس", "شیر", "سیر", "تار", "باد", "گل", "مهر", "نان", "توپ", "کارت", "جایگاه", "کرم", "دروازه", "کشتی", "پای", "تنبل", "رسید", "دوش", "پرس", "خودکار"},
}


# a few everyday words whose best emojis Unicode's order puts late (these come first, in this order)
PREFER = {
    "en": {"love": "❤️ 😍 🥰", "heart": "❤️", "car": "🚗", "beer": "🍺", "cake": "🎂 🍰", "sad": "😢 😔",
           "lol": "😂 🤣", "ok": "👌 🆗", "night": "🌙 😴", "happy": "😊 😀"},
    "fa": {"عشق": "❤️ 😍 🥰", "قلب": "❤️", "کیک": "🎂 🍰", "غمگین": "😢 😔", "تولد": "🎂 🥳", "خنده": "😂 😄"},
    "it": {"amore": "❤️ 😍 🥰", "cuore": "❤️", "felice": "😊 😀", "ciao": "👋", "grazie": "🙏"},
    "de": {"liebe": "❤️ 😍 🥰", "herz": "❤️", "auto": "🚗", "bier": "🍺", "danke": "🙏", "hallo": "👋"},
}


def norm(lang, w):
    w = w.strip().replace("\u200c", "\u200c")
    if lang == "fa":
        w = w.replace("ي", "ی").replace("ك", "ک").replace("ى", "ی")
    return w.lower()


def is_plain(e):
    """Leave out flags, keycaps and letters: never a word's emoji."""
    cps = [ord(c) for c in e]
    if any(0x1F1E6 <= c <= 0x1F1FF for c in cps):  # regional indicators (flags)
        return False
    if 0x20E3 in cps or 0xE0067 in cps:  # keycap, tag flags
        return False
    if 0x200D in cps:  # joined sequences (🍄‍🟫, families): UniOS's own font draws them as their parts
        return False
    return True


# groups whose emoji may replace a word: things one can point at. Faces, people and gestures (ok -> 🙆, bald -> 🦲),
# signs (zodiac, ℹ️, ➗) and flags only ever stand as suggestions.
SURE_GROUPS = {"Animals & Nature", "Food & Drink", "Travel & Places", "Activities", "Objects"}
TOP = 1000  # the most frequent words of a language (function words above all) are never replaced


def load_order(path):
    """emoji without FE0F -> (position, fully qualified form, group). Only what is in it counts as an emoji."""
    order = {}
    if not os.path.exists(path):
        return order
    group = ""
    for line in open(path, encoding="utf-8"):
        if line.startswith("# group:"):
            group = line.split(":", 1)[1].strip()
            continue
        if "; fully-qualified" not in line:
            continue
        hexes = line.split(";")[0].split()
        e = "".join(chr(int(h, 16)) for h in hexes)
        key = e.replace("\ufe0f", "")
        if key not in order:
            order[key] = (len(order), e, group)
    return order


def load_top(path, n=TOP):
    """The n most frequent words of a word list (word<TAB>count, most frequent first)."""
    top = set()
    if not path or not os.path.exists(path):
        return top
    for line in open(path, encoding="utf-8"):
        if line.startswith("#") or "\t" not in line:
            continue
        top.add(line.split("\t")[0].strip().lower())
        if len(top) >= n:
            break
    return top


def build(ann, lang, order, top=frozenset()):
    score = {}  # word -> emoji -> score
    tts_of = {}  # word -> emojis whose whole name is that word
    for rank, (e, a) in enumerate(ann.items()):
        if not is_plain(e):
            continue
        if order and e.replace("\ufe0f", "") not in order:  # signs CLDR also names (∵ ≬ § % , .): not emojis
            continue
        names = [norm(lang, t) for t in a.get("tts", [])]
        keys = [norm(lang, k) for k in a.get("default", [])]
        # ties: a plainer emoji first (fewer words in its name: car -> automobile before railway car), then CLDR's order
        pos = order.get(e.replace("\ufe0f", ""), (5000 + rank, e, ""))[0]
        bonus = -0.5 * (max([len(n.split()) for n in names] or [1]) - 1) - pos / 10000.0
        def give(w, s):
            if not w or " " in w and lang != "fa" and len(w.split()) > 1:
                return
            d = score.setdefault(w, {})
            d[e] = max(d.get(e, -1e9), s + bonus)
        for n in names:
            if " " not in n:
                give(n, 100)
                tts_of.setdefault(n, []).append(e)
            for tok in n.split():
                give(tok, 3)
        for k in keys:
            if " " not in k:
                give(k, 10)
            else:
                for tok in k.split():
                    give(tok, 2)
    out = []
    keep = KEEP_WORDS.get(lang, set())
    for w in sorted(score):
        if len(w) < 2 or " " in w:
            continue
        strong = [e for e in score[w] if score[w][e] >= 9]  # its name or a keyword of its own
        pool = strong or list(score[w])  # parts of longer names only when nothing better
        ems = sorted(pool, key=lambda e: -score[w][e])[:MAX]
        sure = ""
        names = tts_of.get(w, [])
        if len(names) == 1 and len(w) >= 3 and w not in keep and w not in top \
                and order.get(names[0].replace("\ufe0f", ""), (0, "", ""))[2] in SURE_GROUPS:
            sure = names[0]
            if ems[0] != sure:
                ems = [sure] + [e for e in ems if e != sure][:MAX - 1]
        pref = PREFER.get(lang, {}).get(w)
        if pref:
            first = [p.replace("\ufe0f", "") for p in pref.split()]
            ems = (first + [e for e in ems if e.replace("\ufe0f", "") not in first])[:MAX]
            if sure and sure.replace("\ufe0f", "") != first[0]:
                sure = ""
        full = lambda e: order.get(e.replace("\ufe0f", ""), (0, e, ""))[1]
        out.append(f"{w}\t{' '.join(full(e) for e in ems)}\t{full(sure) if sure else ''}")
    return out


def main():
    src, dst = sys.argv[1], sys.argv[2]
    langs = sys.argv[3:] or ["en", "fa", "it", "de"]
    os.makedirs(dst, exist_ok=True)
    order = load_order(os.path.join(src, "emoji-test.txt"))
    for lang in langs:
        ann = json.load(open(os.path.join(src, f"annotations-{lang}.json"), encoding="utf-8"))["annotations"]["annotations"]
        words = os.environ.get("WORDS")
        top = load_top(os.path.join(words, f"{lang}.tsv")) if words else set()
        if words and not top:
            sys.exit(f"no word list for {lang} in {words}")
        lines = build(ann, lang, order, top)
        with open(os.path.join(dst, f"{lang}.tsv"), "w", encoding="utf-8") as f:
            f.write("# word<TAB>emojis, best first<TAB>sure: replaces the word. From Unicode CLDR annotations (Unicode License v3).\n")
            f.write("\n".join(lines) + "\n")
        print(lang, len(lines), "words,", sum(1 for l in lines if l.endswith("\t") is False and l.split("\t")[2]), "sure")


if __name__ == "__main__":
    main()
