-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local P = dofile("frontend/apps/kos/qpixels.lua")
assert(P.crc32("123456789") == 0xCBF43926, ("crc %x"):format(P.crc32("123456789")))
local data = {}
for i = 1, 70000 do data[i] = string.char((i * 7 + math.floor(i / 3)) % 256) end
data = table.concat(data)
local png = P.encode(data, 64)
assert(P.decode(png) == data)
assert(P.decode(P.encode("")) == "")
assert(P.decode(P.encode("سلام @ ∫")) == "سلام @ ∫")
assert(not P.decode("hello"))
local bad = png:sub(1, 40) .. "X" .. png:sub(42); assert(not P.decode(bad))
print("q pixels ok", #png)

