-- EnchantShopper: the main window. Tab 1 "Enchants": gear on the left, what fits the selected
-- item on the right with its cost, the plan total at the bottom. Tab 2 "Enchanters".
local _, ns = ...

local WIDTH, HEIGHT = 860, 606
local PAD, GAP = 20, 12        -- window edge to content, and between the two lists
local TOP = 80                 -- y of the first list row, below title and tabs
local GEAR_W, GEAR_H, GEAR_ROWS = 260, 40, 11
local OPT_W, OPT_H, OPT_ROWS = WIDTH - 2 * PAD - GAP - 260, 44, 10
local ENC_W, ENC_H, ENC_ROWS = WIDTH - 2 * PAD, 40, 11

local BLUE, GREEN, ORANGE, GREY, RED = "|cff66ccff", "|cff40d040", "|cffffb000", "|cff999999", "|cffff5555"
local GOLD, WHISPER = "|cffffd100", "|cffff80ff"

-- Flat look: one dark fill, a thin outline, one accent colour.
local ACCENT = { 0.33, 0.62, 0.98 }
local C_BG, C_EDGE, C_HEAD = { 0.075, 0.08, 0.095 }, { 0.2, 0.22, 0.27 }, { 0.11, 0.115, 0.14 }
local C_BTN, C_BTN_HOVER = { 0.17, 0.18, 0.22 }, { 0.25, 0.27, 0.33 }
local C_INPUT = { 0.04, 0.04, 0.05 }
local HEAD_H = 34

local UI -- the frame, created on first use
local state = { tab = 1, selKey = nil, showBound = false, onlyKnown = false }

---------------------------------------------------------------------------
-- A plain list: a fixed set of row buttons showing a window of `items`, scrolled by mouse wheel.
---------------------------------------------------------------------------
local function MakeList(parent, x, w, rowH, nRows, makeRow, fillRow)
    local list = CreateFrame("Frame", nil, parent)
    list:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -TOP)
    list:SetSize(w, rowH * nRows)
    local bg = list:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.035)
    -- Thin thumb on the right edge: shows where the list is scrolled, only when it overflows.
    local thumb = list:CreateTexture(nil, "OVERLAY")
    thumb:SetWidth(3)
    thumb:SetColorTexture(1, 1, 1, 0.25)
    list.rows, list.items, list.offset = {}, {}, 0
    for i = 1, nRows do
        local row = CreateFrame("Button", nil, list)
        row:SetSize(w, rowH)
        row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * rowH)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        -- Selection: an accent tint with a solid bar on the left edge.
        local tint = row:CreateTexture(nil, "BACKGROUND")
        tint:SetAllPoints()
        tint:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
        local bar = row:CreateTexture(nil, "BORDER")
        bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        bar:SetWidth(2)
        bar:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        row.sel = {
            SetShown = function(_, on) tint:SetShown(on) bar:SetShown(on) end,
            Hide = function(self) self:SetShown(false) end,
        }
        row.sel:Hide()
        local hover = row:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
        if i % 2 == 0 then -- faint stripe on every other row
            local stripe = row:CreateTexture(nil, "BACKGROUND", nil, -1)
            stripe:SetAllPoints()
            stripe:SetColorTexture(1, 1, 1, 0.025)
        end
        makeRow(row)
        list.rows[i] = row
    end
    function list:Show_()
        local maxOffset = math.max(0, #self.items - nRows)
        self.offset = math.min(math.max(0, self.offset), maxOffset)
        for i, row in ipairs(self.rows) do
            local item = self.items[i + self.offset]
            row.item = item
            if item then
                fillRow(row, item)
                row:Show()
            else
                row:Hide()
            end
        end
        local total = #self.items
        thumb:SetShown(total > nRows)
        if total > nRows then
            local h = rowH * nRows
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, -h * self.offset / total)
            thumb:SetHeight(h * nRows / total)
        end
    end
    function list:SetItems(items, keepOffset)
        self.items = items
        if not keepOffset then self.offset = 0 end
        self:Show_()
    end
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta * 2
        self:Show_()
    end)
    return list
end

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Fill(tex, c) tex:SetColorTexture(c[1], c[2], c[3], 1) end

-- A filled box with a one-pixel outline, drawn behind a frame's content. Returns the fill.
local function Box(f, fillColor, layer)
    local edge = f:CreateTexture(nil, "BACKGROUND", nil, layer or -8)
    edge:SetAllPoints()
    Fill(edge, C_EDGE)
    local fill = f:CreateTexture(nil, "BACKGROUND", nil, (layer or -8) + 1)
    fill:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    Fill(fill, fillColor)
    return fill
