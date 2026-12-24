-- BagForever: single-window bags for WoW 3.3.5a (Interface 30300)
-- All equipped bags (backpack + bags 1-4) in one "Bags" window and
-- the bank (bank container + bank bags) in a matching "Bank" window,
-- both with a search box and quality/type filters. Items can be
-- grouped by category (Equipment, Consumables, ...) with section
-- headers, WoW Forever style; grouping is display-only.

local ADDON_NAME = "BagForever"

local SLOT_SIZE = 37
local SLOT_GAP = 4
local PADDING = 12
local HEADER_HEIGHT = 108  -- title + search box + filter rows
local FOOTER_HEIGHT = 30   -- gold / free slots / junk button
local GROUP_HEADER_HEIGHT = 20  -- category section title row
local GROUP_GAP = 6             -- space after each section

local frame
local searchBox
local footerText
local junkButton
local sortButton
local bankSortButton
local sortState
local buttons = {}
local searchText = ""
local bankFrame
local bankSearchBox
local bankFooterText
local buySlotButton
local bankButtons = {}
local bagHeaders = {}
local bankHeaders = {}
local groupCheck
local bankGroupCheck
local bankBagButtons = {}
local bankSearchText = ""
-- Session-only search filters, one set per window. quality is nil
-- (all) or 0-4 (4 means Epic and above); category is nil (all) or
-- a SortCategory value 1-5 (Misc also matches junk, category 6).
local bagsFilter = { quality = nil, category = nil }
local bankFilter = { quality = nil, category = nil }
local bankOpen = false
local bankClosingFromEvent = false
local bagsOpenedForBank = false
local SuppressDefaultBank
local RestoreDefaultBank
-- Defined with the filter buttons below, but called from Refresh /
-- RefreshBank above; forward-declared so those calls see the local
-- instead of a nil global.
local LayoutFilterButtons
local sellQueue = {}
local sellTimer = 0

-- Slot buttons are secure (SecureActionButtonTemplate) so that
-- right-click item use goes through the secure path instead of
-- tainted addon code calling UseContainerItem, which the game
-- blocks for protected items (blocked-action error). Secure frames and their parents
-- cannot be shown, hidden, moved, scaled or re-attributed during
-- combat, so those operations are deferred until combat ends.
local deferredActions = {}
local pendingRefresh = false
local pendingBankRefresh = false

