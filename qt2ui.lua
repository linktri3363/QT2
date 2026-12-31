--------------------------------------------------------------------------------------------------
-- qt2ui.lua - QuickTrade 2's window (LinkUI): trade buttons for the NPC you're standing next to.
-- Part of QuickTrade 2. Window by Linktri @ Asura.
--
-- Click the QT button (or //qt2 ui) to open it. It shows the nearest NPC QT2 trades with:
--   Geas Fete NPCs (Affi, Dremi, Shiftrix): every key item by tier, owned or not, with a Trade
--     button for each pop set (lit when you have the items and still need the key item)
--   Sparks / Unity NPCs: Buy buttons for Acheron Shields and Prize Powder
--   Any other QT2 NPC: each item it takes, with your count and a Trade button
-- Left-click a Trade button to trade once; right-click it to loop that trade (Count times).
-- The bar at the bottom: Trade All, Loop, Count (- / type / +), Pull and Stop.
--------------------------------------------------------------------------------------------------
local ui = require('linkui')
local config = require('config')

local QTUI = {}

local defaults = {
    ui = {
        pos = {x = 420, y = 180},
        button = {x = -9999, y = -9999},
        show_button = true,
        show_help = true,
        auto_open = false,   -- open by itself when you walk up to a trade NPC
        hide_owned = false,  -- hide key items you already have
        font = 'Consolas',
        font_size = 10,
    },
    count = 0,               -- loop / buy count; 0 = as many as possible
    pull = false,            -- pull pop items from satchel/sack/case first
}
local settings = config.load(defaults)

-- Layout
local PAD, GAP = 8, 4
local W = 520
local ROW_H, ROWS = 20, 16
local BTN_W = 70
local Y_NPC = 26
local Y_LIST = Y_NPC + ROW_H + GAP
local Y_STATUS = Y_LIST + ROWS * (ROW_H + 2) + 2
local Y_BAR = Y_STATUS + ROW_H + GAP
local Y_HELP = Y_BAR + ROW_H + GAP
local HELP_H = 84

local C = ui.palette({
    head = {255, 38, 48, 66},
    owned = {255, 26, 40, 34},
    stop = {255, 120, 52, 52},
})
local WHITE, DIM, GOLD, GREEN, RED = ui.WHITE, ui.DIM, ui.GOLD, ui.GREEN, ui.RED
local TRADE_RANGE = 6 -- TradeNPC trades within 6 yalms

local state = {pick = {}, open = false, npc = nil, dist = nil, rows = {}, scroll = 0, typing = false, lastNPC = nil, msg = nil}
local input

local function save() settings:save('all') end
local function help_visible() return settings.ui.show_help end
local function window_h() return help_visible() and (Y_HELP + HELP_H + PAD) or (Y_HELP + PAD - GAP) end
local function say(s) windower.add_to_chat(chatColor or 50, (_addon and _addon.name or 'QT2') .. ': ' .. s) end

--------------------------------------------------------------------------------------------------
-- Game data
--------------------------------------------------------------------------------------------------
local kiIdByName
local function ownedKeyItems()
    if not kiIdByName then
        kiIdByName = {}
        for id, ki in pairs(res.key_items) do
            if ki.en then kiIdByName[ki.en:lower()] = id end
        end
    end
    local have = {}
    for _, id in ipairs(windower.ffxi.get_key_items() or {}) do have[id] = true end
    return function(name)
        local id = name and kiIdByName[name:lower()]
        return id and have[id] or false
    end
end

local itemIdCache = {}
local function itemId(entry)
    if entry.id and entry.id > 0 then return entry.id end
    local name = entry.item and entry.item:lower()
    if not name then return nil end
    if itemIdCache[name] == nil then
        itemIdCache[name] = false
        for id, it in pairs(res.items) do
            if (it.en and it.en:lower() == name) or (it.enl and it.enl:lower() == name) then itemIdCache[name] = id break end
        end
    end
    return itemIdCache[name] or nil
end

-- Item counts: inventory, and satchel + sack + case (what //qt2 pull can reach)
local function itemCounts()
    local inv, bags = {}, {}
    local function scan(bag, into)
        local items = windower.ffxi.get_items(bag)
        if type(items) ~= 'table' then return end
        for _, it in pairs(items) do
            if type(it) == 'table' and it.id and it.id > 0 and it.count then
                into[it.id] = (into[it.id] or 0) + it.count
            end
        end
    end
    scan(0, inv)
    for _, bag in ipairs({5, 6, 7}) do scan(bag, bags) end
    return inv, bags
end

local function tablesFor(name)
    local list = {}
    for key, t in pairs(tradeGroup) do
        for _, npc in ipairs(t.NPC or {}) do
            if npc.name == name and key ~= 'Template' then list[#list + 1] = t break end
        end
    end
    return list
end

local function shopKindFor(name)
    for kind, names in pairs(SHOP_NPCS or {}) do
        for _, n in ipairs(names) do if n == name then return kind end end
    end
end

-- The NPC the window is about: the nearest one QT2 trades with or buys from
local function nearestNPC()
    local best
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
        if mob.valid_target and mob.name and mob.distance then
            local d = math.sqrt(mob.distance)
            if d <= (tradeNPCSearchDistance or 25) and (isKnownTradeTarget(mob.name) or shopKindFor(mob.name)) then
                if not best or d < best.d then best = {name = mob.name, d = d} end
            end
        end
    end
    return best
end

--------------------------------------------------------------------------------------------------
-- Commands (the window drives QT2 through its own commands, so it behaves exactly like typing them)
--------------------------------------------------------------------------------------------------
-- "=Name": trade exactly this item or set (so "Byakko Scrap" doesn't pick up the Kirin set)
local function quoted(s) return '"=' .. s:gsub('"', '') .. '"' end
local function countWord() return settings.count > 0 and (' ' .. settings.count) or '' end
local function run(cmd)
    if settings.pull and not cmd:find('shield') and not cmd:find('powder') and cmd ~= 'stop' then cmd = cmd .. ' pull' end
    windower.send_command('qt2 ' .. cmd)
end
local function forWord(want) return want and (' for ' .. want) or '' end
local function tradeOnce(filter, want) run((filter and quoted(filter) or '') .. forWord(want)) end
local function tradeLoop(filter, want) run((filter and (quoted(filter) .. ' ') or '') .. 'loop' .. countWord() .. forWord(want)) end

--------------------------------------------------------------------------------------------------
-- Rows
--   {text = '...', head = true}                         a section header
--   {text = '...', note = true}                         a line of text
--   {text = '...', button = 'Trade', ready = bool, filter = '...', owned = bool}
--   {text = '...', button = 'Buy', shop = 'shield'|'powder'}
--------------------------------------------------------------------------------------------------
local function have(inv, bags, entry)
    local id = itemId(entry)
    return id and (inv[id] or 0) or 0, id and (bags[id] or 0) or 0
end

local function countText(n, need, extra)
    local c = n >= need and GREEN or (n > 0 and GOLD or DIM)
    local s = c .. n .. '/' .. need .. '\\cr'
    if extra > 0 then s = s .. DIM .. ' +' .. extra .. '\\cr' end
    return s
end

-- Sets in a list of entries: one per group, one per item with no group. Kept in table order.
local function collectSets(entries)
    local sets, byGroup = {}, {}
    for _, e in ipairs(entries) do
        if e.group then
            local s = byGroup[e.group]
            if not s then
                s = {group = e.group, entries = {}, keyItem = e.keyItem, pool = e.keyItemPool}
                byGroup[e.group] = s
                sets[#sets + 1] = s
            end
            table.insert(s.entries, e)
        elseif e.item then
            sets[#sets + 1] = {entries = {e}, keyItem = e.keyItem, pool = e.keyItemPool, gear = e.explicitOnly}
        end
    end
    return sets
end

-- One row for a set: its items with counts; ready when every item is there
local function setRow(set, inv, bags, owned)
    local parts, full, ready, got = {}, {}, true, 0
    local nameLen = #set.entries >= 2 and 13 or 22
    for _, e in ipairs(set.entries) do
        local n, extra = have(inv, bags, e)
        local need = e.exact or 1
        if n < need then ready = false else got = got + 1 end
        local count = countText(n, need, settings.pull and extra or 0)
        parts[#parts + 1] = WHITE .. ui.short(e.item, nameLen) .. '\\cr ' .. count
        full[#full + 1] = WHITE .. e.item .. '\\cr ' .. count
    end
    local label = table.concat(parts, '  ')
    -- Big sets (Ark Angels, Kirin, Reisenjima HELM) don't fit on a row: show how many items are ready,
    -- and the whole list in the status line when you hover the row
    if #set.entries >= 3 then
        label = (got == #set.entries and GREEN or (got > 0 and GOLD or DIM)) .. got .. '/' .. #set.entries .. ' items\\cr' ..
            DIM .. '  (hover for the list)\\cr'
    end
    if set.keyItem then
        local name = set.keyItem
        if owned then
            label = DIM .. name .. '\\cr  ' .. GREEN .. 'owned\\cr'
        else
            label = GOLD .. ui.short(name, 22) .. '\\cr  ' .. label
        end
    elseif set.gear then
        label = label .. DIM .. '  (gear)\\cr'
    end
    return {text = label, button = 'Trade', ready = ready and not owned, owned = owned,
        filter = set.group or set.entries[1].item, detail = #set.entries >= 3 and table.concat(full, '  ') or nil}
end

local function keyItemPoolCompleteWith(pool, owns)
    for _, n in ipairs(KEY_ITEM_POOLS[pool] or {}) do
        if not owns(n) then return false end
    end
    return true
end

-- The NM a key item comes from: the set's group name (HELM, Ark Angels...), else the key item's
-- name up to its last "'s" (Vidala's Claw -> Vidala, Duke Vepar's Signet -> Duke Vepar)
local NM_NAMES = {["Alpluachra, Bucca & Puca"] = "Alpluachra"} -- Shorter names for the window
local function nmName(keyItem, group)
    if group then return NM_NAMES[group] or group end
    return keyItem:match("^(.*)'s ") or keyItem:match("^(.*) %S+$") or keyItem -- Aglaophotis Bud -> Aglaophotis
end

-- Left column: the NM and whether you have its key item. Right column: the items and the button.
local LEFT = 24
local function nmRow(nm, keyItem, owned, right, extra)
    -- Owned NMs still show their items (dimmed) and a Trade button that stays off
    local left = owned and (DIM .. ui.pad(nm, LEFT - 8) .. '\\cr ' .. GREEN .. 'owned  \\cr')
        or (GOLD .. ui.pad(nm, LEFT - 1) .. '\\cr ')
    local row = {text = left .. (owned and (DIM .. (right:gsub('\\cs%(%d+,%d+,%d+%)', ''):gsub('\\cr', '')) .. '\\cr') or right),
        owned = owned, keyItem = keyItem}
    for k, v in pairs(extra or {}) do row[k] = v end
    if owned then row.ready = false end
    return row
end

-- Items of a set as text for the right column (short names), and as a full list for the status line
local function itemsText(entries, inv, bags)
    local parts, full, ready, got = {}, {}, true, 0
    local nameLen = #entries >= 2 and 12 or 20
    for _, e in ipairs(entries) do
        local n, extra = have(inv, bags, e)
        local need = e.exact or 1
        if n < need then ready = false else got = got + 1 end
        local count = countText(n, need, settings.pull and extra or 0)
        parts[#parts + 1] = WHITE .. ui.short(e.item, nameLen) .. '\\cr ' .. count
        full[#full + 1] = WHITE .. e.item .. '\\cr ' .. count
    end
    local text = table.concat(parts, '  ')
    if #entries >= 3 then
        text = (got == #entries and GREEN or (got > 0 and GOLD or DIM)) .. got .. '/' .. #entries .. ' items ready\\cr' .. DIM .. ' (hover)\\cr'
    end
    return text, ready, #entries >= 3 and table.concat(full, '  ') or nil
end

local function geasRows(tables, inv, bags, owns)
    local rows = {}
    local zone
    local entries = {}
    for _, t in ipairs(tables) do
        zone = zone or t.keyItemZone
        for _, e in ipairs(t) do entries[#entries + 1] = e end
    end
    local sets = collectSets(entries)

    -- Sort the sets into tiers; pools keep their pop items together (gear pops last)
    local tiers, poolItems = {}, {}
    for _, set in ipairs(sets) do
        local tier = KEY_ITEM_TIERS[set.pool or set.keyItem or ''] or 'Other'
        if not tiers[tier] then tiers[tier] = {list = {}, pools = {}} end
        local T = tiers[tier]
        if set.pool then
            if not poolItems[set.pool] then
                poolItems[set.pool] = {}
                T.list[#T.list + 1] = {pool = set.pool}
            end
            table.insert(poolItems[set.pool], set.entries[1])
        else
            T.list[#T.list + 1] = set
        end
    end

    local order = {}
    for _, t in ipairs(KEY_ITEM_TIER_ORDER) do order[#order + 1] = t end
    order[#order + 1] = 'Other'
    for _, tier in ipairs(order) do
        local T = tiers[tier]
        if T then
            local tierRows, total, got = {}, 0, 0
            for _, item in ipairs(T.list) do
                if item.pool then
                    -- A pool: one of several key items from the same pop items, picked in the NPC's menu.
                    -- Every NM gets its own row and Trade button, which trades a pop set you have and
                    -- asks for that NM's key item.
                    local pops = {}
                    for _, e in ipairs(poolItems[item.pool]) do if not e.explicitOnly then pops[#pops + 1] = e end end
                    local gear = {}
                    for _, e in ipairs(poolItems[item.pool]) do if e.explicitOnly then gear[#gear + 1] = e end end
                    -- The pop set Trade uses: the first one you have (gear pops only when named by hand)
                    local use
                    for _, e in ipairs(pops) do
                        if have(inv, bags, e) >= (e.exact or 1) then use = e break end
                    end
                    local kis = KEY_ITEM_POOLS[item.pool] or {}
                    for _, ki in ipairs(kis) do
                        total = total + 1
                        if owns(ki) then got = got + 1 end
                    end
                    local function nmLeft(ki)
                        if owns(ki) then return DIM .. ui.pad(nmName(ki), LEFT - 8) .. '\\cr ' .. GREEN .. 'owned  \\cr' end
                        return GOLD .. ui.pad(nmName(ki), LEFT - 1) .. '\\cr '
                    end
                    local function popText(e, first)
                        local n, extra = have(inv, bags, e)
                        local t = (first and '   ' or (DIM .. 'or \\cr')) .. WHITE .. ui.short(e.item, 18) .. '\\cr ' ..
                            countText(n, e.exact or 1, settings.pull and extra or 0) .. (e.explicitOnly and (DIM .. ' gear\\cr') or '')
                        return owns and t or t
                    end
                    if #pops <= 1 then
                        -- One pop item for this pool (Zi'Tah Tier 2): 1:1 rows, sorted with the tier's other NMs below
                        local e = pops[1] or gear[1]
                        for _, ki in ipairs(kis) do
                            local owned = owns(ki)
                            if not (owned and settings.ui.hide_owned) then
                                local right = e and (popText(e, true):gsub('^   ', '')) or ''
                                if owned then right = DIM .. (right:gsub('\\cs%(%d+,%d+,%d+%)', ''):gsub('\\cr', '')) .. '\\cr' end
                                tierRows[#tierRows + 1] = {text = nmLeft(ki) .. right, owned = owned, sortName = nmName(ki),
                                    button = 'Trade', ready = not owned and use ~= nil, filter = e and e.item, want = ki}
                            end
                        end
                    else
                        -- Several pop sets (Tier 1): NMs down the left, every pop set that works down the right
                        -- ("or" between, like BG-Wiki), and a Trade button on every NM
                        local all = {}
                        for _, e in ipairs(pops) do all[#all + 1] = e end
                        for _, e in ipairs(gear) do all[#all + 1] = e end
                        local shown = {}
                        for _, ki in ipairs(kis) do
                            if not (owns(ki) and settings.ui.hide_owned) then shown[#shown + 1] = ki end
                        end
                        local usage = DIM .. 'Trade uses \\cr' .. (use and (WHITE .. use.item .. '\\cr') or (RED .. 'none: you need one of these sets\\cr')) ..
                            DIM .. ' (gear: type it)\\cr'
                        for r = 1, math.max(#shown, #all) do
                            local ki, e = shown[r], all[r]
                            local owned = ki and owns(ki) or false
                            local left = ki and nmLeft(ki) or string.rep(' ', LEFT)
                            local right = e and popText(e, r == 1) or ''
                            tierRows[#tierRows + 1] = {text = left .. right, owned = owned, noSort = true,
                                button = ki and 'Trade' or nil, ready = ki and not owned and use ~= nil,
                                filter = use and use.item, want = ki, detail = ki and usage or nil}
                        end
                    end
                else
                    owned = item.keyItem and owns(item.keyItem) or false
                    total = total + 1
                    if owned then got = got + 1 end
                    if not (owned and settings.ui.hide_owned) then
                        local right, ready, detail = itemsText(item.entries, inv, bags)
                        tierRows[#tierRows + 1] = nmRow(nmName(item.keyItem or item.group or item.entries[1].item, item.group),
                            item.keyItem, owned, right,
                            {button = 'Trade', ready = ready, filter = item.group or item.entries[1].item, detail = detail})
                    end
                end
            end
            -- 1:1 pool rows (Zi'Tah Tier 2) read best sorted by NM, like BG-Wiki
            local sortable = {}
            for idx, r in ipairs(tierRows) do if r.sortName then sortable[#sortable + 1] = idx end end
            if #sortable > 1 then
                local list = {}
                for _, idx in ipairs(sortable) do list[#list + 1] = tierRows[idx] end
                table.sort(list, function(x, y) return x.sortName < y.sortName end)
                for k, idx in ipairs(sortable) do tierRows[idx] = list[k] end
            end
            local done = got == total
            rows[#rows + 1] = {head = true, text = WHITE .. (zone and (zone .. ' ') or '') .. tier .. '\\cr  ' ..
                (done and (GREEN .. 'all ' .. total .. ' owned') or (GOLD .. got .. '/' .. total .. ' owned')) .. '\\cr'}
            for _, r in ipairs(tierRows) do rows[#rows + 1] = r end
        end
    end
    return rows
end

local function plainRows(tables, inv, bags)
    local rows, seen = {}, {}
    for _, t in ipairs(tables) do
        for _, set in ipairs(collectSets(t)) do
            local key = set.group or set.entries[1].item
            if not seen[key] then
                seen[key] = true
                local row = setRow(set, inv, bags, false)
                if set.group then row.text = WHITE .. set.group .. ':\\cr ' .. row.text end
                rows[#rows + 1] = row
            end
        end
    end
    -- Trades you can make first, otherwise in table order
    for i, r in ipairs(rows) do r.order = i end
    table.sort(rows, function(a, b)
        if (a.ready or false) ~= (b.ready or false) then return a.ready == true end
        return a.order < b.order
    end)
    return rows
end

local function shopRows(kind)
    local rows = {}
    local seen = lastShopBalance and lastShopBalance[kind]
    local currency = kind == 'shield' and 'Sparks' or 'Accolades'
    rows[#rows + 1] = {head = true, text = WHITE .. (kind == 'shield' and 'Sparks of Eminence' or 'Unity Concord') .. '\\cr'}
    local bal = DIM .. currency .. ': not seen yet (buy once to read it)\\cr'
    if seen then
        local mins = math.floor((os.time() - seen.at) / 60)
        bal = WHITE .. currency .. ': ' .. seen.balance .. '\\cr' .. (seen.limit and (DIM .. '  weekly left ' .. seen.limit .. '\\cr') or '') ..
            DIM .. '  (' .. (mins < 1 and 'just now' or (mins .. 'm ago')) .. ')\\cr'
    end
    rows[#rows + 1] = {note = true, text = bal}
    local what = kind == 'shield' and 'Acheron Shield' or 'Prize Powder'
    local how = settings.count > 0 and (settings.count .. '') or (kind == 'shield' and 'as many as fit' or 'fill inventory')
    rows[#rows + 1] = {text = GOLD .. what .. '\\cr  ' .. DIM .. 'buy ' .. how .. ' (Count)\\cr', button = 'Buy', ready = true, shop = kind}
    return rows
end

local function buildRows()
    local npc = state.npc
    if not npc then return {} end
    local inv, bags = itemCounts()
    local owns = ownedKeyItems()
    local rows = {}
    local kind = shopKindFor(npc)
    if kind then
        for _, r in ipairs(shopRows(kind)) do rows[#rows + 1] = r end
    end
    local tables = tablesFor(npc)
    local geas, plain = {}, {}
    for _, t in ipairs(tables) do
        if t.keyItemZone then geas[#geas + 1] = t else plain[#plain + 1] = t end
    end
    if #geas > 0 then
        for _, r in ipairs(geasRows(geas, inv, bags, owns)) do rows[#rows + 1] = r end
    end
    if #plain > 0 then
        if #rows > 0 then rows[#rows + 1] = {head = true, text = WHITE .. 'Trades\\cr'} end
        for _, r in ipairs(plainRows(plain, inv, bags)) do rows[#rows + 1] = r end
    end
    return rows
end

--------------------------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------------------------
local render
local win = ui.window{
    pos = function() return settings.ui.pos end,
    save = save,
    width = W,
    height = function() return window_h() end,
    font = function() return settings.ui.font, settings.ui.font_size end,
    render = function() render() end,
    on_wheel = function(x, y, delta)
        local max = math.max(0, #state.rows - ROWS)
        state.scroll = math.max(0, math.min(max, state.scroll + (delta > 0 and -3 or 3)))
        render()
        return true
    end,
}
local by_id = win.by_id
local function add(id, x, y, w, h, opts) return win:add(id, x, y, w, h, opts) end

local function clickRow(i, loop)
    local row = state.rows[state.scroll + i]
    if not row or not row.button then return end
    if row.shop then
        run(row.shop .. countWord())
        return
    end
    if not row.ready then
        say(row.owned and 'You already have that key item.' or 'You don\'t have the items for that trade.')
        return
    end
    if state.dist and state.dist > TRADE_RANGE then
        say('Move within ' .. TRADE_RANGE .. ' yalms of ' .. state.npc .. ' to trade.')
        return
    end
    local want = row.want or (row.wantPool and state.pick[row.wantPool])
    if loop then tradeLoop(row.filter, want) else tradeOnce(row.filter, want) end
end

local function setCount(n)
    settings.count = math.max(0, math.min(9999, math.floor(n or 0)))
    save()
    render()
end

local built = false
local function build()
    if built then return end
    built = true
    local small = settings.ui.font_size - 1
    add('bg', 0, 0, W, 10, {color = C.window, label = false})
    add('title', 0, 0, W, ROW_H + 2, {color = C.bar, text = 'QuickTrade 2'})
    -- [Btn]: turns the QT button on or off (same as //qt2 button)
    add('otbtn', W - 196, 2, 32, ROW_H - 2, {text = 'Btn', center = true, on_click = function()
        QTUI.button_command(); render() end})
    add('auto', W - 160, 2, 44, ROW_H - 2, {text = 'Auto', center = true, on_click = function()
        settings.ui.auto_open = not settings.ui.auto_open; save()
        say('Window ' .. (settings.ui.auto_open and 'opens by itself near a trade NPC.' or 'opens only from the QT button.'))
        render() end})
    add('owned', W - 112, 2, 52, ROW_H - 2, {text = 'Owned', center = true, on_click = function()
        settings.ui.hide_owned = not settings.ui.hide_owned; state.scroll = 0; save(); QTUI.refresh() end})
    add('helpbtn', W - 56, 2, 24, ROW_H - 2, {text = '?', center = true, on_click = function()
        settings.ui.show_help = not settings.ui.show_help; save(); render() end})
    add('close', W - 28, 2, 24, ROW_H - 2, {text = 'X', center = true, on_click = function() QTUI.close() end})

    add('npc', PAD, Y_NPC, W - 2 * PAD, ROW_H, {color = C.slot})

    for i = 1, ROWS do
        local y = Y_LIST + (i - 1) * (ROW_H + 2)
        add('row' .. i, PAD, y, W - 2 * PAD - BTN_W - GAP, ROW_H, {color = C.entry, size = small, on_click = function()
            local row = state.rows[state.scroll + i]
            if row and row.pickKI then
                state.pick[row.pool] = state.pick[row.pool] ~= row.pickKI and row.pickKI or nil
                QTUI.refresh()
            end
        end})
        add('rbtn' .. i, W - PAD - BTN_W, y, BTN_W, ROW_H, {center = true,
            on_click = function() clickRow(i, false) end,
            on_right = function() clickRow(i, true) end})
    end

    add('status', PAD, Y_STATUS, W - 2 * PAD, ROW_H, {color = C.window, size = small})

    local x = PAD
    local function bar(id, w, opts) add(id, x, Y_BAR, w, ROW_H, opts); x = x + w + GAP end
    bar('all', 72, {text = 'Trade All', center = true, color = C.go, on_click = function()
        if state.dist and state.dist > TRADE_RANGE then say('Move within ' .. TRADE_RANGE .. ' yalms to trade.') return end
        run('') end})
    bar('loop', 44, {text = 'Loop', center = true, color = C.go, on_click = function()
        if state.dist and state.dist > TRADE_RANGE then say('Move within ' .. TRADE_RANGE .. ' yalms to trade.') return end
        run('loop' .. countWord()) end})
    bar('minus', 22, {text = '-', center = true, on_click = function() setCount(settings.count - 1) end,
        on_right = function() setCount(settings.count - 10) end})
    bar('count', 96, {color = C.slot, on_click = function()
        state.typing = true; input:start(''); render() end,
        on_right = function() setCount(0) end})
    bar('plus', 22, {text = '+', center = true, on_click = function() setCount(settings.count + 1) end,
        on_right = function() setCount(settings.count + 10) end})
    bar('pull', 62, {center = true, on_click = function() settings.pull = not settings.pull; save(); QTUI.refresh() end})
    add('stop', W - PAD - 56, Y_BAR, 56, ROW_H, {text = 'Stop', center = true, color = C.stop, on_click = function()
        windower.send_command('qt2 stop') end})

    add('help', PAD, Y_HELP, W - 2 * PAD, HELP_H, {color = C.help, size = small, visible = help_visible, text =
        DIM .. 'Trade: click = trade once, right-click = loop it (Count times).\n' ..
        'Each NM\'s Trade gets that NM\'s key item. Hover rows for details.\n' ..
        'Count: click to type, -/+ (right-click: 10), right-click it = Max.\n' ..
        'Count also sets how many shields/powder Buy gets. Pull: from bags.\n' ..
        '[Btn] QT button on/off  [Auto] open near NPCs  [Owned] hide owned'})
end

-- Cut colored text to n visible characters (color codes don't count)
local function clip(str, n)
    local out, seen, i = {}, 0, 1
    while i <= #str do
        local code = str:match('^\\cs%(%d+,%d+,%d+%)', i) or str:match('^\\cr', i)
        if code then
            out[#out + 1] = code
            i = i + #code
        else
            if seen >= n then out[#out + 1] = '~' break end
            out[#out + 1] = str:sub(i, i)
            seen = seen + 1
            i = i + 1
        end
    end
    return table.concat(out) .. '\\cr'
end

local function statusText()
    -- Hovering a big set: its full item list
    local i = win.hovered and tonumber(win.hovered:match('^r[a-z]*(%d+)$') or '')
    local hov = i and state.rows[state.scroll + i]
    if hov and hov.detail then return hov.detail end

    local st = qt2Status and qt2Status() or {}
    if st.shopping then
        return GOLD .. 'Buying ' .. (st.shopKind == 'shield' and 'Acheron Shields' or 'Prize Powder') .. '... ' ..
            (st.bought or 0) .. ' so far.\\cr  ' .. DIM .. 'Stop ends it.\\cr'
    end
    if st.looping then
        return GOLD .. 'Looping ' .. (st.current + 1) .. '/' .. st.planned .. ' with ' .. (st.npc or '?') .. '\\cr  ' .. DIM .. 'Stop ends it.\\cr'
    end
    if st.trading then return GOLD .. 'Trading...\\cr' end
    local more = #state.rows > ROWS and (DIM .. '  Scroll: ' .. (state.scroll + 1) .. '-' ..
        math.min(#state.rows, state.scroll + ROWS) .. ' of ' .. #state.rows .. '\\cr') or ''
    return GREEN .. 'Ready\\cr' .. more
end

render = function()
    if not state.open then return end
    by_id.bg.box:size(W, window_h())
    by_id.title.label:text(WHITE .. 'QuickTrade 2\\cr  ' .. DIM .. 'v' .. (_addon and _addon.version or '') .. '\\cr')

    -- NPC line
    if state.npc then
        local far = state.dist and state.dist > TRADE_RANGE
        win:set_text('npc', GOLD .. state.npc .. '\\cr  ' .. (far and (RED .. string.format('%.1f', state.dist) ..
            ' yalms - move within ' .. TRADE_RANGE .. ' to trade') or (DIM .. string.format('%.1f yalms', state.dist or 0))) .. '\\cr')
    else
        win:set_text('npc', DIM .. 'No trade NPC nearby. Walk up to one (Shami, Affi, a Sparks/Unity NPC...).\\cr')
    end

    -- Rows
    local max = math.max(0, #state.rows - ROWS)
    if state.scroll > max then state.scroll = max end
    for i = 1, ROWS do
        local row = state.rows[state.scroll + i]
        local rw, bw = by_id['row' .. i], by_id['rbtn' .. i]
        rw.visible = row ~= nil
        bw.visible = row ~= nil and row.button ~= nil
        if row then
            rw.label:text(row.text or '')
            win:set_color(rw, row.head and C.head or (row.picked and C.active or
                (win.hovered == rw.id and row.pickKI and C.hover or (row.owned and C.owned or (row.note and C.window or C.entry)))))
            if row.button then
                local lit = row.ready
                win:set_text('rbtn' .. i, (lit and GOLD or DIM) .. row.button .. '\\cr')
                win:set_color(bw, win.hovered == bw.id and lit and C.hover or (lit and C.go or C.disabled))
            end
        end
    end

    win:set_text('status', clip(statusText(), ui.chars(W - 2 * PAD, settings.ui.font_size - 1)))

    -- Bar
    if state.typing then
        win:set_text('count', GOLD .. 'Count: ' .. (input.text or '') .. '_\\cr')
        win:set_color(by_id.count, C.focus)
    else
        win:set_text('count', WHITE .. 'Count: \\cr' .. (settings.count > 0 and (GOLD .. settings.count) or (GREEN .. 'Max')) .. '\\cr')
        win:set_color(by_id.count, win.hovered == 'count' and C.hover or C.slot)
    end
    win:set_text('pull', (settings.pull and GOLD or DIM) .. 'Pull ' .. (settings.pull and 'on' or 'off') .. '\\cr')
    win:set_text('auto', (settings.ui.auto_open and GOLD or DIM) .. 'Auto\\cr')
    win:set_text('owned', (settings.ui.hide_owned and DIM .. 'Hidden' or GOLD .. 'Owned') .. '\\cr')
    win:set_text('otbtn', (settings.ui.show_button ~= false and GOLD or DIM) .. 'Btn\\cr')
    for _, id in ipairs({'otbtn', 'auto', 'owned', 'helpbtn', 'close', 'minus', 'plus', 'pull'}) do
        win:set_color(by_id[id], win:hover_color(by_id[id]))
    end
    win:set_color(by_id.all, win.hovered == 'all' and C.hover or C.go)
    win:set_color(by_id.loop, win.hovered == 'loop' and C.hover or C.go)
    win:set_color(by_id.stop, win.hovered == 'stop' and C.hover or C.stop)
    win:apply_visibility()
end

--------------------------------------------------------------------------------------------------
-- Open / close / refresh
--------------------------------------------------------------------------------------------------
function QTUI.refresh()
    local near = nearestNPC()
    state.npc = near and near.name or nil
    state.dist = near and near.d or nil
    if state.npc ~= state.shownNPC then state.scroll = 0; state.shownNPC = state.npc end
    if state.open then
        state.rows = buildRows()
        render()
    end
end

function QTUI.open()
    build()
    state.open = true
    win:open()
    QTUI.refresh()
end

function QTUI.close()
    state.open = false
    state.typing = false
    if input then input:stop() end
    win:close()
end

function QTUI.toggle() if state.open then QTUI.close() else QTUI.open() end end
function QTUI.is_open() return state.open end
function QTUI.state() return state end   -- for tests
function QTUI.settings() return settings end

input = ui.text_input{max = 4,
    on_enter = function(text) state.typing = false; setCount(tonumber(text) or settings.count) end,
    on_cancel = function() state.typing = false; render() end,
    on_change = function(text)
        if text and text:find('%D') then input.text = text:gsub('%D', '') end
        render()
    end}

-- The QT button (snaps beside Hub, EB2 and the others)
local otb = ui.launcher{
    name = 'QT', label = 'QT', default_x = 660,
    pos = function() return settings.ui.button end,
    set_pos = function(p) settings.ui.button = p end,
    enabled = function() return settings.ui.show_button ~= false end,
    on_click = function() QTUI.toggle() end,
    save = save,
}
QTUI.button = otb

function QTUI.button_command(sub)
    sub = (sub or ''):lower()
    if sub == 'reset' then
        otb:reset()
        say('QT button moved back to the end of your button row.')
    else
        settings.ui.show_button = settings.ui.show_button == false
        save()
        otb:refresh()
        say('QT button ' .. (settings.ui.show_button and 'shown.' or 'hidden. //qt2 ui still opens the window; //qt2 button brings it back.'))
    end
end

--------------------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------------------
windower.register_event('mouse', function(kind, x, y, delta, blocked)
    if blocked then return end
    if otb:mouse(kind, x, y, delta) then return true end
    if not state.open then return end
    if state.typing and kind == 1 and not win:inside(x, y) then
        state.typing = false; input:stop(); render()
    end
    return win:mouse(kind, x, y, delta)
end)

windower.register_event('keyboard', function(dik, down)
    if state.open and state.typing then return input:key(dik, down) end
end)

local nextTick = 0
windower.register_event('prerender', function()
    local now = os.clock()
    if now < nextTick then return end
    nextTick = now + 1
    local info = windower.ffxi.get_info()
    if not info or not info.logged_in then return end
    if not state.open and not settings.ui.auto_open then return end
    local before = state.npc
    local near = nearestNPC()
    local name = near and near.name or nil
    -- Auto-open: when you walk up to a trade NPC (not again for the same one until you leave)
    if settings.ui.auto_open and not state.open and name and name ~= state.lastNPC then
        state.lastNPC = name
        QTUI.open()
        return
    end
    state.lastNPC = name
    if state.open then QTUI.refresh() end
end)

windower.register_event('login', function()
    settings = config.load(defaults) -- This character's settings
    otb:refresh()
end)
windower.register_event('logout', function() QTUI.close() end)

if windower.ffxi.get_info().logged_in then otb:refresh() end

return QTUI
