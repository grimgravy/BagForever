-- BagForever: single-window bags for WoW 3.3.5a (Interface 30300)
-- All equipped bags (backpack + bags 1-4) in one "Bags" window and
-- the bank (bank container + bank bags) in a matching "Bank" window,
-- both with a search box and quality/type filters, WoW Forever
-- style. Items are shown in a flat grid in bag order. By
-- default combat-open mode is on: the Bags window is always
-- shown internally with alpha toggled so it opens instantly
-- in combat. There is no invisible click blocker: slot hit
-- rects shrink to nothing while closed (applied out of
-- combat) so clicks reach creatures and other frames behind
-- it instead. Both windows also sit in the BACKGROUND strata
-- at frame level 1 and are not toplevel (see
-- ApplyWindowLayering), below Healium and other unit frames,
-- so healing frames stay visible and clickable above the
-- bags even while the closed window is alpha 0 in combat.
-- Dragging in combat moves a plain ghost outline instead of
-- the window itself (the secure slot buttons make the window
-- a protected parent, which the client will not move under
-- lockdown); the window jumps to the dropped spot and saves
-- its position when combat ends. See StartWindowDrag.
-- The clean mode (/bagforever combatopen) really
-- shows/hides instead, at the cost of opening in combat
-- waiting for combat to end.

local ADDON_NAME = "BagForever"
local VERSION = GetAddOnMetadata(ADDON_NAME, "Version") or "?"
local REPO_URL = "https://github.com/grimgravy/BagForever"

local SLOT_SIZE = 37
local SLOT_GAP = 4
local PADDING = 12
local HEADER_HEIGHT = 108  -- title + search box + filter rows
local FOOTER_HEIGHT = 30   -- gold / free slots / junk button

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
-- Visual-hide state for closing a window during combat. The real
-- Hide() of a secure-parent window is protected in combat, and so
-- is EnableMouse on it, but SetAlpha is not, so the window can
-- disappear immediately and be really hidden when combat ends.
-- There is no invisible click blocker; closed-state slot hit
-- rects shrink instead (see SetSlotHitRects).
-- pendingShow tracks a Show
-- queued for combat end so a second toggle can cancel it instead
-- of queueing another Show.
local visuallyHidden = {}
local pendingHide = {}
local pendingShow = {}
-- Bags window desired open state, separate from
-- frame:IsShown(): in default mode an open requested in combat
-- is queued (bagsOpen true, frame still hidden), and in
-- combat-open mode the frame is always shown (alpha 0 when
-- closed) so it can open during combat, where
-- Show() of a secure-parent window is protected.
-- bagsFrameHidden is true only in default-bags mode; an
-- external hide in combat-open mode sets bagsNeedsReshow so
-- the loader can restore the always-shown state out of combat.
local bagsOpen = false
local bagsFrameHidden = false
local bagsNeedsReshow = false
-- Effective combat-open mode. The SavedVariables flag
-- (db.combatOpen, default on since 1.4.1) is only applied
-- to this out of combat, so toggling the slash command during combat cannot
-- switch the window machinery mid-fight; it applies when
-- combat ends. See ApplyCombatOpenMode.
local combatOpenEffective = false
-- Set right before we Hide() the Bags frame ourselves, so its
-- OnHide can tell an intentional hide from Esc / an external
-- hide.
local bagsIntentionalHide = false
local GetDB
local function CombatOpenEnabled()
    return combatOpenEffective
end
-- Right-click context: while a merchant, bank, mail, trade,
-- auction house or guild bank window is open, right-click must
-- do the context action (sell, deposit/withdraw, attach) via
-- UseContainerItem, like the default bags. The secure type2=
-- "item" action instead uses/equips the item, ignoring the
-- context, so type2 is cleared while any context is open and
-- PreClick performs UseContainerItem insecurely (selling,
-- depositing and attaching are not protected actions; item
-- use/equip is, and that stays on the secure path otherwise).
-- Auction is the exception: UseContainerItem there is blocked
-- from tainted code, so PreClick places the item into the
-- create-auction slot with PickupContainerItem +
-- ClickAuctionSellItemButton instead (see ButtonPreClick).
local rightClickContext = {}
-- Context cursors, like the default bags: the sell (coin bag)
-- cursor while hovering a sellable item at a merchant, and the
-- inspect (magnifier) cursor while Ctrl is held over an
-- equippable item (Ctrl-click dress-up). 3.3.5 has native API
-- for both: ShowContainerSellCursor(bag, slot) and
-- ShowInspectCursor(); there is no "SELL_CURSOR" SetCursor name.
-- Bank/mail/trade/auction/guild-bank have no special hover
-- cursor in the default UI, so none is invented here. Only a
-- cursor we set ourselves is ever reset, so other UI cursors
-- (repair, spell targeting, a held item) are left alone.
local hoveredButton
local cursorSetByUs = false

-- Is the window a slot button belongs to actually open (not
-- alpha-0 closed / visually hidden / queued)? In combat-open
-- mode slot buttons stay shown and mouse-enabled while closed,
-- and in default mode a visual hide in combat leaves them
-- technically shown, so every insecure slot interaction must
-- check this: a click that reaches an invisible slot must not
-- pick up, split, link or dress up the item, and hover must not
-- show a tooltip or context cursor for it. (Secure right-click
-- use cannot be guarded this way; closed-state hit-rect
-- shrinking keeps clicks off invisible slots when it has
-- been applied out of combat.)
local function WindowIsOpen(window)
    if not window then return true end
    if frame and window == frame then
        -- bagsOpen is the desired state; a queued open in combat
        -- (default mode) or a visual hide is not really open yet.
        return bagsOpen and frame:IsShown()
            and not visuallyHidden[frame]
    end
    if bankFrame and window == bankFrame then
        return bankFrame:IsShown()
            and not visuallyHidden[bankFrame]
    end
    return true
end

local function SlotWindowIsOpen(button)
    if not button then return false end
    return WindowIsOpen(button.bfWindow)
end

local function UpdateHoverCursor()
    if GetCursorInfo() then
        -- Holding an item/spell/etc.: the game owns the cursor.
        cursorSetByUs = false
        return
    end
    local button = hoveredButton
    if button and not SlotWindowIsOpen(button) then
        hoveredButton = nil
        button = nil
    end
    local desired
    if button and button.bag and button.link then
        if IsControlKeyDown() then
            local equipLoc = select(9, GetItemInfo(button.link))
            if equipLoc and equipLoc ~= "" then
                desired = "inspect"
            end
        end
        if not desired and rightClickContext.merchant then
            local _, _, locked =
                GetContainerItemInfo(button.bag, button.slot)
            local sellPrice = select(11, GetItemInfo(button.link))
            if not locked and sellPrice and sellPrice > 0 then
                desired = "sell"
            end
        end
    end
    if desired == "inspect" then
        ShowInspectCursor()
        cursorSetByUs = true
    elseif desired == "sell" then
        ShowContainerSellCursor(button.bag, button.slot)
        cursorSetByUs = true
    elseif cursorSetByUs then
        ResetCursor()
        cursorSetByUs = false
    end
end


-- Shift-hover comparison: show equipped item(s) for the
-- hovered bag item in the ShoppingTooltip frames, like holding
-- Shift in the default bags. Manual implementation
-- (ShoppingTooltip_
-- SetCompareItem is not relied on); guarded if frames missing.
local EQUIP_SLOTS = {
    INVTYPE_HEAD = {1}, INVTYPE_NECK = {2}, INVTYPE_SHOULDER = {3},
    INVTYPE_BODY = {4}, INVTYPE_CHEST = {5}, INVTYPE_ROBE = {5},
    INVTYPE_WAIST = {6}, INVTYPE_LEGS = {7}, INVTYPE_FEET = {8},
    INVTYPE_WRIST = {9}, INVTYPE_HAND = {10},
    INVTYPE_FINGER = {11, 12}, INVTYPE_TRINKET = {13, 14},
    INVTYPE_CLOAK = {15}, INVTYPE_WEAPON = {16, 17},
    INVTYPE_SHIELD = {17}, INVTYPE_2HWEAPON = {16},
    INVTYPE_WEAPONMAINHAND = {16}, INVTYPE_WEAPONOFFHAND = {17},
    INVTYPE_HOLDABLE = {17}, INVTYPE_RANGED = {18},
    INVTYPE_RANGEDRIGHT = {18}, INVTYPE_THROWN = {18},
    INVTYPE_RELIC = {18}, INVTYPE_TABARD = {19},
}

