-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every combination of the switches in one process, one after the other, so that a slow moment of the computer hits all alike.
-- K the kernel copies equal blocks; D only the windows that changed are painted, not all of them; P only the changed part goes to the screen
return function(o)
  local U, Screen, cpu, out, Event = o.U, o.Screen, o.cpu, o.out, o.Event
  local ffi = require("ffi")
  local old = ffi.load(os.getenv("OLD_QCORE"))
  local Sky = require("apps/kos/ui/sky")
  local on = { K = true, D = true, P = true }
  local kernel for i = 1, 60 do local n, v = debug.getupvalue(Sky.shade, i) if n == "kernel" then kernel = v end end
  local fast = kernel.present
  local function at(bb, x, y) return ffi.cast("uint8_t *", bb.data) + tonumber(bb.stride) * y + 4 * x end
  kernel.present = function(a, page, under, x, y, w, h, mode)
    if not on.P then x, y, w, h = 0, 0, page.w, page.h end
    if on.K then return fast(a, page, under, x, y, w, h, mode) end
    if w > 0 and h > 0 then old.qcore_present(at(a, x, y), a.stride, at(page, x, y), page.stride, at(under, x, y), under.stride, w, h, mode) end end
  local paint = U._repaint
  U._repaint = function(self) if on.D then return paint(self) end
    local s = {} for i, w in ipairs(self._window_stack) do s[i] = w.widget.covers_fullscreen w.widget.covers_fullscreen = false
      if next(self._dirty) then self._dirty[self._window_stack[1].widget] = true end end
    paint(self) for i, w in ipairs(self._window_stack) do w.widget.covers_fullscreen = s[i] end end
  return function(name, rounds, f)
    local t, k = {}, 0
    for r = 0, rounds do for c = 0, 7 do
      on.K, on.D, on.P = c % 2 == 0, math.floor(c / 2) % 2 == 0, c < 4
      k = k + 1 local a = cpu() f(k) local b = cpu() - a
      if r > 0 then t[c] = t[c] or {} table.insert(t[c], b) end end end
    on.K, on.D, on.P = true, true, true
    for c = 0, 7 do table.sort(t[c]) out("pair", name, (c % 2 == 0 and "K" or "_") .. (math.floor(c / 2) % 2 == 0 and "D" or "_") .. (c < 4 and "P" or "_"), ("%.3f"):format(t[c][math.ceil(#t[c] / 2)])) end
  end
end
