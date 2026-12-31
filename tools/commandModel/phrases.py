# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""What people say, in four languages: the parts from which generate.py makes sentences with their QUI commands.

{a} app, {p} place, {i} text for a list, {l} list, {n} which line, {s} snapshot. "|" separates ways to say it.
None of the sentences in held.tsv may stand here: they measure the model.
"""

# app id: what it is called besides its title
APPS = {
    "SSH": dict(en="ssh|ssh server|remote shell", fa="اس‌اس‌اچ|سرور ssh", it="server ssh", de="ssh-server"),
    "alphabet": dict(en="alphabet", fa="الفبا", it="alfabeto", de="alphabet"),
    "appinstaller": dict(en="app installer|installer", fa="نصب‌کننده|نصب برنامه", it="installazione app|programma di installazione", de="app-installer|installationsprogramm"),
    "audio": dict(en="audio|sound", fa="صدا|صوت|تنظیم صدا", it="audio|suono", de="audio|ton"),
    "canvas": dict(en="canvas|drawing board", fa="بوم|بوم نقاشی|کنوس", it="tela|lavagna", de="leinwand|zeichenfläche"),
    "colabai": dict(en="colab|colab ai", fa="کولب", it="colab", de="colab"),
    "collections": dict(en="collections|my collections", fa="مجموعه‌ها|کالکشن‌ها", it="raccolte|collezioni", de="sammlungen"),
    "debugger": dict(en="debugger", fa="دیباگر|اشکال‌زدا", it="debugger", de="debugger"),
    "dictionary": dict(en="dictionary|word lookup", fa="دیکشنری|لغت‌نامه|فرهنگ لغت", it="dizionario|vocabolario", de="wörterbuch|lexikon"),
    "entropy": dict(en="entropy", fa="آنتروپی", it="entropia", de="entropie"),
    "errorinbox": dict(en="error inbox|errors|the error list", fa="صندوق خطا|خطاها|ارورها", it="errori|casella errori", de="fehlerliste|fehler"),
    "experiments": dict(en="experiments|lab experiments", fa="آزمایش‌ها|آزمایشگاه", it="esperimenti", de="experimente"),
    "favorites": dict(en="favorites|favourites|starred books", fa="علاقه‌مندی‌ها|مورد علاقه‌ها|محبوب‌ها", it="preferiti", de="favoriten"),
    "files": dict(en="files|file manager|file explorer|my files|explorer", fa="فایل‌ها|فایل منیجر|پرونده‌ها|مدیریت فایل|فایلا", it="file|gestore file|i miei file", de="dateien|dateimanager"),
    "focus": dict(en="focus|focus timer", fa="تمرکز|تایمر تمرکز", it="concentrazione|timer", de="fokus|konzentration"),
    "formulas": dict(en="formulas|equations", fa="فرمول‌ها|معادله‌ها", it="formule|equazioni", de="formeln|gleichungen"),
    "gdrive": dict(en="google drive|drive|my drive", fa="گوگل درایو|درایو", it="google drive|drive", de="google drive|drive"),
    "gemma": dict(en="gemma|the chatbot", fa="جما|چت‌بات", it="gemma", de="gemma"),
    "history": dict(en="history|recent books|recently opened", fa="تاریخچه|سابقه|کتاب‌های اخیر|هیستوری", it="cronologia|libri recenti", de="verlauf|zuletzt geöffnet"),
    "icons": dict(en="icons|icon editor", fa="آیکون‌ها|آیکن‌ها", it="icone", de="symbole|icons"),
    "jsonview": dict(en="json viewer|json", fa="نمایشگر جیسون|جیسون", it="visualizzatore json", de="json-anzeige"),
    "keyboardlayout": dict(en="keyboard layout|keyboard optimizer", fa="چیدمان کیبورد|چینش صفحه‌کلید", it="layout tastiera", de="tastaturlayout"),
    "latexsymbols": dict(en="latex symbols|math symbols", fa="نمادهای لاتکس|نمادهای ریاضی", it="simboli latex|simboli matematici", de="latex-symbole|mathesymbole"),
    "livestate": dict(en="live state", fa="وضعیت زنده|استیت زنده", it="stato dal vivo", de="live-zustand"),
    "logcat": dict(en="logcat|the logs|system log", fa="لاگ‌ها|لاگ سیستم|لاگ‌کت", it="log|registro", de="logs|protokoll"),
    "pendulums": dict(en="pendulums|the pendulum", fa="آونگ‌ها|پاندول", it="pendoli|il pendolo", de="pendel"),
    "quicktoggles": dict(en="quick settings|toggles", fa="تنظیمات سریع|تنظیم سریع", it="impostazioni rapide", de="schnelleinstellungen"),
    "reminders": dict(en="reminders|my reminders", fa="یادآورها|یادآوری‌ها|ریمایندرها", it="promemoria", de="erinnerungen"),
    "search": dict(en="search|the search window", fa="جستجو|سرچ", it="ricerca|cerca", de="suche"),
    "servicecenter": dict(en="service center|services", fa="مرکز سرویس|سرویس‌ها", it="centro servizi|servizi", de="servicecenter|dienste"),
    "settings": dict(en="settings|preferences|options", fa="تنظیمات|تنظیم‌ها|ستینگ", it="impostazioni", de="einstellungen"),
    "share": dict(en="share|sharing", fa="اشتراک‌گذاری|شیر", it="condivisione", de="teilen|freigabe"),
    "sheets": dict(en="sheets|spreadsheet|spreadsheets", fa="صفحه‌گسترده|شیت‌ها|جدول‌ها", it="fogli di calcolo|fogli", de="tabellen|tabellenkalkulation"),
    "snapshot": dict(en="snapshots app|snapshot manager", fa="برنامهٔ اسنپ‌شات‌ها|مدیریت اسنپ‌شات", it="gestore snapshot", de="snapshot-verwaltung"),
    "studio": dict(en="studio|code studio", fa="استودیو", it="studio", de="studio"),
    "terminal": dict(en="terminal|command line|shell|console", fa="ترمینال|خط فرمان|کنسول", it="terminale|riga di comando", de="terminal|konsole|kommandozeile"),
    "texteditor": dict(en="text editor|editor|notepad", fa="ویرایشگر متن|ادیتور|ادیتور متن|نوت‌پد", it="editor di testo|editor", de="texteditor|editor"),
    "themes": dict(en="themes|the look", fa="تم‌ها|پوسته‌ها", it="temi", de="designs|themen"),
    "updates": dict(en="updates|the updater", fa="به‌روزرسانی‌ها|آپدیت‌ها|آپدیت", it="aggiornamenti", de="aktualisierungen|updates"),
    "versions": dict(en="file versions|versions", fa="نسخه‌ها|نسخه‌های فایل", it="versioni", de="versionen|dateiversionen"),
    "viewer3d": dict(en="3d viewer|model viewer", fa="نمایشگر سه‌بعدی|سه‌بعدی", it="visualizzatore 3d", de="3d-anzeige|3d-betrachter"),
    "voicewave": dict(en="voice wave|dictation", fa="موج صدا|تایپ صوتی|دیکته", it="dettatura|onda vocale", de="diktat|sprachwelle"),
    "voxelroom": dict(en="voxel room|minecraft room", fa="اتاق ماینکرفت|اتاق وکسل", it="stanza voxel", de="voxelraum"),
    "wikipedia": dict(en="wikipedia|wiki", fa="ویکی‌پدیا|ویکی", it="wikipedia", de="wikipedia"),
    "windows": dict(en="windows|window list|open windows", fa="پنجره‌ها|لیست پنجره‌ها", it="finestre", de="fenster|fensterliste"),
    "zorinremote": dict(en="zorin remote|pc remote|laptop remote", fa="کنترل زورین|ریموت لپ‌تاپ", it="telecomando del pc", de="pc-fernbedienung"),
}

# Lists people make: id, title, what it is called.
LISTS = {
    "notes": ("Notes", dict(en="notes|my notes|note list", fa="یادداشت‌ها|یادداشت|یادداشت‌هام|نوت‌ها", it="note|appunti|miei appunti", de="notizen|meine notizen")),
    "shopping": ("خرید", dict(en="shopping list|groceries|grocery list|shopping", fa="لیست خرید|خرید|خریدها|فهرست خرید", it="lista della spesa|spesa", de="einkaufsliste|einkaufszettel|einkauf")),
    "todo": ("To do", dict(en="to-do list|todo|task list|tasks", fa="کارها|لیست کارها|کارهای امروز|لیست کار", it="cose da fare|lista delle cose da fare|attività", de="aufgaben|to-do-liste|aufgabenliste")),
    "ideas": ("Ideas", dict(en="ideas|idea list|my ideas", fa="ایده‌ها|لیست ایده‌ها|ایده‌هام", it="idee|lista delle idee", de="ideen|ideenliste")),
    "books": ("کتاب‌ها", dict(en="book list|reading list|books to read", fa="لیست کتاب‌ها|کتاب‌ها|کتاب‌هایی که باید بخونم", it="libri da leggere|lista dei libri", de="leseliste|bücherliste")),
    "movies": ("Movies", dict(en="movie list|watch list|movies", fa="لیست فیلم‌ها|فیلم‌ها", it="film da vedere|lista dei film", de="filmliste|filme")),
    "work": ("Work", dict(en="work list|work notes", fa="لیست کارِ شرکت|یادداشت‌های کار", it="lista del lavoro", de="arbeitsliste")),
    "travel": ("سفر", dict(en="travel list|packing list|trip list", fa="لیست سفر|وسایل سفر", it="lista del viaggio|cose da mettere in valigia", de="reiseliste|packliste")),
    "uni": ("دانشگاه", dict(en="university list|uni notes|study list", fa="لیست دانشگاه|درس‌ها|یادداشت‌های دانشگاه", it="lista dell'università", de="uniliste|uni-notizen")),
}

PLACES = {
    "en": dict(left="on the left|left|to the left|on the left side|at the left|in the left half", right="on the right|right|to the right|on the right side|over on the right", bottom="at the bottom|below|on the bottom|down below|along the bottom", float="floating|in a floating window|as a floating window|as a popup", tile="tiled|as a tile|side by side with the rest"),
    "fa": dict(left="سمت چپ|چپ|طرف چپ|سمت چپ صفحه|دست چپ", right="سمت راست|راست|طرف راست|سمت راست صفحه|دست راست", bottom="پایین|پایین صفحه|اون پایین|سمت پایین", float="شناور|به صورت شناور|تو پنجرهٔ شناور", tile="کاشی|به صورت کاشی|کنار بقیه"),
    "it": dict(left="a sinistra|sulla sinistra|sul lato sinistro", right="a destra|sulla destra|sul lato destro", bottom="in basso|sotto|in fondo allo schermo", float="fluttuante|in una finestra fluttuante", tile="affiancato|accanto alle altre"),
    "de": dict(left="links|auf der linken Seite|nach links", right="rechts|auf der rechten Seite|nach rechts", bottom="unten|am unteren Rand|nach unten", float="schwebend|in einem schwebenden Fenster", tile="gekachelt|neben den anderen"),
}

NUMBERS = {
    "en": ["first|1st|number one|number 1", "second|2nd|number 2", "third|3rd|number three", "fourth|4th|number 4", "fifth|5th|number five", "sixth|number 6", "seventh|number seven", "eighth|number 8", "ninth|number 9", "tenth|number ten"],
    "fa": ["اول|یکم|شمارهٔ یک|شماره ۱", "دوم|شمارهٔ دو|شماره ۲", "سوم|شمارهٔ سه|شماره ۳", "چهارم|شمارهٔ چهار|شماره ۴", "پنجم|شمارهٔ پنج|شماره ۵", "ششم|شماره ۶", "هفتم|شماره ۷", "هشتم|شماره ۸", "نهم|شماره ۹", "دهم|شماره ۱۰"],
    "it": ["prima|numero uno|numero 1", "seconda|numero due|numero 2", "terza|numero tre", "quarta|numero 4", "quinta|numero 5", "sesta|numero sei", "settima|numero 7", "ottava|numero 8", "nona|numero 9", "decima|numero dieci"],
    "de": ["erste|Nummer eins|Nummer 1", "zweite|Nummer zwei", "dritte|Nummer 3", "vierte|Nummer vier", "fünfte|Nummer 5", "sechste|Nummer 6", "siebte|Nummer sieben", "achte|Nummer 8", "neunte|Nummer 9", "zehnte|Nummer zehn"],
}

FRAMES = {
"en": dict(
    open="open {a}|open the {a}|show {a}|show me the {a}|start {a}|launch {a}|bring up the {a}|can you open {a}|could you open the {a} please|I need the {a}|I want to see the {a}|let me see {a}|give me the {a}|get {a} up|{a} please|{a}|switch to {a}|go to {a}|take me to the {a}|I want {a} open|have the {a} open|where is my {a}, show it",
    openp="open {a} {p}|open the {a} {p}|put {a} {p}|put the {a} {p}|show {a} {p}|{a} {p}|{a} {p} please|dock {a} {p}|I want the {a} {p}|move {a} {p}|place the {a} {p}|can you put {a} {p}|bring up {a} {p}|have {a} {p}|pin the {a} {p}|launch {a} {p}|{p} I want the {a}|let me have the {a} {p}",
    close="close {a}|close the {a}|hide {a}|hide the {a}|shut {a}|quit {a}|exit the {a}|get the {a} out of the way|dismiss {a}|I'm done with {a}|I am finished with the {a}, close it|{a} can go|remove the {a} window|turn off the {a} window|put {a} away|no more {a}|I don't need the {a} any more",
    add="add {i} to {l}|add {i} to my {l}|put {i} on my {l}|put {i} on the {l}|write {i} in {l}|write {i} on my {l}|note {i} in {l}|{l}: {i}|{l}: add {i}|append {i} to the {l}|please add {i} to the {l}|in my {l} write {i}|I need {i}, put it on the {l}|we are out of {i}, add it to the {l}|don't let me forget {i}, put it in {l}|can you add {i} to my {l}|stick {i} on the {l}|write down {i} in my {l}|save {i} to {l}|{i} goes on the {l}|new line in {l}: {i}",
    remove="remove the {n} line from {l}|delete the {n} line of my {l}|take the {n} item off the {l}|remove the {n} item from my {l}|erase the {n} entry in {l}|cross out the {n} item on the {l}|the {n} thing on my {l} is done, remove it|delete {n} from the {l}|drop the {n} one from my {l}|get rid of the {n} line in {l}|I already did the {n} thing on the {l}, take it off",
    show="what is on my {l}|what's in {l}|show me what is in the {l}|read my {l}|read me the {l}|what do I have on the {l}|list my {l}|tell me what is on the {l}|what does my {l} say|read out {l}|is there anything on my {l}|which things are on the {l}",
    back="undo|undo that|go back|undo the last thing|take it back|take back what you just did|undo my last change|that was a mistake, undo it|reverse the last step|not that, go back|cancel the last command|put it back how it was|step back|I didn't mean that, undo|ctrl z",
    backto="go back to {s}|return to snapshot {s}|back to {s}|restore snapshot {s}|load {s}|take me back to {s}|I want the state from snapshot {s}|roll back to {s}|bring back snapshot {s}",
    snapshot="take a snapshot|snapshot|save this state|save this moment|make a snapshot now|save how it looks now|remember this state|keep the current state|create a restore point|save where I am|mark this point|freeze this state so I can come back",
    sync="sync|sync now|synchronize|sync everything|sync my devices|send my changes to the other devices|fetch what changed on the other devices|update all my devices|sync with the laptop|send this to my phone and tablet too|get the latest from my other device|bring everything up to date on all devices",
    resume="resume|resume here|open here what was open on the other device|continue what I was doing on my phone|bring over the windows from the laptop|pick up where I left off on the other device|show the windows I had on my laptop|move my session from the phone to here|carry on from my computer|get the same windows as on the other screen",
    no="don't open {a}|do not close {a}|never open the {a} by itself|leave {a} as it is|don't touch my {l}|don't add anything to {l}",
    join=" and | and then |, then |, and |; ",
),
"fa": dict(
    open="{a} رو باز کن|{a} را باز کن|{a} رو بیار|{a} رو نشون بده|{a} رو نشونم بده|{a} رو باز می‌کنی؟|لطفاً {a} رو باز کن|می‌خوام {a} رو ببینم|{a} رو می‌خوام|{a}|{a} لطفاً|برو به {a}|برو تو {a}|{a} رو اجرا کن|{a} رو راه بنداز|{a} رو برام باز کن|می‌شه {a} رو باز کنی|{a} رو لازم دارم|باز کن {a} رو|{a} کجاست؟ بیارش|یه {a} باز کن|{a} رو بالا بیار|{a} باز بشه",
    openp="{a} رو {p} باز کن|{a} را {p} باز کن|{a} رو بذار {p}|{a} رو بیار {p}|{a} رو {p} نشون بده|{a} {p}|{a} {p} باشه|{p} {a} رو باز کن|{a} رو ببر {p}|می‌خوام {a} {p} باشه|{a} رو {p} بذار|لطفاً {a} رو {p} باز کن|{a} رو {p} داک کن|{a} رو {p} می‌خوام|{p} {a} رو بذار|{a} رو برام {p} باز کن|{a} بره {p}|{a} بیاد {p}",
    close="{a} رو ببند|{a} را ببند|{a} رو جمع کن|{a} رو قایم کن|{a} رو مخفی کن|ببند {a} رو|{a} رو بردار|{a} بسته بشه|دیگه {a} رو لازم ندارم|دیگه {a} نمی‌خوام، ببندش|{a} رو از جلو چشمم بردار|لطفاً {a} رو ببند|کارم با {a} تموم شد|از {a} بیا بیرون|از {a} خارج شو|پنجرهٔ {a} رو ببند|{a} رو خاموش کن|{a} باز نباشه",
    add="{i} رو به {l} اضافه کن|{i} رو اضافه کن به {l}|به {l} {i} رو اضافه کن|تو {l} بنویس {i}|توی {l} بنویس: {i}|{i} رو بنویس تو {l}|{i} رو بذار تو {l}|{l}: {i}|یه خط به {l} اضافه کن: {i}|{i} هم به {l} اضافه بشه|{i} لازم داریم، بنویسش تو {l}|{i} تموم شد، به {l} اضافه‌ش کن|تو {l} یادداشت کن {i}|یادم نره {i}، بنویس تو {l}|در {l} بنویس {i}|لطفاً {i} رو تو {l} بنویس|{i} رو به {l} من اضافه کن|{l} رو باز کن و بنویس {i}|{i} بره تو {l}|برای {l} بنویس {i}",
    remove="خط {n} {l} رو پاک کن|خط {n} رو از {l} حذف کن|مورد {n} {l} رو بردار|از {l} خط {n} رو بردار|{n} رو از {l} پاک کن|مورد {n} رو از {l} حذف کن|سطر {n} {l} رو حذف کن|آیتم {n} {l} رو پاک کن|مورد {n} {l} انجام شد، برش دار|خط {n} تو {l} رو نمی‌خوام|{n}ی رو از {l} خط بزن",
    show="تو {l} چی هست؟|تو {l} چیه|{l} رو بخون|{l} رو برام بخون|چی تو {l} نوشتم؟|ببینم تو {l} چی دارم|محتوای {l} رو بگو|بگو تو {l} چیا هست|{l} چی داره؟|تو {l} چیزی هست؟|چیا تو {l} نوشته شده|{l} رو لیست کن",
    back="برگرد|لغو کن|برگردون|کار آخر رو برگردون|آخرین تغییر رو لغو کن|یه قدم برگرد عقب|اشتباه کردم، برگردون|این رو نمی‌خواستم، برگرد|مثل قبل بشه|بکنش مثل قبل|چیزی که الان شد رو لغو کن|پسش بگیر|آندو کن|فرمان آخر رو پس بگیر|نه، برگرد عقب",
    backto="برگرد به {s}|برو به اسنپ‌شات {s}|برگردون به {s}|اسنپ‌شات {s} رو برگردون|حالت {s} رو بیار|برگرد به حالت {s}|{s} رو لود کن|می‌خوام برگردم به {s}",
    snapshot="اسنپ‌شات بگیر|یه اسنپ‌شات بگیر|این لحظه رو ذخیره کن|این حالت رو ذخیره کن|وضعیت الان رو نگه دار|همین حالت رو یادت بمونه|الان رو ذخیره کن که بتونم برگردم|یه نقطهٔ بازگشت بساز|از الان اسنپ‌شات بگیر|وضعیت فعلی رو ثبت کن|از وضعیت فعلی عکس بگیر",
    sync="سینک کن|همگام کن|همگام‌سازی کن|همه‌چیز رو سینک کن|با لپ‌تاپ سینک شو|تغییرها رو بفرست به دستگاه‌های دیگه|تغییرهای گوشی رو بگیر|دستگاه‌هام رو یکی کن|با گوشی و تبلت همگام شو|آخرین تغییرات رو از لپ‌تاپ بگیر|همه دستگاه‌ها رو به‌روز کن",
    resume="ادامه بده از اون یکی دستگاه|هرچی رو گوشی باز بود اینجا باز کن|پنجره‌های لپ‌تاپ رو بیار اینجا|از همون‌جایی که رو لپ‌تاپ بودم ادامه بده|چیزهایی که رو اون یکی دستگاه باز بود رو باز کن|کارم رو از گوشی بیار اینجا|همون پنجره‌های کامپیوترم رو اینجا می‌خوام|هرچی اونجا باز گذاشتم اینجا هم بیار",
    no="{a} رو باز نکن|{a} رو نبند|به {a} دست نزن|چیزی به {l} اضافه نکن|{l} رو پاک نکن|نمی‌خوام {a} باز بشه",
    join=" و |، بعد | و بعد |، |، بعدش هم ",
),
"it": dict(
    open="apri {a}|apri il {a}|mostra {a}|mostrami {a}|fammi vedere {a}|avvia {a}|puoi aprire {a}|voglio vedere {a}|ho bisogno di {a}|{a}|{a} per favore|vai a {a}|passa a {a}|lancia {a}|tira su {a}|dammi {a}",
    openp="apri {a} {p}|metti {a} {p}|mostra {a} {p}|{a} {p}|voglio {a} {p}|sposta {a} {p}|{p} apri {a}|{p} metti {a}|puoi mettere {a} {p}|aggancia {a} {p}|tieni {a} {p}",
    close="chiudi {a}|nascondi {a}|chiudi pure {a}|non mi serve più {a}|ho finito con {a}|esci da {a}|togli di mezzo {a}|puoi chiudere {a}|fai sparire {a}|{a} si può chiudere",
    add="aggiungi {i} a {l}|aggiungi {i} alla {l}|metti {i} nella {l}|scrivi {i} in {l}|scrivi {i} nelle {l}|{l}: {i}|annota {i} in {l}|nella {l} scrivi {i}|manca {i}, mettilo nella {l}|per favore aggiungi {i} alla {l}|inserisci {i} in {l}|ricordami {i}, scrivilo in {l}",
    remove="togli la {n} riga da {l}|cancella la {n} riga di {l}|elimina la {n} voce dalla {l}|rimuovi la {n} voce da {l}|la {n} cosa in {l} è fatta, toglila|via la {n} riga dalla {l}|cancella {n} da {l}",
    show="cosa c'è in {l}|cosa c'è nella {l}|leggi {l}|leggimi la {l}|cosa ho scritto in {l}|dimmi cosa c'è nella {l}|elenca {l}|che cosa contiene {l}",
    back="annulla|annulla l'ultima cosa|torna indietro|annulla l'ultima modifica|era un errore, annulla|rimetti com'era prima|un passo indietro|non volevo, annulla|disfa",
    backto="torna a {s}|torna allo snapshot {s}|ripristina {s}|riportami a {s}|carica lo snapshot {s}",
    snapshot="fai uno snapshot|snapshot|salva questo momento|salva lo stato attuale|ricorda com'è adesso|crea un punto di ripristino|conserva lo stato di adesso",
    sync="sincronizza|sincronizza tutto|sincronizza i dispositivi|manda le modifiche agli altri dispositivi|aggiorna tutti i dispositivi|sincronizza con il portatile|prendi le novità dal telefono",
    resume="riprendi qui|continua quello che facevo sul telefono|apri qui quello che era aperto sull'altro dispositivo|porta qui le finestre del portatile|riprendi da dove ero sull'altro schermo",
    no="non aprire {a}|non chiudere {a}|lascia stare {a}|non aggiungere niente a {l}",
    join=" e | e poi |, poi |, ",
),
"de": dict(
    open="öffne {a}|öffne die {a}|zeig mir {a}|zeig {a}|starte {a}|mach {a} auf|kannst du {a} öffnen|ich will {a} sehen|ich möchte {a}|{a}|{a} bitte|geh zu {a}|wechsle zu {a}|hol mir {a}|bring {a} nach vorne|blende {a} ein",
    openp="öffne {a} {p}|zeig {a} {p}|{a} {p}|{a} bitte {p}|leg {a} {p}|mach {a} {p} auf|ich will {a} {p}|{p} bitte {a}|{p} {a} öffnen|stell {a} {p} hin|schieb {a} {p}|kannst du {a} {p} öffnen",
    close="schließe {a}|schließ {a}|mach {a} zu|{a} schließen|blende {a} aus|verstecke {a}|ich brauche {a} nicht mehr|ich bin fertig mit {a}|weg mit {a}|{a} bitte zumachen|beende {a}",
    add="füge {i} zu {l} hinzu|schreib {i} auf {l}|schreibe {i} in {l}|setz {i} auf die {l}|{l}: {i}|notiere {i} in {l}|{i} auf die {l}|wir brauchen {i}, schreib es auf die {l}|bitte {i} auf {l} setzen|trag {i} in {l} ein|auf die {l} kommt {i}|{i} ist alle, setz es auf die {l}",
    remove="lösche die {n} Zeile aus {l}|entferne die {n} Zeile von {l}|nimm die {n} Zeile aus {l}|die {n} Zeile in {l} löschen|die {n} Sache auf {l} ist erledigt, weg damit|lösch {n} von der {l}",
    show="was steht auf {l}|was steht in {l}|lies mir {l} vor|lies {l}|was ist auf der {l}|was habe ich in {l} geschrieben|sag mir, was auf der {l} steht|liste {l} auf",
    back="rückgängig|mach das rückgängig|zurück|einen Schritt zurück|das war falsch, zurück|nimm das zurück|letzte Änderung rückgängig machen|so wie vorher bitte|das wollte ich nicht, mach es rückgängig",
    backto="zurück zu {s}|geh zurück zu Snapshot {s}|stelle {s} wieder her|lade Snapshot {s}|bring mich zurück zu {s}",
    snapshot="mach einen Snapshot|Snapshot|speichere diesen Moment|speichere den jetzigen Zustand|merk dir, wie es jetzt ist|lege einen Wiederherstellungspunkt an|halte diesen Stand fest",
    sync="synchronisiere|synchronisieren|alles synchronisieren|schick meine Änderungen an die anderen Geräte|bring alle Geräte auf den gleichen Stand|synchronisiere mit dem Laptop|hol die Änderungen vom Handy",
    resume="mach hier weiter|öffne hier, was auf dem anderen Gerät offen war|weiter, wo ich am Handy aufgehört habe|bring die Fenster vom Laptop hierher|mach da weiter, wo ich am Computer war",
    no="öffne {a} nicht|schließ {a} nicht|lass {a} so|schreib nichts auf {l}",
    join=" und | und dann |, dann |, ",
),
}

LAST = dict(en="last|bottom", fa="آخر|آخرین", it="ultima", de="letzte")

# Things people write in a list, besides the event names and foods of MASSIVE.
ITEMS = {
"en": "bread|eggs|apples|two litres of milk|toothpaste|olive oil|rice|washing powder|call the bank|pay the rent|send the report to Marco|book the train|water the plants|fix the bike|the meeting is at five|buy a birthday present|read chapter four|ask about the exam date|an app that turns drawings into sound|umbrella|charger|passport|tomatoes and cheese|light bulbs|finish the lab report|email the professor|new shoes|cat food|return the library books|the wifi password is on the fridge|call Anna|coffee filters",
"fa": "نان|شیر|تخم‌مرغ|پنیر|سیب‌زمینی|دو کیلو برنج|روغن زیتون|خمیردندان|زنگ بزن به مامان|اجارهٔ خونه رو بده|گزارش رو بفرست|بلیت قطار بگیر|قرار ساعت پنج|جلسه فردا ده صبحه|هدیه برای تولد سارا|فصل سه رو بخون|کتاب‌ها رو پس بده به کتابخونه|دوچرخه رو تعمیر کن|شارژر|پاسپورت|چتر|گوجه و خیار|لامپ|گزارش آزمایشگاه رو تموم کن|ایمیل به استاد|کفش نو|غذای گربه|قبض برق|پیاز|چای|نوبت دکتر|یه برنامه که نقاشی رو صدا کنه|رمز وای‌فای رو یخچاله|موز|عسل|دفتر و خودکار|مرغ|زنگ به تعمیرکار|تمرین ریاضی|قرص سردرد",
"it": "pane|uova|due litri di latte|olio d'oliva|riso|dentifricio|chiamare la banca|pagare l'affitto|prenotare il treno|annaffiare le piante|la riunione è alle cinque|comprare un regalo|leggere il capitolo quattro|ombrello|caricabatterie|passaporto|pomodori e mozzarella|lampadine|finire la relazione|scrivere al professore|cibo per il gatto|chiamare Anna|pasta|zucchero|biscotti|un'app che trasforma i disegni in suoni",
"de": "Brot|Eier|zwei Liter Milch|Olivenöl|Reis|Zahnpasta|die Bank anrufen|Miete zahlen|Zug buchen|Blumen gießen|Treffen um fünf|Geschenk kaufen|Kapitel vier lesen|Regenschirm|Ladegerät|Reisepass|Tomaten und Käse|Glühbirnen|Laborbericht fertig schreiben|dem Professor schreiben|Katzenfutter|Anna anrufen|Nudeln|Zucker|Kekse|Bücher zurückgeben|eine App, die Bilder in Töne verwandelt",
}

# Programs that UniOS does not have: nothing to open.
UNKNOWN = dict(
    en="calculator|instagram|the camera|spotify|whatsapp|the calendar|photoshop|netflix|the map|the clock",
    fa="ماشین حساب|اینستاگرام|دوربین|واتساپ|تقویم|نقشه|ساعت|تلگرام|یوتیوب|فتوشاپ",
    it="la calcolatrice|instagram|la fotocamera|whatsapp|il calendario|la mappa|l'orologio",
    de="den Taschenrechner|Instagram|die Kamera|WhatsApp|den Kalender|die Karte|die Uhr",
)

# Talk that is not a command, beside the questions of MASSIVE.
TALK = {
"en": "hello|how are you|thank you|what can you do|I am hungry|that is nice|who made you|write a story about a dragon|what is entropy|explain quantum mechanics|good night|what does ephemeral mean|you are funny|I had a long day|translate cat to german|what is seven times eight|is it going to rain|why is the sky blue|ok|hmm",
"fa": "سلام|خوبی؟|مرسی|چه کارهایی بلدی؟|گرسنمه|چه جالب|کی تو رو ساخته|یه قصه دربارهٔ اژدها بنویس|آنتروپی یعنی چی|مکانیک کوانتوم رو توضیح بده|شب بخیر|معنی این کلمه چیه|تو بامزه‌ای|روز سختی بود|گربه به آلمانی چی می‌شه|هفت هشت تا چند تا می‌شه|فردا بارون میاد؟|چرا آسمون آبیه|باشه|خب|حوصله‌م سر رفته|پایتخت ژاپن کجاست|یه شعر از حافظ بخون|امروز چندمه|نظرت چیه|دلم گرفته",
"it": "ciao|come stai|grazie|cosa sai fare|ho fame|che bello|chi ti ha creato|scrivi una storia su un drago|cos'è l'entropia|buonanotte|quanto fa sette per otto|perché il cielo è blu|sono stanco|va bene",
"de": "hallo|wie geht es dir|danke|was kannst du|ich habe Hunger|wie schön|wer hat dich gemacht|schreib eine Geschichte über einen Drachen|was ist Entropie|gute Nacht|was ist sieben mal acht|warum ist der Himmel blau|ich bin müde|na gut",
}

# Programs, files and lists that people make themselves; the model has to find these in the names it is given.
OWN = ("budget=Monthly budget|garden=باغچه|recipes=Ricette|thesis=پایان‌نامه|chess=Chess|wheel=Color wheel|metro=Metro map|"
       "invoices=Rechnungen|diary=دفترچه خاطرات|orbit=Orbit simulator|clinic=کلینیک|summer2026=Estate 2026|unitconv=Unit converter|"
       "stars=Star chart|piano=پیانو|waves=Wave tank|cards=Lernkarten|houseplan=نقشه خانه|kitchen=Cucina|lab3=Lab report 3|"
       "rocket=موشک|sudoku=Sudoku|poems=شعرها|mosaic=Mosaic maker|trainlog=Trainingstagebuch|weights=Weights|tuner=Guitar tuner|"
       "contacts=مخاطبین|bridgecalc=Bridge calculator|maze=هزارتو|cv=Lebenslauf|birthday=تولدها|heater=Heat equation|gears=Zahnräder|"
       "fossils=Fossils|tide=جزر و مد|colormix=Color mixer|lectures=Lezioni|passwords=رمزها|spring=Spring and mass|quotes=جمله‌های قشنگ|"
       "photolab=Photo lab|rent=اجاره|medicine=داروها|gifts=Geschenke|cables=Kabel|router=روتر|morse=Morse code|tables=جدول ضرب|"
       "matrix=Matrix lab|debts=بدهی‌ها|genealogy=Family tree|kites=Aquiloni|volcano=آتشفشان|market=Marktplatz|notesuni=جزوه‌ها")
