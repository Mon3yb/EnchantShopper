-- Runs the addon's Lua outside the game against small stand-ins for the WoW API.
-- Usage (from the addon folder): luajit tests/run.lua
local failures, checks = 0, 0
local function check(cond, what)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        io.write("FAIL: " .. what .. "\n")
    end
end

---------------------------------------------------------------------------
-- World state the stand-ins read
---------------------------------------------------------------------------
local NOW = 1000000
local items = { -- [itemID] = { classID, subClassID, invType, equipLoc, name }
    [100] = { 4, 2, 10, "INVTYPE_HAND", "Test Gloves" },
    [101] = { 2, 7, 13, "INVTYPE_WEAPON", "Test Sword" },
    [102] = { 4, 1, 5, "INVTYPE_CHEST", "Test Robe" },
    [103] = { 15, 0, 0, "", "Junk" },
}
local equipped = { [10] = "|cffffffff|Hitem:100::::::::60:::::|h[Test Gloves]|h|r",
                   [16] = "|cffffffff|Hitem:101:1900:::::::60:::::|h[Test Sword]|h|r" }
local bags = { "|cffffffff|Hitem:102::::::::60:::::|h[Test Robe]|h|r" }
local owned, prices = {}, {}
local whispers, printed, shoppingList, timers = {}, {}, nil, {}
local secret = {}

