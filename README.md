# BagForever

A single-window bag addon for World of Warcraft 3.3.5a (WotLK,
Interface 30300), styled after the WoW Forever bag. All equipped
bags — backpack plus bags 1–4 — are shown in one "Bags" window with
a search box, instead of one window per bag, and the bank gets a
matching "Bank" window. UI text is in English.

Version: 1.5.30

## Install

1. Create a `BagForever` folder inside `Interface/AddOns/` in your
   WoW 3.3.5 folder and put `BagForever.lua`, `BagForever.toc`
   and the `media` folder inside it (keep the folder structure
   when extracting the zip), so you end up with
   `Interface/AddOns/BagForever/BagForever.toc` and
   `Interface/AddOns/BagForever/media/search.tga` (the media
   folder holds the gold FontAwesome icons: `search.tga`,
   `equip.tga`, `consum.tga`,
   `trade.tga`, `quest.tga`, `misc.tga`,
   `bank.tga`, `close.tga`, `slots.tga`, `sort.tga` and
   `sell.tga`).
2. Log in (or `/reload` if you are already in game) and make sure
   BagForever is enabled on the character select AddOns list.
3. Press **B** or click a bag on the bag bar — BagForever opens
   instead of the default bags.

## Features

- One grid with every bag slot: icon, stack count, quality-colored
  border, cooldown spiral, locked items dimmed, `!` marker on quest
  items, and empty slots in dark brown with a faint wing
  emblem watermark, WoW Forever style.
- Items are shown in a flat grid in bag order. Tall windows are
  clamped to the screen and the grid scrolls with the mouse wheel
  (the scrollbar only appears when the grid does not fit).
- **Search box** under the title of each window: type part of an item
  name and non-matching items dim out. A gold FontAwesome magnifying-glass icon in a dark inset field
  marks the box (click it to focus); the x button or Esc clears
  the search.
- **Quality and type category filters**: quality (All, Poor,
  Common, Uncommon, Rare, Epic+) and type (All, Equip,
  Consum., Trade, Quest, Misc — each with a gold
  FontAwesome icon: shield, flask, cubes, document,
  ellipsis; the icon dims when the filter is not selected).
  On the Bags window these rows live inside the Bag
  Settings menu, in its **Categories** panel, so the
  top of the Bags window is just title and search; on
  the Bank window
  they stay at the very top, above the title and search
  box. Filters combine
  with the text search — an item must match all of them to stay
  lit. Click the active filter again (or All) to clear it. The
  selected filter is outlined in gold; choices last for the
  session and are independent per window.
- Left-click / drag to move items, right-click to use — or, while
  a merchant, bank, trade, auction house or guild bank window
  is open, or on the Send Mail tab, to sell / deposit /
  withdraw / attach the item like the default bags. On the
  mail Inbox tab right-click uses/equips the item instead,
  like the default bags. At the auction house, right-click places
  the item into the create-auction slot (switching to the
  Auctions tab first if needed).
  Shift+right-click splits a stack, or on a single item
  opens the gem socketing window like the default bags
  (no sockets opens nothing; blocked in combat; works in
  the bags, the bank bags and the main bank container);
  Shift+left-click links/copies the item, stock priority:
  into chat while the chat edit box is open, otherwise
  into Auctionator's Buy search box while that tab is
  showing, or filling the auction search box with the
  item name on the Browse tab. Holding Shift while hovering an
  equippable item compares it with the equipped item(s),
  including the stat change if you equip it (green gains,
  red losses). Ctrl+left-click dresses up. These are the
  original 3.3.5 defaults: right-click (no modifier) is
  what uses/equips an item -- through the secure slot, so
  weapons swap in combat -- and Alt has no bag function:
  Alt+click, Ctrl+right-click and modifier combinations
  do nothing, exactly like the default bags. Hover for the normal
  item tooltip, with the default context cursors: the sell
  (coin bag) cursor over a sellable item at a merchant, and the
  inspect (magnifier) cursor while Ctrl is held over a
  dressable item. With the merchant repair cursor active,
  clicking a bag/bank item repairs it instead of picking
  it up or selling it, and the repair hammer cursor is
  never replaced by the sell/inspect cursor.