end

local function Button(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 24)
    b.fill = Box(b, C_BTN, 0)
    b:SetNormalFontObject("GameFontHighlightSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b:SetDisabledFontObject("GameFontDisableSmall")
    b:SetText(text)
    b:SetScript("OnEnter", function(self) Fill(self.fill, C_BTN_HOVER) end)
    b:SetScript("OnLeave", function(self) Fill(self.fill, C_BTN) end)
    return b
end

-- A small square checkbox with its label to the right; the label is clickable too.
local function Check(parent, label, labelW)
    local c = CreateFrame("CheckButton", nil, parent)
    c:SetSize(16, 16)
    c:SetHitRectInsets(0, -labelW, 0, 0)
    Box(c, C_INPUT, 0)
    local tick = c:CreateTexture(nil, "ARTWORK")
    tick:SetPoint("TOPLEFT", c, "TOPLEFT", 3, -3)
    tick:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -3, 3)
    Fill(tick, ACCENT)
    c:SetCheckedTexture(tick)
    c.label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.label:SetPoint("LEFT", c, "RIGHT", 6, 0)
    c.label:SetText(label)
    return c
end

local function EditBox(parent, multiLine)
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetAutoFocus(false)
    eb:SetFontObject("ChatFontNormal")
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    if multiLine then
        eb:SetMultiLine(true)
    else
        eb:SetHeight(24)
        eb:SetTextInsets(8, 8, 0, 0)
        Box(eb, C_INPUT, 0)
    end
    return eb
end

-- A text tab: the active one is bright with an accent line under it.
local function Tab(parent, text, w)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, 26)
    b:SetNormalFontObject("GameFontDisable")
    b:SetHighlightFontObject("GameFontHighlight")
    b:SetText(text)
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    b.line:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    b.line:SetHeight(2)
    Fill(b.line, ACCENT)
    function b:SetActive(on)
        self.line:SetShown(on)
        self:SetNormalFontObject(on and "GameFontHighlight" or "GameFontDisable")
    end
    return b
end

-- Window chrome: dark fill, thin outline, a title strip, and (unless noClose) a close button.
-- Returns the title font string.
local function Skin(f, titleText, pad, noClose)
    Box(f, C_BG)
    local strip = f:CreateTexture(nil, "BACKGROUND", nil, -6)
    strip:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    strip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    strip:SetHeight(HEAD_H - 1)
    Fill(strip, C_HEAD)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", strip, "LEFT", pad - 1, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(titleText)
    if not noClose then
        local close = Button(f, "X", 22, 22)
        close:SetPoint("RIGHT", strip, "RIGHT", -6, 0)
        close:SetScript("OnClick", function() f:Hide() end)
    end
    return title
end
ns.UI_Button, ns.UI_Skin, ns.UI_HEAD_H = Button, Skin, HEAD_H

local function HideTip() GameTooltip:Hide() end

