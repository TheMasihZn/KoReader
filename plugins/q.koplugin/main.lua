--[[--
Q: the shared tree <storage root>/Q, identical on every device.

This plugin is the KOReader side of Q:
  * creates Q and Q/.q on first run (raw storage: /sdcard/Q on Android)
  * publishes this instance: Q/.q/sessions/<instanceId>/{manifest.tsv,presence.json}
    on start, on resume and every 15 minutes (only rewrites what changed)
  * shows the entanglement state of every path across all instances
  * opens Q in the file browser

Moving bytes between devices is the transport's job (tools/q: rclone bisync with
Google Drive, from Termux on the phone and from Windows/Linux on a PC). Q never
deletes anything itself.
]]

local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local PathChooser = require("ui/widget/pathchooser")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local md5 = require("ffi/sha2").md5
local time = require("ui/time")
local util = require("util")
local _ = require("gettext")

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "plugins/q.koplugin"
local QTree = dofile(plugin_dir .. "/qtree.lua")
local QFractal = require("apps/kos/qfractal")
local QCentral = require("apps/kos/qcentral")
local QFile = require("apps/kos/qfile")
local QEmoji = dofile(plugin_dir .. "/qemoji.lua")
local QRules = dofile(plugin_dir .. "/qrules.lua")
local EMOJI_TSV = util.readFromFile(plugin_dir .. "/emoji256.tsv", "rb") or ""
local EMOJI = QEmoji.parse(EMOJI_TSV)

-- Active ASAP watch interval while KOReader is on screen (mtime+size cache makes unchanged
-- scans cost <5ms, so newly added files are detected, appended, and synced ASAP).
local PUBLISH_INTERVAL = 30 -- seconds
local SLICE = time.ms(40) -- longest look at the files in one go
local QUIET = 4 -- seconds without a touch before it publishes
local SYNC_COOLDOWN = 15 -- minimum seconds between automatic async Drive dispatches
local CHUNK = 64 * 1024

-- file system adapter for QTree (lfs + streaming md5)
local fs = {}

function fs.walk(root, cb)
    local function scan(dir, prefix)
        local ok, iter, dir_obj = pcall(lfs.dir, dir)
        if not ok then return end
        for name in iter, dir_obj do
            if name ~= "." and name ~= ".." then
                local path = dir .. "/" .. name
                local rel = prefix and (prefix .. "/" .. name) or name
                -- symlinkattributes: do not follow links (no loops, no double counting)
                local attr = (lfs.symlinkattributes or lfs.attributes)(path)
                if attr and attr.mode == "directory" then
                    if not QTree.isMeta(rel) and not QTree.isSdr(rel) and not QTree.isVolatileAppCache(rel) then scan(path, rel) end
                elseif attr and attr.mode == "file" then
                    if not QTree.isSdr(rel) and not QTree.isVolatileAppCache(rel) then cb(rel, attr.size, attr.modification) end
                end
            end
        end
    end
    scan(root, nil)
end

function fs.md5(path)
    local f = io.open(path, "rb")
    if not f then return end
    local update = md5()
    while true do
        local chunk = f:read(CHUNK)
        if not chunk then break end
        update(chunk)
    end
    f:close()
    return update()
end

local function md5string(s)
    local update = md5()
    update(s)
    return update()
end

local Q = WidgetContainer:extend{
    name = "q",
    is_doc_only = false,
}

-- Reading what changed takes a moment in which no touch is answered, so it waits until the fingers rest.
local touched = 0
UIManager.event_hook:register("InputEvent", function() touched = os.time() end)
local function touching() return os.time() - touched < QUIET end