- **Item quantities in the tooltip**: hovering a slot in the
  Bags or Bank window appends "Bags: X", "Bank: Y" and
  "Total: Z" for that item. Bags are counted live; the bank
  count is live while the bank is open and otherwise comes
  from a per-character cache saved the last time that
  character visited the bank, so the Bank/Total lines only
  appear after the first bank visit with this version (and
  can be stale if the bank changed since).
- Dark modern frame like the WoW Forever bag: near-black brown
  window, thin dark-gold edge and centered gold title
  (circular gold FontAwesome university icon on the Bank
  window), the backpack image (no circular ring over it)
  at the top-left of the Bags title, and a gold
  FontAwesome x close button on dark red.
- **Bag Settings menu**: click the backpack image
  at the top-left of the Bags title (or
  `/bagforever config`). Opening the bags with **B** or
  the bag bar never opens this menu; only that button
  click (or the slash command) does, and clicking the
  button again closes it. The menu is one compact panel
  with the **Categories** quality/type filter rows and
  the **Convert to separate bags** row, which switches
  the Bags window from one combined grid to one titled
  panel per equipped bag (Backpack, Bag 1-4, each with
  its free/total slots), packed into side-by-side
  columns in the same window (balanced heights,
  capped by screen width);
  the row then reads **Convert to combined bags** to
  switch back. The separate/combined choice is saved
  per character, and search, filters, Sort and Sell
  junk keep working across every bag in both modes.
  Hovering the backpack image shows total free slots,
  and hovering a bag on the bag bar appends its free
  slots to the stock tooltip and highlights that bag's
  slots blue (tint plus bright blue border, empty
  slots included), like the reference photo; leaving
  the bag-bar bag clears the highlight. The Bank
  window does the same: hovering a bank bag in the
  bag row under the Bank title appends its free slots
  to the tooltip and highlights that bank bag's slots
  blue in the Bank grid, and hovering the circular
  Bank title icon highlights the main bank container's
  slots blue with its free slots in the tooltip;
  leaving either clears the highlight, and closing
  one window never clears the other window's
  highlight.
- Footer shows your gold and free/total slots, marked with a
  gold FontAwesome grid icon, plus **Sort** (merge stacks,
  then order by category, quality and name, empty slots
  last) and **Sell junk** (at a merchant, sell every grey
  item with a vendor price, one at a time) buttons with
  gold FontAwesome icons. Both stop/refuse in combat.
- Draggable windows; positions and scale are remembered per account
  (`BagForeverDB` SavedVariables). Dragging by the title bar (or
  empty grid space) moves the window itself, including during
  combat: the windows are plain frames (the secure slot buttons
  are separate UIParent overlays, not children of the window —
  the same decoupling CharForever uses for its trinket slots),
  so there is no ghost outline and no waiting for combat to
  end; the position saves on drop. The title-bar drag strip
  stays clickable above Healium while the bags are open, so
  the bags can always be dragged clear of it; it stops eating
  clicks the moment the bags close. After a move during
  combat, the secure right-click overlays re-seat over the
  slots when combat ends (see Notes); tooltips and left-click
  work at the new position right away.
  By default combat-open mode
  is on: the Bags window opens instantly even during combat.
  There is no invisible click blocker over the closed bags:
  slot hit rects shrink to nothing while closed, so
  selecting creatures and clicking Healium,
  Addon Control or a Lua error window behind the closed bags
  works normally. Esc does not close Bags in combat-open
  mode.
  `/bagforever combatopen` toggles to the clean mode instead —
  the window really hides when closed, with no invisible click
  area, and Esc closes it, but opening during combat waits
  until combat ends (see Notes).
- The Bags and Bank windows sit in the **BACKGROUND strata
  at frame level 1** and are not toplevel, below Healium and
  other unit frames (which live in the LOW strata). Healium's
  health bars and spell buttons therefore stay visible and
  clickable above the bags — open or closed, including while
  the closed bags are transparent during combat. The
  tradeoff: where the bags overlap other UI (action bars,
  chat, character or merchant panels), that UI draws above
  the bags instead of the other way round, so drag the bags
  clear of anything you need on top.
- Bags open automatically when you talk to a merchant.

## Bank

- Talking to a banker opens the **Bank** window next to your bags
  (the default Blizzard bank window is hidden). It lists the bank
  container plus every purchased bank bag in the same grid style,
  with its own search box and free/total slot count.
