-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
InfoCore: Biological Core Information Factorizer for D:\Q & UniOS.

Models Masih's information-theoretic factorization [MASIH HYPOTHESIS / LOSSLESS CODING]:
  Given a raw character/string corpus R:
    1. Pass 1 tokenizes R into an exact partition of words and separators/punctuation,
       counting every unique word/motif and producing:
         - `.embedded` ("partial inverse of integral of information"):
             the unique vocabulary + occurrence counts + normalized frequency/rank
             embedding coordinates + hierarchical merge rules (DNA / protein lexicon).
         - `.partial` ("partial of information"):
             the compact sequence stream of indices referencing `.embedded`.
    2. Multi-pass biological convergence (`InfoCore.converge(raw, max_passes)`):
       Repeatedly folds recurring adjacent symbol pairs (digram motifs, analogous to
       codons -> peptides -> motifs) into `.embedded` until pass k+1 yields zero net
       compression gain (`delta_cost == 0`, fixed-point equilibrium).
    3. Lossless Algebraic Identity [PROVEN BY BYTE-EXACT RECONSTRUCTION]:
         InfoCore.reconstruct(embedded, partial) == raw   (100% byte-for-byte identical)
       representing Raw = Embedded (x) Partial.

Pure Lua 5.1-5.4 / LuaJIT, zero external dependencies.
]]

local InfoCore = {}

InfoCore.MAGIC_EMBEDDED = "KOS-EMBEDDED/1"
InfoCore.MAGIC_PARTIAL  = "KOS-PARTIAL/1"

---------------------------------------------------------------- hex / binary-safe escaping

local function escapeToken(s)
    return (tostring(s):gsub("([\\\r\n\t])", function(c)
        if c == "\\" then return "\\\\"
        elseif c == "\n" then return "\\n"
        elseif c == "\r" then return "\\r"
        elseif c == "\t" then return "\\t"
        end
        return c
    end):gsub("([%z\1-\8\11\12\14-\31\127])", function(c)
        return string.format("\\x%02x", c:byte())
    end))
end

