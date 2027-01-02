-- BagForever 1.5.30: single-window bags for WoW 3.3.5a (Interface 30300)
-- All equipped bags (backpack + bags 1-4) in one "Bags" window and
-- the bank (bank container + bank bags) in a matching "Bank" window,
-- both with a search box and quality/type filters, WoW Forever
-- style. Items are shown in a flat grid in bag order. By
-- default combat-open mode is on: the Bags window is always
-- shown internally with alpha toggled so it opens instantly
-- in combat. There is no invisible click blocker: slot hit
-- rects shrink to nothing while closed so clicks reach
-- creatures and other frames behind it instead. Both
-- windows also sit in the BACKGROUND strata at frame level
-- 1 and are not toplevel (see ApplyWindowLayering), below
-- Healium and other unit frames, so healing frames stay
-- visible and clickable above the bags even while the
-- closed window is alpha 0 in combat.
-- The windows themselves are plain frames: the secure slot
-- buttons are separate UIParent overlays, not children of
-- (or anchored into) the window, the same decoupling
-- CharForever uses for its trinket slots and Healium-style
-- frames use to stay movable. The window therefore drags
-- directly during combat; the secure overlays are synced
-- over the plain slots only out of combat (see
-- SyncSecureOverlays), so after a move in combat the
-- secure right-click layer catches up when combat ends.
-- The clean mode (/bagforever combatopen) really
-- shows/hides instead, at the cost of opening in combat
-- waiting for combat to end.

local ADDON_NAME = "BagForever"
-- Hardcoded on purpose: the title, /bagforever version,
-- debug must show the version of
-- the code actually running. Reading it from the .toc
-- (GetAddOnMetadata) showed a stale version whenever
-- only the .lua was replaced and the old .toc stayed
-- (photo: Bags v1.4.21 while running much newer code).
-- Keep this, the .toc Version and the README in sync;
-- /bagforever debug reports the .toc version too, so a
-- stale .toc is visible instead of silently believed.
local VERSION = "1.5.30"
local REPO_URL = "https://github.com/grimgravy/BagForever"

local SLOT_SIZE = 37
local SLOT_GAP = 4
local PADDING = 12
local HEADER_HEIGHT = 108  -- Bank: filter rows + title + search
-- Bags: the quality/type category filters live inside
-- the Bag Settings menu instead of on
-- top of the window, so its header is just title +
-- search and the grid starts higher.
local BAGS_HEADER_HEIGHT = 68
local FOOTER_HEIGHT = 30   -- gold / free slots / junk button

local frame
local searchBox
local footerText
local buttons = {}
local searchText = ""
local bankFrame
local bankSearchBox
local bankFooterText
local buySlotButton
local junkButton
local sortButton
local bankSortButton
local configMenu
-- Assigned with BagConfig below; HideWindow (above it)
-- clears the blue selected-bag slot highlight on close:
-- bags 0-4 for the Bags window, the main bank container
-- (-1) and bank bags (5-11) for the Bank window, so
-- closing one window never clears the other's highlight.
local ClearBagHighlight
local ClearBankHighlight
local sortState
local sellQueue = {}
local sellTimer = 0
local bankButtons = {}
local bankBagButtons = {}
local bankSearchText = ""
-- Session-only search filters, one set per window. quality is nil
-- (all) or 0-4 (4 means Epic and above); category is nil (all) or
-- an ItemCategory value 1-5 (Misc also matches poor, category 6).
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

-- Each slot is two buttons. The plain button inside the
-- window draws the icon/count/border and handles hover and
-- insecure clicks. The secure button
-- (SecureActionButtonTemplate) is a separate overlay
-- parented to UIParent, deliberately NOT a child of the
-- window and NOT anchored to anything inside it, so
-- right-click item use goes through the secure path
-- instead of tainted addon code calling UseContainerItem,
-- which the game blocks for protected items
-- (blocked-action error), without making the window a
-- protected parent. Anchoring a secure frame into the
-- window would make showing/moving/scaling the window in
-- combat move a secure frame from insecure code, which
-- the client blocks ("Interface action failed because of
-- an AddOn"). Decoupled, the plain window opens, closes
-- and drags in combat like Healium's frames; the overlays
-- are positioned over the plain slots and given mouse /
-- hit rects only out of combat (SyncSecureOverlays), and
-- in combat they only fade with the window (SetAlpha is
-- allowed on secure frames). 1.5.29: the Bags overlays
-- live under a secure layer whose visibility a secure
-- toggle button flips from the bag keybinds (see
-- EnsureSecureLayer), with mouse/hit rects preset out of
-- combat, so opening the bags already in combat with the
-- bag key makes potions/flasks/elixirs/transform items
-- right-click usable at once. Remaining tradeoffs:
-- opening in combat by bag-bar click or slash command
-- (insecure paths) shows the plain window but the secure
-- layer catches up on the next bag-key press, and
-- closing or moving the
-- window in combat leaves the invisible overlays
-- mouse-enabled at the old slot positions until combat
-- ends (they sit in the BACKGROUND strata, below Healium,
-- so healing buttons still win the click there, but a
-- right click exactly on an old slot position could still
-- use that item), and right-click use at the window's new
-- position waits for the overlays to re-sync when combat
-- ends. overlaysStale marks a window moved/scaled in
-- combat so its overlays stay faded until that re-sync.
local overlaysStale = {}
-- 1.5.29 secure layer/toggle (defined below, before the
-- slot buttons): Bags overlays are children of the layer,
-- preset mouse-enabled out of combat; the layer is hidden
-- while the bags are closed, so there is still no
-- invisible click blocker, and a secure toggle button
-- bound to the bag keys shows/hides it even in combat.
local secureLayer
local secureToggle
local ApplySecureToggleBindings
local deferredActions = {}
local pendingRefresh = false
local pendingBankRefresh = false
-- Freeze audit (1.5.11): event bursts (loot, mail, bank
-- deposits, cooldowns, locks) used to run a full grid
-- layout + secure-overlay sync per event, even with the
-- windows closed. Now events only mark a window dirty and
-- schedule ONE display refresh for the next frame; a
-- closed window is not redrawn at all (the dirty flag
-- makes the next open redraw), and cooldown / lock /
-- money / search / filter changes take light paths that
-- touch only what changed. Scheduled refresh work only
-- redraws; the restored Sort / Sell junk actions run
-- through the same loader, enabled only while active.
local bagsDirty = true
local bankDirty = true
local scheduledRefresh = false
local scheduledBankRefresh = false
local scheduledBankCache = false
local scheduledCooldowns = false
local scheduledMoney = false
local scheduledLockDim = false
-- 1.5.28: last in-combat scheduled display refresh.
-- With nameplates up for friendly units and enemy
-- units/pets/guardians/totems (Alan's photo), combat
-- fires BAG_UPDATE / BAG_UPDATE_COOLDOWN in a steady
-- stream (loot, ammo, consumables, trinkets); with
-- the bags open each one used to redraw the whole
-- grid on the next frame. Scheduled display work in
-- combat now runs at most every 0.25s and coalesces
-- in between; opening the bags still refreshes at
-- once, and out of combat nothing is throttled.
local lastCombatDisplayRefresh = 0
-- Assigned with the loader at the bottom; enables its
-- OnUpdate only while a drag, a reshow, scheduled
-- display work, a sort or a sell queue is pending,
-- instead of running
-- a script every frame for the whole session.
local UpdateLoaderWatch
local function ScheduleDisplayWork()
    if UpdateLoaderWatch then UpdateLoaderWatch() end
end
local function ScheduleRefresh()
    bagsDirty = true
    scheduledRefresh = true
    ScheduleDisplayWork()
end
local function ScheduleBankRefresh()
    bankDirty = true
    scheduledBankRefresh = true
    ScheduleDisplayWork()
end
local function ScheduleBankCache()
    scheduledBankCache = true
    ScheduleDisplayWork()
end
-- Forward-declared: defined with the item caches below,
-- but hover/cursor code above already calls it at runtime.
local GetCachedItemInfo
-- Visual-hide state for closing a window during combat in
-- clean (combat-open off) mode: alpha 0 at once, real Hide
-- when combat ends, so reopening during the same combat is
-- instant. There is no invisible click blocker; plain slot
-- hit rects shrink immediately and the secure overlays fade
-- (their mouse state settles at combat end, below Healium
-- meanwhile; see SyncSecureOverlays).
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
-- closed) so it opens instantly during combat with its
-- grid already laid out.
-- bagsFrameHidden is true only in default-bags mode; an
-- external hide in combat-open mode sets bagsNeedsReshow so
-- the loader can restore the always-shown state out of combat.
local bagsOpen = false
local bagsFrameHidden = false
local bagsNeedsReshow = false
local function SetBagsNeedsReshow(value)
    bagsNeedsReshow = value
    ScheduleDisplayWork()
end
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
local lastCursorKey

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
-- been applied out of combat, and the overlays' BACKGROUND
-- strata keeps Healium clickable above them meanwhile.)
local function WindowIsOpen(window)
    if not window then return true end
    if frame and window == frame then
        -- bagsOpen is the desired state; a queued open in combat
        -- (default mode), a visual hide, or an alpha-0 frame
        -- whose desired state desynced from what is on screen
        -- is not really open yet.
        return bagsOpen and frame:IsShown()
            and not visuallyHidden[frame]
            and frame:GetAlpha() > 0
    end
    if bankFrame and window == bankFrame then
        return bankFrame:IsShown()
            and not visuallyHidden[bankFrame]
            and bankFrame:GetAlpha() > 0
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
        lastCursorKey = nil
        return
    end
    if InRepairMode and InRepairMode() then
        -- The repair hammer is the game's cursor; never
        -- replace it with the sell/inspect cursor.
        cursorSetByUs = false
        lastCursorKey = nil
        return
    end
    local button = hoveredButton
    if button and not SlotWindowIsOpen(button) then
        hoveredButton = nil
        button = nil
    end
    local desired
    if button and button.bag and button.link then
        if IsControlKeyDown() and not IsShiftKeyDown()
            and not IsAltKeyDown() then
            if not IsDressableItem
                or IsDressableItem(button.link) then
                desired = "inspect"
            end
        end
        if not desired and rightClickContext.merchant then
            local _, _, locked =
                GetContainerItemInfo(button.bag, button.slot)
            local _, _, _, _, _, sellPrice =
                GetCachedItemInfo(button.link)
            if not locked and sellPrice and sellPrice > 0 then
                desired = "sell"
            end
        end
    end
    -- Refresh/modifier/context paths call this constantly;
    -- only touch the cursor when the answer actually changed.
    local key = desired and (desired .. ":"
        .. tostring(button.bag) .. ":" .. tostring(button.slot))
    if key == lastCursorKey then return end
    lastCursorKey = key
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
        -- DPS (and any fractional stat) comes back as a long float
        -- like -67.053558349609; show one decimal, integers as-is.
        local value = line.diff
        if value % 1 ~= 0 then
            value = string.format("%.1f", value)
        end
        if line.diff > 0 then
            tip:AddLine(sign .. value .. " " .. line.name, 0.2, 1, 0.2)
        else
            tip:AddLine(sign .. value .. " " .. line.name, 1, 0.25, 0.25)
        end
    end
end

local compareShownKey
local function HideCompareTooltips()
    compareShownKey = nil
    if ShoppingTooltip1 then ShoppingTooltip1:Hide() end
    if ShoppingTooltip2 then ShoppingTooltip2:Hide() end
end
local function ShowCompareTooltips(button)
    -- Shift only: Alt (or Ctrl) never compares, like the
    -- default bags.
    if not IsShiftKeyDown() or IsAltKeyDown()
        or IsControlKeyDown()
        or not button or not button.link then
        HideCompareTooltips()
        return
    end
    if not ShoppingTooltip1 then return end
    -- MODIFIER_STATE_CHANGED fires for every modifier, not
    -- just Shift; rebuilding the compare tooltips (with
    -- GetItemStats diffs) for the same hovered item is
    -- wasted work. A full Refresh clears this key, so an
    -- equip swap still re-compares.
    local key = tostring(button) .. button.link
    if key == compareShownKey and ShoppingTooltip1:IsShown() then
        return
    end
    HideCompareTooltips()
    compareShownKey = key
    local _, _, _, _, equipLoc = GetCachedItemInfo(button.link)
    local slots = equipLoc and EQUIP_SLOTS[equipLoc]
    if not slots then return end
    local shown = 0
    for _, invSlot in ipairs(slots) do
        local equippedLink = GetInventoryItemLink("player", invSlot)
        if equippedLink then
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
                AddStatDiffLines(tip, button.link, equippedLink)
                tip:Show()
            end
        end
    end
end

local function ButtonOnLeave(self)
    HideCompareTooltips()
    GameTooltip:Hide()
    if hoveredButton == (self.plainButton or self) then
        hoveredButton = nil
    end
    UpdateHoverCursor()
end

