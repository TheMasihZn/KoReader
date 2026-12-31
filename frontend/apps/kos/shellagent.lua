-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A sentence, the model on this phone, and the terminal: the model proposes a command, the terminal runs it, the model reads
what came out, and so on until it has an answer. Pure Lua: the caller asks the model, the person and the shell
(plugins/terminal.koplugin).

    ShellAgent.run(sentence, {
        linux = bool,                                      the Linux inside UniOS is installed
        ask = function(request, answered) end,             the model's server; answered(text) or answered(nil, why)
        confirm = function(command, sign, decided) end,    the person: decided(command), perhaps corrected, or decided(nil)
        shell = function(command, run, ended) end,         run: what the shell gets; ended(exit code, output) or ended(nil, why)
        record = function(command, allowed, code, bytes) end,   allowed: "read", true or false
        done = function(text, ok) end,                     once, at the end; no text: what the terminal shows is the answer
    })

A command that only reads (apps/kos/shellguard.lua) runs at once. Any other waits for the person's yes, each time.
The model never decides that. Behaviour and cases: functions/shellAgent.function.
]]
local ShellGuard = require("apps/kos/shellguard")

local ShellAgent = {}

ShellAgent.MAX_COMMANDS = 5
ShellAgent.MAX_SENTENCE = 500 -- bytes
ShellAgent.MAX_OUTPUT = 1500 -- bytes of an output that the model reads; it has 4096 tokens for everything

local PROMPT = [[
You work the shell of an Android phone (sh, toybox) for a person. The person's files are in /sdcard:
/sdcard/Download, /sdcard/Documents, /sdcard/Music, photos in /sdcard/DCIM/Camera.
Answer with exactly one line:
run: <one shell command>     to look something up or to do something
say: <text>                  the answer, short, in the language of the person, only from what the output shows
Never invent a result: run a command first. Full paths, one command, as short as possible.]]

local LINUX = "\nlinux <command> runs a command in Debian Linux, for calculating and for programs that the phone does not have."

-- { what the person says, the command, what it printed, the answer }. The last ones are nearest to the question.
local EXAMPLES = {
    { "یه پوشه به اسم کتاب توی دانلود بساز", "mkdir -p /sdcard/Download/کتاب", "", "پوشه‌ی کتاب ساخته شد." },
    { "delete a.txt in Documents", "rm /sdcard/Documents/a.txt", "rm: /sdcard/Documents/a.txt: No such file or directory", "There is no a.txt in Documents.", 1 },
    { "quanti file zip ci sono nei download?", "find /sdcard/Download -name '*.zip' | wc -l", "7", "Ci sono 7 file zip." },
    { "بزرگ‌ترین فیلم دانلود کدومه؟", "ls -S /sdcard/Download/*.mp4 | head -1", "/sdcard/Download/sea.mp4", "بزرگ‌ترین فیلم sea.mp4 است." },
    { "write call mom at the end of list.txt in Documents", "echo 'call mom' >> /sdcard/Documents/list.txt", "", "I added it to list.txt." },
    { "اسم a.pdf توی دانلود رو بکن b.pdf", "mv /sdcard/Download/a.pdf /sdcard/Download/b.pdf", "", "اسم فایل حالا b.pdf است." },
    { "read the shopping list", "find /sdcard -name '*shopping*'", "/sdcard/Documents/shopping.txt", nil },
    { nil, "cat /sdcard/Documents/shopping.txt", "milk\nrice", "Milk and rice." },
    { "حجم پوشه‌ی دانلود چقدره؟", "du -sh /sdcard/Download", "1.2G\t/sdcard/Download", "پوشه‌ی دانلود ۱٫۲ گیگابایت است." },
    { "how much space is free?", "df -h /sdcard", "Filesystem Size Used Avail Use% Mounted on\n/dev/fuse 228G 60G 168G 27% /storage/emulated", "168 GB are free." },
    { "what day is it?", "date '+%A %d %B %Y'", "Friday 04 July 2025", "It is Friday, 4 July 2025." },
    { "wie viele Bilder habe ich?", "ls /sdcard/DCIM/Camera | wc -l", "212", "Du hast 212 Bilder." },
    { "رم گوشی چقدره؟", "free -h", "Mem: 7.2G 5.1G 2.1G", "رم گوشی ۷٫۲ گیگابایت است." },
    { "مرسی", nil, nil, "خواهش می‌کنم." },
}
local WITH_LINUX_LATIN = { "what is the cosine of 2?", "linux python3 -c 'from math import *; print(cos(2))'", "-0.4161468365471424", "The cosine of 2 is about -0.416." }
local WITH_LINUX = { "کسینوس ۲ چنده؟", "linux python3 -c 'from math import *; print(cos(2))'", "-0.4161468365471424", "کسینوس ۲ برابر ‎-0.416 است." }