- Right-click moves an item between your bags and the bank;
  drag, Shift+right-click split or, on a single item,
  open its gem sockets (main bank container and bank
  bags alike), Shift+left-click copy and
  tooltips work as in the bags; Alt+click does nothing,
  like the default bank.
- The row under the search box shows your seven bank bag slots:
  drop a bag onto an empty purchased slot to equip it there,
  and Shift+left-click a bank bag to link/copy it like an
  item slot.
  Slots you have not bought yet are dark.
- **Sort** button in the bank footer sorts the bank like
  the bags Sort button.
- **"Buy slot"** button in the footer shows the price of the next
  bank bag slot and asks for confirmation before buying. It
  disappears once all seven slots are purchased.
- Closing the Bank window (close button or Esc) ends the bank
  session. Walking away from the banker closes it too, along with
  the bags if BagForever opened them for the bank.

## Slash commands

- `/bagforever` or `/bforever` — open/close the bags window
- `/bagforever config` — open/close the Bag Settings menu
- `/bagforever separate` — toggle separate bag panels / combined grid
- `/bagforever sort` — sort bags
- `/bagforever sortbank` — sort bank
- `/bagforever reset` — reset window positions and scale
- `/bagforever default` — toggle back to the default Blizzard bags
  and bank window (run again to return to BagForever)
- `/bagforever combatopen` — toggle combat-open mode (default
  on; see Notes for the tradeoff)
- `/bagforever scale 1.2` — set window scale (0.5 to 2, both windows)
- `/bagforever version` — print version and download link
- `/bagforever help` — list commands in chat

## Notes / limitations

- Uses only the 3.3.5 API (`GetContainerItemInfo`,
  `PickupContainerItem`, `GetNumBankSlots`, etc.); no modern
  `C_Container` calls.
- Item slots are two buttons each: a plain visual button in
  the window (icon, count, border, tooltip, left-click) and a
  secure button (`SecureActionButtonTemplate`) as a separate
  overlay parented to UIParent, deliberately not a child of
  or anchored into the window. Right-click item use runs
  through the secure overlay, so usable items (pets,
  consumables, quest items) do not trigger the "blocked from
  an action only available to the Blizzard UI" error, while
  the plain window itself opens, closes, drags and scales in
  combat like Healium's frames. While a merchant, bank,
  trade, auction house or guild bank window is open, or on
  the Send Mail tab (the Inbox tab is not a context), the
  secure use action is switched off and right-click instead
  performs the context action (sell, deposit/withdraw,
  attach) via `UseContainerItem`, like the default bags —
  those actions are not protected. Closing the context window
  restores secure right-click use; the context is also
  re-checked against the actual windows on hover, on
  right-click and on opening the bags, so a missed close
  event (e.g. after looting an auction pet from the mail)
  cannot leave right-click stuck in context mode and unable
  to use/learn the item.
  Secure overlays cannot be moved, shown/hidden or given
  mouse/hit rects in combat, so they are synced over the
  plain slots only out of combat and merely fade with the
  window in combat. They sit in the BACKGROUND strata (below
  Healium), like the windows. That leaves these tradeoffs:
  opening the bags in combat with the bag key (B /
  Shift+B / F8-F11, or whatever those actions are bound
  to) flips a secure layer holding the preset Bags
  overlays, so right-click use — health/mana potions,
  flasks, elixirs, transform items — works immediately
  even when the bags were closed before combat (1.5.29).
  Opening in combat by clicking the bag bar or with the
  slash command shows the plain window first and the
  secure layer catches up on the next bag-key press;
  closing or moving/scaling a
  window in combat leaves the invisible overlays
  mouse-enabled at the old slot positions until combat ends
  (Healium still wins clicks there, but a right click exactly
  on an old slot position could still use that item, and
  right-click at the window's new position waits for the
  re-sync when combat ends). Grid scrolling stays blocked in
  combat so the plain slots cannot slide away from their
  overlays mid-fight.
  `/bagforever combatopen` still chooses how the Bags window
  itself opens/closes:
  - **Clean mode (combat-open off):** the Bags window really
    shows/hides like the default bags. While closed there is
    no invisible window on screen, so selecting mobs/players,
    healing frames and other addons (e.g. Addon Control
    Panel) are never blocked, and Esc closes Bags. Opening
    during combat waits until combat ends, when layout and
    secure overlays can fully sync; closing during combat
    hides it visually at once (transparency) and really hides
    it when combat ends, so reopening in the same combat is
    instant.
  - **Default (combat-open on):** the Bags window is always
    shown internally and opening/closing only changes its
    transparency, so B, the bag bar and the close button work
    instantly in combat, with the grid already laid out.
    The bag keys also flip the secure overlay layer, so
    consumables are right-click usable in combat right
    after opening with B.
    There is no invisible click blocker: plain slot hit rects
    shrink to nothing while closed, so clicks pass through to
    creatures, Healium, Addon Control and Lua error windows
    behind the closed bags. Esc does not close Bags in
    combat-open mode (an always-shown window in
    UISpecialFrames would swallow every Esc press).
  Toggling the mode during combat applies when combat ends.
  Either way, structural grid refresh (layout, overlay
  attributes/positions) is deferred until combat ends;
  icons, counts,
  cooldowns and search/filter dimming update visually in
  combat. Text regions are hidden explicitly while the
  window is transparent, because the coin icons embedded in
  the money text ignore frame transparency and would
  otherwise stay visible on screen. The Bank window really
  shows/hides in both modes (banking does not work in combat
  anyway); its brief visual hide in combat fades its secure
  overlays, whose mouse state settles at combat end, like
  the Bags window.