function Q:init()
    self.root = self:defaultRoot()
    self._last_sync_ts = 0
    self._startup_synced = false
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    if self.ui.addFileDialogButtons then require("apps/kos/qshare").addButton(self.ui) end
    -- Looking at every file of Q takes long on a slow phone (17 s for 900 files on an emulator), so the watch does it in
    -- slices between which touches are answered, and then rests ten times as long as it worked.
    self.publish_task = function()
        if touching() then return self:schedule(QUIET) end
        if not self.looking then
            local list, spent = {}, 0
            local work = coroutine.wrap(function()
                local t = time.now()
                fs.walk(self.root, function(rel, size, mtime)
                    list[#list + 1] = { rel, size, mtime }
                    if time.now() - t > SLICE then
                        spent = spent + time.now() - t
                        coroutine.yield()
                        t = time.now()
                    end
                end)
                spent = spent + time.now() - t
                return list
            end)
            self.looking = function()
                local found = work()
                return found, time.to_s(spent)
            end
        end
        local list, spent = self.looking()
        if not list then return self:schedule(0.05) end
        self.looking = nil
        local _m, _s, delta = self:publish(list)
        -- Share and download ASAP: trigger async Drive upload+pull on startup or any file change
        if self:syncAsap() and (delta ~= nil or not self._startup_synced) then
            self._startup_synced = true
            self:triggerAsapTransport()
        end
        self:schedule(math.max(PUBLISH_INTERVAL, 10 * spent))
    end
    self:schedule(2) -- start sharing & downloading ASAP after launch
end

function Q:onDispatcherRegisterActions()
    Dispatcher:registerAction("q_sync_now", {
        category = "none", event = "QSyncNow", title = _("Sync Q with Google Drive"), general = true,
    })
    Dispatcher:registerAction("q_check_updates", {
        category = "none", event = "QCheckUpdates", title = _("Check Q update status"), general = true,
    })
end

function Q:onQSyncNow()
    self:syncNow()
    return true
end

function Q:onQCheckUpdates()
    self:checkUpdates()
    return true
end

--- Q lives inside the KOReader folder (<kodir>/Q, see doc/qFractal.md). A device that already
-- has <storage root>/Q keeps using it until <kodir>/Q exists or another folder is chosen.
function Q:defaultRoot()
    local home = Device.home_dir or (Device:isAndroid() and require("android").getExternalStoragePath()) or nil
    local kodir = QFractal.koreaderDir{ data_dir = DataStorage:getDataDir(), cwd = lfs.currentdir() }
    local root, why = QFractal.resolveRoot(self:fractalFs(), {
        setting = G_reader_settings:readSetting("q_root"), kodir = kodir, home = home,
    })
    self.root_reason = why
    return root
end

--- File system adapter for QFractal (lfs + io).
function Q:fractalFs()
    if self._ffs then return self._ffs end
    local f = {}
    function f.kind(p) return lfs.attributes(p, "mode") end
    function f.mkdir(p) return util.makePath(p) end
    function f.size(p) return lfs.attributes(p, "size") end
    function f.read(p)
        local h = io.open(p, "rb"); if not h then return end
        local s = h:read("*a"); h:close(); return s
    end
    function f.write(p, s)
        local h = assert(io.open(p, "wb")); h:write(s); h:close()
    end
    function f.append(p, s)
        local h = assert(io.open(p, "ab")); h:write(s); h:close()
    end
    function f.list(d)
        local out = {}
        local ok, iter, obj = pcall(lfs.dir, d)
        if ok then for n in iter, obj do if n ~= "." and n ~= ".." then out[#out + 1] = n end end end
        table.sort(out)
        return out
    end
    self._ffs = f
    return f
end

--- The fractal levels of Q: φ0 (oldest, most summarized) to the active desktop (deepest).
function Q:showFractal()
    local fs = self:fractalFs()
    local lines = { _("Q: ") .. self.root .. " (" .. tostring(self.root_reason) .. ")", "" }
    for _, lv in ipairs(QFractal.levels(fs, self.root)) do
        local span = fs.read(lv.path .. "/" .. QFractal.SPAN) or ""
        local sunk = span:match("\tsink\t([^\t]*)\t[^\n]*\n$") or ""
        local integral = fs.kind(lv.path .. "/" .. QFractal.INTEGRAL) == "file"
        lines[#lines + 1] = ("φ%d  %s  %s  %d hop(s)%s"):format(lv.phi,
            lv.sealed and _("older version, append-only") or _("current OS, read-write"),
            sunk ~= "" and (_("last sink ") .. sunk) or "", lv.phi + 1,
            integral and _("  .integral holds every level below") or "")
    end
    UIManager:show(TextViewer:new{ title = _("Q fractal"), text = table.concat(lines, "\n"), text_type = "code" })
end

--- Seal the active level and open a new inner Q (nothing is moved).
--- Integrate every level (no file is moved): Q/.integral then holds every lower file. Master only.
-- Sinking itself (moving the whole Q one level in) runs from a shell with KOReader closed:
-- tools/q/qsink.lua plan|sink|undo (doc/qFractal.md).
function Q:integrateFractal()
    local ConfirmBox = require("ui/widget/confirmbox")
    local fs, me = self:fractalFs(), self:instanceId()
    local master = QCentral.master(fs, self.root)
    if master and master ~= me then
        UIManager:show(InfoMessage:new{ text = ("Only the master (%s) writes the integrals of Q."):format(master) })
        return
    end
    UIManager:show(ConfirmBox:new{
        text = _("Write .integral in every level that has a level below it? It copies every lower file's text into one file; nothing is moved or deleted.")
            .. (master and "" or ("\n\nNo master yet: this device (%s) becomes the master of Q."):format(me)),
        ok_text = _("Integrate"),
        ok_callback = function()
            local clock = os.date("!%Y-%m-%dT%H:%MZ")
            QCentral.claimMaster(fs, self.root, me, clock)
            local hash = function(sx) local u = md5(); u(sx); return u() end
            local res = require("apps/kos/qsink").integrateAll(fs, self.root, clock, hash)
            QFile.refresh(fs, self.root, QFractal.levels(fs, self.root), clock)
            local lines = {}
            for phi = 0, 64 do
                if res[phi] then lines[#lines + 1] = ("φ%d: %d files, %d carried%s"):format(phi, res[phi].files,
                    res[phi].carried, res[phi].png and ", .integral.png" or "") end
            end
            UIManager:show(InfoMessage:new{ text = #lines > 0 and table.concat(lines, "\n") or _("Q has one level only.") })
        end,
    })
end

--- Offline cleanup plan: files of older levels that the online node also holds. Changes nothing.
function Q:evictPlan()
    local manifest = self:publish()
    if not manifest then return end
    local held = {}
    for id, m in pairs(self:readAllManifests() or {}) do
        if id ~= self:instanceId() then for _, e in pairs(m) do if e.md5 then held[e.md5] = true end end end
    end
    local pinned = {}
    for _, e in ipairs(require("apps/kos/qsink").pinned(self:fractalFs(), self.root)) do pinned[e.target] = true end
    local plan, bytes = QCentral.evictPlan(manifest, function(h) return held[h] end, { pinned = pinned })
    local lines = { ("# Offline cleanup plan %s"):format(os.date("!%Y-%m-%dT%H:%MZ")), "",
        ("%d files, %d bytes could go from this device: another device or the central Q holds the same bytes."):format(#plan, bytes),
        "Nothing was deleted. Only older levels (Q/…) are listed; the current level, .q and pinned files stay.", "" }
    for i = 1, math.min(#plan, 500) do lines[#lines + 1] = ("%d\t%s"):format(plan[i].size, plan[i].rel) end
    local text = table.concat(lines, "\n") .. "\n"
    util.makePath(self.root .. "/" .. QTree.META_DIR)
    local h = io.open(self.root .. "/" .. QTree.META_DIR .. "/evict-plan.tsv", "wb")
    if h then h:write(text); h:close() end
    UIManager:show(TextViewer:new{ title = _("Offline cleanup plan"), text = text, text_type = "code" })
end

--- Rewrites level.q in every level: CSV index, pending "!" tasks, span, prompt for models.
function Q:refreshLevelFiles()
    local fs = self:fractalFs()
    local res = QFile.refresh(fs, self.root, QFractal.levels(fs, self.root), os.date("!%Y-%m-%dT%H:%MZ"))
    local lines = {}
    for phi = 0, #res do
        if res[phi] then lines[#lines + 1] = ("φ%d: %d entries, %d pending task(s)"):format(phi, res[phi].entries, res[phi].pending) end
    end
    UIManager:show(InfoMessage:new{ text = _("level.q written\n") .. table.concat(lines, "\n") })
end

--- Dedup report: cut every file of Q (up to 8 MB each) into content-defined chunks in memory
-- and list the chunks that several files share. Nothing is changed; the report goes to
-- Q/.q/dedup-report.md for the master (a person or a model) to decide what to merge.
function Q:dedupReport()
    local fs, recipes, skipped = self:fractalFs(), {}, 0
    local function hash(sx) local u = md5(); u(sx); return u() end
    local function walk(dir, prefix)
        for _, name in ipairs(fs.list(dir)) do
            local p, rel = dir .. "/" .. name, prefix and (prefix .. "/" .. name) or name
            local k = fs.kind(p)
            if k == "directory" and not QTree.isMeta(rel) and not QTree.isSdr(rel) then walk(p, rel)
            elseif k == "file" and not QTree.isSdr(rel) then
                if (fs.size(p) or 0) > 8 * 1024 * 1024 then skipped = skipped + 1 else
                    local data = fs.read(p) or ""
                    local r = {}
                    for _, c in ipairs(QCentral.chunk(data)) do
                        r[#r + 1] = hash(data:sub(c[1], c[1] + c[2] - 1)) .. "\t" .. c[2]
                    end
                    recipes[rel] = r
                end
            end
        end
    end
    walk(self.root, nil)
    local ov, tot = QCentral.overlaps(recipes)
    local lines = { ("# Dedup report %s"):format(os.date("!%Y-%m-%dT%H:%MZ")), "",
        ("%d bytes in files, %d after dedup, %d saved; %d shared chunks; %d files over 8 MB skipped"):format(
            tot.logical, tot.stored, tot.saved, #ov, skipped), "" }
    local adj = QCentral.adjacent(ov, QFractal.phiOf, 1)
    lines[#lines + 1] = "## Temporal neighbours first (same or next level)"
    lines[#lines + 1] = ""
    for i = 1, math.min(#adj, 100) do
        lines[#lines + 1] = ("- Δφ=%d, %d B × %d: %s"):format(adj[i].spread, adj[i].bytes, #adj[i].files, table.concat(adj[i].files, ", "))
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "## All overlaps"
    lines[#lines + 1] = ""
    for i = 1, math.min(#ov, 200) do
        lines[#lines + 1] = ("- %d B × %d: %s"):format(ov[i].bytes, #ov[i].files, table.concat(ov[i].files, ", "))
    end
    local text = table.concat(lines, "\n") .. "\n"
    util.makePath(self.root .. "/" .. QTree.META_DIR)
    local h = io.open(self.root .. "/" .. QTree.META_DIR .. "/dedup-report.md", "wb")
    if h then h:write(text); h:close() end
    UIManager:show(TextViewer:new{ title = _("Q dedup report"), text = text, text_type = "code" })
end

--- Write the integrand of φ0 (everything deeper, within 16 KB) for a person or a model to integrate.
function Q:writeIntegrand()
    local fs = self:fractalFs()
    local levels = QFractal.levels(fs, self.root)
    local buttons = {}
    for i = 1, #levels - 1 do
        local phi = levels[i].phi
        buttons[#buttons + 1] = { { text = ("φ%d: integrate φ%d..φ%d"):format(phi, phi + 1, #levels - 1), callback = function()
            UIManager:close(self._integrand_dialog)
            local text, st = QFractal.integrand(fs, self.root, phi)
            local out = self.root .. "/" .. QTree.META_DIR .. "/integrand-phi" .. phi .. ".md"
            util.makePath(self.root .. "/" .. QTree.META_DIR)
            local h = io.open(out, "wb"); if h then h:write(text); h:close() end
            UIManager:show(TextViewer:new{
                title = ("Integrand φ%d (%d files%s)"):format(phi, st.files, st.truncated and ", cut at 16 KB" or ""),
                text = text,
            })
        end } }
    end
    if #buttons == 0 then
        UIManager:show(InfoMessage:new{ text = _("Q has one level only: nothing deeper to integrate yet.") })
        return
    end
    self._integrand_dialog = ButtonDialog:new{ title = _("Integrate which level?"), buttons = buttons }
    UIManager:show(self._integrand_dialog)
end

function Q:instanceId()
    local id = G_reader_settings:readSetting("q_instance_id")
    if id then return id end
    local device = Device.model or "device"
    local app = (DataStorage:getDataDir():match("([^/]+)/?$") or "koreader")
    return QTree.instanceId(device, app)
end

--- Publishing every 15 minutes can be switched off (Quick settings "Q sync", or the Q menu):
-- setting q_publish, on unless set to false.
function Q:publishing()
    return G_reader_settings:nilOrTrue("q_publish")
end

--- ASAP auto-sync: share local changes and download remote files immediately (default ON).
function Q:syncAsap()
    return G_reader_settings:nilOrTrue("q_sync_asap")
end

function Q:triggerAsapTransport()
    if require("apps/kos/drive").guest() then return false end -- a guest syncs nothing
    local now = os.time()
    if now - (self._last_sync_ts or 0) < SYNC_COOLDOWN then return false end
    self._last_sync_ts = now
    return self:dispatchAsyncTransport() ~= nil
end

--- Files put something into Q (apps/kos/qshare.lua): it goes out now, also shortly after another sync.
function Q:onQShared()
    self._last_sync_ts = 0
    self:schedule(1)
end

--- What never leaves this device: secrets and KOReader's own data beside a book.
function Q.neverShared(path)
    return QTree.isSecret(path) or QTree.isSdr(path) or QTree.isPartial(path)
end

--- How shared files travel, for the message that says so.
function Q:shareInfo()
    local rules = self:policy()
    return {
        auto = self:publishing() and self:syncAsap(),
        toDrive = function(rel) return QRules.toDrive(rules, rel) end,
    }
end

function Q:schedule(seconds)
    UIManager:unschedule(self.publish_task)
    if not self:publishing() then return end
    UIManager:scheduleIn(seconds or PUBLISH_INTERVAL, self.publish_task)
end

-- Sent by the Q sync tile after it changed q_publish.
function Q:onKosQPublishChanged()
    if self:publishing() then self:schedule(1) else self:stop() end
end

-- Nothing runs hidden: publishing only happens while KOReader is on screen.
function Q:stop()
    UIManager:unschedule(self.publish_task)
    self.looking = nil
end
function Q:onResume()
    self._startup_synced = false -- re-check Drive for remote updates ASAP on resume
    self:schedule(1)
end
Q.onSuspend = Q.stop
Q.onRequestSuspend = Q.stop
Q.onCloseWidget = Q.stop

function Q:sessionDir(id)
    return self.root .. "/" .. QTree.META_DIR .. "/sessions/" .. (id or self:instanceId())
end

--- Writes a file only when its content changed (keeps the transport quiet).
local function writeIfChanged(path, data)
    if util.readFromFile(path, "rb") == data then return false end
    return util.writeToFile(data, path, true)
end

--- Appends `data` to `path` (creating it if needed). Lossless append-only helper.
local function appendFile(path, data)
    local f, err = io.open(path, "ab")
    if not f then return false, err end
    f:write(data)
    f:close()
    return true
end

function Q:cursorPath()
    return DataStorage:getSettingsDir() .. "/q_cursor.txt"
end

function Q:readLocalCursor()
    local raw = util.readFromFile(self:cursorPath(), "rb")
    return tonumber(raw and raw:match("%d+")) or 0
end

function Q:saveLocalCursor(seq)
    util.writeToFile(tostring(seq) .. "\n", self:cursorPath(), true)
end

--- Seeds Q/.q/bin with the transport scripts carried inside the APK, so a new
-- device needs nothing but this app: `bash /sdcard/Q/.q/bin/q-sync.sh setup` in Termux.
function Q:seedTransport()
    local bin = self.root .. "/" .. QTree.META_DIR .. "/bin"
    if not util.makePath(bin) then return end
    for _i, name in ipairs({ "q-sync.sh", "q-sync.ps1" }) do
        local data = util.readFromFile(plugin_dir .. "/transport/" .. name, "rb")
        if data then writeIfChanged(bin .. "/" .. name, data) end
    end
    -- the emoji list, so every node and the PC tools pick the same emoji for the same hash
    if #EMOJI == 256 then writeIfChanged(self.root .. "/" .. QTree.META_DIR .. "/emoji256.tsv", EMOJI_TSV) end
    -- rules that live in Q: written once with defaults, then edited in Q by the person
    local policy_path = self.root .. "/" .. QTree.META_DIR .. "/policy.tsv"
    if not util.readFromFile(policy_path, "rb") then util.writeToFile(QRules.DEFAULT_POLICY, policy_path, true) end
    if util.makePath(self.root .. "/nfc") and not util.readFromFile(self.root .. "/nfc/tags.tsv", "rb") then
        util.writeToFile(QRules.DEFAULT_TAGS, self.root .. "/nfc/tags.tsv", true)
    end
    -- local-only paths (builds, APKs, models) never go to Drive: the transport reads this file
    writeIfChanged(self.root .. "/" .. QTree.META_DIR .. "/drive-excludes.txt", QRules.driveExcludes(self:policy()))
end

--- The rules of Q/.q/policy.tsv (defaults when the file is missing or empty).
function Q:policy()
    local rules = QRules.parsePolicy(util.readFromFile(self.root .. "/" .. QTree.META_DIR .. "/policy.tsv", "rb"))
    if #rules == 0 then rules = QRules.parsePolicy(QRules.DEFAULT_POLICY) end
    return rules
end

--- { [journal name] = md5 } of Q/.q/settings/*.qset (settings and layout of every node).
function Q:settingsHashes(cache)
    local out = {}
    local dir = self.root .. "/" .. QTree.META_DIR .. "/settings"
    fs.walk(dir, function(rel, size, mtime)
        if rel:find("/") or not rel:match("%.qset$") then return end
        local key = QTree.META_DIR .. "/settings/" .. rel
        local c = cache and cache[key]
        if c and c.size == size and c.mtime == mtime then
            out[rel] = c.md5
        else
            out[rel] = fs.md5(dir .. "/" .. rel)
            if cache and out[rel] then cache[key] = { size = size, mtime = mtime, md5 = out[rel] } end
        end
    end)
    return out
end

--- This node's Q state hash: files + settings journals (what state.txt holds).
function Q:stateHash(manifest)
    return QTree.stateHash(manifest, md5string, self:settingsHashes())
end

--- Q state emoji of this node (4 emoji, equal on two nodes exactly when their Qs are equal).
function Q:stateEmoji(manifest)
    return QEmoji.fromHex(EMOJI, self:stateHash(manifest), QEmoji.STATE_COUNT)
end

--- { [id] = hex } from every node's Q/.q/sessions/<id>/state.txt.
function Q:readAllStates()
    local states = {}
    local sessions = self.root .. "/" .. QTree.META_DIR .. "/sessions"
    local ok, iter, dir_obj = pcall(lfs.dir, sessions)
    if not ok then return states end
    for id in iter, dir_obj do
        if id ~= "." and id ~= ".." then
            local text = util.readFromFile(sessions .. "/" .. id .. "/state.txt", "rb")
            local hex = text and text:match("^(%x+)")
            if hex then states[id] = hex end
        end
    end
    return states
end

--- Node emoji of an instance id (3 emoji, shown above the node).
function Q:nodeEmoji(id)
    return QEmoji.fromHex(EMOJI, md5string(id), QEmoji.NODE_COUNT)
end

--[[--
The "everything is one" banner: one line for the whole Q, then one per node with its node emoji
and its Q state emoji. Returns text, oneness.
]]
function Q:onenessText(manifests)
    local o = QTree.oneness(manifests, md5string, self:readAllStates())
    local lines = {}
    if o.one then
        local e = QEmoji.fromHex(EMOJI, o.hash[o.ids[1]], QEmoji.STATE_COUNT)
        lines[1] = _("All one · همه یکی‌اند") .. "  " .. QEmoji.label(e, "fa")
        lines[2] = ("%d nodes: same files, same settings, same layout."):format(#o.ids)
    elseif #o.ids < 2 then
        lines[1] = _("Only this node so far · فقط همین نود")
    else
        lines[1] = ("Not one yet · هنوز یکی نیستند: %d different states on %d nodes"):format(o.groups, #o.ids)
    end
    for _i, id in ipairs(o.ids) do
        local mark = (id == self:instanceId()) and " (this)" or ""
        lines[#lines + 1] = ("%s %s%s  →  %s"):format(QEmoji.emojiText(self:nodeEmoji(id)), id, mark,
            QEmoji.label(QEmoji.fromHex(EMOJI, o.hash[id], QEmoji.STATE_COUNT), "fa"))
    end
    return table.concat(lines, "\n"), o
end

function Q:showOneness()
    local manifest, stats = self:publish()
    if not manifest then
        UIManager:show(InfoMessage:new{ text = _("Q is not writable: ") .. tostring(stats) })
        return
    end
    UIManager:show(InfoMessage:new{ text = (self:onenessText(self:readAllManifests())) })
end

--- Appends a new delta revision to Q/.q/ledger.tsv and generates/appends
-- immutable catch-up scripts under Q/.q/updates/ so other devices can check
-- whether they are up to date and download all changes asynchronously.
function Q:appendUpdateScripts(diff, fingerprint)
    local added_n = #(diff.added or {})
    local updated_n = #(diff.updated or {})
    if added_n == 0 and updated_n == 0 then return nil end

    local ledger_path = self.root .. "/" .. QTree.LEDGER_REL
    local updates_dir = self.root .. "/" .. QTree.UPDATES_REL
    if not util.makePath(updates_dir) then return nil end

    local existing_ledger = util.readFromFile(ledger_path, "rb")
    local ledger = QTree.parseLedger(existing_ledger)
    local next_seq = ledger.latest_seq + 1
    local ts = os.date("!%Y-%m-%dT%H:%M:%SZ")
    local inst = self:instanceId()

    -- 1. Append to Q/.q/ledger.tsv (create with header if new)
    local delta_tsv = QTree.formatLedgerDelta(next_seq, ts, inst, fingerprint, diff, not existing_ledger or existing_ledger == "")
    appendFile(ledger_path, delta_tsv)

    -- 2. Write immutable per-revision delta scripts (.sh and .ps1)
    local step_base = QTree.stepBaseName(next_seq, fingerprint)
    local step_sh = updates_dir .. "/" .. step_base .. ".sh"
    local step_ps1 = updates_dir .. "/" .. step_base .. ".ps1"
    util.writeToFile(QTree.renderUpdateStepSh(next_seq, ts, inst, fingerprint, diff), step_sh, true)
    util.writeToFile(QTree.renderUpdateStepPs1(next_seq, ts, inst, fingerprint, diff), step_ps1, true)

    -- 3. Auto-append one invocation line to master append-only catch-up scripts
    local master_sh = updates_dir .. "/q-update.sh"
    if not util.readFromFile(master_sh, "rb") then
        util.writeToFile(QTree.masterUpdateHeaderSh(), master_sh, true)
    end
    appendFile(master_sh, QTree.masterUpdateAppendLineSh(next_seq, step_base, added_n, updated_n, ts, inst))

    local master_ps1 = updates_dir .. "/q-update.ps1"
    if not util.readFromFile(master_ps1, "rb") then
        util.writeToFile(QTree.masterUpdateHeaderPs1(), master_ps1, true)
    end
    appendFile(master_ps1, QTree.masterUpdateAppendLinePs1(next_seq, step_base, added_n, updated_n, ts, inst))

    -- This device already holds the files it just published; advance local cursor
    if next_seq > self:readLocalCursor() then
        self:saveLocalCursor(next_seq)
    end
    return {
        seq = next_seq,
        added = added_n,
        updated = updated_n,
        step_base = step_base,
    }
end

--- Scans Q and publishes manifest, presence, and append-only ledger/update scripts.
-- list: the files as fs.walk found them, when somebody has looked already. Returns manifest, stats, delta_info or nil, error.
function Q:publish(list)
    local ok, err = util.makePath(self:sessionDir())
    if not ok then
        logger.warn("Q: cannot create", self:sessionDir(), err)
        return nil, err
    end
    self:seedTransport()
    local dir = self:sessionDir()
    local prev_manifest = QTree.parse(util.readFromFile(dir .. "/manifest.tsv", "rb") or "")
    local cache_settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/q_hashcache.lua")
    local cache = cache_settings:readSetting("files", {})
    local t0 = os.time()
    local manifest, stats = QTree.scan(list and {
        md5 = fs.md5, walk = function(_root, cb) for _i, f in ipairs(list) do cb(f[1], f[2], f[3]) end end,
    } or fs, self.root, cache, t0)
    local settings_hashes = self:settingsHashes(cache)
    cache_settings:saveSetting("files", cache)
    cache_settings:flush()
    local fp = QTree.fingerprint(manifest, md5string)
    writeIfChanged(dir .. "/manifest.tsv", QTree.serialize(manifest))
    -- files + settings: other nodes compare this to see whether everything is one
    writeIfChanged(dir .. "/state.txt", QTree.stateHash(manifest, md5string, settings_hashes) .. "\n")
    local version = require("version"):getCurrentRevision()
    writeIfChanged(dir .. "/presence.json", QTree.presence{
        instanceId = self:instanceId(),
        device = Device.model or "unknown",
        app = DataStorage:getDataDir(),
        version = version or "unknown",
        fingerprint = fp,
        files = stats.files,
        bytes = stats.bytes,
        -- day resolution: presence does not churn the transport every 15 minutes
        lastSeenDay = os.date("!%Y-%m-%d"),
    })

    -- If ledger does not exist yet and Q already has files, seed revision 1 from full manifest;
    -- otherwise append only newly added or changed files.
    local ledger_exists = util.readFromFile(self.root .. "/" .. QTree.LEDGER_REL, "rb") ~= nil
    local diff = QTree.diff(ledger_exists and prev_manifest or {}, manifest)
    -- the Drive ledger lists only what goes to Drive; local-only files travel by cable/Wi-Fi/BLE
    local rules = self:policy()
    for _i, k in ipairs({ "added", "updated" }) do
        local kept = {}
        for _j, e in ipairs(diff[k] or {}) do
            if QRules.toDrive(rules, e.path) then kept[#kept + 1] = e end
        end
        diff[k] = kept
    end
    local delta = self:appendUpdateScripts(diff, fp)

    logger.info("Q: published", stats.files, "files,", stats.hashed, "hashed in", os.time() - t0, "s",
        delta and ("(rev " .. delta.seq .. " +" .. delta.added .. " ~" .. delta.updated .. ")") or "")
    return manifest, stats, delta
end

--- Triggers asynchronous background upload to Google Drive Q + local download of remote updates.
function Q:dispatchAsyncTransport()
    local script = self.root .. "/" .. QTree.META_DIR .. "/bin/q-sync.sh"
    local q_esc = self.root:gsub("'", "'\\''")
    local s_esc = script:gsub("'", "'\\''")
    if Device:isAndroid() then
        -- Best-effort non-blocking trigger via Termux RUN_COMMAND service (works when Termux
        -- has allow-external-apps=true); falls back cleanly without blocking UI.
        local cmd = string.format(
            "am startservice --user 0 -n com.termux/.app.RunCommandService -a com.termux.RUN_COMMAND "
            .. "--es com.termux.RUN_COMMAND_PATH '/data/data/com.termux/files/usr/bin/bash' "
            .. "--esa com.termux.RUN_COMMAND_ARGUMENTS '%s,sync-async' "
            .. "--ez com.termux.RUN_COMMAND_BACKGROUND true >/dev/null 2>&1 &",
            s_esc
        )
        local ok = pcall(os.execute, cmd)
        return ok and "termux" or nil
    else
        local cmd = string.format("Q='%s' bash '%s' sync-async >/dev/null 2>&1 &", q_esc, s_esc)
        local ok = pcall(os.execute, cmd)
        return ok and "shell" or nil
    end
end

--- User pressed "Sync now": hash new files, append update script, upload to Drive & pull async.
function Q:syncNow()
    local manifest, stats, delta = self:publish()
    if not manifest then
        UIManager:show(InfoMessage:new{ text = _("Q is not writable: ") .. tostring(stats) })
        return
    end
    local via = self:dispatchAsyncTransport()
    local lines = {}
    lines[#lines + 1] = string.format(_("Q scanned: %d files (%.1f MB)"), stats.files, stats.bytes / 1048576)
    if delta then
        lines[#lines + 1] = string.format(
            _("Appended update rev %04d (+%d added, ~%d updated)\nScript: Q/.q/updates/%s.sh"),
            delta.seq, delta.added, delta.updated, delta.step_base)
    else
        lines[#lines + 1] = _("No new local file changes to append.")
    end
    if via then
        lines[#lines + 1] = _("Async Google Drive upload & local download triggered in background.")
    else
        lines[#lines + 1] = _("Run in Termux: bash " .. self.root .. "/.q/bin/q-sync.sh sync-async")
    end
    UIManager:show(InfoMessage:new{ text = table.concat(lines, "\n"), timeout = 5 })
end

--- Compares this device's local Q files & cursor against Q/.q/ledger.tsv to check if up to date.
function Q:checkUpdates()
    local manifest, stats = self:publish()
    if not manifest then
        UIManager:show(InfoMessage:new{ text = _("Q is not writable: ") .. tostring(stats) })
        return
    end
    local ledger_text = util.readFromFile(self.root .. "/" .. QTree.LEDGER_REL, "rb") or ""
    local ledger = QTree.parseLedger(ledger_text)
    local plan = QTree.planCatchUp(ledger, manifest, self:readLocalCursor())
    local out = {
        "Q: " .. self.root,
        string.format("local cursor: seq %d   repository ledger: seq %d", plan.last_seq, plan.latest_seq),
        plan.up_to_date and "STATUS: UP TO DATE" or string.format("STATUS: BEHIND (%d file(s) missing/outdated)", #plan.to_download),
        "",
        "Async catch-up on any device:",
        "  Termux/Linux: bash " .. self.root .. "/.q/updates/q-update.sh",
        "  Check only:   bash " .. self.root .. "/.q/updates/q-update.sh check",
        "  Windows:      .\\Q\\.q\\updates\\q-update.ps1",
    }
    local entries = {}
    for _, item in ipairs(plan.to_download) do
        entries[#entries + 1] = { path = item.path, info = string.format("%s · rev %04d", item.reason, item.seq) }
    end
    self:showTree{
        title = _("Q update status"),
        subtitle = plan.up_to_date and _("Up to date")
            or string.format(_("Behind: %d file(s) missing or outdated"), #plan.to_download),
        details = table.concat(out, "\n"),
        entries = entries,
        empty = _("Nothing to download."),
    }
end

--- The files of a Q list as a folder tree, like the file browser: folders first with how many files
-- they hold, tap a folder to open or close it. `p.entries`: { path, info }; `p.details`: the text the
-- "Details" row shows; `p.keep_top`: the first level are group folders (never joined).
function Q:showTree(p)
    local Menu = require("ui/widget/menu")
    local tree = QTree.pathTree(p.entries, { keep_top = p.keep_top })
    local expanded = {}
    if p.keep_top then
        for _, d in ipairs(tree.dirs) do expanded[d.path] = true end -- groups start open
    end
    local menu
    local function items()
        local t = {}
        if p.details then
            t[#t + 1] = { text = "ⓘ " .. _("Details"), callback = function()
                UIManager:show(TextViewer:new{ title = p.title, text = p.details, text_type = "code" })
            end }
        end
        local all = QTree.treeDirs(tree)
        if #all > 0 then
            local any_closed = false
            for _, d in ipairs(all) do if not expanded[d] then any_closed = true break end end
            t[#t + 1] = { text = any_closed and ("⊞ " .. _("Open all folders")) or ("⊟ " .. _("Close all folders")),
                callback = function()
                    for _, d in ipairs(all) do expanded[d] = any_closed or nil end
                    menu:switchItemTable(nil, items(), 1)
                end }
        end
        local rows = QTree.treeRows(tree, expanded)
        if #rows == 0 and p.empty then
            t[#t + 1] = { text = p.empty, select_enabled = false }
        end
        for _, r in ipairs(rows) do
            local indent = string.rep("\u{2003}", r.depth)
            if r.kind == "dir" then
                local index = #t + 1
                t[index] = {
                    text = indent .. (r.open and "▾ " or "▸ ") .. r.name .. "/",
                    mandatory = tostring(r.count),
                    bold = true,
                    callback = function()
                        expanded[r.path] = (not r.open) or nil
                        menu:switchItemTable(nil, items(), index)
                    end,
                }
            else
                t[#t + 1] = {
                    text = indent .. "\u{2003}" .. r.name,
                    mandatory = r.entry.info,
                    callback = function()
                        UIManager:show(InfoMessage:new{ text = r.path .. (r.entry.info and ("\n\n" .. r.entry.info) or "") })
                    end,
                }
            end
        end
        return t
    end
    menu = Menu:new{
        title = p.title,
        subtitle = p.subtitle,
        item_table = items(),
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
    }
    UIManager:show(menu)
end

function Q:readAllManifests()
    local manifests = {}
    local sessions = self.root .. "/" .. QTree.META_DIR .. "/sessions"
    local ok, iter, dir_obj = pcall(lfs.dir, sessions)
    if not ok then return manifests end
    for id in iter, dir_obj do
        if id ~= "." and id ~= ".." then
            local text = util.readFromFile(sessions .. "/" .. id .. "/manifest.tsv", "rb")
            if text then manifests[id] = QTree.parse(text) end
        end
    end
    return manifests
end

function Q:showStatus()
    local manifest, stats = self:publish()
    if not manifest then
        UIManager:show(InfoMessage:new{ text = _("Q is not writable: ") .. tostring(stats) })
        return
    end
    local manifests = self:readAllManifests()
    local state = QTree.entangle(manifests)
    local banner, oneness = self:onenessText(manifests)
    local text = banner .. "\n\n" .. ("Q: %s\ntotal node count (entangled devices): %d / %d seen\nthis instance: %s (%d files, %.1f MB)\n\n"):format(
        self.root, state.node_count or 0, state.total_devices or 0, self:instanceId(), stats.files, stats.bytes / 1048576)
        .. QTree.report(state)
    -- diverged and partial paths as a folder tree, one group folder each
    local function who(rel)
        local have, miss = 0, {}
        for _, id in ipairs(state.instances) do
            if state.detail[rel] and state.detail[rel][id] then have = have + 1 else miss[#miss + 1] = id end
        end
        if #miss > 0 then return string.format("%d/%d · missing on %s", have, #state.instances, table.concat(miss, ", ")) end
        return string.format("%d/%d", have, #state.instances)
    end
    local entries = {}
    for _, rel in ipairs(state.diverged) do
        entries[#entries + 1] = { path = "Diverged (different content)/" .. rel, info = who(rel) }
    end
    for _, rel in ipairs(state.partial) do
        entries[#entries + 1] = { path = "Partial (not on every device yet)/" .. rel, info = who(rel) }
    end
    self:showTree{
        title = _("Q entanglement"),
        subtitle = (oneness.one and (_("All one") .. " " .. QEmoji.emojiText(self:stateEmoji(manifest)) .. " · ") or "")
            .. string.format(_("%.1f %% entangled · %d diverged · %d partial"),
            100 * (state.ratio or 0), #state.diverged, #state.partial),
        details = text,
        entries = entries,
        keep_top = true,
        empty = _("Every path is the same on every device."),
    }
end

function Q:openInFileBrowser()
    util.makePath(self.root)
    local FileManager = require("apps/filemanager/filemanager")
    if self.ui.file_chooser then
        self.ui.file_chooser:changeToPath(self.root)
    elseif FileManager.instance then
        FileManager.instance:reinit(self.root)
    else
        self.ui:onClose()
        FileManager:showFiles(self.root)
    end
end

function Q:chooseRoot()
    UIManager:show(PathChooser:new{
        select_directory = true,
        select_file = false,
        path = self.root:match("^(.*)/[^/]*$") or "/",
        onConfirm = function(path)
            G_reader_settings:saveSetting("q_root", path)
            self.root = path
            self:schedule(1)
        end,
    })
end

function Q:editInstanceId()
    local dialog
    dialog = InputDialog:new{
        title = _("Instance name"),
        input = self:instanceId(),
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Default"), callback = function()
                G_reader_settings:delSetting("q_instance_id")
                UIManager:close(dialog)
            end },
            { text = _("Save"), is_enter_default = true, callback = function()
                local id = QTree.instanceId(dialog:getInputText(), ""):gsub("%-$", "")
                G_reader_settings:saveSetting("q_instance_id", id)
                UIManager:close(dialog)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Q:addToMainMenu(menu_items)
    menu_items.q_tree = {
        text = _("Q"),
        sorting_hint = "tools",
        sub_item_table = {
            { text = _("Sync now (Google Drive)"), callback = function() self:syncNow() end },
            { text = _("Check update status"), callback = function() self:checkUpdates() end },
            { text = _("Open Q"), callback = function() self:openInFileBrowser() end },
            { text = _("Entanglement status"), callback = function() self:showStatus() end },
            { text = _("Fractal levels (Q inside Q)"), callback = function() self:showFractal() end },
            { text = _("Integrate every level (.integral)"), callback = function() self:integrateFractal() end },
            { text = _("Offline cleanup plan (changes nothing)"), callback = function() self:evictPlan() end },
            { text = _("Integrate a level"), callback = function() self:writeIntegrand() end },
            { text = _("Overlaps between files (dedup report)"), callback = function() self:dedupReport() end },
            { text = _("Write level.q in every level"), callback = function() self:refreshLevelFiles() end },
            { text = _("Are all nodes one? (emoji)"), callback = function() self:showOneness() end },
            {
                text = _("Share & download ASAP (auto-sync)"),
                help_text = _("Uploads new local Q files and downloads remote updates asynchronously as soon as KOReader opens, resumes, or detects changes."),
                checked_func = function() return self:syncAsap() end,
                callback = function()
                    G_reader_settings:saveSetting("q_sync_asap", not self:syncAsap())
                    if self:syncAsap() then self:schedule(1) end
                end,
            },
            {
                text = _("Watch Q every 30 seconds"),
                help_text = _("While KOReader is on screen, Q watches for new files every 30 s (mtime-cached) and updates Q/.q/ledger.tsv + catch-up scripts."),
                checked_func = function() return self:publishing() end,
                callback = function()
                    G_reader_settings:saveSetting("q_publish", not self:publishing())
                    self:onKosQPublishChanged()
                end,
            },
            { text = _("Publish & generate update script"), callback = function()
                local _m, stats, delta = self:publish()
                local msg
                if not stats then
                    msg = _("Publish failed.")
                elseif delta then
                    msg = ("%d files published. Appended rev %04d (+%d ~%d)."):format(stats.files, delta.seq, delta.added, delta.updated)
                else
                    msg = ("%d files published (no new changes)."):format(stats.files)
                end
                UIManager:show(InfoMessage:new{ text = msg, timeout = 3 })
            end },
            {
                text_func = function() return _("Q folder: ") .. self.root end,
                keep_menu_open = true,
                callback = function() self:chooseRoot() end,
            },
            {
                text_func = function() return _("Instance: ") .. self:instanceId() end,
                keep_menu_open = true,
                callback = function() self:editInstanceId() end,
            },
        },
    }
end

return Q
