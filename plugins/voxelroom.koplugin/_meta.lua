-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Minecraft Voxel Room"),
    description = _([[Scan a 3D room at 1:1 physical voxel resolution with live textures, move & build inside the isometric voxel preview, and export runnable Minecraft .mcfunction & JSON schematics to Q.]]),
    app = {
        icon = "appbar.crop",
        order = 13,
    },
}