---------------------------------------------------------------------------
-- Enchants tab: gear rows
---------------------------------------------------------------------------
local function MakeGearRow(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- crop the icon's built-in border
    row.icon:SetSize(GEAR_H - 10, GEAR_H - 10)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.top = Text(row, "GameFontHighlight")
    row.top:SetPoint("TOPLEFT", row, "TOPLEFT", GEAR_H + 6, -6)
    row.top:SetWidth(GEAR_W - GEAR_H - 12)
    row.bottom = Text(row, "GameFontDisableSmall")
    row.bottom:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", GEAR_H + 6, 6)
    row.bottom:SetWidth(GEAR_W - GEAR_H - 12)
    row:SetScript("OnClick", function(self, button)
        local g = self.item
        if not g then return end
        if button == "RightButton" and not g.slot then
            ns.RemoveExtra(g.itemID)
            if state.selKey == g.key then state.selKey = nil end
        else
            state.selKey = g.key
        end
        ns.UI_Refresh()
    end)
    row:SetScript("OnEnter", function(self)
        local g = self.item
        if not g then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not pcall(GameTooltip.SetHyperlink, GameTooltip, g.link or ("item:" .. g.itemID)) then
            GameTooltip:SetText(g.name)
        end
        if not g.slot then GameTooltip:AddLine("Right-click to remove from the list", 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", HideTip)
end

local function FillGearRow(row, g)
    row.icon:SetTexture(g.icon)
    row.sel:SetShown(g.key == state.selKey)
    local opt = ns.PlannedOption(g.key)
    local status
    if opt then
        status = BLUE .. ns.OptionName(opt) .. "|r"
    elseif g.enchName then
        status = GREEN .. g.enchName .. "|r"
    else
        status = RED .. "Missing Enchant|r"
    end
    local label = g.slotName ~= "" and g.slotName or "Item"
    if not g.slot then label = label .. (g.missing and (RED .. " (not in bags)|r") or " (bags)") end
    row.top:SetText(label .. ": " .. status)
    row.bottom:SetText(g.name)
end

---------------------------------------------------------------------------
-- Enchants tab: option rows (enchants, then items you use yourself)
---------------------------------------------------------------------------
local function MatsText(opt)
    local parts = {}
    for _, m in ipairs(opt.mats) do
        local have = ns.Owned(m[1])
        parts[#parts + 1] = ("%s%dx %s|r"):format(have >= m[2] and GREEN or GREY, m[2], ns.ItemName(m[1]))
    end
    return table.concat(parts, ", ")
end

local function CostTexts(opt)
    local c = ns.OptionCost(opt)
    if c.noPrice then
        return "", c.haveAll and (GREEN .. "in bags|r") or ""
    end
    local top
    if not ns.HasAuctionator() then
        top = GREY .. "no prices|r"
    elseif c.unknown then
        top = c.total > 0 and (ns.Money(c.total) .. ORANGE .. "+|r") or (ORANGE .. "no price|r")
    else
        top = ns.Money(c.total)
    end
    local bottom
    if c.haveAll then
        bottom = GREEN .. "have all|r"
    elseif not ns.HasAuctionator() then
        bottom = GREY .. "mats missing|r"
    else
        bottom = GREY .. "buy|r " .. ns.Money(c.buy) .. (c.unknown and (ORANGE .. "+|r") or "")
    end
    return top, bottom
end

local function OptionTooltip(self)
    local opt = self.item
    if not opt or opt.header then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(opt.spell and (C_Spell.GetSpellName(opt.spell) or opt.name) or ns.OptionName(opt))
    local effect = ns.EffectText(opt)
    if effect ~= "" then GameTooltip:AddLine(effect, 0.1, 1, 0.1, true) end
    if opt.spell then
        for _, m in ipairs(opt.mats) do
            local price = ns.Price(m[1])
            GameTooltip:AddDoubleLine(("%dx %s (have %d)"):format(m[2], ns.ItemName(m[1]), ns.Owned(m[1])),
                price and ns.Money(price * m[2]) or "no price", 1, 1, 1, 1, 1, 1)
        end
        local c = ns.OptionCost(opt)
        if c.unknown then
            GameTooltip:AddLine("A mat has no auction price: the total is a lower bound.", 1, 0.7, 0, true)
        end
        local names, anyRead = ns.KnownBy(opt.spell)
        if #names > 0 then
            GameTooltip:AddLine("Known by: " .. table.concat(names, ", "), 0.25, 0.8, 0.25, true)
        elseif anyRead then
            GameTooltip:AddLine("None of the enchanters whose list you opened knows this.", 1, 0.7, 0, true)
        end
        GameTooltip:AddLine("Needs an enchanter. Click to plan it.", 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine(opt.tradable and "Tradable item: buy it and use it on your gear."
            or "Bind on pickup: you have to earn it yourself.", 1, 1, 1, true)
        if opt.note ~= "" then
            GameTooltip:AddLine("Source: " .. opt.note .. " (unconfirmed)", 0.6, 0.6, 0.6, true)
        end
    end
    GameTooltip:Show()
end

local function MakeOptionRow(row)
    row.top = Text(row, "GameFontHighlight")
    row.top:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -7)
    row.top:SetWidth(OPT_W - 150)
    row.bottom = Text(row, "GameFontDisableSmall")
    row.bottom:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 10, 7)
    row.bottom:SetWidth(OPT_W - 150)
    row.head = Text(row, "GameFontNormal")
    row.head:SetPoint("LEFT", row, "LEFT", 10, -6)
    row.head:SetWidth(OPT_W - 20)
    row.cost = Text(row, "GameFontHighlight", "RIGHT")
    row.cost:SetPoint("TOPRIGHT", row, "TOPRIGHT", -12, -7)
    row.cost:SetWidth(120)
    row.buy = Text(row, "GameFontHighlightSmall", "RIGHT")
    row.buy:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -12, 7)
    row.buy:SetWidth(120)
    row:SetScript("OnClick", function(self)
        local opt = self.item
        if not opt then return end
        if opt.toggle then
            state.showBound = not state.showBound
            ns.UI_Refresh(true)
        elseif not opt.header and UI.selGear then
            ns.TogglePlan(UI.selGear, opt)
            ns.UI_Refresh(true)
        end
    end)
    row:SetScript("OnEnter", OptionTooltip)
    row:SetScript("OnLeave", HideTip)
end

local function FillOptionRow(row, opt)
    row.head:SetShown(opt.header ~= nil)
    if opt.header then
        row.sel:Hide()
        row.head:SetText("|cffffd100" .. opt.header .. "|r" .. (opt.sub and ("  " .. GREY .. opt.sub .. "|r") or ""))
        row.top:SetText("")
        row.bottom:SetText("")
        row.cost:SetText("")
        row.buy:SetText("")
        return
    end
    local g = UI.selGear
    local planned = g and ns.PlannedOption(g.key) == opt
    row.sel:SetShown(planned)
    local name = ns.OptionName(opt)
    local effect = ns.EffectText(opt)
    if effect ~= "" and effect ~= name then name = name .. "  " .. GREY .. effect .. "|r" end
    if g and g.enchID == opt.ench then name = name .. "  " .. GREEN .. "(on the item)|r" end
    row.top:SetText(name)
    if opt.spell then
        row.bottom:SetText(MatsText(opt))
    elseif opt.tradable then
        local have = ns.Owned(opt.item)
        row.bottom:SetText(have > 0 and (GREEN .. "Have " .. have .. "|r") or (GREY .. "Buy it and use it yourself|r"))
    else
        row.bottom:SetText(GREY .. (opt.note ~= "" and opt.note or "Bind on pickup") .. "|r")
    end
    local top, bottom = CostTexts(opt)
    row.cost:SetText(top)
    row.buy:SetText(bottom)
end

local function OptionItems(g)
    local items = {}
    if not g then
        items[1] = { header = "Pick an item on the left" }
        return items
    end
    local spells, useItems = ns.OptionsFor(g)
    -- Cheapest first; enchants without a price go last.
    local cost = {}
    local function key(opt)
        if not cost[opt] then
            local c = ns.OptionCost(opt)
            cost[opt] = (c.noPrice or (c.unknown and c.total == 0)) and math.huge or c.total
        end
        return cost[opt]
    end
    local function byCost(a, b)
        local ka, kb = key(a), key(b)
        if ka ~= kb then return ka < kb end
        return a.name < b.name
    end
    table.sort(spells, byCost)
    table.sort(useItems, byCost)
    local buyable, bound = {}, {}
    for _, u in ipairs(useItems) do
        if u.tradable then buyable[#buyable + 1] = u else bound[#bound + 1] = u end
    end
    if #spells > 0 then
        items[#items + 1] = { header = "From an enchanter" }
        for _, e in ipairs(spells) do items[#items + 1] = e end
    end
    if #buyable > 0 then
        items[#items + 1] = { header = "Items to buy and use yourself" }
        for _, u in ipairs(buyable) do items[#items + 1] = u end
    end
    if #bound > 0 then
        -- Folded away by default: these can't be bought, so they are rarely what you came for.
        items[#items + 1] = { header = ("Quest and reputation rewards (%d)"):format(#bound), toggle = true,
                              sub = state.showBound and "click to hide" or "click to show" }
        if state.showBound then
            for _, u in ipairs(bound) do items[#items + 1] = u end
        end
    end
    if #items == 0 then items[1] = { header = "Nothing fits this item" } end
    return items
end

---------------------------------------------------------------------------
-- Enchanters tab
---------------------------------------------------------------------------
local function MakeEnchanterRow(row)
    row.top = Text(row, "GameFontHighlight")
    row.top:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -6)
    row.top:SetWidth(ENC_W - 240)
    row.bottom = Text(row, "GameFontDisableSmall")
    row.bottom:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 10, 6)
    row.bottom:SetWidth(ENC_W - 240)
    row.act = Button(row, "", 76)
    row.act:SetPoint("RIGHT", row, "RIGHT", -12, 0)
    row.act:SetScript("OnClick", function()
        local e = row.item
        if not e or e.header then return end
        if e.kind == "saved" then ns.RemoveEnchanter(e.name) else ns.AddEnchanter(e.name) end
        ns.UI_Refresh(true)
    end)
    row.whisper = Button(row, "Whisper plan", 110)
    row.whisper:SetPoint("RIGHT", row.act, "LEFT", -6, 0)
    row.whisper:SetScript("OnClick", function()
        local e = row.item
        if e and not e.header then ns.WhisperPlan(e.name) end
    end)
    row:SetScript("OnEnter", function(self)
        local e = self.item
        if not e or e.header then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetText(e.name)
        local k = ns.PlanKnowledge(e.name)
        if not k then
            GameTooltip:AddLine("Recipes unknown. Ask for their Enchanting link and click it: the addon then "
                .. "reads which enchants they know.", 1, 1, 1, true)
        else
            GameTooltip:AddLine(("Enchanting list read %s: knows %d of %d enchants."):format(
                ns.Ago(k.t), k.n, #ns.ENCHANTS), 1, 1, 1, true)
            for _, name in ipairs(k.known) do GameTooltip:AddLine("Knows " .. name, 0.25, 0.8, 0.25) end
            for _, name in ipairs(k.missing) do GameTooltip:AddLine("Does not know " .. name, 1, 0.35, 0.35) end
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", HideTip)
end

-- One short phrase: how much of the plan this enchanter can do.
local function KnowledgeText(name)
    local k = ns.PlanKnowledge(name)
    if not k then return GREY .. "Recipes unknown|r" end
    if k.total == 0 then return ("Knows %d enchants"):format(k.n) end
    if k.have == k.total then
        return GREEN .. (k.total == 1 and "Knows your planned enchant" or ("Knows all %d planned enchants"):format(k.total)) .. "|r"
    end
    return ORANGE .. ("Knows %d of %d planned, not %s"):format(k.have, k.total, table.concat(k.missing, ", ")) .. "|r"
end

local function FillEnchanterRow(row, e)
    if e.header then
        row.top:SetText("|cffffd100" .. e.header .. "|r")
        row.bottom:SetText(e.sub and (GREY .. e.sub .. "|r") or "")
        row.act:Hide()
        row.whisper:Hide()
        return
    end
    row.act:Show()
    row.whisper:Show()
    row.act:SetText(e.kind == "saved" and "Remove" or "Save")
    row.top:SetText(e.name)
    if e.kind == "seen" then
        row.bottom:SetText(ns.Ago(e.t) .. ": " .. e.text)
    elseif e.last then
        row.bottom:SetText(KnowledgeText(e.name) .. GREY .. (", used %s, %d time%s|r"):format(
            ns.Ago(e.last), e.uses or 1, (e.uses or 1) == 1 and "" or "s"))
    else
        row.bottom:SetText(KnowledgeText(e.name) .. GREY .. ", not used yet|r")
    end
end

local function EnchanterItems()
    local saved, recent, seen = ns.EnchanterSections()
    local items = {}
    -- Who can do the whole plan comes first; with the filter on, nobody else is listed.
    local function rank(name)
        local k = ns.PlanKnowledge(name)
        if not k then return 2 end
        return k.have == k.total and 0 or 1
    end
    local function section(header, sub, rows, kind, empty)
        local hidden = 0
        if kind ~= "seen" then
            local kept = {}
            for i, r in ipairs(rows) do
                r.rank, r.pos = rank(r.name), i
                if state.onlyKnown and r.rank ~= 0 then hidden = hidden + 1 else kept[#kept + 1] = r end
            end
            table.sort(kept, function(a, b)
                if a.rank ~= b.rank then return a.rank < b.rank end
                return a.pos < b.pos
            end)
            rows = kept
        end
        if hidden > 0 then
            empty = ("%d hidden: not known to have every planned enchant."):format(hidden)
            sub = empty
        end
        items[#items + 1] = { header = header, sub = #rows == 0 and empty or sub }
        for _, r in ipairs(rows) do
            r.kind = kind
            items[#items + 1] = r
        end
    end
    section("Saved", "", saved, "saved", "Add a name below, or save one from the lists.")
    section("Recently used", "", recent, "recent",
        "Nobody yet: filled in when a planned enchant is done in a trade.")
    section("Seen in trade chat (unverified)", "", seen, "seen",
        ns.db.watchChat and "Nobody yet. Only seen while you are in the Trade channel."
            or "The trade chat watch is off.")
    return items
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
local function SummaryTooltip(self)
    local s = ns.PlanSummary()
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    GameTooltip:SetText("Mats for the whole plan")
    if #s.mats == 0 then GameTooltip:AddLine("Nothing to buy.", 1, 1, 1) end
    for _, m in ipairs(s.mats) do
        local left = ("%dx %s (have %d)"):format(m.need, ns.ItemName(m.id), m.have)
        local right = m.missing == 0 and "have all"
            or (m.price and ("buy %d: %s"):format(m.missing, ns.Money(m.price * m.missing))
                or ("buy %d: no price"):format(m.missing))
        local r, g, b = 1, 1, 1
        if m.missing == 0 then r, g, b = 0.25, 0.8, 0.25 end
        GameTooltip:AddDoubleLine(left, right, r, g, b, r, g, b)
    end
    GameTooltip:Show()
end

-- The plan as a whole, then the exact chat lines "Whisper plan" sends.
local function PreviewText()
    local out = {}
    local function add(s) out[#out + 1] = s end
    add(GOLD .. "Your plan|r")
    local any = false
    for _, g in ipairs(ns.GearList()) do
        local opt = ns.PlannedOption(g.key)
        if opt then
            any = true
            local top = CostTexts(opt)
            add(("%s: %s%s|r%s"):format(g.slotName ~= "" and g.slotName or "Item", BLUE, ns.OptionName(opt),
                top ~= "" and ("  " .. top) or ""))
            add("    " .. GREY .. g.name .. "|r")
            if opt.spell then
                add("    " .. MatsText(opt))
            else
                add("    " .. GREY .. "You use this item yourself: it is not in the whisper.|r")
            end
        end
    end
    if not any then add(GREY .. "Nothing planned yet. Click an enchant on the Enchants tab.|r") end
    local s = ns.PlanSummary()
    if s.count > 0 and ns.HasAuctionator() then
        local plus = s.unknown and (ORANGE .. "+|r") or ""
        add("")
        add(("All mats %s%s, still to buy %s%s"):format(ns.Money(s.total), plus, ns.Money(s.buy), plus))
    end
    return table.concat(out, "\n")
end

local PREVIEW_W = 520
local PREVIEW_INNER = PREVIEW_W - 2 * PAD
local function CreatePreview(parent)
    local p = CreateFrame("Frame", "EnchantShopperPreview", parent)
    p:SetPoint("CENTER", parent, "CENTER", 0, 0)
    p:SetFrameStrata("DIALOG")
    Skin(p, "Plan preview", PAD)
    p:EnableMouse(true) -- clicks must not fall through to the lists underneath
    p.text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.text:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -(HEAD_H + 16))
    p.text:SetWidth(PREVIEW_W - 2 * PAD)
    p.text:SetJustifyH("LEFT")
    p.text:SetJustifyV("TOP")
    p.text:SetWordWrap(true)
    p.text:SetSpacing(4)

    -- The whisper, editable: the opening line, then the enchant lines.
    p.label = Text(p, "GameFontNormal")
    p.label:SetPoint("TOPLEFT", p.text, "BOTTOMLEFT", 0, -16)
    p.label:SetText("Whisper to the enchanter")
    local hint = Text(p, "GameFontDisableSmall", "RIGHT")
    hint:SetPoint("TOPRIGHT", p.text, "BOTTOMRIGHT", 0, -18)
    hint:SetText("click the text to edit it")
    p.greet = EditBox(p)
    p.greet:SetPoint("TOPLEFT", p.label, "BOTTOMLEFT", 0, -8)
    p.greet:SetWidth(PREVIEW_INNER)
    p.greet:SetTextColor(1, 0.5, 1)
    p.bodyBox = CreateFrame("Button", nil, p)
    p.bodyBox:SetPoint("TOPLEFT", p.greet, "BOTTOMLEFT", 0, -6)
    p.bodyBox:SetWidth(PREVIEW_INNER)
    Box(p.bodyBox, C_INPUT, 0)
    p.body = EditBox(p.bodyBox, true)
    p.body:SetPoint("TOPLEFT", p.bodyBox, "TOPLEFT", 8, -8)
    p.body:SetWidth(PREVIEW_INNER - 16)
    p.body:SetTextColor(1, 0.5, 1)
    p.bodyBox:SetScript("OnClick", function() p.body:SetFocus() end)
    -- Same font and width as the box: tells how tall the text is, so the panel can grow with it.
    p.measure = p:CreateFontString(nil, "ARTWORK", "ChatFontNormal")
    p.measure:SetWidth(PREVIEW_INNER - 16)
    p.measure:SetJustifyH("LEFT")
    p.measure:SetAlpha(0)
    p.measure:SetPoint("TOPLEFT", p.bodyBox, "TOPLEFT", 8, -8)
    p.note = Text(p, "GameFontDisableSmall")
    p.note:SetPoint("TOPLEFT", p.bodyBox, "BOTTOMLEFT", 0, -8)
    p.note:SetWidth(PREVIEW_INNER - 100)
    p.note:SetWordWrap(true)
    p.note:SetJustifyV("TOP")
    p.note:SetHeight(24)
    p.reset = Button(p, "Reset text", 90)
    p.reset:SetPoint("TOPRIGHT", p.bodyBox, "BOTTOMRIGHT", 0, -8)

    function p:Layout()
        local body = self.body:GetText()
        self.measure:SetText(body ~= "" and body or " ")
        local bodyH = math.max(44, (self.measure:GetStringHeight() or 0) + 16)
        self.bodyBox:SetHeight(bodyH)
        self.body:SetHeight(bodyH - 16)
        local n, _, edited = #ns.PlanMessage(), ns.PlanBody()
        if n == 0 then
            self.note:SetText("Nothing to send: the plan has no enchant that needs an enchanter.")
        else
            self.note:SetText(("Sent as %d whisper%s, one per line.%s"):format(n, n == 1 and "" or "s",
                edited and " Your edited lines are kept until the plan changes." or ""))
        end
        self:SetSize(PREVIEW_W, HEAD_H + 16 + (self.text:GetStringHeight() or 0) + 16 + 12 + 8 + 24 + 6
            + bodyH + 8 + 24 + PAD)
    end
    p.greet:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        ns.SetGreeting(self:GetText())
        p:Layout()
    end)
    p.greet:SetScript("OnEnterPressed", function() p.body:SetFocus() end)
    p.body:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        ns.SetPlanBody(self:GetText())
        p:Layout()
    end)
    p.reset:SetScript("OnClick", function()
        ns.SetGreeting(nil)
        ns.SetPlanBody(nil)
        p.greet:ClearFocus()
        p.body:ClearFocus()
        ns.UI_Refresh(true)
    end)
    p:Hide()
    return p
end

local function RefreshPreview()
    local p = UI and UI.preview
    if not p or not p:IsShown() then return end
    p.text:SetText(PreviewText())
    -- Never replace text that is being typed.
    if not p.greet:HasFocus() then p.greet:SetText(ns.Greeting()) end
    if not p.body:HasFocus() then p.body:SetText((ns.PlanBody())) end
    p:Layout()
end

local function TogglePreview()
    UI.preview = UI.preview or CreatePreview(UI)
    UI.preview:SetShown(not UI.preview:IsShown())
    RefreshPreview()
end

local function CreateUI()
    local f = CreateFrame("Frame", "EnchantShopperFrame", UIParent)
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    Skin(f, "EnchantShopper", PAD)
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "EnchantShopperFrame") -- Escape closes it

    f.tabs = {}
    for i, label in ipairs({ "Enchants", "Enchanters" }) do
        local b = Tab(f, label, 96)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + (i - 1) * 104, -(HEAD_H + 8))
        b:SetScript("OnClick", function()
            state.tab = i
            ns.UI_Refresh()
        end)
        f.tabs[i] = b
    end
    f.priceNote = Text(f, "GameFontDisableSmall", "RIGHT")
    f.priceNote:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(HEAD_H + 16))
    local rule = f:CreateTexture(nil, "ARTWORK") -- hairline under the tabs
    rule:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(HEAD_H + 34))
    rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(HEAD_H + 34))
    rule:SetHeight(1)
    rule:SetColorTexture(1, 1, 1, 0.08)

    -- Tab 1 ------------------------------------------------------------
    local p1 = CreateFrame("Frame", nil, f)
    p1:SetAllPoints()
    f.gear = MakeList(p1, PAD, GEAR_W, GEAR_H, GEAR_ROWS, MakeGearRow, FillGearRow)
    f.options = MakeList(p1, PAD + GEAR_W + GAP, OPT_W, OPT_H, OPT_ROWS, MakeOptionRow, FillOptionRow)

    local add = Button(p1, "Add item: drop it here", GEAR_W)
    add:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, PAD)
    local function addFromCursor()
        local kind, itemID = GetCursorInfo()
        if kind == "item" then
            ClearCursor()
            if ns.AddExtra(itemID) then state.selKey = "x:" .. itemID end
            ns.UI_Refresh()
        else
            ns.Print("Pick up an item from your bags and drop it on this button.")
        end
    end
    add:SetScript("OnClick", addFromCursor)
    add:SetScript("OnReceiveDrag", addFromCursor)

    f.summary = CreateFrame("Button", nil, p1)
    f.summary:SetPoint("TOPLEFT", f.options, "BOTTOMLEFT", 10, -8)
    f.summary:SetSize(OPT_W - 20, 20)
    f.summary.text = Text(f.summary, "GameFontHighlight")
    f.summary.text:SetAllPoints()
    f.summary:SetScript("OnEnter", SummaryTooltip)
    f.summary:SetScript("OnLeave", HideTip)

    local clear = Button(p1, "Clear plan", 84)
    clear:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
    clear:SetScript("OnClick", function()
        ns.ClearPlan()
        ns.UI_Refresh(true)
    end)
    local send = Button(p1, "Send to Auctionator", 146)
    send:SetPoint("RIGHT", clear, "LEFT", -6, 0)
    send:SetScript("OnClick", function() ns.SendToAuctionator() end)
    local preview = Button(p1, "Preview plan", 110)
    preview:SetPoint("RIGHT", send, "LEFT", -6, 0)
    preview:SetScript("OnClick", TogglePreview)

    -- Tab 2 ------------------------------------------------------------
    local p2 = CreateFrame("Frame", nil, f)
    p2:SetAllPoints()
    f.enchanters = MakeList(p2, PAD, ENC_W, ENC_H, ENC_ROWS, MakeEnchanterRow, FillEnchanterRow)

    local eb = CreateFrame("EditBox", nil, p2)
    eb:SetSize(200, 24)
    eb:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, PAD)
    eb:SetAutoFocus(false)
    eb:SetFontObject("ChatFontNormal")
    eb:SetTextInsets(8, 8, 0, 0)
    Box(eb, { 0.04, 0.04, 0.05 }, 0)
    eb.hint = Text(eb, "GameFontDisableSmall")
    eb.hint:SetPoint("LEFT", eb, "LEFT", 8, 0)
    eb.hint:SetText("Character name")
    eb:SetScript("OnTextChanged", function(self) self.hint:SetShown(self:GetText() == "") end)
    local function addName()
        if ns.AddEnchanter(eb:GetText()) then
            eb:SetText("")
            eb:ClearFocus()
            ns.UI_Refresh(true)
        end
    end
    eb:SetScript("OnEnterPressed", addName)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    local addBtn = Button(p2, "Add enchanter", 110)
    addBtn:SetPoint("LEFT", eb, "RIGHT", 6, 0)
    addBtn:SetScript("OnClick", addName)

    local watch = Check(p2, "Watch trade chat", 100)
    watch:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(PAD + 100), PAD + 4)
    watch:SetScript("OnClick", function(self)
        ns.db.watchChat = self:GetChecked() and true or false
        ns.UI_Refresh(true)
    end)
    f.watch = watch
    local preview2 = Button(p2, "Preview plan", 110)
    preview2:SetPoint("RIGHT", watch, "LEFT", -16, 0)
    preview2:SetScript("OnClick", TogglePreview)
    local only = Check(p2, "Only who knows my plan", 140)
    only:SetPoint("RIGHT", preview2, "LEFT", -(16 + 140), 0)
    only:SetScript("OnClick", function(self)
        state.onlyKnown = self:GetChecked() and true or false
        ns.UI_Refresh()
    end)
    f.only = only

    f.pages = { p1, p2 }
    return f
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
-- keepScroll: stay where the lists are scrolled (after a click inside them).
function ns.UI_Refresh(keepScroll)
    if not UI or not UI:IsShown() then return end
    for i, page in ipairs(UI.pages) do
        page:SetShown(i == state.tab)
        UI.tabs[i]:SetActive(i == state.tab)
    end
    UI.priceNote:SetText(ns.HasAuctionator() and "Prices: Auctionator" or "Auctionator not loaded: no prices")
    if state.tab == 1 then
        local gear = ns.GearList()
        UI.selGear = nil
        for _, g in ipairs(gear) do
            if g.key == state.selKey then UI.selGear = g end
        end
        if not UI.selGear then
            UI.selGear = gear[1]
            state.selKey = UI.selGear and UI.selGear.key or nil
        end
        local sameItem = UI.shownKey == state.selKey
        UI.shownKey = state.selKey
        UI.gear:SetItems(gear, true)
        UI.options:SetItems(OptionItems(UI.selGear), keepScroll and sameItem)
        local s = ns.PlanSummary()
        if s.count == 0 then
            UI.summary.text:SetText(GREY .. "Plan is empty|r")
        elseif not ns.HasAuctionator() then
            UI.summary.text:SetText(("Plan: %d enchant%s"):format(s.count, s.count == 1 and "" or "s"))
        else
            local plus = s.unknown and (ORANGE .. "+|r") or ""
            UI.summary.text:SetText(("Plan: %d enchant%s, mats %s%s, still to buy %s%s"):format(
                s.count, s.count == 1 and "" or "s", ns.Money(s.total), plus, ns.Money(s.buy), plus))
        end
    else
        UI.watch:SetChecked(ns.db.watchChat)
        UI.only:SetChecked(state.onlyKnown)
        UI.enchanters:SetItems(EnchanterItems(), keepScroll)
    end
    RefreshPreview()
end
ns.UI_PreviewText = PreviewText

function ns.UI_Toggle()
    if not ns.db then return end
    UI = UI or CreateUI()
    if UI:IsShown() then
        UI:Hide()
    else
        UI:Show()
        ns.UI_Refresh()
    end
end