-- Stat difference between a candidate item and the equipped one,
-- shown under the comparison tooltip while holding Shift.
local STAT_NAMES = {
    ITEM_MOD_STRENGTH_SHORT = "Strength",
    ITEM_MOD_AGILITY_SHORT = "Agility",
    ITEM_MOD_STAMINA_SHORT = "Stamina",
    ITEM_MOD_INTELLECT_SHORT = "Intellect",
    ITEM_MOD_SPIRIT_SHORT = "Spirit",
    ITEM_MOD_ARMOR = "Armor",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "Defense Rating",
    ITEM_MOD_DODGE_RATING_SHORT = "Dodge Rating",
    ITEM_MOD_PARRY_RATING_SHORT = "Parry Rating",
    ITEM_MOD_BLOCK_RATING_SHORT = "Block Rating",
    ITEM_MOD_BLOCK_VALUE_SHORT = "Block Value",
    ITEM_MOD_HIT_RATING_SHORT = "Hit Rating",
    ITEM_MOD_CRIT_RATING_SHORT = "Crit Rating",
    ITEM_MOD_HASTE_RATING_SHORT = "Haste Rating",
    ITEM_MOD_EXPERTISE_RATING_SHORT = "Expertise Rating",
    ITEM_MOD_ATTACK_POWER_SHORT = "Attack Power",
    ITEM_MOD_SPELL_POWER_SHORT = "Spell Power",
    ITEM_MOD_MANA_REGENERATION_SHORT = "Mana Regen",
    ITEM_MOD_HEALTH_REGENERATION_SHORT = "Health Regen",
    ITEM_MOD_RESILIENCE_RATING_SHORT = "Resilience",
    ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = "Armor Penetration",
    ITEM_MOD_SPELL_PENETRATION_SHORT = "Spell Penetration",
}
local function AddStatDiffLines(tip, newLink, equippedLink)
    if type(GetItemStats) ~= "function" then return end
    local okNew, newStats = pcall(GetItemStats, newLink)
    local okOld, oldStats = pcall(GetItemStats, equippedLink)
    if not okNew or type(newStats) ~= "table" then return end
    if not okOld or type(oldStats) ~= "table" then oldStats = {} end
    local keys, seen = {}, {}
    for key in pairs(newStats) do seen[key] = true; keys[#keys + 1] = key end
    for key in pairs(oldStats) do
        if not seen[key] then keys[#keys + 1] = key end
    end
    table.sort(keys)
    local lines = {}
    for _, key in ipairs(keys) do
        local diff = (newStats[key] or 0) - (oldStats[key] or 0)
        if diff ~= 0 then
            local name = STAT_NAMES[key] or _G[key] or key
            lines[#lines + 1] = { diff = diff, name = name }
        end
    end
    if #lines == 0 then return end
    tip:AddLine(" ")
    tip:AddLine("Stat change if equipped:", 1, 0.82, 0.25)
    for _, line in ipairs(lines) do
        local sign = line.diff > 0 and "+" or ""
        if line.diff > 0 then
            tip:AddLine(sign .. line.diff .. " " .. line.name, 0.2, 1, 0.2)
        else
            tip:AddLine(sign .. line.diff .. " " .. line.name, 1, 0.25, 0.25)
        end
    end
end

local function HideCompareTooltips()
    if ShoppingTooltip1 then ShoppingTooltip1:Hide() end
    if ShoppingTooltip2 then ShoppingTooltip2:Hide() end
end
local function ShowCompareTooltips(button)
    HideCompareTooltips()
    if not IsShiftKeyDown()
        or not button or not button.link then return end
    if not ShoppingTooltip1 then return end
    local equipLoc = select(9, GetItemInfo(button.link))
    local slots = equipLoc and EQUIP_SLOTS[equipLoc]
    if not slots then return end
    local shown = 0
    for _, invSlot in ipairs(slots) do
        if GetInventoryItemLink("player", invSlot) then
            shown = shown + 1
            local tip = shown == 1 and ShoppingTooltip1 or ShoppingTooltip2
            if tip then
                tip:SetOwner(GameTooltip, "ANCHOR_NONE")
                if shown == 1 then
                    tip:SetPoint("TOPRIGHT", GameTooltip, "TOPLEFT", -4, 0)
                else
                    tip:SetPoint("TOPRIGHT", ShoppingTooltip1, "TOPLEFT", -4, 0)
                end
                tip:SetInventoryItem("player", invSlot)
                tip:AddLine("Currently Equipped", 0.5, 0.5, 0.5)
                AddStatDiffLines(tip, button.link,
                    GetInventoryItemLink("player", invSlot))
                tip:Show()
            end
        end
    end
end

local function ButtonOnLeave(self)
    HideCompareTooltips()
    GameTooltip:Hide()
    if hoveredButton == self then
        hoveredButton = nil
    end
    UpdateHoverCursor()
end

local function DeferOrRun(action)
    if InCombatLockdown() then
        deferredActions[#deferredActions + 1] = action
    else
        action()
    end
end

local function RightClickContextActive()
    for _, active in pairs(rightClickContext) do
        if active then return true end
    end
    return false
end

-- NOTE: never write this as a Lua ternary with a nil branch:
-- "true and nil" is nil, so the fallback always wins and the
-- result is always "item" (that bug shipped in 1.3.1 and made
-- right-click equip at merchants). Explicit if/else only.
local function RightClickType2()
    if RightClickContextActive() then
        return nil
    end
    return "item"
end

-- Set type2 on every existing slot button (bags + bank) to match
-- the current context: nil while a context window is open (so
-- the secure handler does not equip/use), "item" otherwise.
-- SetAttribute on secure buttons is protected in combat, so this
-- is deferred under lockdown; the deferred run recomputes from
-- the then-current context, so queued toggles cannot leave a
-- stale mode behind.
local function ApplyRightClickMode()
    DeferOrRun(function()
        local mode = RightClickType2()
        for _, button in ipairs(buttons) do
            button:SetAttribute("type2", mode)
        end
        for _, button in ipairs(bankButtons) do
            button:SetAttribute("type2", mode)
        end
    end)
end

local function SetRightClickContext(name, active)
    rightClickContext[name] = active or nil
    ApplyRightClickMode()
    UpdateHoverCursor()
end

-- Re-derive the context from the frames themselves. Covers a
-- /reload while a merchant/bank/etc. is open, when the open
-- events do not fire again, and self-heals a missed close
-- event: if e.g. MAIL_CLOSED or AUCTION_HOUSE_CLOSED never
-- reached us, the stale flag kept type2 cleared forever and
-- right-click ran insecure UseContainerItem instead of the
-- secure use, so a pet bought at auction and looted from the
-- mail could not be learned (protected item use is blocked
-- from tainted code; with the mail frame actually closed it
-- also just did nothing). Called before a right-click, on
-- hover and on opening the bags, so a stuck context clears
-- itself at the next interaction. AuctionFrame and
-- GuildBankFrame are load-on-demand, hence the nil checks.
local function SyncRightClickContexts()
    rightClickContext.merchant =
        (MerchantFrame and MerchantFrame:IsShown()) or nil
    rightClickContext.bank =
        (bankOpen or (BankFrame and BankFrame:IsShown())) or nil
    rightClickContext.mail =
        (MailFrame and MailFrame:IsShown()) or nil
    rightClickContext.trade =
        (TradeFrame and TradeFrame:IsShown()) or nil
    rightClickContext.auction =
        (AuctionFrame and AuctionFrame:IsShown()) or nil
    rightClickContext.guildbank =
        (GuildBankFrame and GuildBankFrame:IsShown()) or nil
    ApplyRightClickMode()
    UpdateHoverCursor()
end

-- Hide/show every FontString region in a window (recursively).
-- Needed because embedded texture escapes in text -- the coin
-- icons from GetCoinTextureString in the Bags footer and the
-- bank "Buy slot" button -- ignore the parent frame's alpha in
-- 3.3.5, so with a Bags frame at alpha 0 (combat-open closed,
-- or a default-mode visual hide in combat) the
-- gold/silver/copper coins stayed visible floating on screen
-- (over other panels, e.g. Addon Control). Plain text inherits
-- frame alpha, but hiding all text regions is the safe sweep.
-- Regions are not secure frames, so Hide/Show on them is safe
-- in combat (unlike the secure slot buttons themselves, which
-- are never hidden here). Only regions we hid are restored, so
-- intentionally hidden text (search label, empty-slot counts)
-- stays hidden; Refresh on open re-syncs counts/markers anyway.
local function SetTextRegionsHidden(window, hidden)
    local function walk(frame)
        for _, region in ipairs({ frame:GetRegions() }) do
            if region:GetObjectType() == "FontString" then
                if hidden then
                    if region:IsShown() then
                        region.bfHiddenByUs = true
                        region:Hide()
                    end
                elseif region.bfHiddenByUs then
                    region.bfHiddenByUs = nil
                    region:Show()
                end
            end
        end
        for _, child in ipairs({ frame:GetChildren() }) do
            walk(child)
        end
    end
    walk(window)
end

-- Restore a visually hidden window to normal alpha. Safe in
-- combat: SetAlpha is not protected.
-- Match a window's mouse state to its open state, so a closed
-- (alpha-0) window does not eat clicks meant for players/the
-- world behind it. Insecure header/footer controls (search box,
-- filter/sort/sell/close/buy buttons, bank bag buttons,
-- scrollbar) are not protected, so their mouse toggles
-- immediately, even in combat. The window frame and scroll
-- frame are parents of secure slot buttons, so toggling their
-- mouse is protected in combat and deferred; the deferred run
-- recomputes the open state, so queued toggles cannot leave a
-- stale state. Consequence: closing in combat keeps the frame
-- itself mouse-enabled until combat ends, and opening in combat leaves
-- frame/scroll mouse off until combat ends -- slot and control
-- children stay clickable either way. Grid scrolling is
-- blocked in combat; dragging still works there through the
-- plain title drag handle (see CreateDragHandle), which
-- moves a ghost outline and queues the real move for combat
-- end, since the window itself is a protected parent.
local function RegisterMouseControl(window, control)
    if not window or not control then return end
    window.bfMouseControls = window.bfMouseControls or {}
    window.bfMouseControls[#window.bfMouseControls + 1] = control
end

-- Slot hit rects shrink to nothing while the window is
-- closed, so clicks on a creature behind a closed (alpha-0,
-- combat-open) window reach the world instead of landing on
-- invisible secure slot buttons; there is no invisible click
-- blocker. Children keep their own mouse state, so disabling
-- the window frame's mouse alone does not free the grid area.
-- SetHitRectInsets on secure buttons is protected in combat,
-- so it is deferred under lockdown and recomputes the open
-- state when it runs. Consequence: closing out of combat
-- frees the grid immediately, but opening in combat after
-- that leaves slots unclickable until combat ends (hit rects
-- restore then); closing in combat keeps slot hit rects --
-- and the risk that a right click exactly on an invisible
-- secure slot uses the item -- until combat ends.
local function SetSlotHitRects(window)
    local store = (window == bankFrame) and bankButtons or buttons
    DeferOrRun(function()
        local inset = WindowIsOpen(window) and 0 or 1000
        for _, button in ipairs(store) do
            button:SetHitRectInsets(inset, inset, inset, inset)
        end
    end)
end

local function SetWindowMouseState(window)
    local open = WindowIsOpen(window)
    if window.bfMouseControls then
        for _, control in ipairs(window.bfMouseControls) do
            control:EnableMouse(open)
        end
    end
    DeferOrRun(function()
        local nowOpen = WindowIsOpen(window)
        window:EnableMouse(nowOpen)
        if window.scroll then
            window.scroll:EnableMouse(nowOpen)
            window.scroll:EnableMouseWheel(nowOpen)
        end
    end)
    SetSlotHitRects(window)
end

local function RestoreVisual(window)
    visuallyHidden[window] = nil
    pendingHide[window] = nil
    window:SetAlpha(1)
    SetTextRegionsHidden(window, false)
    SetWindowMouseState(window)
end

-- Apply bagsOpen to the Bags frame.
-- Combat-open mode: always-shown frame, alpha 1 when open,
-- alpha 0 when closed (SetAlpha is not protected, so this
-- works in combat). Closed-state slot hit rects shrink so
-- clicks pass through (see SetSlotHitRects).
-- Default mode: no alpha trick. Open
-- means really shown at alpha 1; closed means really hidden
-- (HideWindow does that), except for the brief visual hide
-- when closing during combat, where alpha 0 + hidden text
-- regions stand in until the real Hide on combat end. The
-- only risk in that
-- brief window is a right click landing exactly on an
-- invisible secure slot and using the item; insecure slot
-- interactions are guarded by WindowIsOpen.
local function SyncBagsWindow()
    if not frame then return end
    if GetDB().useDefault then
        return
    end
    if CombatOpenEnabled() then
        if bagsOpen then
            frame:SetAlpha(1)
            SetTextRegionsHidden(frame, false)
            SetWindowMouseState(frame)
        else
            frame:SetAlpha(0)
            SetWindowMouseState(frame)
            -- Coin texture escapes in the footer ignore frame
            -- alpha; hide text regions explicitly so nothing
            -- leaks.
            SetTextRegionsHidden(frame, true)
        end
        return
    end
    -- Default mode.
    if bagsOpen then
        if frame:IsShown() and not visuallyHidden[frame] then
            frame:SetAlpha(1)
            SetTextRegionsHidden(frame, false)
            SetWindowMouseState(frame)
        end
        -- else: open is queued for combat end (pendingShow) or
        -- the frame is visually hidden; ShowWindow handles it.
    else
        SetWindowMouseState(frame)
        if visuallyHidden[frame] then
            frame:SetAlpha(0)
            SetTextRegionsHidden(frame, true)
        end
        -- Really hidden (or about to be, by HideWindow): nothing
        -- invisible is left on screen or eating clicks.
    end
end

local function VisualHide(window)
    visuallyHidden[window] = true
    pendingHide[window] = true
    window:SetAlpha(0)
    -- Same coin-escape leak as Bags (bank "Buy slot" cost).
    SetTextRegionsHidden(window, true)
    SetWindowMouseState(window)
    -- NOTE: no EnableMouse(false) here - on a window containing
    -- secure buttons that call is protected in combat and was
    -- the "Interface action failed because of an AddOn" error.
    -- Hit-rect shrinking is deferred in combat, so for the
    -- brief visual hide a right click exactly on an invisible
    -- secure slot could use the item until combat ends.
    if window == frame and searchBox then
        searchBox:ClearFocus()
    elseif window == bankFrame and bankSearchBox then
        bankSearchBox:ClearFocus()
    end
    GameTooltip:Hide()
end

local function ShowWindow(window)
    if window == frame then
        bagsOpen = true
        bagsFrameHidden = false
        if CombatOpenEnabled() and not GetDB().useDefault then
            -- Always-shown frame, opening is just alpha, so it
            -- works in combat and shows the last laid-out grid
            -- (safe visuals refresh in combat; structure on
            -- combat end).
            pendingShow[frame] = nil
            if not frame:IsShown() then
                -- Really hidden (default mode toggled in combat,
                -- or an external hide): Show() is protected in
                -- combat, so the loader restores it when combat
                -- ends.
                bagsNeedsReshow = true
                if not InCombatLockdown() then
                    bagsNeedsReshow = false
                    frame:Show()
                end
            end
            if visuallyHidden[frame] then RestoreVisual(frame) end
            SyncBagsWindow()
            return
        end
        -- Default mode: real Show/Hide.
        bagsNeedsReshow = false
        if visuallyHidden[frame] then
            -- Closed visually during this combat and reopened:
            -- still technically shown, so no protected call.
            RestoreVisual(frame)
            SyncBagsWindow()
            return
        end
        if frame:IsShown() then
            SyncBagsWindow()
            return
        end
        if InCombatLockdown() then
            -- A hidden secure-parent window cannot be shown in
            -- combat; queue it for combat end, cancellable by
            -- toggling closed again (HideWindow clears this).
            if not pendingShow[frame] then
                pendingShow[frame] = true
                deferredActions[#deferredActions + 1] = function()
                    if pendingShow[frame] and bagsOpen
                        and not CombatOpenEnabled()
                        and not GetDB().useDefault then
                        pendingShow[frame] = nil
                        frame:Show()  -- OnShow refreshes
                        SyncBagsWindow()
                    end
                end
            end
        else
            pendingShow[frame] = nil
            frame:Show()  -- OnShow refreshes
            SyncBagsWindow()
        end
        return
    end
    if visuallyHidden[window] then
        -- Still technically shown, just invisible: bringing it
        -- back needs no protected call, even in combat.
        RestoreVisual(window)
        return
    end
    if window:IsShown() then return end
    if InCombatLockdown() then
        -- A hidden secure-parent window cannot be shown in
        -- combat at all; queue it, cancellable via HideWindow.
        if not pendingShow[window] then
            pendingShow[window] = true
            deferredActions[#deferredActions + 1] = function()
                if pendingShow[window] then
                    pendingShow[window] = nil
                    window:Show()
                    SetWindowMouseState(window)
                end
            end
        end
    else
        window:Show()
        SetWindowMouseState(window)
    end
end

local function HideWindow(window)
    if window == frame then
        bagsOpen = false
        if searchBox then searchBox:ClearFocus() end
        GameTooltip:Hide()
        if CombatOpenEnabled() and not GetDB().useDefault then
            SyncBagsWindow()
            return
        end
        -- Default mode: really hide.
        if pendingShow[frame] then
            -- Cancel an open queued for combat end.
            pendingShow[frame] = nil
            SyncBagsWindow()
            return
        end
        if not frame:IsShown() then
            if visuallyHidden[frame] then RestoreVisual(frame) end
            SyncBagsWindow()
            return
        end
        if InCombatLockdown() then
            -- Real Hide() is protected in combat: visual alpha
            -- hide until combat ends, when the
            -- loader really hides it.
            if not visuallyHidden[frame] then
                VisualHide(frame)
            end
        else
            if visuallyHidden[frame] then RestoreVisual(frame) end
            bagsIntentionalHide = true
            frame:Hide()
            SyncBagsWindow()
        end
        return
    end
    if pendingShow[window] then
        pendingShow[window] = nil
        return
    end
    if not window:IsShown() then
        if visuallyHidden[window] then RestoreVisual(window) end
        return
    end
    if InCombatLockdown() then
        if not visuallyHidden[window] then
            VisualHide(window)
        end
    else
        if visuallyHidden[window] then RestoreVisual(window) end
        window:Hide()
    end
end

-- Esc closes Bags only in default mode (real Show/Hide): an
-- always-shown combat-open frame in UISpecialFrames would
-- swallow every Esc press even while closed, breaking the
-- game menu / target clear.
local function SetBagsEscEnabled(enabled)
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == "BagForeverFrame" then
            table.remove(UISpecialFrames, i)
        end
    end
    if enabled then
        table.insert(UISpecialFrames, "BagForeverFrame")
    end
end

-- Apply db.combatOpen to the effective mode and sync the Bags
-- window to it. Only ever runs out of combat (the slash
-- command defers it under lockdown), so Show/Hide/SetAlpha and
-- UISpecialFrames changes here are all safe. It reads the
-- SavedVariables flag at run time, so toggling twice during
-- one combat applies the final choice.
local function ApplyCombatOpenMode()
    combatOpenEffective = GetDB().combatOpen and true or false
    if not frame then return end
    SetBagsEscEnabled(not combatOpenEffective
        and not GetDB().useDefault)
    pendingShow[frame] = nil
    bagsNeedsReshow = false
    if GetDB().useDefault then
        -- Default-bags mode owns the frame state (really
        -- hidden); just keep Esc off.
        return
    end
    bagsFrameHidden = false
    if combatOpenEffective then
        -- Always-shown: restore alpha/text first if it was
        -- visually hidden, show if really hidden (OnShow
        -- refreshes the grid), then sync open/closed alpha.
        if visuallyHidden[frame] then RestoreVisual(frame) end
        if not frame:IsShown() then frame:Show() end
        SyncBagsWindow()
    else
        -- Default: really shown when open, really hidden when
        -- closed.
        if visuallyHidden[frame] then RestoreVisual(frame) end
        if bagsOpen then
            if not frame:IsShown() then frame:Show() end
            SyncBagsWindow()
        else
            frame:SetAlpha(1)
            SetTextRegionsHidden(frame, false)
            if frame:IsShown() then
                bagsIntentionalHide = true
                frame:Hide()
            end
            SyncBagsWindow()
        end
    end
end

local QUALITY_COLORS = ITEM_QUALITY_COLORS

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99BagForever:|r " .. msg)
end

-- Update notice: addons cannot access the internet, so versions
-- are exchanged over the addon comm channel. We broadcast our
-- version to guild and party/raid (throttled) and warn once per
-- session if someone there runs a newer BagForever.
local COMM_PREFIX = "BagForever"
-- RegisterAddonMessagePrefix was added in 4.1; on 3.3.5 prefixes
-- work without registration, so only call it when it exists.
if RegisterAddonMessagePrefix then
    RegisterAddonMessagePrefix(COMM_PREFIX)
end
local lastBroadcast = -300
local updateNotified = false

local function VersionParts(version)
    local parts = {}
    for part in tostring(version):gmatch("%d+") do
        parts[#parts + 1] = tonumber(part)
    end
    return parts
end

local function IsNewerVersion(other)
    local mine = VersionParts(VERSION)
    local theirs = VersionParts(other)
    for i = 1, math.max(#mine, #theirs) do
        local a = mine[i] or 0
        local b = theirs[i] or 0
        if b ~= a then return b > a end
    end
    return false
end

local function BroadcastVersion()
    local now = GetTime()
    if now - lastBroadcast < 300 then return end
    local sent = false
    if IsInGuild() then
        SendAddonMessage(COMM_PREFIX, "V:" .. VERSION, "GUILD")
        sent = true
    end
    if GetNumRaidMembers() > 0 then
        SendAddonMessage(COMM_PREFIX, "V:" .. VERSION, "RAID")
        sent = true
    elseif GetNumPartyMembers() > 0 then
        SendAddonMessage(COMM_PREFIX, "V:" .. VERSION, "PARTY")
        sent = true
    end
    if sent then lastBroadcast = now end
end

local function OnAddonMessage(prefix, message, sender)
    if prefix ~= COMM_PREFIX or updateNotified then return end
    if sender == UnitName("player") then return end
    local other = message and message:match("^V:([%d%.]+)$")
    if other and IsNewerVersion(other) then
        updateNotified = true
        Print("a new version (" .. other .. ") is available - "
            .. "github.com/grimgravy/BagForever")
    end
end

GetDB = function()
    if not BagForeverDB then
        BagForeverDB = {}
    end
    return BagForeverDB
end

-- Item quantity tooltip: how many of the hovered item are in
-- the bags and in the bank. Bags are counted live; the bank
-- is counted live while the bank is open and from a
-- per-character SavedVariables cache otherwise (updated on
-- BANKFRAME_OPENED and on bag changes while the bank is
-- open), so the bank line only appears after the character
-- has visited the bank at least once with this version.
local function ItemIDFromLink(link)
    if not link then return nil end
    return tonumber(link:match("item:(%d+)"))
end

local function CountItemInContainers(itemID, firstBag, lastBag)
    local total = 0
    for bag = firstBag, lastBag do
        for slot = 1, GetContainerNumSlots(bag) or 0 do
            if ItemIDFromLink(GetContainerItemLink(bag, slot)) == itemID then
                local _, count = GetContainerItemInfo(bag, slot)
                total = total + (count or 1)
            end
        end
    end
    return total
end

local function BankCacheKey()
    return (GetRealmName() or "?") .. "-" .. (UnitName("player") or "?")
end

local function UpdateBankCache()
    if not bankOpen then return end
    local counts = {}
    for bag = -1, 11 do
        if bag == -1 or bag >= 5 then
            for slot = 1, GetContainerNumSlots(bag) or 0 do
                local itemID = ItemIDFromLink(
                    GetContainerItemLink(bag, slot))
                if itemID then
                    local _, count = GetContainerItemInfo(bag, slot)
                    counts[tostring(itemID)] =
                        (counts[tostring(itemID)] or 0) + (count or 1)
                end
            end
        end
    end
    local db = GetDB()
    if not db.bankCounts then db.bankCounts = {} end
    db.bankCounts[BankCacheKey()] = counts
end

local function AddQuantityTooltipLines(bag, slot)
    local itemID = ItemIDFromLink(GetContainerItemLink(bag, slot))
    if not itemID then return end
    local bagsCount = CountItemInContainers(itemID, 0, 4)
    local bankCount, bankKnown
    if bankOpen then
        bankCount = CountItemInContainers(itemID, -1, -1)
            + CountItemInContainers(itemID, 5, 11)
        bankKnown = true
    else
        local db = GetDB()
        local cache = db.bankCounts and db.bankCounts[BankCacheKey()]
        if cache then
            bankCount = cache[tostring(itemID)] or 0
            bankKnown = true
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Bags: " .. bagsCount, 1, 1, 1)
    if bankKnown then
        GameTooltip:AddLine("Bank: " .. bankCount, 1, 1, 1)
        GameTooltip:AddLine("Total: " .. (bagsCount + bankCount),
            1, 0.82, 0)
    end
end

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

-- Empty-slot design (WoW Forever style): dark brown gradient
-- with a faint wing emblem watermark in the center and a thin
-- dark-gold border. The emblem is the Avenging Wrath wing icon
-- (Spell_Holy_AvengineWrath, a stock 3.3.5 icon), desaturated
-- and tinted brown at low alpha so it reads as a watermark.
-- Shown only while the slot is empty; hidden under any item.
local function CreateEmptySlotArt(button)
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    bg:SetPoint("TOPLEFT", 2, -2)
    bg:SetPoint("BOTTOMRIGHT", -2, 2)
    -- vertical gradient: near-black brown at the bottom,
    -- warmer dark brown at the top
    if bg.SetGradientAlpha then
        bg:SetGradientAlpha("VERTICAL",
            0.03, 0.02, 0.01, 1,
            0.17, 0.12, 0.07, 1)
    else
        bg:SetVertexColor(0.09, 0.06, 0.04, 1)
    end
    button.emptyBg = bg

    local emblem = button:CreateTexture(nil, "ARTWORK")
    emblem:SetTexture("Interface\\Icons\\Spell_Holy_AvengineWrath")
    emblem:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local size = (button:GetWidth() or SLOT_SIZE) * 0.82
    emblem:SetWidth(size)
    emblem:SetHeight(size)
    emblem:SetPoint("CENTER", 0, 0)
    if emblem.SetDesaturated then
        emblem:SetDesaturated(true)
    end
    emblem:SetVertexColor(0.62, 0.48, 0.30)
    emblem:SetAlpha(0.20)
    button.emptyEmblem = emblem
end

local function SetEmptySlotArt(button, isEmpty)
    if button.emptyBg then
        if isEmpty then button.emptyBg:Show()
        else button.emptyBg:Hide() end
    end
    if button.emptyEmblem then
        if isEmpty then
            button.emptyEmblem:SetAlpha(0.20)
            button.emptyEmblem:Show()
        else
            button.emptyEmblem:Hide()
        end
    end
    if isEmpty then
        button:SetBackdropColor(0.09, 0.06, 0.04, 1)
        button:SetBackdropBorderColor(0.34, 0.27, 0.17, 1)
    else
        button:SetBackdropColor(0.08, 0.08, 0.08, 1)
    end
end

local function UpdateButton(button, bag, slot, text, filter, visualOnly)
    button.bag = bag
    button.slot = slot
    -- secure right-click use: type2/bag/slot attributes, except
    -- while a merchant/bank/mail/trade/auction/guild-bank context
    -- is open, where type2 stays nil so right-click performs the
    -- context action in PreClick instead of equipping/using.
    -- Refresh() is deferred in combat, so this never runs under
    -- combat lockdown; the guard is belt and braces.
    if not InCombatLockdown() then
        button:SetAttribute("type2", RightClickType2())
        button:SetAttribute("bag", bag)
        button:SetAttribute("slot", slot)
    end

    local texture, count, locked, quality = GetContainerItemInfo(bag, slot)
    local link = GetContainerItemLink(bag, slot)

    if texture then
        SetEmptySlotArt(button, false)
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
            if visualOnly then
                button.cooldown:SetAlpha(1)
            else
                button.cooldown:Show()
            end
        elseif visualOnly then
            -- cooldown is a frame inside a secure button; toggling
            -- its visibility in combat can be protected, alpha is not
            button.cooldown:SetAlpha(0)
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
        SetEmptySlotArt(button, true)
        button.icon:Hide()
        button.count:Hide()
        button.quest:Hide()
        if visualOnly then
            button.cooldown:SetAlpha(0)
        else
            button.cooldown:Hide()
        end
    end

    button.link = link
    if not visualOnly then
        button:Show()
    end
end

-- Runs before the secure click handler. Left click keeps the
-- insecure interactions (pickup/drag, link, dress up, split -
-- none of them protected). Right click normally does nothing
-- here and is performed by the secure handler from the
-- type2/bag/slot attributes, which is what makes item use work
-- without a blocked-action error; but while a merchant, bank,
-- mail, trade, auction or guild-bank context is open, type2 is
-- cleared (see ApplyRightClickMode) and right-click performs
-- UseContainerItem here instead, so it sells / deposits /
-- withdraws / attaches like the default bags rather than
-- equipping or using the item. Those context actions are not
-- protected (the default UI calls UseContainerItem insecurely
-- for them). If type2 is still "item" (context changed during
-- combat, attribute update deferred), do nothing here so the
-- click is not performed twice; the secure handler runs alone.
local function ButtonPreClick(self, mouseButton)
    if not SlotWindowIsOpen(self) then return end
    if mouseButton == "RightButton" and not InCombatLockdown() then
        -- Self-heal a stuck context (missed MAIL_CLOSED /
        -- AUCTION_HOUSE_CLOSED / etc.) from the frames
        -- themselves, then make sure this button's secure
        -- attributes match it before the secure handler runs:
        -- PreClick runs first, so restoring type2="item" here
        -- makes this very click use/learn the item (e.g. a pet
        -- looted from auction mail) instead of doing nothing
        -- or running blocked insecure UseContainerItem.
        -- SetAttribute is protected in combat, hence the guard;
        -- in combat the deferred ApplyRightClickMode settles
        -- it when combat ends.
        SyncRightClickContexts()
        if self.bag then
            self:SetAttribute("bag", self.bag)
            self:SetAttribute("slot", self.slot)
        end
        self:SetAttribute("type2", RightClickType2())
    end
    -- Shift+right-click is stack split (below), never item use
    -- or a context action: the secure handler is neutralised
    -- for it by the shift-type2 ATTRIBUTE_NOOP attributes set
    -- at button creation, so let it through here even when
    -- type2="item" would normally make PreClick stand aside.
    if mouseButton == "RightButton" and not IsShiftKeyDown()
        and (not RightClickContextActive()
            or self:GetAttribute("type2") ~= nil) then
        return
    end
    local bag = self:GetAttribute("bag")
    local slot = self:GetAttribute("slot")
    if bag == nil then bag, slot = self.bag, self.slot end
    if not bag then return end

    -- Stack split: Shift+right-click on a stack opens the
    -- split dialog (Alt+click kept as an
    -- alternative). OpenStackSplitFrame(maxStack, parent, anchor,
    -- anchorTo) is the 3.3.5 FrameXML dialog; on confirm it calls
    -- parent.SplitStack(splitCount), which our custom buttons must
    -- provide (the default template does it for Blizzard buttons).
    local function OpenSplit()
        local _, count, locked = GetContainerItemInfo(bag, slot)
        if count and count > 1 and not locked and OpenStackSplitFrame then
            self.SplitStack = function(_, splitCount)
                SplitContainerItem(bag, slot, splitCount)
            end
            OpenStackSplitFrame(count, self, "BOTTOMLEFT", "TOPLEFT")
            -- The bags/bank windows are BACKGROUND-strata frames
            -- (below Healium/unit frames), so the split dialog
            -- would already open above them. Raise the dialog
            -- well above both windows every time it opens, and keep
            -- it on screen for top-row items. Leaving it raised is
            -- harmless; it only shows for stack splits.
            if StackSplitFrame then
                StackSplitFrame:SetFrameStrata("FULLSCREEN_DIALOG")
                StackSplitFrame:SetFrameLevel(100)
                if StackSplitFrame.SetClampedToScreen then
                    StackSplitFrame:SetClampedToScreen(true)
                end
                if StackSplitFrame.Raise then
                    StackSplitFrame:Raise()
                end
            end
            return true
        end
        return false
    end

    if IsShiftKeyDown() and self.link then
        if mouseButton == "RightButton" then
            -- Shift+right-click divides the stack. A single
            -- item does nothing (never use/sell/attach it).
            OpenSplit()
            return
        end
        -- Shift+left-click copies the item: link into chat
        -- while the chat edit box is open, or the item name
        -- into the auction search box on the Browse tab.
        local editBox = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
        if editBox then
            ChatEdit_InsertLink(self.link)
            return
        end
        -- Shift-click with the auction Browse tab open fills the
        -- auction search box with the item name, like the
        -- default bags (ChatEdit_InsertLink does this for
        -- Blizzard buttons; our buttons must do it themselves).
        -- The 3.3.5 search edit box is the global BrowseName.
        local browseName = BrowseName or AuctionFrameBrowseName
        if browseName and AuctionFrame and AuctionFrame:IsShown()
            and (not AuctionFrameBrowse
                or AuctionFrameBrowse:IsShown()) then
            local itemName = GetItemInfo(self.link)
            if itemName then
                browseName:SetText(itemName)
                if browseName.SetFocus then
                    browseName:SetFocus()
                end
                return
            end
        end
        -- No chat focus and no auction Browse tab: do
        -- nothing (never pick the stack up on Shift, and
        -- splitting is Shift+right-click now).
        return
    end

    if IsShiftKeyDown() and mouseButton == "RightButton" then
        -- Empty slot (no link): Shift+right-click still must
        -- not fall through to a context action.
        return
    end

    if IsControlKeyDown() and self.link then
        DressUpItemLink(self.link)
        return
    end

    if IsAltKeyDown() and mouseButton == "LeftButton" then
        -- Alt+click equips equippable items (swap with equipped),
        -- when no merchant/bank/mail/trade context is open.
        -- Stackable non-equippables keep Alt split.
        local link = GetContainerItemLink(bag, slot)
        if link and IsEquippableItem(link)
            and not RightClickContextActive() then
            if InCombatLockdown() then
                local equipLoc = select(9, GetItemInfo(link))
                local weapon = equipLoc == "INVTYPE_WEAPON"
                    or equipLoc == "INVTYPE_2HWEAPON"
                    or equipLoc == "INVTYPE_WEAPONMAINHAND"
                    or equipLoc == "INVTYPE_WEAPONOFFHAND"
                    or equipLoc == "INVTYPE_SHIELD"
                    or equipLoc == "INVTYPE_HOLDABLE"
                    or equipLoc == "INVTYPE_RANGED"
                    or equipLoc == "INVTYPE_RANGEDRIGHT"
                    or equipLoc == "INVTYPE_THROWN"
                    or equipLoc == "INVTYPE_RELIC"
                if not weapon then
                    Print("You cannot change armor in combat.")
                    return
                end
            end
            EquipItemByName(link)
            return
        end
        if OpenSplit() then return end
    end

    if mouseButton == "RightButton" then
        -- Context right-click (sell/deposit/withdraw/attach).
        -- Modifier clicks above keep precedence (link, dress up,
        -- split), as in the default bags.
        if not GetContainerItemLink(bag, slot) then return end
        if rightClickContext.auction then
            -- Auction house: do NOT call UseContainerItem here.
            -- It is protected situationally -- with the auction
            -- window open it tries to place/use the item and
            -- the client blocks it from tainted addon code
            -- ("BagForever has been blocked from an action only
            -- available to the Blizzard UI"). Place the item
            -- the way auction addons do instead: pick it up
            -- and drop it into the create-auction slot with
            -- ClickAuctionSellItemButton, neither of which is
            -- protected. Switch to the Auctions tab first when
            -- Browse/Bids is showing, so the sell slot is
            -- visible, like right-clicking in the default bags.
            if CursorHasItem and CursorHasItem() then return end
            if AuctionFrameAuctions
                and not AuctionFrameAuctions:IsShown()
                and AuctionFrameTab3 then
                pcall(function() AuctionFrameTab3:Click() end)
            end
            PickupContainerItem(bag, slot)
            if CursorHasItem and CursorHasItem()
                and ClickAuctionSellItemButton then
                ClickAuctionSellItemButton()
                if CursorHasItem() then
                    -- A previous item was swapped out of the
                    -- sell slot (or this item cannot be
                    -- auctioned and was rejected): put whatever
                    -- is on the cursor back into the bag slot
                    -- it came from, which is now empty.
                    PickupContainerItem(bag, slot)
                    if CursorHasItem() and ClearCursor then
                        ClearCursor()
                    end
                end
            end
            return
        end
        UseContainerItem(bag, slot)
        return
    end

    PickupContainerItem(bag, slot)
end

local function ButtonOnEnter(self)
    if not SlotWindowIsOpen(self) then
        if hoveredButton == self then hoveredButton = nil end
        GameTooltip:Hide()
        UpdateHoverCursor()
        return
    end
    hoveredButton = self
    -- Same self-heal as PreClick, one hover earlier, so the
    -- context cursor and type2 are already right by the click.
    if not InCombatLockdown() then
        SyncRightClickContexts()
    end
    UpdateHoverCursor()
    if not self.bag then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetBagItem(self.bag, self.slot)
    AddQuantityTooltipLines(self.bag, self.slot)
    GameTooltip:Show()
    ShowCompareTooltips(self)
end

local function CreateSlotButton(parent, store, index)
    local name = parent:GetName() .. "Slot" .. index
    local button = CreateFrame("Button", name, parent,
        "SecureActionButtonTemplate")
    -- parent is the scroll child; its parent is the scroll
    -- frame, whose parent is the window.
    button.bfWindow = parent:GetParent()
        and parent:GetParent():GetParent()
    button:SetWidth(SLOT_SIZE)
    button:SetHeight(SLOT_SIZE)
    button:SetBackdrop({
        bgFile = "Interface\\Buttons\\UI-EmptySlot",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false,
        edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    button:SetBackdropColor(0.09, 0.06, 0.04, 1)
    button:SetBackdropBorderColor(0.34, 0.27, 0.17, 1)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    local hitInset = WindowIsOpen(button.bfWindow) and 0 or 1000
    button:SetHitRectInsets(hitInset, hitInset, hitInset, hitInset)
    button:SetAttribute("type1", nil)
    button:SetAttribute("type2", RightClickType2())
    -- Shift+right-click splits the stack in PreClick, so the
    -- secure handler must not also use the item: modified
    -- attributes win over type2, and ATTRIBUTE_NOOP excludes
    -- the action entirely (also in combat, where type2
    -- cannot be cleared). Cover every Shift combination.
    local noop = ATTRIBUTE_NOOP or ""
    button:SetAttribute("shift-type2", noop)
    button:SetAttribute("alt-shift-type2", noop)
    button:SetAttribute("ctrl-shift-type2", noop)
    button:SetAttribute("alt-ctrl-shift-type2", noop)
    -- do not override OnClick: it belongs to the secure template
    button:SetScript("PreClick", ButtonPreClick)
    button:SetScript("OnDragStart", function(self)
        if self.bag and SlotWindowIsOpen(self) then
            PickupContainerItem(self.bag, self.slot)
        end
    end)
    button:SetScript("OnReceiveDrag", function(self)
        if self.bag and SlotWindowIsOpen(self) then
            PickupContainerItem(self.bag, self.slot)
        end
    end)
    button:SetScript("OnEnter", ButtonOnEnter)
    button:SetScript("OnLeave", ButtonOnLeave)

    CreateEmptySlotArt(button)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetPoint("TOPLEFT", 3, -3)
    button.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    button.cooldown:EnableMouse(false)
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

-- Lay out a slot grid inside a window scroll area; returns width,
-- height. Flat grid in bag order. The window height is clamped to
-- the screen and the grid scrolls (mouse wheel / scrollbar) when
-- the content is taller; the scrollbar hides when everything fits.
local function LayoutGrid(window, store, slots, text,
        headerHeight, cols, filter)
    local gridWidth = cols * SLOT_SIZE + (cols - 1) * SLOT_GAP
    local child = window.scrollChild

    local rows = math.max(1, math.ceil(#slots / cols))
    local contentHeight = rows * SLOT_SIZE + (rows - 1) * SLOT_GAP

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

    window.bfHeaderHeight = headerHeight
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

    -- Place slot buttons (pooled; secure attributes are set by
    -- UpdateButton, refresh never runs in combat).
    for index, entry in ipairs(slots) do
        local button = store[index]
            or CreateSlotButton(child, store, index)
        local col = (index - 1) % cols
        local row = math.floor((index - 1) / cols)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", child, "TOPLEFT",
            col * (SLOT_SIZE + SLOT_GAP),
            -row * (SLOT_SIZE + SLOT_GAP))
        UpdateButton(button, entry.bag, entry.slot, text, filter)
    end
    for i = #slots + 1, #store do
        store[i]:Hide()
    end
    return width, height
end

local function Refresh()
    if InCombatLockdown() then
        -- Structural refresh (layout, attributes, show/hide of
        -- secure buttons) is protected in combat and is deferred;
        -- only safe visuals (icon, count, border, cooldown, dim)
        -- update now, so looting/cooldowns still show correctly.
        pendingRefresh = true
        if frame and bagsOpen and frame:IsShown() then
            for _, button in ipairs(buttons) do
                if button.bag and button:IsShown() then
                    UpdateButton(button, button.bag, button.slot,
                        searchText, bagsFilter, true)
                end
            end
        end
        UpdateHoverCursor()
        return
    end
    if not frame then return end
    -- Lay out even while closed out of combat (hidden frame in
    -- default mode, alpha 0 in combat-open mode), so the grid
    -- and secure attributes are current when it opens.

    local slots, total, free = CollectSlots({ 0, 1, 2, 3, 4 })
    local cols
    if total <= 40 then
        cols = 8
    elseif total <= 80 then
        cols = 10
    else
        cols = 12
    end
    local width = LayoutGrid(frame, buttons, slots,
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
    footerText:SetText(moneyText .. "   "
        .. "|TInterface\\AddOns\\BagForever\\media\\slots:14:14|t "
        .. "|cffaaaaaa" .. free .. "/" .. total .. " free slots|r")

    if sortState then
        junkButton:Disable()
    else
        junkButton:Enable()
    end
    -- Window may have resized; keep the closed state
    -- matched to the new rect.
    if not bagsOpen then SyncBagsWindow() end
    UpdateHoverCursor()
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
                SetEmptySlotArt(button, false)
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
                SetEmptySlotArt(button, true)
                button.icon:Hide()
            end
            button:Enable()
        else
            SetEmptySlotArt(button, true)
            if button.emptyEmblem then
                button.emptyEmblem:SetAlpha(0.08)
            end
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
        if bankFrame and bankFrame:IsShown()
            and not visuallyHidden[bankFrame] then
            for _, button in ipairs(bankButtons) do
                if button.bag and button:IsShown() then
                    UpdateButton(button, button.bag, button.slot,
                        bankSearchText, bankFilter, true)
                end
            end
        end
        UpdateHoverCursor()
        return
    end
    if not bankFrame or not bankFrame:IsShown()
        or visuallyHidden[bankFrame] then return end

    local slots, total, free = CollectSlots(BankBagIds())
    local cols = total <= 40 and 8 or 12
    local width = LayoutGrid(bankFrame, bankButtons, slots,
        bankSearchText, BANK_HEADER_HEIGHT, cols, bankFilter)
    bankSearchBox:SetWidth(width - PADDING * 2 - 24)
    LayoutFilterButtons(bankFilter, width)

    bankFooterText:SetText(
        "|TInterface\\AddOns\\BagForever\\media\\slots:14:14|t "
        .. "|cffaaaaaa" .. free .. "/" .. total .. " free slots|r")
    UpdateBankBagButtons()
    UpdateHoverCursor()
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
    -- Enable() on buttons anchored to a secure-parent window can
    -- be protected in combat (sort stops when combat starts), so
    -- re-enabling is deferred until combat ends.
    DeferOrRun(function()
        if sortButton then sortButton:Enable() end
        if bankSortButton then bankSortButton:Enable() end
        if junkButton then junkButton:Enable() end
        if buySlotButton then buySlotButton:Enable() end
    end)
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
        if not bagsOpen then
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
    elseif not frame or not bagsOpen then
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
    if bagsOpen then
        HideWindow(frame)
        -- In combat-open mode no OnHide fires for the
        -- always-shown frame, so stop a running bags sort here
        -- (closing used to do it; harmless duplicate otherwise).
        if sortState and sortState.kind == "bags" then
            StopSort("Sort stopped.")
        end
    else
        ShowWindow(frame)
        -- Clear any stuck right-click context before Refresh
        -- stamps type2 onto the slot buttons.
        if not InCombatLockdown() then
            SyncRightClickContexts()
        end
        Refresh()
    end
end

-- Gold FontAwesome icon at the left of a footer button, text
-- shifted right to clear it. Child texture only: no mouse of
-- its own, so the button's closed-state mouse guard covers it.
local function AddButtonIcon(button, texturePath)
    local tex = button:CreateTexture(nil, "OVERLAY")
    tex:SetSize(14, 14)
    tex:SetPoint("LEFT", button, "LEFT", 6, 0)
    tex:SetTexture(texturePath)
    local label = button:GetFontString()
    if label then
        label:ClearAllPoints()
        label:SetPoint("CENTER", button, "CENTER", 9, 0)
    end
end

local function CreateSearchBox(parent, onChanged)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetHeight(20)
    box:SetPoint("TOPLEFT", PADDING + 6, -38)
    box:SetAutoFocus(false)
    -- Dark inset search field like the WoW Forever bag: hide
    -- the InputBoxTemplate border art and use a dark backdrop
    -- with a thin muted-gold edge instead.
    for _, region in ipairs({ box:GetRegions() }) do
        if region:GetObjectType() == "Texture" then
            region:SetAlpha(0)
        end
    end
    box:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 10,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    box:SetBackdropColor(0.02, 0.02, 0.02, 0.92)
    box:SetBackdropBorderColor(0.45, 0.38, 0.22, 1)
    -- Typed text bright white so it reads on the dark field.
    box:SetTextColor(1, 1, 1)
    -- Gold magnifying glass at the left inside the box; typed
    -- text is inset so it never overlaps the icon. FontAwesome
    -- fa-search glyph rendered gold into media/search.tga
    -- (the retail searchbox icon does not exist in 3.3.5).
    box:SetTextInsets(24, 20, 0, 0)
    local icon = CreateFrame("Button", nil, box)
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", box, "LEFT", 3, 0)
    local iconTex = icon:CreateTexture(nil, "OVERLAY")
    iconTex:SetAllPoints(icon)
    iconTex:SetTexture("Interface\\AddOns\\BagForever\\media\\search")
    icon:SetScript("OnClick", function()
        if WindowIsOpen(parent) then box:SetFocus() end
    end)
    RegisterMouseControl(parent, icon)
    -- Clear (x) button at the right, only while text present.
    local clear = CreateFrame("Button", nil, box)
    clear:SetSize(14, 14)
    clear:SetPoint("RIGHT", box, "RIGHT", -2, 0)
    local clearTex = clear:CreateTexture(nil, "OVERLAY")
    clearTex:SetAllPoints(clear)
    clearTex:SetTexture("Interface\\RAIDFRAME\\ReadyCheck-NotReady")
    clearTex:SetVertexColor(0.85, 0.75, 0.55)
    clear:Hide()
    clear:SetScript("OnClick", function()
        if not WindowIsOpen(parent) then return end
        box:SetText("")
        box:SetFocus()
    end)
    RegisterMouseControl(parent, clear)
    box:SetScript("OnTextChanged", function(self)
        if self:GetText() == "" then clear:Hide() else clear:Show() end
        onChanged(self:GetText():lower())
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)

    RegisterMouseControl(parent, box)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", box, "LEFT", 26, 0)
    -- Light warm grey-gold placeholder, readable on the dark box
    -- (GameFontDisableSmall was too dark).
    label:SetTextColor(0.85, 0.80, 0.65)
    label:SetText("Search")
    box:SetScript("OnEditFocusGained", function(self)
        if not WindowIsOpen(parent) then
            self:ClearFocus()
            return
        end
        label:Hide()
    end)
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
-- Type filters carry a gold FontAwesome icon (media/*.tga):
-- shield, flask, cubes, file-text, ellipsis. All has none.
local TYPE_FILTERS = {
    { label = "All", value = nil },
    { label = "Equip", value = 1, icon = "equip" },
    { label = "Consum.", value = 2, icon = "consum" },
    { label = "Trade", value = 3, icon = "trade" },
    { label = "Quest", value = 4, icon = "quest" },
    { label = "Misc", value = 5, icon = "misc" },
}
local FILTER_ROW_Y = { quality = -62, category = -84 }

local function UpdateFilterButtons(filter)
    if not filter.buttons then return end
    for _, group in ipairs({ "quality", "category" }) do
        for _, button in ipairs(filter.buttons[group]) do
            if filter[group] == button.filterValue then
                button:SetBackdropBorderColor(1, 0.82, 0, 1)
                button:SetBackdropColor(0.25, 0.2, 0.05, 1)
                if button.iconTex then button.iconTex:SetAlpha(1) end
            else
                button:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
                button:SetBackdropColor(0.08, 0.08, 0.08, 1)
                if button.iconTex then button.iconTex:SetAlpha(0.45) end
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
            RegisterMouseControl(parent, button)
            local text = button:CreateFontString(nil, "OVERLAY",
                "GameFontNormalSmall")
            if def.icon then
                -- Child texture only, no mouse of its own:
                -- the button's closed-state guard covers it.
                local iconTex = button:CreateTexture(nil, "OVERLAY")
                iconTex:SetSize(12, 12)
                iconTex:SetPoint("LEFT", button, "LEFT", 4, 0)
                iconTex:SetTexture(
                    "Interface\\AddOns\\BagForever\\media\\" .. def.icon)
                button.iconTex = iconTex
                text:SetPoint("CENTER", 7, 0)
            else
                text:SetPoint("CENTER", 0, 0)
            end
            text:SetText(def.label)
            if group.key == "quality" and def.value ~= nil then
                local color = QUALITY_COLORS[def.value]
                if color then
                    text:SetTextColor(color.r, color.g, color.b)
                end
            end
            button:SetScript("OnClick", function()
                if not WindowIsOpen(parent) then return end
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


-- Dragging a window. Out of combat the window itself moves
-- (StartMoving). In combat it cannot: the secure slot
-- buttons make the window (and the scroll frame) a
-- protected parent, and the client refuses to move, show,
-- hide or re-anchor protected frames under lockdown --
-- calling StartMoving there is the "Interface action
-- failed because of an AddOn" error, so the old code simply
-- ignored drags in combat and the window could not be moved
-- at all mid-fight. Instead, a plain ghost outline (no
-- secure children, parented to UIParent, mouse disabled so
-- it never blocks Healium or anything else) follows the
-- mouse, and on drop the real move is queued through
-- DeferOrRun: the window jumps to the dropped spot and
-- saves its position the moment combat ends (immediately
-- if combat already ended while dragging). The ghost is
-- sized and scaled like the window and clamped to screen,
-- so the outline is exactly where the window will land.
--
-- The ghost is positioned manually from GetCursorPosition
-- on every OnUpdate, NOT with StartMoving: the 1.4.23 ghost
-- had EnableMouse(false) (so it could not block Healium)
-- and StartMoving on a mouse-disabled frame that never
-- received the mouse-down does not track the cursor in
-- 3.3.5 -- the outline just sat where it spawned and the
-- window "did not move". The drag also starts on
-- OnMouseDown (see CreateDragHandle), not only on
-- OnDragStart, so it does not depend on the client's drag
-- threshold/recognition either; OnDragStart remains as a
-- fallback for drags starting on the window/scroll frame,
-- and the guards below make the duplicate events harmless.
local dragGhost
local dragGhostWindow
local dragGhostSave
local dragDirectWindow
local dragStartCursorX, dragStartCursorY
local dragStartLeft, dragStartBottom
local dragGhostLeft, dragGhostBottom

local function UpdateGhostDragPosition()
    if not dragGhostWindow or not dragGhost then return end
    local cursorX, cursorY = GetCursorPosition()
    local ghostScale = dragGhost:GetEffectiveScale()
    if not cursorX or not ghostScale or ghostScale == 0 then
        return
    end
    -- Cursor deltas are in screen pixels; dividing by the
    -- ghost's effective scale converts them to the offset
    -- units SetPoint expects for the ghost (and, since the
    -- ghost copies the window's scale, for the window too).
    local left = dragStartLeft
        + (cursorX - dragStartCursorX) / ghostScale
    local bottom = dragStartBottom
        + (cursorY - dragStartCursorY) / ghostScale
    -- Clamp the whole outline to the screen.
    local maxLeft = UIParent:GetWidth()
        * UIParent:GetEffectiveScale() / ghostScale
        - dragGhost:GetWidth()
    local maxBottom = UIParent:GetHeight()
        * UIParent:GetEffectiveScale() / ghostScale
        - dragGhost:GetHeight()
    left = math.max(0, math.min(math.max(0, maxLeft), left))
    bottom = math.max(0, math.min(math.max(0, maxBottom), bottom))
    dragGhostLeft, dragGhostBottom = left, bottom
    dragGhost:ClearAllPoints()
    dragGhost:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT",
        left, bottom)
end

local function FinishGhostDrag()
    if not dragGhostWindow then return end
    -- Capture the release point even if OnMouseUp/OnDragStop
    -- beat the next OnUpdate tick.
    UpdateGhostDragPosition()
    local window, save = dragGhostWindow, dragGhostSave
    local left, bottom = dragGhostLeft, dragGhostBottom
    dragGhostWindow, dragGhostSave = nil, nil
    dragGhost:Hide()
    if not left or not bottom then return end
    DeferOrRun(function()
        window:ClearAllPoints()
        window:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT",
            left, bottom)
        if save then save() end
    end)
    if InCombatLockdown() then
        Print("window will move there when combat ends.")
    end
end

local function StartWindowDrag(window, save)
    if not WindowIsOpen(window) then return end
    if dragGhostWindow == window then return end
    if not InCombatLockdown() then
        if dragDirectWindow == window then return end
        dragDirectWindow = window
        window:StartMoving()
        return
    end
    if dragGhostWindow then FinishGhostDrag() end
    if not dragGhost then
        dragGhost = CreateFrame("Frame", nil, UIParent)
        dragGhost:SetFrameStrata("MEDIUM")
        dragGhost:SetFrameLevel(50)
        dragGhost:SetMovable(true)
        dragGhost:SetClampedToScreen(true)
        dragGhost:EnableMouse(false)
        dragGhost:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        dragGhost:SetBackdropColor(0.05, 0.035, 0.025, 0.45)
        dragGhost:SetBackdropBorderColor(1, 0.82, 0.25, 1)
        local label = dragGhost:CreateFontString(nil, "OVERLAY",
            "GameFontNormal")
        label:SetPoint("TOP", 0, -12)
        label:SetTextColor(1, 0.82, 0.25)
        label:SetText("Release to move here when combat ends")
        -- Manual cursor tracking (see the note above), and
        -- finish as soon as the button is actually released:
        -- if the window is closed mid-drag its drag handle
        -- loses mouse and OnMouseUp/OnDragStop may never
        -- fire, so this also keeps the ghost from sticking
        -- to the cursor.
        dragGhost:SetScript("OnUpdate", function()
            if not dragGhostWindow then return end
            if not IsMouseButtonDown("LeftButton") then
                FinishGhostDrag()
            else
                UpdateGhostDragPosition()
            end
        end)
        dragGhost:Hide()
    end
    dragGhostWindow, dragGhostSave = window, save
    dragGhost:SetScale(window:GetScale())
    dragGhost:SetWidth(window:GetWidth())
    dragGhost:SetHeight(window:GetHeight())
    dragStartLeft = window:GetLeft() or 0
    dragStartBottom = window:GetBottom() or 0
    dragGhostLeft, dragGhostBottom = dragStartLeft, dragStartBottom
    dragStartCursorX, dragStartCursorY = GetCursorPosition()
    dragGhost:ClearAllPoints()
    dragGhost:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT",
        dragStartLeft, dragStartBottom)
    dragGhost:Show()
    UpdateGhostDragPosition()
end

local function StopWindowDrag(window, save)
    if dragGhostWindow == window then
        FinishGhostDrag()
        return
    end
    if dragDirectWindow == window then
        dragDirectWindow = nil
    end
    -- Direct (out-of-combat) drag. Combat may have started
    -- mid-drag; StopMovingOrSizing on a protected parent is
    -- then deferred like before, and the window follows the
    -- mouse until combat ends in that rare case.
    DeferOrRun(function()
        window:StopMovingOrSizing()
        if save then save() end
    end)
end

-- Plain drag handle over the title bar. Needed in combat:
-- opening the bags there leaves the window/scroll mouse
-- state deferred off until combat ends (see
-- SetWindowMouseState), so drags starting on the window
-- frame itself never fire; this insecure child is a
-- registered mouse control, so its mouse toggles with the
-- open state immediately, in or out of combat, and a
-- closed alpha-0 window still eats no clicks. It stops
-- short of the close button so that stays clickable.
--
-- The handle itself sits in the MEDIUM strata (the window
-- is BACKGROUND, below Healium): if Healium or another
-- LOW-strata frame overlaps the title bar, a BACKGROUND
-- handle would never receive the mouse-down and the bags
-- could not be dragged away from it at all -- which is
-- exactly when the user needs to move them. The exception
-- is only this 36px title strip and only while the window
-- is open: closing disables the handle's mouse at once
-- (registered mouse control), so a closed/invisible window
-- still never blocks Healium.
local function CreateDragHandle(window, save)
    local handle = CreateFrame("Frame", nil, window)
    handle:SetPoint("TOPLEFT", 0, 0)
    handle:SetPoint("TOPRIGHT", -34, 0)
    handle:SetHeight(36)
    handle:SetFrameStrata("MEDIUM")
    handle:SetFrameLevel(70)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    RegisterMouseControl(window, handle)
    window.bfDragHandle = handle
    -- Start on mouse-down, not only OnDragStart: the ghost
    -- then tracks from the first pixel of movement and does
    -- not depend on drag recognition. OnDragStart/Stop stay
    -- as fallbacks; Start/StopWindowDrag ignore duplicates.
    handle:SetScript("OnMouseDown", function(_, mouseButton)
        if mouseButton == "LeftButton" then
            StartWindowDrag(window, save)
        end
    end)
    handle:SetScript("OnMouseUp", function(_, mouseButton)
        if mouseButton == "LeftButton" then
            StopWindowDrag(window, save)
        end
    end)
    handle:SetScript("OnDragStart", function()
        StartWindowDrag(window, save)
    end)
    handle:SetScript("OnDragStop", function()
        StopWindowDrag(window, save)
    end)
    return handle
end

-- Scrollable grid area inside a window. Slot buttons live in the
-- scroll child; scrolling is mouse wheel or
-- the template scrollbar. Scrolling is blocked in combat (secure
-- buttons inside must not be repositioned under lockdown).
local function CreateScrollArea(window, onDragStop)
    local scroll = CreateFrame("ScrollFrame", window:GetName() .. "Scroll",
        window, "UIPanelScrollFrameTemplate")
    local child = CreateFrame("Frame", window:GetName() .. "ScrollChild",
        scroll)
    child:SetWidth(400)
    child:SetHeight(400)
    -- The scroll child only positions the slot buttons; it
    -- must never eat clicks itself (empty grid space drags
    -- the window via the scroll frame, and a closed alpha-0
    -- window must not block frames behind it).
    child:EnableMouse(false)
    scroll:SetScrollChild(child)
    scroll:EnableMouseWheel(true)
    -- The template scrollbar would SetVerticalScroll on drag/click,
    -- moving the secure slot buttons inside: protected in combat.
    -- Guard its OnValueChanged (thumb drag and arrow buttons both
    -- go through it) and only scroll out of combat.
    local scrollBar = _G[scroll:GetName() .. "ScrollBar"]
    if scrollBar then
        RegisterMouseControl(window, scrollBar)
        -- The scrollbar's up/down arrow buttons are children
        -- with their own mouse state: disabling the scrollbar
        -- alone would leave those two invisible buttons eating
        -- clicks over Healium/other frames while the window is
        -- closed at alpha 0, so register them (recursively)
        -- as mouse controls too.
        local function RegisterScrollBarChildren(parent)
            for _, child in ipairs({ parent:GetChildren() }) do
                RegisterMouseControl(window, child)
                RegisterScrollBarChildren(child)
            end
        end
        RegisterScrollBarChildren(scrollBar)
        scrollBar:SetScript("OnValueChanged", function(_, value)
            if InCombatLockdown() or not WindowIsOpen(window) then
                return
            end
            scroll:SetVerticalScroll(value)
        end)
    end
    scroll:SetScript("OnMouseWheel", function(self, delta)
        if InCombatLockdown() or not WindowIsOpen(window) then
            return
        end
        local maxScroll = math.max(0,
            child:GetHeight() - self:GetHeight())
        local value = self:GetVerticalScroll() - delta * (SLOT_SIZE + SLOT_GAP)
        value = math.max(0, math.min(maxScroll, value))
        self:SetVerticalScroll(value)
    end)
    -- Dragging from empty grid space moves the window.
    scroll:RegisterForDrag("LeftButton")
    scroll:SetScript("OnDragStart", function()
        StartWindowDrag(window, onDragStop)
    end)
    scroll:SetScript("OnDragStop", function()
        StopWindowDrag(window, onDragStop)
    end)
    window.scroll = scroll
    window.scrollChild = child
    return scroll
end


-- Window layering: BACKGROUND strata, frame level 1, not
-- toplevel. Healium (and unit frames generally) live in the
-- LOW strata; the old MEDIUM + toplevel windows were raised
-- above them on every click and stayed in front, covering
-- Healium's health bars and spell buttons and eating the
-- clicks meant for them -- worst while closed at alpha 0 in
-- combat-open mode during combat, when the mouse/hit-rect
-- toggles that free the closed window are protected and
-- deferred until combat ends. BACKGROUND is below LOW at
-- any frame level, so Healium now always renders and clicks
-- above the bags/bank, open or closed, in or out of combat.
-- Tradeoff: where the bags overlap other LOW/MEDIUM UI
-- (action bars, chat, character/merchant panels) that UI
-- draws above the bags instead of the other way round;
-- drag the bags clear of it. Set once at creation, out of
-- combat, before any child (secure slot buttons included)
-- exists, so no protected strata/level change is ever made
-- under lockdown and children inherit the low strata.
local function ApplyWindowLayering(window)
    window:SetFrameStrata("BACKGROUND")
    window:SetFrameLevel(1)
    window:SetToplevel(false)
end

-- WoW Forever style skin: near-black brown window with a thin
-- dark-gold edge instead of the classic stone dialog art,
-- a circular icon at the top-left and a centered gold title.
local function ApplyWindowSkin(window)
    window:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    window:SetBackdropColor(0.05, 0.035, 0.025, 0.97)
    window:SetBackdropBorderColor(0.48, 0.38, 0.19, 1)
end

local function CreateTitleBar(window, text, iconPath, withVersion, cropIcon)
    -- Circular icon, top-left, like the Forever "Mochila"
    -- header, inside the minimap tracking ring. Bags uses
    -- the game's own backpack icon (cropped to hide the
    -- square icon border); Bank keeps the transparent gold
    -- FontAwesome university glyph, which needs no crop.
    local iconFrame = CreateFrame("Frame", nil, window)
    iconFrame:EnableMouse(false)
    iconFrame:SetWidth(34)
    iconFrame:SetHeight(34)
    iconFrame:SetPoint("TOPLEFT", 6, -3)
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 8, -8)
    icon:SetPoint("BOTTOMRIGHT", -8, 8)
    icon:SetTexture(iconPath)
    if cropIcon then
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    local ring = iconFrame:CreateTexture(nil, "OVERLAY")
    ring:SetAllPoints(iconFrame)
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetVertexColor(0.85, 0.70, 0.35)

    local title = window:CreateFontString(nil, "OVERLAY",
        "GameFontNormalLarge")
    title:SetPoint("TOP", window, "TOP", 0, -12)
    title:SetJustifyH("CENTER")
    title:SetTextColor(1, 0.82, 0.25)
    title:SetText(text)

    if withVersion then
        local versionText = window:CreateFontString(nil, "OVERLAY",
            "GameFontNormalSmall")
        versionText:SetPoint("LEFT", title, "RIGHT", 6, -2)
        versionText:SetText("|cff888888v" .. VERSION .. "|r")
    end
    return title
end

-- Close button: UIPanelCloseButton behavior with the classic
-- art replaced by a gold FontAwesome fa-times on a dark red
-- backdrop, WoW Forever style.
local function CreateCloseButton(window, onClick)
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetWidth(24)
    close:SetHeight(24)
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetNormalTexture(nil)
    close:SetPushedTexture(nil)
    close:SetDisabledTexture(nil)
    close:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 10,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    close:SetBackdropColor(0.35, 0.06, 0.05, 1)
    close:SetBackdropBorderColor(0.48, 0.38, 0.19, 1)
    local icon = close:CreateTexture(nil, "OVERLAY")
    icon:SetSize(14, 14)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture("Interface\\AddOns\\BagForever\\media\\close")
    RegisterMouseControl(window, close)
    close:SetScript("OnClick", onClick)
    return close
end

local function CreateMainFrame()
    combatOpenEffective = GetDB().combatOpen and true or false
    frame = CreateFrame("Frame", "BagForeverFrame", UIParent)
    frame:SetWidth(420)
    frame:SetHeight(400)
    ApplyWindowLayering(frame)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        StartWindowDrag(self, SavePosition)
    end)
    frame:SetScript("OnDragStop", function(self)
        StopWindowDrag(self, SavePosition)
    end)
    ApplyWindowSkin(frame)
    frame:SetScript("OnUpdate", OnUpdate)
    frame:SetScript("OnShow", Refresh)
    frame:SetScript("OnHide", function()
        if sortState and sortState.kind == "bags" then
            StopSort("Sort stopped.")
        end
        if bagsIntentionalHide then
            bagsIntentionalHide = false
            return
        end
        if bagsFrameHidden then return end
        -- Esc (default mode, via UISpecialFrames) or an external
        -- hide: treat as closed. Reset any visual-hide state so
        -- the next open is normal, and in combat-open mode let
        -- the loader restore the always-shown frame (alpha 0)
        -- out of combat, since Show() is protected under
        -- lockdown. In default mode it simply stays hidden.
        bagsOpen = false
        pendingShow[frame] = nil
        if searchBox then searchBox:ClearFocus() end
        if visuallyHidden[frame] then RestoreVisual(frame) end
        if CombatOpenEnabled() and not GetDB().useDefault then
            bagsNeedsReshow = true
        end
    end)
    -- Esc closes Bags in default mode only; see
    -- SetBagsEscEnabled. ApplyCombatOpenMode maintains the
    -- UISpecialFrames entry from here on.

    CreateTitleBar(frame, "Bags",
        "Interface\\Icons\\INV_Misc_Bag_08", true, true)
    CreateDragHandle(frame, SavePosition)
    CreateCloseButton(frame, function() HideWindow(frame) end)

    CreateScrollArea(frame, SavePosition)

    searchBox = CreateSearchBox(frame, function(text)
        searchText = text
        Refresh()
    end)
    CreateFilterButtons(frame, bagsFilter, Refresh)

    footerText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    footerText:SetPoint("BOTTOMLEFT", PADDING + 4, 14)
    footerText:SetJustifyH("LEFT")

    junkButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    junkButton:SetWidth(98)
    junkButton:SetHeight(20)
    junkButton:SetPoint("BOTTOMRIGHT", -PADDING, 10)
    junkButton:SetText("Sell junk")
    AddButtonIcon(junkButton,
        "Interface\\AddOns\\BagForever\\media\\sell")
    RegisterMouseControl(frame, junkButton)
    junkButton:SetScript("OnClick", function()
        if bagsOpen then SellJunk() end
    end)

    sortButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    sortButton:SetWidth(64)
    sortButton:SetHeight(20)
    sortButton:SetPoint("RIGHT", junkButton, "LEFT", -4, 0)
    sortButton:SetText("Sort")
    AddButtonIcon(sortButton,
        "Interface\\AddOns\\BagForever\\media\\sort")
    RegisterMouseControl(frame, sortButton)
    sortButton:SetScript("OnClick", function()
        if bagsOpen then StartSort("bags") end
    end)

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
    -- Start closed. Default mode: really hidden, no invisible blocker,
    -- nothing invisible on screen (first open lays out via
    -- OnShow). Combat-open mode: always-shown alpha 0 +
    -- hit rects shrunk, grid pre-laid-out for opening in combat.
    -- Default-bags mode: really hidden while BagForever is off.
    bagsOpen = false
    if GetDB().useDefault then
        bagsFrameHidden = true
        SetBagsEscEnabled(false)
        bagsIntentionalHide = true
        frame:Hide()
    else
        ApplyCombatOpenMode()
    end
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
    button:SetBackdropColor(0.09, 0.06, 0.04, 1)
    button:SetBackdropBorderColor(0.34, 0.27, 0.17, 1)
    button:SetPoint("TOPLEFT", bankFrame, "TOPLEFT",
        PADDING + (index - 1) * 34, -(HEADER_HEIGHT + 2))
    RegisterMouseControl(bankFrame, button)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(self)
        if self.invSlot and WindowIsOpen(bankFrame) then
            PickupInventoryItem(self.invSlot)
        end
    end)
    button:SetScript("OnDragStart", function(self)
        if self.invSlot and WindowIsOpen(bankFrame) then
            PickupInventoryItem(self.invSlot)
        end
    end)
    button:SetScript("OnReceiveDrag", function(self)
        if self.invSlot and WindowIsOpen(bankFrame) then
            PickupInventoryItem(self.invSlot)
        end
    end)
    button:SetScript("OnEnter", function(self)
        if not self.invSlot or not WindowIsOpen(bankFrame) then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GetInventoryItemLink("player", self.invSlot) then
            GameTooltip:SetInventoryItem("player", self.invSlot)
        else
            GameTooltip:SetText("Bank bag slot")
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    CreateEmptySlotArt(button)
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
    ApplyWindowLayering(bankFrame)
    bankFrame:SetMovable(true)
    bankFrame:EnableMouse(true)
    bankFrame:RegisterForDrag("LeftButton")
    bankFrame:SetScript("OnDragStart", function(self)
        StartWindowDrag(self, SaveBankPosition)
    end)
    bankFrame:SetScript("OnDragStop", function(self)
        StopWindowDrag(self, SaveBankPosition)
    end)
    ApplyWindowSkin(bankFrame)
    bankFrame:SetScript("OnUpdate", OnUpdate)
    bankFrame:SetScript("OnShow", RefreshBank)
    bankFrame:SetScript("OnHide", function()
        if visuallyHidden[bankFrame] then RestoreVisual(bankFrame) end
        pendingShow[bankFrame] = nil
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
    -- Bank really hides; a visual hide in combat shrinks
    -- slot hit rects when combat ends (see SetSlotHitRects).
    table.insert(UISpecialFrames, "BagForeverBankFrame")

    CreateTitleBar(bankFrame, "Bank",
        "Interface\\AddOns\\BagForever\\media\\bank", false)
    CreateDragHandle(bankFrame, SaveBankPosition)
    CreateCloseButton(bankFrame, function() HideWindow(bankFrame) end)

    CreateScrollArea(bankFrame, SaveBankPosition)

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
    RegisterMouseControl(bankFrame, buySlotButton)
    buySlotButton:SetScript("OnClick", function()
        if not WindowIsOpen(bankFrame) then return end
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
    bankSortButton:SetWidth(64)
    bankSortButton:SetHeight(20)
    bankSortButton:SetPoint("RIGHT", buySlotButton, "LEFT", -4, 0)
    bankSortButton:SetText("Sort")
    AddButtonIcon(bankSortButton,
        "Interface\\AddOns\\BagForever\\media\\sort")
    RegisterMouseControl(bankFrame, bankSortButton)
    bankSortButton:SetScript("OnClick", function()
        if WindowIsOpen(bankFrame) then StartSort("bank") end
    end)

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
            UpdateBankCache()
            if not GetDB().useDefault then
                if SuppressDefaultBank then SuppressDefaultBank() end
                if not bagsOpen then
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
            if bankOpen then UpdateBankCache() end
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
        -- Hiding the default container frames from tainted code
        -- during combat can trip the protected-action error;
        -- they are not open while BagForever is in use anyway.
        if InCombatLockdown() then
            DeferOrRun(origCloseAllBags)
        else
            origCloseAllBags()
        end
    end
end

local loader = CreateFrame("Frame")
-- Combat-open mode only: restore the always-shown Bags frame
-- after an external hide, once out of combat (Show() is
-- protected under lockdown). Default mode never reshows.
loader:SetScript("OnUpdate", function()
    if bagsNeedsReshow and frame and not bagsFrameHidden
        and CombatOpenEnabled() and not GetDB().useDefault
        and not InCombatLockdown() and not frame:IsShown() then
        bagsNeedsReshow = false
        frame:Show()
        SyncBagsWindow()
        Refresh()
    end
end)
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")
loader:RegisterEvent("PLAYER_REGEN_DISABLED")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:RegisterEvent("CHAT_MSG_ADDON")
loader:RegisterEvent("PARTY_MEMBERS_CHANGED")
loader:RegisterEvent("RAID_ROSTER_UPDATE")
loader:RegisterEvent("GUILD_ROSTER_UPDATE")
-- Right-click context windows (see rightClickContext above).
loader:RegisterEvent("MERCHANT_SHOW")
loader:RegisterEvent("MERCHANT_CLOSED")
loader:RegisterEvent("BANKFRAME_OPENED")
loader:RegisterEvent("BANKFRAME_CLOSED")
loader:RegisterEvent("MAIL_SHOW")
loader:RegisterEvent("MAIL_CLOSED")
loader:RegisterEvent("TRADE_SHOW")
loader:RegisterEvent("TRADE_CLOSED")
loader:RegisterEvent("AUCTION_HOUSE_SHOW")
loader:RegisterEvent("AUCTION_HOUSE_CLOSED")
loader:RegisterEvent("GUILDBANKFRAME_OPENED")
loader:RegisterEvent("GUILDBANKFRAME_CLOSED")
-- Ctrl press/release while hovering a slot toggles the inspect
-- cursor without needing mouse movement.
loader:RegisterEvent("MODIFIER_STATE_CHANGED")
loader:SetScript("OnEvent", function(_, event, ...)
    if event == "MODIFIER_STATE_CHANGED" then
        UpdateHoverCursor()
        if hoveredButton and SlotWindowIsOpen(hoveredButton) then
            ShowCompareTooltips(hoveredButton)
        else
            HideCompareTooltips()
        end
        return
    end
    if event == "CHAT_MSG_ADDON" then
        local prefix, message, _, sender = ...
        OnAddonMessage(prefix, message, sender)
        return
    end
    if event == "MERCHANT_SHOW" then
        SetRightClickContext("merchant", true)
        return
    end
    if event == "MERCHANT_CLOSED" then
        SetRightClickContext("merchant", false)
        return
    end
    if event == "BANKFRAME_OPENED" then
        SetRightClickContext("bank", true)
        return
    end
    if event == "BANKFRAME_CLOSED" then
        SetRightClickContext("bank", false)
        return
    end
    if event == "MAIL_SHOW" then
        SetRightClickContext("mail", true)
        return
    end
    if event == "MAIL_CLOSED" then
        SetRightClickContext("mail", false)
        return
    end
    if event == "TRADE_SHOW" then
        SetRightClickContext("trade", true)
        return
    end
    if event == "TRADE_CLOSED" then
        SetRightClickContext("trade", false)
        return
    end
    if event == "AUCTION_HOUSE_SHOW" then
        SetRightClickContext("auction", true)
        return
    end
    if event == "AUCTION_HOUSE_CLOSED" then
        SetRightClickContext("auction", false)
        return
    end
    if event == "GUILDBANKFRAME_OPENED" then
        SetRightClickContext("guildbank", true)
        return
    end
    if event == "GUILDBANKFRAME_CLOSED" then
        SetRightClickContext("guildbank", false)
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        SyncRightClickContexts()
        BroadcastVersion()
        return
    end
    if event == "PARTY_MEMBERS_CHANGED"
        or event == "RAID_ROSTER_UPDATE"
        or event == "GUILD_ROSTER_UPDATE" then
        BroadcastVersion()
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        -- Entering combat: no protected calls here. Just drop
        -- search focus (safe) and make sure a structural refresh
        -- runs when combat ends if a window is open.
        if searchBox then searchBox:ClearFocus() end
        if bankSearchBox then bankSearchBox:ClearFocus() end
        if frame and bagsOpen then pendingRefresh = true end
        if bankFrame and bankFrame:IsShown() then
            pendingBankRefresh = true
        end
        return
    end
    local addonName = ...
    if event == "PLAYER_REGEN_ENABLED" then
        local actions = deferredActions
        deferredActions = {}
        for _, action in ipairs(actions) do
            action()
        end
        -- Context windows cannot stay open through combat;
        -- settle type2 from the frames now that SetAttribute
        -- is allowed again.
        SyncRightClickContexts()
        -- Windows closed visually during combat get their real
        -- Hide now (bank OnHide then ends the bank session).
        for _, window in ipairs({ frame, bankFrame }) do
            if window and pendingHide[window] then
                RestoreVisual(window)
                if window == frame then
                    bagsIntentionalHide = true
                end
                window:Hide()
            end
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
    GetDB().grouped = nil  -- stale 1.2.0 grouping setting
    -- 1.4.1: combat-open (invisible-window) mode is the
    -- default. Migrate once so existing installs (which have
    -- combatOpen=false saved from the 1.4.0 clean default)
    -- switch too; after the flag is set, the user's own
    -- /bagforever combatopen toggle is respected.
    if not GetDB().combatOpenDefaultMigrated then
        GetDB().combatOpen = true
        GetDB().combatOpenDefaultMigrated = true
    end
    CreateMainFrame()
    CreateBankFrame()
    InstallHooks()
    SyncRightClickContexts()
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
            SyncBagsWindow()
        end)
        Print("Position reset.")
    elseif msg == "default" then
        local db = GetDB()
        db.useDefault = not db.useDefault
        if db.useDefault then
            Print("Default game bags enabled. /bagforever default to switch back.")
            SetBagsEscEnabled(false)
            HideWindow(frame)
            -- Really hide the frame in default-bags mode so
            -- nothing invisible blocks clicks; Hide() is
            -- protected in combat, so defer it there (alpha 0,
            -- until
            -- combat ends).
            DeferOrRun(function()
                if GetDB().useDefault then
                    bagsFrameHidden = true
                    bagsNeedsReshow = false
                    pendingShow[frame] = nil
                    if visuallyHidden[frame] then
                        RestoreVisual(frame)
                    end
                    bagsIntentionalHide = true
                    frame:Hide()
                end
            end)
            if bankOpen then
                bankClosingFromEvent = true
                HideWindow(bankFrame)
                bankClosingFromEvent = false
                if RestoreDefaultBank then RestoreDefaultBank() end
            end
        else
            Print("BagForever enabled on the B key and bag bar.")
            bagsFrameHidden = false
            -- Sync to the current mode: combat-open restores the
            -- always-shown closed state, default stays really
            -- hidden until opened. Deferred in combat.
            DeferOrRun(ApplyCombatOpenMode)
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
                SyncBagsWindow()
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
    elseif msg == "debug" then
        local contexts = {}
        for name, active in pairs(rightClickContext) do
            if active then contexts[#contexts + 1] = name end
        end
        local sample = buttons[1]
        Print("debug v" .. VERSION
            .. " combatOpen=" .. tostring(CombatOpenEnabled())
            .. " bagsOpen=" .. tostring(bagsOpen)
            .. " shown=" .. tostring(frame and frame:IsShown())
            .. " strata=" .. tostring(
                frame and frame:GetFrameStrata())
            .. " level=" .. tostring(
                frame and frame:GetFrameLevel())
            .. " alpha=" .. tostring(
                frame and frame:GetAlpha())
            .. " context=" .. (#contexts > 0
                and table.concat(contexts, ",") or "none")
            .. " merchantShown=" .. tostring(
                MerchantFrame and MerchantFrame:IsShown() or false)
            .. " mailShown=" .. tostring(
                MailFrame and MailFrame:IsShown() or false)
            .. " auctionShown=" .. tostring(
                AuctionFrame and AuctionFrame:IsShown() or false)
            .. " type2=" .. tostring(
                sample and sample:GetAttribute("type2"))
            .. " type=" .. tostring(
                sample and sample:GetAttribute("type"))
            .. " buttons=" .. #buttons
            .. " dragHandleMouse=" .. tostring(frame
                and frame.bfDragHandle
                and frame.bfDragHandle.IsMouseEnabled
                and frame.bfDragHandle:IsMouseEnabled())
            .. " ghostDrag=" .. tostring(
                dragGhostWindow ~= nil))
    elseif msg == "combatopen" then
        local db = GetDB()
        db.combatOpen = not db.combatOpen
        if db.combatOpen then
            Print("Combat-open ON: bags open instantly in combat. "
                .. "Esc does not close Bags in this mode. "
                .. "No invisible blocker: clicks pass through "
                .. "the closed bags.")
        else
            Print("Combat-open OFF: bags really hide when closed "
                .. "(no invisible click area, Esc closes Bags); "
                .. "opening in combat waits until combat ends.")
        end
        if InCombatLockdown() then
            Print("Applies when combat ends.")
        end
        DeferOrRun(ApplyCombatOpenMode)
    elseif msg == "version" then
        Print("version " .. VERSION .. " - " .. REPO_URL)
    elseif msg == "sort" then
        StartSort("bags")
    elseif msg == "sortbank" then
        StartSort("bank")
    elseif msg == "help" then
        Print("/bagforever - toggle | sort - sort bags | "
            .. "sortbank - sort bank | reset - position | "
            .. "default - default bags | combatopen - open in "
            .. "combat toggle | scale 1.2 - size | "
            .. "version - version and download link | debug - diagnostics")
    else
        Toggle()
    end
end
