-- EnchantShopper: plan enchants for your gear, buy the mats, hand them to an enchanter.
-- Core: saved data, item/enchant matching, costs, the plan, enchanters, trade chat watch.
local ADDON, ns = ...

ns.CALLER = "EnchantShopper"
ns.LIST_NAME = "EnchantShopper"
local PREFIX = "|cff66ccffEnchantShopper:|r "

local band, lshift = bit.band, bit.lshift
local SEEN_MAX, SEEN_MAX_AGE = 30, 24 * 3600
local RECENT_MAX = 10

local DB, CHAR -- account-wide table, this character's table

function ns.Print(msg) print(PREFIX .. tostring(msg)) end

-- Chat text and sender are secret during chat lockdown: any string op on them raises.
local function IsSecret(v)
    if not issecretvalue then return false end
    local ok, secret = pcall(issecretvalue, v)
    return not ok or secret
end
ns.IsSecret = IsSecret

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function CharKey()
    local name, surname = UnitName("player")
    if surname and surname ~= "" then
        return name .. (CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
    end
    return name or "?"
end

function ns.InitDB()
    EnchantShopper_DB = EnchantShopper_DB or {}
    DB = EnchantShopper_DB
    DB.chars = DB.chars or {}
    DB.enchanters = DB.enchanters or {} -- [name] = { saved = bool, last = time, uses = n }
    DB.seen = DB.seen or {}             -- [name] = { t = time, text = string }
    DB.known = DB.known or {}           -- [name] = { t = time, skill = n, n = count, spells = { [spellID] = true } }
    if DB.watchChat == nil then DB.watchChat = true end
    local key = CharKey()
    DB.chars[key] = DB.chars[key] or {}
    CHAR = DB.chars[key]
    CHAR.plan = CHAR.plan or {}   -- [gear key] = { kind = "spell"|"item", id = n, itemID = n }
    CHAR.extra = CHAR.extra or {} -- item IDs added by hand (items in the bags)
    ns.db, ns.char = DB, CHAR
end

---------------------------------------------------------------------------
-- Money and item helpers
---------------------------------------------------------------------------
function ns.Money(copper)
    if not copper then return "?" end
    copper = math.floor(copper + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g >= 10 then return ("%d|cffffd700g|r"):format(g) end
    if g > 0 then return ("%d|cffffd700g|r %d|cffc7c7cfs|r"):format(g, s) end
    if s > 0 then return ("%d|cffc7c7cfs|r %d|cffeda55fc|r"):format(s, c) end
    return ("%d|cffeda55fc|r"):format(c)
end

function ns.ItemName(itemID)
    local name = C_Item.GetItemNameByID(itemID)
    if name then return name end
    C_Item.RequestLoadItemDataByID(itemID)
    return ns.MAT_NAMES[itemID] or ("item " .. itemID)
end

function ns.Owned(itemID)
    return C_Item.GetItemCount(itemID, true) or 0 -- bags and bank
end

function ns.HasAuctionator()
    return Auctionator and Auctionator.API and Auctionator.API.v1 and true or false
end

-- Lowest known buyout in copper, or nil when Auctionator has no price (or isn't loaded).
function ns.Price(itemID)
    if not ns.HasAuctionator() or not Auctionator.API.v1.GetAuctionPriceByItemID then return nil end
    local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, ns.CALLER, itemID)
    if ok and type(price) == "number" and price > 0 then return price end
    return nil
end

-- "item:<id>:<enchant id>:..." -> item ID, permanent enchant ID (0 when none).
function ns.ParseLink(link)
    if type(link) ~= "string" then return nil, 0 end
    local id, ench = link:match("item:(%d+):(%d*)")
    return tonumber(id), tonumber(ench) or 0
end

---------------------------------------------------------------------------
-- Which enchants fit which item
---------------------------------------------------------------------------
-- fit = { item class, inventory-type mask, subclass mask }; a mask of 0 means "any".
function ns.Fits(fit, classID, subClassID, invType)
    if fit[1] ~= classID then return false end
    if fit[2] ~= 0 and not (invType and band(fit[2], lshift(1, invType)) ~= 0) then return false end
    if fit[3] ~= 0 and not (subClassID and band(fit[3], lshift(1, subClassID)) ~= 0) then return false end
    return true
end

-- Some use-items are for one class only (the Zul'Gurub enchants): classes is a bit mask, bit = class ID - 1.
function ns.ClassCanUse(useItem, classID)
    if not useItem.classes or type(classID) ~= "number" then return true end
    return band(useItem.classes, lshift(1, classID - 1)) ~= 0
end

local byEnchantID -- [enchant ID] = display name, for "what is on this item now"
local function EnchantLabel(enchID)
    if not byEnchantID then
        byEnchantID = {}
        for _, e in ipairs(ns.ENCHANTS) do byEnchantID[e.ench] = byEnchantID[e.ench] or ns.ShortName(e) end
        for _, u in ipairs(ns.USE_ITEMS) do byEnchantID[u.ench] = byEnchantID[u.ench] or u.name end
    end
    return byEnchantID[enchID]
end

-- "Enchant Gloves - Superior Agility" -> "Superior Agility" (localized spell name when cached).
function ns.ShortName(e)
    local name = C_Spell.GetSpellName(e.spell) or e.name
    return name:match("^.- %- (.+)$") or name
end

-- What an option does. The client tables name most effects ("Agility +15"), but for about twenty
-- enchants the entry is just the enchant's name ("Fiery Weapon"): there the spell's own description
-- is used, which the client fills in with the real numbers. Empty until the client has it loaded.
function ns.EffectText(opt)
    local own = opt.spell and opt.name:match(" %- (.+)$") or opt.name
    if opt.effect ~= "" and opt.effect ~= own then return opt.effect end
    if not opt.spell then return "" end
    local desc = C_Spell.GetSpellDescription(opt.spell)
    if not desc or desc == "" then
        C_Spell.RequestLoadSpellData(opt.spell)
        return ""
    end
    desc = desc:gsub("[\r\n]+", " "):gsub("^Permanently enchant ", ""):gsub("^Enchant ", "")
    return desc
end

-- Asks the client at login for every description EffectText will need, so the list is not blank
-- the first time the window opens.
function ns.PreloadEffects()
    for _, e in ipairs(ns.ENCHANTS) do ns.EffectText(e) end
end

function ns.OptionName(opt)
    if opt.spell then return ns.ShortName(opt) end
    return C_Item.GetItemNameByID(opt.item) or opt.name
end

-- Enchants and use-items that fit a gear entry: two lists.
function ns.OptionsFor(g)
    local spells, items = {}, {}
    for _, e in ipairs(ns.ENCHANTS) do
        if ns.Fits(e.fit, g.classID, g.subClassID, g.invType) then spells[#spells + 1] = e end
    end
    local _, _, playerClass = UnitClass("player")
    for _, u in ipairs(ns.USE_ITEMS) do
        if ns.Fits(u.fit, g.classID, g.subClassID, g.invType) and ns.ClassCanUse(u, playerClass) then
            items[#items + 1] = u
        end
    end
    return spells, items
end

local function HasOptions(classID, subClassID, invType)
    for _, e in ipairs(ns.ENCHANTS) do
        if ns.Fits(e.fit, classID, subClassID, invType) then return true end
    end
    for _, u in ipairs(ns.USE_ITEMS) do
        if ns.Fits(u.fit, classID, subClassID, invType) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Gear list: equipped items plus items added by hand
---------------------------------------------------------------------------
local function FindInBags(itemID)
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local link = C_Container.GetContainerItemLink(bag, slot)
            if link and ns.ParseLink(link) == itemID then return link end
        end
    end
end

local function GearEntry(key, itemRef, link, slot)
    local itemID, _, _, equipLoc, icon, classID, subClassID = C_Item.GetItemInfoInstant(itemRef)
    if not itemID then return nil end
    local invType = C_Item.GetItemInventoryTypeByID(itemID)
    if not HasOptions(classID, subClassID, invType) then return nil end
    local _, enchID = ns.ParseLink(link)
    return {
        key = key, slot = slot, link = link, itemID = itemID, icon = icon,
        classID = classID, subClassID = subClassID, invType = invType,
        slotName = (equipLoc and _G[equipLoc]) or "",
        name = (link and link:match("%[(.-)%]")) or C_Item.GetItemNameByID(itemID) or ("item " .. itemID),
        enchID = enchID, enchName = enchID ~= 0 and (EnchantLabel(enchID) or "enchanted") or nil,
        missing = not link, -- an added item that is no longer in the bags
    }
end

function ns.GearList()
    local list = {}
    for slot = 1, 18 do
        local link = slot ~= 4 and GetInventoryItemLink("player", slot)
        if link then
            local g = GearEntry("s:" .. slot, link, link, slot)
            if g then list[#list + 1] = g end
        end
    end
    for _, itemID in ipairs(CHAR.extra) do
        local g = GearEntry("x:" .. itemID, itemID, FindInBags(itemID), nil)
        if g then list[#list + 1] = g end
    end
    -- A plan entry belongs to one item: drop it when another item now sits in that slot.
    local seen = {}
    for _, g in ipairs(list) do
        seen[g.key] = true
        local p = CHAR.plan[g.key]
        if p and p.itemID ~= g.itemID then CHAR.plan[g.key] = nil end
    end
    for key in pairs(CHAR.plan) do
        if not seen[key] then CHAR.plan[key] = nil end
    end
    return list
end

-- Add the item on the cursor (or an item ID) to the list. Returns true when added.
function ns.AddExtra(itemID)
    itemID = tonumber(itemID)
    if not itemID then return false end
    local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
    if not classID or not HasOptions(classID, subClassID, C_Item.GetItemInventoryTypeByID(itemID)) then
        ns.Print("Nothing in the list fits that item.")
        return false
    end
    for _, id in ipairs(CHAR.extra) do
        if id == itemID then return false end
    end
    CHAR.extra[#CHAR.extra + 1] = itemID
    return true
end

function ns.RemoveExtra(itemID)
    for i, id in ipairs(CHAR.extra) do
        if id == itemID then
            table.remove(CHAR.extra, i)
            CHAR.plan["x:" .. itemID] = nil
            return
        end
    end
end

---------------------------------------------------------------------------
-- Costs
---------------------------------------------------------------------------
-- total: all mats at auction price. buy: only what is not owned. unknown: a needed mat has no
-- price, so the figure is a lower bound. haveAll: nothing left to buy.
function ns.OptionCost(opt)
    local c = { total = 0, buy = 0, unknown = false, haveAll = true }
    if opt.spell then
        for _, m in ipairs(opt.mats) do
            local price, missing = ns.Price(m[1]), math.max(0, m[2] - ns.Owned(m[1]))
            if missing > 0 then c.haveAll = false end
            if price then
                c.total = c.total + price * m[2]
                c.buy = c.buy + price * missing
            else
                c.unknown = true
            end
        end
    elseif opt.tradable then
        local price, have = ns.Price(opt.item), ns.Owned(opt.item) > 0
        c.haveAll = have
        if price then
            c.total = price
            c.buy = have and 0 or price
        else
            c.unknown = true
        end
    else
        c.noPrice = true -- bind on pickup: nothing to buy
        c.haveAll = ns.Owned(opt.item) > 0
    end
    return c
end

local optionByKey
function ns.FindOption(kind, id)
    if not optionByKey then
        optionByKey = {}
        for _, e in ipairs(ns.ENCHANTS) do optionByKey["spell" .. e.spell] = e end
        for _, u in ipairs(ns.USE_ITEMS) do optionByKey["item" .. u.item] = u end
    end
    return optionByKey[kind .. id]
end

function ns.PlannedOption(key)
    local p = CHAR.plan[key]
    return p and ns.FindOption(p.kind, p.id) or nil
end

-- Choose an option for a gear entry; choosing the same one again clears it.
function ns.TogglePlan(g, opt)
    local kind, id = opt.spell and "spell" or "item", opt.spell or opt.item
    local p = CHAR.plan[g.key]
    if p and p.kind == kind and p.id == id then
        CHAR.plan[g.key] = nil
    else
        CHAR.plan[g.key] = { kind = kind, id = id, itemID = g.itemID }
    end
end

function ns.ClearPlan() wipe(CHAR.plan) end

-- Everything the plan needs, counted once across all enchants.
-- Returns { count, total, buy, unknown, mats = { { id, need, have, missing, price } ... } }.
function ns.PlanSummary()
    local need, order = {}, {}
    local function add(itemID, n)
        if not need[itemID] then order[#order + 1] = itemID end
        need[itemID] = (need[itemID] or 0) + n
    end
    local s = { count = 0, total = 0, buy = 0, unknown = false, mats = {} }
    for key in pairs(CHAR.plan) do
        local opt = ns.PlannedOption(key)
        if opt then
            s.count = s.count + 1
            if opt.spell then
                for _, m in ipairs(opt.mats) do add(m[1], m[2]) end
            elseif opt.tradable then
                add(opt.item, 1)
            end
        end
    end
    table.sort(order)
    for _, itemID in ipairs(order) do
        local n, have, price = need[itemID], ns.Owned(itemID), ns.Price(itemID)
        local missing = math.max(0, n - have)
        if price then
            s.total = s.total + price * n
            s.buy = s.buy + price * missing
        else
            s.unknown = true
        end
        s.mats[#s.mats + 1] = { id = itemID, need = n, have = have, missing = missing, price = price }
    end
    return s
end

-- Put what is still missing on an Auctionator shopping list (replaces the list of that name).
function ns.SendToAuctionator()
    local s = ns.PlanSummary()
    local missing = {}
    for _, m in ipairs(s.mats) do
        if m.missing > 0 then missing[#missing + 1] = m end
    end
    if #missing == 0 then
        ns.Print(s.count == 0 and "The plan is empty." or "You already own every mat for the plan.")
        return false
    end
    if not ns.HasAuctionator() then
        ns.Print("Auctionator is not loaded. Still to buy:")
        for _, m in ipairs(missing) do print(("  %dx %s"):format(m.missing, ns.ItemName(m.id))) end
        return false
    end
    local api, terms = Auctionator.API.v1, {}
    for _, m in ipairs(missing) do
        local ok, term = pcall(api.ConvertToSearchString, ns.CALLER,
            { searchString = ns.ItemName(m.id), isExact = true, quantity = m.missing })
        if ok and term then terms[#terms + 1] = term end
    end
    local ok, err = pcall(api.CreateShoppingList, ns.CALLER, ns.LIST_NAME, terms)
    if not ok then
        ns.Print("Auctionator refused the list: " .. tostring(err))
        return false
    end
    ns.Print(("Shopping list \"%s\" has %d items. Open it in Auctionator's Shopping tab.")
        :format(ns.LIST_NAME, #terms))
    return true
end

---------------------------------------------------------------------------
-- Enchanters
---------------------------------------------------------------------------
local function Trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

function ns.AddEnchanter(name)
    name = type(name) == "string" and Trim(name) or ""
    if name == "" then return false end
    local e = DB.enchanters[name] or {}
    e.saved = true
    DB.enchanters[name] = e
    return true
end

-- Saved entries lose the star but stay as "recent" if they were used; others go away.
function ns.RemoveEnchanter(name)
    DB.enchanters[name] = nil
    DB.seen[name] = nil
    DB.known[name] = nil
end

function ns.MarkUsed(name)
    if not name or name == "" then return end
    local e = DB.enchanters[name] or {}
    e.last, e.uses = time(), (e.uses or 0) + 1
    DB.enchanters[name] = e
end

-- Three lists for the Enchanters tab: saved, recently used (not saved), seen in trade chat.
function ns.EnchanterSections()
    local saved, recent, seen = {}, {}, {}
    for name, e in pairs(DB.enchanters) do
        local row = { name = name, last = e.last, uses = e.uses }
        if e.saved then saved[#saved + 1] = row elseif e.last then recent[#recent + 1] = row end
    end
    table.sort(saved, function(a, b) return a.name < b.name end)
    table.sort(recent, function(a, b) return a.last > b.last end)
    while #recent > RECENT_MAX do recent[#recent] = nil end
    local now = time()
    for name, s in pairs(DB.seen) do
        if now - s.t > SEEN_MAX_AGE then
            DB.seen[name] = nil
        elseif not DB.enchanters[name] then
            seen[#seen + 1] = { name = name, t = s.t, text = s.text }
        end
    end
    table.sort(seen, function(a, b) return a.t > b.t end)
    return saved, recent, seen
end

---------------------------------------------------------------------------
-- Which enchants an enchanter knows: read from their linked Enchanting window
---------------------------------------------------------------------------
local ENCHANTING = 333

-- With a linked profession window open the client names its owner and flags every recipe as learned
-- or not for that player. Reads the list if it is somebody's Enchanting; returns name and count.
function ns.ReadLinkedSkill()
    local T = C_TradeSkillUI
    if not (T and T.IsTradeSkillLinked and T.GetBaseProfessionInfo and T.GetRecipeInfo) then return end
    local ok, linked, name = pcall(T.IsTradeSkillLinked)
    if not ok or IsSecret(linked) or not linked then return end
    if IsSecret(name) or type(name) ~= "string" or name == "" then return end
    if T.IsTradeSkillReady and not T.IsTradeSkillReady() then return end
    local base = T.GetBaseProfessionInfo()
    if type(base) ~= "table" or base.professionID ~= ENCHANTING then return end
    local spells, n, found = {}, 0, 0
    for _, e in ipairs(ns.ENCHANTS) do
        local info = T.GetRecipeInfo(e.spell)
        if type(info) == "table" then
            found = found + 1
            if info.learned == true then
                spells[e.spell] = true
                n = n + 1
            end
        end
    end
    if found == 0 then return end -- the list has not arrived yet
    local old = DB.known[name]
    DB.known[name] = { t = time(), skill = base.skillLevel, n = n, spells = spells }
    local e = DB.enchanters[name] or {}
    local added = not e.saved
    e.saved = true
    DB.enchanters[name] = e
    if added or not old or old.n ~= n then
        ns.Print(("read %s's Enchanting list: knows %d of %d enchants.%s"):format(name, n, #ns.ENCHANTS,
            added and " Added to your saved enchanters." or ""))
    end
    ns.RefreshSoon()
    return name, n
end

-- How much of the plan an enchanter can do. nil when their list was never read.
function ns.PlanKnowledge(name)
    local k = DB.known[name]
    if not k then return nil end
    local r = { total = 0, have = 0, missing = {}, known = {}, n = k.n, t = k.t }
    for key in pairs(CHAR.plan) do
        local opt = ns.PlannedOption(key)
        if opt and opt.spell then
            r.total = r.total + 1
            if k.spells[opt.spell] then
                r.have = r.have + 1
                r.known[#r.known + 1] = ns.ShortName(opt)
            else
                r.missing[#r.missing + 1] = ns.ShortName(opt)
            end
        end
    end
    table.sort(r.missing)
    table.sort(r.known)
    return r
end

-- Enchanters whose read list has this enchant, and whether any list was read at all.
function ns.KnownBy(spell)
    local names, any = {}, false
    for name, k in pairs(DB.known) do
        any = true
        if k.spells[spell] then names[#names + 1] = name end
    end
    table.sort(names)
    return names, any
end

function ns.Ago(t)
    local d = math.max(0, time() - (t or 0))
    if d < 90 then return "just now" end
    if d < 5400 then return ("%d min ago"):format(d / 60 + 0.5) end
    if d < 129600 then return ("%d h ago"):format(d / 3600 + 0.5) end
    return ("%d days ago"):format(d / 86400 + 0.5)
end

---------------------------------------------------------------------------
-- Whisper the plan
---------------------------------------------------------------------------
-- One line per planned enchant that needs an enchanter, e.g.
-- "Hands: Superior Agility (3x Nexus Crystal, 8x Large Brilliant Shard)".
function ns.PlanLines(gear)
    local lines = {}
    for _, g in ipairs(gear or ns.GearList()) do
        local opt = ns.PlannedOption(g.key)
        if opt and opt.spell then
            local mats = {}
            for _, m in ipairs(opt.mats) do mats[#mats + 1] = m[2] .. "x " .. ns.ItemName(m[1]) end
            local line = ("%s: %s (%s)"):format(g.slotName ~= "" and g.slotName or g.name,
                ns.ShortName(opt), table.concat(mats, ", "))
            lines[#lines + 1] = line:sub(1, 255)
        end
    end
    return lines
end

ns.PLAN_GREETING = "Hi! Could you do these enchants for me? I bring the mats."

-- The opening line can be changed and stays changed (account-wide). nil puts the default back,
-- an empty text sends no opening line.
function ns.Greeting() return DB.greeting or ns.PLAN_GREETING end
function ns.SetGreeting(text)
    if text ~= nil then text = Trim(text) end
    DB.greeting = text ~= ns.PLAN_GREETING and text or nil
end

-- Which enchants are planned on what: edits to the enchant lines last only while this stays the same.
local function PlanSignature()
    local parts = {}
    for _, g in ipairs(ns.GearList()) do
        local opt = ns.PlannedOption(g.key)
        if opt and opt.spell then parts[#parts + 1] = g.key .. "=" .. opt.spell end
    end
    return table.concat(parts, ";")
end

-- The enchant lines as one text, and whether they are the user's edit. An edit made for another
-- plan is dropped.
function ns.PlanBody()
    local ed = CHAR.msgEdit
    if ed and ed.sig == PlanSignature() then return ed.text, true end
    CHAR.msgEdit = nil
    return table.concat(ns.PlanLines(), "\n"), false
end
function ns.SetPlanBody(text)
    if text == nil or text == table.concat(ns.PlanLines(), "\n") then
        CHAR.msgEdit = nil
    else
        CHAR.msgEdit = { sig = PlanSignature(), text = text }
    end
end

-- Every chat line WhisperPlan sends, in order. Empty when no planned enchant needs an enchanter.
function ns.PlanMessage()
    local lines = {}
    if #ns.PlanLines() == 0 then return lines end
    local greeting = ns.Greeting()
    if greeting ~= "" then lines[1] = greeting:sub(1, 255) end
    for line in (ns.PlanBody() .. "\n"):gmatch("(.-)\n") do
        line = Trim(line)
        if line ~= "" then lines[#lines + 1] = line:sub(1, 255) end
    end
    return lines
end

function ns.WhisperPlan(name)
    if not name or name == "" then return end
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        ns.Print("Chat is restricted right now. Try again after the fight.")
        return
    end
    local lines = ns.PlanMessage()
    if #lines == 0 then
        ns.Print("The plan has no enchant that needs an enchanter.")
        return
    end
    for _, line in ipairs(lines) do
        C_ChatInfo.SendChatMessage(line, "WHISPER", nil, name)
    end
end

---------------------------------------------------------------------------
-- Trade chat watch (unverified: anyone can type "enchanter")
---------------------------------------------------------------------------
local TRADE_CHANNEL = 2 -- zoneChannelID of the Trade channel
local SEEKING = { "lf%s*a?n?%s*enchant", "wtb", "looking for", "need", "anyone", "suche", "any enchant" }

function ns.LooksLikeOffer(text)
    local t = text:lower()
    if not (t:find("enchant", 1, true) or t:find("verzauber", 1, true)) then return false end
    for _, pat in ipairs(SEEKING) do
        if t:find(pat) then return false end
    end
    return true
end

function ns.OnChannelMessage(text, sender, zoneChannelID)
    if not DB.watchChat or zoneChannelID ~= TRADE_CHANNEL then return end
    if IsSecret(text) or IsSecret(sender) or type(text) ~= "string" or type(sender) ~= "string" then return end
    if sender == "" or sender == CharKey() or not ns.LooksLikeOffer(text) then return end
    DB.seen[sender] = { t = time(), text = text:sub(1, 120) }
    local n, oldestName, oldest = 0, nil, math.huge
    for name, s in pairs(DB.seen) do
        n = n + 1
        if s.t < oldest then oldestName, oldest = name, s.t end
    end
    if n > SEEN_MAX and oldestName then DB.seen[oldestName] = nil end
    ns.RefreshSoon()
end

---------------------------------------------------------------------------
-- Finished enchants
---------------------------------------------------------------------------
-- Drop plan entries whose item now carries the planned enchant. Returns how many.
function ns.CheckPlanDone(partner)
    local done = 0
    local usedEnchanter = false
    for _, g in ipairs(ns.GearList()) do
        local opt = ns.PlannedOption(g.key)
        if opt and g.enchID == opt.ench then
            CHAR.plan[g.key] = nil
            done = done + 1
            usedEnchanter = usedEnchanter or opt.spell ~= nil
            ns.Print(("%s is on %s. Removed from the plan."):format(ns.OptionName(opt), g.name))
        end
    end
    if usedEnchanter and partner then ns.MarkUsed(partner) end
    if done > 0 then ns.RefreshSoon() end
    return done
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local pending = false
function ns.RefreshSoon()
    if pending then return end
    pending = true
    C_Timer.After(0.2, function()
        pending = false
        if CHAR then ns.CheckPlanDone(ns.RecentPartner and ns.RecentPartner()) end
        if ns.UI_Refresh then ns.UI_Refresh() end
        if ns.Trade_Refresh then ns.Trade_Refresh() end
    end)
end

local skillPending = false
local function ReadSkillSoon()
    if skillPending then return end
    skillPending = true
    C_Timer.After(0.3, function()
        skillPending = false
        ns.ReadLinkedSkill()
    end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, a1, a2, _, _, _, _, a7)
    if event == "ADDON_LOADED" then
        if a1 ~= ADDON then return end
        ns.InitDB()
        for _, e in ipairs({ "CHAT_MSG_CHANNEL", "GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED",
                             "PLAYER_EQUIPMENT_CHANGED", "SPELL_DATA_LOAD_RESULT", "TRADE_SKILL_SHOW",
                             "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
            if C_EventUtils.IsEventValid(e) then self:RegisterEvent(e) end
        end
    elseif event == "PLAYER_LOGIN" then
        ns.PreloadEffects()
    elseif event == "CHAT_MSG_CHANNEL" then
        ns.OnChannelMessage(a1, a2, a7)
    elseif event:sub(1, 12) == "TRADE_SKILL_" then
        ReadSkillSoon()
    else
        ns.RefreshSoon()
    end
end)

SLASH_ENCHANTSHOPPER1, SLASH_ENCHANTSHOPPER2 = "/enchantshopper", "/eshop"
SlashCmdList.ENCHANTSHOPPER = function()
    if ns.UI_Toggle then ns.UI_Toggle() end
end