- The installed version is shown next to the "Bags" title.
  BagForever sends no addon-channel traffic. Apart from
  the player-clicked Sort and Sell junk buttons, every
  item action is one stock click by the player (pick up,
  use/sell/deposit on right-click, split, socket, dress
  up), exactly like the default bags. Check
  https://github.com/grimgravy/BagForever manually for
  updates.

Right-click an equippable item in the bags to equip/swap it
(the original 3.3.5 default; Alt+click does nothing);
hold Shift while hovering to compare with the equipped
item(s), including the stat change if you equip it (green
gains, red losses). Shift+left-click copies/links the
item and Shift+right-click splits a stack or sockets a
single item; Ctrl+left-click dresses up.

- 1.5.2: fractional stat changes in the Shift comparison
  (weapon DPS) now show one decimal place, e.g.
  -67.1 Damage Per Second instead of -67.053558349609.
- 1.5.3: Shift+right-click a single item in the bags now
  opens the gem socketing window (SocketContainerItem),
  like the default bags and CharForever's equipped items.
  Stacks still split on Shift+right-click, bank slots only
  split, socketing in combat is refused with a chat
  message, and Shift+left-click copy/link plus Shift hover
  compare are unchanged.
- 1.5.4: fixed the tooltip for items in the main bank
  container showing no item name/stats (only appended
  Vendor/Auction/Disenchant price lines and the
  Bags/Bank/Total counts). SetBagItem does not work for
  the bank container (-1) in 3.3.5, so those slots now
  use SetInventoryItem with BankButtonIDToInvSlotID,
  like the default bank frame; bank bags and bags are
  unchanged, with a SetHyperlink fallback if a slot
  tooltip ever comes back empty.
- 1.5.5: Shift+right-click now opens the gem socketing
  window for bank items too -- both the bank bags (5-11,
  via SocketContainerItem) and the main bank container
  (-1, via SocketInventoryItem with
  BankButtonIDToInvSlotID, like its tooltip fix, with a
  SocketContainerItem fallback). Stacks still split on
  Shift+right-click, socketing in combat is still refused
  with a chat message, and the item is never
  used/sold/withdrawn by the click.
- 1.5.6: fixed the bank bag row at the top of the Bank
  window duplicating the first seven bank items
  instead of showing the equipped bank bags.
  BankButtonIDToInvSlotID was called with the row
  index (1-7) and boolean true; the client expects
  the bag container id (5-11) and the NUMBER 1 for
  isBag, and silently ignored the boolean, mapping
  the row onto the first main-bank item slots.
  Clicking/dragging that row also picked up those
  items instead of the bags; both are fixed.
