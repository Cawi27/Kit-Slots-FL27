-- kit_slots.lua  v1.3.1
-- Dynamic kit slots for SP Football Life 2027 (Sider 7.x + SP kitserver)
--
-- For every team listed in content\kits\map.txt, the number of player kit
-- slots shown in the kit selection = number of CURRENT SEASON kits of that
-- team (p1, p2, p3... in the root of the team folder, see COUNT_MODE),
-- clamped between MIN_PLAYER_SLOTS and MAX_PLAYER_SLOTS.
-- Teams that are NOT in map.txt keep the default number of slots of the game.
--
-- How it works:
--  * On the first launch, the module saves the original UniColor.bin and
--    UniformParameter.bin loaded by the game into content\kits\
--    (kit_slots_*_base.bin = cache).
--  * On every following launch, it reads map.txt + all order.ini files,
--    builds content\kits\kit_slots_UniColor.bin (number of slots) and
--    kit_slots_UniformParameter.bin (missing 3rd..9th entries, copied from
--    the 1st kit and then replaced by the kitserver), and serves them to the
--    game through livecpk.
--  => Start the game ONCE, close it, then start it again.
--  => To rebuild the cache (e.g. after a patch update), delete the
--     kit_slots_*_base.bin files.
--
-- The number of slots is fixed when the game starts: if you add or remove
-- kits, restart the game.
--
-- v1.3: teams without a UniColor record get a new one, and teams that use
-- GENERIC kits in the game data (e.g. 0, 199, 200, 899, 1386 in FL27:
-- "NNN_DEF_1st.bin" instead of "NNN_DEF_1st_realUni.bin") are converted
-- to real kits (see GENERIC_TEAMS).

local m = { version = "1.3.1" }

----------------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------------
-- "current" : counts only the current season kits, i.e. order.ini lines
--             WITHOUT a subfolder (p1, p1x1, p2, p3...), whatever the
--             section; ignores "2024-25/p1", "uefa/p1-uefa",
--             "betclic/p1-betclic"... (each name is counted once)
-- "all"     : counts every kit of order.ini (all [..] sections),
--             like what kits.lua offers in exhibition / edit mode
-- "default" : counts only the default section (before the first [..])
local COUNT_MODE = "current"
-- "current" mode: prefix of the player kits to count (p1, p2, p1x1...)
local CURRENT_PREFIX = "p"
local MIN_PLAYER_SLOTS = 2   -- keep at least home + away
local MAX_PLAYER_SLOTS = 9   -- UniColor format limit (9 players + GK)
-- true  : teams with generic kits in the game data (no *_realUni.bin entry)
--         get real kit entries (1st..Nth + GK), copied from another team
--         and then replaced by the kitserver (EXPERIMENTAL)
-- false : these teams are skipped (behaviour of v1.2)
local GENERIC_TEAMS = false
-- true  : teams of map.txt without a record in UniColor.bin get a new one
--         (changes the size of UniColor.bin: kits may not load, EXPERIMENTAL)
-- false : the size of UniColor.bin is never changed (safe, default)
local ADD_UNICOLOR_RECORDS = false

----------------------------------------------------------------------------
local ORD = { "1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th", "9th" }
local REC_SIZE = 85          -- 4 (team id) + 1 (entry count) + 10 * 8
local MAX_ENTRIES = 10
local ENTRY_SIZE = 8

local kroot          -- absolute path of content\kits\
local slots = {}     -- team_id -> list of kits { c1, c2 }
local want_slots = {}  -- team_id -> wanted number of player slots
local team_path = {}   -- team_id -> folder of the team (map.txt)
local generic = {}     -- team_id -> true: generic team converted to real kits

local function logf(fmt, ...)
    log(string.format(fmt, ...))
end

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local d = f:read("*a")
    f:close()
    return d
end

local function write_file(path, data)
    local f = io.open(path, "wb")
    if not f then return false end
    f:write(data)
    f:close()
    return true
end

local function u32(s, p)
    local a, b, c, d = s:byte(p, p + 3)
    return a + b * 256 + c * 65536 + d * 16777216
end

local function u32s(v)
    return string.char(v % 256, math.floor(v / 256) % 256,
        math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256)
end