_G.INVTYPE_HAND, _G.INVTYPE_WEAPON, _G.INVTYPE_CHEST = "Hands", "One-Hand", "Chest"
_G.CHARACTERNAME_SURNAME_SEPARATOR = " "
function print(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
    printed[#printed + 1] = table.concat(t, " ")
end
function time() return NOW end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
UISpecialFrames, SlashCmdList = {}, {}
function issecretvalue(v) return v == secret end
function UnitName(unit)
    if unit == "player" then return "Tester", "Mctest" end
    if unit == "NPC" then return "Marwyn", "Ashford" end
end
function UnitClass() return "Shaman", "SHAMAN", 7 end
function GetInventoryItemLink(_, slot) return equipped[slot] end
function GetCursorInfo() return nil end
function ClearCursor() end
function GetTradePlayerItemLink() return nil end
function GetTradePlayerItemInfo() return nil end
local function itemID(ref) return type(ref) == "number" and ref or tonumber(ref:match("item:(%d+)")) end
C_Item = {
    GetItemInfoInstant = function(ref)
        local id = itemID(ref)
        local it = items[id]
        if not it then return nil end
        return id, "", "", it[4], 134400, it[1], it[2]
    end,
    GetItemInventoryTypeByID = function(ref) local it = items[itemID(ref)] return it and it[3] end,
    GetItemNameByID = function(ref) local it = items[itemID(ref)] return it and it[5] end,
    RequestLoadItemDataByID = function() end,
    GetItemCount = function(id) return owned[id] or 0 end,
}
local spellLoaded, spellRequests = false, {}
C_Spell = {
    GetSpellName = function() return nil end,
    GetSpellDescription = function(id)
        if id == 13898 and spellLoaded then
            return "Permanently enchant a melee weapon to often strike for 40 additional fire damage."
        end
        return ""
    end,
    RequestLoadSpellData = function(id) spellLoaded = true spellRequests[id] = true end,
}
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and #bags or 0 end,
    GetContainerItemLink = function(_, slot) return bags[slot] end,
}
C_ChatInfo = {
    InChatMessagingLockdown = function() return false end,
    SendChatMessage = function(msg, kind, _, target) whispers[#whispers + 1] = { msg, kind, target } end,
}
C_EventUtils = { IsEventValid = function() return true end }
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function runTimers()
    for _ = 1, 20 do
        if #timers == 0 then return end
        local batch = timers
        timers = {}
        for _, fn in ipairs(batch) do fn() end
    end
    error("timers keep rescheduling")
end
Auctionator = { API = { v1 = {
    GetAuctionPriceByItemID = function(_, id) return prices[id] end,
    ConvertToSearchString = function(_, term) return term.searchString .. ";" .. term.quantity end,
    CreateShoppingList = function(_, name, terms) shoppingList = { name = name, terms = terms } end,
} } }

-- Frames: every method exists and does nothing, except the few whose results the addon reads.
local frames = {}
local function newFrame()
    local f = { scripts = {}, shown = true }
    return setmetatable(f, { __index = function(_, k)
        if k == "Show" then return function(self) self.shown = true end end
        if k == "Hide" then return function(self) self.shown = false end end
        if k == "SetShown" then return function(self, v) self.shown = v and true or false end end
        if k == "IsShown" then return function(self) return self.shown end end
        if k == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
        if k == "SetText" then return function(self, t) self.text_ = t end end
        if k == "GetText" then return function(self) return self.text_ or "" end end
        if k == "SetChecked" then return function(self, v) self.checked = v end end
        if k == "GetChecked" then return function(self) return self.checked end end
        if k == "GetStringHeight" then return function() return 12 end end
        if k == "CreateTexture" or k == "CreateFontString" then return function() return newFrame() end end
        if k == "StartMoving" or k == "StopMovingOrSizing" or k == "ClearFocus" then return function() end end
        if type(k) == "string" and k:match("^%u") then return function() end end -- any other method
        return nil
    end })
end
function CreateFrame(_, name)
    local f = newFrame()
    frames[#frames + 1] = f
    if name then _G[name] = f end
    return f
end
UIParent, GameTooltip = newFrame(), newFrame()

---------------------------------------------------------------------------
-- Load the addon
---------------------------------------------------------------------------
local ns = {}
local firstFrames = {}
for _, file in ipairs({ "Data.lua", "Core.lua", "UI.lua", "Trade.lua" }) do
    local before = #frames
    assert(loadfile(file))("EnchantShopper", ns)
    firstFrames[file] = frames[before + 1]
end
local coreEvents, tradeEvents = firstFrames["Core.lua"].scripts.OnEvent, firstFrames["Trade.lua"].scripts.OnEvent
coreEvents(firstFrames["Core.lua"], "ADDON_LOADED", "EnchantShopper")
check(ns.char ~= nil and EnchantShopper_DB.chars["Tester Mctest"] == ns.char, "character table keyed by full name")

local function enchant(spell)
    for _, e in ipairs(ns.ENCHANTS) do if e.spell == spell then return e end end
end
local AGI, CRUSADER, STATS = enchant(25080), enchant(20034), enchant(20025)
check(AGI and CRUSADER and STATS, "known enchants are in the data")

---------------------------------------------------------------------------
-- Matching
---------------------------------------------------------------------------
check(ns.Fits(AGI.fit, 4, 2, 10), "gloves enchant fits leather gloves")
check(not ns.Fits(AGI.fit, 4, 2, 5), "gloves enchant does not fit a chest")
check(ns.Fits(CRUSADER.fit, 2, 7, 13), "Crusader fits a one-hand sword")
check(not ns.Fits(CRUSADER.fit, 4, 2, 10), "Crusader does not fit gloves")
local id, ench = ns.ParseLink(equipped[16])
check(id == 101 and ench == 1900, "link parse reads item and enchant")
check(select(2, ns.ParseLink(equipped[10])) == 0, "link parse: no enchant is 0")

local gear = ns.GearList()
check(#gear == 2 and gear[1].key == "s:10" and gear[2].key == "s:16", "gear list holds the two equipped items")
check(gear[2].enchName == "Crusader", "current enchant is named")
check(not ns.AddExtra(103), "an item nothing fits is refused")
check(ns.AddExtra(102) and #ns.GearList() == 3, "a bag item can be added")
local robe = ns.GearList()[3]
check(robe.key == "x:102" and not robe.missing and robe.slotName == "Chest", "added item is found in the bags")

-- Effect text: from the tables when they say more than the name, else the spell description.
check(ns.EffectText(AGI) == "Agility +15", "effect text from the tables")
local FIERY = enchant(13898)
check(FIERY.effect == "Fiery Weapon" and ns.EffectText(FIERY) == "", "name-only effect waits for the spell data")
check(ns.EffectText(FIERY) == "a melee weapon to often strike for 40 additional fire damage.",
    "name-only effect uses the spell description")
spellRequests = {}
coreEvents(firstFrames["Core.lua"], "PLAYER_LOGIN")
check(spellRequests[20034] and not spellRequests[25080] and not spellRequests[13898],
    "login preloads only the descriptions still missing")

-- Class-only items: a Shaman (class 7) sees the Shaman head enchant, not the Druid one.
local function useItem(id)
    for _, u in ipairs(ns.USE_ITEMS) do if u.item == id then return u end end
end
check(ns.ClassCanUse(useItem(19786), 7) and not ns.ClassCanUse(useItem(19790), 7), "class-only items are filtered")
check(ns.ClassCanUse(useItem(15564), 7), "an armor kit is for every class")
local _, headItems = ns.OptionsFor({ classID = 4, subClassID = 3, invType = 1 })
local zg = 0
for _, u in ipairs(headItems) do if u.note:find("Zul'Gurub", 1, true) then zg = zg + 1 end end
check(zg == 1, "a head shows one Zul'Gurub class enchant, not nine")

---------------------------------------------------------------------------
-- Costs
---------------------------------------------------------------------------
for i, m in ipairs(AGI.mats) do prices[m[1]] = 100 * i end
local expect = 0
for i, m in ipairs(AGI.mats) do expect = expect + 100 * i * m[2] end
local c = ns.OptionCost(AGI)
check(c.total == expect and c.buy == expect and not c.unknown and not c.haveAll, "cost with nothing owned")
owned[AGI.mats[1][1]] = AGI.mats[1][2] + 5
c = ns.OptionCost(AGI)
check(c.buy == expect - 100 * AGI.mats[1][2], "owned mats are not bought")
prices[AGI.mats[2][1]] = nil
c = ns.OptionCost(AGI)
check(c.unknown and c.total < expect, "a mat without a price marks the total as a lower bound")
prices[AGI.mats[2][1]] = 200
check(ns.Money(1234567):find("123") and ns.Money(nil) == "?", "money text")

-- The plan counts shared mats once against what is owned.
local gloves = gear[1]
ns.TogglePlan(gloves, AGI)
ns.TogglePlan(robe, STATS)
local s = ns.PlanSummary()
check(s.count == 2, "two planned enchants")
local shared
for _, a in ipairs(AGI.mats) do
    for _, b in ipairs(STATS.mats) do
        if a[1] == b[1] then shared = { a[1], a[2] + b[2] } end
    end
end
check(shared ~= nil, "test enchants share a mat")
for _, m in ipairs(s.mats) do
    if m.id == shared[1] then check(m.need == shared[2], "shared mat is added up") end
end
check(ns.SendToAuctionator() and shoppingList.name == "EnchantShopper" and #shoppingList.terms > 0,
    "shopping list is created")
for _, term in ipairs(shoppingList.terms) do
    check(not term:find(tostring(AGI.mats[1][1])) and tonumber(term:match(";(%d+)$")) > 0, "terms carry a quantity")
end
ns.TogglePlan(robe, STATS)
check(ns.PlanSummary().count == 1, "choosing the same enchant again clears it")

---------------------------------------------------------------------------
-- Whisper, enchanters, trade chat
---------------------------------------------------------------------------
ns.WhisperPlan("Marwyn Ashford")
check(#whispers == 2 and whispers[2][3] == "Marwyn Ashford" and whispers[2][1]:find("Hands: Superior Agility", 1, true),
    "plan is whispered, one line per enchant")
local msg, pv = ns.PlanMessage(), ns.UI_PreviewText()
check(#msg == 2 and msg[1] == whispers[1][1] and msg[2] == whispers[2][1], "preview message is exactly what is whispered")
check(pv:find("Your plan", 1, true) and pv:find("Superior Agility", 1, true), "preview shows the plan")
check(ns.PlanBody() == msg[2] and not select(2, ns.PlanBody()), "enchant lines start as the generated text")
ns.SetGreeting("  Hello there ")
ns.SetPlanBody("line one\n\n  line two ")
msg = ns.PlanMessage()
check(#msg == 3 and msg[1] == "Hello there" and msg[2] == "line one" and msg[3] == "line two",
    "an edited whisper is what gets sent, blank lines dropped")
wipe(whispers)
ns.WhisperPlan("Marwyn Ashford")
check(#whispers == 3 and whispers[3][1] == "line two", "the edited text is whispered")
ns.SetGreeting("")
check(#ns.PlanMessage() == 2 and ns.PlanMessage()[1] == "line one", "an empty opening line is left out")
ns.TogglePlan(robe, STATS)
check(not select(2, ns.PlanBody()) and #ns.PlanMessage() == 2, "edited lines are dropped when the plan changes")
ns.TogglePlan(robe, STATS)
check(EnchantShopper_DB.greeting == "", "the opening line outlives a plan change")
ns.SetGreeting(nil)
ns.SetPlanBody(nil)
check(ns.PlanMessage()[1] == ns.PLAN_GREETING and #ns.PlanMessage() == 2, "reset restores the default text")

-- An enchanter's linked Enchanting list: who knows the planned enchant (Superior Agility, 25080).
local link = { linked = true, name = "Venna Brightforge", prof = 333, unknown = { [25080] = true } }
C_TradeSkillUI = {
    IsTradeSkillLinked = function() return link.linked, link.linked and link.name or nil end,
    IsTradeSkillReady = function() return true end,
    GetBaseProfessionInfo = function() return { professionID = link.prof, skillLevel = 300 } end,
    GetRecipeInfo = function(id) return { learned = not link.unknown[id] } end,
}
check(ns.PlanKnowledge("Venna Brightforge") == nil, "no knowledge before a list is read")
link.prof = 165
check(ns.ReadLinkedSkill() == nil, "another profession's link is ignored")
link.prof, link.linked = 333, false
check(ns.ReadLinkedSkill() == nil, "your own profession window is ignored")
link.linked = true
local who, n = ns.ReadLinkedSkill()
check(who == "Venna Brightforge" and n == #ns.ENCHANTS - 1, "a linked Enchanting list is read")
local k = ns.PlanKnowledge("Venna Brightforge")
check(k.total == 1 and k.have == 0 and k.missing[1] == "Superior Agility", "a planned enchant they lack is reported")
check(#ns.KnownBy(25080) == 0 and ns.KnownBy(20034)[1] == "Venna Brightforge", "known-by lists only who has the recipe")
link.unknown = {}
coreEvents(firstFrames["Core.lua"], "TRADE_SKILL_LIST_UPDATE")
runTimers()
k = ns.PlanKnowledge("Venna Brightforge")
check(k.have == 1 and #k.missing == 0, "the list is read again on a tradeskill event")
check(EnchantShopper_DB.enchanters["Venna Brightforge"].saved, "the owner of a read list is saved as an enchanter")
ns.RemoveEnchanter("Venna Brightforge")
check(ns.PlanKnowledge("Venna Brightforge") == nil, "removing an enchanter forgets their list")
check(ns.LooksLikeOffer("Enchanter LFW, Crusader, your mats"), "offer is recognised")
check(ns.LooksLikeOffer("WTS enchanting services, tips welcome"), "WTS offer is recognised")
check(not ns.LooksLikeOffer("LF enchanter for Crusader"), "a request is not an offer")
check(not ns.LooksLikeOffer("WTB Crusader enchant"), "WTB is not an offer")
check(not ns.LooksLikeOffer("WTS Arcanite Bar"), "unrelated chat is ignored")
ns.OnChannelMessage("Enchanter LFW, your mats", "Dorn Hallowmere", 2)
ns.OnChannelMessage("Enchanter LFW", "General Guy", 1)
ns.OnChannelMessage(secret, secret, 2)
ns.OnChannelMessage("Enchanter LFW", "Tester Mctest", 2)
local saved, recent, seen = ns.EnchanterSections()
check(#seen == 1 and seen[1].name == "Dorn Hallowmere", "only trade-channel offers from others are kept")
check(ns.AddEnchanter("  Tessa Brightvale ") and not ns.AddEnchanter("  "), "names are trimmed, empty refused")
ns.AddEnchanter("Dorn Hallowmere")
saved, recent, seen = ns.EnchanterSections()
check(#saved == 2 and #seen == 0, "a saved name leaves the unverified list")

---------------------------------------------------------------------------
-- Window and trade panel smoke run, then a finished enchant
---------------------------------------------------------------------------
runTimers()
SlashCmdList.ENCHANTSHOPPER()
check(EnchantShopperFrame and EnchantShopperFrame:IsShown(), "slash command opens the window")
for _, f in ipairs(frames) do -- click, hover and scroll everything once
    for _, name in ipairs({ "OnEnter", "OnLeave", "OnMouseWheel" }) do
        if f.scripts[name] then f.scripts[name](f, 1) end
    end
end
for _, f in ipairs(frames) do
    if f.scripts.OnClick and f.item and not f.item.header and (f.item.spell or f.item.item) then
        f.scripts.OnClick(f, "LeftButton") -- plan it
        f.scripts.OnClick(f, "LeftButton") -- and clear it again
    end
end
EnchantShopperFrame.tabs[2].scripts.OnClick()
EnchantShopperFrame.tabs[1].scripts.OnClick()
ns.ClearPlan() -- the clicks above replaced the plan: set it up again
ns.TogglePlan(ns.GearList()[1], AGI)
check(ns.PlanSummary().count == 1, "plan holds one enchant again")

tradeEvents(nil, "TRADE_SHOW")
check(EnchantShopperTradePanel ~= nil, "trade panel shows for a planned enchant")
if not EnchantShopperTradePanel then for _, l in ipairs(printed) do io.write(l .. "\n") end os.exit(1) end
check(EnchantShopperTradePanel.title:GetText() == "EnchantShopper: Marwyn Ashford", "trade partner is named")
tradeEvents(nil, "TRADE_PLAYER_ITEM_CHANGED", 7)
equipped[10] = "|cffffffff|Hitem:100:" .. AGI.ench .. ":::::::60:::::|h[Test Gloves]|h|r"
tradeEvents(nil, "TRADE_CLOSED")
check(not EnchantShopperTradePanel:IsShown(), "trade panel hides when the trade closes")
runTimers()
check(ns.PlanSummary().count == 0, "finished enchant leaves the plan")
saved, recent = ns.EnchanterSections()
check(EnchantShopper_DB.enchanters["Marwyn Ashford"] and #recent == 1 and recent[1].uses == 1,
    "the trade partner becomes recently used")

io.write(("%d checks, %d failed\n"):format(checks, failures))
for _, line in ipairs(printed) do
    if line:find("FAIL", 1, true) then io.write(line .. "\n") end
end
os.exit(failures == 0 and 0 or 1)
