-- EnchantShopper: a panel next to the trade window. Shows, per planned enchant, which item goes
-- into the "will not be traded" slot and which mats to hand over, and notices finished enchants.
local _, ns = ...

local WIDTH = 270
local ENCHANT_SLOT = 7 -- the "will not be traded" slot
local BLUE, GREEN, GREY = "|cff66ccff", "|cff40d040", "|cff999999"

local panel
local partner, tradeOpen, closedAt

local function PartnerName()
    local ok, name, surname = pcall(UnitName, "NPC") -- the trade partner's unit token
    if not ok or type(name) ~= "string" or ns.IsSecret(name) or name == "" then return nil end
    if type(surname) == "string" and not ns.IsSecret(surname) and surname ~= "" then
        return name .. (CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
    end
    return name
end

-- The partner of the open trade, or of one that closed a moment ago (the enchant lands on the
-- item right after the trade completes).
function ns.RecentPartner()
    if tradeOpen or (closedAt and time() - closedAt <= 30) then return partner end
    return nil
end

-- What I have put into the trade: [itemID] = count for slots 1-6, plus the slot 7 item.
local function MySide()
    local given = {}
    for i = 1, ENCHANT_SLOT - 1 do
        local itemID = ns.ParseLink(GetTradePlayerItemLink(i))
        if itemID then
            local _, _, count = GetTradePlayerItemInfo(i)
            given[itemID] = (given[itemID] or 0) + (type(count) == "number" and count or 1)
        end
    end
    local link = GetTradePlayerItemLink(ENCHANT_SLOT)
    local itemID, enchID = ns.ParseLink(link)
    local _, _, _, _, enchantText = GetTradePlayerItemInfo(ENCHANT_SLOT)
    return given, itemID, enchID, type(enchantText) == "string" and enchantText ~= "" and enchantText or nil
end

local function BuildText()
    local given, slotItem, slotEnch, enchantText = MySide()
    local lines, any = {}, false
    for _, g in ipairs(ns.GearList()) do
        local opt = ns.PlannedOption(g.key)
        if opt and opt.spell then
            any = true
            local inSlot = slotItem == g.itemID
            lines[#lines + 1] = ("|cffffd100%s|r: %s"):format(g.slotName ~= "" and g.slotName or g.name,
                ns.ShortName(opt))
            if inSlot and (slotEnch == opt.ench or enchantText) then
                lines[#lines + 1] = GREEN .. "  Enchant is on the item"
                    .. (enchantText and (" (" .. enchantText .. ")") or "") .. ": accept the trade.|r"
            elseif inSlot then
                lines[#lines + 1] = BLUE .. "  Item is in the bottom slot.|r"
            else
                lines[#lines + 1] = GREY .. "  Put " .. g.name .. " in the bottom slot"
                    .. (g.slot and " (unequip it first)" or "") .. ".|r"
            end
            for _, m in ipairs(opt.mats) do
                local n = math.min(given[m[1]] or 0, m[2])
                lines[#lines + 1] = ("  %s%d/%d|r %s"):format(n >= m[2] and GREEN or GREY, n, m[2],
                    ns.ItemName(m[1]))
            end
            lines[#lines + 1] = " "
        end
    end
    return table.concat(lines, "\n"), any
end

local function CreatePanel()
    local f = CreateFrame("Frame", "EnchantShopperTradePanel", UIParent)
    f:SetWidth(WIDTH)
    f:SetFrameStrata("HIGH")
    f:Hide()
    f.title = ns.UI_Skin(f, "EnchantShopper", 12, true)
    f.title:SetWidth(WIDTH - 24)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -(ns.UI_HEAD_H + 10))
    f.text:SetWidth(WIDTH - 24)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    f.text:SetSpacing(2)
    f.whisper = ns.UI_Button(f, "Whisper plan", 120)
    f.whisper:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 12)
    f.whisper:SetScript("OnClick", function()
        if partner then ns.WhisperPlan(partner) end
    end)
    return f
end

function ns.Trade_Refresh()
    if not tradeOpen then return end
    local text, any = BuildText()
    if not any then
        if panel then panel:Hide() end
        return
    end
    panel = panel or CreatePanel()
    local trade = _G.TradeFrame
    panel:ClearAllPoints()
    if trade and trade.IsShown and trade:IsShown() then
        panel:SetPoint("TOPLEFT", trade, "TOPRIGHT", 4, 0)
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 320, 60)
    end
    panel.title:SetText("EnchantShopper" .. (partner and (": " .. partner) or ""))
    panel.text:SetText(text)
    panel:SetHeight(ns.UI_HEAD_H + 10 + panel.text:GetStringHeight() + 12 + 24 + 12)
    panel.whisper:SetEnabled(partner ~= nil)
    panel:Show()
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SHOW", "TRADE_CLOSED", "TRADE_PLAYER_ITEM_CHANGED",
                     "TRADE_TARGET_ITEM_CHANGED", "TRADE_ACCEPT_UPDATE" }) do
    if C_EventUtils.IsEventValid(e) then ev:RegisterEvent(e) end
end
ev:SetScript("OnEvent", function(_, event)
    if not ns.char then return end
    if event == "TRADE_SHOW" then
        tradeOpen, closedAt, partner = true, nil, PartnerName()
        ns.Trade_Refresh()
    elseif event == "TRADE_CLOSED" then
        if tradeOpen then closedAt = time() end
        tradeOpen = false
        if panel then panel:Hide() end
        -- The enchanted item's new link arrives a moment later.
        C_Timer.After(1.5, ns.RefreshSoon)
        C_Timer.After(5, ns.RefreshSoon)
    else
        ns.Trade_Refresh()
    end
end)