- 1.5.7: the version in the Bags title (and in
  /bagforever version, debug and the update broadcast)
  is now hardcoded in the code instead of read from
  the .toc, so it always shows the version actually
  running -- replacing only BagForever.lua used to
  leave a stale .toc version in the title (seen as
  "Bags v1.4.21" on much newer code). /bagforever
  debug also prints tocVersion= so a stale .toc is
  visible. Replace BagForever.lua AND BagForever.toc
  (keep the media folder) and /reload.
- 1.5.8: Shift+left-click now copies the item name into
  Auctionator's Buy search box (the global Atr_Search_Box)
  while the Buy tab is showing. The old code only knew
  Blizzard's Browse box and tested IsShown(), which can
  stay true while hidden behind the Auctionator pane, so
  the name went into a hidden box and nothing visibly
  happened. Both search boxes are now tested with
  IsVisible(), Auctionator Buy takes precedence while
  visible, the name comes from a fresh container link
  (bracketed link name if GetItemInfo has not cached the
  item yet), and /bagforever debug prints
  atrSearchVisible=/browseVisible=.

- 1.5.9: shortcuts now match the original 3.3.5 defaults
  exactly. The invented Alt+left-click equip and Alt+click
  stack split are removed (Alt has no stock bag function;
  Alt+click, Ctrl+right-click and modifier combinations
  now do nothing instead of equipping, splitting, picking
  up or selling), Ctrl dress-up is Ctrl+left-click only,
  Shift hover compare is Shift only, and Shift+left-click
  uses the stock priority -- chat link first while the
  chat edit box is open, then Auctionator's Buy search,
  then the auction Browse search. Plain right-click
  remains the equip/use path through the secure slot
  (weapons swap in combat), Shift+right-click still
  splits a stack or sockets a single item (bank included),
  and every modified click is neutralised on the secure
  overlay so it can never also use/equip/sell the item.

- 1.5.10: stock behavior only. The bulk-automation
  features are removed: the "Sort" buttons (bags and
  bank) and /bagforever sort / sortbank, which moved
  many items one after another on a timer from a single
  click; the "Sell junk" button, which sold every grey
  item on a timer from a single click (and its
  /bagforever scan diagnostic); and the update notice,
  which broadcast the version to guild/party/raid over
  the addon comm channel. What remains is click-for-
  click stock behavior: one click does exactly what the
  same click does in the default bags/bank, and the
  addon takes no item action on a timer, on an event or
  on its own. Search, quality/type filters, item counts
  and tooltips are display only. Sell grey items and
  arrange bags by hand, like the default UI.

- 1.5.11: freeze audit, display only. Bag/bank events
  no longer redraw a whole window per event: bursts
  (loot, mail, bank deposits, cooldowns, locks) are
  coalesced into one next-frame refresh, a closed
  window is not redrawn at all (it refreshes on next
  open; equipping/removing a bag while closed still
  re-lays-out once so secure slot attributes stay
  correct for a combat open), and each window ignores
  events for the other window's containers. Search
  typing and filter clicks only re-dim slots instead
  of re-laying-out the grid and re-seating every
  secure overlay per keystroke; cooldown, lock and
  money events update only spirals, the one locked
  slot, or the footer. Item info, tooltip quantities,
  slot lists, layout, filter rows, footers, bank-bag
  row, text-region and mouse sweeps, and secure
  overlay position/mouse/attributes are cached and
  only rewritten when they actually change, hover no
  longer rewrites every overlay's right-click mode,
  deferred combat-end actions are coalesced by kind,
  and the single OnUpdate script only runs while a
  drag, a reshow or scheduled display work is pending
  instead of every frame. Behavior is unchanged and
  still stock click-for-click: no Sort, no Sell junk,
  no update broadcast, and the scheduled refresh only
  redraws -- it never picks up, uses, sells or moves
  an item. Replace BagForever.lua AND BagForever.toc
  (keep the media folder) and /reload.

- 1.5.12: Sort and Sell junk restored at the player's
  request (they were removed in 1.5.10; that removal was
  not wanted). The Bags footer again has Sort and
  Sell junk buttons, the Bank footer again has Sort, and
  /bagforever sort / sortbank work again, with the gold
  sort/sell icons. The 1.5.11 freeze fixes are kept:
  Sort/Sell junk ticks run through the single loader
  OnUpdate, which is enabled only while a sort or sell
  queue is active, and item info comes from the cache.
  The addon-channel update notice stays removed.
  Replace BagForever.lua AND BagForever.toc (keep the
  media folder) and /reload.

