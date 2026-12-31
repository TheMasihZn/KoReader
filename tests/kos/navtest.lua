-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local N = dofile("frontend/apps/kos/navbar.lua")
assert(N.dots(2, 4) == "○ ● ○ ○" and N.dots(1, 1) == "●")
-- Back: a left-pointing outline triangle inside the box, tip on the left, hollow in the middle
local size = 30
local spans = N.backSpans(size)
local filled = {}
for _, s in ipairs(spans) do
  assert(s[1] >= 0 and s[1] < size and s[2] >= 0 and s[3] < size and s[2] <= s[3], "inside the box")
  for x = s[2], s[3] do filled[s[1] * size + x] = true end
end
local mid = math.floor(size / 2)
assert(filled[mid * size + 0] or filled[mid * size + 1], "tip at the left middle")
assert(not filled[mid * size + math.floor(size * 0.6)], "hollow inside")
assert(filled[mid * size + size - 1], "base on the right")
assert(not filled[0 * size + 0] and filled[0 * size + size - 1], "top row only near the base")
-- Home: house outline inside the box
local rects = N.homeRects(size)
local cells = {}
for _, r in ipairs(rects) do
  assert(r[1] >= 0 and r[2] >= 0 and r[1] + r[3] <= size and r[2] + r[4] <= size, "rect inside the box")
  for y = r[2], r[2] + r[4] - 1 do for x = r[1], r[1] + r[3] - 1 do cells[y * size + x] = true end end
end
assert(cells[0 * size + mid] or cells[0 * size + mid - 1], "roof peak at the top middle")
assert(cells[(size - 1) * size + mid], "floor at the bottom")
assert(not cells[mid * size + math.floor(size * 0.3)], "hollow inside")
-- left/right symmetric
local function mirror(y, x) return cells[y * size + (size - 1 - x)] end
local asym = 0
for y = 0, size - 1 do for x = 0, size - 1 do if (cells[y * size + x] or false) ~= (mirror(y, x) or false) then asym = asym + 1 end end end
assert(asym == 0, "symmetric: " .. asym)
-- ASCII preview
local out = {}
for y = 0, 11 do local row = {} for x = 0, 11 do row[#row+1] = "." end out[#out+1] = row end
for _, s in ipairs(N.backSpans(12)) do for x = s[2], s[3] do out[s[1]+1][x+1] = "#" end end
for i = 1, 12 do out[i] = table.concat(out[i]) end
print(table.concat(out, "\n"))
print("navbar ok")
