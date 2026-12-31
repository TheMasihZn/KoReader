-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
May a shell command run without asking? Only when every program in it is known to do nothing but read.

    local run, why = ShellGuard.reads("ls -la /sdcard | sort")
        run   the command to run at once ("command ls -la /sdcard | command sort": no alias stands in for a program), or nil
        why   when nil: what makes it need the person's yes

Everything that is not understood needs a yes. Nothing here guesses what a command would change. Pure Lua.
Behaviour and cases: functions/shellAgent.function.
]]
local ShellGuard = {}

local function none(args) return #args == 0 end
local function any() return true end
--- No argument may match one of the patterns.
local function without(...)
    local bad = { ... }
    return function(args)
        for _, a in ipairs(args) do
            for _, p in ipairs(bad) do if a:find(p) then return false end end
        end
        return true
    end
end
--- Only options, no file or value: some programs write to their second name, or set what they show.
local function options(args)
    for _, a in ipairs(args) do if not a:find("^%-") then return false end end
    return true
end

-- program: which arguments still only read
local READERS = {
    ls = any, pwd = none, cd = any, echo = any, cat = any, head = any, grep = any, egrep = any, fgrep = any, wc = any, stat = any,
    cut = any, tr = any, nl = any, tac = any, rev = any, basename = any, dirname = any, readlink = any, realpath = any,
    which = any, df = any, du = any, free = any, uptime = any, uname = any, whoami = any, id = any, ps = any, cal = any,
    ["true"] = any, ["false"] = any, md5sum = any, sha1sum = any, sha256sum = any, cmp = any, diff = any, comm = any,
    tail = without("^%-%a*[fF]", "^%-%-f", "^%-%-ret"),             -- -f never ends
    printf = without("^%-"),                                        -- bash: -v
    getprop = any, nproc = any, tree = without("^%-%a*[oR]", "^%-%-o"),
    sort = without("^%-%a*[oT]", "^%-%-[octf]"),                    -- -o writes a file, --compress-program runs one
    uniq = options, hostname = none, mount = none, env = none, printenv = any, ifconfig = none,
    date = function(args)                                           -- date 12242359 sets the clock
        for _, a in ipairs(args) do if not a:find("^%+") and a ~= "-u" then return false end end
        return true
    end,
    find = without("^%-delete", "^%-exec", "^%-ok", "^%-fprint", "^%-fls"),
    ip = function(args) return #args <= 2 and (#args == 0 or args[1]:find("^[ar]") ~= nil) and (not args[2] or args[2] == "show") end,
    -- only a program in single quotes, with nothing that writes, runs or reads another program
    awk = function(args, raw)
        local i = args[1] and args[1]:find("^%-F.$") and 2 or 1
        if not (raw[i] and raw[i]:find("^'[^']*'$")) then return false end
        for _, bad in ipairs{ "system", ">", "|", "getline", "close", "@", "&" } do if args[i]:find(bad, 1, true) then return false end end
        for k = i + 1, #args do if args[k]:find("^%-") then return false end end
        return true
    end,
    sed = function(args) return args[1] == "-n" and args[2] ~= nil and args[2]:find("^[%d,$]+p$") ~= nil and (args[3] or ""):sub(1, 1) ~= "-" and #args <= 3 end,
    pm = function(args) return args[1] == "list" or args[1] == "path" end,
}

--- What the guard can't look into, wherever it stands; quoted too, because some programs run what is in their text.
local HIDDEN = { ["`"] = "`", ["%$[%(%[]"] = "$( )", ["%$'"] = "$' '", ["%${"] = "${ }", ["[<>]%("] = "<( )", ["<<"] = "<<" }

--- The command in simple commands: lists of { word, from, to }, or nil + the sign that is not understood.
local function split(text)
    local commands, words, word, from = {}, {}, nil, nil
    local i, n = 1, #text
    local function endWord(at)
        if word then words[#words + 1] = { word, from, at } word = nil end
    end
    local function endCommand(at)
        endWord(at)
        if #words > 0 then commands[#commands + 1] = words words = {} return true end
    end
    while i <= n do
        local c, two = text:sub(i, i), text:sub(i, i + 1)
        local quiet = not word and text:match("^2?>%s*/dev/null%f[%s;|&%z]", i) or not word and text:match("^2>&1%f[%s;|&%z]", i)
        if quiet then
            i = i + #quiet
        elseif c == "'" or c == '"' then
            local close = i + 1
            while close <= n and text:sub(close, close) ~= c do
                if c == '"' and text:sub(close, close) == "\\" then close = close + 1 end
                close = close + 1
            end
            if close > n then return nil, c end
            if not word then word, from = "", i end
            word = word .. text:sub(i + 1, close - 1)
            i = close + 1
        elseif c == "\\" then
            if i == n or text:sub(i + 1, i + 1) == "\n" then return nil, "\\" end
            if not word then word, from = "", i end
            word = word .. text:sub(i + 1, i + 1)
            i = i + 2
        elseif c == " " or c == "\t" then
            endWord(i - 1)
            i = i + 1
        elseif c == ";" or c == "\n" or c == "|" or two == "&&" then
            local long = two == "&&" or two == "||"
            if not endCommand(i - 1) and c ~= "\n" then return nil, long and two or c end
            if text:sub(i, i + 1) == "|&" or two == ";;" then return nil, two end
            i = i + (long and 2 or 1)
        elseif c:find("[<>&(){}#!]") and (c:find("[<>&()]") or not word) then
            return nil, c
        elseif c:find("%c") then
            return nil, ("\\%d"):format(c:byte())
        else
            if not word then word, from = "", i end
            word = word .. c
            i = i + 1
        end
    end
    endCommand(n)
    return commands
end

--- See the top. linux: "linux <command>" (the Linux inside UniOS) is looked at like the command itself.
function ShellGuard.reads(text)
    for pattern, sign in pairs(HIDDEN) do if text:find(pattern) then return nil, sign end end
    local commands, sign = split(text)
    if not commands then return nil, sign end
    if #commands == 0 then return nil, "" end
    local out, at = {}, 1
    for _, words in ipairs(commands) do
        local first = words[1][1] == "linux" and 2 or 1
        local name = words[first] and words[first][1]
        if not name then return nil, "linux" end
        local args, raw = {}, {}
        for i = first + 1, #words do
            args[#args + 1] = words[i][1]
            raw[#args] = text:sub(words[i][2], words[i][3])
        end
        -- the name has to stand there as it is: no $VARIABLE, no quotes, no path
        local plain = name:find("^[%w]+$") and text:sub(words[first][2], words[first][3]) == name
        if not (plain and READERS[name] and READERS[name](args, raw)) then return nil, name end
        for i, a in ipairs(args) do
            -- options can come out of a $VARIABLE, of {a,b} and of a file called "-delete"; no option has a dot, so *.pdf is fine
            if READERS[name] ~= any and name ~= "awk" and not raw[i]:find("^'") and (a:find("[%${]") or a:find("[%*%?%[]") and not (name == "find" and a:find("%."))) then
                return nil, name .. " " .. a
            end
        end
        out[#out + 1] = text:sub(at, words[1][2] - 1) .. (first == 2 and "" or "command ")
        at = words[1][2]
    end
    out[#out + 1] = text:sub(at)
    return table.concat(out)
end

--- The programs of a command, for the log: their names only, never what was typed after them.
function ShellGuard.program(text)
    local word = text:match("^%s*linux%s+(%S+)") or text:match("^%s*(%S+)") or ""
    word = word:match("([^/]+)$") or word
    return word:find("^[%w%.%-_+]+$") and word:sub(1, 40) or "other"
end

return ShellGuard