- 1.5.13: spell targeting on bag items works again,
  like the default bags. Clicking Feed Pet (or
  Disenchant, Pick Lock, an enchanting scroll, a
  poison/sharpening stone) leaves the glowing cursor
  waiting for an item; left-clicking the food/item in
  BagForever now targets that spell at the exact slot
  instead of picking the item up and losing the
  targeting, and right-clicking cancels the targeting
  without then using the item. A slight mouse move
  during that click no longer starts a drag pickup
  either. Replace BagForever.lua AND BagForever.toc
  (keep the media folder) and /reload.

- 1.5.14: spell targeting fixed properly, with no
  blocked-action popup. 1.5.13 completed Feed Pet /
  Disenchant-style targeting from addon code, which
  the client blocks as a protected action
  ("BagForever has been blocked from an action only
  available to the Blizzard UI"). Now the secure slot
  handler does it: each slot presets the secure
  target-bag/target-slot attributes, so left-clicking
  the food/item while the glowing cursor waits feeds
  the pet (or disenchants, picks the lock, applies
  the scroll/stone) at that exact slot, in combat
  too, and right-clicking cancels through the secure
  "stop" action without then using the item. Replace
  BagForever.lua AND BagForever.toc (keep the media
  folder) and /reload.

- 1.5.15: audit fixes. The merchant repair cursor now
  repairs a clicked bag/bank item instead of picking it
  up or selling it, and hovering no longer replaces the
  repair hammer with the sell/inspect cursor; Ctrl
  dress-up/inspect only applies to dressable items.
  Sort and Sell junk refuse/stop while a spell or repair
  cursor is waiting or an item is held, and Sell junk
  stops (instead of pausing and resuming) when combat
  starts. Cancelling spell targeting with right-click
  no longer leaves the slot's right-click dead for the
  rest of a combat that starts mid-click. Invisible
  secure slots left at the old position by a move/scale
  in combat no longer take insecure clicks/drags there.
  Shift+left-click links a bank bag from the bank bag
  row, tooltips refresh while hovering like the stock
  bags, the Buy slot confirmation cannot buy after
  leaving the banker, /bagforever and sort no longer
  flip state while default bags are enabled, and B / the
  bag bar play the stock backpack open/close sound.
  Sort, Sell junk, stock shortcuts and secure Feed Pet
  targeting are unchanged. Replace BagForever.lua AND
  BagForever.toc (keep the media folder) and /reload.

- 1.5.16: the quality and type category rows moved to
  the very top of the Bags and Bank windows, above the
  title and search box, like the reference photo. The
  window height, grid, Sort, Sell junk, stock shortcuts
  and secure Feed Pet targeting are unchanged. Replace
  BagForever.lua AND BagForever.toc (keep the media
  folder) and /reload.

- 1.5.17: Bag Settings (Organization) menu, like the
  reference photo. Click the backpack icon in the Bags
  title (or `/bagforever config`): Backpack / Bag 1-4 on
  the left, "Assign to bag:" (Equipment, Consumables,
  Trade Goods, Junk, Quest Items, Reagents) and "Ignore
  this bag:" (Cleanup, Sell Junk) checkboxes on the right,
  saved per character. Sort places assigned categories in
  their bag first (overflow fills the rest), Cleanup-ignored
  bags are untouched by Sort, and Sell Junk-ignored bags
  keep their grey items. Hovering the backpack icon or a
  bag-bar bag shows free slots. Category filter rows on top,
  Sort/Sell junk buttons, stock shortcuts and secure Feed
  Pet targeting are unchanged. Replace BagForever.lua AND
  BagForever.toc (keep the media folder) and /reload.
- 1.5.18: selected slots highlighted blue, like the
  reference photo. Every slot of the bag selected in the
  Organization menu (while it is open) or hovered on the
  bag bar gets a blue tint and a bright blue border,
  empty slots included; other bags stay normal. Closing
  the menu or the bags, or leaving the bag-bar bag,
  clears it. Organization assignments, category filter
  rows on top, Sort/Sell junk, stock shortcuts and secure
  Feed Pet targeting are unchanged. Replace
  BagForever.lua AND BagForever.toc (keep the media
  folder) and /reload.

- 1.5.19: the Organization menu no longer opens with
  the bags. Its panels were children of the Bags
  window instead of the hidden menu frame, so pressing
  **B** (or clicking a bag-bar bag) showed the
  Organization / Assign to bag panels every time.
  Now the menu only opens when you click the circular
  backpack icon in the Bags title (or
  `/bagforever config`), and clicking the icon again
  closes it. Assignments, blue selected-slot
  highlight, category filter rows on top, Sort/Sell
  junk, stock shortcuts and secure Feed Pet targeting
  are unchanged. Replace BagForever.lua AND
  BagForever.toc (keep the media folder) and /reload.

- 1.5.20: "Convert to separate bags" in the Bag
  Settings (Organization) menu, like the reference
  photo. The last Organization row switches the Bags
  window between one combined grid and one titled
  panel per equipped bag (Backpack, Bag 1-4, each with
  its free/total slots), saved per character;
  `/bagforever separate` toggles it too. Search,
  category filters on top, Sort/Sell junk, blue
  selected-slot highlight, stock shortcuts and secure
  Feed Pet targeting work the same in both modes, and
  the Bank window is unchanged. Replace
  BagForever.lua AND BagForever.toc (keep the media
  folder) and /reload.

- 1.5.21: **B** opens the bags again after using the
  Organization / separate-bags settings. The toggle now
  follows what is actually on screen instead of only the
  internal open flag, so if the window state ever desyncs
  (hidden or faded out while marked open) B reopens it
  instead of "closing" an invisible window; a really
  hidden window is shown again right away, even in
  combat, and a search box left holding focus behind the
  closed bags no longer eats the B key as typed text.
  Stock toggle otherwise: B and the bag bar open/close,
  Shift+B opens, and an open queued for combat end in
  default (combat-open off) mode is still cancelled by
  pressing B again. The Organization "Assign to bag"
  and "Ignore this bag" checkboxes mark again too:
  every menu row now sits explicitly above the menu
  panels, the checkboxes toggle on mouse-down with a
  hover highlight, and a marked row shows its check
  with a gold label. Replace BagForever.lua AND
  BagForever.toc (keep the media folder) and /reload.

- 1.5.22: the Bags quality/type category filters moved
  inside the Bag Settings (Organization) menu. They now
  sit in a **Categories** panel under the Assign to bag /
  Ignore this bag panels (quality row on top, type row
  below, same gold icons and gold selected outline), and
  the top of the Bags window is just the title and
  search box, with the grid starting higher. Same
  session filter state and dimming: pick a category in
  the menu, close it, and only matching items stay lit;
  click the active filter again (or All) to clear it.
  Organization assignments, Convert to separate/combined
  bags, blue selected-slot highlight, Sort/Sell junk,
  stock shortcuts and secure Feed Pet targeting are
  unchanged, and the Bank window keeps its category
  rows on top. Replace BagForever.lua AND BagForever.toc
  (keep the media folder) and /reload.

- 1.5.23: the Organization (Bag Settings) options mark
  again. The whole menu now sits in the HIGH strata
  (menu, panels, bag rows, Assign to bag / Ignore this
  bag checkboxes, Convert row and the Categories filter
  buttons), the checkboxes toggle on click like the
  Convert row that always worked, and opening the menu
  explicitly re-enables mouse on every control in it
  instead of trusting the window's cached open state.
  Clicks on the gaps between panels land on the menu
  instead of the slot behind it; closing the bags still
  hides the menu and frees every click. `/bagforever
  debug` now also reports the menu shown/mouse state
  and the first checkbox's strata/level. Replace
  BagForever.lua AND BagForever.toc (keep the media
  folder) and /reload.

- 1.5.24: the Organization bag list and the "Assign to
  bag:" / "Ignore this bag:" checkboxes are removed at
  the player's request -- they would not mark in game.
  The Bag Settings menu is now one compact panel with
  only the **Categories** quality/type filter rows and
  the **Convert to separate/combined bags** row.
  Sort and Sell junk no longer follow any per-bag
  assignment/ignore settings (the saved ones are
  dropped; only the separate/combined choice is kept),
  and the blue slot highlight now comes only from
  hovering a bag on the bag bar. Categories, Convert
  to separate/combined bags, Sort/Sell junk, stock
  shortcuts and secure Feed Pet targeting are
  unchanged. Replace BagForever.lua AND BagForever.toc
  (keep the media folder) and /reload.
- 1.5.25: the circular backpack icon at the top-left of
  the Bags title is removed at the player's request. A
  plain rectangular **Settings** button sits there
  instead and opens/closes the same Bag Settings menu
  (Categories + Convert to separate/combined bags), with
  the same free-slots / category-filter tooltip;
  `/bagforever config` still works too. The Bank
  window's circular icon is unchanged. Replace
  BagForever.lua AND BagForever.toc (keep the media
  folder) and /reload.
- 1.5.26: the backpack image at the top-left of the
  Bags title is back -- only the circular ring over it
  is removed, as originally requested. Clicking the
  bag image opens/closes the same Bag Settings menu
  (Categories + Convert to separate/combined bags),
  with the same free-slots / category-filter tooltip;
  `/bagforever config` still works too, and opening
  with **B** still does not open the menu. The Bank
  window's circular icon is unchanged. Replace
  BagForever.lua AND BagForever.toc (keep the media
  folder) and /reload.
- 1.5.27: the blue selected-bag slots now work in the
  Bank too, at the player's request. Hovering a bank
  bag in the bag row under the Bank title highlights
  that bank bag's slots blue (tint plus bright blue
  border, empty slots included) in the Bank grid and
  appends its free/total slots to the tooltip, exactly
  like hovering a bag on the bag bar; hovering the
  circular Bank title icon does the same for the main
  bank container. Leaving the bank bag or icon clears
  the highlight, and closing the Bags or Bank window
  only clears its own highlight. Categories in Bag
  Settings, Convert to separate/combined bags, Sort/
  Sell junk, stock shortcuts and secure Feed Pet
  targeting are unchanged. Replace BagForever.lua AND
  BagForever.toc (keep the media folder) and /reload.