local function hex_to_rgb(h)
    if type(h) ~= "string" then return nil end
    local r, g, b = h:match("#?(%x%x)(%x%x)(%x%x)")
    if not r then return nil end
    return string.char(tonumber(r, 16), tonumber(g, 16), tonumber(b, 16))
end

----------------------------------------------------------------------------
-- WESYS (Konami compressed format)
----------------------------------------------------------------------------
local function is_wesys(d)
    return d and #d >= 16 and d:sub(4, 8) == "WESYS"
end

local function wesys_unpack(d)
    if not is_wesys(d) then return d end
    return zlib.unpack(d)
end

local function wesys_pack(raw, header_from)
    if zlib.pack then
        return zlib.pack(raw)
    end
    -- fallback: build the header by hand
    local comp = zlib.compress(raw)
    local head = header_from and header_from:sub(1, 8) or "\0\16\129WESYS"
    return head .. u32s(#comp) .. u32s(#raw) .. comp
end

----------------------------------------------------------------------------
-- Reading map.txt / order.ini (same rules as common\kits.lua)
----------------------------------------------------------------------------
local function load_map(filename)
    local map = {}
    local f = io.open(filename)
    if not f then return map end
    f:close()
    for line in io.lines(filename) do
        line = string.gsub(line, "#.*", "")
        local tid, path = string.match(line, "%s*(%d+)%s*,%s*[\"]?([^\"]*)")
        tid = tonumber(tid)
        if tid and path then
            path = path:gsub("%s+$", "")
            if path ~= "" then map[tid] = path end
        end
    end
    return map
end

local function read_kit_colors(filename)
    local f = io.open(filename)
    if not f then return nil end   -- no config.txt => kit ignored by kits.lua
    f:close()
    local c1, c2
    for line in io.lines(filename) do
        line = string.gsub(line, ";.*", "")
        local k, v = line:match("%s*([%w_]+)%s*=%s*[\"]?([^\"]*)")
        if k == "UniColor_Color1" then c1 = hex_to_rgb(v)
        elseif k == "UniColor_Color2" then c2 = hex_to_rgb(v)
        elseif k == "ShirtColor1" and not c1 then c1 = hex_to_rgb(v)
        end
    end
    return { c1 = c1, c2 = c2 or c1 }
end

local function scan_team(path)
    local filename = kroot .. path .. "\\order.ini"
    local f = io.open(filename)
    if not f then return nil end
    f:close()
    local kits, seen = {}, {}
    local collection = "default"
    for line in io.lines(filename) do
        line = string.gsub(line, "^\239\187\191", "")
        line = string.gsub(line, ";.*", "")
        line = string.gsub(line, "#.*", "")
        local v = string.match(line, "%s*([^%s]+)%s*")
        if v then
            local sec = string.match(v, "%[([^%]]+)%]")
            if sec then
                collection = sec
            else
                local take
                if COUNT_MODE == "current" then
                    take = not string.find(v, "[/\\]")
                        and string.lower(string.sub(v, 1, #CURRENT_PREFIX)) == CURRENT_PREFIX
                        and not seen[string.lower(v)]
                elseif COUNT_MODE == "all" then
                    take = true
                else
                    take = collection == "default"
                end
                if take then
                    local c = read_kit_colors(kroot .. path .. "\\" .. v .. "\\config.txt")
                    if c then
                        kits[#kits + 1] = c
                        seen[string.lower(v)] = true
                    end
                end
            end
        end
    end
    return kits
end

local function scan_all()
    slots = {}
    local map = load_map(kroot .. "map.txt")
    local nteams = 0
    for tid, path in pairs(map) do
        local kits = scan_team(path)
        if kits and #kits > 0 then
            slots[tid] = kits
            team_path[tid] = path
            nteams = nteams + 1
            logf("team %d: %d kit(s) in %s", tid, #kits, path)
        end
    end
    logf("%d team(s) with kitserver kits", nteams)
end

----------------------------------------------------------------------------
-- UniColor.bin: number of slots per team
----------------------------------------------------------------------------
local function rebuild_record(rec, tid, kits)
    local n = rec:byte(5)
    if n == 0 then return rec end
    local players, gks = {}, {}
    for k = 0, n - 1 do
        local e = rec:sub(6 + k * ENTRY_SIZE, 5 + (k + 1) * ENTRY_SIZE)
        if e:byte(1) >= 0x10 then gks[#gks + 1] = e else players[#players + 1] = e end
    end
    local want = math.max(MIN_PLAYER_SLOTS, math.min(#kits, MAX_PLAYER_SLOTS))
    want = math.min(want, MAX_ENTRIES - #gks)
    want_slots[tid] = want
    if want == #players then return rec end

    local out = {}
    for i = 1, want do
        local e = players[i]
        if not e then
            local k = kits[i] or {}
            local col = (k.c1 or "\255\255\255") .. (k.c2 or k.c1 or "\255\255\255")
            e = string.char(i - 1, 0) .. col
        end
        out[#out + 1] = e
    end
    for _, e in ipairs(gks) do out[#out + 1] = e end
    local body = table.concat(out)
    body = body .. string.rep("\0", MAX_ENTRIES * ENTRY_SIZE - #body)
    logf("UniColor team %d: %d -> %d player slots", tid, #players, want)
    return rec:sub(1, 4) .. string.char(want + #gks) .. body
end

-- record for a team that has none in UniColor.bin
local function new_record(tid, kits)
    local want = math.max(MIN_PLAYER_SLOTS, math.min(#kits, MAX_PLAYER_SLOTS))
    want = math.min(want, MAX_ENTRIES - 1)
    want_slots[tid] = want
    local out = {}
    for i = 1, want do
        local k = kits[i] or {}
        local c1 = k.c1 or "\255\255\255"
        out[#out + 1] = string.char(i - 1, 0) .. c1 .. (k.c2 or c1)
    end
    -- goalkeeper: colors of g1 if the kitserver has it, grey otherwise
    local gk = read_kit_colors(kroot .. (team_path[tid] or "") .. "\\g1\\config.txt") or {}
    local g1 = gk.c1 or "\40\40\40"
    out[#out + 1] = string.char(0x10, 0) .. g1 .. (gk.c2 or g1)
    local body = table.concat(out)
    body = body .. string.rep("\0", MAX_ENTRIES * ENTRY_SIZE - #body)
    logf("UniColor team %d: new record, %d player slots", tid, want)
    return u32s(tid) .. string.char(want + 1) .. body
end

local function patch_unicolor(raw)
    if #raw % REC_SIZE ~= 0 then
        logf("UniColor: unexpected size (%d), not modified", #raw)
        return nil
    end
    local recs, present, changed = {}, {}, 0
    for p = 1, #raw, REC_SIZE do
        local rec = raw:sub(p, p + REC_SIZE - 1)
        local tid = u32(rec, 1)
        present[tid] = true
        local kits = slots[tid]
        if kits then
            local nrec = rebuild_record(rec, tid, kits)
            if nrec ~= rec then changed = changed + 1 end
            rec = nrec
        end
        recs[#recs + 1] = { tid = tid, rec = rec }
    end
    -- teams of map.txt without a record: add one (file is sorted by team id)
    local added = 0
    for tid, kits in pairs(slots) do
        if ADD_UNICOLOR_RECORDS and not present[tid] and (want_slots[tid] or 0) > 2 then
            recs[#recs + 1] = { tid = tid, rec = new_record(tid, kits) }
            added = added + 1
        end
    end
    if added > 0 then
        table.sort(recs, function(a, b) return a.tid < b.tid end)
    end
    local out = {}
    for i, r in ipairs(recs) do out[i] = r.rec end
    logf("UniColor: %d team(s) modified, %d record(s) added", changed, added)
    if changed == 0 and added == 0 then return nil end
    return table.concat(out)
end

----------------------------------------------------------------------------
-- UniformParameter.bin: one config (120 bytes) per *_realUni.bin file
-- format: u32 count, u32 ?, count * {u32 data offset, u32 size, u32 name offset},
--         names (\0 terminated), data (offsets = 8 mod 16)
----------------------------------------------------------------------------
local function pad_to_8mod16(pos)  -- pos = offset 0-based
    local r = (pos - 8) % 16
    if r == 0 then return 0 end
    return 16 - r
end

local function patch_uniparam(raw)
    local n = u32(raw, 1)
    if n == 0 or 8 + n * 12 > #raw then
        log("UniformParameter: unexpected format, not modified")
        return nil
    end
    local names, datas, index = {}, {}, {}
    local last_of_team = {}
    for i = 1, n do
        local b = 9 + (i - 1) * 12
        local off, sz, no = u32(raw, b), u32(raw, b + 4), u32(raw, b + 8)
        local e = raw:find("\0", no + 1, true)
        if not e then
            log("UniformParameter: unreadable name, not modified")
            return nil
        end
        local name = raw:sub(no + 1, e - 1)
        names[i] = name
        datas[i] = raw:sub(off + 1, off + sz)
        index[name] = i
        local t = name:match("^(%d+)_")
        if t then last_of_team[t] = i end
    end

    -- template for the generic teams: first team with 1st + GK1st real kits
    local tpl_1st, tpl_gk
    if GENERIC_TEAMS then
        for i = 1, n do
            local t = names[i]:match("^(%d+)_DEF_1st_realUni%.bin$")
            if t and index[t .. "_DEF_GK1st_realUni.bin"] then
                tpl_1st = datas[i]
                tpl_gk = datas[index[t .. "_DEF_GK1st_realUni.bin"]]
                logf("UniformParameter: template for generic teams = team %s", t)
                break
            end
        end
    end

    -- entries to add, placed after the last entry of the team
    local add_after, added = {}, 0
    for tid, want in pairs(want_slots) do
        local t = tostring(tid)
        local first = index[t .. "_DEF_1st_realUni.bin"]
        if not first and want > 2 and tpl_1st and index[t .. "_DEF_1st.bin"] and last_of_team[t] then
            -- generic team: create the real kit entries 1st..Nth + GK1st
            local list = {}
            for k = 1, want do
                list[#list + 1] = { t .. "_DEF_" .. ORD[k] .. "_realUni.bin", tpl_1st }
            end
            if not index[t .. "_DEF_GK1st_realUni.bin"] then
                list[#list + 1] = { t .. "_DEF_GK1st_realUni.bin", tpl_gk }
            end
            generic[tid] = true
            add_after[last_of_team[t]] = list
            added = added + #list
            logf("UniformParameter team %d: generic kits -> +%d real kit entry(ies) (1st to %s + GK)",
                tid, #list, ORD[want])
        elseif first and last_of_team[t] then
            local list = {}
            for k = 1, want do
                local nm = t .. "_DEF_" .. ORD[k] .. "_realUni.bin"
                if not index[nm] then
                    list[#list + 1] = { nm, datas[first] }
                end
            end
            if #list > 0 then
                add_after[last_of_team[t]] = list
                added = added + #list
                logf("UniformParameter team %d: +%d entry(ies) (up to %s)", tid, #list, ORD[want])
            end
        elseif want > 2 then
            logf("UniformParameter team %d: no 1st entry, skipped", tid)
        end
    end
    if added == 0 then
        log("UniformParameter: nothing to add")
        return nil
    end

    local fn, fd = {}, {}
    for i = 1, n do
        fn[#fn + 1] = names[i]; fd[#fd + 1] = datas[i]
        local list = add_after[i]
        if list then
            for _, it in ipairs(list) do
                fn[#fn + 1] = it[1]; fd[#fd + 1] = it[2]
            end
        end
    end
    local cnt = #fn
    local names_start = 8 + cnt * 12
    local name_offs, name_parts, pos = {}, {}, names_start
    for i = 1, cnt do
        name_offs[i] = pos
        name_parts[i] = fn[i] .. "\0"
        pos = pos + #fn[i] + 1
    end
    local npad = pad_to_8mod16(pos)
    pos = pos + npad
    local data_offs, data_parts = {}, {}
    for i = 1, cnt do
        local pad = pad_to_8mod16(pos)
        data_parts[#data_parts + 1] = string.rep("\0", pad)
        pos = pos + pad
        data_offs[i] = pos
        data_parts[#data_parts + 1] = fd[i]
        pos = pos + #fd[i]
    end
    data_parts[#data_parts + 1] = string.rep("\0", pad_to_8mod16(pos))

    local tbl = {}
    for i = 1, cnt do
        tbl[i] = u32s(data_offs[i]) .. u32s(#fd[i]) .. u32s(name_offs[i])
    end
    logf("UniformParameter: %d entry(ies) added (%d -> %d)", added, n, cnt)
    return u32s(cnt) .. raw:sub(5, 8) .. table.concat(tbl) ..
        table.concat(name_parts) .. string.rep("\0", npad) .. table.concat(data_parts)
end

----------------------------------------------------------------------------
-- Handled files: cache of the original + generated version served to the game
----------------------------------------------------------------------------
local FILES = {
    { pattern = "uniform\\team\\UniColor%.bin$", tag = "UniColor", patch = patch_unicolor },
    { pattern = "uniform\\team\\UniformParameter%.bin$", tag = "UniformParameter", patch = patch_uniparam },
}
for _, f in ipairs(FILES) do
    f.base = "kit_slots_" .. f.tag .. "_base.bin"
    f.gen = "kit_slots_" .. f.tag .. ".bin"
    f.serving = false
    f.chunks = nil
end

local function file_for(filename)
    if not filename then return nil end
    for _, f in ipairs(FILES) do
        if string.match(filename, f.pattern) then return f end
    end
end

local function prepare(f)
    local base = read_file(kroot .. f.base)
    if not base then
        logf("%s: no cache yet, it will be created during this launch (then restart the game)", f.tag)
        return
    end
    local raw = wesys_unpack(base)
    local new = raw and f.patch(raw)
    if not new then
        logf("%s: nothing to change, original file used", f.tag)
        return
    end
    local out = is_wesys(base) and wesys_pack(new, base) or new
    if write_file(kroot .. f.gen, out) then
        f.serving = true
        logf("%s generated: %s (%d bytes)", f.tag, f.gen, #out)
    end
end

----------------------------------------------------------------------------
-- Sider events
----------------------------------------------------------------------------
function m.make_key(ctx, filename)
    local f = file_for(filename)
    if f then
        if f.serving then return f.gen end
        return
    end
    -- _realUni files of slots 3 to 9: the game checks that they exist
    local tid, knum = string.match(filename,
        "uniform\\team\\(%d+)\\%d+_DEF_(%d)%a%a_realUni%.bin$")
    if tid then
        tid = tonumber(tid)
        local want = want_slots[tid]
        knum = tonumber(knum)
        -- generic teams: no real kit file at all in the game, slots 1 and 2 too
        local from = generic[tid] and 1 or 3
        if want and knum >= from and knum <= want then
            return "dummy.bin"
        end
        return
    end
    -- generic teams: goalkeeper real kit file
    tid = string.match(filename,
        "uniform\\team\\(%d+)\\%d+_DEF_GK%d%a%a_realUni%.bin$")
    if tid and generic[tonumber(tid)] then
        return "dummy.bin"
    end
end

function m.get_filepath(ctx, filename, key)
    if key == "dummy.bin" then return kroot .. key end
    for _, f in ipairs(FILES) do
        if key == f.gen then return kroot .. key end
    end
end

function m.data_ready(ctx, filename, addr, len, total_size, offset)
    local f = file_for(filename)
    if not f or f.serving or f.saved then return end
    -- the file can arrive in several chunks
    f.chunks = f.chunks or { got = 0, parts = {} }
    local c = f.chunks
    if not c.parts[offset] then
        c.parts[offset] = memory.read(addr, len)
        c.got = c.got + len
    end
    if c.got < total_size then return end
    local offs = {}
    for o in pairs(c.parts) do offs[#offs + 1] = o end
    table.sort(offs)
    local buf = {}
    for _, o in ipairs(offs) do buf[#buf + 1] = c.parts[o] end
    local data = table.concat(buf)
    f.chunks = nil
    if #data ~= total_size then
        logf("%s: incomplete read (%d/%d), cache not created", f.tag, #data, total_size)
        return
    end
    if write_file(kroot .. f.base, data) then
        f.saved = true
        logf("original %s saved to %s (%d bytes). Restart the game to enable the dynamic slots.",
            f.tag, f.base, #data)
    end
end

function m.init(ctx)
    kroot = ctx.sider_dir .. "content\\kits\\"
    scan_all()
    -- default value if UniColor is not cached yet
    for tid, kits in pairs(slots) do
        want_slots[tid] = math.max(MIN_PLAYER_SLOTS, math.min(#kits, MAX_PLAYER_SLOTS))
    end
    for _, f in ipairs(FILES) do prepare(f) end  -- UniColor first

    ctx.register("livecpk_make_key", m.make_key)
    ctx.register("livecpk_get_filepath", m.get_filepath)
    ctx.register("livecpk_data_ready", m.data_ready)
end

return m
