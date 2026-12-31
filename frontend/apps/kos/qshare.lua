-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Sharing from Files: a copy of a file or folder goes into <Q>/Shared, which every device of Q gets with its next sync.

    QShare.start(paths, q, done)      q = the Q plugin (ui.q); copies in the background, done(results, skipped)
    QShare.where(manifests, rel, own) which devices have the same file

Rules
  * The original is never moved or changed, and nothing in Q is overwritten: another file under the same name gets
    " (2)", the same file is not copied twice.
  * Files with secrets (QTree.isSecret: keys, tokens, .env, …), .sdr folders and links are left out.
  * What is in Q already is shared already.
  * A file is written as <name>.qpart and renamed when complete, so no sync takes half a file.

plan() and freeName() need no screen and no disk: functions/qShare.function, tools/corridor/functioncases_test.lua.
]]

local QShare = { FOLDER = "Shared", PART = ".qpart", CHUNK = 1024 * 1024 }

local function base(path) return path:match("([^/]+)/*$") end

--- "a.txt" -> "a (2).txt", "a (3).txt", … until taken(name) says no.
function QShare.freeName(name, taken)
    if not taken(name) then return name end
    local stem, ext = name:match("^(.+)(%.tar%.[^.]+)$")
    if not stem then stem, ext = name:match("^(.+)(%.[^.]+)$") end
    if not stem then stem, ext = name, "" end
    local n = 2
    while taken(("%s (%d)%s"):format(stem, n, ext)) do n = n + 1 end
    return ("%s (%d)%s"):format(stem, n, ext)
end

