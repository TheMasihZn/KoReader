--[[--
Minecraft 1:1 Voxel Room Bridge App (`plugins/voxelroom.koplugin`).

Scans/models a physical 3D room into 1:1 metric Minecraft textured voxels (`1.0m`, `0.5m`, `0.25m`),
renders a crisp live isometric SVG preview right inside KOReader OS, maps OS touch/button inputs
into voxel movement & block edits, and exports `.mcfunction` + `.json` + `.svg` into `Q/minecraft/`.
]]

local AppWindow = require("apps/kos/appwindow")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = require("ui/widget/infomessage")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local VoxelRoom = require("apps/kos/voxelroom")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local T = require("ffi/util").template

local Plugin = WidgetContainer:extend{
    name = "voxelroom",
    is_doc_only = false,
}

local RESOLUTIONS = { 0.50, 0.25, 1.00 }

local State = {
    res_idx = 1,
    grid = nil,
    svg_path = nil,
    win = nil,
}

local function qRoot()
    local saved = G_reader_settings and G_reader_settings:readSetting("q_root")
    if type(saved) == "string" and saved ~= "" then return saved end
    if lfs.attributes("/sdcard/Q", "mode") == "directory" then return "/sdcard/Q" end
    if lfs.attributes("D:/Q", "mode") == "directory" then return "D:/Q" end
    return "/sdcard/Q"
end

local function ensureDir(path)
    if lfs.attributes(path, "mode") == "directory" then return true end
    local cur = path:match("^([A-Za-z]:)") or ""
    local rest = (cur ~= "") and path:sub(#cur + 1) or path
    for part in rest:gmatch("[^/\\]+") do
        cur = cur .. "/" .. part
        if lfs.attributes(cur, "mode") ~= "directory" then lfs.mkdir(cur) end
    end
    return lfs.attributes(path, "mode") == "directory"
end

local function syncPreviewAndMinecraftFiles(svg_w, svg_h)
    if not State.grid then
        State.grid = VoxelRoom.scanRoom({ res_m = RESOLUTIONS[State.res_idx] })
    end
    local mc_dir = qRoot() .. "/minecraft"
    ensureDir(mc_dir)
    local svg = VoxelRoom.toIsometricSvg(State.grid, svg_w or 480, svg_h or 300)
    local svg_file = mc_dir .. "/room_preview.svg"
    local f1 = io.open(svg_file, "wb")
    if f1 then f1:write(svg); f1:close(); State.svg_path = svg_file end

    local mcf = io.open(mc_dir .. "/room_scan.mcfunction", "wb")
    if mcf then mcf:write(VoxelRoom.exportMcFunction(State.grid)); mcf:close() end

    local jf = io.open(mc_dir .. "/room_voxels.json", "wb")
    if jf then jf:write(VoxelRoom.exportJson(State.grid)); jf:close() end

    return mc_dir
end

function Plugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_voxel_room", {
        category = "none",
        event = "ShowVoxelRoom",
        title = _("Minecraft Voxel Room"),
        general = true,
    })
end

function Plugin:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function Plugin:addToMainMenu(menu_items)
    menu_items.kos_voxel_room = {
        text = _("Minecraft 3D Voxel Room (1:1 Scan)"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

function Plugin:onShowVoxelRoom()
    self:launchApp()
    return true
end

function Plugin:launchApp()
    if not State.grid then
        State.grid = VoxelRoom.scanRoom({ res_m = RESOLUTIONS[State.res_idx] })
    end
    if State.win then
        pcall(UIManager.close, UIManager, State.win)
        State.win = nil
    end

    State.win = AppWindow:open{
        title = _("Minecraft 1:1 Voxel Room"),
        subtitle = _("3D Room Texture → Voxel Engine Bridge"),
        on_close = function() State.win = nil end,
        build = function(_w_self, width, height)
            local pad = Size.padding.default
            local inner_w = math.max(180, width - 2 * pad)
            local voxels = VoxelRoom.sortedVoxels(State.grid)
            local av = State.grid.avatar

            local info = TextBoxWidget:new{
                text = string.format(
                    "1:1 Scale: %.2f m/voxel · Grid: %dx%dx%d (%d blocks) · Avatar: (%d, %d, %d)",
                    State.grid.res_m,
                    State.grid.dims.nx, State.grid.dims.ny, State.grid.dims.nz,
                    #voxels,
                    av.ix, av.iy, av.iz
                ),
                face = Font:getFace("xx_smallinfofont"),
                width = inner_w,
            }

            local function act(spec)
                VoxelRoom.applyInputAction(State.grid, spec)
                syncPreviewAndMinecraftFiles(inner_w, 260)
                if State.win then State.win:refresh() end
            end

            local controls = ButtonTable:new{
                width = inner_w,
                shrink_unneeded_width = false,
                buttons = {
                    {
                        { text = _("← X-"), callback = function() act({ kind = "move", dx = -1 }) end },
                        { text = _("→ X+"), callback = function() act({ kind = "move", dx = 1 }) end },
                        { text = _("↑ Z-"), callback = function() act({ kind = "move", dz = -1 }) end },
                        { text = _("↓ Z+"), callback = function() act({ kind = "move", dz = 1 }) end },
                        { text = _("▲ Y+"), callback = function() act({ kind = "move", dy = 1 }) end },
                        { text = _("▼ Y-"), callback = function() act({ kind = "move", dy = -1 }) end },
                    },
                    {
                        { text = _("＋ Block"), callback = function() act({ kind = "place", r = 240, g = 175, b = 21 }) end },
                        { text = _("－ Carve"), callback = function() act({ kind = "carve" }) end },
                        {
                            text = string.format("Res %.2fm", State.grid.res_m),
                            callback = function()
                                State.res_idx = (State.res_idx % #RESOLUTIONS) + 1
                                State.grid = VoxelRoom.scanRoom({ res_m = RESOLUTIONS[State.res_idx] })
                                syncPreviewAndMinecraftFiles(inner_w, 260)
                                if State.win then State.win:refresh() end
                            end,
                        },
                        {
                            text = _("Export MC"),
                            callback = function()
                                local dir = syncPreviewAndMinecraftFiles(inner_w, 260)
                                UIManager:show(InfoMessage:new{
                                    text = T(_("Exported 1:1 Minecraft room files:\n%1/room_scan.mcfunction\n%1/room_voxels.json"), dir),
                                    timeout = 3,
                                })
                            end,
                        },
                    },
                },
            }

            local svg_h = math.max(140, height - info:getSize().h - controls:getSize().h - pad * 4)
            syncPreviewAndMinecraftFiles(inner_w, svg_h)

            local preview_widget
            if State.svg_path and lfs.attributes(State.svg_path, "mode") == "file" then
                preview_widget = ImageWidget:new{
                    file_do_cache = false, -- redrawn each time; on a wide screen it is bigger than the whole picture cache
                    file = State.svg_path,
                    width = inner_w,
                    height = svg_h,
                    scale_factor = 0,
                }
            else
                preview_widget = TextBoxWidget:new{
                    text = _("Isometric Voxel Room Ready"),
                    face = Font:getFace("smallinfofont"),
                    width = inner_w,
                }
            end

            return VerticalGroup:new{
                align = "center",
                VerticalSpan:new{ width = math.floor(pad * 0.5) },
                info,
                VerticalSpan:new{ width = math.floor(pad * 0.5) },
                CenterContainer:new{
                    dimen = Geom:new{ w = inner_w, h = svg_h },
                    preview_widget,
                },
                VerticalSpan:new{ width = math.floor(pad * 0.5) },
                controls,
            }
        end,
    }
end

return Plugin