local function unescapeToken(s)
    local out = {}
    local i, n = 1, #s
    while i <= n do
        local ch = s:sub(i, i)
        if ch == "\\" and i < n then
            local nxt = s:sub(i + 1, i + 1)
            if nxt == "\\" then out[#out + 1] = "\\"; i = i + 2
            elseif nxt == "n" then out[#out + 1] = "\n"; i = i + 2
            elseif nxt == "r" then out[#out + 1] = "\r"; i = i + 2
            elseif nxt == "t" then out[#out + 1] = "\t"; i = i + 2
            elseif nxt == "x" and i + 3 <= n then
                local hex = s:sub(i + 2, i + 3)
                local b = tonumber(hex, 16)
                if b then
                    out[#out + 1] = string.char(b)
                    i = i + 4
                else
                    out[#out + 1] = ch
                    i = i + 1
                end
            else
                out[#out + 1] = nxt
                i = i + 2
            end
        else
            out[#out + 1] = ch
            i = i + 1
        end
    end
    return table.concat(out)
end

--- FNV-1a 32-bit checksum formatted as 8 lowercase hex digits (Lua 5.1-5.4 portable).
function InfoCore.fnv1aHex(s)
    s = tostring(s or "")
    local h = 2166136261
    for i = 1, #s do
        local b = s:byte(i)
        -- Portable 32-bit XOR
        local x, a, c, p = 0, h, b, 1
        while a > 0 or c > 0 do
            local ra, rc = a % 2, c % 2
            if ra ~= rc then x = x + p end
            a = (a - ra) / 2
            c = (c - rc) / 2
            p = p * 2
        end
        -- Multiply by 16777619 mod 2^32 using 16-bit split so IEEE-754 double never loses precision
        local lo = x % 65536
        local hi = (x - lo) / 65536
        local m_lo = lo * 16777619
        local m_hi = (hi * 16777619) % 65536
        h = (m_lo + m_hi * 65536) % 4294967296
    end
    return string.format("%08x", h)
end

---------------------------------------------------------------- lossless tokenization

--- Splits raw string into an exact lossless sequence of word tokens (UTF-8 letters/digits/_)
-- and non-word separator runs. Concatenating all tokens reproduces `raw` byte-for-byte.
function InfoCore.tokenizeLossless(raw)
    raw = tostring(raw or "")
    if raw == "" then return {} end
    local tokens = {}
    local n = #raw
    local i = 1
    local function isWordByte(b)
        return (b >= 48 and b <= 57)   -- 0-9
            or (b >= 65 and b <= 90)   -- A-Z
            or (b >= 97 and b <= 122)  -- a-z
            or b == 95                 -- _
            or b >= 128                -- UTF-8 multi-byte codepoints (Persian, math, symbols)
    end
    while i <= n do
        local w = isWordByte(raw:byte(i))
        local j = i + 1
        while j <= n and isWordByte(raw:byte(j)) == w do
            j = j + 1
        end
        tokens[#tokens + 1] = {
            text = raw:sub(i, j - 1),
            is_word = w,
        }
        i = j
    end
    return tokens
end

--- Single-pass factorization: builds initial vocabulary (.embedded) and index sequence (.partial).
function InfoCore.factorizePass(raw)
    raw = tostring(raw or "")
    local toks = InfoCore.tokenizeLossless(raw)
    local counts = {}
    local is_word_map = {}
    for _i, tk in ipairs(toks) do
        counts[tk.text] = (counts[tk.text] or 0) + 1
        if tk.is_word then is_word_map[tk.text] = true end
    end

    -- Deterministic rank ordering: highest count first, then shorter byte length, then lexicographic
    local vocab = {}
    local unique_words = 0
    for text, cnt in pairs(counts) do
        if is_word_map[text] then unique_words = unique_words + 1 end
        vocab[#vocab + 1] = {
            text = text,
            count = cnt,
            is_word = is_word_map[text] and true or false,
        }
    end
    table.sort(vocab, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        if #a.text ~= #b.text then return #a.text < #b.text end
        return a.text < b.text
    end)

    local id_of = {}
    local total = math.max(1, #toks)
    local shannon_bits = 0
    for idx, entry in ipairs(vocab) do
        entry.id = idx
        entry.freq = entry.count / total
        entry.self_info_bits = -math.log(entry.freq) / math.log(2)
        shannon_bits = shannon_bits + entry.count * entry.self_info_bits
        id_of[entry.text] = idx
    end

    local stream = {}
    for i, tk in ipairs(toks) do
        stream[i] = id_of[tk.text]
    end

    return {
        raw_bytes = #raw,
        raw_fnv1a = InfoCore.fnv1aHex(raw),
        total_tokens = #toks,
        unique_tokens = #vocab,
        unique_words = unique_words,
        shannon_bits = shannon_bits,
        vocab = vocab,
        merges = {},
        stream = stream,
    }
end

---------------------------------------------------------------- multi-pass biological fixed-point convergence

local function estimateRepresentationCost(vocab_count, merge_count, stream_len)
    -- Information cost in integer cells: each merge rule costs 3 symbols (new_id -> left, right);
    -- each stream token costs 1 symbol. A merge of frequency F saves F stream symbols and adds 3 rule symbols.
    return vocab_count * 2 + merge_count * 3 + stream_len
end

--- Iteratively folds the highest-gain recurring symbol pairs into hierarchical motifs
-- until no pair reduces total description length (`delta == 0`, fixed-point convergence).
function InfoCore.converge(raw, opts)
    opts = opts or {}
    local max_passes = opts.max_passes or 64
    local min_pair_count = math.max(4, opts.min_pair_count or 4)

    local state = InfoCore.factorizePass(raw)
    local stream = state.stream
    local next_id = #state.vocab + 1
    local merges = {}
    local pass_history = {}

    local prev_cost = estimateRepresentationCost(#state.vocab, 0, #stream)
    pass_history[#pass_history + 1] = {
        pass = 0,
        stream_len = #stream,
        motifs = 0,
        cost = prev_cost,
        delta = 0,
    }

    local converged = (#stream < 2)
    for pass = 1, max_passes do
        if #stream < 2 then
            converged = true
            break
        end
        -- Count non-overlapping adjacent pairs greedily
        local pair_counts = {}
        local best_key, best_a, best_b, best_cnt = nil, nil, nil, 0
        local i = 1
        while i < #stream do
            local a, b = stream[i], stream[i + 1]
            local key = a .. ":" .. b
            local c = (pair_counts[key] or 0) + 1
            pair_counts[key] = c
            if c > best_cnt or (c == best_cnt and best_key and key < best_key) then
                best_cnt, best_key, best_a, best_b = c, key, a, b
            end
            if a == b and i + 2 <= #stream and stream[i + 2] == a then
                i = i + 2 -- avoid double-counting overlapping aaa runs
            else
                i = i + 1
            end
        end

        -- Net description-length reduction requires saving strictly more than the 3-cell motif header
        if not best_a or best_cnt < min_pair_count then
            converged = true
            pass_history[#pass_history + 1] = {
                pass = pass,
                stream_len = #stream,
                motifs = #merges,
                cost = prev_cost,
                delta = 0,
            }
            break
        end

        -- Apply motif fold across stream
        local folded = {}
        local replacements = 0
        local k = 1
        local n = #stream
        while k <= n do
            if k < n and stream[k] == best_a and stream[k + 1] == best_b then
                folded[#folded + 1] = next_id
                replacements = replacements + 1
                k = k + 2
            else
                folded[#folded + 1] = stream[k]
                k = k + 1
            end
        end

        local new_cost = estimateRepresentationCost(#state.vocab, #merges + 1, #folded)
        local delta = new_cost - prev_cost
        if replacements < min_pair_count or delta >= 0 then
            converged = true
            pass_history[#pass_history + 1] = {
                pass = pass,
                stream_len = #stream,
                motifs = #merges,
                cost = prev_cost,
                delta = 0,
            }
            break
        end

        merges[#merges + 1] = {
            id = next_id,
            left = best_a,
            right = best_b,
            count = replacements,
        }
        next_id = next_id + 1
        stream = folded
        prev_cost = new_cost
        pass_history[#pass_history + 1] = {
            pass = pass,
            stream_len = #stream,
            motifs = #merges,
            cost = new_cost,
            delta = delta,
        }
    end

    local embedded = {
        magic = InfoCore.MAGIC_EMBEDDED,
        raw_bytes = state.raw_bytes,
        raw_fnv1a = state.raw_fnv1a,
        unique_words = state.unique_words,
        unique_tokens = state.unique_tokens,
        total_initial_tokens = state.total_tokens,
        shannon_bits = state.shannon_bits,
        converged = converged,
        passes = #pass_history - 1,
        vocab = state.vocab,
        merges = merges,
        history = pass_history,
    }
    local partial = {
        magic = InfoCore.MAGIC_PARTIAL,
        raw_bytes = state.raw_bytes,
        raw_fnv1a = state.raw_fnv1a,
        stream = stream,
    }
    return embedded, partial
end

---------------------------------------------------------------- lossless algebraic reconstruction: Raw = Embedded (x) Partial

--- Expands `embedded` + `partial` back into the exact original byte string.
-- Verifies byte count and FNV-1a integrity hash.
function InfoCore.reconstruct(embedded, partial)
    if type(embedded) == "string" then
        local err
        embedded, err = InfoCore.decodeEmbedded(embedded)
        if not embedded then return nil, err end
    end
    if type(partial) == "string" then
        local err
        partial, err = InfoCore.decodePartial(partial)
        if not partial then return nil, err end
    end
    if type(embedded) ~= "table" or type(partial) ~= "table" then
        return nil, "invalid embedded or partial object"
    end

    local expand = {}
    for _i, v in ipairs(embedded.vocab or {}) do
        expand[v.id] = v.text
    end
    for _i, m in ipairs(embedded.merges or {}) do
        local l = expand[m.left]
        local r = expand[m.right]
        if l == nil or r == nil then
            return nil, "broken motif dependency id=" .. tostring(m.id)
        end
        expand[m.id] = l .. r
    end

    local chunks = {}
    for i, sym in ipairs(partial.stream or {}) do
        local s = expand[sym]
        if s == nil then
            return nil, "unknown symbol id=" .. tostring(sym) .. " at position " .. tostring(i)
        end
        chunks[i] = s
    end
    local raw = table.concat(chunks)
    if embedded.raw_bytes and #raw ~= embedded.raw_bytes then
        return nil, string.format("byte length mismatch (%d != %d)", #raw, embedded.raw_bytes)
    end
    if embedded.raw_fnv1a and InfoCore.fnv1aHex(raw) ~= embedded.raw_fnv1a then
        return nil, "FNV-1a hash mismatch on reconstruction"
    end
    return raw
end

---------------------------------------------------------------- deterministic on-disk `.embedded` & `.partial` serialization

--- Serializes `embedded` to a human-inspectable, line-oriented `.embedded` file string.
function InfoCore.encodeEmbedded(embedded)
    local lines = {
        InfoCore.MAGIC_EMBEDDED,
        string.format("meta\traw_bytes=%d\traw_fnv1a=%s\tunique_words=%d\tunique_tokens=%d\tinitial_tokens=%d\tpasses=%d\tconverged=%s\tshannon_bits=%.2f",
            embedded.raw_bytes or 0,
            embedded.raw_fnv1a or "00000000",
            embedded.unique_words or 0,
            embedded.unique_tokens or 0,
            embedded.total_initial_tokens or 0,
            embedded.passes or 0,
            embedded.converged and "true" or "false",
            embedded.shannon_bits or 0
        ),
    }
    for _i, v in ipairs(embedded.vocab or {}) do
        lines[#lines + 1] = string.format(
            "V\t%d\t%d\t%d\t%.6f\t%s",
            v.id, v.count or 0, v.is_word and 1 or 0, v.self_info_bits or 0, escapeToken(v.text)
        )
    end
    for _i, m in ipairs(embedded.merges or {}) do
        lines[#lines + 1] = string.format("M\t%d\t%d\t%d\t%d", m.id, m.left, m.right, m.count or 0)
    end
    return table.concat(lines, "\n") .. "\n"
end

--- Parses an `.embedded` file string back into an `embedded` table.
function InfoCore.decodeEmbedded(text)
    if type(text) ~= "string" then return nil, "not a string" end
    local first = text:match("^([^\r\n]+)")
    if first ~= InfoCore.MAGIC_EMBEDDED then
        return nil, "bad embedded magic"
    end
    local emb = {
        magic = InfoCore.MAGIC_EMBEDDED,
        vocab = {},
        merges = {},
    }
    for line in (text .. "\n"):gmatch("(.-)\r?\n") do
        if line:sub(1, 5) == "meta\t" then
            emb.raw_bytes = tonumber(line:match("raw_bytes=(%d+)"))
            emb.raw_fnv1a = line:match("raw_fnv1a=(%x+)")
            emb.unique_words = tonumber(line:match("unique_words=(%d+)")) or 0
            emb.unique_tokens = tonumber(line:match("unique_tokens=(%d+)")) or 0
            emb.total_initial_tokens = tonumber(line:match("initial_tokens=(%d+)")) or 0
            emb.passes = tonumber(line:match("passes=(%d+)")) or 0
            emb.converged = (line:match("converged=(%a+)") == "true")
            emb.shannon_bits = tonumber(line:match("shannon_bits=([%d%.]+)")) or 0
        elseif line:sub(1, 2) == "V\t" then
            local id_s, cnt_s, word_s, bits_s, raw_tok = line:match("^V\t(%d+)\t(%d+)\t(%d+)\t([%d%.%-]+)\t(.*)$")
            if id_s then
                emb.vocab[#emb.vocab + 1] = {
                    id = tonumber(id_s),
                    count = tonumber(cnt_s),
                    is_word = (word_s == "1"),
                    self_info_bits = tonumber(bits_s) or 0,
                    text = unescapeToken(raw_tok),
                }
            end
        elseif line:sub(1, 2) == "M\t" then
            local id_s, l_s, r_s, cnt_s = line:match("^M\t(%d+)\t(%d+)\t(%d+)\t(%d+)$")
            if id_s then
                emb.merges[#emb.merges + 1] = {
                    id = tonumber(id_s),
                    left = tonumber(l_s),
                    right = tonumber(r_s),
                    count = tonumber(cnt_s),
                }
            end
        end
    end
    return emb
end

--- Serializes `partial` to a compact base-36 symbol stream `.partial` string.
function InfoCore.encodePartial(partial)
    local ALPHA = "0123456789abcdefghijklmnopqrstuvwxyz"
    local function toB36(n)
        n = math.floor(tonumber(n) or 0)
        if n <= 0 then return "0" end
        local digits = {}
        while n > 0 do
            local r = n % 36
            digits[#digits + 1] = ALPHA:sub(r + 1, r + 1)
            n = (n - r) / 36
        end
        local rev = {}
        for i = #digits, 1, -1 do rev[#rev + 1] = digits[i] end
        return table.concat(rev)
    end

    local header = {
        InfoCore.MAGIC_PARTIAL,
        string.format("meta\traw_bytes=%d\traw_fnv1a=%s\tsymbols=%d",
            partial.raw_bytes or 0,
            partial.raw_fnv1a or "00000000",
            #(partial.stream or {})
        ),
    }
    local row = {}
    local rows = {}
    for i, sym in ipairs(partial.stream or {}) do
        row[#row + 1] = toB36(sym)
        if #row >= 32 then
            rows[#rows + 1] = "S\t" .. table.concat(row, " ")
            row = {}
        end
    end
    if #row > 0 then
        rows[#rows + 1] = "S\t" .. table.concat(row, " ")
    end
    return table.concat(header, "\n") .. "\n" .. table.concat(rows, "\n") .. "\n"
end

--- Decodes a `.partial` file string back into a `partial` table.
function InfoCore.decodePartial(text)
    if type(text) ~= "string" then return nil, "not a string" end
    local first = text:match("^([^\r\n]+)")
    if first ~= InfoCore.MAGIC_PARTIAL then
        return nil, "bad partial magic"
    end
    local part = {
        magic = InfoCore.MAGIC_PARTIAL,
        stream = {},
    }
    for line in (text .. "\n"):gmatch("(.-)\r?\n") do
        if line:sub(1, 5) == "meta\t" then
            part.raw_bytes = tonumber(line:match("raw_bytes=(%d+)"))
            part.raw_fnv1a = line:match("raw_fnv1a=(%x+)")
        elseif line:sub(1, 2) == "S\t" then
            for tok in line:sub(3):gmatch("%S+") do
                local n = tonumber(tok, 36)
                if n then part.stream[#part.stream + 1] = n end
            end
        end
    end
    return part
end

return InfoCore