--[[--
What has to be done for one path.
fs: kind(path) -> "file" | "directory" | nil, list(dir) -> names in order, same(a, b) -> equal content.
left_out(path) -> true for what never leaves the device.
@return { state = "copy", name, files = { { from, to } … }, skipped } with `to` below Q/Shared,
        or { state = "inQ", rel } | { state = "same", name, skipped } | { state = "refused", why = "secret" | "holdsQ" | "gone" | "empty" }
]]
function QShare.plan(fs, root, path, left_out)
    path = path:gsub("(.)/+$", "%1")
    local kind = fs.kind(path)
    if kind ~= "file" and kind ~= "directory" then return { state = "refused", why = "gone" } end
    if (root .. "/"):sub(1, #path + 1) == path .. "/" or path == "/" then return { state = "refused", why = "holdsQ" } end
    if left_out(path) then return { state = "refused", why = "secret" } end
    if path:sub(1, #root + 1) == root .. "/" then return { state = "inQ", rel = path:sub(#root + 2) } end

    local found, skipped = {}, 0
    local function walk(from, rel)
        local k = fs.kind(from)
        if left_out(from) or k ~= "file" and k ~= "directory" then
            skipped = skipped + 1
        elseif k == "file" then
            found[#found + 1] = { from, rel }
        else
            for _i, name in ipairs(fs.list(from)) do walk(from .. "/" .. name, rel .. "/" .. name) end
        end
    end
    walk(path, "")
    if #found == 0 then return { state = "refused", why = skipped > 0 and "secret" or "empty" } end

    local shared, same = root .. "/" .. QShare.FOLDER .. "/", false
    local name = QShare.freeName(base(path), function(n)
        if same or not fs.kind(shared .. n) then return false end
        same = true
        for _i, f in ipairs(found) do
            local to = shared .. n .. f[2]
            if fs.kind(to) ~= "file" or not fs.same(f[1], to) then same = false break end
        end
        return not same
    end)
    if same then return { state = "same", name = name, skipped = skipped } end
    local files = {}
    for i, f in ipairs(found) do files[i] = { f[1], name .. f[2] } end
    return { state = "copy", name = name, files = files, skipped = skipped }
end

--- Devices whose last list has the same `rel` as this one, of all devices known.
-- manifests: { [device] = { [rel] = { md5 = … } } }, own = this device's id.
-- @return have (names, in order), all (how many)
function QShare.where(manifests, rel, own)
    local mine = manifests[own] and manifests[own][rel]
    local have, all = {}, 0
    for id, list in pairs(manifests) do
        all = all + 1
        if mine and list[rel] and list[rel].md5 == mine.md5 then have[#have + 1] = id end
    end
    table.sort(have)
    return have, all
end

---------------------------------------------------------------- disk

local function disk()
    local lfs = require("libs/libkoreader-lfs")
    local fs = {}
    function fs.kind(path) return (lfs.symlinkattributes or lfs.attributes)(path, "mode") end
    function fs.list(dir)
        local out = {}
        local ok, iter, obj = pcall(lfs.dir, dir)
        if ok then for n in iter, obj do if n ~= "." and n ~= ".." then out[#out + 1] = n end end end
        table.sort(out)
        return out
    end
    function fs.same(a, b)
        if lfs.attributes(a, "size") ~= lfs.attributes(b, "size") then return false end
        local fa, fb = io.open(a, "rb"), io.open(b, "rb")
        local equal = fa ~= nil and fb ~= nil
        while equal do
            local x, y = fa:read(QShare.CHUNK), fb:read(QShare.CHUNK)
            equal = x == y
            if not x then break end
            coroutine.yield()
        end
        if fa then fa:close() end
        if fb then fb:close() end
        return equal
    end
    function fs.copy(from, to)
        local source, err = io.open(from, "rb")
        if not source then return nil, err end
        local part = to .. QShare.PART
        local target
        target, err = io.open(part, "wb")
        if not target then source:close() return nil, err end
        local ok = true
        while ok do
            local data
            data, err = source:read(QShare.CHUNK)
            if not data then ok = err == nil break end
            ok, err = target:write(data)
            coroutine.yield()
        end
        source:close()
        local closed, close_err = target:close() -- a full disk may show only here
        if ok and closed then ok, err = os.rename(part, to) else ok, err = nil, err or close_err end
        if not ok then os.remove(part) return nil, err or "?" end
        return true
    end
    return fs
end

--[[--
Shares `paths` without holding up the screen. done(results): one entry per path, as plan() gives it, with
`path` and, when copying failed, state = "failed" and `why` (the system's message).
]]
function QShare.start(paths, q, done)
    local util = require("util")
    local ui = require("ui/uimanager")
    local fs, root = disk(), q.root
    local job = coroutine.create(function()
        local results = {}
        for i, path in ipairs(paths) do
            local r = QShare.plan(fs, root, path, q.neverShared)
            r.path = path
            if r.state == "copy" then
                for _i, f in ipairs(r.files) do
                    local to = root .. "/" .. QShare.FOLDER .. "/" .. f[2]
                    local ok, err = util.makePath(to:match("^(.*)/"))
                    if ok then ok, err = fs.copy(f[1], to) end
                    if not ok then r.state, r.why = "failed", tostring(err) break end
                end
            end
            results[i] = r
        end
        return results
    end)
    local function step()
        local before = os.clock()
        local ok, results
        repeat ok, results = coroutine.resume(job) until coroutine.status(job) == "dead" or os.clock() - before > 0.03
        if coroutine.status(job) ~= "dead" then return ui:scheduleIn(0.01, step) end
        if not ok then
            require("logger").err("QShare:", results)
            results = { { state = "failed", why = tostring(results), path = paths[1] } }
        end
        done(results)
    end
    ui:nextTick(step)
end

---------------------------------------------------------------- what the person sees

--- One text for all results. q: { toDrive(rel), auto } says how the files travel.
function QShare.message(results, q)
    local _ = require("gettext")
    local T = require("ffi/util").template
    local lines, shared, left_out, near_only = {}, 0, 0, false
    for _i, r in ipairs(results) do
        local name = base(r.path)
        left_out = left_out + (r.skipped or 0)
        if r.state == "copy" or r.state == "same" then
            shared = shared + 1
            lines[#lines + 1] = r.state == "copy" and T(_("%1 is now in Q, in the folder Shared."), r.name)
                or T(_("%1 was shared already."), r.name)
            for _j, f in ipairs(r.files or {}) do near_only = near_only or not q.toDrive(QShare.FOLDER .. "/" .. f[2]) end
        elseif r.state == "inQ" then
            shared = shared + 1
            lines[#lines + 1] = T(_("%1 is in Q already."), name)
            near_only = near_only or not q.toDrive(r.rel)
        elseif r.state == "failed" then
            lines[#lines + 1] = T(_("%1 could not be copied completely: %2"), name, r.why)
        elseif r.why == "secret" then
            lines[#lines + 1] = T(_("%1 was not shared: it can hold passwords or keys."), name)
        elseif r.why == "holdsQ" then
            lines[#lines + 1] = T(_("%1 was not shared: Q itself is in it."), name)
        elseif r.why == "empty" then
            lines[#lines + 1] = T(_("%1 was not shared: it is empty."), name)
        else
            lines[#lines + 1] = T(_("%1 is not there any more."), name)
        end
    end
    if #lines > 6 then
        lines = { T(_("Shared: %1 of %2"), shared, #results), lines[1], lines[2], lines[3], "…" }
    end
    if left_out > 0 then lines[#lines + 1] = T(_("Left out: %1 (keys, passwords, links, reading data)."), left_out) end
    if shared > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = q.auto and _("Your other devices get it with the next sync of Q.")
            or _("Automatic sync is off: use Sync now in the Q menu.")
        if near_only then lines[#lines + 1] = _("Some of it goes by cable or Wi-Fi only, not through Google Drive.") end
    end
    return table.concat(lines, "\n"), shared > 0
end

--- Shares and tells the person what came of it. fm: the browser or a view of it.
function QShare.run(fm, paths)
    local q = fm.q
    if not q then return end
    local _ = require("gettext")
    local ui = require("ui/uimanager")
    local info = require("ui/widget/infomessage"):new{ text = _("Sharing through Q…"), dismissable = false }
    local waiting = true
    ui:scheduleIn(0.5, function() if waiting then ui:show(info) end end)
    QShare.start(paths, q, function(results)
        waiting = false
        ui:close(info)
        q:onQShared()
        require("apps/kos/filesview").check()
        local text, any = QShare.message(results, q:shareInfo())
        if not any then return ui:show(require("ui/widget/infomessage"):new{ text = text }) end
        ui:show(require("ui/widget/confirmbox"):new{
            icon = "notice-info", text = text, cancel_text = _("Close"), ok_text = _("Show"),
            ok_callback = function()
                local r = results[1]
                local folder = r.state == "inQ" and r.path:match("^(.*)/") or q.root .. "/" .. QShare.FOLDER
                if fm.file_chooser then fm.file_chooser:changeToPath(folder) else require("apps/kos/choosefile").show(folder) end
            end,
        })
    end)
end

--- "Devices with this file" for something that is in Q already.
function QShare.showWhere(q, path)
    local _ = require("gettext")
    local T = require("ffi/util").template
    local rel = path:sub(#q.root + 2)
    local have, all = QShare.where(q:readAllManifests(), rel, q:instanceId())
    local text
    if #have == 0 then
        text = _("This file is not in Q's list yet. It gets there with the next sync.")
    else
        text = T(_("The same file is on %1 of %2 devices, by their last sync:"), #have, all) .. "\n\n" .. table.concat(have, "\n")
    end
    require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = text })
end

--- The row in the menu of a file or folder. Called by the Q plugin.
function QShare.addButton(fm)
    fm:addFileDialogButtons("kos_q_share", function(file, is_file, _props, menu)
        local q = fm.q
        if not q or not require("libs/libkoreader-lfs").attributes(file, "mode") or file:match("/%.%.?$") then return end
        local _ = require("gettext")
        local inside = file:sub(1, #q.root + 1) == q.root .. "/"
        if inside and not is_file or (q.root .. "/"):sub(1, #file + 1) == file .. "/" then return end
        local function act() -- the menu may be that of a window, of History or of a search
            menu.close()
            if inside then QShare.showWhere(q, file) else QShare.run(menu.fm or fm, { file }) end
        end
        return {{ text = inside and _("Devices with this file") or _("Share through Q"), callback = act }}
    end)
end

return QShare
