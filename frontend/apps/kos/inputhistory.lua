-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What was typed into the Home input line, newest last, so "when" can look back ("what was I about to say?").

    InputHistory.add(list, "open gemma", t)   -- keeps the last InputHistory.MAX lines
    InputHistory.recent(list, 20)            -- newest first
    InputHistory.isWhen("when")  -> true, ""   ;  InputHistory.isWhen("when gemma") -> true, "gemma"

Stored by the Home app in the setting kos_input_history as { { t =, text = }, ... }.
]]

local InputHistory = { MAX = 200 }

function InputHistory.add(list, text, t)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return list end
    list[#list + 1] = { t = t or os.time(), text = text }
    while #list > InputHistory.MAX do table.remove(list, 1) end
    return list
end

function InputHistory.recent(list, n, filter)
    local out = {}
    filter = filter and filter ~= "" and filter:lower() or nil
    for i = #list, 1, -1 do
        local e = list[i]
        if not filter or e.text:lower():find(filter, 1, true) then out[#out + 1] = e end
        if #out >= (n or 20) then break end
    end
    return out
end

InputHistory.WHEN_WORDS = { "when", "کی" }

function InputHistory.isWhen(text)
    local s = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local low = s:lower()
    for _, w in ipairs(InputHistory.WHEN_WORDS) do
        if low == w then return true, "" end
        if low:sub(1, #w + 1) == w .. " " then return true, (s:sub(#w + 2):gsub("^%s+", "")) end
    end
    return false
end

return InputHistory
