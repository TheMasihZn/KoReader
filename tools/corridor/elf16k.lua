-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- 16 KB page check for Android native libraries (same rule as .ci/android_16k_check.sh).
-- usage: lua tools/corridor/elf16k.lua lib/arm64-v8a/*.so   (after: unzip app.apk "lib/*")
-- Prints each library's smallest LOAD segment alignment; exits 1 if any is not 16 KB aligned.
local bad = 0
for _, path in ipairs(arg) do
  local f = assert(io.open(path, "rb")); local d = f:read("a"); f:close()
  local name = path:match("[^/\\]+$")
  if d:sub(1, 4) ~= "\127ELF" or d:byte(5) ~= 2 then
    print(name, "not ELF64, skipped")
  else
    local phoff = string.unpack("<I8", d, 0x20 + 1)
    local phentsize, phnum = string.unpack("<I2I2", d, 0x36 + 1)
    local ok, min = true, math.huge
    for i = 0, phnum - 1 do
      local ptype, _, off, vaddr, _, _, _, align =
        string.unpack("<I4I4I8I8I8I8I8I8", d, phoff + i * phentsize + 1)
      if ptype == 1 then -- PT_LOAD
        min = math.min(min, align)
        if align < 16384 or off % 16384 ~= vaddr % 16384 then ok = false end
      end
    end
    print(string.format("%-32s LOAD align %6d  %s", name, min, ok and "OK" or "NOT 16 KB"))
    if not ok then bad = bad + 1 end
  end
end
os.exit(bad == 0 and 0 or 1)
