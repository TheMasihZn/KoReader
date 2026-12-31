-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
kosLink frame protocol, the Lua side. The same bytes are produced and read by embedded/kosLink/kosLink.c
(ESP32, ATmega, anything with a C compiler). Frames are plain bytes, so any wire carries them: serial, TCP, Bluetooth.

    0x7E | ver | type | seq | len | payload (0..64) | crc hi | crc lo
    CRC is CRC-16/CCITT-FALSE (poly 0x1021, start 0xFFFF) over ver, type, seq, len and the payload.
    Inside a frame, bytes 0x7E and 0x7D are sent as 0x7D followed by the byte XOR 0x20.

Types: 1 hello (text name)  2 data (channel, int32 little endian, thousandths)  3 command (text)
       4 ack (seq of the frame acknowledged)  5 error (text)  6 channels (list of channel numbers)

    Link.encode(type, seq, payload) -> bytes (string)
    local p = Link.parser(); p:feed(bytes) -> list of { type, seq, payload } (bad frames are counted in p.errors)
    Link.dataPayload(channel, milli) / Link.readData(payload) -> channel, milli
]]

local Link = {}
Link.SOF, Link.ESC, Link.VER = 0x7E, 0x7D, 1
Link.HELLO, Link.DATA, Link.COMMAND, Link.ACK, Link.ERROR, Link.CHANNELS = 1, 2, 3, 4, 5, 6
Link.MAX = 64

-- Bit operations in plain arithmetic: KOReader runs LuaJIT, which has Lua 5.1 syntax (no ~ & | << >>),
-- and the tests run on Lua 5.3, which has no `bit` library. These work on both, for 0 <= a, b < 2^16.
local function bxor(a, b)
    local r, p = 0, 1
    while a > 0 or b > 0 do
        if (a % 2) ~= (b % 2) then r = r + p end
        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
    end
    return r
end
Link.bxor = bxor
local unpack = table.unpack or unpack -- luacheck: ignore

function Link.crc16(bytes)
    local crc = 0xFFFF
    for i = 1, #bytes do
        crc = bxor(crc, bytes:byte(i) * 256)
        for _ = 1, 8 do
            if math.floor(crc / 0x8000) % 2 == 1 then crc = bxor((crc * 2) % 0x10000, 0x1021) else crc = (crc * 2) % 0x10000 end
        end
    end
    return crc
end

local function stuff(s)
    return (s:gsub("[\x7E\x7D]", function(c) return "\x7D" .. string.char(bxor(c:byte(), 0x20)) end))
end

function Link.encode(ftype, seq, payload)
    payload = payload or ""
    assert(#payload <= Link.MAX, "payload too long")
    local body = string.char(Link.VER, ftype, seq % 256, #payload) .. payload
    local crc = Link.crc16(body)
    return "\x7E" .. stuff(body .. string.char(math.floor(crc / 256), crc % 256))
end

function Link.dataPayload(channel, milli)
    -- little-endian signed 32-bit, as string.pack("<i4") but without Lua 5.3
    local v = math.floor(milli) % 0x100000000
    return string.char(channel % 256, v % 256, math.floor(v / 0x100) % 256, math.floor(v / 0x10000) % 256, math.floor(v / 0x1000000) % 256)
end

function Link.readData(payload)
    if #payload ~= 5 then return nil end
    local b1, b2, b3, b4 = payload:byte(2, 5)
    local v = b1 + b2 * 0x100 + b3 * 0x10000 + b4 * 0x1000000
    if v >= 0x80000000 then v = v - 0x100000000 end
    return payload:byte(1), v
end

function Link.parser()
    local p = { buf = {}, escaped = false, inFrame = false, errors = 0 }
    function p:feed(bytes)
        local out = {}
        for i = 1, #bytes do
            local b = bytes:byte(i)
            if b == Link.SOF then
                if self.inFrame and #self.buf > 0 then self.errors = self.errors + 1 end
                self.buf, self.escaped, self.inFrame = {}, false, true
                goto continue
            end
            if not self.inFrame then goto continue end
            if b == Link.ESC then self.escaped = true; goto continue end
            if self.escaped then b = bxor(b, 0x20); self.escaped = false end
            self.buf[#self.buf + 1] = b
            -- complete when: ver,type,seq,len + len payload + 2 crc
            if #self.buf >= 4 then
                local len = self.buf[4]
                if len > Link.MAX then self.errors = self.errors + 1; self.inFrame = false
                elseif #self.buf == 4 + len + 2 then
                    local raw = string.char(unpack(self.buf, 1, 4 + len))
                    local crc = self.buf[5 + len] * 256 + self.buf[6 + len]
                    if crc == Link.crc16(raw) and self.buf[1] == Link.VER then
                        out[#out + 1] = { type = self.buf[2], seq = self.buf[3], payload = raw:sub(5) }
                    else self.errors = self.errors + 1 end
                    self.inFrame = false
                end
            end
            ::continue::
        end
        return out
    end
    return p
end

return Link
