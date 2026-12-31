_addon.name = "QuickTrade 2"
_addon.author = "Valok@Asura"
_addon.version = "3.2.0"
_addon.command = "qt2"

require("tables")
require("coroutine")
packets = require("packets")
res = require("resources")

exampleOnly = false
debug = false
fakeNPC = ""
wantedKeyItem = nil -- //qt2 <item> for <key item>: pick this key item in the menu (next trade only)
itemFilterExact = false -- "=Name": exactly that item or set (the window uses this)
itemFilter = "" -- Set by //qt2 <item name>; only matching items are traded
captureMenus = false -- //qt2 capture: log NPC menu packets to capture.log (for adding menu skips)

textSkipTimer = 5
chatColor = 50 -- 8 pink, 21 gray, 28 light red, 50 yellow, 63 light yellow

maxTradeDistance = 5.5
tradeNPCSearchDistance = 25 -- How far to look for an NPC QT2 trades with (so a closer non-trade NPC isn't picked)

frameTime = 0
player = {}
playerCurrentPosition = {}
playerLastPosition = {}
tradeGroup = {}
npcToTradeTable = {}
itemTable = {}
itemType = ""
itemVerificationComplete = false
currentTradeTargetName = ""
spamEnabled = false
spamReady = false
spamLastItemUsed = ""
lastTradeTargetName = ""
ownedKeyItems = {}
ownedGeasFeteKeyItems = {}
tribulensOrRadialensFound = false
loopGeneration = 0 -- Bumped by every command, so //qt2 stop (or any new command) cancels a loop's next pass
suppressLensReminder = false -- Set while the end-of-loop check refreshes key items
lastTradeKeyItemPool = nil -- keyItemPool of the last item QT2 traded (for the key item menu skip)

-- Trades that can give any one of several key items (picked in the NPC's menu).
-- An item tagged keyItemPool = "<name>" is skipped once every key item in the pool is owned.
KEY_ITEM_POOLS = {
    ZitahT1 = {
        "Aglaophotis Bud", "Angrboda's Necklace", "Cunnast's Talon", "Ferrodon's Scale", "Gestalt's Retina",
        "Gulltop's Shell", "Lydia's Vine", "Revetaur's Horn", "Tangata's Wing", "Vidala's Claw", "Vyala's Prey",
        "Wepwawet's Tooth"
    },
    ZitahT2Incense = {"Brittlis's Ring", "Sandy's Lasher", "Umdhlebi's Flower"},
    ZitahT2Shell = {"Ionos's Webbing", "Kamohoalii's Fin", "Nosoi's Feather"},
    RuaunT1 = {
        "Asida's Gel", "Bia's Glove", "Emputa's Wing", "Khon's Scepter", "Khun's Crown", "Ma's Lance",
        "Met's Ring", "Peirithoos's Hoof", "Ruea's Stone", "Sava Savanovic's Cape", "Tenodera's Scythe",
        "Wasserspeier's Horn"
    },
    ReisenjimaT1 = {
        "Belphegor's Crown", "Crom Dubh's Helm", "Dazzling Dolores's Vine", "Golden Kist's Key",
        "Kabandha's Wing", "Mauve-wristed Gomberry's Knife", "Oryx's Plumage", "Sabotender Royal's Needle",
        "Sang Buaya's Tusk", "Selkit's Pincer", "Taelmoth's Staff", "Zduhac's Talon"
    }
}

-- Key item tiers for the end-of-loop check: each NPC's key items are reported one line per tier.
-- Pools give their tier to every key item in them.
KEY_ITEM_TIER_ORDER = {"Tier 1", "Tier 2", "Tier 3", "Tier 1 HELM", "Tier 2 HELM", "HELM", "Ark Angels", "Heavenly Beasts", "Kirin"}
KEY_ITEM_TIERS = {}
local function setTier(tier, names)
    for _, name in ipairs(names) do
        KEY_ITEM_TIERS[name] = tier
    end
end
-- Escha - Zi'Tah (Affi)
setTier("Tier 1", {"ZitahT1"})
setTier("Tier 2", {"ZitahT2Incense", "ZitahT2Shell"})
setTier("Tier 3", {"Fleetstalker's Claw", "Shockmaw's Blubber", "Urmahlullu's Armor"})
setTier("Tier 1 HELM", {"Coven's Dust", "Blazewing's Pincer", "Pazuzu's Blade Hilt"})
setTier("Tier 2 HELM", {"Wrathare's Carrot"})
-- Escha - Ru'Aun (Dremi)
setTier("Tier 1", {"RuaunT1"})
setTier("Tier 2", {"Amymone's Tooth", "Hanbi's Nail", "Kammavaca's Binding", "Naphula's Bracelet", "Palila's Talon", "Yilan's Scale"})
setTier("Tier 3", {"Duke Vepar's Signet", "Pakecet's Blubber", "Vir'ava's Stalk"})
setTier("Ark Angels", {"Ark Angel EV's Sash", "Ark Angel GK's Bangle", "Ark Angel HM's Coat", "Ark Angel MR's Buckle", "Ark Angel TT's Necklace"})
setTier("Heavenly Beasts", {"Byakko's Pride", "Genbu's Honor", "Suzaku's Benefaction", "Seiryu's Nobility"})
setTier("Kirin", {"Kirin's Fervor"})
-- Reisenjima (Shiftrix)
setTier("Tier 1", {"ReisenjimaT1"})
setTier("Tier 2", {"Bashmu's Trinket", "Gajasimha's Mane", "Ironside's Maul", "Old Shuck's Tuft", "Sarsaok's Hoard", "Strophadia's Pearl"})
setTier("Tier 3", {"Maju's Claw", "Neak's Treasure", "Yakshi's Scroll"})
setTier("HELM", {"Albumen's Flower", "Erinys's Beak", "Onychophora's Soil", "Schah's Gambit", "Teles's Hymn", "Vinipata's Blade", "Zerde's Cup"})

function ownsKeyItem(name)
    for i = 1, #ownedGeasFeteKeyItems do
        if ownedGeasFeteKeyItems[i].name:lower() == name:lower() then
            return true
        end
    end
    return false
end

-- After a loop: check every key item this NPC can give (not just the ones this loop traded for)
-- and say which, if any, are still missing.
function reportLoopKeyItems(npcName)
    local ok, err = pcall(checkNPCKeyItems, npcName)
    if not ok then
        windower.add_to_chat(167, _addon.name .. ": Key item check failed: " .. tostring(err))
    end
end

function checkNPCKeyItems(npcName)
    if not npcName or npcName == "" then
        return
    end
    -- Every key item this NPC can give, grouped by tier
    local byTier, seen, zoneName = {}, {}, nil
    local function add(tier, name)
        if not seen[name] then
            seen[name] = true
            byTier[tier] = byTier[tier] or {}
            table.insert(byTier[tier], name)
        end
    end
    for _, tradeTable in pairs(tradeGroup) do
        local servesNPC = false
        for _, npc in ipairs(tradeTable.NPC or {}) do
            if npc.name == npcName then
                servesNPC = true
            end
        end
        if servesNPC then
            zoneName = zoneName or tradeTable.keyItemZone
            for _, entry in ipairs(tradeTable) do
                if entry.keyItemPool and KEY_ITEM_POOLS[entry.keyItemPool] then
                    for _, name in ipairs(KEY_ITEM_POOLS[entry.keyItemPool]) do
                        add(KEY_ITEM_TIERS[entry.keyItemPool] or "Other", name)
                    end
                end
                if entry.keyItem then
                    add(KEY_ITEM_TIERS[entry.keyItem] or "Other", entry.keyItem)
                end
            end
        end
    end
    if not next(byTier) then
        return -- This NPC doesn't give key items
    end
    suppressLensReminder = true
    getGeasFeteKeyItems()
    suppressLensReminder = false

    local prefix = _addon.name .. ": " .. (zoneName and (zoneName .. " ") or "")
    local function report(label, names)
        local missing = {}
        for _, name in ipairs(names) do
            if not ownsKeyItem(name) then
                table.insert(missing, name)
            end
        end
        if #names == 1 then
            windower.add_to_chat(chatColor, prefix .. label .. ": " .. names[1] .. (#missing == 0 and " obtained." or " still missing."))
        elseif #missing == 0 then
            windower.add_to_chat(chatColor, prefix .. label .. ": all " .. #names .. " key item" .. (#names == 1 and "" or "s") .. " obtained.")
        else
            windower.add_to_chat(chatColor, prefix .. label .. ": " .. #missing .. " of " .. #names .. " still missing: " .. table.concat(missing, ", ") .. ".")
        end
    end

    for _, tier in ipairs(KEY_ITEM_TIER_ORDER) do
        if byTier[tier] then
            report(tier, byTier[tier])
        end
    end
    if byTier["Other"] then
        report("Other", byTier["Other"])
    end
end

function keyItemPoolComplete(poolName)
    local pool = KEY_ITEM_POOLS[poolName]
    if not pool then
        return false
    end
    for _, name in ipairs(pool) do
        if not ownsKeyItem(name) then
            return false
        end
    end
    return true
end

tripleQuestionmarkNotificationTime = 0
tripleQuestionmarkAlert = false -- Toggle with //qt2 alert
alertSound = windower.addon_path .. "alert.wav" -- Optional: drop a .wav named alert.wav in the qt2 folder

status_TradeExpected = false
status_TradeInProgress = false
autoConfirmReclaimer = true -- Auto-confirm A.M.A.N. Reclaimer and Temenos Furnace, auto-pick Shiftrix key items (//qt2 autoconfirm)

function reset()
    status_TradeExpected = false
    status_TradeInProgress = false

    loops = {}
    loops.allowed = false
    loops.requested = false
    loops.current = 0
    loops.numberRequestedByUser = 0
    loops.calculated = 0
    loops.calculationComplete = false
    loops.uniqueTrades = 0
    --loops.initiated = false

    itemType = ""

    pullEnabled = false

    spamEnabled = false
    spamLastItemUsed = ""
end

windower.register_event(
    "load",
    function()
        if windower.ffxi.get_info().logged_in then
            if not itemVerificationComplete then
                verifyAndCreateItemData()
                reset()
            end
        end
    end
)

windower.register_event(
    "login",
    function()
        if not itemVerificationComplete then
            verifyAndCreateItemData()
            reset()
        end
    end
)

windower.register_event(
    "addon command",
    function(...)
        local wasLooping = loops and loops.allowed and loops.current or nil
        loopGeneration = loopGeneration + 1 -- Any command cancels a loop's next pass
        reset()
        itemFilter = ""
        itemFilterExact = false
        wantedKeyItem = nil

        if arg[1] and (arg[1]:lower() == "help" or arg[1] == "?") then
            printHelp()
            return
        elseif arg[1] and (arg[1]:lower() == "ui" or arg[1]:lower() == "window") then
            if QTUI then QTUI.toggle() end
            return
        elseif arg[1] and arg[1]:lower() == "button" then
            if QTUI then QTUI.button_command(arg[2]) end
            return
        elseif arg[1] and arg[1]:lower() == "xyz" then
            local zone = res.zones[windower.ffxi.get_info().zone].name
            local target = windower.ffxi.get_mob_by_target("t")

            if target and zone then
                print(
                    string.format(
                        _addon.name ..
                            ": Detected coordinates for " .. target.name .. ': Zone: "%s", X: %s, Y: %s, Z: %s',
                        zone,
                        string.format("%.2f", target.x),
                        string.format("%.2f", target.y),
                        string.format("%.2f", target.z)
                    )
                )
                windower.copy_to_clipboard(
                    '{name = "' ..
                        target.name ..
                            '", zone = "' ..
                                zone ..
                                    '", x = ' ..
                                        string.format("%.2f", target.x) ..
                                            ", y = " ..
                                                string.format("%.2f", target.y) ..
                                                    ", z = " .. string.format("%.2f", target.z) .. "},"
                )
            else
                print(_addon.name .. ": Error obtaining target or zone information.")
            end

            return
        elseif arg[1] and arg[1]:lower() == "ex" then
            exampleOnly = not exampleOnly

            if exampleOnly then
                print(
                    _addon.name ..
                        ": Example mode enabled. " ..
                            _addon.name ..
                                " will not trade items. It will only show the command to be used in the console."
                )
            else
                print(_addon.name .. ": Example mode disabled. " .. _addon.name .. " will now trade items.")
            end

            return
        elseif arg[1] and arg[1]:lower() == "spam" then
            if arg[2] and arg[2] ~= "" then
                table.remove(arg, 1)
                spamEnabled = true
                reset()
                spamItemUse(L(arg):concat(" "))
            else
                spamEnabled = false
                print(_addon.name .. ": Spam disabled.")
            end

            return
        elseif arg[1] and arg[1]:lower() == "fake" and arg[2] and arg[2]:lower() ~= "" then
            fakeNPC = arg[2]

            if fakeNPC ~= "" then
                print(
                    _addon.name ..
                        ": Now assuming the player is targetting and trading with the NPC " ..
                            fakeNPC .. ". For testing purposes only, trading disabled."
                )
                exampleOnly = true
            else
                print(_addon.name .. ": No fake NPC currently in use. Trading enabled.")
                exampleOnly = false
            end

            return
        elseif arg[1] and arg[1]:lower() == "shield" then
            startShop("shield", tonumber(arg[2]))
            return
        elseif arg[1] and arg[1]:lower() == "powder" then
            startShop("powder", tonumber(arg[2]))
            return
        elseif arg[1] and arg[1]:lower() == "stop" then
            stopShop()
            if wasLooping then
                windower.add_to_chat(chatColor, _addon.name .. ": Loop stopped after " .. wasLooping .. " trade" .. (wasLooping == 1 and "" or "s") .. ".")
            end
            return
        elseif arg[1] and arg[1]:lower() == "capture" then
            captureMenus = not captureMenus
            if captureMenus then
                print(_addon.name .. ": Menu capture ON. Trade to the NPC by hand and finish the menu, then //qt2 capture again.")
                print(_addon.name .. ": Packets are logged to " .. windower.addon_path .. "capture.log")
            else
                print(_addon.name .. ": Menu capture OFF")
            end
            return
        elseif arg[1] and arg[1]:lower() == "alert" then
            tripleQuestionmarkAlert = not tripleQuestionmarkAlert
            print(_addon.name .. ": Abyssea ??? spawn alert " .. (tripleQuestionmarkAlert and "ENABLED" or "DISABLED"))
            return
        elseif arg[1] and arg[1]:lower() == "autoconfirm" then
            autoConfirmReclaimer = not autoConfirmReclaimer
            if autoConfirmReclaimer then
                print(_addon.name .. ": Auto-confirm for A.M.A.N. Reclaimer and Temenos Furnace ENABLED")
            else
                print(_addon.name .. ": Auto-confirm for A.M.A.N. Reclaimer and Temenos Furnace DISABLED")
            end
            return
        end

        parseTradeArgs(arg)

        if not status_TradeInProgress then
            doTheThing()
        else
            print(_addon.name .. ": Trade in progress. Please wait until it is complete and try again")
        end
    end
)

-- Reads trade options in any order: loop [#], pull, and an optional item name.
-- Examples: //qt2 loop | //qt2 "Fire Crystal" loop | //qt2 loop 3 pull Fire Crystal
function parseTradeArgs(args)
    local words = {}
    local i = 1

    while args[i] do
        local word = args[i]
        local lower = word:lower()

        if lower == "for" and args[i + 1] then
            -- Everything after "for" names the key item to pick in the NPC's menu
            local rest = {}
            for j = i + 1, #args do rest[#rest + 1] = args[j] end
            wantedKeyItem = table.concat(rest, " "):gsub('^"(.*)"$', "%1")
            break
        elseif lower == "loop" then
            loops.requested = true
            if args[i + 1] and tonumber(args[i + 1]) then
                loops.numberRequestedByUser = tonumber(args[i + 1])
                i = i + 1
            end
        elseif lower == "pull" then
            pullEnabled = true
        else
            table.insert(words, word)
        end

        i = i + 1
    end

    if #words > 0 then
        itemFilter = table.concat(words, " "):gsub('^"(.*)"$', "%1")
        -- "=Name" (used by the window): exactly that item, or exactly that set
        itemFilterExact = itemFilter:sub(1, 1) == "="
        if itemFilterExact then
            itemFilter = itemFilter:sub(2)
            windower.add_to_chat(chatColor, _addon.name .. ': Trading ' .. itemFilter)
        else
            windower.add_to_chat(chatColor, _addon.name .. ': Only trading items matching "' .. itemFilter .. '"')
        end
    end
end

function matchesItemFilter(entry)
    if itemFilter == "" then
        return true
    end

    if itemFilterExact then
        local f = itemFilter:lower()
        if entry.group then
            return entry.group:lower() == f
        end
        return (entry.item and entry.item:lower() == f) or (entry.itemByUser and entry.itemByUser:lower() == f) or false
    end

    local filter = itemFilter:lower()
    for _, name in ipairs({entry.item, entry.fullName, entry.itemByUser, entry.group}) do
        if type(name) == "string" and name:lower():find(filter, 1, true) then
            return true
        end
    end

    return false
end

-- Returns a copy of a trade list keeping only entries that match itemFilter.
-- A matching item keeps its whole group so set trades (Geas Fete etc.) still work.
function filterTradeList(list)
    if itemFilter == "" then
        -- Items tagged explicitOnly (gear you may want to keep) are only traded when named
        local hasExplicit = false
        for i = 1, #list do
            if list[i].explicitOnly then
                hasExplicit = true
                break
            end
        end
        if not hasExplicit then
            return list
        end
        local kept = {NPC = list.NPC}
        for i = 1, #list do
            if not list[i].explicitOnly then
                table.insert(kept, list[i])
            end
        end
        return kept
    end

    local keepGroups = {}
    for i = 1, #list do
        if list[i].group and matchesItemFilter(list[i]) then
            keepGroups[list[i].group] = true
        end
    end

    local filtered = {NPC = list.NPC}
    for i = 1, #list do
        if matchesItemFilter(list[i]) or (list[i].group and keepGroups[list[i].group]) then
            table.insert(filtered, list[i])
        end
    end

    return filtered
end

function printHelp()
    local lines = {
        "Commands (target the NPC first):",
        "  //qt2  - trade everything this NPC accepts",
        "  //qt2 <item name>  - trade only that item (partial names work, e.g. //qt2 fire crystal)",
        "  //qt2 [item] loop [#]  - repeat the trade (optionally # times)",
        "  //qt2 [item] pull  - pull items from satchel/sack/case first (needs Itemizer)",
        "  //qt2 ex  - example mode: show the trade command without trading",
        "  //qt2 spam <item>  - use an item repeatedly; //qt2 spam to stop",
        "  //qt2 autoconfirm  - toggle auto-confirm (A.M.A.N. Reclaimer, Temenos Furnace)",
        "  //qt2 alert  - toggle the Abyssea ??? spawn alert",
        "  //qt2 xyz  - copy the target's coordinates to the clipboard",
        "  //qt2 shield [#]  - buy Acheron Shields from the Sparks NPC (no menu) until inventory is full or sparks run out, or # of them",
        "  //qt2 powder [#]  - buy Prize Powder from the Unity NPC (no menu): fills your inventory, or buys #",
        "  //qt2 stop  - stop a loop, or stop buying shields/powder",
        "  //qt2 ui  - open or close the window (or click the QT button)",
        "  //qt2 button [reset]  - show/hide the QT button, or move it back to your button row",
        "  //qt2 capture  - log NPC menu packets to capture.log (for adding menu skips)",
        "  //qt2 help  - show this list"
    }
    for _, line in ipairs(lines) do
        windower.add_to_chat(chatColor, _addon.name .. ": " .. line)
    end
end

function doTheThing()
    if not itemVerificationComplete then
        verifyAndCreateItemData()
    end

    if not itemVerificationComplete then
        print(_addon.name .. ": Addon disabled due to error in data. Fix data and reload")
        return
    else
        verifyNPCAndGetTrades()

        if itemType ~= "" then
            calculateAndTrade()
        else
            if currentTradeTargetName == "" then
                print(_addon.name .. ": No target selected")
            end
        end
    end
end

function spamItemUse(itemName)
    local _inventory = windower.ffxi.get_items("inventory")
    if not _inventory then
        print(_addon.name .. ": Could not load inventory")
        return
    end
    local itemFound = false
    local itemID = 0

    for i = 1, #_inventory do
        if _inventory[i].id > 0 and res.items[_inventory[i].id].en:lower() == itemName:lower() then
            itemID = _inventory[i].id
            itemFound = true
            break
        end
    end

    if playerMoved() then
        return
    end

    if itemFound then
        if exampleOnly then
            print(_addon.name .. ': Command: input /item "' .. itemName .. '" <me>')
            spamEnabled = false
        else
            windower.send_command('input /item "' .. itemName .. '" <me>')
            spamLastItemUsed = itemName
            spamEnabled = true
        end
    else
        windower.add_to_chat(chatColor, _addon.name .. ': No "' .. itemName .. '" remaining in inventory')
        spamEnabled = false
    end
end

function playerMoved()
    local me = windower.ffxi.get_mob_by_target("me")
    if not me then -- Zoning or not fully loaded; treat as movement so nothing fires mid-zone
        playerCurrentPosition = {}
        playerLastPosition = {}
        reset()
        return true
    end

    playerCurrentPosition = {
        [1] = me.x,
        [2] = me.y
    }

    if
        #playerLastPosition ~= 0 and
            (playerLastPosition[1] ~= playerCurrentPosition[1] or playerLastPosition[2] ~= playerCurrentPosition[2])
     then
        if debug then
            print(_addon.name .. ": Movement detected. Cancelling.")
        end
        playerCurrentPosition = {}
        playerLastPosition = {}
        reset()
        return true
    else
        playerLastPosition = playerCurrentPosition
        return false
    end
end

function verifyAndCreateItemData() -- Determine the ID, Max Stacksize, and trading name of each item
    local startTime = os.clock()
    print(_addon.name .. ": Verifying provided item lists against Windower data...")

    local userSpecifiedItems = 0
    local matchedItems = 0
    local matchFound = false
    local unmatchedItems = {}
    local partialMatches = 0

    local resourceItemsCheckedForItem = 0
    local resourceItemsCheckedTotal = 0

    local foundItemsTable = {} -- Used to prevent scanning res.items for duplicates. Will this save loading time?
    local duplicateFound = false -- Used to prevent scanning res.items for duplicates. Will this save loading time?

    for k, unused in pairs(tradeGroup) do -- Iterate through each "standalone" table in tradeGroup. For example, tradeGroup.Seals is "standalone," but tradeGroups.Seals.NPC is not
        for i = 1, #tradeGroup[k] do -- Iterate through each item in the "standalone" table
            userSpecifiedItems = userSpecifiedItems + 1
            --print('Checking:', dump(tradeGroup[k][i].item))

            duplicateFound = false -- Used to prevent scanning res.items for duplicates. Will this save loading time? This block feels stupid, but it did save .2 seconds on a 235-item scan. Roughly .11s per 100,000 scans
            for o = 1, #foundItemsTable do
                if tradeGroup[k][i].item == foundItemsTable[o].item and not tradeGroup[k][i].partialMatch then
                    duplicateFound = true
                    matchedItems = matchedItems + 1
                    tradeGroup[k][i].id = foundItemsTable[o].id
                    tradeGroup[k][i].maxStackSize = foundItemsTable[o].maxStackSize
                    tradeGroup[k][i].fullName = foundItemsTable[o].fullName
                    break
                end
            end

            if not duplicateFound then
                for key in pairs(res.items) do
                    matchFound = false

                    if res.items[key] then
                        resourceItemsCheckedForItem = resourceItemsCheckedForItem + 1
                        if
                            tradeGroup[k][i].item and
                                (res.items[key].en:lower() == tradeGroup[k][i].item:lower() or
                                    res.items[key].enl:lower() == tradeGroup[k][i].item:lower())
                         then -- Check that the item matches one of the two names in items.lua
                            --if debug then print('Match Found', tradeGroup[k][i].item) end

                            matchedItems = matchedItems + 1
                            tradeGroup[k][i].id = res.items[key].id
                            tradeGroup[k][i].maxStackSize = res.items[key].stack
                            tradeGroup[k][i].fullName = res.items[key].enl

                            matchFound = true
                            break
                        elseif tradeGroup[k][i].partialMatch and not tradeGroup[k][i].matched then
                            print(_addon.name .. ": Partial Match Found:", tradeGroup[k][i].item)
                            tradeGroup[k][i].id = 0
                            tradeGroup[k][i].maxStackSize = 0
                            tradeGroup[k][i].fullName = ""
                            tradeGroup[k][i].matched = false
                            matchFound = true
                            partialMatches = partialMatches + 1
                            break
                        end
                    end
                end
            end

            if not tradeGroup[k][i].item or not matchFound then
                table.insert(unmatchedItems, dump(tradeGroup[k][i]))
            else
                tradeGroup[k][i].count = 0
                tradeGroup[k][i].groupReady = false
                table.insert(
                    foundItemsTable,
                    #foundItemsTable + 1,
                    {
                        ["item"] = tradeGroup[k][i].item,
                        ["id"] = tradeGroup[k][i].id,
                        ["maxStackSize"] = tradeGroup[k][i].maxStackSize,
                        ["fullName"] = tradeGroup[k][i].fullName
                    }
                )
            end

            resourceItemsCheckedTotal = resourceItemsCheckedTotal + resourceItemsCheckedForItem
            --if debug then print(resourceItemsCheckedForItem, resourceItemsCheckedTotal, tradeGroup[k][i].item) end
            resourceItemsCheckedForItem = 0
        end
    end

    if #unmatchedItems > 0 then
        local unmatchedItemsString = ""

        for i = 1, #unmatchedItems - 1 do
            unmatchedItemsString = unmatchedItemsString .. unmatchedItems[i] .. ", "
        end

        unmatchedItemsString = unmatchedItemsString .. unmatchedItems[#unmatchedItems]
        print(_addon.name .. ": " .. matchedItems .. " / " .. userSpecifiedItems .. " items matched.")
        print(
            _addon.name ..
                ": " ..
                    _addon.name ..
                        " disabled. No matches for the following items. Edit or remove these entries and reload the addon. : " ..
                            unmatchedItemsString
        )
        itemVerificationComplete = false
    else
        print(
            _addon.name ..
                ": " ..
                    matchedItems ..
                        " / " ..
                            userSpecifiedItems ..
                                " matches, " ..
                                    partialMatches ..
                                        " partial " ..
                                            (partialMatches == 1 and "match" or "matches") ..
                                                " also accepted. Quicktrade is ready."
        )
        itemVerificationComplete = true
        if debug then
            print("resourceItemsChecked Total", resourceItemsCheckedTotal)
        end
        if debug then
            print("Time to verify items:", math.round(os.clock() - startTime, 3) .. "s")
        end
    end
end

function isKnownTradeTarget(name)
    for _, group in pairs(tradeGroup) do
        for i = 1, #group.NPC do
            if group.NPC[i].name == name then
                return true
            end
        end
    end
    return false
end

function verifyNPCAndGetTrades() -- Check the currently target, or target the nearest NPC, verify they have trades configures, define the itemType, and build the itemTable
    local target = windower.ffxi.get_mob_by_target("t")
    currentTradeTargetName = ""

    -- QT2 doesn't need a target: it finds the trade NPC by name and passes the name to TradeNPC.
    -- While looping, stay on the loop's NPC.
    if loops.allowed and loops.npcName and fakeNPC == "" then
        target = findMobByName(loops.npcName, tradeNPCSearchDistance)
        if not target then
            windower.add_to_chat(chatColor, _addon.name .. ": Loop stopped after " .. loops.current .. " trade" .. (loops.current == 1 and "" or "s") .. ": " .. loops.npcName .. " is no longer nearby.")
            reset()
            return
        end
    end

    -- Not targeting an NPC QT2 trades with: use the nearest one it does (e.g. Dremi, not the Register of Deeds next to it)
    if fakeNPC == "" and (not target or not isKnownTradeTarget(target.name)) then
        local name = nearestTradeNPCName(tradeNPCSearchDistance)
        if name then
            target = findMobByName(name, tradeNPCSearchDistance)
        end
    end

    if fakeNPC == "" and (not target or not (isKnownTradeTarget(target.name) or (target.is_npc and target.spawn_type == 2))) then
        local inAbyssea = res.zones[windower.ffxi.get_info().zone].name:startswith("Abyssea")
        if not (inAbyssea and targetQuestionMark()) then
            windower.send_command("input /targetnpc")
        end
        coroutine.sleep(0.5)
        target = windower.ffxi.get_mob_by_target("t")

        if not target then
            windower.add_to_chat(chatColor, _addon.name .. ": No Target Detected")
            return
        end
    elseif fakeNPC ~= "" then
        target = {}
        target.name = fakeNPC
    end

    currentTradeTargetName = target.name
    itemType = "" -- Always look up this target's own trades (never reuse the last NPC's list)

    -- Determine which item table to use to scan inventory
    player = windower.ffxi.get_mob_by_target("me")
    local zone = res.zones[windower.ffxi.get_info().zone].name
    local distanceToCoordinates = 100

    for tradeType, tradeNPCs in pairs(tradeGroup) do
        for i = 1, #tradeGroup[tradeType].NPC do
            if target.name == tradeGroup[tradeType].NPC[i].name then
                if debug then
                    print("Target is either a match, or fakeNPC is set")
                end

                if tradeGroup[tradeType].NPC[i].zone then
                    if debug then
                        print("Zone Specified:", tradeGroup[tradeType].NPC[i].zone, "Player Zone:", zone)
                    end

                    if
                        tradeGroup[tradeType].NPC[i].x and tradeGroup[tradeType].NPC[i].y and
                            tradeGroup[tradeType].NPC[i].z and
                            tradeGroup[tradeType].NPC[i].zone == zone
                     then
                        if debug then
                            print("Checking precise NPC coordinates")
                        end
                        if fakeNPC ~= "" then
                            distanceToCoordinates = 1
                        else
                            distanceToCoordinates =
                                ((tradeGroup[tradeType].NPC[i].x - player.x) ^ 2 +
                                (tradeGroup[tradeType].NPC[i].y - player.y) ^ 2 +
                                (tradeGroup[tradeType].NPC[i].z - player.z) ^ 2):sqrt()
                        end

                        if debug then
                            print("distance", math.round(distanceToCoordinates, 2))
                        end

                        if distanceToCoordinates <= 30 then -- maxTradeDistance then -- Possibly need to accept a reasonable distance and set the itemTable and itemType, then later see if it's within trading distance
                            --itemTable = table.copy(tradeGroup[tradeType])
                            itemType = tradeType
                        end
                    elseif tradeGroup[tradeType].NPC[i].zone == zone then
                        if debug then
                            print("Checking NPC zone")
                        end
                        --itemTable = table.copy(tradeGroup[tradeType])
                        itemType = tradeType
                    end
                else
                    --itemTable = table.copy(tradeGroup[tradeType])
                    itemType = tradeType
                end
            end

            if itemType ~= "" then
                break
            end
        end

        if itemType ~= "" then
            break
        end
    end

    if itemType:startswith("GeasFete") then
        getGeasFeteKeyItems()
    end

    if debug then
        print("verifyNPCAndGetTrades() results:", target.name, "Trade: " .. itemType)
    end

    if itemType == "" then
        windower.add_to_chat(chatColor, _addon.name .. ": " .. target.name .. " is not configured for trade.")
    else
        if fakeNPC == "" and target.distance:sqrt() > maxTradeDistance then -- 5.5 Yalms, according to DistancePlus
            if debug then
                print(_addon.name .. ": " .. target.name .. " is too far away")
            end
            windower.add_to_chat(chatColor, _addon.name .. ": " .. target.name .. " is too far away (" .. string.format("%.1f", target.distance:sqrt()) .. " yalms; trades need " .. maxTradeDistance .. "). Move closer and try again.")
            reset()
            return
        end

        if loops.allowed or loops.requested then
            calculateAndTrade()
        end
    end
end

function calculateAndTrade() -- Scan inventory, calculate possible trades, and build the TradeNPC command
    local bags = {
        "satchel",
        "sack",
        "case",
        "wardrobe",
        "wardrobe2",
        "wardrobe3",
        "wardrobe4",
        "safe",
        "safe2",
        "storage",
        "locker",
        "inventory"
    }
    local bagItems = {}

    local tradeList = filterTradeList(tradeGroup[itemType])

    if itemFilter ~= "" and #tradeList == 0 then
        windower.add_to_chat(chatColor, _addon.name .. ': ' .. currentTradeTargetName .. ' does not take anything matching "' .. itemFilter .. '". Nothing traded.')
        reset()
        return
    end

    local tempTableInventory = table.copy(tradeList)
    local tempTableMoogleOnly = table.copy(tradeList)
    local tempTableAnywhere = table.copy(tradeList)

    local availableItems = 0
    local inaccessibleItems = 0
    local inventoryItems = 0
    local inventorySlotsOpen = windower.ffxi.get_bag_info(0).max - windower.ffxi.get_bag_info(0).count

    -- Variables to check for tags in the item lists.  max, exact, etc.
    local groups = {}
    local groupPreviouslyFound = false
    local keyItemNeeded = true

    for b = 1, #bags do
        bagItems = windower.ffxi.get_items(bags[b])

        if bagItems then
            for itemNumber = 1, #tradeList do
                if tempTableInventory[itemNumber].group and #groups == 0 then -- Checks tag: group    Only runs if the groups table hasn't been built
                    if debug then
                        print("Adding First Group", tempTableInventory[itemNumber].group)
                    end
                    table.insert(groups, {["name"] = tempTableInventory[itemNumber].group, ["keyItem"] = tempTableInventory[itemNumber].keyItem, ["complete"] = false}) -- Add the first group. Allows the loops below to function

                    for x = 1, #tempTableInventory do -- When the first item is found that has a group specified, scan items to determine other groups and place them in the table
                        if tempTableInventory[x].group then
                            groupPreviouslyFound = false

                            for groupNum = 1, #groups do
                                if groups[groupNum].name == tempTableInventory[x].group then
                                    groupPreviouslyFound = true
                                    break
                                end
                            end

                            if not groupPreviouslyFound then
                                if debug then
                                    print("Adding Group", tempTableInventory[x].group)
                                end
                                table.insert(
                                    groups,
                                    #groups + 1,
                                    {["name"] = tempTableInventory[x].group, ["keyItem"] = tempTableInventory[x].keyItem, ["complete"] = false}
                                ) -- Complete is check later, and is set to 'true' if all item requirements are met.
                            end
                        end
                    end

                    if debug then
                        print("Groups:", #groups)
                    end
                end

                for bagItem = 1, #bagItems do
                    if
                        bags[b] == "inventory" and tempTableInventory[itemNumber].partialMatch and
                            not tradeList[itemNumber].matched and
                            tradeList[itemNumber].id == 0 and
                            bagItems[bagItem].id > 0 and
                            string.find(
                                res.items[bagItems[bagItem].id].enl:lower(),
                                tempTableInventory[itemNumber].item:lower()
                            )
                     then
                        print(
                            _addon.name .. ": " .. tempTableInventory[itemNumber].item,
                            "is possibly:",
                            res.items[bagItems[bagItem].id].enl:lower()
                        )

                        tradeList[itemNumber].matched = true
                        tradeList[itemNumber].itemByUser = tostring(tradeList[itemNumber].item) -- Creates a new field that will be used to reset the item name to what the user provided
                        tradeList[itemNumber].item = res.items[bagItems[bagItem].id].en

                        tradeList[itemNumber].id = bagItems[bagItem].id
                        tradeList[itemNumber].maxStackSize = res.items[bagItems[bagItem].id].stack
                        tradeList[itemNumber].fullName = res.items[bagItems[bagItem].id].enl
                        tradeList[itemNumber].count = 0
                        tradeList[itemNumber].groupReady = false

                        verifyNPCAndGetTrades()
                        --calculateAndTrade()
                        --doTheThing()
                        return
                    end

                    if bagItems[bagItem].id > 0 and bagItems[bagItem].id == tradeList[itemNumber].id then
                        -- Skip items you no longer need (key item owned, pool complete, wrong zone) in every bag,
                        -- so the satchel and Mog House counts only include items you could still trade

                        if tempTableInventory[itemNumber].keyItem ~= nil then -- Skip the item if the key item is specified and the player already has it
                            keyItemNeeded = true

                            for i = 1, #ownedGeasFeteKeyItems do
                                if tempTableInventory[itemNumber].keyItem:lower() == ownedGeasFeteKeyItems[i].name:lower() then
                                    keyItemNeeded = false
                                    break
                                end
                            end

                            if not keyItemNeeded then
                                if debug then
                                    print(
                                        "Key item " ..
                                            tempTableInventory[itemNumber].keyItem ..
                                                " already in possession. Skipping item"
                                    )
                                end
                                break
                            end
                        end

                        if tempTableInventory[itemNumber].keyItemPool and keyItemPoolComplete(tempTableInventory[itemNumber].keyItemPool) then
                            if debug then
                                print("All " .. tempTableInventory[itemNumber].keyItemPool .. " key items owned. Skipping item")
                            end
                            break
                        end

                        if
                            tempTableInventory[itemNumber].zone and
                                res.zones[windower.ffxi.get_info().zone].name ~= tempTableInventory[itemNumber].zone
                         then
                            if debug then
                                print(
                                    "Excluding :" ..
                                        tempTableInventory[itemNumber].item ..
                                            ". It is intended for zone: " .. tempTableInventory[itemNumber].zone
                                )
                            end
                            break
                        end

                        if bags[b] == "inventory" then
                            tempTableInventory[itemNumber].count =
                                tempTableInventory[itemNumber].count + bagItems[bagItem].count
                            inventoryItems = inventoryItems + bagItems[bagItem].count
                            if debug then
                                print(
                                    tempTableInventory[itemNumber].item .. " in Inventory:",
                                    bagItems[bagItem].count,
                                    "Total Inventory Count:",
                                    inventoryItems
                                )
                            end
                        elseif T({"safe", "safe2", "storage", "locker"}):contains(bags[b]) then
                            tempTableMoogleOnly[itemNumber].count =
                                tempTableMoogleOnly[itemNumber].count + bagItems[bagItem].count
                            inaccessibleItems = inaccessibleItems + bagItems[bagItem].count
                            if debug then
                                print(
                                    tempTableMoogleOnly[itemNumber].item .. " in Mog House:",
                                    bagItems[bagItem].count,
                                    "Total Mog House Count:",
                                    inaccessibleItems
                                )
                            end
                        else
                            tempTableAnywhere[itemNumber].count =
                                tempTableAnywhere[itemNumber].count + bagItems[bagItem].count
                            availableItems = availableItems + bagItems[bagItem].count
                            if debug then
                                print(
                                    tempTableAnywhere[itemNumber].item .. " in Available Storage:",
                                    bagItems[bagItem].count,
                                    "Total Available Count:",
                                    availableItems
                                )
                            end
                        end
                    end
                end
            end
        else
            print(_addon.name .. ": Unable to Scan: " .. bags[b])
        end
    end

    local currentItemsAccountedFor = 0
    local currentItemOriginalTotal = 0
    local tradeSlotsAvailable = 8
    local inventoryStacks = 0
    local tradeCommand = "tradenpc"
    local tradePool = nil -- keyItemPool of the item being traded, for the menu skip
    local commandComplete = false
    local groupReady = true
    local keyItemOwned = false
    local totalItemsInTrade = 0
    local pullCount = 0
    local pullCountTotal = 0
    local itemsPulled = false
    local uniqueTradeAccountedFor = false

    for i = 1, #groups do -- Go through any groups and see if one is complete. Will trade only the items specified in the first complete group
        if debug then
            print("Scanning Group:", groups[i].name)
        end
        groupReady = true
        keyItemOwned = false

        for o = 1, #tempTableInventory do
            if tempTableInventory[o].group and tempTableInventory[o].group == groups[i].name then
                if debug then
                    print("Checking Group :", tempTableInventory[o].group)
                end

                if tempTableInventory[o].count < (tempTableInventory[o].exact or 1) then
                    if debug then
                        print("Trade Not Ready:", tempTableInventory[o].item)
                    end
                    groupReady = false
                    break
                end
            end
        end

        if groupReady then
            for o = 1, #ownedGeasFeteKeyItems do
                if groups[i].keyItem and ownedGeasFeteKeyItems[o].name:lower() == groups[i].keyItem:lower() then
                    if debug then
                        print("Key Item: " .. groups[i].keyItem .. " already in possession. Ignoring trade.")
                    end
                    keyItemOwned = true
                end
            end

            if not keyItemOwned then
                if debug then
                    print("Group: " .. groups[i].name .. " is ready to trade")
                end

                -- Loop calculation: count every complete set in inventory, not just this one.
                -- A set with a key item can only be traded once (the key item can't be held twice).
                -- Sets that share items may be over-counted; the loop then ends with "nothing left to trade".
                if loops.requested and not loops.calculationComplete then
                    local total = 0
                    for g = 1, #groups do
                        local sets = math.huge
                        for o = 1, #tempTableInventory do
                            if tempTableInventory[o].group == groups[g].name then
                                sets = math.min(sets, math.floor(tempTableInventory[o].count / (tempTableInventory[o].exact or 1)))
                            end
                        end
                        if sets == math.huge then
                            sets = 0
                        end
                        if sets > 0 and groups[g].keyItem then
                            sets = ownsKeyItem(groups[g].keyItem) and 0 or 1
                        end
                        total = total + sets
                    end
                    if loops.numberRequestedByUser > 0 then
                        total = math.min(total, loops.numberRequestedByUser)
                    end
                    loops.calculated = total
                    loops.calculationComplete = true
                end

                for o = 1, #tempTableInventory do
                    if tempTableInventory[o].group == groups[i].name then
                        tradeCommand =
                            tradeCommand ..
                            " " .. (tempTableInventory[o].exact or 1) .. ' "' .. tempTableInventory[o].item .. '"'
                        totalItemsInTrade = totalItemsInTrade + (tempTableInventory[o].exact or 1)
                        tradeSlotsAvailable = tradeSlotsAvailable - 1
                    end
                end

                commandComplete = true
                break
            end
        else
            -- Here I probably have to zero-out each group's item count. Otherwise they might try to get traded later
            -- I don't think so, since the groups table is local to this function and gets wiped each time
        end
    end

    if not commandComplete then
        local maxLoops = 500 -- Counted per pass (one pass = one trade). Just in case something is horribly broken, the addon won't loop indefinitely
        local curLoop = 0 -- Just in case something is horribly broken, the addon won't loop indefinitely
        if (debug or exampleOnly) and (not loops.requested or (loops.requested and loops.calculated == 0)) then
            print("i", "Inv", "Any", "Moogle", "Name")
            print("--------------------------------------------------")
        end

        while (loops.requested or (not loops.requested and curLoop == 0)) and curLoop < maxLoops do
            curLoop = curLoop + 1 -- One per pass. Just in case something is horribly broken, the addon won't loop indefinitely

            if loops.requested then
                tradeSlotsAvailable = 8
                commandComplete = false
                uniqueTradeAccountedFor = false
                tradeCommand = "tradenpc"
            end

            local stopItems = false
            for i = 1, #tempTableInventory do
                repeat -- "break" inside this repeat skips to the next item (Windower's Lua has no goto)
                if debug then
                    print(
                        i,
                        tempTableInventory[i].count,
                        tempTableAnywhere[i].count,
                        tempTableMoogleOnly[i].count,
                        tempTableInventory[i].item
                    )
                end
                if tempTableInventory[i].group then -- Group items are only traded as a complete group (handled above)
                    break -- next item
                end

                if pullEnabled and tempTableAnywhere[i].count > 0 and (loops.requested and not loops.allowed) then
                    if debug then
                        print(
                            "Merging Inventory and Anywhere tables to calculate loop count:",
                            tempTableAnywhere[i].item,
                            tempTableInventory[i].count,
                            "+",
                            tempTableAnywhere[i].count
                        )
                    end
                    tempTableInventory[i].count = tempTableInventory[i].count + tempTableAnywhere[i].count
                    tempTableAnywhere[i].count = 0
                end

                if
                    pullEnabled and tempTableAnywhere[i].count > 0 and
                        ((loops.requested and not loops.allowed) or (not loops.requested and not loops.allowed))
                 then
                    if debug then
                        print("Items need pulling")
                    end
                    if not exampleOnly and inventorySlotsOpen > 0 then
                        pullCount = 0

                        while inventorySlotsOpen > 0 and tempTableAnywhere[i].count > 0 do
                            pullCount =
                                pullCount + math.min(tempTableAnywhere[i].count, tempTableAnywhere[i].maxStackSize)
                            tempTableAnywhere[i].count =
                                tempTableAnywhere[i].count -
                                math.min(tempTableAnywhere[i].count, tempTableAnywhere[i].maxStackSize)
                            inventorySlotsOpen = inventorySlotsOpen - 1 --math.ceil(tempTableAnywhere[i].count / tempTableAnywhere[i].maxStackSize)
                            --coroutine.sleep(0.1)
                        end

                        if debug then
                            print(
                                "Pulling: " ..
                                    "get " ..
                                        tempTableAnywhere[i].item ..
                                            " " .. pullCount .. " + " .. tempTableInventory[i].count
                            )
                        end
                        if debug then
                            print("Expected Inventory Slots Open:", inventorySlotsOpen)
                        end

                        if not exampleOnly then
                            windower.send_command(
                                "get " .. tempTableAnywhere[i].item .. " " .. (pullCount + tempTableInventory[i].count)
                            )
                            itemsPulled = true
                            tempTableInventory[i].count = tempTableInventory[i].count + pullCount
                            availableItems = availableItems - pullCount
                            pullCountTotal = pullCountTotal + pullCount
                            coroutine.sleep(0.1)
                        end
                    end
                end

                --print(tradeSlotsAvailable)
                --print(tempTableInventory[i].count)

                if tradeSlotsAvailable > 0 and tempTableInventory[i].count > 0 then
                    if tempTableInventory[i].exact and tempTableInventory[i].count < tempTableInventory[i].exact then -- Go to next item if there aren't enough to meet the 'exact' requirement
                        if debug then
                            print("Not enough for exact trade", tempTableInventory[i].item, tempTableInventory[i].count)
                        end
                        break -- next item
                    end

                    currentItemsAccountedFor = 0
                    currentItemOriginalTotal = tempTableInventory[i].count

                    while tradeSlotsAvailable > 0 and currentItemsAccountedFor < tempTableInventory[i].count do
                        if debug then
                            print("maxStackSize", tempTableInventory[i].maxStackSize)
                        end
                        currentItemsAccountedFor =
                            currentItemsAccountedFor +
                            math.min(currentItemOriginalTotal, tempTableInventory[i].maxStackSize)
                        currentItemOriginalTotal = tempTableInventory[i].count - currentItemsAccountedFor
                        tradeSlotsAvailable = tradeSlotsAvailable - 1

                        if tempTableInventory[i].max and currentItemsAccountedFor > tempTableInventory[i].max then
                            --if debug then print('Maximum specified. Reducing ' .. tempTableInventory[i].count .. ' to ' .. tempTableInventory[i].max) end
                            currentItemsAccountedFor = tempTableInventory[i].max
                            tempTableInventory[i].tradeReady = true
                            break
                        elseif tempTableInventory[i].exact and currentItemsAccountedFor > tempTableInventory[i].exact then
                            --if debug then print('Exact specified. Reducing ' .. tempTableInventory[i].count .. ' to ' .. tempTableInventory[i].exact) end
                            currentItemsAccountedFor = tempTableInventory[i].exact
                            tempTableInventory[i].tradeReady = true
                            break
                        end

                    end

                    if curLoop >= maxLoops then
                        print(maxLoops .. " loops reached. Check for major malfunction")
                        stopItems = true
                        break
                    end

                    if currentItemsAccountedFor > 0 then
                        if debug then
                        --print(math.ceil(currentItemsAccountedFor / tempTableInventory[i].maxStackSize), currentItemsAccountedFor, tempTableInventory[i].item)
                        end

                        if loops.requested then
                            if debug then
                                print(
                                    "Reducing Inventory ",
                                    tempTableInventory[i].count,
                                    "to",
                                    math.max(0, tempTableInventory[i].count - currentItemsAccountedFor)
                                )
                            end
                            tempTableInventory[i].count =
                                math.max(0, tempTableInventory[i].count - currentItemsAccountedFor)

                            if tempTableInventory[i].unique then
                                if tradeCommand ~= "tradenpc" then
                                    loops.calculated = loops.calculated + 1
                                end
                                tradeCommand =
                                    tradeCommand ..
                                    " " .. currentItemsAccountedFor .. ' "' .. tempTableInventory[i].item .. '"'
                                tradePool = tempTableInventory[i].keyItemPool
                                loops.uniqueTrades = loops.uniqueTrades + 1
                                uniqueTradeAccountedFor = true
                                if debug then
                                    print("Unique trades:", loops.uniqueTrades)
                                end
                                stopItems = true
                                break
                            else
                                tradeCommand =
                                    tradeCommand ..
                                    " " .. currentItemsAccountedFor .. ' "' .. tempTableInventory[i].item .. '"'
                            end
                        else
                            if not commandComplete then
                                if tradeCommand ~= "tradenpc" and tempTableInventory[i].unique then
                                    if debug then
                                        print("Skipping unique item when a command already contains non-unique items")
                                    end
                                    break -- next item
                                else
                                    tradeCommand =
                                        tradeCommand ..
                                        " " .. currentItemsAccountedFor .. ' "' .. tempTableInventory[i].item .. '"'
                                    totalItemsInTrade = totalItemsInTrade + currentItemsAccountedFor
                                    tradePool = tradePool or tempTableInventory[i].keyItemPool

                                    if tempTableInventory[i].unique then -- Skip everything else if this trade is unique
                                        commandComplete = true
                                    end
                                end
                            end
                        end
                    end
                end

                until true

                if stopItems then
                    break
                end
            end

            commandComplete = true

            if tradeSlotsAvailable == 8 then
                loops.calculationComplete = true
                loops.calculated = loops.calculated + loops.uniqueTrades

                if loops.numberRequestedByUser > 0 then
                    loops.calculated = math.min(loops.numberRequestedByUser, loops.calculated)
                end

                if debug and loops.requested then
                    print("final loops.calculated", loops.calculated)
                end
                break
            elseif loops.requested then
                if not uniqueTradeAccountedFor then
                    loops.calculated = loops.calculated + 1
                end

                if debug then
                    print("loops.calculated", loops.calculated)
                end
                if debug then
                    print("Expected Command:", tradeCommand)
                end
            end

            coroutine.sleep(0.2)
        end
    end

    if #groups > 0 and tradeCommand == "tradenpc" and inventoryItems > 0 and (not loops.requested or loops.allowed) then
        windower.add_to_chat(chatColor, _addon.name .. ": No complete item set in inventory for " .. currentTradeTargetName)
        if not (loops.allowed and loops.current > 0) then -- A finished loop does its own check below
            reportLoopKeyItems(currentTradeTargetName)
        end
    end

    if pullEnabled and not itemsPulled and availableItems == 0 and not loops.allowed then
        windower.add_to_chat(chatColor, _addon.name .. ": No items to pull from satchel/sack/case")
    end

    if
        inventoryItems == 0 and (not loops.requested or (loops.allowed and loops.calculated == 0)) and
            (not pullEnabled or (pullEnabled and not itemsPulled))
     then
        windower.add_to_chat(chatColor, _addon.name .. ": No trades found in inventory for " .. currentTradeTargetName)
        if not (loops.allowed and loops.current > 0) then -- A finished loop does its own check below
            reportLoopKeyItems(currentTradeTargetName)
        end
    end

    if lastTradeTargetName ~= currentTradeTargetName and (not loops.requested or loops.allowed) then
        if availableItems > 0 then
            windower.add_to_chat(
                chatColor,
                _addon.name ..
                    ": " ..
                        availableItems ..
                            ((availableItems == 1) and " item" or " items") ..
                                " in your satchel/sack/case can be traded to " ..
                                    currentTradeTargetName .. '. Use "qt2 pull" to pull and trade them'
            )
        end

        if inaccessibleItems > 0 then
            windower.add_to_chat(chatColor, _addon.name .. ": " .. inaccessibleItems .. (inaccessibleItems == 1 and " item" or " items") .. " for " .. currentTradeTargetName .. " in your Mog House storage (safe, storage, locker)")
        --windower.add_to_chat(chatColor, _addon.name .. ': ' .. inaccessibleItems .. ((availableItems == 1) and ' item' or ' items') .. ' in storage.')
        end
    end

    lastTradeTargetName = currentTradeTargetName

    for i = 1, #tradeGroup[itemType] do
        if tradeGroup[itemType][i].matched then
            if debug then
                print(
                    "Resetting " ..
                        tradeGroup[itemType][i].item .. " to user info: " .. tradeGroup[itemType][i].itemByUser
                )
            end
            -- Restore the user's name but keep every other tag (max, exact, unique, zone, keyItem...)
            local entry = tradeGroup[itemType][i]
            entry.item = entry.itemByUser
            entry.itemByUser = nil
            entry.id = 0
            entry.maxStackSize = 0
            entry.fullName = ""
            entry.matched = false
        end
    end

    if itemsPulled then
        if debug then
            print("Waiting 1.5 seconds for pulled items")
        end
        windower.add_to_chat(
            chatColor,
            _addon.name ..
                ": Pulling " .. pullCountTotal .. ((pullCountTotal == 1) and " item" or " items") .. " from storage"
        )
        coroutine.sleep(1.5)
    end
    --if debug then print(tostring(tradeCommand ~= "tradenpc"), 'and',  '(' .. tostring(not loops.requested), ' or ', tostring(loops.allowed) .. ')') end

    -- A loop pass with nothing left to trade (e.g. every key item obtained): end the loop and say so
    if tradeCommand == "tradenpc" and loops.allowed and loops.current > 0 then
        windower.add_to_chat(chatColor, _addon.name .. ": Loop finished after " .. loops.current .. " trade" .. (loops.current == 1 and "" or "s") .. ": nothing left to trade.")
        local npcName = loops.npcName or currentTradeTargetName
        reset()
        reportLoopKeyItems(npcName)
        return
    end

    if tradeCommand ~= "tradenpc" and (not loops.requested or loops.allowed) then
        --if debug or exampleOnly then print(_addon.name .. ": " .. inventoryItems .. ((inventoryItems == 1) and " item" or " items") .. " in " .. inventoryStacks .. ((inventoryStacks == 1) and " stack" or " stacks") .. " found in inventory") end
        if debug or exampleOnly then
            print(tradeCommand)
        end

        if not exampleOnly and fakeNPC == "" then
            textSkipTimer = os.time()

            if loops.allowed then
                windower.add_to_chat(
                    chatColor,
                    _addon.name ..
                        ": Loop " ..
                            loops.current + 1 ..
                                "/" ..
                                    loops.calculated ..
                                        ", " ..
                                            totalItemsInTrade ..
                                                (totalItemsInTrade == 1 and " item" or " items") ..
                                                    " --> " .. currentTradeTargetName
                )
            else
                windower.add_to_chat(
                    chatColor,
                    _addon.name ..
                        ": " ..
                            totalItemsInTrade ..
                                (totalItemsInTrade == 1 and " item" or " items") .. " --> " .. currentTradeTargetName
                )
            end

            status_TradeExpected = true
            lastTradeKeyItemPool = tradePool
            tradeSentAt = os.clock()
            watchTradeWithoutEvent(tradeSentAt)
            if fakeNPC == "" and currentTradeTargetName ~= "" then
                tradeCommand = tradeCommand .. ' "' .. currentTradeTargetName .. '"' -- Trade by name: no target needed
            end
            windower.send_command(tradeCommand)
        end

        if debug then
            print("Trade Slots Remaining:", tradeSlotsAvailable)
        end
    end

    if loops.requested and loops.calculationComplete then
        if debug then
            print("Loops now allowed")
        end
        loops.allowed = true
        loops.requested = false
        loops.npcName = currentTradeTargetName -- The loop stays on this NPC
    end

    --[[
	if loops.allowed and loops.calculated > 0 then
		if not loops.initiated then
			loops.initiated = true
			if debug then print('Calling verifyNPCAndGetTrades() at the end of calculateAndTrade()') end
			verifyNPCAndGetTrades()
		end
	end--]]
end

function getGeasFeteKeyItems()
    if debug then
        print("Scanning Geas Fete Key Items")
    end
    -- This provides a list of all key items in resources that are under the category "Geas Fete"
    ownedGeasFeteKeyItems = {}
    tribulensOrRadialensFound = false

    if getOwnedKeyItems() then
        for _, keyItem in pairs(res.key_items) do
            if keyItem.category == "Geas Fete" then
                for o = 1, #ownedKeyItems do
                    if keyItem.id == ownedKeyItems[o] then
                        table.insert(ownedGeasFeteKeyItems, {["id"] = keyItem.id, ["name"] = keyItem.en})

                        if keyItem.en == "Radialens" or keyItem.en == "Tribulens" then
                            tribulensOrRadialensFound = true
                        end

                        break
                    end
                end
            end
        end

        if lastTradeTargetName ~= currentTradeTargetName and not suppressLensReminder then
            windower.add_to_chat(chatColor, _addon.name .. ": Don't forget your Tribulens or Radialens!")
        end

        if #ownedGeasFeteKeyItems > 0 then
            return true
        else
            return false
        end
    end
end

function getOwnedKeyItems()
    ownedKeyItems = windower.ffxi.get_key_items()

    if not ownedKeyItems or #ownedKeyItems == 0 then
        print("Error reading key items. Try again in a moment")
        ownedKeyItems = {}
        return false
    end

    return true
end

function dump(o) -- print a table to console  :   print(dump(table))
    if type(o) == "table" then
        local s = "{ "
        for k, v in pairs(o) do
            if type(k) ~= "number" then
                k = '"' .. k .. '"'
            end
            s = s .. "[" .. k .. "] = " .. dump(v) .. ","
        end
        return s .. "} "
    else
        return tostring(o)
    end
end

windower.register_event(
    "incoming text",
    function(original, modified, mode)
        -- Allow the addon to skip the conversation text for up to 10 seconds after the trade
        if os.time() - textSkipTimer > 10 then
            return
        end

        if currentTradeTargetName == "" then
            return
        end

        if mode == 150 or mode == 151 then
            modified = modified:gsub(string.char(0x7F, 0x31), "")
        end

        return modified
    end
)

-- Called once per trade when it finishes: advances or ends a loop
function onTradeComplete()
    status_TradeInProgress = false
    status_TradeExpected = false
    tradeSentAt = nil

    if loops.allowed then
        loops.current = loops.current + 1

        if loops.current < loops.calculated then
            if debug then
                print("Loop Completed: " .. loops.current .. "/" .. loops.calculated)
            end
            local gen = loopGeneration
            coroutine.schedule(function()
                if gen == loopGeneration then
                    verifyNPCAndGetTrades()
                end
            end, 0.5)
        else
            if debug then
                print("Total Loops Completed: " .. loops.current)
            end
            windower.add_to_chat(chatColor, _addon.name .. ": Loop complete: " .. loops.current .. " trade" .. (loops.current == 1 and "" or "s") .. " with " .. (loops.npcName or currentTradeTargetName) .. ".")
            local npcName = loops.npcName or currentTradeTargetName
            reset()
            -- Give the last key item a moment to show up before checking
            coroutine.schedule(function()
                reportLoopKeyItems(npcName)
            end, 1.5)
        end
    end
end

windower.register_event(
    "status change",
    function(new, old)
        if status_TradeExpected and old == 0 and new == 4 then
            if debug then
                print("Trade Initiated")
            end
            status_TradeInProgress = true
            status_TradeExpected = false
        elseif status_TradeInProgress and old == 4 and new == 0 then
            if debug then
                print("Trade Complete")
            end
            onTradeComplete()
        end
    end
)

-- Some trades never start an event (Shiftrix HELM sets give the key item instantly), so the
-- status never changes. Treat "Obtained..." as the end of such a trade, or 4 seconds with no event.
windower.register_event("incoming text", function(original)
    if status_TradeExpected and not status_TradeInProgress and tradeSentAt and original:find("Obtained") then
        if debug then
            print("Trade complete (no event): " .. original)
        end
        coroutine.schedule(function()
            if status_TradeExpected and not status_TradeInProgress then
                onTradeComplete()
            end
        end, 0.5)
    end
end)

function watchTradeWithoutEvent(sentAt)
    coroutine.schedule(function()
        if tradeSentAt == sentAt and status_TradeExpected and not status_TradeInProgress then
            if debug then
                print("No event 4 seconds after the trade; treating it as complete")
            end
            onTradeComplete()
        end
    end, 4.0)
end

windower.register_event(
    "action",
    function(action) -- Used for spam
        local me = windower.ffxi.get_player()
        if spamEnabled and action.category == 5 and me and action.actor_id == me.id then -- our own finished item use
            coroutine.sleep(1.5)
            spamItemUse(spamLastItemUsed)
        end
    end
)

-- Nearest valid mob with this exact name within maxDistance yalms (no targeting involved)
function findMobByName(name, maxDistance)
    local closest
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
        if mob.valid_target and mob.name == name and mob.distance:sqrt() <= maxDistance then
            if not closest or mob.distance < closest.distance then
                closest = mob
            end
        end
    end
    return closest
end

-- Name of the nearest NPC that QT2 has trades for, within maxDistance yalms
function nearestTradeNPCName(maxDistance)
    local closest
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
        if mob.valid_target and mob.distance:sqrt() <= maxDistance and isKnownTradeTarget(mob.name) then
            if not closest or mob.distance < closest.distance then
                closest = mob
            end
        end
    end
    return closest and closest.name
end

-- Target the nearest valid mob with this exact name within maxDistance yalms. Returns true if targeted.
function targetMobByName(name, maxDistance)
    local closest
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
        if mob.valid_target and mob.name == name and mob.distance:sqrt() <= maxDistance then
            if not closest or mob.distance < closest.distance then
                closest = mob
            end
        end
    end
    local player = windower.ffxi.get_player()
    if not closest or not player then
        return false
    end
    packets.inject(packets.new("incoming", 0x058, {
        ["Player"] = player.id,
        ["Target"] = closest.id,
        ["Player Index"] = player.index
    }))
    return true
end

function targetQuestionMark()
    --return
    local mobs = windower.ffxi.get_mob_array()
    local closest

    for _, mob in pairs(mobs) do
        if mob.valid_target and mob.name == "???" then
            if debug and mob.name == "???" then
                print("??? Distance", mob.distance:sqrt())
            end

            if mob.distance:sqrt() < 15 then
                if not closest or mob.distance < closest.distance then
                    closest = mob
                end
            end
        end
    end

    if not closest then
        return false
    end

    --if true then return end
    local player = windower.ffxi.get_player()

    if player then
        packets.inject(
            packets.new(
                "incoming",
                0x058,
                {
                    ["Player"] = player.id,
                    ["Target"] = closest.id,
                    ["Player Index"] = player.index
                }
            )
        )
        return true
    end

    return false
end

function tripleQuestionmarkSpawnNotification(id, data)
    if
        not tripleQuestionmarkAlert or os.clock() - tripleQuestionmarkNotificationTime < 20 or
            not res.zones[windower.ffxi.get_info().zone].name:startswith("Abyssea")
     then
        return
    end

    if id == 0xe then
        local p = packets.parse("incoming", data)
        local npc = windower.ffxi.get_mob_by_id(p["NPC"])

        if npc and npc.name == "???" then
            local _player = windower.ffxi.get_mob_by_target("me")
            local distanceToSpawn = 1000

            for tradeType, tradeNPCs in pairs(tradeGroup) do
                for i = 1, #tradeGroup[tradeType].NPC do
                    if tradeGroup[tradeType].NPC[i].name == "???" then
                        if
                            tradeGroup[tradeType].NPC[i].zone and
                                tradeGroup[tradeType].NPC[i].zone == res.zones[windower.ffxi.get_info().zone].name
                         then
                            if
                                tradeGroup[tradeType].NPC[i].x and tradeGroup[tradeType].NPC[i].y and
                                    tradeGroup[tradeType].NPC[i].z and
                                    (string.format("%.2f", tradeGroup[tradeType].NPC[i].x) ==
                                        string.format("%.2f", npc.x) and
                                        string.format("%.2f", tradeGroup[tradeType].NPC[i].y) ==
                                            string.format("%.2f", npc.y) and
                                        string.format("%.2f", tradeGroup[tradeType].NPC[i].z) ==
                                            string.format("%.2f", npc.z))
                             then
                                distanceToSpawn =
                                    ((tradeGroup[tradeType].NPC[i].x - _player.x) ^ 2 +
                                    (tradeGroup[tradeType].NPC[i].y - _player.y) ^ 2 +
                                    (tradeGroup[tradeType].NPC[i].z - _player.z) ^ 2):sqrt()

                                if distanceToSpawn <= 40 then
                                    windower.add_to_chat(chatColor, _addon.name .. ": ??? has spawned nearby!")
                                    if windower.file_exists(alertSound) then
                                        windower.play_sound(alertSound)
                                    end
                                    tripleQuestionmarkNotificationTime = os.clock()
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

windower.register_event("incoming chunk", tripleQuestionmarkSpawnNotification)

-- //qt2 capture: write NPC event/menu packets to capture.log so menu skips can be added for new NPCs
local function logMenuPacket(direction, id, data)
    local ok, packet = pcall(packets.parse, direction, data)
    local fields = {}
    if ok and packet then
        for k, v in pairs(packet) do
            if type(v) ~= "table" and type(v) ~= "function" and k ~= "_raw" and k ~= "_data" then
                table.insert(fields, tostring(k) .. "=" .. tostring(v))
            end
        end
        table.sort(fields)
    end
    local hex = data:gsub(".", function(c) return string.format("%02X ", c:byte()) end)
    local line = os.date("%H:%M:%S") .. " " .. direction .. " 0x" .. string.format("%03X", id) .. " | " ..
        table.concat(fields, ", ") .. "\n    raw: " .. hex
    print(_addon.name .. " capture: " .. direction .. " 0x" .. string.format("%03X", id))
    local f = io.open(windower.addon_path .. "capture.log", "a")
    if f then
        f:write(line .. "\n")
        f:close()
    end
end

local captureIncoming = {[0x032] = true, [0x033] = true, [0x034] = true, [0x052] = true, [0x05C] = true}
local captureOutgoing = {[0x01A] = true, [0x036] = true, [0x05B] = true, [0x05C] = true}

windower.register_event("incoming chunk", function(id, data)
    if captureMenus and captureIncoming[id] then
        logMenuPacket("incoming", id, data)
    end
end)

windower.register_event("outgoing chunk", function(id, data)
    if captureMenus and captureOutgoing[id] then
        logMenuPacket("outgoing", id, data)
    end
end)

--[[
    NPC shops: //qt2 shield (Sparks -> Acheron Shield) and //qt2 powder (Unity -> Prize Powder)

    Buys without opening the NPC's menu: QT2 talks to the NPC, answers the menu itself and hides it.
    One purchase per conversation, repeated until inventory is full or sparks/accolades run out.
    Menu values come from a capture at Isakoth/Igsli (Bastok Markets). Menu IDs are read live,
    so the same values are used for the NPCs in the other towns.
]]
local shop = {
    active = false,
    kind = nil,        -- "shield" or "powder"
    npc = nil,         -- mob table of the NPC
    menuId = 0,
    zone = 0,
    step = 0,          -- index into the current conversation's steps
    phase = "idle",    -- idle, wait_menu, wait_update, wait_release, wait_exit
    bought = 0,
    balance = nil,     -- sparks or accolades
    limit = nil,       -- weekly spending limit left
    cost = nil,
    lastPacket = 0,
}

lastShopBalance = {} -- Last sparks/accolades seen by the shop code (for the window)

-- What QT2 is doing right now (for the window)
function qt2Status()
    return {
        looping = loops and loops.allowed or false,
        current = loops and loops.current or 0,
        planned = loops and loops.calculated or 0,
        npc = loops and loops.npcName,
        trading = status_TradeExpected or status_TradeInProgress,
        shopping = shop.active,
        shopKind = shop.kind,
        bought = shop.bought,
    }
end

SHOP_NPCS = {
    shield = {"Isakoth", "Rolandienne", "Fhelm Jobeizat", "Eternal Flame"},
    powder = {"Igsli", "Urbiolaine", "Teldro-Kesdrodo", "Yonolala", "Nunaarl Bthtrogg"},
}
local PRIZE_POWDER_ID = 5945
local PRIZE_POWDER_STACK = 99
local PRIZE_POWDER_MENU_INDEX = 12
local SHIELD_OPTION, SHIELD_OPTION_HIGH = 9, 41 -- Acheron Shield in the Sparks menu
local SHIELD_COST_ESTIMATE = 2755 -- From the capture; replaced by the real cost after the first purchase
local POWDER_COST = 10

local function u32(data, offset) -- little-endian uint32 at a 0-based offset of the raw packet
    local a, b, c, d = data:byte(offset + 1, offset + 4)
    return a + b * 256 + c * 65536 + d * 16777216
end

local function shopSay(message)
    windower.add_to_chat(chatColor, _addon.name .. ": " .. message)
end

local function findShopNPC(kind)
    local names = {}
    for _, name in ipairs(SHOP_NPCS[kind]) do
        names[name] = true
    end

    local target = windower.ffxi.get_mob_by_target("t")
    if target and names[target.name] and math.sqrt(target.distance) <= 6 then
        return target
    end

    for _, mob in pairs(windower.ffxi.get_mob_array()) do
        if names[mob.name] and mob.valid_target and math.sqrt(mob.distance) <= 6 then
            return mob
        end
    end
end

local function inventorySpace(kind)
    local bag = windower.ffxi.get_bag_info(0) -- 0 = inventory (this call takes the bag number)
    local free = bag.max - bag.count
    if kind == "shield" then
        return free
    end

    local room = free * PRIZE_POWDER_STACK
    for _, item in ipairs(windower.ffxi.get_items("inventory")) do
        if type(item) == "table" and item.id == PRIZE_POWDER_ID and item.count < PRIZE_POWDER_STACK then
            room = room + (PRIZE_POWDER_STACK - item.count)
        end
    end
    return room
end

local function sendChoice(option, high, automated)
    packets.inject(packets.new("outgoing", 0x05B, {
        ["Target"] = shop.npc.id,
        ["Target Index"] = shop.npc.index,
        ["Option Index"] = option,
        ["_unknown1"] = high,
        ["Automated Message"] = automated,
        ["_unknown2"] = 0,
        ["Zone"] = shop.zone,
        ["Menu ID"] = shop.menuId,
    }))
    shop.lastPacket = os.clock()
end

local function sendExit()
    shop.phase = "wait_exit"
    sendChoice(0, 16384, false)
end

local function finishShop(reason)
    local itemName = shop.kind == "shield" and "Acheron Shield" or "Prize Powder"
    local currency = shop.kind == "shield" and "sparks" or "accolades"
    local summary = "Bought " .. shop.bought .. " " .. itemName .. (shop.bought == 1 and "" or "s")
    if shop.balance then
        summary = summary .. ". " .. currency:gsub("^%l", string.upper) .. " left: " .. shop.balance
        if shop.limit then
            summary = summary .. " (weekly limit left: " .. shop.limit .. ")"
        end
    end
    if reason then
        summary = summary .. ". " .. reason
    end
    shopSay(summary)
    if shop.balance then
        lastShopBalance[shop.kind] = {balance = shop.balance, limit = shop.limit, at = os.time()}
    end
    shop.active = false
    shop.phase = "idle"
end

-- How many to buy in the next conversation (0 = done)
local function nextPurchaseCount()
    if shop.wanted and shop.bought >= shop.wanted then
        return 0, "Bought the " .. shop.wanted .. " you asked for."
    end
    local space = inventorySpace(shop.kind)
    if shop.wanted then
        space = math.min(space, shop.wanted - shop.bought)
    end
    if space <= 0 then
        return 0, "Inventory full."
    end

    if shop.kind == "shield" then
        local cost = shop.cost or SHIELD_COST_ESTIMATE
        if shop.balance and shop.balance < cost then
            return 0, "Not enough sparks for another shield."
        end
        if shop.limit and shop.limit < cost then
            return 0, "Weekly sparks limit reached."
        end
        return 1
    end

    local spendable = math.min(shop.balance or 0, shop.limit or shop.balance or 0)
    -- One purchase fills all free space (or spends all accolades); falls back to 99 if the NPC refuses more
    local count = math.min(shop.powderCap or math.huge, space, math.floor(spendable / POWDER_COST))
    if count <= 0 then
        return 0, (shop.limit and shop.limit < POWDER_COST) and "Weekly accolade limit reached." or "Not enough accolades for another powder."
    end
    return count
end

local function startConversation()
    if not shop.active then
        return
    end
    if shop.stopRequested then
        shop.stopRequested = false
        finishShop(shop.stopReason)
        return
    end
    if shop.balance then -- Known from the last conversation: don't talk to the NPC just to find out we're done
        local count, reason = nextPurchaseCount()
        if count == 0 then
            finishShop(reason)
            return
        end
    end
    local npc = findShopNPC(shop.kind)
    if not npc then
        finishShop("Moved away from the NPC.")
        return
    end
    shop.npc = npc
    shop.menuId = 0
    shop.step = 0
    shop.phase = "wait_menu"
    shop.lastPacket = os.clock()
    packets.inject(packets.new("outgoing", 0x01A, {
        ["Target"] = npc.id,
        ["Target Index"] = npc.index,
        ["Category"] = 0,
        ["Param"] = 0,
    }))
end

-- Steps for one conversation. Each returns option, high bits; all are automated choices.
local function conversationSteps(count)
    if shop.kind == "shield" then
        return {{SHIELD_OPTION, SHIELD_OPTION_HIGH}}
    end
    local idx = PRIZE_POWDER_MENU_INDEX
    return {
        {10, 0},                                            -- open the Unity shop
        {idx * 32 + 3, 0},                                  -- choose Prize Powder
        {(count % 8) * 8192 + idx * 32 + 4, math.floor(count / 8)}, -- quantity
    }
end

local function advanceConversation()
    if shop.step == 0 then
        local count, reason = nextPurchaseCount()
        if count == 0 then
            shop.stopReason = reason
            sendExit()
            return
        end
        shop.pending = count
        shop.boughtAtStart = shop.bought
        shop.steps = conversationSteps(count)
    end

    shop.step = shop.step + 1
    local step = shop.steps[shop.step]
    if step then
        shop.phase = "wait_update"
        sendChoice(step[1], step[2], true)
    else
        sendExit()
    end
end

function startShop(kind, wanted)
    if shop.active then
        shopSay("Already buying. //qt2 stop to cancel.")
        return
    end
    local npc = findShopNPC(kind)
    if not npc then
        shopSay("Stand next to a " .. (kind == "shield" and "Sparks" or "Unity") .. " NPC (" .. table.concat(SHOP_NPCS[kind], ", ") .. ").")
        return
    end
    if inventorySpace(kind) <= 0 then
        shopSay("Inventory full.")
        return
    end
    shop.active = true
    shop.kind = kind
    shop.bought = 0
    shop.balance, shop.limit, shop.cost, shop.stopReason, shop.powderCap = nil, nil, nil, nil, nil
    shop.wanted = wanted and wanted > 0 and math.floor(wanted) or nil -- nil = as many as fit
    startConversation()
end

function stopShop()
    if shop.active then
        shop.stopReason = "Stopped."
        shop.stopRequested = true
    end
end

windower.register_event("incoming chunk", function(id, data)
    if not shop.active or shop.phase == "idle" then
        return
    end

    -- Hide the menu and the event lock while QT2 handles the conversation
    if id == 0x037 then
        return shop.phase ~= "between"
    end

    if (id == 0x034 or id == 0x032) and shop.phase == "wait_menu" then
        if u32(data, 4) ~= shop.npc.id then
            return
        end
        shop.menuId = data:byte(0x2C + 1) + data:byte(0x2D + 1) * 256
        shop.zone = data:byte(0x2A + 1) + data:byte(0x2B + 1) * 256
        if id == 0x034 then
            if shop.kind == "shield" then
                shop.balance, shop.limit = u32(data, 0x0C), u32(data, 0x1C)
            else
                shop.balance = u32(data, 0x10)
            end
        end
        if shop.stopRequested then
            sendExit()
        else
            advanceConversation()
        end
        return true
    end

    if id == 0x05C and shop.phase == "wait_update" then
        if shop.kind == "shield" then
            local before = shop.balance
            shop.balance, shop.limit = u32(data, 0x04), u32(data, 0x18)
            if before and before > shop.balance then
                shop.cost = before - shop.balance
                shop.bought = shop.bought + 1
            end
        else
            local option = shop.steps[shop.step][1] % 8192
            if shop.step == 1 then
                shop.limit = u32(data, 0x10)
            elseif option == PRIZE_POWDER_MENU_INDEX * 32 + 4 then
                local before = shop.balance
                shop.balance, shop.limit = u32(data, 0x0C), u32(data, 0x10)
                if before and before > shop.balance then
                    shop.bought = shop.bought + math.floor((before - shop.balance) / POWDER_COST)
                end
            end
        end
        shop.phase = "wait_release"
        return true
    end

    if id == 0x052 then
        if shop.phase == "wait_release" or shop.phase == "wait_update" then
            if shop.stopRequested then
                sendExit()
            else
                advanceConversation()
            end
        elseif shop.phase == "wait_exit" then
            shop.phase = "between"
            -- A conversation that tried to buy but got nothing: shrink to 99 once, then stop
            if shop.pending and shop.boughtAtStart == shop.bought and not shop.stopReason then
                if shop.kind == "powder" and shop.pending > PRIZE_POWDER_STACK and not shop.powderCap then
                    shop.powderCap = PRIZE_POWDER_STACK
                    shopSay("NPC refused " .. shop.pending .. " at once; buying 99 at a time instead.")
                else
                    shop.stopReason = "The NPC didn't sell anything; stopped to be safe."
                end
            end
            shop.pending = nil
            local done = shop.stopRequested or shop.stopReason
            if done then
                shop.stopRequested = false
                finishShop(shop.stopReason)
            else
                coroutine.schedule(startConversation, 0.8)
            end
        end
        return true
    end
end)

-- Safety net: if the NPC stops answering, close the menu and stop
windower.register_event("prerender", function()
    if shop.active and shop.phase ~= "between" and shop.phase ~= "idle" and os.clock() - shop.lastPacket > 5 then
        if shop.phase ~= "wait_exit" and shop.npc and shop.menuId ~= 0 then
            shop.stopReason = "The NPC stopped responding; stopped to be safe."
            sendExit()
        else
            finishShop("The NPC stopped responding; stopped to be safe. If you can't move, zone or talk to the NPC once.")
        end
    end
end)


-- Auto-confirm prompts that follow a trade QT2 itself sent (within 10 seconds).
-- Each key press sequence is "up, enter": moves the cursor from the default
-- choice to the confirm option and selects it.
local confirmKeys = "setkey up down; wait 0.1; setkey up up; wait 0.1; setkey enter down; wait 0.1; setkey enter up"
local furnaceObtained = false

-- Geas Fete NPCs whose post-trade menu QT2 answers: down one, Enter = first key item you don't have yet
local AUTO_SELECT_KEY_ITEM = {["Shiftrix"] = true, ["Dremi"] = true, ["Affi"] = true}
local keyItemObtained = false
local keyItemMenuTrade = nil -- textSkipTimer value of the trade whose menu was answered

-- Key item menus QT2 answers directly (no menu shown). The NPC's menu packet carries a bitmask of
-- key items already owned, one bit per slot; QT2 picks the lowest slot not yet owned.
--   Tier 1 (menu 9702, captured at Shiftrix and Dremi): mask at offset 0x10, slots 0-11,
--     slot n is option (n + 1) * 256.
--   Zi'Tah Tier 2 (captured at Affi: Shell menu 9703, Incense menu 9704): mask at offset 0x0C,
--     slots 1-3, slot n is option n * 256.
local KEY_ITEM_MENUS = {
    ReisenjimaT1 = {npc = "Shiftrix", menu = 9702, mask = 0x10, first = 0, last = 11, step = 1},
    RuaunT1 = {npc = "Dremi", menu = 9702, mask = 0x10, first = 0, last = 11, step = 1},
    ZitahT1 = {npc = "Affi", menu = 9702, mask = 0x10, first = 0, last = 11, step = 1},
    ZitahT2Shell = {npc = "Affi", menu = 9703, mask = 0x0C, first = 1, last = 3, step = 0},
    ZitahT2Incense = {npc = "Affi", menu = 9704, mask = 0x0C, first = 1, last = 3, step = 0},
}

-- Position of a key item in its pool's menu (0-based): the pool's key items sorted by key item ID
function keyItemMenuSlot(poolName, keyItemName)
    local ids = {}
    for _, name in ipairs(KEY_ITEM_POOLS[poolName] or {}) do
        for id, ki in pairs(res.key_items) do
            if ki.en and ki.en:lower() == name:lower() then
                ids[#ids + 1] = {id = id, name = name}
                break
            end
        end
    end
    table.sort(ids, function(a, b) return a.id < b.id end)
    for i, k in ipairs(ids) do
        if k.name:lower() == keyItemName:lower() then
            return i - 1
        end
    end
end

local function u32le(data, offset)
    local a, b, c, d = data:byte(offset + 1, offset + 4)
    return a + b * 256 + c * 65536 + d * 16777216
end

-- Returns true if the menu was answered (and should be hidden)
local function answerKeyItemMenu(data, target)
    local layout = lastTradeKeyItemPool and KEY_ITEM_MENUS[lastTradeKeyItemPool]
    if not layout or layout.npc ~= currentTradeTargetName then
        return false
    end
    local menuId = data:byte(0x2C + 1) + data:byte(0x2D + 1) * 256
    if menuId ~= layout.menu then
        return false -- Not the menu we know: show it so you can pick
    end
    local owned = u32le(data, layout.mask)
    local slot = nil
    for n = layout.first, layout.last do
        if math.floor(owned / 2 ^ n) % 2 == 0 then
            slot = n
            break
        end
    end
    if not slot then
        return false -- Nothing left to pick: show the menu so you can decide
    end
    -- A key item asked for by name (//qt2 <item> for <key item>, or the window): the menu lists the
    -- pool's key items in key item ID order (checked against Affi and Dremi captures)
    if wantedKeyItem then
        local want = keyItemMenuSlot(lastTradeKeyItemPool, wantedKeyItem)
        if want and math.floor(owned / 2 ^ (layout.first + want)) % 2 == 0 then
            slot = layout.first + want
        elseif want then
            windower.add_to_chat(chatColor, _addon.name .. ": You already have " .. wantedKeyItem .. "; picking the next one you need.")
        end
        wantedKeyItem = nil
    end
    local zone = data:byte(0x2A + 1) + data:byte(0x2B + 1) * 256
    packets.inject(packets.new("outgoing", 0x05B, {
        ["Target"] = target.id,
        ["Target Index"] = target.index,
        ["Option Index"] = (slot + layout.step) * 256,
        ["_unknown1"] = 0,
        ["Automated Message"] = false,
        ["_unknown2"] = 0,
        ["Zone"] = zone,
        ["Menu ID"] = menuId,
    }))
    if debug then
        print("Key item menu answered: slot " .. slot)
    end
    -- If the server doesn't release us, show the menu again so you can pick by hand
    local menuPacket = data
    local tradeId = textSkipTimer
    coroutine.schedule(function()
        if not keyItemObtained and status_TradeInProgress and textSkipTimer == tradeId then
            windower.add_to_chat(chatColor, _addon.name .. ": No key item received; showing the menu so you can pick.")
            windower.packets.inject_incoming(0x034, menuPacket)
        end
    end, 5.0)
    return true
end

windower.register_event("incoming chunk", function(id, data)
    if (id ~= 0x034 and id ~= 0x032) or not autoConfirmReclaimer then
        return
    end
    if not AUTO_SELECT_KEY_ITEM[currentTradeTargetName] or os.time() - textSkipTimer > 10 or keyItemMenuTrade == textSkipTimer then
        return
    end
    local a, b, c, d = data:byte(5, 8)
    local npcId = a + b * 256 + c * 65536 + d * 16777216
    local target = findMobByName(currentTradeTargetName, tradeNPCSearchDistance)
    if not target or target.id ~= npcId then
        return
    end

    keyItemMenuTrade = textSkipTimer
    keyItemObtained = false
    if debug then
        print(currentTradeTargetName .. " key item menu detected")
    end
    if id == 0x034 and answerKeyItemMenu(data, target) then
        return true -- Hide the menu
    end
    -- Menus QT2 can't answer directly stay on screen for you to pick
    -- (the old down + Enter key presses could land on cancel)
end)

local function retargetIfLooping()
    -- Nothing to do: loops find their NPC by name and trade with it by name
end

windower.register_event(
    "incoming text",
    function(original, modified, mode)
        if not autoConfirmReclaimer or os.time() - textSkipTimer > 10 then
            return
        end

        if original:find("Obtained key item") then
            keyItemObtained = true
        end

        -- A.M.A.N. Reclaimer: "Would you like ... reclamation marks?"
        if currentTradeTargetName == "A.M.A.N. Reclaimer" and original:find("Would you like") and original:find("reclamation") then
            if debug then
                print("Reclaimer confirmation prompt detected")
            end
            coroutine.schedule(function()
                windower.send_command(confirmKeys)
                retargetIfLooping()
            end, 0.3)
            return
        end

        -- Temenos Furnace: "Able to create auge scintistone." then a Create / Do not create menu.
        -- Press up+enter once the menu should be open, and once more if nothing was obtained yet
        -- (covers the case where the text needed an Enter before the menu appeared).
        if currentTradeTargetName == "Temenos Furnace" then
            if original:find("Obtained") and original:lower():find("scintistone") then
                furnaceObtained = true
                retargetIfLooping()
            elseif original:find("Able to create") then
                if debug then
                    print("Temenos Furnace prompt detected")
                end
                furnaceObtained = false
                coroutine.schedule(function()
                    windower.send_command(confirmKeys)
                end, 1.0)
                coroutine.schedule(function()
                    if not furnaceObtained and status_TradeInProgress then
                        if debug then
                            print("Temenos Furnace: no result yet, confirming again")
                        end
                        windower.send_command(confirmKeys)
                    end
                end, 4.0)
            end
        end
    end
)

--[[
	Tags and their uses
	-------------------

	------ NPC --------
	name			: ALWAYS REQUIRED, 

	zone, x, y, z	: Always valid.
					: If you use any of these for an NPC, you must use all of these. 'zone' isn't enough by itself. For an item, only use the zone. Target an NPC and use the command "qt2 xyz" to show the zone name and coordinates in the console
					: This is important if there are multiple NPCs/targets with the same name in the same zone with different trades and you want to specify different trades for different parts of the zone
					: Example: Multiple ??? locations in Abyssea require different sets of items.
					: All entries with ??? as the target will require zone, x, y, and z
					: Status: Implemented, minor testing

	------ Item --------			
	item			: ALWAYS REQUIRED, Always valid. You may use the name of the item as it shows in your inventory, or you may use the text from the description.
					: Spelling and punctuation are critical, capitalization is not. If you can't get it to work with your item, see the file Windower\res\items.lua for reference
					: When loading/reloading, QuickTrade will warn you if your item is invalid. Only items in Windower\res\items.lua are supported.
	
	unique			: Invalid if combined with 'group'.
					: If true, it will only trade that specific item without including any others that may go to the same npc
					: Example: Boyahda Moss Quest. If you have Boyahda Moss and Millioncorn on you, it will only trade one type instead of trying to trade both at the same time
					: Status: Implemented

	exact			: Always valid, causes 'max' to be ignored
					: Will exchange only this number of items per trade. No more, no less. Not needed if the item is Rare, but using it anyway for consistency
					: Rare items don't need 'exact = 1' since you can only hold one anyway. It won't cause a problem either way
					: Status: Implemented, minor testing

	max				: Always valid, ignored if 'exact' is used
					: Will exchange a maximum of this many items per trade.
					: Status: Implemented, minor testing

	group			: Always valid, requires 'exact' tag
					: If an item has a group name, it will only trade this item with other items that have a matching group name.
					: See the Geas Fete Key Items below for an example. Some of the fights require a single trade containing different items in specific quantities.
					: Status: Implemented, minor testing

	noloop			: Disable looping for a particular item. So far the harvesting trades can't be looped

	explicitOnly	: Only trade this item when it is named in the command (//qt2 gold obi), never with a plain //qt2
					: For gear you may want to keep. Example: the Reisenjima Tier 1 pops (Gold Obi, Darksteel Buckler...)

	partialMatch	: 
					: Don't require the addon to verify the exact item name, but allow a 'possible match.' Useful when there are an excessive number of tradeable items that have the same, unique string in each of them
					: This currently only works nicely when the tradeGroup only contains 1 item. tradeGroups with multiple items that could be partially matched, such as Rem's Tales, would end up being traded only 1 item type at a time
					: Example: Trust Ciphers

	matched			: Required when partial match is used. Always define "matched = false"


	Examples:

	tradeGroup.ElementalCrystals = {
		{item = 'Fire Crystal'},
		{item = 'Ice Crystal', unique = true, exact = 3},
		{item = 'Wind Crystal'},
		{item = 'Earth Crystal', zone = 'Bastok Mines', x = 118.87, y = 4.29, z = 2.02},
	}

	When Ice Crystals are a possible item, it will only trade exactly 3 Ice Crystals, and will ignore all other crystals you may have.
	If you do not have at least 3 Ice Crystals, it will not trade any, and will attempt other valid trades.
	It will also only trade Earth Crystals at the specified coordinates in Bastok Mines. In this example, the coordinates are the location of the Ephemeral Moogle in the Alchemy Guild



tradeGroup.Template = {  -- Status: Untested
	NPC = {
		{name = '', zone = '', x = 0, y = 0, z = 0},
	},

	{item = ''},
}

]]
---[[

tradeGroup.ElementalCrystal = {
    NPC = {
        {name = "Ephemeral Moogle"},
        {name = "Waypoint"}
    },
    {item = "Fire Crystal"},
    {item = "Ice Crystal"},
    {item = "Wind Crystal"},
    {item = "Earth Crystal"},
    {item = "Lightning Crystal"},
    {item = "Water Crystal"},
    {item = "Light Crystal"},
    {item = "Dark Crystal"},
    {item = "Fire Cluster"},
    {item = "Ice Cluster"},
    {item = "Wind Cluster"},
    {item = "Earth Cluster"},
    {item = "Lightning Cluster"},
    {item = "Water Cluster"},
    {item = "Light Cluster"},
    {item = "Dark Cluster"}
}

tradeGroup.BeastSeal = {
    NPC = {
        {name = "Shami"}
    },
    {item = "Beastmen's Seal"},
    {item = "Kindred's Seal"},
    {item = "Kindred's Crest"},
    {item = "High Kindred's Crest"},
    {item = "Sacred Kindred's Crest"}
}

tradeGroup.TheCompetition = {
    NPC = {
        {name = "Joulet", zone = "Port San d'Oria", x = -17.22, y = -43.8, z = -2},
        {name = "Gallijaux", zone = "Port San d'Oria", x = -14.7, y = -43.76, z = -2}
    },
    {item = "Moat Carp"}
}

tradeGroup.CopperVoucher = {
    NPC = {
        {name = "Isakoth"},
        {name = "Rolandienne"},
        {name = "Fhelm Jobeizat"},
        {name = "Eternal Flame"}
    },
    {item = "Copper Voucher"}
}

tradeGroup.SilverVoucher = {
    NPC = {
        {name = "Greyson"}
    },
    {item = "Silver Voucher"}
}

tradeGroup.RemsTale = {
    NPC = {
        {name = "Monisette"}
    },
    {item = "Copy of Rem's Tale, Chapter 1"},
    {item = "Copy of Rem's Tale, Chapter 2"},
    {item = "Copy of Rem's Tale, Chapter 3"},
    {item = "Copy of Rem's Tale, Chapter 4"},
    {item = "Copy of Rem's Tale, Chapter 5"},
    {item = "Copy of Rem's Tale, Chapter 6"},
    {item = "Copy of Rem's Tale, Chapter 7"},
    {item = "Copy of Rem's Tale, Chapter 8"},
    {item = "Copy of Rem's Tale, Chapter 9"},
    {item = "Copy of Rem's Tale, Chapter 10"}
}

tradeGroup.GobbieMysteryBox = {
    NPC = {
        {name = "Mystrix"},
        {name = "Habitox"},
        {name = "Bountibox"},
        {name = "Specilox"},
        {name = "Arbitrix"},
        {name = "Funtrox"},
        {name = "Priztrix"},
        {name = "Sweepstox"},
        {name = "Wondrix"},
        {name = "Rewardox"},
        {name = "Winrix"}
    },
    [1] = {item = "Dial Key #Ab", unique = true, exact = 1},
    [2] = {item = "Dial Key #ANV", unique = true, exact = 1},
    [3] = {item = "Dial Key #Fo", unique = true, exact = 1},
    [4] = {item = "Special Gobbiedial Key", unique = true, exact = 1}
}

tradeGroup.ShadyBusiness = {
    NPC = {
        {name = "Talib"}
    },
    {item = "Zinc Ore", exact = 4}
}

tradeGroup.MihgosAmigo = {
    NPC = {
        {name = "Nanaa Mihgo"}
    },
    {item = "Yagudo Necklace", exact = 4}
}

tradeGroup.MandragoraMad = {
    NPC = {
        {name = "Yoran-Oran", zone = "Windurst Walls"}
    },
    {item = "Cornette", unique = true, exact = 1},
    {item = "Four-leaf Mandragora Bud", unique = true, exact = 1},
    {item = "Three-Leaf Mandragora Bud", unique = true, exact = 1},
    {item = "Snobby Letter", unique = true, exact = 1},
    {item = "Pinch of Yuhtunga Sulfur", unique = true, exact = 1}
}

tradeGroup.OnlyTheBest = {
    NPC = {
        {name = "Melyon"}
    },
    {item = "La Theine Cabbage", unique = true, exact = 5},
    {item = "Millioncorn", unique = true, exact = 3},
    {item = "Boyahda Moss", unique = true, exact = 1}
}

tradeGroup.AncientBeastcoin = {
    NPC = {
        {name = "Sagheera"}
    },
    {item = "Ancient Beastcoin"}
}

tradeGroup.ReisenjimaStones = {
    NPC = {
        {name = "Oseem"}
    },
    {item = "Pellucid Stone"},
    {item = "Fern Stone"},
    {item = "Taupe Stone"}
}

tradeGroup.VoidwatchNM = {
    NPC = {
        {name = "Planar Rift"}
    },
    {item = "Phase Displacer", max = 5},
    {item = "Cobalt Cell", max = 1},
    {item = "Rubicund Cell", max = 1},
    {item = "Xanthous Cell", max = 1},
    {item = "Jade Cell", max = 1}
}

tradeGroup.Voiddust = {
    NPC = {
        {name = "Voidwatch Officer"}
    },
    {item = "Pouch of Voiddust"}
}

tradeGroup.EmperorBand = {
    -- Status: Untested
    NPC = {
        {name = "Rabid Wolf, I.M."},
        {name = "Crying Wind, I.M."},
        {name = "Flying Axe, I.M."},
        {name = "Achantere, T.K."},
        {name = "Aravoge, T.K."},
        {name = "Arpevion, T.K."},
        {name = "Harara, W.W."},
        {name = "Milma-Hapilma, W.W."},
        {name = "Puroiko-Maiko, W.W."},
        {name = "Yevgeny, I.M."},
        {name = "Sachetan, I.M."},
        {name = "Panoquieur, T.K."},
        {name = "Glarociquet, T.K."},
        {name = "Lexun-Marixun, W.W"},
        {name = "Chapal-Afal, W.W"},
        {name = "Morlepiche"},
        {name = "Emitt"},
        {name = "Alrauverat"},
        {name = "Kochahy-Muwachahy"}
    },
    {item = "Emperor Band"}
}

tradeGroup.JudgmentKey = {
    -- Status: Untested
    NPC = {
        {name = "Brass Door"} -- NEEDS COORDINATES
    },
    {item = "Judgment Key"}
}

tradeGroup.BefouledWater = {
    -- Status: Untested
    NPC = {
        {name = "Odyssean Passage"}
    },
    {item = "Befouled Water", max = 1}
}

tradeGroup.MellidoptWing = {
    -- Status: Untested
    NPC = {
        {name = "???", zone = "Yorcia Weald"} -- NEEDS COORDINATES
    },
    {item = "Mellidopt Wing"}
}

tradeGroup.SalvagePlan = {
    -- Status: Untested. Do these have to be done separately?
    NPC = {
        {name = "Mrohk Sahjuuli"}
    },
    {item = "Copy of Bloodshed Plans"},
    {item = "Copy of Umbrage Plans"},
    {item = "Copy of Ritualistic Plans"}
}

tradeGroup.Alexandrite = {
    -- Status: Untested
    NPC = {
        {name = "Paparoon"}
    },
    {item = "Alexandrite"}
}

tradeGroup.SoulPlate = {
    -- Status: Untested
    NPC = {
        {name = "Sanraku"}
    },
    {item = "Soul Plate", max = 1}
}

tradeGroup.AugeScintistone = {
    -- Status: Untested. Trade all 7, then QT2 auto-confirms "Create" (//qt2 autoconfirm to toggle)
    NPC = {
        {name = "Temenos Furnace"}
    },
    {item = "Alabaster Matter", exact = 1, group = "Auge Scintistone"},
    {item = "Murky Matter", exact = 1, group = "Auge Scintistone"},
    {item = "Shard of Hope", exact = 1, group = "Auge Scintistone"},
    {item = "Shard of Trust", exact = 1, group = "Auge Scintistone"},
    {item = "Shard of Bravery", exact = 1, group = "Auge Scintistone"},
    {item = "Shard of Justice", exact = 1, group = "Auge Scintistone"},
    {item = "Shard of Mercy", exact = 1, group = "Auge Scintistone"}
}

tradeGroup.JSECape = {
    -- Status: Untested
    NPC = {
        {name = "A.M.A.N. Reclaimer"}
    },
    {item = "Mauler's Mantle", unique = true, max = 1},
    {item = "Anchoret's Mantle", unique = true, max = 1},
    {item = "Mending Cape", unique = true, max = 1},
    {item = "Bane Cape", unique = true, max = 1},
    {item = "Ghostfyre Cape", unique = true, max = 1},
    {item = "Canny Cape", unique = true, max = 1},
    {item = "Weard Mantle", unique = true, max = 1},
    {item = "Niht Mantle", unique = true, max = 1},
    {item = "Pastoralist's Mantle", unique = true, max = 1},
    {item = "Rhapsode's Cape", unique = true, max = 1},
    {item = "Lutian Cape", unique = true, max = 1},
    {item = "Takaha Mantle", unique = true, max = 1},
    {item = "Yokaze Mantle", unique = true, max = 1},
    {item = "Updraft Mantle", unique = true, max = 1},
    {item = "Conveyance Cape", unique = true, max = 1},
    {item = "Cornflower Cape", unique = true, max = 1},
    {item = "Gunslinger's Cape", unique = true, max = 1},
    {item = "Dispersal Mantle", unique = true, max = 1},
    {item = "Toetapper Mantle", unique = true, max = 1},
    {item = "Bookworm's Cape", unique = true, max = 1},
    {item = "Lifestream Cape", unique = true, max = 1},
    {item = "Evasionist's Cape", unique = true, max = 1},
    {item = "Mecistopins Mantle", unique = true, max = 1}
}

tradeGroup.AbysseaChests = {
    -- Status: Testing complete. Opens all chests
    NPC = {
        {name = "Sturdy Pyxis"}
    },
    {item = "Forbidden Key", max = 1, unique = true}
}
--]]
tradeGroup.GeasFeteZitah = {
    keyItemZone = "Zi'Tah", -- For the key item check
    -- Status: Untested (data checked against BG-Wiki and Windower resources)
    NPC = {
        {name = "Affi"}
    },
    -- Tier II HELM (Wrathare). Listed first: with all three items it trades before the Tier I HELM pairs
    [1] = {item = "Ashweed", exact = 1, group = "Wrathare", keyItem = "Wrathare's Carrot"},
    [2] = {item = "Gravewood Log", exact = 1, group = "Wrathare", keyItem = "Wrathare's Carrot"},
    [3] = {item = "Duskcrawler", exact = 1, group = "Wrathare", keyItem = "Wrathare's Carrot"},
    -- Tier I HELM
    [4] = {item = "Ashweed", exact = 1, group = "Alpluachra, Bucca & Puca", keyItem = "Coven's Dust"},
    [5] = {item = "Gravewood Log", exact = 1, group = "Alpluachra, Bucca & Puca", keyItem = "Coven's Dust"},
    [6] = {item = "Duskcrawler", exact = 1, group = "Blazewing", keyItem = "Blazewing's Pincer"},
    [7] = {item = "Gravewood Log", exact = 1, group = "Blazewing", keyItem = "Blazewing's Pincer"},
    [8] = {item = "Ashweed", exact = 1, group = "Pazuzu", keyItem = "Pazuzu's Blade Hilt"},
    [9] = {item = "Duskcrawler", exact = 1, group = "Pazuzu", keyItem = "Pazuzu's Blade Hilt"},
    -- Tier 3
    [10] = {item = "Riftborn Boulder", unique = true, exact = 5, keyItem = "Fleetstalker's Claw"},
    [11] = {item = "Beitetsu", unique = true, exact = 5, keyItem = "Shockmaw's Blubber"},
    [12] = {item = "Pluton", unique = true, exact = 5, keyItem = "Urmahlullu's Armor"},
    -- Tier 2: each item can give one of three key items (picked in Affi's menu)
    [13] = {item = "Ethereal Incense", unique = true, exact = 5, keyItemPool = "ZitahT2Incense"},
    [14] = {item = "Ayapec's Shell", unique = true, exact = 5, keyItemPool = "ZitahT2Shell"},
    -- Tier 1 (BG-Wiki): any one of these; pick the NM in Affi's menu
    [15] = {item = "Fish Mithkabob", unique = true, exact = 6, keyItemPool = "ZitahT1"},
    [16] = {item = "Darksteel Ingot", unique = true, exact = 2, keyItemPool = "ZitahT1"},
    [17] = {item = "Mahogany Lbr.", unique = true, exact = 3, keyItemPool = "ZitahT1"},
    [18] = {item = "Silk Cloth", unique = true, exact = 2, keyItemPool = "ZitahT1"},
    [19] = {item = "Buffalo Leather", unique = true, exact = 2, keyItemPool = "ZitahT1"},
    [20] = {item = "Gold Ingot", unique = true, exact = 2, keyItemPool = "ZitahT1"},
    -- Gear: only traded when named, e.g. //qt2 holy sword
    [21] = {item = "Carapace Gorget", unique = true, exact = 1, explicitOnly = true, keyItemPool = "ZitahT1"},
    [22] = {item = "Flame Blade", unique = true, exact = 1, explicitOnly = true, keyItemPool = "ZitahT1"},
    [23] = {item = "Holy Sword", unique = true, exact = 1, explicitOnly = true, keyItemPool = "ZitahT1"}
}

tradeGroup.GeasFeteRuann = {
    keyItemZone = "Ru'Aun", -- For the key item check
    -- Status: Untested
    NPC = {
        {name = "Dremi"}
    },
    -- Ark Angels (BG-Wiki)
    [1] = {item = "Parchment", exact = 1, group = "Ark Angel EV", keyItem = "Ark Angel EV's Sash"},
    [2] = {item = "Illuminink", exact = 1, group = "Ark Angel EV", keyItem = "Ark Angel EV's Sash"},
    [3] = {item = "Ashen Crayfish", exact = 1, group = "Ark Angel EV", keyItem = "Ark Angel EV's Sash"},
    [4] = {item = "Ashweed", exact = 1, group = "Ark Angel EV", keyItem = "Ark Angel EV's Sash"},
    [5] = {item = "Parchment", exact = 1, group = "Ark Angel GK", keyItem = "Ark Angel GK's Bangle"},
    [6] = {item = "Illuminink", exact = 1, group = "Ark Angel GK", keyItem = "Ark Angel GK's Bangle"},
    [7] = {item = "Ashen Crayfish", exact = 1, group = "Ark Angel GK", keyItem = "Ark Angel GK's Bangle"},
    [8] = {item = "Gravewood Log", exact = 1, group = "Ark Angel GK", keyItem = "Ark Angel GK's Bangle"},
    [9] = {item = "Parchment", exact = 1, group = "Ark Angel HM", keyItem = "Ark Angel HM's Coat"},
    [10] = {item = "Illuminink", exact = 1, group = "Ark Angel HM", keyItem = "Ark Angel HM's Coat"},
    [11] = {item = "Ashweed", exact = 1, group = "Ark Angel HM", keyItem = "Ark Angel HM's Coat"},
    [12] = {item = "Gravewood Log", exact = 1, group = "Ark Angel HM", keyItem = "Ark Angel HM's Coat"},
    [13] = {item = "Parchment", exact = 1, group = "Ark Angel MR", keyItem = "Ark Angel MR's Buckle"},
    [14] = {item = "Illuminink", exact = 1, group = "Ark Angel MR", keyItem = "Ark Angel MR's Buckle"},
    [15] = {item = "Ashen Crayfish", exact = 1, group = "Ark Angel MR", keyItem = "Ark Angel MR's Buckle"},
    [16] = {item = "Duskcrawler", exact = 1, group = "Ark Angel MR", keyItem = "Ark Angel MR's Buckle"},
    [17] = {item = "Parchment", exact = 1, group = "Ark Angel TT", keyItem = "Ark Angel TT's Necklace"},
    [18] = {item = "Illuminink", exact = 1, group = "Ark Angel TT", keyItem = "Ark Angel TT's Necklace"},
    [19] = {item = "Duskcrawler", exact = 1, group = "Ark Angel TT", keyItem = "Ark Angel TT's Necklace"},
    [20] = {item = "Gravewood Log", exact = 1, group = "Ark Angel TT", keyItem = "Ark Angel TT's Necklace"},
    -- Tier 3
    [21] = {item = "Yggdreant Root", unique = true, exact = 1, keyItem = "Duke Vepar's Signet"},
    [22] = {item = "Waktza Crest", unique = true, exact = 1, keyItem = "Pakecet's Blubber"},
    [23] = {item = "Cehuetzi Pelt", unique = true, exact = 1, keyItem = "Vir'ava's Stalk"},
    -- Tier 2
    [24] = {item = "Mhuufya's Beak", unique = true, exact = 5, keyItem = "Amymone's Tooth"},
    [25] = {item = "Azrael's Eye", unique = true, exact = 5, keyItem = "Hanbi's Nail"},
    [26] = {item = "Vedrfolnir's Wing", unique = true, exact = 5, keyItem = "Kammavaca's Binding"},
    [27] = {item = "Camahueto's Fur", unique = true, exact = 5, keyItem = "Naphula's Bracelet"},
    [28] = {item = "Vidmapire's Claw", unique = true, exact = 5, keyItem = "Palila's Talon"},
    [29] = {item = "Centurio's Armor", unique = true, exact = 5, keyItem = "Yilan's Scale"},
    -- Tier 1
    -- Tier 1 (BG-Wiki): any one of these; pick the NM in Dremi's menu
    [30] = {item = "Bhefhel Marlin", unique = true, exact = 1, keyItemPool = "RuaunT1"},
    -- Heavenly Beasts (BG-Wiki: 3 scraps each; requires having defeated the original Kirin)
    [31] = {item = "Byakko Scrap", unique = true, exact = 3, keyItem = "Byakko's Pride"},
    [32] = {item = "Genbu Scrap", unique = true, exact = 3, keyItem = "Genbu's Honor"},
    [33] = {item = "Suzaku Scrap", unique = true, exact = 3, keyItem = "Suzaku's Benefaction"},
    [34] = {item = "Seiryu Scrap", unique = true, exact = 3, keyItem = "Seiryu's Nobility"},
    -- Kirin (BG-Wiki: 5 of each scrap). Trades before the single-scrap entries above when you hold 5+ of all four.
    [35] = {item = "Byakko Scrap", exact = 5, group = "Kirin", keyItem = "Kirin's Fervor"},
    [36] = {item = "Genbu Scrap", exact = 5, group = "Kirin", keyItem = "Kirin's Fervor"},
    [37] = {item = "Seiryu Scrap", exact = 5, group = "Kirin", keyItem = "Kirin's Fervor"},
    [38] = {item = "Suzaku Scrap", exact = 5, group = "Kirin", keyItem = "Kirin's Fervor"},
    -- More Tier 1 options (BG-Wiki)
    [39] = {item = "Pamama Tart", unique = true, exact = 1, keyItemPool = "RuaunT1"},
    [40] = {item = "Cermet Chunk", unique = true, exact = 2, keyItemPool = "RuaunT1"},
    [41] = {item = "Platinum Ingot", unique = true, exact = 2, keyItemPool = "RuaunT1"},
    [42] = {item = "Catobl. Leather", unique = true, exact = 2, keyItemPool = "RuaunT1"},
    [43] = {item = "Karakul Cloth", unique = true, exact = 2, keyItemPool = "RuaunT1"},
    [44] = {item = "Ebony Lumber", unique = true, exact = 2, keyItemPool = "RuaunT1"},
    [45] = {item = "Steel Ingot", unique = true, exact = 2, keyItemPool = "RuaunT1"},
    -- Gear: only traded when named, e.g. //qt2 turtle bangles
    [46] = {item = "Turtle Bangles", unique = true, exact = 1, explicitOnly = true, keyItemPool = "RuaunT1"}
    -- Warder of Courage needs the ten nazar key items, which can't be traded (talk to Dremi instead)
}

tradeGroup.GeasFeteReisenjima = {
    keyItemZone = "Reisenjima", -- For the key item check
    -- Status: Untested
    NPC = {
        {name = "Shiftrix"}
    },
    -- HELM NMs (BG-Wiki)
    [1] = {item = "Ashweed", exact = 3, group = "Albumen", keyItem = "Albumen's Flower"},
    [2] = {item = "Void Grass", exact = 3, group = "Albumen", keyItem = "Albumen's Flower"},
    [3] = {item = "Vermihumus", exact = 1, group = "Albumen", keyItem = "Albumen's Flower"},
    [4] = {item = "Coalition Humus", exact = 1, group = "Albumen", keyItem = "Albumen's Flower"},
    [5] = {item = "Voidsnapper", exact = 3, group = "Erinys", keyItem = "Erinys's Beak"},
    [6] = {item = "Ashweed", exact = 3, group = "Erinys", keyItem = "Erinys's Beak"},
    [7] = {item = "Mistmelt", exact = 1, group = "Erinys", keyItem = "Erinys's Beak"},
    [8] = {item = "Tornado", exact = 1, group = "Erinys", keyItem = "Erinys's Beak"},
    [9] = {item = "Void Crystal", exact = 3, group = "Onychophora", keyItem = "Onychophora's Soil"},
    [10] = {item = "Void Grass", exact = 3, group = "Onychophora", keyItem = "Onychophora's Soil"},
    [11] = {item = "Titanite", exact = 10, group = "Onychophora", keyItem = "Onychophora's Soil"},
    [12] = {item = "Worm Mulch", exact = 1, group = "Onychophora", keyItem = "Onychophora's Soil"},
    [13] = {item = "Voidsnapper", exact = 3, group = "Schah", keyItem = "Schah's Gambit"},
    [14] = {item = "Gravewood Log", exact = 3, group = "Schah", keyItem = "Schah's Gambit"},
    [15] = {item = "Leisure Table", exact = 1, group = "Schah", keyItem = "Schah's Gambit"},
    [16] = {item = "Trump Card Case", exact = 1, group = "Schah", keyItem = "Schah's Gambit"},
    [17] = {item = "Void Crystal", exact = 3, group = "Teles", keyItem = "Teles's Hymn"},
    [18] = {item = "Voidsnapper", exact = 3, group = "Teles", keyItem = "Teles's Hymn"},
    [19] = {item = "Siren's Hair", exact = 1, group = "Teles", keyItem = "Teles's Hymn"},
    [20] = {item = "Maiden's Virelai", exact = 1, group = "Teles", keyItem = "Teles's Hymn"},
    [21] = {item = "Void Crystal", exact = 3, group = "Vinipata", keyItem = "Vinipata's Blade"},
    [22] = {item = "Duskcrawler", exact = 3, group = "Vinipata", keyItem = "Vinipata's Blade"},
    [23] = {item = "Bone Chip", exact = 10, group = "Vinipata", keyItem = "Vinipata's Blade"},
    [24] = {item = "Scarletite Ingot", exact = 1, group = "Vinipata", keyItem = "Vinipata's Blade"},
    [25] = {item = "Void Grass", exact = 3, group = "Zerde", keyItem = "Zerde's Cup"},
    [26] = {item = "Ashen Crayfish", exact = 3, group = "Zerde", keyItem = "Zerde's Cup"},
    [27] = {item = "Flan Meat", exact = 10, group = "Zerde", keyItem = "Zerde's Cup"},
    [28] = {item = "Black Pudding", exact = 1, group = "Zerde", keyItem = "Zerde's Cup"},
    -- Tier 3
    [29] = {item = "Sovereign Behemoth's Hide", unique = true, exact = 1, keyItem = "Maju's Claw"},
    [30] = {item = "Tolba's Shell", unique = true, exact = 1, keyItem = "Neak's Treasure"},
    [31] = {item = "Hidhaegg's Scale", unique = true, exact = 1, keyItem = "Yakshi's Scroll"},
    -- Tier 2
    [32] = {item = "Gramk-Droog's grand coffer", unique = true, exact = 1, keyItem = "Bashmu's Trinket"},
    [33] = {item = "Ignor-Mnt's grand coffer", unique = true, exact = 2, keyItem = "Gajasimha's Mane"},
    [34] = {item = "Durs-Vike's grand coffer", unique = true, exact = 2, keyItem = "Ironside's Maul"},
    [35] = {item = "Liij-Vok's grand coffer", unique = true, exact = 2, keyItem = "Old Shuck's Tuft"},
    [36] = {item = "Tryl-Wuj's grand coffer", unique = true, exact = 2, keyItem = "Sarsaok's Hoard"},
    [37] = {item = "Ymmr-Ulvid's grand coffer", unique = true, exact = 2, keyItem = "Strophadia's Pearl"},
    -- Tier 1 (BG-Wiki): any one of these; pick the NM in Shiftrix's menu
    [38] = {item = "Behem. Leather", unique = true, exact = 1, keyItemPool = "ReisenjimaT1"},
    [39] = {item = "Bladefish", unique = true, exact = 1, keyItemPool = "ReisenjimaT1"},
    [40] = {item = "Turtle Soup", unique = true, exact = 1, keyItemPool = "ReisenjimaT1"},
    [41] = {item = "Ancient Lumber", unique = true, exact = 2, keyItemPool = "ReisenjimaT1"},
    -- Gear: only traded when named, e.g. //qt2 gold obi (never by a plain //qt2)
    [42] = {item = "Demon's Knife", unique = true, exact = 1, explicitOnly = true, keyItemPool = "ReisenjimaT1"},
    [43] = {item = "Gold Bangles", unique = true, exact = 1, explicitOnly = true, keyItemPool = "ReisenjimaT1"},
    [44] = {item = "Gold Obi", unique = true, exact = 1, explicitOnly = true, keyItemPool = "ReisenjimaT1"},
    [45] = {item = "Darksteel Buckler", unique = true, exact = 1, explicitOnly = true, keyItemPool = "ReisenjimaT1"}
}

tradeGroup.TreasureCoffer = {
    -- Status: Tested in Oztroja
    NPC = {
        {name = "Treasure Coffer"}
    },
    [1] = {item = "Ozt. Coffer Key", unique = true, zone = "Castle Oztroja"},
    [2] = {item = "Davoi Coffer Key", unique = true, zone = "Monastic Cavern"},
    [3] = {item = "Bdx. Coffer Key", unique = true, zone = "Bedeaux"},
    [4] = {item = "Nest Coffer Key", unique = true, zone = "Crawlers' Nest"},
    [5] = {item = "Eld. Coffer Key", unique = true, zone = "The Eldieme Necropolis"},
    [6] = {item = "Grl. Coffer Key", unique = true, zone = "Garlaige Citadel"},
    [7] = {item = "Zvahl Coffer Key", unique = true, zone = "Castle Zvahl Baileys"},
    [8] = {item = "Ugl. Coffer Key", unique = true, zone = "Temple of Uggalepih"},
    [9] = {item = "Den Coffer Key", unique = true, zone = "Den of Rancor"},
    [10] = {item = "Kuftal Coffer Key", unique = true, zone = "Kuftal Tunnel"},
    [11] = {item = "Byd. Coffer Key", unique = true, zone = "The Boyahda Tree"},
    [12] = {item = "Cld. Coffer Key", unique = true, zone = "Ifrit's Cauldron"},
    [13] = {item = "Qsd. Coffer Key", unique = true, zone = "Quicksand Caves"},
    [14] = {item = "Tor. Coffer Key", unique = true, zone = "Toraimarai Canal"},
    [15] = {item = "Ru'Aun Coffer Key", unique = true, zone = "Ru'Aun Gardend"},
    [16] = {item = "Grotto Coffer Key", unique = true, zone = "Sea Serpent Grotto"},
    [17] = {item = "Vlg. Coffer Key", unique = true, zone = "Ve'Lugannon Palace"},
    [18] = {item = "Ntn. Coffer Key", unique = true, zone = "Newton Movapolos"},
    [19] = {item = "Thief's Tools", unique = true, exact = 1},
    [20] = {item = "Living Key", unique = true, exact = 1},
    [21] = {item = "Skeleton Key", unique = true, exact = 1}
}

tradeGroup.TreasureChest = {
    -- Status: Untested
    NPC = {
        {name = "Treasure Chest"}
    },
    {item = "Gls. Chest Key", unique = true, zone = "Fort Ghelsba"},
    {item = "Plb. Chest Key", unique = true, zone = "Palborough Mines"},
    {item = "Gds. Chest Key", unique = true, zone = "Giddeus"},
    {item = "Rnp. Chest Key", unique = true, zone = "King Ranperre's Tomb"},
    {item = "Dgr. Chest Key", unique = true, zone = "Dangruf Wadi"},
    {item = "Hrt. Chest Key", unique = true, zone = "Outer Horutoto Ruines"},
    {item = "Hrt. Chest Key", unique = true, zone = "Inner Horutoto Ruines"},
    {item = "Ordelle Chest Key", unique = true, zone = "Ordelle's Caves"},
    {item = "Gusgen Chest Key", unique = true, zone = "Gusgen Mines"},
    {item = "Shk. Chest Key", unique = true, zone = "Maze of Shakhrami"},
    {item = "Davoi Chest Key", unique = true, zone = "Davoi"},
    {item = "Bdx. Chest Key", unique = true, zone = "Beadeaux"},
    {item = "Oztroja Chest Key", unique = true, zone = "Castle Oztroja"},
    {item = "Dlk. Chest Key", unique = true, zone = "Middle Delkfutt's Tower"},
    {item = "Dlk. Chest Key", unique = true, zone = "Upper Delkfutt's Tower"},
    {item = "Fei'Yin Chest Key", unique = true, zone = "Fei'Yin"},
    {item = "Zvahl Chest Key", unique = true, zone = "Castle Zvahl Baileys"},
    {item = "Zvahl Chest Key", unique = true, zone = "Castle Zvahl Keep"},
    {item = "Eldieme Chest Key", unique = true, zone = "The Eldieme Necropolis"},
    {item = "Nest Chest Key", unique = true, zone = "Crawler's Nest"},
    {item = "Garlaige Chest Key", unique = true, zone = "Garlaige Citadel"},
    {item = "Grotto Chest Key", unique = true, zone = "Sea Serpent Grotto"},
    {item = "Onzozo Chest Key", unique = true, zone = "Labyrinth of Onzozo"},
    {item = "Scr. Chest Key", unique = true, zone = "Sacrarium"},
    {item = "Oldton Chest Key", unique = true, zone = "Oldton Movapolos"},
    {item = "Pso. Chest Key", unique = true, zone = "Pso'Xja"}
}

tradeGroup.MogHouseMoogle = {
    -- Status: Tested in Bastok and Whitegate
    NPC = {
        {name = "Moogle", zone = "Port Jeuno", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Lower Jeuno", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Upper Jeuno", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Ru'lude Gardens", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Bastok Markets", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Bastok Mines", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Port Bastok", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Windurst Woods", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Windurst Waters", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Windurst Walls", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Port Windurst", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "South San d'Oria", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "North San d'Oria", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Port San d'Oria", x = 0, y = 1.5, z = 0},
        {name = "Moogle", zone = "Aht Urhgan Whitegate", x = 0.00, y = 1.50, z = 0.00}
    },
    {item = "Imp. Brz. Piece", unique = true, exact = 1}
}

tradeGroup.FestiveMoogle = {
    -- Status: Tested Red in Bastok
    NPC = {
        {name = "Festive Moogle"}
    },
    {item = "Mog Pell (Gold)", unique = true, exact = 1},
    {item = "Mog Pell (Green)", unique = true, exact = 1},
    {item = "Mog Pell (Marble)", unique = true, exact = 1},
    {item = "Mog Pell (Ochre)", unique = true, exact = 1},
    {item = "Mog Pell (Rainbow)", unique = true, exact = 1},
    {item = "Mog Pell (Red)", unique = true, exact = 1},
    {item = "Mog Pell (Silver)", unique = true, exact = 1}
}

tradeGroup.TrustCipher = {
    -- Status: Testing complete
    NPC = {
        {name = "Wetata"},
        {name = "Clarion Star"},
        {name = "Gondebaud"}
    },
    {item = "Cipher: Zeid", unique = true},
    {item = "Cipher: Lion", unique = true},
    {item = "Cipher: Tenzen", unique = true},
    {item = "Cipher: Mihli", unique = true},
    {item = "Cipher: Valaineral", unique = true},
    {item = "Cipher: Joachim", unique = true},
    {item = "Cipher: Naja", unique = true},
    {item = "Cipher: Rainemard", unique = true},
    {item = "Cipher: Lehko", unique = true},
    {item = "Cipher: Ovjang", unique = true},
    {item = "Cipher: Mnejing", unique = true},
    {item = "Cipher: Sakura", unique = true},
    {item = "Cipher: Luzaf", unique = true},
    {item = "Cipher: Najelith", unique = true},
    {item = "Cipher: Aldo", unique = true},
    {item = "Cipher: Moogle", unique = true},
    {item = "Cipher: Fablinix", unique = true},
    {item = "Cipher: Domina", unique = true},
    {item = "Cipher: Elivira", unique = true},
    {item = "Cipher: Noillurie", unique = true},
    {item = "Cipher: Lhu", unique = true},
    {item = "Cipher: F. Coffin", unique = true},
    {item = "Cipher: S. Sibyl", unique = true},
    {item = "Cipher: Mumor", unique = true},
    {item = "Cipher: Uka", unique = true},
    {item = "Cipher: Lilisette", unique = true},
    {item = "Cipher: Cid", unique = true},
    {item = "Cipher: Rahal", unique = true},
    {item = "Cipher: Koru-Moru", unique = true},
    {item = "Cipher: Kuyin", unique = true},
    {item = "Cipher: Karaha", unique = true},
    {item = "Cipher: Babban", unique = true},
    {item = "Cipher: Abenzio", unique = true},
    {item = "Cipher: Rughadjeen", unique = true},
    {item = "Cipher: Kukki", unique = true},
    {item = "Cipher: Margret", unique = true},
    {item = "Cipher: Gilgamesh", unique = true},
    {item = "Cipher: Areuhat", unique = true},
    {item = "Cipher: Lhe", unique = true},
    {item = "Cipher: Mayakov", unique = true},
    {item = "Cipher: Qultada", unique = true},
    {item = "Cipher: Adelheid", unique = true},
    {item = "Cipher: Amchuchu", unique = true},
    {item = "Cipher: Brygid", unique = true},
    {item = "Cipher: Mildaurion", unique = true},
    {item = "Cipher: Semih", unique = true},
    {item = "Cipher: Halver", unique = true},
    {item = "Cipher: Lion II", unique = true},
    {item = "Cipher: Zeid II", unique = true},
    {item = "Cipher: Rongelouts", unique = true},
    {item = "Cipher: Kupofried", unique = true},
    {item = "Cipher: Leonoyne", unique = true},
    {item = "Cipher: Maximilian", unique = true},
    {item = "Cipher: Kayeel", unique = true},
    {item = "Cipher: Robel-Akbel", unique = true},
    {item = "Cipher: Tenzen II", unique = true},
    {item = "Cipher: Prishe II", unique = true},
    {item = "Cipher: Abquhbah", unique = true},
    {item = "Cipher: Nashmeira II", unique = true},
    {item = "Cipher: Lilisette II", unique = true},
    {item = "Cipher: Balamor", unique = true},
    {item = "Cipher: Selh'teus", unique = true},
    {item = "Cipher: Ingrid II", unique = true},
    {item = "Cipher: August", unique = true},
    {item = "Cipher: Rosulatia", unique = true},
    {item = "Cipher: Mumor II", unique = true},
    {item = "Cipher: Ullegore", unique = true},
    {item = "Cipher: Teodor", unique = true},
    {item = "Cipher: Makki", unique = true},
    {item = "Cipher: King", unique = true},
    {item = "Cipher: Morimar", unique = true},
    {item = "Cipher: Darrcuiln", unique = true},
    {item = "Cipher: Arciela II", unique = true},
    {item = "Cipher: Iroha", unique = true},
    {item = "Cipher: Iroha II", unique = true},
    {item = "Cipher: Shantotto II", unique = true},
    {item = "Cipher: Ark HM", unique = true},
    {item = "Cipher: Ark TT", unique = true},
    {item = "Cipher: Ark MR", unique = true},
    {item = "Cipher: Ark EV", unique = true},
    {item = "Cipher: Ark GK", unique = true},
    {item = "Cipher: Monberaux", unique = true}
}

tradeGroup.Einherjar = {
    -- Status: Untested
    NPC = {
        {name = "Entry Gate"}
    },
    [1] = {item = "Glowing Lamp", unique = true},
    [2] = {item = "Smoldering Lamp", unique = true}
}

tradeGroup.IronGate = {
    -- Status: Testing complete
    NPC = {
        {name = "Iron Gate"}
    },
    {item = "Lamian Fang Key"}
}

tradeGroup.FearOfTheDark = {
    -- Status: Untested
    NPC = {
        {name = "Secodiand"}
    },
    {item = "Bat Wing", exact = 2}
}

tradeGroup.ThickShells = {
    -- Status: Untested
    NPC = {
        {name = "Vounebariont"}
    },
    {item = "Beetle Shell", exact = 5}
}

tradeGroup.TigersTeeth = {
    -- Status: Untested
    NPC = {
        {name = "Taumila"}
    },
    {item = "Black Tiger Fang", exact = 3}
}

tradeGroup.PostmanAlwaysKOsTwice = {
    -- Status: Untested
    NPC = {
        {name = "Ambrosius"}
    },
    {item = "Damp Envelope", unique = true},
    {item = "Muddy Bar Tab", unique = true},
    {item = "Odd Postcard", unique = true},
    {item = "Torn Epistle", unique = true}
}

tradeGroup.SoulOfTheMatter = {
    -- Status: Untested
    NPC = {
        {name = "Cleades"}
    },
    {item = "Gauger Plate", exact = 1}
}

tradeGroup.UnbreakHisHeart = {
    -- Status: Untested
    NPC = {
        {name = "Joulet", zone = "Abyssea - La Theine", x = -35.88, y = 176.33, z = 33.75}
    },
    {item = "Willow Fishing Rod", exact = 1}
}

tradeGroup.ItSetsMyHeartAflutter = {
    -- Status: Untested
    NPC = {
        {name = "Saldinor"}
    },
    {item = "Twitherym Wing", exact = 2}
}

tradeGroup.AGoodPairOfCrocs = {
    -- Status: Untested
    NPC = {
        {name = "Felmsy"}
    },
    {item = "Velkk Mask", unique = true, max = 1},
    {item = "Velkk Necklace", unique = true, max = 1}
}

tradeGroup.AShotInTheDark = {
    -- Status: Untested
    NPC = {
        {name = "Pudith"}
    },
    {item = "Umbril Ooze", max = 1}
}

tradeGroup.MogGardenTree = {
    -- Status: Untested
    NPC = {
        {name = "Arboreal Grove", zone = "Mog Garden"}
    },
    {item = "Florid Leaf Mold", unique = true, max = 1}
}

tradeGroup.MogGardenStone = {
    -- Status: Testing complete
    NPC = {
        {name = "Mineral Vein", zone = "Mog Garden"}
    },
    {item = "Rockoil", unique = true, max = 1}
}

tradeGroup.LoggingPoint = {
    -- Status: Testing Complete, cannot loop
    NPC = {
        {name = "Logging Point"}
    },
    {item = "Hatchet", unique = true, max = 1}
}

tradeGroup.MiningPoint = {
    -- Status: Testing Complete, cannot loop
    NPC = {
        {name = "Mining Point"}
    },
    {item = "Pickaxe", unique = true, max = 1}
}

tradeGroup.HarvestingPoint = {
    -- Status: Testing Complete, cannot loop
    NPC = {
        {name = "Harvesting Point"}
    },
    {item = "Sickle", unique = true, max = 1}
}

-- ABYSSEA - ATTOHWA

tradeGroup.AbysseaAttohwaPallidPercy = {
    -- Status: Confirmed
    NPC = {
        {name = "???", zone = "Abyssea - Attohwa", x = 281.06, y = 174.01, z = 20.60}
    },
    {item = "Blanched Silver"}
}

tradeGroup.AbysseaAttohwaWherwetrice = {
    -- Status: Confirmed
    NPC = {
        {name = "???", zone = "Abyssea - Attohwa", x = 198.04, y = 108.71, z = 20.36}
    },
    {item = "Mngl. Ck. Skin"}
}

-- ABYSSEA - GRAUBERG

tradeGroup.AbysseaGraubergFleshflayerKillakriq = {
    -- Status: Confirmed
    NPC = {
        {name = "???", zone = "Abyssea - Grauberg", x = 397.00, y = -436.00, z = 40.00}
    },
    {item = "Goblin Rope"}
}

tradeGroup.AbysseaGraubergBomblixFlamefinger = {
    -- Status: Confirmed
    NPC = {
        {name = "???", zone = "Abyssea - Grauberg", x = 556.00, y = -318.00, z = 24.00}
    },
    {item = "Goblin Oil"},
    {item = "Goblin Gunpowder"}
}

-- ABYSSEA - ALTEPA

tradeGroup.AbysseaAltepaChickcharney = {
    -- Status: Confirmed
    NPC = {
        {name = "???", zone = "Abyssea - Altepa", x = 36.00, y = -240.00, z = 0.00}
    },
    {item = "H.Q. Cktrice. Skin"}
}

-- ABYSSEA - MISAREAUX

tradeGroup.AbysseaMisareauxNehebkau = {
    -- Status: Confirmed
    NPC = {
        {name = "???", zone = "Abyssea - Misareaux", x = 321.22, y = -354.06, z = 23.97}
    },
    {item = "Hd. Raptor Skin"}
}

tradeGroup.AbysseaCepKamuy = {
    -- Status: Confirmed
    NPC = {
        {name = "???", zone = "Abyssea - Misareaux", x = -161.13, y = 638.61, z = -15.55}
    },
    {item = "Orbn. Cheekmeat"}
}

-- ABYSSEA - VUNKERL

tradeGroup.AbysseaVunkerlSeps = {
    -- Status: Confirmed
    NPC = {
        {name = "???", zone = "Abyssea - Vunkerl", x = -239.75, y = -717.55, z = -39.98}
    },
    {item = "Opaque Wing"}
}

--[[

	tradeGroup. = {  -- Status: Untested
		NPC = {
			{name = ''},
		},

		{item = ''},
	}



	To Add
	-------
	Abyssea.... dear god...
	Storage Slips - Create method of saving already-attempted items, otherwise it'll trade the same thing over and over if the item is already stored



]]

--[[
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any
means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the
software to the public domain. We make this dedication for the benefit
of the public at large and to the detriment of our heirs and
successors. We intend this dedication to be an overt act of
relinquishment in perpetuity of all present and future rights to this
software under copyright law.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR
OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

For more information, please refer to <http://unlicense.org/>
]]

-- The window and the QT button (LinkUI). Loaded last so it sees every trade table above.
QTUI = require("qt2ui")