-- The server lets the model write nothing else (llama.cpp reads it).
local LINE = 'root ::= %s\nline ::= [^\\n]+\n'

function ShellAgent.request(messages, only_say)
    return { messages = messages, temperature = 0, max_tokens = 200, stream = false,
        grammar = LINE:format(only_say and '"say: " line' or '("run: " | "say: ") line') }
end

--- "run" or "say" and the text, or nil.
function ShellAgent.read(answer)
    local kind, text = (answer or ""):match("^%s*(%l+):%s*([^\n]-)%s*$")
    if not kind then kind, text = (answer or ""):match("^%s*(%l+):%s*([^\n]-)%s*\n") end
    if (kind == "run" or kind == "say") and text ~= "" then return kind, text end
end

--- An output as the model gets it: the beginning and the end, whole letters.
function ShellAgent.short(output)
    output = output:gsub("\27%[[%d;?]*%a", ""):gsub("[%z\1-\8\11-\31]", ""):gsub("%s+$", "")
    local max = ShellAgent.MAX_OUTPUT
    if #output <= max then return output end
    local head = output:sub(1, max * 2 / 3):gsub("[\192-\255][\128-\191]*$", "")
    local tail = output:sub(-max / 3):gsub("^[\128-\191]+", "")
    return head .. "\n…\n" .. tail
end

local function digits(s) -- Persian and Arabic digits and signs as 0-9 and .
    return (s:gsub("\219([\176-\185])", function(c) return string.char(c:byte() - 128) end)
        :gsub("\217([\160-\169])", function(c) return string.char(c:byte() - 112) end):gsub("\217\171", "."):gsub("\217\172", ","))
end

--- Does an answer hold a number that neither the outputs nor the sentence hold? Then it is not told: models misread numbers.
function ShellAgent.invented(answer, seen)
    seen = digits(seen):gsub("(%d),(%d)", "%1%2")
    for number in digits(answer):gsub("(%d),(%d%d%d)", "%1%2"):gmatch("%d[%d%.]*") do
        number = number:gsub("%.+$", "")
        if not seen:find(number:gsub("^0+(%d)", "%1"), 1, true) then return number end
    end
end

function ShellAgent.run(sentence, o)
    sentence = sentence:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if sentence == "" or #sentence > ShellAgent.MAX_SENTENCE then return o.done("the sentence is empty or too long", false) end
    local messages = { { role = "system", content = PROMPT .. (o.linux and LINUX or "") } }
    local function add(role, text) messages[#messages + 1] = { role = role, content = text } end
    local function example(e)
        if e[1] then add("user", e[1]) end
        if e[2] then
            add("assistant", "run: " .. e[2])
            add("user", "exit " .. (e[5] or 0) .. "\n" .. e[3])
        end
        if e[4] then add("assistant", "say: " .. e[4]) end
    end
    local persian = sentence:find("[\216-\219][\128-\191]") ~= nil
    for i = 1, #EXAMPLES do
        -- a small model answers in the language of its examples, so a sentence in Latin letters gets none in Persian
        if persian or not (EXAMPLES[i][4] or ""):find("[\216-\219][\128-\191]") then example(EXAMPLES[i]) end
    end
    if o.linux then example(persian and WITH_LINUX or WITH_LINUX_LATIN) end
    add("user", sentence)
    local language = persian and "Persian" or "the language of \"" .. sentence:sub(1, 60):gsub("[\192-\255][\128-\191]*$", "") .. "\""
    local count, last, seen = 0, nil, sentence

    local function step()
        o.ask(ShellAgent.request(messages, count >= ShellAgent.MAX_COMMANDS), function(answer, failed)
            local kind, text = ShellAgent.read(answer)
            if not kind then return o.done(failed or "the model gave no usable answer", false) end
            if kind == "say" then
                if ShellAgent.invented(text, seen) then return o.done(nil, true) end
                return o.done(text, true)
            end
            if text == last then return o.done("the model repeats itself", false) end -- its output is on the screen already
            if count >= ShellAgent.MAX_COMMANDS then return o.done("too many commands", false) end
            count, last = count + 1, text
            local function go(command, run, allowed)
                o.shell(command, run, function(code, output)
                    if not code then return o.done(output, false) end
                    o.record(command, allowed, code, #output)
                    add("assistant", "run: " .. command)
                    add("user", "exit " .. code .. "\n" .. ShellAgent.short(output) .. "\n(answer in " .. language .. ")")
                    seen = seen .. "\n" .. code .. "\n" .. output
                    step()
                end)
            end
            local reads, sign = ShellGuard.reads(text)
            if reads then return go(text, reads, "read") end
            o.confirm(text, sign, function(command)
                if command then return go(command, command, true) end
                o.record(text, false)
                o.done("not run", false)
            end)
        end)
    end
    step()
end

return ShellAgent