-- Deferred (combat-end) actions, coalesced by key: a
-- context flip, mode toggle or bank suppress requested
-- ten times during one combat runs once at combat end,
-- with the latest closure, instead of queueing ten
-- copies that each loop every secure overlay.
local function DeferOrRun(action, key)
    if InCombatLockdown() then
        if key then
            for _, entry in ipairs(deferredActions) do
                if entry.key == key then
                    entry.action = action
                    return
                end
            end
        end
        deferredActions[#deferredActions + 1] =
            { action = action, key = key }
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

-- Set type2 on every existing secure slot overlay (bags +
-- bank) to match
-- the current context: nil while a context window is open (so
-- the secure handler does not equip/use), "item" otherwise.
-- Plain right-click is the only equip/use path, like the
-- default bags: the secure type2="item" action equips the
-- exact slot (weapons swap in combat; the game refuses
-- armor there). Alt has no stock bag function, so no
-- alt-type1 action exists (the modified-click noops set at
-- button creation keep Alt/combo clicks inert instead of
-- falling back to type2).
-- SetAttribute on secure buttons is protected in combat, so this
-- is deferred under lockdown; the deferred run recomputes from
-- the then-current context, so queued toggles cannot leave a
-- stale mode behind.
local function ApplyRightClickMode()
    DeferOrRun(function()
        local mode = RightClickType2()
        for _, store in ipairs({ buttons, bankButtons }) do
            for _, button in ipairs(store) do
                local overlay = button.secureOverlay
                -- Only overlays whose type2 actually changes
                -- get a SetAttribute; hover/pre-click syncs
                -- used to rewrite all ~200 every time.
                if overlay and overlay.bfAttrType2 ~= mode then
                    overlay.bfAttrType2 = mode
                    overlay:SetAttribute("type2", mode)
                end
            end
        end
    end, "rightClickMode")
end

local function SetRightClickContext(name, active)
    active = active or nil
    if rightClickContext[name] == active then return end
    rightClickContext[name] = active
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
    -- This runs on every slot hover and right-click, so it
    -- must be a cheap no-op when nothing actually changed:
    -- only a real context flip rewrites overlay type2s.
    local changed = false
    local function setContext(name, value)
        value = value or nil
        if rightClickContext[name] ~= value then
            rightClickContext[name] = value
            changed = true
        end
    end
    setContext("merchant",
        MerchantFrame and MerchantFrame:IsShown())
    setContext("bank",
        bankOpen or (BankFrame and BankFrame:IsShown()))
    -- Mail is only a context on the Send Mail tab: that is
    -- the only state where UseContainerItem attaches instead
    -- of using/equipping (and the only mail exception to its
    -- protected status). On the Inbox tab right-click must
    -- stay the secure use, like the default bags, instead of
    -- running insecure UseContainerItem and hitting the
    -- blocked-action error on a usable item. Switching tabs
    -- fires no event, but this re-derivation runs on hover
    -- and before a click, so it settles before either.
    setContext("mail",
        MailFrame and MailFrame:IsShown()
            and SendMailFrame and SendMailFrame:IsShown())
    setContext("trade", TradeFrame and TradeFrame:IsShown())
    setContext("auction",
        AuctionFrame and AuctionFrame:IsShown())
    setContext("guildbank",
        GuildBankFrame and GuildBankFrame:IsShown())
    if changed then
        ApplyRightClickMode()
        UpdateHoverCursor()
    end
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
    -- State guard + cached region list: SyncBagsWindow
    -- calls this on every open/close/refresh-while-closed,
    -- and the recursive walk allocated a table per frame
    -- in the window every time. The list is invalidated
    -- when a new slot button is created (CreateSlotButton);
    -- a count/quest FontString created while hidden is
    -- plain text under an alpha-0 frame, and the coin
    -- escapes this exists for live in the footer / buy
    -- button, which exist before the first hide.
    if window.bfTextHiddenState == hidden then return end
    window.bfTextHiddenState = hidden
    if not window.bfTextRegions then
        local regions = {}
        local function walk(frame)
            for _, region in ipairs({ frame:GetRegions() }) do
                if region:GetObjectType() == "FontString" then
                    regions[#regions + 1] = region
                end
            end
            for _, child in ipairs({ frame:GetChildren() }) do
                walk(child)
            end
        end
        walk(window)
        window.bfTextRegions = regions
    end
    for _, region in ipairs(window.bfTextRegions) do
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

-- Match a window's mouse state to its open state, so a closed
-- (alpha-0) window does not eat clicks meant for players/the
-- world behind it. The window, scroll frame, header/footer
-- controls and plain slot buttons are all plain frames, so
-- their mouse toggles immediately, even in combat. Only the
-- secure overlays' mouse/hit-rect/position sync waits for
-- combat to end (see SyncSecureOverlays). Grid scrolling
-- stays blocked in combat so the plain slots cannot slide
-- away from their overlays mid-fight; dragging the window
-- itself works in combat (see StartWindowDrag).
local function RegisterMouseControl(window, control)
    if not window or not control then return end
    window.bfMouseControls = window.bfMouseControls or {}
    window.bfMouseControls[#window.bfMouseControls + 1] = control
    -- A control registered after the window's mouse state
    -- was applied starts in that state, not mouse-enabled
    -- over a closed window.
    if window.bfMouseOpen ~= nil then
        control:EnableMouse(window.bfMouseOpen)
    end
end

-- Sync a window's secure slot overlays over its plain slots.
-- The overlays are UIParent children with no anchor into the
-- window, so their position/size over the plain slots, and
-- their mouse/hit-rect state, can only be (re)applied out
-- of combat; in combat this only fades them with the window
-- (SetAlpha is allowed on secure frames) and toggles the
-- plain slots' mouse, which is combat-safe. Slots scrolled
-- partly out of the grid viewport get their hit rects
-- clipped to the visible part (the overlays are not clipped
-- by the scroll frame, so without this a scrolled-out slot
-- would stay clickable over the header/footer); fully
-- scrolled-out slots are inactive. Closed windows shrink
-- every slot hit rect to nothing, so clicks reach creatures
-- and Healium behind the closed alpha-0 bags; there is no
-- invisible click blocker. A window moved/scaled in combat
-- is marked overlaysStale: its overlays stay faded at the
-- old positions (BACKGROUND strata, below Healium) until
-- this runs out of combat and re-seats them.
local function SyncSecureOverlays(window)
    if not window then
        if frame then SyncSecureOverlays(frame) end
        if bankFrame then SyncSecureOverlays(bankFrame) end
        return
    end
    local open = WindowIsOpen(window)
    -- Bags secure layer follows the open state out of
    -- combat (in combat only the secure toggle flips it,
    -- so an insecure open/close there leaves it for the
    -- next bag-key press / combat end to settle).
    if window == frame and secureLayer
        and not InCombatLockdown() then
        local layerShown = open and not GetDB().useDefault
        if layerShown and not secureLayer:IsShown() then
            secureLayer:Show()
        elseif not layerShown and secureLayer:IsShown() then
            secureLayer:Hide()
        end
    end
    local store = (window == bankFrame) and bankButtons or buttons
    local scroll = window.scroll
    local lockdown = InCombatLockdown()
    if not lockdown then
        overlaysStale[window] = nil
    end
    -- Window-level signature: this is called from OnShow,
    -- Toggle, Refresh, scroll, drag-stop, combat end and
    -- more, often several times for one user action. If
    -- open/stale/lockdown/layout/position/scale/scroll
    -- are all unchanged, every overlay is already seated
    -- and the whole loop is skipped. The lockdown flag is
    -- in the signature, so the combat-end call always
    -- re-runs and settles mouse/hit rects deferred in
    -- combat, even at the same position.
    local sig = table.concat({
        open and 1 or 0,
        lockdown and 1 or 0,
        overlaysStale[window] and 1 or 0,
        window:IsShown() and 1 or 0,
        #store,
        window.bfLayoutSig or "",
        math.floor((window:GetLeft() or 0) * 100 + 0.5),
        math.floor((window:GetTop() or 0) * 100 + 0.5),
        math.floor(window:GetEffectiveScale() * 1000 + 0.5),
        math.floor(UIParent:GetEffectiveScale() * 1000 + 0.5),
        math.floor((scroll and scroll:GetVerticalScroll()
            or 0) * 100 + 0.5),
    }, ":")
    if window.bfSyncSig == sig then return end
    window.bfSyncSig = sig
    local scrollTop = scroll and scroll:GetTop()
    local scrollBottom = scroll and scroll:GetBottom()
    local ratio = window:GetEffectiveScale()
        / UIParent:GetEffectiveScale()
    for _, plain in ipairs(store) do
        local topOver, bottomOver = 0, 0
        local plainTop = plain:GetTop()
        local inView = plain:IsShown()
        if inView and scrollTop and plainTop then
            topOver = math.max(0, plainTop - scrollTop)
            bottomOver = math.max(0,
                scrollBottom - plain:GetBottom())
            if topOver >= SLOT_SIZE or bottomOver >= SLOT_SIZE then
                inView = false
            end
        end
        local active = open and inView
        -- Plain slot: mouse/hit rect toggle immediately,
        -- in or out of combat, so a closed window frees the
        -- grid at once and an opened one shows tooltips and
        -- takes left clicks even before the secure overlays
        -- re-sync at combat end. Per-slot caches keep a
        -- scroll tick from rewriting every slot: only the
        -- clipped edge rows change hit rects.
        if plain.bfSyncActive ~= active
            or plain.bfSyncTopOver ~= topOver
            or plain.bfSyncBottomOver ~= bottomOver then
            plain.bfSyncActive = active
            plain.bfSyncTopOver = topOver
            plain.bfSyncBottomOver = bottomOver
            plain:EnableMouse(active)
            if active then
                plain:SetHitRectInsets(0, 0, topOver, bottomOver)
            else
                plain:SetHitRectInsets(1000, 1000, 1000, 1000)
            end
        end
        local overlay = plain.secureOverlay
        if overlay then
            local alpha = active and not overlaysStale[window]
                and 1 or 0
            if overlay.bfSyncAlpha ~= alpha then
                overlay.bfSyncAlpha = alpha
                overlay:SetAlpha(alpha)
            end
            if not lockdown then
                if plain:IsShown() and plain:GetLeft()
                    and plainTop then
                    -- Clip the overlay itself to the visible
                    -- part of a partly scrolled-out slot, so
                    -- its highlight cannot spill over the
                    -- header/footer (it is not scroll-clipped).
                    local visibleHeight = math.max(1,
                        plain:GetHeight() - topOver - bottomOver)
                    local width = plain:GetWidth() * ratio
                    local height = visibleHeight * ratio
                    local left = plain:GetLeft() * ratio
                    local top = (plainTop - topOver) * ratio
                    if overlay.bfSyncWidth ~= width
                        or overlay.bfSyncHeight ~= height then
                        overlay.bfSyncWidth = width
                        overlay.bfSyncHeight = height
                        overlay:SetWidth(width)
                        overlay:SetHeight(height)
                    end
                    if overlay.bfSyncLeft ~= left
                        or overlay.bfSyncTop ~= top then
                        overlay.bfSyncLeft = left
                        overlay.bfSyncTop = top
                        overlay:ClearAllPoints()
                        overlay:SetPoint("TOPLEFT", UIParent,
                            "BOTTOMLEFT", left, top)
                    end
                end
                -- Bags overlays stay mouse-preset while in
                -- view even when closed: the secure layer
                -- hides them then, and showing the layer in
                -- combat (bag key) makes right-click use
                -- work at once. Bank overlays keep the old
                -- open-only mouse (banking is out of combat).
                local overlayActive = active
                if window == frame then
                    overlayActive = inView
                end
                if overlay.bfSyncMouseActive ~= overlayActive then
                    overlay.bfSyncMouseActive = overlayActive
                    overlay:EnableMouse(overlayActive)
                    if overlayActive then
                        overlay:SetHitRectInsets(0, 0, 0, 0)
                    else
                        overlay:SetHitRectInsets(
                            1000, 1000, 1000, 1000)
                    end
                end
            end
        end
    end
end

local function SetWindowMouseState(window)
    local open = WindowIsOpen(window)
    if window.bfMouseOpen ~= open then
        window.bfMouseOpen = open
        if window.bfMouseControls then
            for _, control in ipairs(window.bfMouseControls) do
                control:EnableMouse(open)
            end
        end
        window:EnableMouse(open)
        if window.scroll then
            window.scroll:EnableMouse(open)
            window.scroll:EnableMouseWheel(open)
        end
    end
    SyncSecureOverlays(window)
end

-- Restore a visually hidden window to normal alpha. Safe in
-- combat: SetAlpha is not protected.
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
-- clicks pass through (see SyncSecureOverlays).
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
    if not bagsOpen and searchBox and searchBox:HasFocus() then
        -- A search box holding focus behind a closed window
        -- would eat the B key as typed text instead of
        -- toggling the bags.
        searchBox:ClearFocus()
    end
    if GetDB().useDefault then
        SyncSecureOverlays(frame)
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
    -- Plain slots/window lose mouse immediately; the secure
    -- overlays fade but keep their mouse state until combat
    -- ends, so for the brief visual hide a right click
    -- exactly on an invisible secure slot could use the item
    -- until then (below Healium, which still wins clicks).
    SetWindowMouseState(window)
    if window == frame and searchBox then
        searchBox:ClearFocus()
    elseif window == bankFrame and bankSearchBox then
        bankSearchBox:ClearFocus()
    end
    local tooltipOwner = GameTooltip:GetOwner()
    if tooltipOwner and tooltipOwner.bfWindow == window then
        GameTooltip:Hide()
    end
end

local function ShowWindow(window)
    if window == frame then
        if not bagsOpen and configMenu then
            -- Opening the bags (B key, bag bar, merchant,
            -- bank) never opens the Bag Settings menu:
            -- only clicking the title bag image (or
            -- /bagforever config, which shows the menu
            -- after this returns) does.
            configMenu:Hide()
            if ClearBagHighlight then ClearBagHighlight() end
        end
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
                -- or an external hide): show the plain window
                -- right away, in or out of combat -- the secure
                -- overlays are UIParent children, so this is not
                -- a protected action, and waiting for combat end
                -- left B looking dead (bagsOpen already true, so
                -- the next press closed instead of opening). The
                -- loader reshow stays as a fallback if the frame
                -- somehow still is not shown afterwards.
                frame:Show()
                SetBagsNeedsReshow(not frame:IsShown())
            end
            if visuallyHidden[frame] then RestoreVisual(frame) end
            SyncBagsWindow()
            return
        end
        -- Default mode: real Show/Hide.
        SetBagsNeedsReshow(false)
        if visuallyHidden[frame] then
            -- Closed visually during this combat and reopened:
            -- still technically shown, so it comes straight back.
            RestoreVisual(frame)
            SyncBagsWindow()
            return
        end
        if frame:IsShown() then
            SyncBagsWindow()
            return
        end
        if InCombatLockdown() then
            -- Clean mode keeps its tradeoff: opening during
            -- combat waits for combat end (when layout and
            -- secure overlays can fully sync), cancellable by
            -- toggling closed again (HideWindow clears this).
            if not pendingShow[frame] then
                pendingShow[frame] = true
                DeferOrRun(function()
                    if pendingShow[frame] and bagsOpen
                        and not CombatOpenEnabled()
                        and not GetDB().useDefault then
                        pendingShow[frame] = nil
                        frame:Show()  -- OnShow refreshes
                        SyncBagsWindow()
                    end
                end, "showBags")
            end
        else
            pendingShow[frame] = nil
            frame:Show()  -- OnShow refreshes
            SyncBagsWindow()
        end
        return
    end
    -- Reopening cancels a real Hide queued for combat end
    -- (e.g. bank Esc-closed in combat, then reopened).
    pendingHide[window] = nil
    if visuallyHidden[window] then
        -- Still technically shown, just invisible: bring it
        -- straight back, even in combat.
        RestoreVisual(window)
        return
    end
    if window:IsShown() then return end
    if InCombatLockdown() then
        -- Queue the show for combat end, cancellable via
        -- HideWindow (banking does not work in combat anyway).
        if not pendingShow[window] then
            pendingShow[window] = true
            DeferOrRun(function()
                if pendingShow[window] then
                    pendingShow[window] = nil
                    window:Show()
                    SetWindowMouseState(window)
                end
            end, "showWindow")
        end
    else
        window:Show()
        SetWindowMouseState(window)
    end
end

local function HideWindow(window)
    -- No tooltip/compare may outlive its window (closing via
    -- B/Esc while hovering a slot fires no OnLeave in
    -- combat-open mode, where the frame only fades).
    if hoveredButton and hoveredButton.bfWindow == window then
        hoveredButton = nil
        GameTooltip:Hide()
        HideCompareTooltips()
        UpdateHoverCursor()
    end
    if window == frame then
        bagsOpen = false
        if configMenu then configMenu:Hide() end
        if ClearBagHighlight then ClearBagHighlight() end
        if searchBox then searchBox:ClearFocus() end
        local tooltipOwner = GameTooltip:GetOwner()
        if tooltipOwner and tooltipOwner.bfWindow == frame then
            GameTooltip:Hide()
        end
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
            -- Visual alpha hide until combat ends, when the
            -- loader really hides it; reopening meanwhile is
            -- instant.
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
    if window == bankFrame and ClearBankHighlight then
        ClearBankHighlight()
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
    SetBagsNeedsReshow(false)
    if GetDB().useDefault then
        -- Default-bags mode owns the frame state (really
        -- hidden); just keep Esc off and overlays inert.
        SyncSecureOverlays(frame)
        if ApplySecureToggleBindings then
            ApplySecureToggleBindings()
        end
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
    if ApplySecureToggleBindings then
        ApplySecureToggleBindings()
    end
end

local QUALITY_COLORS = ITEM_QUALITY_COLORS

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99BagForever:|r " .. msg)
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

-- Quantity counts are built once per change and then
-- read in O(1) per hover. Hovering used to rescan every
-- bag (and, with the bank open, every bank slot) for
-- every slot the mouse crossed, and again on every
-- refresh that re-entered the hovered slot. The maps are
-- invalidated by the BAG_UPDATE handlers for the bags
-- they cover; a hover before the scheduled rebuild
-- rebuilds once, here, instead of scanning per hover.
local bagsCountCache
local bankLiveCountCache

local function BuildItemCounts(firstBag, lastBag, skipBags)
    local counts = {}
    for bag = firstBag, lastBag do
        if not (skipBags and bag >= 0 and bag <= 4) then
            for slot = 1, GetContainerNumSlots(bag) or 0 do
                local itemID = ItemIDFromLink(
                    GetContainerItemLink(bag, slot))
                if itemID then
                    local _, count = GetContainerItemInfo(bag, slot)
                    counts[itemID] =
                        (counts[itemID] or 0) + (count or 1)
                end
            end
        end
    end
    return counts
end

local function BankCacheKey()
    return (GetRealmName() or "?") .. "-" .. (UnitName("player") or "?")
end

local function UpdateBankCache()
    if not bankOpen then return end
    scheduledBankCache = false
    -- One scan feeds both the live tooltip map and the
    -- saved per-character map (string keys, as before).
    bankLiveCountCache = BuildItemCounts(-1, 11, true)
    local counts = {}
    for itemID, count in pairs(bankLiveCountCache) do
        counts[tostring(itemID)] = count
    end
    local db = GetDB()
    if not db.bankCounts then db.bankCounts = {} end
    db.bankCounts[BankCacheKey()] = counts
end

local function AddQuantityTooltipLines(bag, slot)
    local itemID = ItemIDFromLink(GetContainerItemLink(bag, slot))
    if not itemID then return end
    if not bagsCountCache then
        bagsCountCache = BuildItemCounts(0, 4)
    end
    local bagsCount = bagsCountCache[itemID] or 0
    local bankCount, bankKnown
    if bankOpen then
        if not bankLiveCountCache then UpdateBankCache() end
        bankCount = bankLiveCountCache
            and bankLiveCountCache[itemID] or 0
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
    local name = GetCachedItemInfo(link)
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

local function ItemCategory(quality, itemType, itemSubType, equipLoc, isQuest)
    if quality == 0 then return 6 end              -- poor quality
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


-- Bag Settings state: the blue selected-bag slot
-- highlight (the bag hovered on the bag bar, a bank bag
-- hovered in the Bank window's bag row, or the main bank
-- container via the Bank title icon), free-slot
-- counts for the bag-image / bag-bar tooltips, and
-- the separate/combined display mode saved per character.
-- The old Organization bag list and Assign to bag /
-- Ignore this bag checkboxes were removed in 1.5.24 at
-- the player's request (they would not mark in game);
-- their saved per-bag settings are dropped below so
-- nothing hidden steers Sort or Sell junk any more.
local BagConfig = {
    -- Bag whose slots are lit blue, like the reference
    -- photo: the bag hovered on the bag bar (0-4), the
    -- bank bag hovered in the bank bag row (5-11), or
    -- the main bank container (-1) from the Bank title
    -- icon. nil = no slot highlighted.
    highlightBag = nil,
    menuPanels = {},
}

-- Blue selected-slot highlight, like the reference
-- photo: every slot of the hovered bag gets a blue tint
-- and a bright blue square border (empty slots too),
-- the rest stay normal. Plain textures on the plain
-- slot only -- no secure frame, no mouse, no protected
-- call -- so it is safe in combat and never eats a
-- click. Cached per button; only slots whose state
-- flips are rewritten.
function BagConfig.ApplySlotHighlight(button)
    local selected = BagConfig.highlightBag ~= nil
        and button.bag == BagConfig.highlightBag
    if button.bfSelectedShown == selected then return end
    button.bfSelectedShown = selected
    if button.selectedTint then
        if selected then button.selectedTint:Show()
        else button.selectedTint:Hide() end
    end
    if button.selectedBorder then
        if selected then button.selectedBorder:Show()
        else button.selectedBorder:Hide() end
    end
end

function BagConfig.RefreshSlotHighlights()
    -- Both windows: bags 0-4 live in the Bags grid, the
    -- main bank container (-1) and bank bags (5-11) in
    -- the Bank grid, and the same blue tint/border
    -- textures sit on every plain slot button. Pooled
    -- buttons past the current slot count are hidden, so
    -- a stale bag id on one of them lights nothing.
    for _, store in ipairs({ buttons, bankButtons }) do
        for _, button in ipairs(store) do
            if button.bag then
                BagConfig.ApplySlotHighlight(button)
            end
        end
    end
end

function BagConfig.SetHighlightBag(bag)
    if BagConfig.highlightBag == bag then return end
    BagConfig.highlightBag = bag
    BagConfig.RefreshSlotHighlights()
end

-- Clear only if this exact bag is the highlighted one,
-- so a late OnLeave from the previous bag cannot wipe
-- the highlight the bag now under the mouse just set.
function BagConfig.ClearHighlightBag(bag)
    if BagConfig.highlightBag == bag then
        BagConfig.SetHighlightBag(nil)
    end
end

function BagConfig.ClearHighlightRange(first, last)
    local bag = BagConfig.highlightBag
    if bag and bag >= first and bag <= last then
        BagConfig.SetHighlightBag(nil)
    end
end

ClearBagHighlight = function()
    BagConfig.ClearHighlightRange(0, 4)
end

ClearBankHighlight = function()
    local bag = BagConfig.highlightBag
    if bag == -1 or (bag and bag >= 5 and bag <= 11) then
        BagConfig.SetHighlightBag(nil)
    end
end

function BagConfig.FreeSlots(bag)
    local total = GetContainerNumSlots(bag) or 0
    local free = GetContainerNumFreeSlots(bag) or 0
    return free, total
end

function BagConfig.TotalFreeSlots()
    local free, total = 0, 0
    for bag = 0, 4 do
        local bagFree, bagTotal = BagConfig.FreeSlots(bag)
        free = free + bagFree
        total = total + bagTotal
    end
    return free, total
end

function BagConfig.GetCharacterSettings(create)
    local db = GetDB()
    if not db.bagSettings then
        if not create then return nil end
        db.bagSettings = {}
    end
    local charKey = BankCacheKey()
    local charSettings = db.bagSettings[charKey]
    if not charSettings and create then
        charSettings = {}
        db.bagSettings[charKey] = charSettings
    end
    if charSettings then
        -- Drop the removed Organization Assign/Ignore
        -- per-bag settings (keys "0"-"4"); only the
        -- separate/combined choice is kept.
        for bag = 0, 4 do
            charSettings[tostring(bag)] = nil
        end
    end
    return charSettings
end

-- "Convert to separate bags" display mode, saved per
-- character: the Bags window shows one titled panel
-- per equipped bag (Backpack, Bag 1-4) instead of one
-- flat combined grid. Search, filters, Sort and Sell
-- junk keep working across every bag either way.
function BagConfig.IsSeparateBags()
    local charSettings = BagConfig.GetCharacterSettings(false)
    return charSettings and charSettings.separateBags or false
end

function BagConfig.SetSeparateBags(value)
    local charSettings = BagConfig.GetCharacterSettings(true)
    if charSettings then
        charSettings.separateBags = value and true or nil
    end
end

-- GetItemInfo, cached by item id. Search, filters, hover
-- cursor and compare used to call it (plus a fresh
-- GetContainerItemLink and a name:lower()) for every
-- slot on every refresh and every hover. Only successful
-- lookups are cached, so an item the client has not
-- loaded yet is retried next time instead of being
-- remembered as unknown. Returns, in order: name,
-- quality, itemType, itemSubType, equipLoc, sellPrice,
-- nameLower, baseCategory (category without the quest
-- flag, which is per-slot; see MatchesSearchAndFilters),
-- stackCount (used by Sort).
local itemInfoCache = {}
local itemInfoCacheCount = 0
GetCachedItemInfo = function(link)
    if not link then return nil end
    local itemID = ItemIDFromLink(link)
    local cached = itemID and itemInfoCache[itemID]
    if cached then
        return cached.name, cached.quality, cached.itemType,
            cached.itemSubType, cached.equipLoc,
            cached.sellPrice, cached.nameLower, cached.category,
            cached.stackCount
    end
    local name, _, quality, _, _, itemType, itemSubType,
        stackCount, equipLoc, _, sellPrice = GetItemInfo(link)
    if not name then return nil end
    cached = {
        name = name,
        quality = quality,
        itemType = itemType,
        itemSubType = itemSubType,
        equipLoc = equipLoc,
        sellPrice = sellPrice,
        nameLower = name:lower(),
        category = ItemCategory(quality or 1, itemType,
            itemSubType, equipLoc, false),
        stackCount = stackCount or 1,
    }
    if itemID then
        if itemInfoCacheCount >= 3000 then
            itemInfoCache = {}
            itemInfoCacheCount = 0
        end
        itemInfoCache[itemID] = cached
        itemInfoCacheCount = itemInfoCacheCount + 1
    end
    return cached.name, cached.quality, cached.itemType,
        cached.itemSubType, cached.equipLoc,
        cached.sellPrice, cached.nameLower, cached.category,
        cached.stackCount
end

-- Search text AND quality/type filters, in one pass over
-- the already-fetched link (UpdateButton used to fetch
-- the link and GetItemInfo twice more per slot here).
-- Quality comes from GetItemInfo via the item link
-- (container quality is unreliable on some clients).
local function MatchesSearchAndFilters(link, text, filter, isQuest)
    local searching = text and text ~= ""
    local filtering = filter
        and (filter.quality ~= nil or filter.category ~= nil)
    if not searching and not filtering then return true end
    if not link then return false end
    local name, quality, _, _, _, _, nameLower, category =
        GetCachedItemInfo(link)
    if searching then
        if not nameLower then
            -- Item not loaded yet: search the link's own
            -- bracketed name, like ItemName does.
            local linkName = link:match("%[(.-)%]")
            nameLower = linkName and linkName:lower()
        end
        if not nameLower
            or not nameLower:find(text, 1, true) then
            return false
        end
    end
    if filtering then
        if filter.quality ~= nil then
            if quality == nil then return false end
            if filter.quality >= 4 then
                if quality < 4 then return false end
            elseif quality ~= filter.quality then
                return false
            end
        end
        if filter.category ~= nil then
            if not name then
                -- Item not loaded yet: same fallback the
                -- uncached code had (no type info, so Quest
                -- if flagged, otherwise Misc).
                category = isQuest and 4 or 5
            end
            -- The cached base category was computed without
            -- the per-slot quest flag; ItemCategory checks
            -- quest only after equip/consumable/trade, so
            -- a quest item in Misc (5) becomes Quest (4)
            -- and every other category is already final.
            if category == 5 and isQuest then category = 4 end
            if filter.category == 5 then
                -- Misc also covers poor quality (category 6)
                if category ~= 5 and category ~= 6 then
                    return false
                end
            elseif category ~= filter.category then
                return false
            end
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

local function SetEmptySlotArt(button, isEmpty, emblemAlpha)
    -- Cached: refresh used to Show/Hide both textures and
    -- rewrite both backdrop colors for every slot, every
    -- time, changed or not. emblemAlpha distinguishes the
    -- faint unpurchased bank-bag slots (0.08) from normal
    -- empty slots (0.20) in the cache key.
    emblemAlpha = emblemAlpha or 0.20
    if button.bfEmptyArt == isEmpty
        and button.bfEmblemAlpha == emblemAlpha then
        return
    end
    button.bfEmptyArt = isEmpty
    button.bfEmblemAlpha = emblemAlpha
    if button.emptyBg then
        if isEmpty then button.emptyBg:Show()
        else button.emptyBg:Hide() end
    end
    if button.emptyEmblem then
        if isEmpty then
            button.emptyEmblem:SetAlpha(emblemAlpha)
            button.emptyEmblem:Show()
        else
            button.emptyEmblem:Hide()
        end
    end
    if isEmpty then
        button:SetBackdropColor(0.09, 0.06, 0.04, 1)
        button:SetBackdropBorderColor(0.34, 0.27, 0.17, 1)
        button.bfBorderQuality = nil
    else
        button:SetBackdropColor(0.08, 0.08, 0.08, 1)
    end
end

-- Dim state for search/filter (2), locked (1) or normal
-- (0), applied only when it changes.
local function ApplyDimState(button, state)
    if button.bfDimState == state then return end
    button.bfDimState = state
    if state == 2 then
        button.icon:SetDesaturated(true)
        button.icon:SetAlpha(0.25)
        button.count:SetAlpha(0.25)
    elseif state == 1 then
        button.icon:SetDesaturated(true)
        button.icon:SetAlpha(0.5)
        button.count:SetAlpha(0.5)
    else
        button.icon:SetDesaturated(false)
        button.icon:SetAlpha(1)
        button.count:SetAlpha(1)
    end
end

-- Cooldown spiral for one slot, shared by UpdateButton
-- and the light BAG_UPDATE_COOLDOWN path. SetCooldown is
-- only called when the cooldown actually changed, not
-- on every refresh of every slot.
local function UpdateButtonCooldown(button, bag, slot, visualOnly)
    local start, duration, enable = GetContainerItemCooldown(bag, slot)
    local mode
    if start and start > 0 and duration > 0 and enable == 1 then
        if button.bfCooldownStart ~= start
            or button.bfCooldownDuration ~= duration then
            button.bfCooldownStart = start
            button.bfCooldownDuration = duration
            button.cooldown:SetCooldown(start, duration)
        end
        mode = visualOnly and "alpha1" or "show"
    else
        -- Cooldown visibility is toggled by alpha in the
        -- visual-only combat refresh, like the other
        -- visuals, so nothing structural changes mid-fight.
        mode = visualOnly and "alpha0" or "hide"
    end
    if button.bfCooldownMode ~= mode then
        button.bfCooldownMode = mode
        if mode == "show" then
            button.cooldown:SetAlpha(1)
            button.cooldown:Show()
        elseif mode == "alpha1" then
            button.cooldown:SetAlpha(1)
            if not button.cooldown:IsShown() then
                button.cooldown:Show()
            end
        elseif mode == "alpha0" then
            button.cooldown:SetAlpha(0)
        else
            button.cooldown:Hide()
        end
    end
end

-- Returns true when the slot is empty (LayoutGrid counts
-- free slots from this instead of rescanning every link).
-- Every visual write is cached per button, so refreshing
-- a grid where one item changed does not rewrite the
-- texture/count/border/quest/dim/cooldown of all the
-- unchanged slots around it.
local function UpdateButton(button, bag, slot, text, filter, visualOnly)
    button.bag = bag
    button.slot = slot
    BagConfig.ApplySlotHighlight(button)
    -- Secure right-click use lives on the UIParent overlay:
    -- type2/bag/slot attributes, except while a merchant/
    -- bank/mail/trade/auction/guild-bank context is open,
    -- where type2 stays nil so right-click performs the
    -- context action in PreClick instead of equipping/using.
    -- Structural Refresh() is deferred in combat, so the
    -- attribute writes below never run under combat
    -- lockdown; the guard is belt and braces. The overlay
    -- also mirrors bag/slot/link as plain fields for its
    -- handlers (kept in step below).
    local overlay = button.secureOverlay
    if overlay then
        overlay.bag = bag
        overlay.slot = slot
        if not InCombatLockdown() then
            local mode = RightClickType2()
            if overlay.bfAttrType2 ~= mode then
                overlay.bfAttrType2 = mode
                overlay:SetAttribute("type2", mode)
            end
            if overlay.bfAttrBag ~= bag
                or overlay.bfAttrSlot ~= slot
                or not overlay.bfAttrTarget then
                overlay.bfAttrBag = bag
                overlay.bfAttrSlot = slot
                overlay.bfAttrTarget = true
                overlay:SetAttribute("bag", bag)
                overlay:SetAttribute("slot", slot)
                -- Spell targeting (Feed Pet, Disenchant,
                -- Pick Lock, scrolls, stones) is completed
                -- by the secure handler itself: after the
                -- main type processing it targets a pending
                -- item spell at target-bag/target-slot.
                -- The "1" suffix scopes that to left clicks
                -- (modified left clicks fall back to it, as
                -- stock targeting wins over modifiers), so
                -- a right click never feeds/disenchants.
                -- Preset here, out of combat, it also works
                -- in combat with no attribute change then.
                -- Calling UseContainerItem from PreClick
                -- instead is a protected action while a
                -- spell is targeting an item and the client
                -- blocks it ("BagForever has been blocked
                -- from an action only available to the
                -- Blizzard UI", 1.5.13).
                overlay:SetAttribute("target-bag1", bag)
                overlay:SetAttribute("target-slot1", slot)
            end
        end
    end

    local texture, count, locked, quality = GetContainerItemInfo(bag, slot)
    local link = GetContainerItemLink(bag, slot)
    button.bfLocked = locked
    button.bfCountValue = count
    if texture then
        SetEmptySlotArt(button, false)
        if button.bfIconTexture ~= texture then
            button.bfIconTexture = texture
            button.icon:SetTexture(texture)
        end
        if not button.icon:IsShown() then button.icon:Show() end
        local countText = count and count > 1 and count or nil
        if button.bfCountText ~= countText then
            button.bfCountText = countText
            if countText then
                button.count:SetText(countText)
                button.count:Show()
            else
                button.count:Hide()
            end
        end

        local borderQuality = quality or -1
        if button.bfBorderQuality ~= borderQuality then
            button.bfBorderQuality = borderQuality
            local color = quality and QUALITY_COLORS[quality]
            if color and quality > 1 then
                button:SetBackdropBorderColor(
                    color.r, color.g, color.b, 1)
            else
                button:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
            end
        end

        -- quest item marker
        local isQuest = false
        if GetContainerItemQuestInfo then
            isQuest = GetContainerItemQuestInfo(bag, slot)
                and true or false
        end
        button.bfIsQuest = isQuest
        if button.bfQuestShown ~= isQuest then
            button.bfQuestShown = isQuest
            if isQuest then
                button.quest:Show()
            else
                button.quest:Hide()
            end
        end

        UpdateButtonCooldown(button, bag, slot, visualOnly)

        -- search + quality/type filters (AND), then locked state
        if not MatchesSearchAndFilters(link, text, filter, isQuest) then
            ApplyDimState(button, 2)
        elseif locked then
            ApplyDimState(button, 1)
        else
            ApplyDimState(button, 0)
        end
    else
        SetEmptySlotArt(button, true)
        button.bfIconTexture = nil
        button.bfCountText = nil
        button.bfIsQuest = false
        button.bfQuestShown = false
        if button.icon:IsShown() then button.icon:Hide() end
        if button.count:IsShown() then button.count:Hide() end
        if button.quest:IsShown() then button.quest:Hide() end
        UpdateButtonCooldown(button, bag, slot, visualOnly)
    end

    button.link = link
    if overlay then
        overlay.link = link
    end
    if not visualOnly and not button:IsShown() then
        button:Show()
    end
    return not texture
end

-- Light paths for changes that cannot move slots around:
-- search/filter typing and clicks only change dimming,
-- BAG_UPDATE_COOLDOWN only changes spirals, and a lock
-- change only changes dimming. None of them needs a
-- layout, an overlay sync, a footer rewrite or a filter
-- row re-anchor, which is what they used to trigger.
local function RefreshDimming(window, store, text, filter,
        refreshLocked)
    if not window or not WindowIsOpen(window) then return end
    for _, button in ipairs(store) do
        if button.bag and button:IsShown() and button.link then
            if refreshLocked then
                local _, _, locked = GetContainerItemInfo(
                    button.bag, button.slot)
                button.bfLocked = locked
            end
            if not MatchesSearchAndFilters(button.link, text,
                    filter, button.bfIsQuest) then
                ApplyDimState(button, 2)
            elseif button.bfLocked then
                ApplyDimState(button, 1)
            else
                ApplyDimState(button, 0)
            end
        end
    end
end

local function RefreshCooldowns(window, store)
    if not window or not WindowIsOpen(window) then return end
    local visualOnly = InCombatLockdown()
    for _, button in ipairs(store) do
        if button.bag and button:IsShown() then
            UpdateButtonCooldown(button, button.bag,
                button.slot, visualOnly)
        end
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
    -- self is the secure overlay when it has mouse, or the
    -- plain slot underneath when the overlay is still
    -- mouse-disabled (opened/moved in combat, re-sync pending
    -- at combat end). Slot data lives on the plain button.
    local plain = self.plainButton or self
    if not SlotWindowIsOpen(plain) then return end
    if self.plainButton and overlaysStale[plain.bfWindow] then
        -- Invisible overlay left at the old position by a
        -- move/scale in combat: no insecure click action
        -- there (pickup/link/split/sell). The secure
        -- right-click handler itself cannot be blocked in
        -- combat; that tradeoff is documented at the top.
        return
    end
    if InRepairMode and InRepairMode() then
        -- Repair cursor at a merchant: clicking a bag/bank
        -- item repairs it, like the default bags. It must
        -- never pick the item up or sell it instead. The
        -- secure handler is inert here (type1 nil, type2
        -- cleared by the merchant context).
        if plain.link and RepairCursorItem then
            RepairCursorItem()
        end
        return
    end
    -- Spell targeting wins over every other slot click, like
    -- the default bags: Feed Pet, Disenchant, Pick Lock, an
    -- enchanting scroll, a poison/sharpening stone and the
    -- like leave a glowing cursor waiting for an item.
    -- Neither half may run from this tainted code: while a
    -- spell targets an item, UseContainerItem is protected
    -- (completing the cast) and SpellStopTargeting always
    -- is, so calling either here is the blocked-action
    -- popup Alan hit in 1.5.13. Both go through the secure
    -- overlay handler instead:
    -- Left click: do nothing here (never PickupContainerItem,
    -- which would lose the targeting); the secure handler's
    -- preset target-bag1/target-slot1 attributes target the
    -- pending spell at this exact slot, and only when
    -- SpellCanTargetItem() -- a spell waiting for a unit or
    -- ground target is left waiting, exactly like stock.
    -- Right click: cancel like stock by pointing type2 (and
    -- every modified type2, so a modified right click
    -- cancels too) at the secure "stop" action for this one
    -- click; ButtonPostClick restores them, so cancelling
    -- never then uses/equips/sells the item.
    -- Tradeoffs where no secure handler can run: on the
    -- plain slot (overlay not yet re-synced after opening
    -- or moving in combat) both clicks do nothing and the
    -- targeting stays up (Esc cancels, like stock) instead
    -- of a blocked popup; a right click in combat cannot
    -- rewrite type2, so it keeps the preset secure action
    -- (item use targets the spell at the item, a context
    -- nil does nothing) rather than cancelling.
    if SpellIsTargeting and SpellIsTargeting() then
        if mouseButton == "RightButton" then
            local overlay = plain.secureOverlay
            if self == overlay and overlay
                and not InCombatLockdown() then
                overlay.bfTargetingStop = true
                overlay.bfAttrType2 = "stop"
                overlay:SetAttribute("type2", "stop")
                for _, prefix in ipairs({ "shift-",
                    "ctrl-", "alt-", "alt-shift-",
                    "ctrl-shift-", "alt-ctrl-",
                    "alt-ctrl-shift-" }) do
                    overlay:SetAttribute(
                        prefix .. "type2", "stop")
                end
            end
        end
        return
    end
    if mouseButton == "RightButton"
        and not InCombatLockdown() then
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
        local overlay = plain.secureOverlay
        if overlay then
            if plain.bag and (overlay.bfAttrBag ~= plain.bag
                    or overlay.bfAttrSlot ~= plain.slot
                    or not overlay.bfAttrTarget) then
                overlay.bfAttrBag = plain.bag
                overlay.bfAttrSlot = plain.slot
                overlay.bfAttrTarget = true
                overlay:SetAttribute("bag", plain.bag)
                overlay:SetAttribute("slot", plain.slot)
                overlay:SetAttribute("target-bag1",
                    plain.bag)
                overlay:SetAttribute("target-slot1",
                    plain.slot)
            end
            local mode = RightClickType2()
            if overlay.bfAttrType2 ~= mode then
                overlay.bfAttrType2 = mode
                overlay:SetAttribute("type2", mode)
            end
        end
    end
    -- Shift+right-click is stack split (below), never item use
    -- or a context action: the secure handler is neutralised
    -- for it by the shift-type2 ATTRIBUTE_NOOP attributes set
    -- at button creation, so let it through here even when
    -- type2="item" would normally make PreClick stand aside.
    -- Right-click with no context belongs to the secure
    -- overlay handler. On the plain slot (overlay not yet
    -- re-synced after opening/moving in combat) there is no
    -- secure handler behind this click, and calling
    -- UseContainerItem insecurely would be blocked for
    -- protected items, so it does nothing until combat ends
    -- and the overlay catches up.
    local overlayType2 = plain.secureOverlay
        and plain.secureOverlay:GetAttribute("type2")
    if mouseButton == "RightButton" and not IsShiftKeyDown()
        and not IsAltKeyDown() and not IsControlKeyDown()
        and (not RightClickContextActive()
            or overlayType2 ~= nil) then
        return
    end
    local bag, slot = plain.bag, plain.slot
    if not bag then return end

    -- Stack split: Shift+right-click on a stack opens the
    -- split dialog, like the default bags (Alt+click does
    -- nothing). OpenStackSplitFrame(maxStack, parent, anchor,
    -- anchorTo) is the 3.3.5 FrameXML dialog; on confirm it calls
    -- parent.SplitStack(splitCount), which our custom buttons must
    -- provide (the default template does it for Blizzard buttons).
    local function OpenSplit()
        local _, count, locked = GetContainerItemInfo(bag, slot)
        if count and count > 1 and not locked and OpenStackSplitFrame then
            plain.SplitStack = function(_, splitCount)
                SplitContainerItem(bag, slot, splitCount)
            end
            OpenStackSplitFrame(count, plain, "BOTTOMLEFT", "TOPLEFT")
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

    -- Stock 3.3.5 modifier matrix, exact modifier only:
    -- Shift+left link/search, Shift+right split/socket,
    -- Ctrl+left dress up, Shift hover compare. Alt has no
    -- stock bag function, and any other modifier or combo
    -- (Alt+click, Ctrl+right, Shift+Ctrl, ...) does nothing
    -- at all -- it must never fall through to pickup, use,
    -- sell or attach below.
    local shiftOnly = IsShiftKeyDown()
        and not IsControlKeyDown() and not IsAltKeyDown()
    local ctrlOnly = IsControlKeyDown()
        and not IsShiftKeyDown() and not IsAltKeyDown()
    if shiftOnly and plain.link then
        if mouseButton == "RightButton" then
            -- Shift+right-click divides the stack (Alan's
            -- rule). A single item instead opens the gem
            -- socketing window, like the default bags
            -- (SocketContainerItem is the 3.3.5 API; an item
            -- with no sockets opens nothing, and it is never
            -- used/sold/attached/withdrawn -- the shift-type2
            -- noops keep the secure handler out of it). This
            -- covers the bags (0-4), the bank bags (5-11)
            -- and the main bank container (-1): bank items
            -- socket from the bank too (Alan's request; the
            -- default bank frame never offered it).
            if not OpenSplit() then
                if InCombatLockdown() then
                    Print("You cannot socket gems in combat.")
                elseif bag == -1 then
                    -- Main bank container is special, like
                    -- its tooltip (SetBagItem(-1, slot)
                    -- shows nothing): address it by its
                    -- inventory slot, the way the default
                    -- bank frame does, and fall back to the
                    -- container call if that did not open
                    -- the socketing window (e.g. the frame
                    -- was not loaded yet). Both calls target
                    -- this same item, so a second call can
                    -- only refresh it, never socket another.
                    local invSlot = BankButtonIDToInvSlotID
                        and BankButtonIDToInvSlotID(slot)
                    if invSlot and SocketInventoryItem then
                        SocketInventoryItem(invSlot)
                    end
                    if not (ItemSocketingFrame
                        and ItemSocketingFrame:IsShown())
                        and SocketContainerItem then
                        SocketContainerItem(bag, slot)
                    end
                elseif SocketContainerItem then
                    SocketContainerItem(bag, slot)
                end
            end
            return
        end
        -- Shift+left-click copies the item name/link. Fresh
        -- link/name from the container (plain.link can lag a
        -- loot/sell), with the link's bracketed name as the
        -- fallback for an item GetItemInfo has not cached yet.
        local link = GetContainerItemLink(bag, slot)
            or plain.link
        local itemName = ItemName(link)
        -- Stock priority: an open chat edit box wins (the
        -- default bags link into chat first), then the
        -- auction search boxes below.
        -- Link into chat while the chat edit box is open.
        local editBox = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
        if editBox then
            ChatEdit_InsertLink(link)
            return
        end
        -- Auctionator's Buy tab next, while its search box
        -- is actually on screen: the default bags reach it
        -- through Auctionator's own modified-click hook,
        -- which our custom buttons never trigger, and the
        -- old code only knew Blizzard's Browse box -- whose
        -- IsShown() can stay true while hidden behind the
        -- Auctionator pane, so the name went into a hidden
        -- box and nothing visibly happened. IsVisible() is
        -- the test that distinguishes the tab really showing.
        -- The 3.3.5 Auctionator Buy search edit box is the
        -- global Atr_Search_Box.
        local atrSearch = Atr_Search_Box
        if itemName and atrSearch and atrSearch.IsVisible
            and atrSearch:IsVisible() then
            atrSearch:SetText(itemName)
            if atrSearch.HighlightText then
                atrSearch:HighlightText()
            end
            if atrSearch.SetFocus then
                atrSearch:SetFocus()
            end
            return
        end
        -- Shift-click with the auction Browse tab open fills
        -- the auction search box with the item name, like
        -- the default bags (ChatEdit_InsertLink does this
        -- for Blizzard buttons; our buttons must do it
        -- themselves). The 3.3.5 search edit box is the
        -- global BrowseName; require it really visible, not
        -- merely shown behind another auction tab/addon pane.
        local browseName = BrowseName or AuctionFrameBrowseName
        if itemName and browseName and browseName.IsVisible
            and browseName:IsVisible() then
            browseName:SetText(itemName)
            if browseName.HighlightText then
                browseName:HighlightText()
            end
            if browseName.SetFocus then
                browseName:SetFocus()
            end
            return
        end
        -- No Auctionator Buy tab, chat focus or auction
        -- Browse tab: do nothing (never pick the stack up
        -- on Shift, and splitting is Shift+right-click now).
        return
    end

    if ctrlOnly and mouseButton == "LeftButton"
        and plain.link then
        if not IsDressableItem
            or IsDressableItem(plain.link) then
            DressUpItemLink(plain.link)
        end
        return
    end

    if IsShiftKeyDown() or IsControlKeyDown()
        or IsAltKeyDown() then
        -- Every remaining modified click is inert, like the
        -- default bags: Alt+left/right (no Alt equip, no Alt
        -- split), Ctrl+right (dress up is Ctrl+left only),
        -- modifier combos, and Shift on an empty slot. The
        -- secure modified-click noops keep the overlay from
        -- using/equipping/selling the item either.
        return
    end

    if mouseButton == "RightButton" then
        -- Context right-click (sell/deposit/withdraw/attach).
        -- Modifier clicks above keep precedence (link, dress up,
        -- split), as in the default bags. Without a context
        -- this must never run: insecure UseContainerItem is
        -- the blocked-action error on a usable item (plain
        -- right-click already returned to the secure handler
        -- above; this guards the modifier fall-throughs).
        if not RightClickContextActive() then return end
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

-- Runs after the secure click handler. Only job: undo the
-- one-click type2="stop" ButtonPreClick applied when a
-- right-click cancelled spell targeting, restoring the
-- mode the current context wants and the modified-click
-- noops (the next right-click PreClick sync would also
-- heal type2, but a stale "stop" must not sit on the slot
-- meanwhile, or the next right click would do nothing).
local function ButtonPostClick(self, mouseButton)
    local plain = self.plainButton or self
    local overlay = plain.secureOverlay
    if overlay and overlay.bfTargetingStop then
        -- Combat starting between PreClick and PostClick
        -- cannot rewrite the "stop" attributes then, so
        -- the restore is deferred to combat end (coalesced
        -- per overlay) instead of leaving type2="stop" on
        -- the slot, which made plain right-click do
        -- nothing for the rest of that combat.
        local function RestoreTargetingStop()
            if not overlay.bfTargetingStop then return end
            overlay.bfTargetingStop = nil
            overlay.bfAttrType2 = RightClickType2()
            overlay:SetAttribute("type2",
                overlay.bfAttrType2)
            local noop = ATTRIBUTE_NOOP or ""
            for _, prefix in ipairs({ "shift-",
                "ctrl-", "alt-", "alt-shift-",
                "ctrl-shift-", "alt-ctrl-",
                "alt-ctrl-shift-" }) do
                overlay:SetAttribute(
                    prefix .. "type2", noop)
            end
        end
        DeferOrRun(RestoreTargetingStop,
            "targetingStop:" .. tostring(overlay))
    end
end

local function ButtonOnEnter(self)
    local plain = self.plainButton or self
    -- A stale overlay (window moved in combat, re-sync
    -- pending) sits invisibly at the old slot position;
    -- hovering it must not pop the tooltip up there. The
    -- plain slot at the new position hovers normally.
    if self.plainButton and overlaysStale[plain.bfWindow] then
        if hoveredButton == plain then hoveredButton = nil end
        if GameTooltip:GetOwner() == plain then
            GameTooltip:Hide()
        end
        UpdateHoverCursor()
        return
    end
    if not SlotWindowIsOpen(plain) then
        if hoveredButton == plain then hoveredButton = nil end
        if GameTooltip:GetOwner() == plain then
            GameTooltip:Hide()
        end
        UpdateHoverCursor()
        return
    end
    hoveredButton = plain
    -- Same self-heal as PreClick, one hover earlier, so the
    -- context cursor and type2 are already right by the click.
    if not InCombatLockdown() then
        SyncRightClickContexts()
    end
    UpdateHoverCursor()
    if not plain.bag or not plain.link then
        -- Empty slot: no blank tooltip box, no compare.
        GameTooltip:Hide()
        HideCompareTooltips()
        return
    end
    -- Anchor to the plain slot, which is always at the
    -- window's current position, even when the secure
    -- overlay has not caught up after a move in combat.
    GameTooltip:SetOwner(plain, "ANCHOR_RIGHT")
    if plain.bag == -1 then
        -- Main bank container: SetBagItem(-1, slot) shows
        -- nothing in 3.3.5 (only lines other addons append
        -- from GetContainerItemLink, e.g. Vendor/Auction/
        -- Disenchant, plus our counts -- the item name and
        -- stats never appear). The default bank frame uses
        -- SetInventoryItem with the bank slot mapped to an
        -- inventory slot instead; bank bags (5-11) and the
        -- bags (0-4) keep using SetBagItem below.
        local invSlot = BankButtonIDToInvSlotID
            and BankButtonIDToInvSlotID(plain.slot)
        if not (invSlot
            and GameTooltip:SetInventoryItem("player", invSlot))
            and plain.link then
            GameTooltip:SetHyperlink(plain.link)
        end
    else
        GameTooltip:SetBagItem(plain.bag, plain.slot)
        -- Defensive: never leave a tooltip with only the
        -- appended price/count lines and no item on it.
        -- (SetBagItem's first return is hasCooldown, not
        -- hasItem, so probe GetItem instead.)
        if GameTooltip.GetItem
            and not GameTooltip:GetItem() and plain.link then
            GameTooltip:SetHyperlink(plain.link)
        end
    end
    AddQuantityTooltipLines(plain.bag, plain.slot)
    GameTooltip:Show()
    ShowCompareTooltips(plain)
end

-- Secure layer holding the Bags slot overlays, plus the
-- secure toggle button the bag keys click. Created out of
-- combat only (slot creation / first toggle setup); the
-- layer starts hidden and SyncSecureOverlays shows it
-- while the bags are open. The toggle's _onclick snippet
-- runs in the secure environment, so it can show/hide the
-- layer during combat lockdown; its PostClick (insecure)
-- then syncs the plain window to the layer's new state,
-- which also self-heals an earlier insecure open/close
-- (bag-bar click, slash command, close button) on the
-- next bag-key press instead of toggling the wrong way.
local function EnsureSecureLayer()
    if secureLayer then return secureLayer end
    if InCombatLockdown() then return nil end
    secureLayer = CreateFrame("Frame",
        "BagForeverSecureLayer", UIParent,
        "SecureHandlerStateTemplate")
    secureLayer:SetWidth(1)
    secureLayer:SetHeight(1)
    secureLayer:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    secureLayer:SetFrameStrata("BACKGROUND")
    secureLayer:EnableMouse(false)
    secureLayer:Hide()
    return secureLayer
end

-- Create one slot: a plain visual button inside the window
-- plus its secure UIParent overlay. Only ever called from
-- LayoutGrid during an out-of-combat refresh, so creating
-- and configuring the secure overlay here is safe.
local function CreateSlotButton(parent, store, index)
    local name = parent:GetName() .. "Slot" .. index
    local button = CreateFrame("Button", name, parent)
    -- parent is the scroll child; its parent is the scroll
    -- frame, whose parent is the window.
    button.bfWindow = parent:GetParent()
        and parent:GetParent():GetParent()
    if button.bfWindow then
        -- New FontStrings (count/quest) join the window;
        -- the cached text-region list must be rebuilt on
        -- the next hide/show sweep.
        button.bfWindow.bfTextRegions = nil
    end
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
    -- Mouse/hit rect are applied by SyncSecureOverlays after
    -- layout; start inert so a closed window never eats a
    -- click through a fresh slot.
    button:EnableMouse(false)
    button:SetHitRectInsets(1000, 1000, 1000, 1000)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(button)
    highlight:SetTexture(
        "Interface\\Buttons\\ButtonHilight-Square")
    highlight:SetBlendMode("ADD")
    button:SetScript("PreClick", ButtonPreClick)
    button:SetScript("PostClick", ButtonPostClick)
    button:SetScript("OnDragStart", function(self)
        if self.bag and SlotWindowIsOpen(self)
            and not (SpellIsTargeting
                and SpellIsTargeting())
            and not (InRepairMode and InRepairMode()) then
            PickupContainerItem(self.bag, self.slot)
        end
    end)
    button:SetScript("OnReceiveDrag", function(self)
        if self.bag and SlotWindowIsOpen(self)
            and not (SpellIsTargeting
                and SpellIsTargeting())
            and not (InRepairMode and InRepairMode()) then
            PickupContainerItem(self.bag, self.slot)
        end
    end)
    -- GameTooltip refreshes its owner through this while
    -- hovering (charges/cooldown/durability text), like
    -- the stock container buttons.
    button.UpdateTooltip = ButtonOnEnter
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

    -- Selected-bag blue highlight (see
    -- BagConfig.ApplySlotHighlight): tint above the icon
    -- / empty-slot art, bright square border above that,
    -- count and quest marker still on top. Hidden until
    -- this slot's bag is selected/hovered.
    button.selectedTint = button:CreateTexture(nil, "ARTWORK")
    button.selectedTint:SetTexture(
        "Interface\\Buttons\\WHITE8X8")
    button.selectedTint:SetPoint("TOPLEFT", 2, -2)
    button.selectedTint:SetPoint("BOTTOMRIGHT", -2, 2)
    button.selectedTint:SetVertexColor(0.05, 0.35, 1, 0.35)
    button.selectedTint:Hide()
    button.selectedBorder = button:CreateTexture(nil, "OVERLAY")
    button.selectedBorder:SetAllPoints(button)
    button.selectedBorder:SetTexture(
        "Interface\\Buttons\\ButtonHilight-Square")
    button.selectedBorder:SetBlendMode("ADD")
    button.selectedBorder:SetVertexColor(0.2, 0.65, 1)
    button.selectedBorder:SetAlpha(0.95)
    button.selectedBorder:Hide()

    button.count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    button.count:SetPoint("BOTTOMRIGHT", -2, 2)
    button.count:SetJustifyH("RIGHT")

    button.quest = button:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    button.quest:SetPoint("TOPLEFT", 2, -1)
    button.quest:SetText("!")
    button.quest:SetTextColor(1, 0.82, 0)
    button.quest:Hide()

    -- Secure overlay, parented to UIParent (not the window)
    -- and deliberately NOT anchored to the plain slot: an
    -- anchor into the window would make moving/showing the
    -- window in combat move a secure frame, which is blocked
    -- ("Interface action failed because of an AddOn"). Its
    -- position over the slot is synced out of combat only,
    -- by SyncSecureOverlays. It is always shown and only
    -- faded in/out with the window. BACKGROUND strata like
    -- the window, at a level above the plain slots but still
    -- below Healium's LOW strata, so Healium always wins the
    -- click where they overlap -- including over a stale
    -- overlay left at the old position by a move in combat.
    -- Bank overlays sit above bag overlays, matching the
    -- bank window opening next to (and over) the bags.
    local overlayParent = UIParent
    if store == buttons then
        -- Bags overlay: child of the secure layer (still
        -- anchored to UIParent by SyncSecureOverlays, never
        -- into the plain window), so the secure toggle can
        -- show/hide every preset overlay in combat.
        overlayParent = EnsureSecureLayer() or UIParent
    end
    local overlay = CreateFrame("Button", name .. "Secure",
        overlayParent, "SecureActionButtonTemplate")
    overlay.bfWindow = button.bfWindow
    overlay.plainButton = button
    button.secureOverlay = overlay
    overlay:SetWidth(SLOT_SIZE)
    overlay:SetHeight(SLOT_SIZE)
    overlay:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    overlay:SetFrameStrata("BACKGROUND")
    overlay:SetFrameLevel(button.bfWindow == bankFrame
        and 110 or 100)
    overlay:SetAlpha(0)
    overlay:EnableMouse(false)
    overlay:SetHitRectInsets(1000, 1000, 1000, 1000)
    overlay:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    overlay:RegisterForDrag("LeftButton")
    overlay:SetAttribute("type1", nil)
    overlay.bfAttrType2 = RightClickType2()
    overlay:SetAttribute("type2", overlay.bfAttrType2)
    -- Modified clicks are handled (or deliberately ignored)
    -- in PreClick, so the secure handler must never also use
    -- the item: modified attributes fall back to type1/type2
    -- unless explicitly set, and ATTRIBUTE_NOOP excludes the
    -- action entirely (also in combat, where type2 cannot be
    -- cleared). Cover every Shift/Ctrl/Alt combination on
    -- both buttons: Shift+right splits/sockets, Ctrl+left
    -- dresses up, and Alt/combo/Ctrl+right clicks do nothing
    -- (no Alt equip -- plain right-click equips, like stock).
    local noop = ATTRIBUTE_NOOP or ""
    for _, prefix in ipairs({ "shift-", "ctrl-", "alt-",
        "alt-shift-", "ctrl-shift-", "alt-ctrl-",
        "alt-ctrl-shift-" }) do
        overlay:SetAttribute(prefix .. "type1", noop)
        overlay:SetAttribute(prefix .. "type2", noop)
    end
    local overlayHighlight = overlay:CreateTexture(nil,
        "HIGHLIGHT")
    overlayHighlight:SetAllPoints(overlay)
    overlayHighlight:SetTexture(
        "Interface\\Buttons\\ButtonHilight-Square")
    overlayHighlight:SetBlendMode("ADD")
    -- Do not override OnClick: it belongs to the secure
    -- template (right-click item use). Left-click handling
    -- runs in PreClick; hover/drag share the plain slot
    -- handlers, which normalize back to the plain button.
    overlay:SetScript("PreClick", ButtonPreClick)
    overlay:SetScript("PostClick", ButtonPostClick)
    overlay:SetScript("OnDragStart", function(self)
        local plain = self.plainButton
        if plain.bag and SlotWindowIsOpen(plain)
            and not overlaysStale[plain.bfWindow]
            and not (SpellIsTargeting
                and SpellIsTargeting())
            and not (InRepairMode and InRepairMode()) then
            PickupContainerItem(plain.bag, plain.slot)
        end
    end)
    overlay:SetScript("OnReceiveDrag", function(self)
        local plain = self.plainButton
        if plain.bag and SlotWindowIsOpen(plain)
            and not overlaysStale[plain.bfWindow]
            and not (SpellIsTargeting
                and SpellIsTargeting())
            and not (InRepairMode and InRepairMode()) then
            PickupContainerItem(plain.bag, plain.slot)
        end
    end)
    overlay:SetScript("OnEnter", ButtonOnEnter)
    overlay:SetScript("OnLeave", ButtonOnLeave)

    store[index] = button
    return button
end

-- Slot lists are cached by the exact bag-size signature:
-- the entries only change when a bag is equipped/removed
-- or a bank slot is bought, so a refresh no longer
-- allocates a table per slot (or rescans every link to
-- count free slots -- LayoutGrid counts those from
-- UpdateButton's return value).
local slotListCache = {}
local function CollectSlots(bagIds)
    local sizes = {}
    local total = 0
    for _, bag in ipairs(bagIds) do
        local size = GetContainerNumSlots(bag) or 0
        sizes[#sizes + 1] = bag .. ":" .. size
        total = total + size
    end
    local sig = table.concat(sizes, ",")
    local cached = slotListCache[sig]
    if cached then return cached, total, sig end
    local slots = {}
    for _, bag in ipairs(bagIds) do
        local size = GetContainerNumSlots(bag)
        if size and size > 0 then
            for slot = 1, size do
                slots[#slots + 1] = { bag = bag, slot = slot }
            end
        end
    end
    slotListCache[sig] = slots
    return slots, total, sig
end

-- Lay out a slot grid inside a window scroll area; returns width,
-- free slot count. Flat grid in bag order, or -- with
-- separateBags (the Bag Settings menu's "Convert to
-- separate bags") -- one titled panel per equipped bag,
-- packed into side-by-side columns in the same scroll
-- area. The window height is
-- clamped to the screen and the grid scrolls (mouse wheel /
-- scrollbar) when the content is taller; the scrollbar hides
-- when everything fits. Geometry (window/scroll size, button
-- anchors) is only reapplied when the layout signature --
-- bag sizes, columns, dimensions, separate/combined --
-- actually changes; a content-only refresh just updates
-- the slot visuals (and the separate panels' free counts).
local SEPARATE = { headerHeight = 24, panelGap = 8,
    names = { [0] = "Backpack", "Bag 1", "Bag 2",
        "Bag 3", "Bag 4" } }
local function LayoutGrid(window, store, slots, slotsSig, text,
        headerHeight, cols, filter, separateBags)
    local panelWidth = cols * SLOT_SIZE + (cols - 1) * SLOT_GAP
        + (separateBags and 8 or 0)
    local gridWidth = panelWidth
    local child = window.scrollChild

    -- Clamp the visible grid height to the screen. Computed
    -- before the separate-bag packing below, which needs to
    -- know how tall one column of panels may grow.
    local maxWindowHeight = UIParent:GetHeight() * 0.92
        * UIParent:GetEffectiveScale() / window:GetEffectiveScale()
    local maxContent = math.max(SLOT_SIZE,
        maxWindowHeight - headerHeight - FOOTER_HEIGHT - PADDING)
    local maxWindowWidth = UIParent:GetWidth() * 0.96
        * UIParent:GetEffectiveScale() / window:GetEffectiveScale()

    -- Separate mode: group the (already bag-ordered) slots
    -- into one section per bag that actually has slots, so
    -- an unequipped bag shows no empty panel. Panels are
    -- packed into side-by-side columns (balanced heights,
    -- capped by the screen width) instead of one tall
    -- stack: five 24-slot bags in a single column filled
    -- the whole screen height in a narrow window and
    -- squeezed the footer text under Sort/Sell junk.
    local sections, sectionByBag
    local rows = math.max(1, math.ceil(#slots / cols))
    local contentHeight = rows * SLOT_SIZE + (rows - 1) * SLOT_GAP
    if separateBags then
        sections, sectionByBag = {}, {}
        for _, entry in ipairs(slots) do
            local section = sectionByBag[entry.bag]
            if not section then
                section = { bag = entry.bag, count = 0 }
                sectionByBag[entry.bag] = section
                sections[#sections + 1] = section
            end
            section.count = section.count + 1
        end
        local stackedHeight = 0
        for _, section in ipairs(sections) do
            local sectionRows = math.ceil(section.count / cols)
            section.height = SEPARATE.headerHeight
                + sectionRows * SLOT_SIZE
                + (sectionRows - 1) * SLOT_GAP + 6
            stackedHeight = stackedHeight + section.height
                + SEPARATE.panelGap
        end
        stackedHeight = math.max(SLOT_SIZE,
            stackedHeight - SEPARATE.panelGap)
        -- Two columns as soon as there is more than one
        -- bag (like stock separate bag windows side by
        -- side), more when even that would overflow the
        -- screen height; never wider than the screen.
        local maxColumns = math.max(1, math.floor(
            (maxWindowWidth - PADDING * 2 + SEPARATE.panelGap)
            / (panelWidth + SEPARATE.panelGap)))
        local columns = math.min(#sections, maxColumns,
            math.max(#sections > 1 and 2 or 1,
                math.ceil(stackedHeight / maxContent)))
        columns = math.max(1, columns)
        local targetHeight = math.ceil(stackedHeight / columns)
        local column, y = 1, 0
        contentHeight = SLOT_SIZE
        for index, section in ipairs(sections) do
            -- Break by the panel midpoint so the columns
            -- end up balanced (backpack+2 bags / 2 bags)
            -- instead of 2 panels against 3.
            if y > 0 and column < columns
                and y + section.height / 2 > targetHeight
                and (#sections - index + 1)
                    >= (columns - column) then
                column = column + 1
                y = 0
            end
            section.x = (column - 1)
                * (panelWidth + SEPARATE.panelGap)
            section.y = y
            y = y + section.height + SEPARATE.panelGap
            if y - SEPARATE.panelGap > contentHeight then
                contentHeight = y - SEPARATE.panelGap
            end
        end
        gridWidth = column * panelWidth
            + (column - 1) * SEPARATE.panelGap
    end

    local visibleHeight = math.min(contentHeight, maxContent)
    local scrolling = contentHeight > visibleHeight + 1
    local scrollWidth = gridWidth + (scrolling and 22 or 0)
    local width = PADDING * 2 + scrollWidth
    local height = headerHeight + visibleHeight
        + FOOTER_HEIGHT + PADDING
    local layoutSig = table.concat({
        slotsSig, cols, headerHeight,
        separateBags and "separate" or "combined",
        math.floor(width * 100 + 0.5),
        math.floor(height * 100 + 0.5),
        math.floor(contentHeight * 100 + 0.5),
        math.floor(visibleHeight * 100 + 0.5),
        scrolling and 1 or 0,
    }, ":")
    local layoutChanged = window.bfLayoutSig ~= layoutSig
    window.bfLayoutSig = layoutSig
    local scroll = window.scroll
    if layoutChanged then
        window:SetWidth(width)
        window:SetHeight(height)
        -- A wider layout (separate-bag columns) must not
        -- grow off the screen edge the window was parked
        -- against; slide it back inside. Layout only runs
        -- out of combat, so re-anchoring is safe here.
        local screenW = maxWindowWidth / 0.96
        local screenH = maxWindowHeight / 0.92
        local left, top = window:GetLeft(), window:GetTop()
        if left and top then
            local clampedLeft = math.max(0,
                math.min(left, screenW - width))
            local clampedTop = math.max(height,
                math.min(top, screenH))
            if clampedLeft ~= left or clampedTop ~= top then
                window:ClearAllPoints()
                window:SetPoint("TOPLEFT", UIParent,
                    "TOPLEFT", clampedLeft,
                    clampedTop - screenH)
            end
        end
        window.bfHeaderHeight = headerHeight
        scroll:ClearAllPoints()
        scroll:SetPoint("TOPLEFT", window, "TOPLEFT",
            PADDING, -headerHeight)
        scroll:SetWidth(scrollWidth)
        scroll:SetHeight(visibleHeight)
        child:SetWidth(gridWidth)
        child:SetHeight(contentHeight)
        local scrollBar = _G[scroll:GetName() .. "ScrollBar"]
        if scrollBar then
            if scrolling then scrollBar:Show()
            else scrollBar:Hide() end
        end
        local maxScroll = math.max(0, contentHeight - visibleHeight)
        if window.bfSeparateMode ~= separateBags then
            -- Mode just flipped: start from the top so the
            -- first bag panel (or combined grid) is what
            -- the player sees, not a stale scroll offset.
            window.bfSeparateMode = separateBags
            scroll:SetVerticalScroll(0)
        elseif scroll:GetVerticalScroll() > maxScroll then
            scroll:SetVerticalScroll(maxScroll)
        end
        window.bfButtonMap = {}
    end

    -- Separate-bag panels: plain mouse-disabled backdrops
    -- with a title/free-slots header, pooled per window and
    -- hidden again in combined mode (and on the bank,
    -- which never passes separateBags). They sit at the
    -- scroll child's own frame level, below the slot
    -- buttons, and never eat a click.
    if separateBags then
        window.bfBagSectionPanels =
            window.bfBagSectionPanels or {}
        for index, section in ipairs(sections) do
            local panel = window.bfBagSectionPanels[index]
            if not panel then
                panel = CreateFrame("Frame", nil, child)
                panel:SetFrameLevel(child:GetFrameLevel())
                panel:EnableMouse(false)
                panel:SetBackdrop({
                    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                    tile = true, tileSize = 16, edgeSize = 10,
                    insets = { left = 3, right = 3,
                        top = 3, bottom = 3 },
                })
                panel:SetBackdropColor(0.03, 0.025, 0.02, 0.85)
                panel:SetBackdropBorderColor(
                    0.48, 0.38, 0.19, 0.9)
                panel.title = panel:CreateFontString(nil,
                    "OVERLAY", "GameFontNormal")
                panel.title:SetPoint("TOPLEFT", 8, -5)
                panel.title:SetTextColor(1, 0.82, 0)
                panel.freeText = panel:CreateFontString(nil,
                    "OVERLAY", "GameFontNormalSmall")
                panel.freeText:SetPoint("TOPRIGHT", -8, -6)
                panel.freeText:SetTextColor(0.75, 0.75, 0.75)
                window.bfBagSectionPanels[index] = panel
                -- New header text joins the window; rebuild
                -- the cached text-region list on next hide.
                window.bfTextRegions = nil
            end
            if layoutChanged then
                panel:ClearAllPoints()
                panel:SetPoint("TOPLEFT", child, "TOPLEFT",
                    section.x or 0, -section.y)
                panel:SetWidth(panelWidth)
                panel:SetHeight(section.height)
            end
            local name = SEPARATE.names[section.bag]
                or ("Bag " .. section.bag)
            if panel.bfTitle ~= name then
                panel.bfTitle = name
                panel.title:SetText(name)
            end
            local free, total = BagConfig.FreeSlots(section.bag)
            local freeText = free .. "/" .. total .. " free"
            if panel.bfFreeText ~= freeText then
                panel.bfFreeText = freeText
                panel.freeText:SetText(freeText)
            end
            if not panel:IsShown() then panel:Show() end
        end
        for i = #sections + 1, #window.bfBagSectionPanels do
            local panel = window.bfBagSectionPanels[i]
            if panel:IsShown() then panel:Hide() end
        end
    elseif window.bfBagSectionPanels then
        for _, panel in ipairs(window.bfBagSectionPanels) do
            if panel:IsShown() then panel:Hide() end
        end
    end

    -- Place plain slot buttons (pooled; secure overlay
    -- attributes are set by UpdateButton, structural
    -- refresh never runs in combat).
    local free = 0
    local bagCounters = {}
    for index, entry in ipairs(slots) do
        local button = store[index]
            or CreateSlotButton(child, store, index)
        if layoutChanged then
            local col, y
            if separateBags then
                local counter = bagCounters[entry.bag] or 0
                bagCounters[entry.bag] = counter + 1
                col = counter % cols
                y = sectionByBag[entry.bag].y
                    + SEPARATE.headerHeight
                    + math.floor(counter / cols)
                        * (SLOT_SIZE + SLOT_GAP)
            else
                col = (index - 1) % cols
                y = math.floor((index - 1) / cols)
                    * (SLOT_SIZE + SLOT_GAP)
            end
            button:ClearAllPoints()
            local sectionX = separateBags
                and (sectionByBag[entry.bag].x or 0) or 0
            button:SetPoint("TOPLEFT", child, "TOPLEFT",
                sectionX + (separateBags and 4 or 0)
                    + col * (SLOT_SIZE + SLOT_GAP), -y)
            window.bfButtonMap[entry.bag .. ":" .. entry.slot] =
                button
        end
        if UpdateButton(button, entry.bag, entry.slot,
                text, filter) then
            free = free + 1
        end
    end
    for i = #slots + 1, #store do
        if store[i]:IsShown() then store[i]:Hide() end
    end
    -- Seat the secure overlays over the plain slots (and
    -- switch off pooled extras). Layout only runs out of
    -- combat, so position/mouse sync is allowed here;
    -- the sync signature skips it when nothing moved.
    SyncSecureOverlays(window)
    return width, free
end

local BAG_IDS = { 0, 1, 2, 3, 4 }

local function UpdateBagsFooter()
    if not frame or not footerText
        or frame.bfFreeSlots == nil then return end
    local money = GetMoney()
    local moneyText
    if GetCoinTextureString then
        moneyText = GetCoinTextureString(money)
    else
        moneyText = tostring(money)
    end
    -- Narrow window (one 8-column panel): money + free
    -- count + Sort/Sell junk do not fit side by side, so
    -- drop the words instead of sliding under the buttons.
    local compact = (frame:GetWidth() or 0) < 440
    local text = moneyText .. "   "
        .. "|TInterface\\AddOns\\BagForever\\media\\slots:14:14|t "
        .. "|cffaaaaaa" .. frame.bfFreeSlots .. "/"
        .. frame.bfTotalSlots
        .. (compact and "|r" or " free slots|r")
    if frame.bfFooterText ~= text then
        frame.bfFooterText = text
        footerText:SetText(text)
    end
    if junkButton then
        if sortState then junkButton:Disable()
        else junkButton:Enable() end
    end
end

local function Refresh()
    if not frame then
        bagsDirty = true
        return
    end
    if GetDB().useDefault then
        -- Default-bags mode: the hidden BagForever window
        -- is never redrawn; switching back refreshes.
        bagsDirty = true
        return
    end
    if InCombatLockdown() then
        -- Structural refresh (layout, overlay attributes and
        -- positions) cannot be applied in combat and is deferred;
        -- only safe visuals (icon, count, border, cooldown, dim)
        -- update now, so looting/cooldowns still show correctly.
        -- Closed in combat: no visual work at all, just the
        -- dirty/pending flags for combat end / next open.
        pendingRefresh = true
        bagsDirty = true
        if bagsOpen and frame:IsShown()
            and not visuallyHidden[frame] then
            local hoverLink = hoveredButton
                and hoveredButton.link
            local hoverCount = hoveredButton
                and hoveredButton.bfCountValue
            for _, button in ipairs(buttons) do
                if button.bag and button:IsShown() then
                    UpdateButton(button, button.bag, button.slot,
                        searchText, bagsFilter, true)
                end
            end
            UpdateHoverCursor()
            -- Re-enter the hovered slot only if its item
            -- actually changed under the cursor (sold,
            -- looted); otherwise its tooltip is already
            -- correct and rebuilding it is wasted work.
            if hoveredButton and hoveredButton.bfWindow == frame
                and (hoveredButton.link ~= hoverLink
                    or hoveredButton.bfCountValue ~= hoverCount)
                and GameTooltip:IsShown()
                and GameTooltip:GetOwner() == hoveredButton then
                compareShownKey = nil
                ButtonOnEnter(hoveredButton)
            end
        end
        return
    end
    local slots, total, slotsSig = CollectSlots(BAG_IDS)
    if not bagsOpen and #buttons > 0
        and slotsSig == frame.bfSlotsSig then
        -- Guard hidden: content changes while closed only
        -- set bagsDirty; the grid is redrawn on next open
        -- instead of on every loot/mail/bank event. The
        -- one exception is a bag-size change (equip/remove
        -- a bag while closed): that shifts every slot's
        -- bag/slot mapping, so it falls through and
        -- re-lays-out once, keeping the secure overlays'
        -- attributes correct for a later combat open.
        return
    end
    if bagsOpen and not bagsDirty and #buttons > 0
        and slotsSig == frame.bfSlotsSig then
        -- Already current: duplicate open calls (OnShow +
        -- Toggle + merchant/bank handlers for one action)
        -- only re-check the light visuals.
        RefreshDimming(frame, buttons, searchText, bagsFilter,
            true)
        RefreshCooldowns(frame, buttons)
        UpdateBagsFooter()
        return
    end
    local hoverLink = hoveredButton and hoveredButton.link
    local hoverCount = hoveredButton
        and hoveredButton.bfCountValue
    local separateBags = BagConfig.IsSeparateBags()
    local cols
    if separateBags or total <= 40 then
        -- Separate panels are one bag wide (8 columns,
        -- like a stock bag window) instead of the wide
        -- combined grid.
        cols = 8
    elseif total <= 80 then
        cols = 10
    else
        cols = 12
    end
    local width, free = LayoutGrid(frame, buttons, slots,
        slotsSig, searchText, BAGS_HEADER_HEIGHT, cols, bagsFilter,
        separateBags)
    frame.bfSlotsSig = slotsSig
    frame.bfFreeSlots = free
    frame.bfTotalSlots = total
    local searchWidth = width - PADDING * 2 - 24
    if searchBox:GetWidth() ~= searchWidth then
        searchBox:SetWidth(searchWidth)
    end
    if footerText then
        -- Keep the footer text clear of Sort/Sell junk.
        footerText:SetWidth(math.max(60,
            width - PADDING * 2 - 178))
    end
    UpdateBagsFooter()
    bagsDirty = false
    pendingRefresh = false

    -- Window may have resized; keep the closed state
    -- matched to the new rect.
    if not bagsOpen then SyncBagsWindow() end
    UpdateHoverCursor()
    if hoveredButton and hoveredButton.bfWindow == frame
        and (hoveredButton.link ~= hoverLink
            or hoveredButton.bfCountValue ~= hoverCount)
        and WindowIsOpen(frame) and GameTooltip:IsShown()
        and GameTooltip:GetOwner() == hoveredButton then
        compareShownKey = nil
        ButtonOnEnter(hoveredButton)
    end
end

-- Bank container (-1) plus the bank bags the player has purchased
-- (bag ids 5-11). Unequipped purchased slots contribute no item
-- slots; they show as empty bag slots in the bank bag row instead.
local bankBagIdsCache = {}
local function BankBagIds()
    local purchased = GetNumBankSlots() or 0
    local ids = bankBagIdsCache[purchased]
    if ids then return ids end
    ids = { -1 }
    for i = 1, purchased do
        ids[#ids + 1] = 4 + i
    end
    bankBagIdsCache[purchased] = ids
    return ids
end

local BANK_HEADER_HEIGHT = HEADER_HEIGHT + 40  -- title + search + bag row

local function UpdateBankBagButtons()
    local purchased, full = GetNumBankSlots()
    purchased = purchased or 0
    for i, button in ipairs(bankBagButtons) do
        -- Bank bag i is container 4+i (5-11); the isBag
        -- flag must be the NUMBER 1 -- passing boolean
        -- true is ignored by the client, which mapped
        -- buttons 1-7 onto the first seven main-bank
        -- item slots, so the bag row duplicated the
        -- first grid row (and clicks picked those items
        -- up instead of the bags).
        local invSlot = BankButtonIDToInvSlotID(4 + i, 1)
        button.invSlot = invSlot
        -- Cached per button: the bag row only changes when
        -- a bank bag is equipped/removed or a slot bought.
        local texture, quality
        if i <= purchased then
            texture = GetInventoryItemTexture("player", invSlot)
            quality = texture
                and GetInventoryItemQuality("player", invSlot)
        end
        local state = (i <= purchased and "bought" or "locked")
            .. ":" .. tostring(texture)
            .. ":" .. tostring(quality)
        if button.bfBankBagState ~= state then
            button.bfBankBagState = state
            if i <= purchased then
                if texture then
                    SetEmptySlotArt(button, false)
                    button.icon:SetTexture(texture)
                    button.icon:Show()
                    button.icon:SetDesaturated(false)
                    button.icon:SetAlpha(1)
                    local color = quality
                        and QUALITY_COLORS[quality]
                    if color and quality > 1 then
                        button:SetBackdropBorderColor(
                            color.r, color.g, color.b, 1)
                    else
                        button:SetBackdropBorderColor(
                            0.35, 0.35, 0.35, 1)
                    end
                else
                    SetEmptySlotArt(button, true)
                    button.icon:Hide()
                    button:SetBackdropBorderColor(
                        0.34, 0.27, 0.17, 1)
                end
                button:Enable()
            else
                SetEmptySlotArt(button, true, 0.08)
                button.icon:Hide()
                button:SetBackdropBorderColor(0.15, 0.15, 0.15, 1)
                button:Disable()
            end
        end
    end
    local buyState
    if full then
        buyState = "full"
    else
        local cost = GetBankSlotCost(purchased) or 0
        local costText
        if GetCoinTextureString then
            costText = GetCoinTextureString(cost)
        else
            costText = tostring(cost)
        end
        buyState = "Buy slot: " .. costText
    end
    if buySlotButton.bfBuyState ~= buyState then
        buySlotButton.bfBuyState = buyState
        if full then
            buySlotButton:Hide()
        else
            buySlotButton:SetText(buyState)
            buySlotButton:Show()
        end
    end
    if bankSortButton then
        local anchor = full and "full" or "buy"
        if bankSortButton.bfAnchor ~= anchor then
            bankSortButton.bfAnchor = anchor
            bankSortButton:ClearAllPoints()
            if full then
                bankSortButton:SetPoint("BOTTOMRIGHT", -PADDING, 10)
            else
                bankSortButton:SetPoint("RIGHT", buySlotButton,
                    "LEFT", -4, 0)
            end
        end
    end
    if sortState and sortState.kind == "bank" then
        buySlotButton:Disable()
    else
        buySlotButton:Enable()
    end
end

local function RefreshBank()
    if not bankFrame then
        bankDirty = true
        return
    end
    if InCombatLockdown() then
        pendingBankRefresh = true
        bankDirty = true
        if bankFrame:IsShown()
            and not visuallyHidden[bankFrame] then
            local hoverLink = hoveredButton
                and hoveredButton.link
            local hoverCount = hoveredButton
                and hoveredButton.bfCountValue
            for _, button in ipairs(bankButtons) do
                if button.bag and button:IsShown() then
                    UpdateButton(button, button.bag, button.slot,
                        bankSearchText, bankFilter, true)
                end
            end
            UpdateHoverCursor()
            if hoveredButton
                and hoveredButton.bfWindow == bankFrame
                and (hoveredButton.link ~= hoverLink
                    or hoveredButton.bfCountValue ~= hoverCount)
                and GameTooltip:IsShown()
                and GameTooltip:GetOwner() == hoveredButton then
                compareShownKey = nil
                ButtonOnEnter(hoveredButton)
            end
        end
        return
    end
    -- Guard hidden: a closed bank window is never redrawn;
    -- bankDirty makes the next open redraw it.
    if not bankFrame:IsShown()
        or visuallyHidden[bankFrame] then return end

    local slots, total, slotsSig = CollectSlots(BankBagIds())
    if not bankDirty and #bankButtons > 0
        and slotsSig == bankFrame.bfSlotsSig then
        -- Duplicate open calls (OnShow + BANKFRAME_OPENED
        -- handler) only re-check the light visuals.
        RefreshDimming(bankFrame, bankButtons, bankSearchText,
            bankFilter, true)
        RefreshCooldowns(bankFrame, bankButtons)
        UpdateBankBagButtons()
        return
    end
    local hoverLink = hoveredButton and hoveredButton.link
    local hoverCount = hoveredButton
        and hoveredButton.bfCountValue
    local cols = total <= 40 and 8 or 12
    local width, free = LayoutGrid(bankFrame, bankButtons, slots,
        slotsSig, bankSearchText, BANK_HEADER_HEIGHT, cols,
        bankFilter)
    bankFrame.bfSlotsSig = slotsSig
    local searchWidth = width - PADDING * 2 - 24
    if bankSearchBox:GetWidth() ~= searchWidth then
        bankSearchBox:SetWidth(searchWidth)
    end
    LayoutFilterButtons(bankFilter, width)

    local footer = "|TInterface\\AddOns\\BagForever\\media\\slots:14:14|t "
        .. "|cffaaaaaa" .. free .. "/" .. total .. " free slots|r"
    if bankFrame.bfFooterText ~= footer then
        bankFrame.bfFooterText = footer
        bankFooterText:SetText(footer)
    end
    UpdateBankBagButtons()
    bankDirty = false
    pendingBankRefresh = false
    UpdateHoverCursor()
    if hoveredButton and hoveredButton.bfWindow == bankFrame
        and (hoveredButton.link ~= hoverLink
            or hoveredButton.bfCountValue ~= hoverCount)
        and WindowIsOpen(bankFrame) and GameTooltip:IsShown()
        and GameTooltip:GetOwner() == hoveredButton then
        compareShownKey = nil
        ButtonOnEnter(hoveredButton)
    end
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
    if sortState then
        Print("Wait for Sort to finish first.")
        return
    end
    if (SpellIsTargeting and SpellIsTargeting())
        or (InRepairMode and InRepairMode())
        or CursorHasItem() then
        -- Selling on a timer while a spell/repair cursor
        -- is waiting, or with an item held, could complete
        -- the targeting, sell/swap the held item, or hit
        -- the blocked-action popup.
        Print("Put the cursor item down / finish "
            .. "targeting first.")
        return
    end
    wipe(sellQueue)
    for bag = 0, 4 do
        local size = GetContainerNumSlots(bag) or 0
        for slot = 1, size do
            local _, _, locked, _, _, _, link =
                GetContainerItemInfo(bag, slot)
            local _, quality, _, _, _, sellPrice =
                GetCachedItemInfo(link)
            -- Grey but unsellable (no vendor price, e.g. a
            -- grey quest item) would only draw a merchant
            -- error per item; skip it.
            if quality == 0 and not locked
                and sellPrice and sellPrice > 0 then
                sellQueue[#sellQueue + 1] = { bag = bag, slot = slot }
            end
        end
    end
    if #sellQueue == 0 then
        Print("No grey items to sell.")
    else
        Print("Selling " .. #sellQueue .. " grey item(s)...")
        sellTimer = 0
        ScheduleDisplayWork()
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
    local name, itemQuality, itemType, itemSubType, equipLoc,
        _, _, _, stackCount = GetCachedItemInfo(link)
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
        category = ItemCategory(quality, itemType, itemSubType,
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
    -- Footer buttons are plain frames now, so re-enabling
    -- them is safe even when the sort stops at combat start.
    if sortButton then sortButton:Enable() end
    if bankSortButton then bankSortButton:Enable() end
    if junkButton then junkButton:Enable() end
    if buySlotButton then buySlotButton:Enable() end
    if UpdateLoaderWatch then UpdateLoaderWatch() end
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
    if GetDB().useDefault then
        Print("BagForever is disabled (default bags on). "
            .. "/bagforever default to switch back.")
        return
    end
    if (SpellIsTargeting and SpellIsTargeting())
        or (InRepairMode and InRepairMode())
        or CursorHasItem() then
        Print("Put the cursor item down / finish "
            .. "targeting first.")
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
    ScheduleDisplayWork()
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
    if (SpellIsTargeting and SpellIsTargeting())
        or (InRepairMode and InRepairMode()) then
        -- PickupContainerItem would lose the targeting /
        -- repair cursor (and can be blocked while a spell
        -- targets an item).
        StopSort("Sort stopped: cursor is busy.")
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
                            -- Merge the smaller stack into
                            -- the larger one.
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

    -- phase 2: order items, empty slots at the end.
    -- Each slot in bag order takes the first remaining
    -- item its bag accepts (specialized bags only take
    -- matching families), so items a specialized bag
    -- cannot hold fall through to later slots.
    local items = {}
    for _, entry in ipairs(entries) do
        if entry.item then
            items[#items + 1] = entry.item
        end
    end
    table.sort(items, SortLess)

    local desired = {}
    local placed = {}
    for i, entry in ipairs(entries) do
        for _, item in ipairs(items) do
            if not placed[item]
                and BagAccepts(bagTypes[entry.bag], item) then
                desired[i] = item
                placed[item] = true
                break
            end
        end
    end

    local sorted = true
    local lockedWait = false
    for i = 1, #entries do
        local entry = entries[i]
        local want = desired[i]
        if want and not SameSortKey(entry.item, want) then
            sorted = false
            if entry.locked then
                lockedWait = true
            else
                -- The wanted item may sit in a later slot
                -- (or one a specialized bag kept it out
                -- of), so search every slot that is not
                -- already correct.
                for j = 1, #entries do
                    local other = entries[j]
                    if j ~= i and other.item
                        and not SameSortKey(other.item, desired[j])
                        and SameSortKey(other.item, want)
                        and BagAccepts(bagTypes[entry.bag], other.item)
                        and (not entry.item
                            or BagAccepts(bagTypes[other.bag],
                                entry.item)) then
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
        elseif not want and entry.item then
            -- A slot meant to end empty still holds an
            -- item that a later slot wants; that slot's
            -- swap above moves it. Only report unsorted
            -- here.
            sorted = false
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

local function SellTick()
    if #sellQueue == 0 then return end
    if InCombatLockdown() then
        -- Stop, do not pause-and-resume after combat.
        wipe(sellQueue)
        Print("Sell junk stopped: entered combat.")
        return
    end
    if (SpellIsTargeting and SpellIsTargeting())
        or (InRepairMode and InRepairMode())
        or CursorHasItem() then
        wipe(sellQueue)
        Print("Sell junk stopped: cursor is busy.")
        return
    end
    if GetTime() < sellTimer then return end
    sellTimer = GetTime() + 0.15
    if not (MerchantFrame and MerchantFrame:IsShown()) then
        wipe(sellQueue)
        return
    end
    local entry = table.remove(sellQueue, 1)
    -- re-check: the slot may have changed since queueing
    local _, _, locked, _, _, _, link =
        GetContainerItemInfo(entry.bag, entry.slot)
    local _, quality, _, _, _, sellPrice =
        GetCachedItemInfo(link)
    if quality == 0 and not locked
        and sellPrice and sellPrice > 0 then
        UseContainerItem(entry.bag, entry.slot)
    end
end

-- ITEM_LOCK_CHANGED for one slot: update just that slot
-- (found through the layout's bag:slot map), or coalesce
-- a dimming pass when the event does not name a slot in
-- this window. Closed windows do nothing; the next open
-- re-reads locked state.
local function HandleLockChanged(window, store, bag, slot,
        text, filter)
    if not WindowIsOpen(window) then return end
    local button = bag and slot and window.bfButtonMap
        and window.bfButtonMap[bag .. ":" .. slot]
    if button then
        UpdateButton(button, bag, slot, text, filter, true)
        UpdateHoverCursor()
    else
        scheduledLockDim = true
        ScheduleDisplayWork()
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
    -- Save the anchor like the Bags window: GetLeft/GetBottom
    -- are screen coordinates, and feeding them back as
    -- SetPoint offsets shifts the window by its scale on
    -- every save/restore cycle when scale is not 1.
    local db = GetDB()
    local point, _, relativePoint, x, y = bankFrame:GetPoint()
    db.bankPoint, db.bankRelPoint = point, relativePoint
    db.bankX, db.bankY = x, y
end

local function RestoreBankPosition()
    local db = GetDB()
    bankFrame:ClearAllPoints()
    if db.bankPoint and db.bankRelPoint then
        bankFrame:SetPoint(db.bankPoint, UIParent, db.bankRelPoint,
            db.bankX or 0, db.bankY or 0)
    elseif db.bankPoint then
        -- Legacy save (screen coordinates, pre-1.5.1): one
        -- restore as before; the next drag re-saves anchored.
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
    if not frame then return end
    if GetDB().useDefault then
        -- Slash toggle while default bags are on must not
        -- flip bagsOpen behind the really-hidden frame.
        Print("Default game bags are enabled. "
            .. "/bagforever default to switch back.")
        return
    end
    -- Stock toggle semantics, from what is actually on
    -- screen, not only from the bagsOpen flag: if the flag
    -- and the frame ever desync (external hide, alpha-0
    -- closed state left behind by the config/separate
    -- relayout), B must open the bags the player cannot
    -- see instead of "closing" them again, and close a
    -- window that is visibly open. The one exception is an
    -- open queued for combat end in default mode, where B
    -- cancels the queue like before.
    local visiblyOpen = frame:IsShown()
        and not visuallyHidden[frame]
        and frame:GetAlpha() > 0
    local queuedOpen = bagsOpen and pendingShow[frame]
        and InCombatLockdown() and not CombatOpenEnabled()
    if PlaySound then
        PlaySound((visiblyOpen or queuedOpen)
            and "igBackPackClose" or "igBackPackOpen")
    end
    if visiblyOpen or queuedOpen then
        HideWindow(frame)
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

-- Secure bag-key toggle (1.5.29). The bag keys
-- (OPENALLBAGS / TOGGLEBACKPACK / TOGGLEBAG1-4, whatever
-- the player bound them to) get override bindings to this
-- button while combat-open mode is on and BagForever owns
-- the bags, so pressing B already in combat flips the
-- secure layer in the secure environment and the preset
-- overlays are clickable immediately -- health/mana
-- potions, flasks, elixirs and transform items usable
-- with right-click like the stock bags. Out of combat it
-- behaves exactly like the old Toggle path. Clean mode
-- and default-bags mode clear the overrides and keep the
-- stock key path (clean mode opening in combat still
-- waits for combat end, by design).
local function SecureTogglePostClick()
    if not frame or GetDB().useDefault then return end
    local layerShown = secureLayer and secureLayer:IsShown()
    if PlaySound then
        PlaySound(layerShown and "igBackPackOpen"
            or "igBackPackClose")
    end
    if layerShown then
        ShowWindow(frame)
        if not InCombatLockdown() then
            SyncRightClickContexts()
        end
        Refresh()
    else
        HideWindow(frame)
        if sortState and sortState.kind == "bags" then
            StopSort("Sort stopped.")
        end
    end
end

local function EnsureSecureToggle()
    if secureToggle then return secureToggle end
    if InCombatLockdown() then return nil end
    local layer = EnsureSecureLayer()
    if not layer then return nil end
    secureToggle = CreateFrame("Button",
        "BagForeverSecureToggle", UIParent,
        "SecureHandlerClickTemplate")
    secureToggle:SetWidth(1)
    secureToggle:SetHeight(1)
    secureToggle:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    secureToggle:SetAlpha(0)
    secureToggle:EnableMouse(false)
    secureToggle:RegisterForClicks("AnyUp")
    secureToggle:SetFrameRef("layer", layer)
    secureToggle:SetAttribute("_onclick", [[
        local layer = self:GetFrameRef("layer")
        if layer then
            if layer:IsShown() then
                layer:Hide()
            else
                layer:Show()
            end
        end
    ]])
    secureToggle:SetScript("PostClick", SecureTogglePostClick)
    return secureToggle
end

ApplySecureToggleBindings = function()
    -- Binding changes are protected in combat from
    -- insecure code; settle them when combat ends.
    if InCombatLockdown() then
        DeferOrRun(ApplySecureToggleBindings,
            "secureToggleBindings")
        return
    end
    local toggle = EnsureSecureToggle()
    if not toggle then return end
    ClearOverrideBindings(toggle)
    if GetDB().useDefault or not CombatOpenEnabled() then
        return
    end
    local seen = {}
    for _, action in ipairs({ "OPENALLBAGS",
        "TOGGLEBACKPACK", "TOGGLEBAG1", "TOGGLEBAG2",
        "TOGGLEBAG3", "TOGGLEBAG4" }) do
        for _, key in ipairs({ GetBindingKey(action) }) do
            if key and not seen[key] then
                seen[key] = true
                SetOverrideBindingClick(toggle, false, key,
                    "BagForeverSecureToggle")
            end
        end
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

local function CreateSearchBox(parent, onChanged, topY)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetHeight(20)
    box:SetPoint("TOPLEFT", PADDING + 6, topY or -86)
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
        local text = self:GetText()
        if text == "" then
            if clear:IsShown() then clear:Hide() end
        elseif not clear:IsShown() then
            clear:Show()
        end
        -- Same text (programmatic SetText, clear button,
        -- Esc on an already-empty box) changes no dimming.
        local lower = text:lower()
        if box.bfLastText == lower then return end
        box.bfLastText = lower
        onChanged(lower)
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
-- Category rows: on the Bank they sit at the very top of
-- the window, above the title and search box (quality
-- first, item type below it). On the Bags the same two
-- rows live inside the Bag Settings menu
-- instead -- see BagConfig.CreateMenu -- so the Bags
-- window top is just title + search.
local FILTER_ROW_Y = { quality = -8, category = -30 }

local function UpdateFilterButtons(filter)
    if not filter.buttons then return end
    for _, group in ipairs({ "quality", "category" }) do
        for _, button in ipairs(filter.buttons[group]) do
            local selected = filter[group] == button.filterValue
            if button.bfFilterSelected ~= selected then
                button.bfFilterSelected = selected
                if selected then
                    button:SetBackdropBorderColor(1, 0.82, 0, 1)
                    button:SetBackdropColor(0.25, 0.2, 0.05, 1)
                    if button.iconTex then
                        button.iconTex:SetAlpha(1)
                    end
                else
                    button:SetBackdropBorderColor(
                        0.35, 0.35, 0.35, 1)
                    button:SetBackdropColor(0.08, 0.08, 0.08, 1)
                    if button.iconTex then
                        button.iconTex:SetAlpha(0.45)
                    end
                end
            end
        end
    end
end

-- Stretch the filter rows to the window width (called from
-- Refresh; skipped while the width is unchanged).
LayoutFilterButtons = function(filter, width)
    if not filter.buttons or filter.bfFixedLayout then return end
    if filter.bfLayoutWidth == width then return end
    filter.bfLayoutWidth = width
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

-- Two compact toggle rows: quality on top, type below.
-- Clicking the active filter (or All) clears it. Without
-- options the rows stretch across the window top (Bank,
-- laid out by LayoutFilterButtons on refresh). With
-- options.fixedWidth the rows are placed once, at that
-- width, inside the given panel (the Bags rows inside
-- the Bag Settings menu): options.mouseWindow is the
-- window whose open state gates their mouse, and
-- options.rowY / options.x place them in the panel.
local function CreateFilterButtons(parent, filter, onChanged, options)
    options = options or {}
    local mouseWindow = options.mouseWindow or parent
    if options.fixedWidth then filter.bfFixedLayout = true end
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
            if options.fixedWidth then
                -- Explicitly above the Bag Settings panel
                -- (HIGH level 10), like every other menu
                -- row: inherited layering left menu rows
                -- unclickable before (see RaiseRow).
                button:SetFrameStrata("HIGH")
                button:SetFrameLevel(20)
                local buttonWidth = (options.fixedWidth
                    - (options.x or PADDING) * 2 - 5 * 4) / 6
                button:SetWidth(buttonWidth)
                button:SetPoint("TOPLEFT", parent, "TOPLEFT",
                    (options.x or PADDING)
                        + (i - 1) * (buttonWidth + 4),
                    options.rowY[group.key])
            end
            RegisterMouseControl(mouseWindow, button)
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
                if not WindowIsOpen(mouseWindow) then return end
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


-- Dragging a window. The window is a plain frame (the
-- secure slot buttons are UIParent overlays, not children),
-- so it moves directly with StartMoving in or out of
-- combat, like Healium's frames -- no ghost outline and no
-- waiting for combat to end. The drag starts on
-- OnMouseDown (see CreateDragHandle), not only on
-- OnDragStart, so it tracks from the first pixel and does
-- not depend on the client's drag threshold/recognition;
-- OnDragStart remains as a fallback for drags starting on
-- the window/scroll frame, and the guards below make the
-- duplicate events harmless. On drop the position saves
-- immediately; out of combat the secure overlays re-seat
-- over the slots at once, in combat the window is marked
-- overlaysStale (overlays faded at the old positions,
-- below Healium) and they catch up on PLAYER_REGEN_ENABLED.
-- dragDirectSave lets the loader finish a drag whose
-- mouse-up was lost (window closed mid-drag, handle mouse
-- disabled) instead of leaving the window stuck to the
-- cursor.
local dragDirectWindow
local dragDirectSave

local function StartWindowDrag(window, save)
    if not WindowIsOpen(window) then return end
    if dragDirectWindow == window then return end
    dragDirectWindow, dragDirectSave = window, save
    -- The loader OnUpdate (lost mouse-up watchdog) only
    -- runs while a drag is actually in progress.
    ScheduleDisplayWork()
    window:StartMoving()
end

local function StopWindowDrag(window, save)
    if dragDirectWindow ~= window then return end
    dragDirectWindow, dragDirectSave = nil, nil
    window:StopMovingOrSizing()
    if save then save() end
    if InCombatLockdown() then
        overlaysStale[window] = true
    end
    SyncSecureOverlays(window)
    ScheduleDisplayWork()
end

-- Plain drag handle over the title bar. It is a registered
-- mouse control, so its mouse toggles with the open state
-- immediately, in or out of combat, and a closed alpha-0
-- window still eats no clicks. It stops short of the close
-- button so that stays clickable.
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
local function CreateDragHandle(window, save, topY)
    local handle = CreateFrame("Frame", nil, window)
    -- The drag strip follows the title bar. On the Bank it
    -- sits below the category rows at the top so it never
    -- covers the filter buttons; on the Bags (categories
    -- inside Bag Settings) it is at the very top.
    handle:SetPoint("TOPLEFT", 0, topY or -48)
    handle:SetPoint("TOPRIGHT", -34, topY or -48)
    handle:SetHeight(36)
    handle:SetFrameStrata("MEDIUM")
    handle:SetFrameLevel(70)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    RegisterMouseControl(window, handle)
    window.bfDragHandle = handle
    -- Start on mouse-down, not only OnDragStart: the window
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

-- Scrollable grid area inside a window. Plain slot buttons
-- live in the scroll child; scrolling is mouse wheel or the
-- template scrollbar. Scrolling is blocked in combat: the
-- plain slots would slide away from their secure overlays,
-- whose positions cannot be re-synced under lockdown.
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
    -- The template scrollbar would SetVerticalScroll on
    -- drag/click, sliding the plain slots away from their
    -- secure overlays. Guard its OnValueChanged (thumb drag
    -- and arrow buttons both go through it) and only scroll
    -- out of combat, re-seating the overlays afterwards.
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
        local resettingScrollBar = false
        scrollBar:SetScript("OnValueChanged", function(self, value)
            if resettingScrollBar then return end
            if InCombatLockdown() or not WindowIsOpen(window) then
                -- Scrolling is blocked in combat (plain slots
                -- must not slide away from their overlays);
                -- snap the thumb back instead of leaving it
                -- desynced from the grid until the next scroll.
                resettingScrollBar = true
                self:SetValue(scroll:GetVerticalScroll())
                resettingScrollBar = false
                return
            end
            scroll:SetVerticalScroll(value)
            SyncSecureOverlays(window)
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
        SyncSecureOverlays(window)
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
-- combat-open mode during combat. BACKGROUND is below LOW at
-- any frame level, so Healium now always renders and clicks
-- above the bags/bank, open or closed, in or out of combat.
-- Tradeoff: where the bags overlap other LOW/MEDIUM UI
-- (action bars, chat, character/merchant panels) that UI
-- draws above the bags instead of the other way round;
-- drag the bags clear of it. Set once at creation, before
-- any child exists, so children inherit the low strata; the
-- secure overlays match it (BACKGROUND, level 100/110) for
-- the same reason.
local function ApplyWindowLayering(window)
    window:SetFrameStrata("BACKGROUND")
    window:SetFrameLevel(1)
    window:SetToplevel(false)
end

-- WoW Forever style skin: near-black brown window with a thin
-- dark-gold edge instead of the classic stone dialog art,
-- with a centered gold title.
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

local function CreateTitleBar(window, text, iconPath, withVersion, cropIcon, onIconClick, topOffset)
    if onIconClick then
        -- Bags: the backpack image at the top-left opens
        -- Bag Settings. Only the circular ring around it
        -- was removed in 1.5.26 at the player's request;
        -- the bag image itself stays, with no ring over
        -- it, and keeps the same free-slots tooltip.
        local settings = CreateFrame("Button", nil, window)
        settings:SetWidth(34)
        settings:SetHeight(34)
        settings:SetPoint("TOPLEFT", 6, -51 + (topOffset or 0))
        settings:SetNormalTexture(iconPath)
        settings:SetPushedTexture(iconPath)
        settings:SetHighlightTexture(
            "Interface\\Buttons\\ButtonHilight-Square", "ADD")
        if cropIcon then
            settings:GetNormalTexture():SetTexCoord(
                0.08, 0.92, 0.08, 0.92)
            settings:GetPushedTexture():SetTexCoord(
                0.08, 0.92, 0.08, 0.92)
        end
        -- Above the MEDIUM drag handle (level 70) so the
        -- button itself takes the click.
        settings:SetFrameStrata("MEDIUM")
        settings:SetFrameLevel(71)
        RegisterMouseControl(window, settings)
        settings:SetScript("OnClick", function()
            if WindowIsOpen(window) then onIconClick() end
        end)
        settings:SetScript("OnEnter", function(self)
            if not WindowIsOpen(window) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Bags (B)")
            local free, total = BagConfig.TotalFreeSlots()
            GameTooltip:AddLine(free .. "/" .. total
                .. " free slots", 1, 1, 1)
            if bagsFilter.quality ~= nil
                or bagsFilter.category ~= nil then
                -- The category rows live in the menu now, so
                -- say here when one is dimming the grid.
                GameTooltip:AddLine(
                    "Category filter active", 1, 0.82, 0)
            end
            GameTooltip:AddLine(
                "<Click to view Bag Settings>", 0, 1, 0)
            GameTooltip:Show()
        end)
        settings:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    else
        -- Bank: circular gold FontAwesome university glyph
        -- inside the minimap tracking ring, like the
        -- Forever header. No click, but hovering it lights
        -- the main bank container's slots blue (the bank
        -- bags light from the bag row below), with its
        -- free slots in the tooltip, like the bag bar.
        local iconFrame = CreateFrame("Frame", nil, window)
        iconFrame:EnableMouse(true)
        -- Above the MEDIUM drag handle (level 70) so the
        -- hover reaches the icon, like the Bags settings
        -- image; registered as a mouse control so a
        -- closed bank window never eats clicks there.
        iconFrame:SetFrameStrata("MEDIUM")
        iconFrame:SetFrameLevel(71)
        RegisterMouseControl(window, iconFrame)
        iconFrame:SetScript("OnEnter", function(self)
            if not WindowIsOpen(window) then return end
            BagConfig.SetHighlightBag(-1)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Bank")
            local free, total = BagConfig.FreeSlots(-1)
            if total > 0 then
                GameTooltip:AddLine(free .. "/" .. total
                    .. " free slots", 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        iconFrame:SetScript("OnLeave", function()
            BagConfig.ClearHighlightBag(-1)
            GameTooltip:Hide()
        end)
        iconFrame:SetWidth(34)
        iconFrame:SetHeight(34)
        iconFrame:SetPoint("TOPLEFT", 6, -51 + (topOffset or 0))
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
    end
    local title = window:CreateFontString(nil, "OVERLAY",
        "GameFontNormalLarge")
    title:SetPoint("TOP", window, "TOP", 0, -56 + (topOffset or 0))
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
local function CreateCloseButton(window, onClick, topY)
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetWidth(24)
    close:SetHeight(24)
    close:SetPoint("TOPRIGHT", -6, topY or -50)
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


-- Bag Settings menu: one compact panel holding the
-- Categories quality/type filter rows (they used to sit
-- on top of the Bags window) and the Convert to
-- separate/combined bags row. The Organization bag list
-- and Assign to bag / Ignore this bag panels were
-- removed in 1.5.24 at the player's request -- they
-- would not mark in game -- so Categories and Convert
-- are all that is left. Plain frames only (no secure
-- actions), parented to the Bags window so it
-- fades/hides with it, but in the HIGH strata so it
-- draws and clicks above the secure slot overlays
-- (BACKGROUND), the scroll frame and any LOW/MEDIUM
-- frame it covers while it is open. Every row is a
-- registered mouse control, and showing the menu
-- explicitly re-enables mouse on the menu, its panel
-- and every control in it instead of trusting the
-- window's cached open state, so a closed alpha-0
-- window still eats no clicks.
function BagConfig.EnableMenuMouse()
    if not configMenu or not configMenu:IsShown() then
        return
    end
    configMenu:EnableMouse(true)
    for _, panel in ipairs(BagConfig.menuPanels) do
        panel:EnableMouse(true)
    end
    if BagConfig.convertRow then
        BagConfig.convertRow:EnableMouse(true)
    end
    if bagsFilter.buttons then
        for _, group in ipairs({ "quality", "category" }) do
            for _, button in ipairs(
                    bagsFilter.buttons[group] or {}) do
                button:EnableMouse(true)
            end
        end
    end
end

function BagConfig.RefreshMenu()
    if not configMenu then return end
    if configMenu:IsShown() then
        BagConfig.EnableMenuMouse()
    end
    if BagConfig.convertRow then
        local separate = BagConfig.IsSeparateBags()
        BagConfig.convertRow.label:SetText(separate
            and "Convert to combined bags"
            or "Convert to separate bags")
        if separate then
            BagConfig.convertRow.check:Show()
        else
            BagConfig.convertRow.check:Hide()
        end
    end
end

-- Toggle combined <-> separate bag panels (see
-- BagConfig.IsSeparateBags). Plain display state only:
-- no item moves, and the structural relayout defers to
-- combat end through Refresh like every other layout
-- change, so toggling in combat is safe.
function BagConfig.ToggleSeparateBags()
    if GetDB().useDefault then
        Print("Default game bags are enabled. "
            .. "/bagforever default to switch back.")
        return
    end
    local separate = not BagConfig.IsSeparateBags()
    BagConfig.SetSeparateBags(separate)
    bagsDirty = true
    if frame and bagsOpen then Refresh() end
    BagConfig.RefreshMenu()
    Print(separate
        and "Separate bags ON: one panel per bag. "
            .. "Convert back in Bag Settings."
        or "Combined bags ON: one grid for every bag.")
end

function BagConfig.ToggleMenu()
    if not frame or not configMenu then return end
    if GetDB().useDefault then
        Print("Default game bags are enabled. "
            .. "/bagforever default to switch back.")
        return
    end
    if not bagsOpen then
        ShowWindow(frame)
        Refresh()
        configMenu:Show()
    elseif configMenu:IsShown() then
        configMenu:Hide()
        BagConfig.ClearHighlightRange(0, 4)
        return
    else
        configMenu:Show()
    end
    BagConfig.RefreshMenu()
end

function BagConfig.CreateMenu(window)
    -- The panel must be a child of configMenu (created
    -- below, before Panel is first called), not of the
    -- Bags window: as window children they showed on
    -- every bag open (B key) even while configMenu was
    -- hidden, because hiding an empty parent frame hid
    -- nothing. As configMenu children they only appear
    -- when the title bag image (or /bagforever
    -- config) shows the menu.
    local function Panel(width, height)
        local panel = CreateFrame("Frame", nil, configMenu)
        panel:SetWidth(width)
        panel:SetHeight(height)
        panel:SetFrameStrata("HIGH")
        panel:SetFrameLevel(10)
        panel:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        panel:SetBackdropColor(0.02, 0.03, 0.08, 0.97)
        panel:SetBackdropBorderColor(0.48, 0.38, 0.19, 1)
        panel:EnableMouse(true)
        RegisterMouseControl(window, panel)
        BagConfig.menuPanels[#BagConfig.menuPanels + 1] = panel
        return panel
    end
    local function Heading(parent, text, y)
        local label = parent:CreateFontString(nil, "OVERLAY",
            "GameFontNormal")
        label:SetPoint("TOPLEFT", 10, y)
        label:SetTextColor(1, 0.82, 0)
        label:SetText(text)
        return label
    end

    -- Every clickable menu row sits explicitly above the
    -- panel (HIGH, level 10): relying on inherited
    -- strata/level left menu rows unclickable in game
    -- before, so do not leave row layering to defaults.
    local function RaiseRow(row)
        row:SetFrameStrata("HIGH")
        row:SetFrameLevel(20)
        row:EnableMouse(true)
        row:RegisterForClicks("LeftButtonUp")
    end

    configMenu = CreateFrame("Frame", nil, window)
    configMenu:SetWidth(342)
    configMenu:SetHeight(126)
    configMenu:SetPoint("TOPLEFT", window, "TOPLEFT", 8, -72)
    configMenu:SetFrameStrata("HIGH")
    configMenu:SetFrameLevel(5)
    -- Mouse on the menu itself too, so clicks on the gaps
    -- land on the menu instead of the slot behind it. It
    -- is a registered mouse control and is hidden
    -- whenever the bags close, so a closed window still
    -- eats no clicks.
    configMenu:EnableMouse(true)
    RegisterMouseControl(window, configMenu)
    configMenu:Hide()

    -- One compact panel: the Categories quality/type
    -- filter rows on top and the Convert row below them.
    -- (The Organization bag list and Assign to bag /
    -- Ignore this bag panels that used to sit above
    -- Categories were removed in 1.5.24.)
    local panel = Panel(342, 126)
    panel:SetPoint("TOPLEFT", configMenu, "TOPLEFT", 0, 0)
    Heading(panel, "Categories", -8)
    CreateFilterButtons(panel, bagsFilter, function()
        RefreshDimming(frame, buttons, searchText, bagsFilter)
    end, {
        mouseWindow = window,
        fixedWidth = 342,
        x = 10,
        rowY = { quality = -30, category = -52 },
    })

    -- "Convert to separate bags": toggles one titled
    -- panel per bag instead of the combined grid (and
    -- back, relabelled "Convert to combined bags").
    local convert = CreateFrame("Button", nil, panel)
    convert:SetWidth(322)
    convert:SetHeight(34)
    convert:SetPoint("TOPLEFT", 10, -80)
    convert:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        tile = true, tileSize = 16,
    })
    convert:SetBackdropColor(0.02, 0.03, 0.08, 0.95)
    RaiseRow(convert)
    RegisterMouseControl(window, convert)
    local convertBox = convert:CreateTexture(nil, "ARTWORK")
    convertBox:SetWidth(20)
    convertBox:SetHeight(20)
    convertBox:SetPoint("LEFT", 0, 0)
    convertBox:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    local convertCheck = convert:CreateTexture(nil, "OVERLAY")
    convertCheck:SetWidth(20)
    convertCheck:SetHeight(20)
    convertCheck:SetPoint("LEFT", 0, 0)
    convertCheck:SetTexture(
        "Interface\\Buttons\\UI-CheckBox-Check")
    convertCheck:Hide()
    convert.check = convertCheck
    local convertLabel = convert:CreateFontString(nil,
        "OVERLAY", "GameFontNormal")
    convertLabel:SetPoint("LEFT", 24, 0)
    convertLabel:SetWidth(290)
    convertLabel:SetJustifyH("LEFT")
    convert.label = convertLabel
    convert:SetScript("OnEnter", function(self)
        if not WindowIsOpen(window) then return end
        convert:SetBackdropColor(0.45, 0.36, 0.08, 0.55)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if BagConfig.IsSeparateBags() then
            GameTooltip:SetText("Convert to combined bags")
            GameTooltip:AddLine(
                "Show every bag in one combined grid.",
                1, 1, 1, true)
        else
            GameTooltip:SetText("Convert to separate bags")
            GameTooltip:AddLine(
                "Show one panel per bag: Backpack, "
                .. "Bag 1-4.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    convert:SetScript("OnLeave", function()
        convert:SetBackdropColor(0.02, 0.03, 0.08, 0.95)
        GameTooltip:Hide()
    end)
    convert:SetScript("OnClick", function()
        if not WindowIsOpen(window) then return end
        BagConfig.ToggleSeparateBags()
    end)
    BagConfig.convertRow = convert
    BagConfig.RefreshMenu()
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
    frame:SetScript("OnShow", function()
        Refresh()
        SyncSecureOverlays(frame)
    end)
    frame:SetScript("OnHide", function()
        if configMenu then configMenu:Hide() end
        BagConfig.ClearHighlightRange(0, 4)
        if sortState and sortState.kind == "bags" then
            StopSort("Sort stopped.")
        end
        if bagsIntentionalHide then
            bagsIntentionalHide = false
            SyncSecureOverlays(frame)
            return
        end
        if bagsFrameHidden then
            SyncSecureOverlays(frame)
            return
        end
        -- Esc (default mode, via UISpecialFrames) or an external
        -- hide: treat as closed. Reset any visual-hide state so
        -- the next open is normal, and in combat-open mode let
        -- the loader restore the always-shown frame (alpha 0)
        -- out of combat, when grid and overlays fully re-sync.
        -- In default mode it simply stays hidden.
        bagsOpen = false
        pendingShow[frame] = nil
        if searchBox then searchBox:ClearFocus() end
        if visuallyHidden[frame] then RestoreVisual(frame) end
        if CombatOpenEnabled() and not GetDB().useDefault then
            SetBagsNeedsReshow(true)
        end
        SyncSecureOverlays(frame)
    end)
    -- Esc closes Bags in default mode only; see
    -- SetBagsEscEnabled. ApplyCombatOpenMode maintains the
    -- UISpecialFrames entry from here on.

    -- Compact Bags header (title + search only): the
    -- quality/type category filters live inside the
    -- Bag Settings menu (BagConfig.CreateMenu), not on
    -- top of the window. The Bank header below keeps its
    -- filter rows on top, unchanged.
    CreateTitleBar(frame, "Bags",
        "Interface\\Icons\\INV_Misc_Bag_08", true, true,
        BagConfig.ToggleMenu, 45)
    CreateDragHandle(frame, SavePosition, -2)
    CreateCloseButton(frame, function() HideWindow(frame) end, -5)

    CreateScrollArea(frame, SavePosition)

    searchBox = CreateSearchBox(frame, function(text)
        searchText = text
        -- Typing only re-dims slots; it never re-lays-out
        -- the grid or re-seats secure overlays per keystroke.
        RefreshDimming(frame, buttons, searchText, bagsFilter)
    end, -42)
    BagConfig.CreateMenu(frame)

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
    frame:SetScript("OnEvent", function(_, event, bagID, slotID)
        -- Every event here used to run a full Refresh(),
        -- closed or not, once per event in a burst. Now:
        -- content events mark dirty and coalesce into one
        -- next-frame refresh, cooldown/lock/money take
        -- light paths, and events for other containers
        -- (bank bags) are ignored by this window.
        if event == "MERCHANT_SHOW" then
            if not GetDB().useDefault then
                ShowWindow(frame)
                Refresh()
            end
        elseif event == "MERCHANT_CLOSED" then
            -- Context/cursor settle in the loader handler;
            -- the grid itself did not change.
        elseif event == "PLAYER_MONEY" then
            scheduledMoney = true
            ScheduleDisplayWork()
        elseif event == "BAG_UPDATE_COOLDOWN" then
            scheduledCooldowns = true
            ScheduleDisplayWork()
        elseif event == "ITEM_LOCK_CHANGED" then
            if bagID == nil or (bagID >= 0 and bagID <= 4) then
                HandleLockChanged(frame, buttons, bagID, slotID,
                    searchText, bagsFilter)
            end
        elseif event == "BAG_UPDATE" then
            if bagID == nil or (bagID >= 0 and bagID <= 4) then
                bagsCountCache = nil
                ScheduleRefresh()
            end
        end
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
        -- The popup can outlive walking away from the
        -- banker; never buy outside a bank session.
        if bankOpen then PurchaseSlot() end
    end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

local function CreateBankBagButton(index)
    local button = CreateFrame("Button", nil, bankFrame)
    -- Bank bag index 1-7 is container 5-11.
    button.bfContainer = 4 + index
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
    button:SetScript("OnClick", function(self, mouseButton)
        if not self.invSlot or not WindowIsOpen(bankFrame) then
            return
        end
        if SpellIsTargeting and SpellIsTargeting() then
            return
        end
        if InRepairMode and InRepairMode() then
            if GetInventoryItemLink("player", self.invSlot)
                and RepairCursorItem then
                RepairCursorItem()
            end
            return
        end
        local shiftOnly = IsShiftKeyDown()
            and not IsControlKeyDown() and not IsAltKeyDown()
        if shiftOnly and mouseButton == "LeftButton" then
            -- Shift+left-click links/copies the bank bag,
            -- same priority as the item slots: chat first,
            -- then Auctionator Buy, then auction Browse.
            local link = GetInventoryItemLink(
                "player", self.invSlot)
            if not link then return end
            local editBox = ChatEdit_GetActiveWindow
                and ChatEdit_GetActiveWindow()
            if editBox then
                ChatEdit_InsertLink(link)
                return
            end
            local itemName = ItemName(link)
            local atrSearch = Atr_Search_Box
            if itemName and atrSearch and atrSearch.IsVisible
                and atrSearch:IsVisible() then
                atrSearch:SetText(itemName)
                if atrSearch.HighlightText then
                    atrSearch:HighlightText()
                end
                if atrSearch.SetFocus then
                    atrSearch:SetFocus()
                end
                return
            end
            local browseName = BrowseName
                or AuctionFrameBrowseName
            if itemName and browseName
                and browseName.IsVisible
                and browseName:IsVisible() then
                browseName:SetText(itemName)
                if browseName.HighlightText then
                    browseName:HighlightText()
                end
                if browseName.SetFocus then
                    browseName:SetFocus()
                end
            end
            return
        end
        -- Plain left-click picks the bag up; right-click
        -- and every other modified click are inert.
        if mouseButton == "LeftButton"
            and not IsShiftKeyDown() and not IsControlKeyDown()
            and not IsAltKeyDown() then
            PickupInventoryItem(self.invSlot)
        end
    end)
    button:SetScript("OnDragStart", function(self)
        if self.invSlot and WindowIsOpen(bankFrame)
            and not (SpellIsTargeting
                and SpellIsTargeting())
            and not (InRepairMode and InRepairMode()) then
            PickupInventoryItem(self.invSlot)
        end
    end)
    button:SetScript("OnReceiveDrag", function(self)
        if self.invSlot and WindowIsOpen(bankFrame)
            and not (SpellIsTargeting
                and SpellIsTargeting())
            and not (InRepairMode and InRepairMode()) then
            PickupInventoryItem(self.invSlot)
        end
    end)
    local function BankBagOnEnter(self)
        if not self.invSlot or not WindowIsOpen(bankFrame) then
            return
        end
        -- Same blue selected-bag slots as the bag bar:
        -- hovering a bank bag lights every slot of that
        -- bank bag in the Bank grid (empty slots too).
        -- An empty purchased slot has no container slots,
        -- so nothing lights until a bag is equipped.
        BagConfig.SetHighlightBag(self.bfContainer)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GetInventoryItemLink("player", self.invSlot) then
            GameTooltip:SetInventoryItem("player", self.invSlot)
            local free, total =
                BagConfig.FreeSlots(self.bfContainer)
            if total > 0 then
                GameTooltip:AddLine(free .. "/" .. total
                    .. " free slots", 1, 1, 1)
            end
        else
            GameTooltip:SetText("Bank bag slot")
        end
        GameTooltip:Show()
    end
    button.UpdateTooltip = BankBagOnEnter
    button:SetScript("OnEnter", BankBagOnEnter)
    button:SetScript("OnLeave", function(self)
        BagConfig.ClearHighlightBag(self.bfContainer)
        GameTooltip:Hide()
    end)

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
    bankFrame:SetScript("OnShow", function()
        RefreshBank()
        SyncSecureOverlays(bankFrame)
    end)
    bankFrame:SetScript("OnHide", function()
        BagConfig.ClearHighlightBag(-1)
        BagConfig.ClearHighlightRange(5, 11)
        if sortState and sortState.kind == "bank" then
            StopSort("Sort stopped.")
        end
        SyncSecureOverlays(bankFrame)
        if visuallyHidden[bankFrame] then RestoreVisual(bankFrame) end
        pendingShow[bankFrame] = nil
        if hoveredButton and hoveredButton.bfWindow == bankFrame then
            hoveredButton = nil
            GameTooltip:Hide()
            HideCompareTooltips()
        end
        -- closing our window (close button / Esc) ends the bank session;
        -- when the game itself closes the bank, the flag stops a loop.
        -- In default-bags mode the session belongs to the
        -- restored Blizzard bank window, so never end it here
        -- (toggling to default in combat hides this window at
        -- combat end, after the default bank is restored).
        if bankOpen and not bankClosingFromEvent
            and not GetDB().useDefault then
            if InCombatLockdown() then
                -- Esc/external hide in combat really hid the
                -- plain frame, but the session is still open
                -- and right-click would keep depositing into
                -- an invisible bank. Queue the real Hide for
                -- combat end; its OnHide then ends the
                -- session (reopening first cancels this in
                -- ShowWindow).
                pendingHide[bankFrame] = true
            else
                CloseBankFrame()
            end
        end
    end)
    bankFrame:Hide()
    -- Bank really hides; a visual hide in combat fades its
    -- secure overlays, whose mouse state settles at combat
    -- end (see SyncSecureOverlays).
    table.insert(UISpecialFrames, "BagForeverBankFrame")

    CreateTitleBar(bankFrame, "Bank",
        "Interface\\AddOns\\BagForever\\media\\bank", false)
    CreateDragHandle(bankFrame, SaveBankPosition)
    CreateCloseButton(bankFrame, function() HideWindow(bankFrame) end)

    CreateScrollArea(bankFrame, SaveBankPosition)

    bankSearchBox = CreateSearchBox(bankFrame, function(text)
        bankSearchText = text
        RefreshDimming(bankFrame, bankButtons, bankSearchText,
            bankFilter)
    end)
    CreateFilterButtons(bankFrame, bankFilter, function()
        RefreshDimming(bankFrame, bankButtons, bankSearchText,
            bankFilter)
    end)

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
    bankFrame:SetScript("OnEvent", function(_, event, bagID, slotID)
        if event == "BANKFRAME_OPENED" then
            bankOpen = true
            bankLiveCountCache = nil
            bankDirty = true
            UpdateBankCache()
            if not GetDB().useDefault then
                if SuppressDefaultBank then SuppressDefaultBank() end
                if not bagsOpen then
                    bagsOpenedForBank = true
                    ShowWindow(frame)
                end
                ShowWindow(bankFrame)
                -- OnShow already refreshed; these are the
                -- dirty-skip light path when it did, and the
                -- real refresh when the windows were already
                -- shown (combat-open alpha / already open).
                Refresh()
                RefreshBank()
            end
        elseif event == "BANKFRAME_CLOSED" then
            bankOpen = false
            bankLiveCountCache = nil
            bankClosingFromEvent = true
            HideWindow(bankFrame)
            bankClosingFromEvent = false
            if bagsOpenedForBank then
                bagsOpenedForBank = false
                HideWindow(frame)
            end
        elseif event == "BAG_UPDATE_COOLDOWN" then
            scheduledCooldowns = true
            ScheduleDisplayWork()
        elseif event == "ITEM_LOCK_CHANGED" then
            if bagID == nil or bagID == -1
                or (bagID >= 5 and bagID <= 11) then
                HandleLockChanged(bankFrame, bankButtons, bagID,
                    slotID, bankSearchText, bankFilter)
            end
        elseif event == "BAG_UPDATE" then
            -- Only bank containers can change the bank grid
            -- or its saved count cache; bag 0-4 updates
            -- (loot, deposits' bag side) used to rescan the
            -- whole bank and redraw it here too.
            if bagID == nil or bagID == -1
                or (bagID >= 5 and bagID <= 11) then
                bankLiveCountCache = nil
                if bankOpen then ScheduleBankCache() end
                ScheduleBankRefresh()
            end
        else
            -- PLAYERBANKSLOTS_CHANGED /
            -- PLAYERBANKBAGSLOTS_CHANGED: bank contents or
            -- purchased slots changed.
            bankLiveCountCache = nil
            if bankOpen then ScheduleBankCache() end
            ScheduleBankRefresh()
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
    -- Both are called from BANKFRAME_OPENED and the
    -- BankFrame OnShow hook for the same opening; the
    -- state flag makes the second call a no-op.
    local defaultBankSuppressed
    SuppressDefaultBank = function()
        if not BankFrame or defaultBankSuppressed then return end
        if InCombatLockdown() then
            DeferOrRun(SuppressDefaultBank, "suppressBank")
            return
        end
        defaultBankSuppressed = true
        BankFrame:SetAlpha(0)
        BankFrame:EnableMouse(false)
        BankFrame:ClearAllPoints()
        BankFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100)
    end
    RestoreDefaultBank = function()
        if not BankFrame or defaultBankSuppressed == false then
            return
        end
        if InCombatLockdown() then
            DeferOrRun(RestoreDefaultBank, "restoreBank")
            return
        end
        defaultBankSuppressed = false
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

    -- Hovering a bag on the bag bar shows that bag's free
    -- slots under the stock tooltip.
    local bagBarButtons = {
        { frame = MainMenuBarBackpackButton, bag = 0 },
        { frame = CharacterBag0Slot, bag = 1 },
        { frame = CharacterBag1Slot, bag = 2 },
        { frame = CharacterBag2Slot, bag = 3 },
        { frame = CharacterBag3Slot, bag = 4 },
    }
    for _, entry in ipairs(bagBarButtons) do
        local button, bag = entry.frame, entry.bag
        if button and button.HookScript then
            button:HookScript("OnEnter", function(self)
                if not UseDefault() then
                    BagConfig.SetHighlightBag(bag)
                end
                if GameTooltip:GetOwner() ~= self then return end
                local free, total = BagConfig.FreeSlots(bag)
                if total > 0 then
                    GameTooltip:AddLine(free .. "/" .. total
                        .. " free slots", 1, 1, 1)
                    GameTooltip:Show()
                end
            end)
            button:HookScript("OnLeave", function()
                BagConfig.ClearHighlightBag(bag)
            end)
        end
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
            DeferOrRun(origCloseAllBags, "closeAllBags")
        else
            origCloseAllBags()
        end
    end
end

local loader = CreateFrame("Frame")
-- The only OnUpdate in the addon, and it is not always
-- on: UpdateLoaderWatch installs it only while a drag,
-- a combat-open reshow, scheduled display work, a Sort
-- or a Sell junk queue is pending, and removes it when
-- nothing is. Scheduled refresh work is the coalescing
-- point for event bursts -- a dozen BAG_UPDATEs in one
-- frame become one refresh on the next frame -- and
-- only redraws; Sort/Sell junk ticks run here too, only
-- after the player clicks those buttons.
local function LoaderOnUpdate()
    SortTick()
    SellTick()
    if dragDirectWindow
        and not IsMouseButtonDown("LeftButton") then
        StopWindowDrag(dragDirectWindow, dragDirectSave)
    end
    -- Combat-open mode only: restore the always-shown Bags
    -- frame after an external hide, once out of combat
    -- (when grid and overlays fully re-sync). Default mode
    -- never reshows.
    if bagsNeedsReshow and frame then
        if bagsFrameHidden or not CombatOpenEnabled()
            or GetDB().useDefault or frame:IsShown() then
            -- Stale request (mode changed, frame already
            -- back): drop it so the watcher can switch off.
            SetBagsNeedsReshow(false)
        elseif not InCombatLockdown() then
            SetBagsNeedsReshow(false)
            frame:Show()
            SyncBagsWindow()
            Refresh()
        end
    end
    if scheduledBankCache then
        scheduledBankCache = false
        UpdateBankCache()
    end
    -- 1.5.28: throttle scheduled display work in
    -- combat (see lastCombatDisplayRefresh). The
    -- flags stay set while throttled, so the loader
    -- OnUpdate stays installed and the coalesced
    -- refresh runs as soon as the interval passes;
    -- the drag watchdog above is never throttled.
    local displayDue = true
    if InCombatLockdown() and (scheduledRefresh
        or scheduledBankRefresh or scheduledCooldowns
        or scheduledLockDim or scheduledMoney) then
        local now = GetTime()
        if now - lastCombatDisplayRefresh < 0.25 then
            displayDue = false
        else
            lastCombatDisplayRefresh = now
        end
    end
    if displayDue then
        local bagsRefreshed, bankRefreshed = false, false
        if scheduledRefresh then
            scheduledRefresh = false
            bagsRefreshed = bagsOpen
            Refresh()
        end
        if scheduledBankRefresh then
            scheduledBankRefresh = false
            bankRefreshed = bankFrame
                and bankFrame:IsShown()
            RefreshBank()
        end
        if scheduledCooldowns then
            scheduledCooldowns = false
            if not bagsRefreshed then
                RefreshCooldowns(frame, buttons)
            end
            if not bankRefreshed then
                RefreshCooldowns(bankFrame, bankButtons)
            end
        end
        if scheduledMoney then
            scheduledMoney = false
            if not bagsRefreshed and bagsOpen then
                UpdateBagsFooter()
            end
        end
        if scheduledLockDim then
            scheduledLockDim = false
            if not bagsRefreshed then
                RefreshDimming(frame, buttons, searchText,
                    bagsFilter, true)
            end
            if not bankRefreshed then
                RefreshDimming(bankFrame, bankButtons,
                    bankSearchText, bankFilter, true)
            end
        end
    end
    UpdateLoaderWatch()
end
UpdateLoaderWatch = function()
    if dragDirectWindow or bagsNeedsReshow or sortState
        or #sellQueue > 0
        or scheduledRefresh or scheduledBankRefresh
        or scheduledBankCache or scheduledCooldowns
        or scheduledMoney or scheduledLockDim then
        if not loader:GetScript("OnUpdate") then
            loader:SetScript("OnUpdate", LoaderOnUpdate)
        end
    else
        loader:SetScript("OnUpdate", nil)
    end
end
UpdateLoaderWatch()
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")
loader:RegisterEvent("PLAYER_REGEN_DISABLED")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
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
loader:RegisterEvent("UPDATE_BINDINGS")
loader:SetScript("OnEvent", function(_, event, ...)
    if event == "UPDATE_BINDINGS" then
        -- Player rebound a bag key: re-point the secure
        -- toggle overrides (deferred under lockdown).
        if ApplySecureToggleBindings then
            ApplySecureToggleBindings()
        end
        return
    end
    if event == "MODIFIER_STATE_CHANGED" then
        -- Fires for every modifier press/release all
        -- session; with no slot hovered there is no cursor
        -- or compare tooltip to update.
        if not hoveredButton and not cursorSetByUs then
            return
        end
        UpdateHoverCursor()
        if hoveredButton and SlotWindowIsOpen(hoveredButton) then
            ShowCompareTooltips(hoveredButton)
        else
            HideCompareTooltips()
        end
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
        -- Only the Send Mail tab is a context (see
        -- SyncRightClickContexts); derive it from the frames.
        SyncRightClickContexts()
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
        SyncSecureOverlays()
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        -- Entering combat: no protected calls here. Just drop
        -- search focus (safe) and make sure a structural refresh
        -- runs when combat ends if a window is open.
        if searchBox then searchBox:ClearFocus() end
        if bankSearchBox then bankSearchBox:ClearFocus() end
        if frame and bagsOpen then
            pendingRefresh = true
            bagsDirty = true
        end
        if bankFrame and bankFrame:IsShown()
            and not visuallyHidden[bankFrame] then
            pendingBankRefresh = true
            bankDirty = true
        end
        return
    end
    local addonName = ...
    if event == "PLAYER_REGEN_ENABLED" then
        local actions = deferredActions
        deferredActions = {}
        for _, entry in ipairs(actions) do
            entry.action()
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
        -- Re-seat secure overlays after any move/scale/open/
        -- close during combat, even for windows that did not
        -- need a structural refresh.
        SyncSecureOverlays()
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
    if ApplySecureToggleBindings then
        ApplySecureToggleBindings()
    end
    SyncRightClickContexts()
    loader:UnregisterEvent("ADDON_LOADED")
end)

SLASH_BAGFOREVER1 = "/bagforever"
SLASH_BAGFOREVER2 = "/bforever"
SlashCmdList["BAGFOREVER"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg ~= "version" and msg ~= "help" and msg ~= "debug"
        and (not frame or not bankFrame) then
        Print("still loading, try again in a moment.")
        return
    end
    if msg == "reset" then
        local db = GetDB()
        db.point, db.relativePoint, db.x, db.y, db.scale = nil, nil, nil, nil, nil
        db.bankPoint, db.bankRelPoint = nil, nil
        db.bankX, db.bankY = nil, nil
        -- Plain windows: reset applies immediately, even in
        -- combat; secure overlays re-seat at combat end.
        frame:SetScale(1)
        bankFrame:SetScale(1)
        RestorePosition()
        RestoreBankPosition()
        if InCombatLockdown() then
            overlaysStale[frame] = true
            overlaysStale[bankFrame] = true
        end
        SyncBagsWindow()
        SyncSecureOverlays()
        Print("Position reset.")
    elseif msg == "default" then
        local db = GetDB()
        db.useDefault = not db.useDefault
        bagsDirty = true
        bankDirty = true
        if db.useDefault then
            Print("Default game bags enabled. /bagforever default to switch back.")
            SetBagsEscEnabled(false)
            HideWindow(frame)
            -- Really hide the frame in default-bags mode so
            -- nothing invisible blocks clicks; in combat the
            -- real hide is deferred so the mode/overlay state
            -- settles together at combat end (alpha 0 until
            -- then, overlays faded below Healium).
            DeferOrRun(function()
                if GetDB().useDefault then
                    bagsFrameHidden = true
                    SetBagsNeedsReshow(false)
                    pendingShow[frame] = nil
                    if visuallyHidden[frame] then
                        RestoreVisual(frame)
                    end
                    bagsIntentionalHide = true
                    frame:Hide()
                end
            end, "defaultBagsHide")
            if bankOpen then
                bankClosingFromEvent = true
                HideWindow(bankFrame)
                bankClosingFromEvent = false
                if RestoreDefaultBank then RestoreDefaultBank() end
            end
            -- Clear the secure bag-key overrides too
            -- (deferred under lockdown by Apply itself).
            DeferOrRun(ApplyCombatOpenMode, "combatOpenMode")
        else
            Print("BagForever enabled on the B key and bag bar.")
            bagsFrameHidden = false
            -- Sync to the current mode: combat-open restores the
            -- always-shown closed state, default stays really
            -- hidden until opened. Deferred in combat.
            DeferOrRun(ApplyCombatOpenMode, "combatOpenMode")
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
            -- Plain windows scale immediately, even in combat;
            -- secure overlays re-seat at combat end.
            frame:SetScale(value)
            bankFrame:SetScale(value)
            if InCombatLockdown() then
                overlaysStale[frame] = true
                overlaysStale[bankFrame] = true
            end
            SyncBagsWindow()
            SyncSecureOverlays()
            Print("Scale: " .. value)
        else
            Print("Usage: /bagforever scale 0.5-2 (ex.: /bagforever scale 1.2)")
        end
    elseif msg == "debug" then
        local contexts = {}
        for name, active in pairs(rightClickContext) do
            if active then contexts[#contexts + 1] = name end
        end
        local sample = buttons[1] and buttons[1].secureOverlay
        Print("debug v" .. VERSION
            .. " tocVersion=" .. tostring(
                GetAddOnMetadata(ADDON_NAME, "Version"))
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
            .. " atrSearchVisible=" .. tostring(
                Atr_Search_Box and Atr_Search_Box.IsVisible
                and Atr_Search_Box:IsVisible() or false)
            .. " browseVisible=" .. tostring(
                BrowseName and BrowseName.IsVisible
                and BrowseName:IsVisible() or false)
            .. " type2=" .. tostring(
                sample and sample:GetAttribute("type2"))
            .. " type=" .. tostring(
                sample and sample:GetAttribute("type"))
            .. " buttons=" .. #buttons
            .. " dragHandleMouse=" .. tostring(frame
                and frame.bfDragHandle
                and frame.bfDragHandle.IsMouseEnabled
                and frame.bfDragHandle:IsMouseEnabled())
            .. " dragging=" .. tostring(dragDirectWindow ~= nil)
            .. " secureLayer=" .. tostring(secureLayer and secureLayer:IsShown())
            .. " overlaysStale=" .. tostring(
                frame and overlaysStale[frame] or false)
            .. " overlayMouse=" .. tostring(sample
                and sample.IsMouseEnabled
                and sample:IsMouseEnabled())
            .. " overlayAlpha=" .. tostring(
                sample and sample:GetAlpha())
            .. " overlayStrata=" .. tostring(
                sample and sample:GetFrameStrata())
            .. " configShown=" .. tostring(
                configMenu and configMenu:IsShown())
            .. " configMouse=" .. tostring(configMenu
                and configMenu.IsMouseEnabled
                and configMenu:IsMouseEnabled())
            .. " convertMouse=" .. tostring(
                BagConfig.convertRow
                and BagConfig.convertRow.IsMouseEnabled
                and BagConfig.convertRow:IsMouseEnabled())
            .. " convertStrata=" .. tostring(
                BagConfig.convertRow
                and BagConfig.convertRow:GetFrameStrata())
            .. " convertLevel=" .. tostring(
                BagConfig.convertRow
                and BagConfig.convertRow:GetFrameLevel())
            .. " separateBags=" .. tostring(
                BagConfig.IsSeparateBags()))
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
        DeferOrRun(ApplyCombatOpenMode, "combatOpenMode")
    elseif msg == "config" or msg == "settings" then
        BagConfig.ToggleMenu()
    elseif msg == "separate" or msg == "combined" then
        BagConfig.ToggleSeparateBags()
    elseif msg == "sort" then
        StartSort("bags")
    elseif msg == "sortbank" then
        StartSort("bank")
    elseif msg == "version" then
        Print("version " .. VERSION .. " - " .. REPO_URL)
    elseif msg == "help" then
        Print("/bagforever - toggle | config - bag settings | "
            .. "separate - separate/combined bags | "
            .. "sort - sort bags | "
            .. "sortbank - sort bank | reset - position | "
            .. "default - default bags | combatopen - open in "
            .. "combat toggle | scale 1.2 - size | "
            .. "version - version and download link | debug - diagnostics")
    else
        Toggle()
    end
end