- 1.5.28: combat refresh throttle, checked against
  nameplates on for friendly units and enemy
  units/pets/guardians/totems. BagForever does not
  scan nameplates or register mouseover/nameplate
  events, so the plates themselves cost it nothing;
  what many units in combat do is fire a steady
  stream of bag/cooldown events (loot, ammo,
  consumables, trinkets). With the bags open, the
  scheduled grid/cooldown redraw now runs at most
  every 0.25s in combat and coalesces in between
  instead of redrawing the whole grid on the next
  frame after every event. Opening the bags still
  refreshes at once, out of combat nothing is
  throttled, and a closed window still does no
  redraw work. Categories, Convert to separate/
  combined bags, blue selected slots, Sort/Sell
  junk, stock shortcuts and secure Feed Pet
  targeting are unchanged. Replace BagForever.lua
  AND BagForever.toc (keep the media folder) and
  /reload.
- 1.5.29: combat-usable items fix. Opening the bags
  already in combat after closing them out of combat
  left the secure right-click overlays mouse-disabled
  until combat ended, so health/mana potions, flasks,
  elixirs and transform items could not be used. The
  Bags overlays now live under a secure layer with
  mouse/hit rects preset out of combat, and the bag
  keys (Open All Bags / Toggle Backpack / Toggle Bag
  1-4, as bound) flip that layer through a secure
  toggle button, so B in combat opens the bags with
  right-click use working at once. The layer is hidden
  while the bags are closed, so there is still no
  invisible click blocker over Healium/world. Opening
  in combat from the bag bar or slash command shows
  the window and the layer catches up on the next
  bag-key press. Clean mode and default-bags mode
  keep the stock key path. Replace BagForever.lua
  AND BagForever.toc (keep the media folder) and
  /reload.

- 1.5.30: separate-bags layout fix. Convert to
  separate bags no longer stacks every bag panel in
  one tall narrow column that filled the screen
  height and squeezed the footer text under Sort/
  Sell junk; the titled panels now sit in balanced
  side-by-side columns (two columns for backpack +
  bags 1-4, more on short screens, never wider than
  the screen), and the footer drops its words on a
  narrow window instead of overlapping the buttons.
  Search, filters, Sort/Sell junk, secure overlays
  and combat behavior are unchanged. Replace
  BagForever.lua AND BagForever.toc (keep the media
  folder) and /reload.
