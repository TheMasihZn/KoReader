-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A connection wakes UniOS when something arrives on it; until then nobody asks. (masih, 2027-01-01: no computation unless something changed.)

    WakeFd.add(socket)       from now on UIManager's wait ends when this socket can be read; true when the system can do it
    WakeFd.remove(socket)    before it is closed

Android's thread waits with its looper for touches and orders; a socket is one more thing it waits for.
]]
local WakeFd = { IDENT = 77 } -- a number of our own: 1 to 3 belong to the app's glue
local watched, looper = {}, nil

local function start()
    if looper ~= nil then return looper end
    looper = false
    local Device = require("device")
    if not Device:isAndroid() then return false end
    local ffi = require("ffi")
    local android = require("android")
    pcall(ffi.cdef, "ALooper* ALooper_forThread(void);")
    pcall(ffi.cdef, "int ALooper_addFd(ALooper* looper, int fd, int ident, int events, ALooper_callbackFunc callback, void* data);")
    pcall(ffi.cdef, "int ALooper_removeFd(ALooper* looper, int fd);")
    local ok, mine = pcall(function() return android.lib.ALooper_forThread() end)
    if not ok or mine == nil then return false end
    looper = { lib = android.lib, mine = mine }
    -- something came that is neither touch nor order: the wait is over, as if its time were up, and UIManager looks at the sockets
    local input = Device.input.input
    local wait, C = input.waitForEvent, ffi.C
    input.waitForEvent = function(...)
        local got, what, timer = wait(...)
        if got == false and what == C.EINTR and next(watched) then return false, C.ETIME end
        return got, what, timer
    end
    return looper
end

function WakeFd.add(socket)
    local l = start()
    local fd = l and socket:getfd()
    if not l or not fd or fd < 0 then return false end
    if l.lib.ALooper_addFd(l.mine, fd, WakeFd.IDENT, 1, nil, nil) ~= 1 then return false end
    watched[socket] = fd
    return true
end

function WakeFd.remove(socket)
    local fd = watched[socket]
    if not fd then return end
    watched[socket] = nil
    looper.lib.ALooper_removeFd(looper.mine, fd)
end

return WakeFd
