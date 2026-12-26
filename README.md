# BagForever

A single-window bag addon for World of Warcraft 3.3.5a (WotLK,
Interface 30300), styled after the WoW Forever bag. All equipped
bags — backpack plus bags 1–4 — are shown in one "Bags" window with
a search box, instead of one window per bag, and the bank gets a
matching "Bank" window. UI text is in English.

Version: 1.5.9

## Install

1. Create a `BagForever` folder inside `Interface/AddOns/` in your
   WoW 3.3.5 folder and put `BagForever.lua`, `BagForever.toc`
   and the `media` folder inside it (keep the folder structure
   when extracting the zip), so you end up with
   `Interface/AddOns/BagForever/BagForever.toc` and
   `Interface/AddOns/BagForever/media/search.tga` (the media
   folder holds the gold FontAwesome icons: `search.tga`,
   `sort.tga`, `sell.tga`, `equip.tga`, `consum.tga`,
   `trade.tga`, `quest.tga`, `misc.tga`,
   `bank.tga`, `close.tga` and `slots.tga`).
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
- **Search box** at the top of each window: type part of an item
  name and non-matching items dim out. A gold FontAwesome magnifying-glass icon in a dark inset field
  marks the box (click it to focus); the x button or Esc clears
  the search.
- **Quality and type filters** under the search box in both
  windows: quality (All, Poor, Common, Uncommon, Rare, Epic+) and
  type (All, Equip, Consum., Trade, Quest, Misc — each with a
  gold FontAwesome icon: shield, flask, cubes, document,
  ellipsis; the icon dims when the filter is not selected).
  Filters combine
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
  inspect (magnifier) cursor while Ctrl is held over an
  equippable item.
- **Item quantities in the tooltip**: hovering a slot in the
  Bags or Bank window appends "Bags: X", "Bank: Y" and
  "Total: Z" for that item. Bags are counted live; the bank
  count is live while the bank is open and otherwise comes
  from a per-character cache saved the last time that
  character visited the bank, so the Bank/Total lines only
  appear after the first bank visit with this version (and
  can be stale if the bank changed since).
- Dark modern frame like the WoW Forever bag: near-black brown
  window, thin dark-gold edge, circular game backpack icon
  and centered gold title (gold FontAwesome university icon
  on the Bank window), and a gold FontAwesome x close button on
  dark red.
- Footer shows your gold and free/total slots, marked with a
  gold FontAwesome grid icon.
- **"Sell junk"** button (gold trash icon): while a merchant window is open, sells all
  grey (poor quality) items one at a time.
- **"Sort"** button (gold sort icon): merges partial stacks, then orders items by
  category (equipment, consumables, trade goods/profession, quest,
  miscellaneous, grey junk last), then quality (highest first) and
  name, with empty slots at the end. Items move one at a time;
  closing the window stops the sort.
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
  drop a bag onto an empty purchased slot to equip it there.
  Slots you have not bought yet are dark.
- **"Sort"** button in the bank footer sorts the bank the same way
  as the bags (bank items never move into your bags or vice versa).
- **"Buy slot"** button in the footer shows the price of the next
  bank bag slot and asks for confirmation before buying. It
  disappears once all seven slots are purchased.
- Closing the Bank window (close button or Esc) ends the bank
  session. Walking away from the banker closes it too, along with
  the bags if BagForever opened them for the bank.

## Slash commands

- `/bagforever` or `/bforever` — open/close the bags window
- `/bagforever sort` — sort bags; `/bagforever sortbank` — sort bank
- `/bagforever reset` — reset window positions and scale
- `/bagforever default` — toggle back to the default Blizzard bags
  and bank window (run again to return to BagForever)
- `/bagforever combatopen` — toggle combat-open mode (default
  on; see Notes for the tradeoff)
- `/bagforever scale 1.2` — set window scale (0.5 to 2, both windows)
- `/bagforever scan` — list grey items and quality counts in chat
  (diagnostic for Sell junk)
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
  opening the bags in combat after closing them out of combat
  leaves the overlays mouse-disabled until combat ends —
  tooltips and left-click work at once on the plain slots,
  secure right-click use waits; closing or moving/scaling a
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
    There is no invisible click blocker: plain slot hit rects
    shrink to nothing while closed, so clicks pass through to
    creatures, Healium, Addon Control and Lua error windows
    behind the closed bags. Esc does not close Bags in
    combat-open mode (an always-shown window in
    UISpecialFrames would swallow every Esc press).
  Toggling the mode during combat applies when combat ends.
  Either way, structural grid refresh (layout, overlay
  attributes/positions), sorting and selling junk are
  deferred or paused until combat ends; icons, counts,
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
  Addons cannot access the internet, so update notification
  works through the addon comm channel: BagForever exchanges
  versions with guild and party/raid members running it
  (throttled, at most once every 5 minutes) and prints a chat
  notice once per session if someone there has a newer version.
  If nobody around you runs a newer BagForever, no notice
  appears — check https://github.com/grimgravy/BagForever
  manually for updates.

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