local function DeferOrRun(action)
    if InCombatLockdown() then
        deferredActions[#deferredActions + 1] = action
    else
        action()
    end
end

local function ShowWindow(window)
    DeferOrRun(function() window:Show() end)
end

local function HideWindow(window)
    DeferOrRun(function() window:Hide() end)
end

local QUALITY_COLORS = ITEM_QUALITY_COLORS

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99BagForever:|r " .. msg)
end

local function GetDB()
    if not BagForeverDB then
        BagForeverDB = {}
    end
    return BagForeverDB
end

-- Category grouping is on by default (Forever style); the Group
-- checkbox in either window switches both windows to a flat grid.
local function GroupedEnabled()
    return GetDB().grouped ~= false
end

local CATEGORY_NAMES = {
    "Equipment", "Consumables", "Trade Goods", "Quest",
    "Miscellaneous", "Junk", "Empty Slots",
}

local function ItemName(link)
    if not link then return nil end
    local name = GetItemInfo(link)
    if name then return name end
    -- item not cached yet: pull the name out of the link itself
    return link:match("%[(.-)%]")
end

local EQUIPMENT_TYPES = {
    ["Armor"] = true, ["Weapon"] = true,
    ["Armadura"] = true, ["Arma"] = true,
}
local CONSUMABLE_TYPES = {
    ["Consumable"] = true, ["Consumível"] = true,
}
local TRADE_TYPES = {
    ["Trade Goods"] = true, ["Gem"] = true, ["Recipe"] = true,
    ["Glyph"] = true, ["Container"] = true, ["Quiver"] = true,
    ["Mercadorias"] = true, ["Gema"] = true, ["Receita"] = true,
    ["Glifo"] = true, ["Recipiente"] = true, ["Aljava"] = true,
}
local QUEST_TYPES = {
    ["Quest"] = true, ["Missão"] = true,
}

local function SortCategory(quality, itemType, itemSubType, equipLoc, isQuest)
    if quality == 0 then return 6 end              -- junk last
    if (equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG")
        or EQUIPMENT_TYPES[itemType] then
        return 1                                   -- equipment
    end
    if CONSUMABLE_TYPES[itemType]
        or itemSubType == "Food & Drink" or itemSubType == "Potion"
        or itemSubType == "Elixir" or itemSubType == "Flask"
        or itemSubType == "Bandage" then
        return 2                                   -- consumables
    end
    if TRADE_TYPES[itemType] or itemSubType == "Reagent" then
        return 3                                   -- trade goods / profession
    end
    if isQuest or QUEST_TYPES[itemType] then
        return 4                                   -- quest
    end
    return 5                                       -- miscellaneous
end

local function MatchesSearch(bag, slot, text)
    if not text or text == "" then return true end
    local link = GetContainerItemLink(bag, slot)
    local name = ItemName(link)
    if not name then return false end
    return name:lower():find(text, 1, true) ~= nil
end

-- Quality/type filter check. Quality comes from GetItemInfo via
-- the item link (container quality is unreliable on some clients);
-- type reuses the sort categories. Combines with text search (AND)
-- in UpdateButton.
local function MatchesFilters(bag, slot, filter)
    if not filter or (filter.quality == nil and filter.category == nil) then
        return true
    end
    local link = GetContainerItemLink(bag, slot)
    if not link then return false end
    local _, _, quality, _, _, itemType, itemSubType, _, equipLoc =
        GetItemInfo(link)
    if filter.quality ~= nil then
        if quality == nil then return false end
        if filter.quality >= 4 then
            if quality < 4 then return false end
        elseif quality ~= filter.quality then
            return false
        end
    end
    if filter.category ~= nil then
        local isQuest = false
        if GetContainerItemQuestInfo then
            isQuest = GetContainerItemQuestInfo(bag, slot)
        end
        local category = SortCategory(quality or 1, itemType,
            itemSubType, equipLoc, isQuest)
        if filter.category == 5 then
            -- Misc also covers junk (category 6)
            if category ~= 5 and category ~= 6 then return false end
        elseif category ~= filter.category then
            return false
        end
    end
    return true
end

local function UpdateButton(button, bag, slot, text, filter)
    button.bag = bag
    button.slot = slot
    -- secure right-click use: type2/bag/slot attributes.
    -- Refresh() is deferred in combat, so this never runs under
    -- combat lockdown; the guard is belt and braces.
    if not InCombatLockdown() then
        button:SetAttribute("type2", "item")
        button:SetAttribute("bag", bag)
        button:SetAttribute("slot", slot)
    end

    local texture, count, locked, quality = GetContainerItemInfo(bag, slot)
    local link = GetContainerItemLink(bag, slot)

    if texture then
        button.icon:SetTexture(texture)
        button.icon:Show()
        if count and count > 1 then
            button.count:SetText(count)
            button.count:Show()
        else
            button.count:Hide()
        end

        local color = quality and QUALITY_COLORS[quality]
        if color and quality > 1 then
            button:SetBackdropBorderColor(color.r, color.g, color.b, 1)
        else
            button:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
        end

        -- quest item marker
        local isQuest = false
        if GetContainerItemQuestInfo then
            isQuest = GetContainerItemQuestInfo(bag, slot)
        end
        if isQuest then
            button.quest:Show()
        else
            button.quest:Hide()
        end

        -- cooldown spiral
        local start, duration, enable = GetContainerItemCooldown(bag, slot)
        if start and start > 0 and duration > 0 and enable == 1 then
            button.cooldown:SetCooldown(start, duration)
            button.cooldown:Show()
        else
            button.cooldown:Hide()
        end

        -- search + quality/type filters (AND), then locked state
        if not MatchesSearch(bag, slot, text)
            or not MatchesFilters(bag, slot, filter) then
            button.icon:SetDesaturated(true)
            button.icon:SetAlpha(0.25)
            button.count:SetAlpha(0.25)
        elseif locked then
            button.icon:SetDesaturated(true)
            button.icon:SetAlpha(0.5)
            button.count:SetAlpha(0.5)
        else
            button.icon:SetDesaturated(false)
            button.icon:SetAlpha(1)
            button.count:SetAlpha(1)
        end
    else
        button.icon:Hide()
        button.count:Hide()
        button.quest:Hide()
        button.cooldown:Hide()
        button:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
    end

    button.link = link
    button:Show()
end

-- Runs before the secure click handler. Left click keeps the
-- insecure interactions (pickup/drag, link, dress up, split -
-- none of them protected); right click does nothing here and is
-- performed by the secure handler from the type2/bag/slot
-- attributes, which is what makes item use, selling and
-- bag<->bank moves work without a blocked-action error.
local function ButtonPreClick(self, mouseButton)
    if mouseButton == "RightButton" then return end
    local bag = self:GetAttribute("bag")
    local slot = self:GetAttribute("slot")
    if bag == nil then bag, slot = self.bag, self.slot end
    if not bag then return end

    if IsShiftKeyDown() and self.link then
        local editBox = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
        if editBox then
            ChatEdit_InsertLink(self.link)
            return
        end
    end

    if IsControlKeyDown() and self.link then
        DressUpItemLink(self.link)
        return
    end

    if IsAltKeyDown() then
        local _, count = GetContainerItemInfo(bag, slot)
        if count and count > 1 and OpenStackSplitFrame then
            self.SplitStack = function(_, splitCount)
                SplitContainerItem(bag, slot, splitCount)
            end
            OpenStackSplitFrame(count, self, "BOTTOMLEFT", "TOPLEFT")
            return
        end
    end

    PickupContainerItem(bag, slot)
end

local function ButtonOnEnter(self)
    if not self.bag then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetBagItem(self.bag, self.slot)
    GameTooltip:Show()
end

local function CreateSlotButton(parent, store, index)
    local name = parent:GetName() .. "Slot" .. index
    local button = CreateFrame("Button", name, parent,
        "SecureActionButtonTemplate")
    button:SetWidth(SLOT_SIZE)
    button:SetHeight(SLOT_SIZE)
    button:SetBackdrop({
        bgFile = "Interface\\Buttons\\UI-EmptySlot",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false,
        edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    button:SetBackdropColor(0.08, 0.08, 0.08, 1)
    button:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetAttribute("type1", nil)
    button:SetAttribute("type2", "item")
    -- do not override OnClick: it belongs to the secure template
    button:SetScript("PreClick", ButtonPreClick)
    button:SetScript("OnDragStart", function(self)
        if self.bag then PickupContainerItem(self.bag, self.slot) end
    end)
    button:SetScript("OnReceiveDrag", function(self)
        if self.bag then PickupContainerItem(self.bag, self.slot) end
    end)
    button:SetScript("OnEnter", ButtonOnEnter)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetPoint("TOPLEFT", 3, -3)
    button.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    button.cooldown:SetAllPoints(button.icon)
    button.cooldown:Hide()

    button.count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    button.count:SetPoint("BOTTOMRIGHT", -2, 2)
    button.count:SetJustifyH("RIGHT")

    button.quest = button:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    button.quest:SetPoint("TOPLEFT", 2, -1)
    button.quest:SetText("!")
    button.quest:SetTextColor(1, 0.82, 0)
    button.quest:Hide()

    store[index] = button
    return button
end

local function CollectSlots(bagIds)
    local slots = {}
    local total, free = 0, 0
    for _, bag in ipairs(bagIds) do
        local size = GetContainerNumSlots(bag)
        if size and size > 0 then
            for slot = 1, size do
                slots[#slots + 1] = { bag = bag, slot = slot }
                total = total + 1
                if not GetContainerItemLink(bag, slot) then
                    free = free + 1
                end
            end
        end
    end
    return slots, total, free
end

-- Display info for grouping: category (SortCategory, 7 = empty),
-- quality and name for ordering inside a section. Display only;
-- grouping never moves items in the bags.
local function EntryGroupInfo(entry)
    local link = GetContainerItemLink(entry.bag, entry.slot)
    if not link then
        return 7, -1, "", 0
    end
    local _, count, _, quality = GetContainerItemInfo(entry.bag, entry.slot)
    local name, _, itemQuality, _, _, itemType, itemSubType, _, equipLoc =
        GetItemInfo(link)
    quality = itemQuality or quality or 1
    local isQuest = false
    if GetContainerItemQuestInfo then
        isQuest = GetContainerItemQuestInfo(entry.bag, entry.slot)
    end
    local category = SortCategory(quality, itemType, itemSubType,
        equipLoc, isQuest)
    return category, quality, name or ItemName(link) or "", count or 1
end

local function CreateGroupHeader(parent, store, index)
    local header = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header:SetJustifyH("LEFT")
    header:SetTextColor(1, 0.82, 0)
    store[index] = header
    return header
end

-- Lay out a slot grid inside a window scroll area; returns width,
-- height. Grouped mode shows category sections with headers
-- (display order only); flat mode is the plain bag order. The
-- window height is clamped to the screen and the grid scrolls
-- (mouse wheel / scrollbar) when the content is taller.
local function LayoutGrid(window, store, headers, slots, text,
        headerHeight, cols, filter)
    local gridWidth = cols * SLOT_SIZE + (cols - 1) * SLOT_GAP
    local child = window.scrollChild

    -- Build the display order: a list of header rows and slot rows.
    local rows = {}
    if GroupedEnabled() then
        local buckets = {}
        for category = 1, 7 do buckets[category] = {} end
        for _, entry in ipairs(slots) do
            local category, quality, name, count = EntryGroupInfo(entry)
            entry.groupQuality = quality
            entry.groupName = name
            entry.groupCount = count
            local bucket = buckets[category]
            bucket[#bucket + 1] = entry
        end
        for category = 1, 7 do
            local bucket = buckets[category]
            if #bucket > 0 then
                if category < 7 then
                    table.sort(bucket, function(a, b)
                        if a.groupQuality ~= b.groupQuality then
                            return a.groupQuality > b.groupQuality
                        end
                        local nameA = a.groupName:lower()
                        local nameB = b.groupName:lower()
                        if nameA ~= nameB then return nameA < nameB end
                        return a.groupCount > b.groupCount
                    end)
                end
                rows[#rows + 1] = { header = CATEGORY_NAMES[category]
                    .. " (" .. #bucket .. ")" }
                for i = 1, #bucket, cols do
                    local row = {}
                    for j = i, math.min(i + cols - 1, #bucket) do
                        row[#row + 1] = bucket[j]
                    end
                    rows[#rows + 1] = row
                end
            end
        end
    else
        for i = 1, #slots, cols do
            local row = {}
            for j = i, math.min(i + cols - 1, #slots) do
                row[#row + 1] = slots[j]
            end
            rows[#rows + 1] = row
        end
    end
    if #rows == 0 then rows[1] = {} end

    -- Content height from the rows.
    local contentHeight = 0
    for _, row in ipairs(rows) do
        if row.header then
            if contentHeight > 0 then
                contentHeight = contentHeight + GROUP_GAP
            end
            contentHeight = contentHeight + GROUP_HEADER_HEIGHT
        else
            contentHeight = contentHeight + SLOT_SIZE + SLOT_GAP
        end
    end
    contentHeight = math.max(SLOT_SIZE, contentHeight - SLOT_GAP)

    -- Clamp the visible grid height to the screen.
    local maxWindowHeight = UIParent:GetHeight() * 0.92
        * UIParent:GetEffectiveScale() / window:GetEffectiveScale()
    local maxContent = math.max(SLOT_SIZE,
        maxWindowHeight - headerHeight - FOOTER_HEIGHT - PADDING)
    local visibleHeight = math.min(contentHeight, maxContent)
    local scrolling = contentHeight > visibleHeight + 1
    local scrollWidth = gridWidth + (scrolling and 22 or 0)
    local width = PADDING * 2 + scrollWidth
    local height = headerHeight + visibleHeight
        + FOOTER_HEIGHT + PADDING
    window:SetWidth(width)
    window:SetHeight(height)

    local scroll = window.scroll
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", PADDING, -headerHeight)
    scroll:SetWidth(scrollWidth)
    scroll:SetHeight(visibleHeight)
    child:SetWidth(gridWidth)
    child:SetHeight(contentHeight)
    local scrollBar = _G[scroll:GetName() .. "ScrollBar"]
    if scrollBar then
        if scrolling then scrollBar:Show() else scrollBar:Hide() end
    end
    local maxScroll = math.max(0, contentHeight - visibleHeight)
    if scroll:GetVerticalScroll() > maxScroll then
        scroll:SetVerticalScroll(maxScroll)
    end

    -- Place headers and slot buttons (pooled; secure attributes
    -- are set by UpdateButton, refresh never runs in combat).
    local buttonIndex, headerIndex = 0, 0
    local y = 0
    for _, row in ipairs(rows) do
        if row.header then
            if y > 0 then y = y + GROUP_GAP end
            headerIndex = headerIndex + 1
            local header = headers[headerIndex]
                or CreateGroupHeader(child, headers, headerIndex)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -(y + 3))
            header:SetWidth(gridWidth - 4)
            header:SetText(row.header)
            header:Show()
            y = y + GROUP_HEADER_HEIGHT
        else
            for col, entry in ipairs(row) do
                buttonIndex = buttonIndex + 1
                local button = store[buttonIndex]
                    or CreateSlotButton(child, store, buttonIndex)
                button:ClearAllPoints()
                button:SetPoint("TOPLEFT", child, "TOPLEFT",
                    (col - 1) * (SLOT_SIZE + SLOT_GAP), -y)
                UpdateButton(button, entry.bag, entry.slot, text, filter)
            end
            y = y + SLOT_SIZE + SLOT_GAP
        end
    end
    for i = buttonIndex + 1, #store do
        store[i]:Hide()
    end
    for i = headerIndex + 1, #headers do
        headers[i]:Hide()
    end
    return width, height
end

local function Refresh()
    if InCombatLockdown() then
        pendingRefresh = true
        return
    end
    if not frame or not frame:IsShown() then return end

    local slots, total, free = CollectSlots({ 0, 1, 2, 3, 4 })
    local cols
    if total <= 40 then
        cols = 8
    elseif total <= 80 then
        cols = 10
    else
        cols = 12
    end
    local width = LayoutGrid(frame, buttons, bagHeaders, slots,
        searchText, HEADER_HEIGHT, cols, bagsFilter)
    searchBox:SetWidth(width - PADDING * 2 - 24)
    LayoutFilterButtons(bagsFilter, width)

    local money = GetMoney()
    local moneyText
    if GetCoinTextureString then
        moneyText = GetCoinTextureString(money)
    else
        moneyText = tostring(money)
    end
    footerText:SetText(moneyText .. "   |cffaaaaaa"
        .. free .. "/" .. total .. " free slots|r")

    if sortState then
        junkButton:Disable()
    else
        junkButton:Enable()
    end
end

-- Bank container (-1) plus the bank bags the player has purchased
-- (bag ids 5-11). Unequipped purchased slots contribute no item
-- slots; they show as empty bag slots in the bank bag row instead.
local function BankBagIds()
    local ids = { -1 }
    local purchased = GetNumBankSlots() or 0
    for i = 1, purchased do
        ids[#ids + 1] = 4 + i
    end
    return ids
end

local BANK_HEADER_HEIGHT = HEADER_HEIGHT + 40  -- title + search + bag row

local function UpdateBankBagButtons()
    local purchased, full = GetNumBankSlots()
    purchased = purchased or 0
    for i, button in ipairs(bankBagButtons) do
        local invSlot = BankButtonIDToInvSlotID(i, true)
        button.invSlot = invSlot
        if i <= purchased then
            local texture = GetInventoryItemTexture("player", invSlot)
            if texture then
                button.icon:SetTexture(texture)
                button.icon:Show()
                button.icon:SetDesaturated(false)
                button.icon:SetAlpha(1)
                local quality = GetInventoryItemQuality("player", invSlot)
                local color = quality and QUALITY_COLORS[quality]
                if color and quality > 1 then
                    button:SetBackdropBorderColor(color.r, color.g, color.b, 1)
                else
                    button:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
                end
            else
                button.icon:Hide()
                button:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
            end
            button:Enable()
        else
            button.icon:Hide()
            button:SetBackdropBorderColor(0.15, 0.15, 0.15, 1)
            button:Disable()
        end
    end
    if full then
        buySlotButton:Hide()
        if bankSortButton then
            bankSortButton:ClearAllPoints()
            bankSortButton:SetPoint("BOTTOMRIGHT", -PADDING, 10)
        end
    else
        local cost = GetBankSlotCost(purchased) or 0
        local costText
        if GetCoinTextureString then
            costText = GetCoinTextureString(cost)
        else
            costText = tostring(cost)
        end
        buySlotButton:SetText("Buy slot: " .. costText)
        buySlotButton:Show()
        if bankSortButton then
            bankSortButton:ClearAllPoints()
            bankSortButton:SetPoint("RIGHT", buySlotButton, "LEFT", -4, 0)
        end
    end
    if sortState and sortState.kind == "bank" then
        buySlotButton:Disable()
    else
        buySlotButton:Enable()
    end
end

local function RefreshBank()
    if InCombatLockdown() then
        pendingBankRefresh = true
        return
    end
    if not bankFrame or not bankFrame:IsShown() then return end

    local slots, total, free = CollectSlots(BankBagIds())
    local cols = total <= 40 and 8 or 12
    local width = LayoutGrid(bankFrame, bankButtons, bankHeaders, slots,
        bankSearchText, BANK_HEADER_HEIGHT, cols, bankFilter)
    bankSearchBox:SetWidth(width - PADDING * 2 - 24)
    LayoutFilterButtons(bankFilter, width)

    bankFooterText:SetText("|cffaaaaaa" .. free .. "/" .. total
        .. " free slots|r")
    UpdateBankBagButtons()
end

-- Sell grey (poor quality) items, one at a time, while at a merchant.
local function SellJunk()
    if InCombatLockdown() then
        Print("Cannot sell junk in combat.")
        return
    end
    if not (MerchantFrame and MerchantFrame:IsShown()) then
        Print("Open a merchant to sell junk.")
        return
    end
    wipe(sellQueue)
    for bag = 0, 4 do
        local size = GetContainerNumSlots(bag) or 0
        for slot = 1, size do
            local _, _, locked, quality, _, _, link =
                GetContainerItemInfo(bag, slot)
            if link then
                quality = select(3, GetItemInfo(link))
            end
            if quality == 0 and not locked then
                sellQueue[#sellQueue + 1] = { bag = bag, slot = slot }
            end
        end
    end
    if #sellQueue == 0 then
        Print("No grey items to sell.")
    else
        Print("Selling " .. #sellQueue .. " grey item(s)...")
        sellTimer = 0
    end
end

-- Sort bags/bank: merge stacks first, then order by category,
-- quality (descending) and name, with empty slots at the end.
-- One move per tick, re-planning from the live bag state each time,
-- so locked slots and specialized bags (herb, mining, ...) are
-- handled by waiting or skipping instead of corrupting the order.
local function SortItemInfo(bag, slot)
    local link = GetContainerItemLink(bag, slot)
    if not link then return nil end
    local _, count, locked, quality = GetContainerItemInfo(bag, slot)
    local name, _, itemQuality, _, _, itemType, itemSubType,
        stackCount, equipLoc = GetItemInfo(link)
    quality = itemQuality or quality or 1
    name = name or ItemName(link) or ""
    local isQuest = false
    if GetContainerItemQuestInfo then
        isQuest = GetContainerItemQuestInfo(bag, slot)
    end
    return {
        id = tonumber(link:match("item:(%d+)")) or 0,
        mergeKey = link:match("item:([%d:]+)") or link,
        name = name,
        quality = quality,
        count = count or 1,
        locked = locked,
        stackCount = stackCount or 1,
        family = (GetItemFamily and GetItemFamily(link)) or 0,
        category = SortCategory(quality, itemType, itemSubType,
            equipLoc, isQuest),
    }
end

local function SortLess(a, b)
    if a.category ~= b.category then return a.category < b.category end
    if a.quality ~= b.quality then return a.quality > b.quality end
    local nameA, nameB = a.name:lower(), b.name:lower()
    if nameA ~= nameB then return nameA < nameB end
    if a.id ~= b.id then return a.id < b.id end
    return a.count > b.count
end

local function SameSortKey(a, b)
    if not a or not b then return a == b end
    return a.category == b.category and a.quality == b.quality
        and a.name:lower() == b.name:lower() and a.id == b.id
        and a.count == b.count
end

-- Can this item go into a slot of the given bag? Specialized bags
-- (herb, mining, enchanting, ...) only accept matching item families.
local function BagAccepts(bagType, item)
    if not bagType or bagType == 0 then return true end
    if not item or not item.family or item.family == 0 then
        return false
    end
    return bit.band(item.family, bagType) ~= 0
end

local function StopSort(msg)
    if not sortState then return end
    sortState = nil
    if sortButton then sortButton:Enable() end
    if bankSortButton then bankSortButton:Enable() end
    if junkButton then junkButton:Enable() end
    if buySlotButton then buySlotButton:Enable() end
    if msg then Print(msg) end
end

local function StartSort(kind)
    if InCombatLockdown() then
        Print("Cannot sort in combat.")
        return
    end
    if sortState then
        Print("Already sorting, please wait.")
        return
    end
    if #sellQueue > 0 then
        Print("Wait for Sell junk to finish first.")
        return
    end
    local bagIds
    if kind == "bank" then
        if not bankOpen or not bankFrame or not bankFrame:IsShown() then
            Print("Open the bank to sort it.")
            return
        end
        bagIds = BankBagIds()
    else
        if not frame then return end
        if not frame:IsShown() then
            ShowWindow(frame)
            Refresh()
        end
        bagIds = { 0, 1, 2, 3, 4 }
    end
    sortState = {
        kind = kind,
        bagIds = bagIds,
        phase = "merge",
        nextTime = 0,
        moves = 0,
        stall = 0,
        lastMoveKey = nil,
        repeatCount = 0,
        skipMerge = {},
    }
    if sortButton then sortButton:Disable() end
    if bankSortButton then bankSortButton:Disable() end
    if junkButton then junkButton:Disable() end
    if kind == "bank" and buySlotButton then buySlotButton:Disable() end
    Print(kind == "bank" and "Sorting bank..." or "Sorting bags...")
end

-- Guard against a move that silently fails on the server: if the
-- exact same move is planned many times in a row, give up on it.
local function RepeatedMove(key)
    if sortState.lastMoveKey == key then
        sortState.repeatCount = sortState.repeatCount + 1
    else
        sortState.lastMoveKey = key
        sortState.repeatCount = 1
    end
    return sortState.repeatCount > 12
end

-- Pickup src, place/swap/merge onto dst, put any remainder back.
-- Never deletes: if something stays on the cursor it is left there
-- and the sorter waits instead of touching it.
local function SortMove(src, dst)
    PickupContainerItem(src.bag, src.slot)
    if CursorHasItem() then
        PickupContainerItem(dst.bag, dst.slot)
    end
    if CursorHasItem() then
        PickupContainerItem(src.bag, src.slot)
    end
end

local function SortTick()
    if not sortState then return end
    if InCombatLockdown() then
        StopSort("Sort stopped: entered combat.")
        return
    end
    local now = GetTime()
    if now < sortState.nextTime then return end
    sortState.nextTime = now + 0.08

    if sortState.kind == "bank" then
        if not bankOpen or not bankFrame or not bankFrame:IsShown() then
            StopSort("Sort stopped.")
            return
        end
    elseif not frame or not frame:IsShown() then
        StopSort("Sort stopped.")
        return
    end

    if CursorHasItem() then
        sortState.stall = sortState.stall + 1
        if sortState.stall > 100 then
            StopSort("Sort stopped: cursor is busy.")
        end
        return
    end
    if sortState.moves > 600 then
        StopSort("Sort stopped: too many moves.")
        return
    end

    -- snapshot current slots
    local entries = {}
    local bagTypes = {}
    for _, bag in ipairs(sortState.bagIds) do
        local _, bagType = GetContainerNumFreeSlots(bag)
        bagTypes[bag] = bagType or 0
        local size = GetContainerNumSlots(bag) or 0
        for slot = 1, size do
            local item = SortItemInfo(bag, slot)
            entries[#entries + 1] = {
                bag = bag,
                slot = slot,
                item = item,
                locked = item and item.locked or false,
            }
        end
    end

    -- phase 1: merge partial stacks of the same item
    if sortState.phase == "merge" then
        local mergeWait = false
        for i = 1, #entries do
            local a = entries[i]
            if a.item and a.item.count < a.item.stackCount then
                for j = i + 1, #entries do
                    local b = entries[j]
                    if b.item and (a.locked or b.locked)
                        and b.item.mergeKey == a.item.mergeKey
                        and b.item.count < b.item.stackCount then
                        mergeWait = true
                    end
                    if b.item and not a.locked and not b.locked
                        and b.item.mergeKey == a.item.mergeKey
                        and not sortState.skipMerge[a.item.mergeKey]
                        and b.item.count < b.item.stackCount then
                        local key = "merge:" .. a.item.mergeKey
                            .. ":" .. a.bag .. ":" .. a.slot
                            .. ":" .. a.item.count
                            .. ":" .. b.bag .. ":" .. b.slot
                            .. ":" .. b.item.count
                        if RepeatedMove(key) then
                            sortState.skipMerge[a.item.mergeKey] = true
                        else
                            -- merge smaller stack into the larger one
                            if a.item.count >= b.item.count then
                                SortMove(b, a)
                            else
                                SortMove(a, b)
                            end
                            sortState.moves = sortState.moves + 1
                            sortState.stall = 0
                            return
                        end
                    end
                end
            end
        end
        if mergeWait and sortState.stall < 25 then
            sortState.stall = sortState.stall + 1
            return
        end
        sortState.stall = 0
        sortState.phase = "sort"
    end

    -- phase 2: order items, empty slots at the end
    local items = {}
    for _, entry in ipairs(entries) do
        if entry.item then
            items[#items + 1] = entry.item
        end
    end
    table.sort(items, SortLess)

    local sorted = true
    local lockedWait = false
    for i = 1, #items do
        local entry = entries[i]
        if not SameSortKey(entry.item, items[i]) then
            sorted = false
            if entry.locked then
                lockedWait = true
            else
                for j = i + 1, #entries do
                    local other = entries[j]
                    if other.item
                        and SameSortKey(other.item, items[i])
                        and BagAccepts(bagTypes[entry.bag], other.item)
                        and (not entry.item
                            or BagAccepts(bagTypes[other.bag], entry.item)) then
                        if other.locked then
                            lockedWait = true
                        else
                            local key = "swap:" .. entry.bag
                                .. ":" .. entry.slot
                                .. ":" .. other.bag .. ":" .. other.slot
                                .. ":" .. other.item.id
                                .. ":" .. other.item.count
                            if RepeatedMove(key) then
                                StopSort("Sort done. Some items "
                                    .. "could not be moved.")
                                return
                            end
                            SortMove(other, entry)
                            sortState.moves = sortState.moves + 1
                            sortState.stall = 0
                            return
                        end
                    end
                end
            end
        end
    end

    if sorted then
        StopSort("Sort done.")
    elseif lockedWait then
        sortState.stall = sortState.stall + 1
        if sortState.stall > 75 then
            StopSort("Sort stopped: some items stayed locked.")
        end
    else
        -- nothing can move (e.g. specialized bags block the rest)
        StopSort("Sort done. Some items could not be moved.")
    end
end

local function OnUpdate()
    SortTick()
    if #sellQueue == 0 then return end
    if InCombatLockdown() then return end
    if GetTime() < sellTimer then return end
    sellTimer = GetTime() + 0.15
    if not (MerchantFrame and MerchantFrame:IsShown()) then
        wipe(sellQueue)
        return
    end
    local entry = table.remove(sellQueue, 1)
    -- re-check: the slot may have changed since queueing
    local _, _, locked, quality, _, _, link =
        GetContainerItemInfo(entry.bag, entry.slot)
    if link then
        quality = select(3, GetItemInfo(link))
    end
    if quality == 0 and not locked then
        UseContainerItem(entry.bag, entry.slot)
    end
end

local function SavePosition()
    local db = GetDB()
    local point, _, relativePoint, x, y = frame:GetPoint()
    db.point, db.relativePoint, db.x, db.y = point, relativePoint, x, y
end

local function RestorePosition()
    local db = GetDB()
    frame:ClearAllPoints()
    if db.point then
        frame:SetPoint(db.point, UIParent, db.relativePoint or db.point,
            db.x or 0, db.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    if db.scale then
        frame:SetScale(db.scale)
    end
end

local function SaveBankPosition()
    local db = GetDB()
    db.bankPoint = "BOTTOMLEFT"
    db.bankX = bankFrame:GetLeft()
    db.bankY = bankFrame:GetBottom()
end

local function RestoreBankPosition()
    local db = GetDB()
    bankFrame:ClearAllPoints()
    if db.bankPoint then
        bankFrame:SetPoint(db.bankPoint, UIParent, db.bankPoint,
            db.bankX or 0, db.bankY or 0)
    elseif frame then
        -- first open: sit to the left of the bags window
        bankFrame:SetPoint("TOPRIGHT", frame, "TOPLEFT", -8, 0)
    else
        bankFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    if db.scale then
        bankFrame:SetScale(db.scale)
    end
end

local function Toggle()
    if frame:IsShown() then
        HideWindow(frame)
    else
        ShowWindow(frame)
        Refresh()
    end
end

local function CreateSearchBox(parent, onChanged)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetHeight(20)
    box:SetPoint("TOPLEFT", PADDING + 6, -38)
    box:SetAutoFocus(false)
    box:SetScript("OnTextChanged", function(self)
        onChanged(self:GetText():lower())
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)

    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    label:SetPoint("LEFT", box, "LEFT", 4, 0)
    label:SetText("Search")
    box:SetScript("OnEditFocusGained", function() label:Hide() end)
    box:SetScript("OnEditFocusLost", function(self)
        if self:GetText() == "" then label:Show() end
    end)
    return box
end


local QUALITY_FILTERS = {
    { label = "All", value = nil },
    { label = "Poor", value = 0 },
    { label = "Common", value = 1 },
    { label = "Uncommon", value = 2 },
    { label = "Rare", value = 3 },
    { label = "Epic+", value = 4 },
}
local TYPE_FILTERS = {
    { label = "All", value = nil },
    { label = "Equip", value = 1 },
    { label = "Consum.", value = 2 },
    { label = "Trade", value = 3 },
    { label = "Quest", value = 4 },
    { label = "Misc", value = 5 },
}
local FILTER_ROW_Y = { quality = -62, category = -84 }

local function UpdateFilterButtons(filter)
    if not filter.buttons then return end
    for _, group in ipairs({ "quality", "category" }) do
        for _, button in ipairs(filter.buttons[group]) do
            if filter[group] == button.filterValue then
                button:SetBackdropBorderColor(1, 0.82, 0, 1)
                button:SetBackdropColor(0.25, 0.2, 0.05, 1)
            else
                button:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
                button:SetBackdropColor(0.08, 0.08, 0.08, 1)
            end
        end
    end
end

-- Stretch the filter rows to the window width (called from Refresh).
LayoutFilterButtons = function(filter, width)
    if not filter.buttons then return end
    local buttonWidth = (width - PADDING * 2 - 5 * 4) / 6
    for _, group in ipairs({ "quality", "category" }) do
        for i, button in ipairs(filter.buttons[group]) do
            button:SetWidth(buttonWidth)
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", button:GetParent(), "TOPLEFT",
                PADDING + (i - 1) * (buttonWidth + 4),
                FILTER_ROW_Y[group])
        end
    end
end

-- Two compact toggle rows under the search box: quality on top,
-- type below. Clicking the active filter (or All) clears it.
local function CreateFilterButtons(parent, filter, onChanged)
    filter.buttons = { quality = {}, category = {} }
    local groups = {
        { key = "quality", defs = QUALITY_FILTERS },
        { key = "category", defs = TYPE_FILTERS },
    }
    for _, group in ipairs(groups) do
        for i, def in ipairs(group.defs) do
            local button = CreateFrame("Button", nil, parent)
            button:SetWidth(50)
            button:SetHeight(18)
            button:SetBackdrop({
                bgFile = "Interface\\Buttons\\UI-EmptySlot",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = false,
                edgeSize = 8,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            button:SetBackdropColor(0.08, 0.08, 0.08, 1)
            button:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
            button.filterValue = def.value
            local text = button:CreateFontString(nil, "OVERLAY",
                "GameFontNormalSmall")
            text:SetPoint("CENTER", 0, 0)
            text:SetText(def.label)
            if group.key == "quality" and def.value ~= nil then
                local color = QUALITY_COLORS[def.value]
                if color then
                    text:SetTextColor(color.r, color.g, color.b)
                end
            end
            button:SetScript("OnClick", function()
                if filter[group.key] == def.value then
                    filter[group.key] = nil
                else
                    filter[group.key] = def.value
                end
                UpdateFilterButtons(filter)
                onChanged()
            end)
            filter.buttons[group.key][i] = button
        end
    end
    UpdateFilterButtons(filter)
end

-- Scrollable grid area inside a window. Slot buttons and group
-- headers live in the scroll child; scrolling is mouse wheel or
-- the template scrollbar. Scrolling is blocked in combat (secure
-- buttons inside must not be repositioned under lockdown).
local function CreateScrollArea(window, onDragStop)
    local scroll = CreateFrame("ScrollFrame", window:GetName() .. "Scroll",
        window, "UIPanelScrollFrameTemplate")
    local child = CreateFrame("Frame", window:GetName() .. "ScrollChild",
        scroll)
    child:SetWidth(400)
    child:SetHeight(400)
    scroll:SetScrollChild(child)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        if InCombatLockdown() then return end
        local maxScroll = math.max(0,
            child:GetHeight() - self:GetHeight())
        local value = self:GetVerticalScroll() - delta * (SLOT_SIZE + SLOT_GAP)
        value = math.max(0, math.min(maxScroll, value))
        self:SetVerticalScroll(value)
    end)
    -- Dragging from empty grid space moves the window.
    scroll:RegisterForDrag("LeftButton")
    scroll:SetScript("OnDragStart", function()
        if not InCombatLockdown() then window:StartMoving() end
    end)
    scroll:SetScript("OnDragStop", function()
        window:StopMovingOrSizing()
        if onDragStop then onDragStop() end
    end)
    window.scroll = scroll
    window.scrollChild = child
    return scroll
end

local function UpdateGroupChecks()
    if groupCheck then groupCheck:SetChecked(GroupedEnabled()) end
    if bankGroupCheck then bankGroupCheck:SetChecked(GroupedEnabled()) end
end

-- "Group" checkbox in the title row; shared by both windows and
-- persisted in BagForeverDB (default on).
local function CreateGroupToggle(parent)
    local check = CreateFrame("CheckButton", nil, parent,
        "UICheckButtonTemplate")
    check:SetWidth(24)
    check:SetHeight(24)
    check:SetPoint("TOPRIGHT", -96, -8)
    local label = parent:CreateFontString(nil, "OVERLAY",
        "GameFontNormalSmall")
    label:SetPoint("LEFT", check, "RIGHT", -2, 0)
    label:SetText("Group")
    check:SetChecked(GroupedEnabled())
    check:SetScript("OnClick", function(self)
        GetDB().grouped = self:GetChecked() and true or false
        UpdateGroupChecks()
        Refresh()
        RefreshBank()
    end)
    return check
end

local function CreateMainFrame()
    frame = CreateFrame("Frame", "BagForeverFrame", UIParent)
    frame:SetWidth(420)
    frame:SetHeight(400)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    frame:SetScript("OnUpdate", OnUpdate)
    frame:SetScript("OnShow", Refresh)
    frame:SetScript("OnHide", function()
        if sortState and sortState.kind == "bags" then
            StopSort("Sort stopped.")
        end
    end)
    frame:Hide()
    table.insert(UISpecialFrames, "BagForeverFrame")

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", PADDING + 4, -14)
    title:SetText("Bags")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() HideWindow(frame) end)

    CreateScrollArea(frame, SavePosition)
    groupCheck = CreateGroupToggle(frame)

    searchBox = CreateSearchBox(frame, function(text)
        searchText = text
        Refresh()
    end)
    CreateFilterButtons(frame, bagsFilter, Refresh)

    footerText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    footerText:SetPoint("BOTTOMLEFT", PADDING + 4, 14)
    footerText:SetJustifyH("LEFT")

    junkButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    junkButton:SetWidth(86)
    junkButton:SetHeight(20)
    junkButton:SetPoint("BOTTOMRIGHT", -PADDING, 10)
    junkButton:SetText("Sell junk")
    junkButton:SetScript("OnClick", SellJunk)

    sortButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    sortButton:SetWidth(52)
    sortButton:SetHeight(20)
    sortButton:SetPoint("RIGHT", junkButton, "LEFT", -4, 0)
    sortButton:SetText("Sort")
    sortButton:SetScript("OnClick", function() StartSort("bags") end)

    frame:RegisterEvent("BAG_UPDATE")
    frame:RegisterEvent("BAG_UPDATE_COOLDOWN")
    frame:RegisterEvent("ITEM_LOCK_CHANGED")
    frame:RegisterEvent("PLAYER_MONEY")
    frame:RegisterEvent("MERCHANT_SHOW")
    frame:RegisterEvent("MERCHANT_CLOSED")
    frame:SetScript("OnEvent", function(_, event)
        if event == "MERCHANT_SHOW" and not GetDB().useDefault then
            ShowWindow(frame)
        end
        Refresh()
    end)

    RestorePosition()
end

StaticPopupDialogs["BAGFOREVER_BUY_BANK_SLOT"] = {
    text = "Buy another bank bag slot for %s?",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        PurchaseSlot()
    end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

local function CreateBankBagButton(index)
    local button = CreateFrame("Button", nil, bankFrame)
    button:SetWidth(30)
    button:SetHeight(30)
    button:SetBackdrop({
        bgFile = "Interface\\Buttons\\UI-EmptySlot",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false,
        edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    button:SetBackdropColor(0.08, 0.08, 0.08, 1)
    button:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
    button:SetPoint("TOPLEFT", bankFrame, "TOPLEFT",
        PADDING + (index - 1) * 34, -(HEADER_HEIGHT + 2))
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(self)
        if self.invSlot then PickupInventoryItem(self.invSlot) end
    end)
    button:SetScript("OnDragStart", function(self)
        if self.invSlot then PickupInventoryItem(self.invSlot) end
    end)
    button:SetScript("OnReceiveDrag", function(self)
        if self.invSlot then PickupInventoryItem(self.invSlot) end
    end)
    button:SetScript("OnEnter", function(self)
        if not self.invSlot then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GetInventoryItemLink("player", self.invSlot) then
            GameTooltip:SetInventoryItem("player", self.invSlot)
        else
            GameTooltip:SetText("Bank bag slot")
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetPoint("TOPLEFT", 3, -3)
    button.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.icon:Hide()

    bankBagButtons[index] = button
    return button
end

local function CreateBankFrame()
    bankFrame = CreateFrame("Frame", "BagForeverBankFrame", UIParent)
    bankFrame:SetWidth(512)
    bankFrame:SetHeight(400)
    bankFrame:SetFrameStrata("HIGH")
    bankFrame:SetToplevel(true)
    bankFrame:SetMovable(true)
    bankFrame:EnableMouse(true)
    bankFrame:RegisterForDrag("LeftButton")
    bankFrame:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then self:StartMoving() end
    end)
    bankFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveBankPosition()
    end)
    bankFrame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    bankFrame:SetScript("OnUpdate", OnUpdate)
    bankFrame:SetScript("OnShow", RefreshBank)
    bankFrame:SetScript("OnHide", function()
        if sortState and sortState.kind == "bank" then
            StopSort("Sort stopped.")
        end
        -- closing our window (close button / Esc) ends the bank session;
        -- when the game itself closes the bank, the flag stops a loop
        if bankOpen and not bankClosingFromEvent
            and not InCombatLockdown() then
            CloseBankFrame()
        end
    end)
    bankFrame:Hide()
    table.insert(UISpecialFrames, "BagForeverBankFrame")

    local title = bankFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", PADDING + 4, -14)
    title:SetText("Bank")

    local close = CreateFrame("Button", nil, bankFrame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() HideWindow(bankFrame) end)

    CreateScrollArea(bankFrame, SaveBankPosition)
    bankGroupCheck = CreateGroupToggle(bankFrame)

    bankSearchBox = CreateSearchBox(bankFrame, function(text)
        bankSearchText = text
        RefreshBank()
    end)
    CreateFilterButtons(bankFrame, bankFilter, RefreshBank)

    for i = 1, 7 do
        CreateBankBagButton(i)
    end

    bankFooterText = bankFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    bankFooterText:SetPoint("BOTTOMLEFT", PADDING + 4, 14)
    bankFooterText:SetJustifyH("LEFT")

    buySlotButton = CreateFrame("Button", nil, bankFrame, "UIPanelButtonTemplate")
    buySlotButton:SetWidth(190)
    buySlotButton:SetHeight(20)
    buySlotButton:SetPoint("BOTTOMRIGHT", -PADDING, 10)
    buySlotButton:SetText("Buy slot")
    buySlotButton:SetScript("OnClick", function()
        local purchased = GetNumBankSlots() or 0
        local cost = GetBankSlotCost(purchased) or 0
        local costText
        if GetCoinTextureString then
            costText = GetCoinTextureString(cost)
        else
            costText = tostring(cost)
        end
        StaticPopup_Show("BAGFOREVER_BUY_BANK_SLOT", costText)
    end)

    bankSortButton = CreateFrame("Button", nil, bankFrame,
        "UIPanelButtonTemplate")
    bankSortButton:SetWidth(52)
    bankSortButton:SetHeight(20)
    bankSortButton:SetPoint("RIGHT", buySlotButton, "LEFT", -4, 0)
    bankSortButton:SetText("Sort")
    bankSortButton:SetScript("OnClick", function() StartSort("bank") end)

    bankFrame:RegisterEvent("BANKFRAME_OPENED")
    bankFrame:RegisterEvent("BANKFRAME_CLOSED")
    bankFrame:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
    bankFrame:RegisterEvent("PLAYERBANKBAGSLOTS_CHANGED")
    bankFrame:RegisterEvent("BAG_UPDATE")
    bankFrame:RegisterEvent("BAG_UPDATE_COOLDOWN")
    bankFrame:RegisterEvent("ITEM_LOCK_CHANGED")
    bankFrame:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_OPENED" then
            bankOpen = true
            if not GetDB().useDefault then
                if SuppressDefaultBank then SuppressDefaultBank() end
                if not frame:IsShown() then
                    bagsOpenedForBank = true
                    ShowWindow(frame)
                end
                ShowWindow(bankFrame)
                Refresh()
                RefreshBank()
            end
        elseif event == "BANKFRAME_CLOSED" then
            bankOpen = false
            bankClosingFromEvent = true
            HideWindow(bankFrame)
            bankClosingFromEvent = false
            if bagsOpenedForBank then
                bagsOpenedForBank = false
                HideWindow(frame)
            end
        else
            RefreshBank()
        end
    end)

    RestoreBankPosition()
end

-- Replace the default bag opening (B key, bag bar) with BagForever,
-- unless the player opted back into the default bags. The default
-- bank window is hidden in favor of the BagForever bank window.
local function InstallHooks()
    local origToggleBackpack = ToggleBackpack
    local origToggleBag = ToggleBag
    local origOpenAllBags = OpenAllBags
    local origCloseAllBags = CloseAllBags

    local function UseDefault()
        return GetDB().useDefault
    end

    -- Hiding the default BankFrame would end the bank session
    -- (BankFrame_OnHide calls CloseBankFrame, and BankFrame_OnEvent
    -- closes the bank if the frame is not shown), so instead move it
    -- off-screen and make it transparent while BagForever is in use.
    SuppressDefaultBank = function()
        if not BankFrame then return end
        if InCombatLockdown() then
            DeferOrRun(SuppressDefaultBank)
            return
        end
        BankFrame:SetAlpha(0)
        BankFrame:EnableMouse(false)
        BankFrame:ClearAllPoints()
        BankFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100)
    end
    RestoreDefaultBank = function()
        if not BankFrame then return end
        if InCombatLockdown() then
            DeferOrRun(RestoreDefaultBank)
            return
        end
        BankFrame:SetAlpha(1)
        BankFrame:EnableMouse(true)
        BankFrame:ClearAllPoints()
        BankFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, -104)
    end
    if BankFrame then
        BankFrame:HookScript("OnShow", function()
            if not UseDefault() then
                SuppressDefaultBank()
            end
        end)
    end

    ToggleBackpack = function()
        if UseDefault() then
            origToggleBackpack()
        else
            Toggle()
        end
    end

    ToggleBag = function(id)
        if UseDefault() or not id or id < 0 or id > 4 then
            origToggleBag(id)
        else
            Toggle()
        end
    end

    OpenAllBags = function()
        if UseDefault() then
            origOpenAllBags()
        else
            ShowWindow(frame)
            Refresh()
        end
    end

    CloseAllBags = function()
        HideWindow(frame)
        origCloseAllBags()
    end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")
loader:SetScript("OnEvent", function(_, event, addonName)
    if event == "PLAYER_REGEN_ENABLED" then
        local actions = deferredActions
        deferredActions = {}
        for _, action in ipairs(actions) do
            action()
        end
        if pendingRefresh then
            pendingRefresh = false
            Refresh()
        end
        if pendingBankRefresh then
            pendingBankRefresh = false
            RefreshBank()
        end
        return
    end
    if addonName ~= ADDON_NAME then return end
    CreateMainFrame()
    CreateBankFrame()
    InstallHooks()
    loader:UnregisterEvent("ADDON_LOADED")
end)

SLASH_BAGFOREVER1 = "/bagforever"
SLASH_BAGFOREVER2 = "/bforever"
SlashCmdList["BAGFOREVER"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "reset" then
        local db = GetDB()
        db.point, db.relativePoint, db.x, db.y, db.scale = nil, nil, nil, nil, nil
        db.bankPoint, db.bankX, db.bankY = nil, nil, nil
        DeferOrRun(function()
            frame:SetScale(1)
            bankFrame:SetScale(1)
            RestorePosition()
            RestoreBankPosition()
        end)
        Print("Position reset.")
    elseif msg == "default" then
        local db = GetDB()
        db.useDefault = not db.useDefault
        if db.useDefault then
            Print("Default game bags enabled. /bagforever default to switch back.")
            if bankOpen then
                bankClosingFromEvent = true
                HideWindow(bankFrame)
                bankClosingFromEvent = false
                HideWindow(frame)
                if RestoreDefaultBank then RestoreDefaultBank() end
            end
        else
            Print("BagForever enabled on the B key and bag bar.")
            if bankOpen then
                if SuppressDefaultBank then SuppressDefaultBank() end
                ShowWindow(frame)
                ShowWindow(bankFrame)
                Refresh()
                RefreshBank()
            end
        end
    elseif msg == "scale" or msg:match("^scale%s") then
        local value = tonumber(msg:match("^scale%s+([%d%.]+)"))
        if value and value >= 0.5 and value <= 2 then
            GetDB().scale = value
            DeferOrRun(function()
                frame:SetScale(value)
                bankFrame:SetScale(value)
            end)
            Print("Scale: " .. value)
        else
            Print("Usage: /bagforever scale 0.5-2 (ex.: /bagforever scale 1.2)")
        end
    elseif msg == "scan" then
        local counts = {}
        for bag = 0, 4 do
            for slot = 1, (GetContainerNumSlots(bag) or 0) do
                local _, _, _, quality, _, _, link =
                    GetContainerItemInfo(bag, slot)
                if link then
                    local name, _, q = GetItemInfo(link)
                    local key = tostring(quality) .. "/" .. tostring(q)
                    counts[key] = (counts[key] or 0) + 1
                    if q == 0 or quality == 0 then
                        Print("grey: " .. tostring(name)
                            .. " bag " .. bag .. " slot " .. slot)
                    end
                end
            end
        end
        for key, n in pairs(counts) do
            Print("quality bag/item " .. key .. ": " .. n)
        end
    elseif msg == "group" then
        GetDB().grouped = not GroupedEnabled()
        UpdateGroupChecks()
        Refresh()
        RefreshBank()
        Print("Category grouping "
            .. (GroupedEnabled() and "on." or "off."))
    elseif msg == "sort" then
        StartSort("bags")
    elseif msg == "sortbank" then
        StartSort("bank")
    elseif msg == "help" then
        Print("/bagforever - toggle | group - category sections | "
            .. "sort - sort bags | "
            .. "sortbank - sort bank | reset - position | "
            .. "default - default bags | scale 1.2 - size")
    else
        Toggle()
    end
end
