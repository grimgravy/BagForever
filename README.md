# BagForever

A single-window bag addon for World of Warcraft 3.3.5a (WotLK,
Interface 30300), styled after the WoW Forever bag. All equipped
bags — backpack plus bags 1–4 — are shown in one "Bags" window with
a search box, instead of one window per bag, and the bank gets a
matching "Bank" window. UI text is in English.

Version: 1.4.24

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
  a merchant, bank, mail, trade, auction house or guild bank
  window is open, to sell / deposit / withdraw / attach the item
  like the default bags. At the auction house, right-click places
  the item into the create-auction slot (switching to the
  Auctions tab first if needed).
  Shift+right-click splits a stack; Shift+left-click copies
  the item -- linking it in chat while the chat edit box is
  open, or filling the auction search box with the item name
  on the Browse tab. Holding Shift while hovering an
  equippable item compares it with the equipped item(s),
  including the stat change if you equip it (green gains,
  red losses). Ctrl-click to dress up,
  Alt-click also splits a stack. Hover for the normal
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
  empty grid space) also works during combat: the secure slot
  buttons make the window a protected parent that the client
  will not move under combat lockdown, so in combat you drag a
  gold ghost outline instead (it follows the mouse from the
  title bar) and the window jumps to the
  dropped spot — saving its position — the moment combat ends.
  The title-bar drag strip stays clickable above Healium while
  the bags are open, so the bags can always be dragged clear of
  it; it stops eating clicks the moment the bags close.
  By default combat-open mode
  is on: the Bags window opens instantly even during combat.
  There is no invisible click blocker over the closed bags:
  slot hit rects shrink to nothing while closed (applied out
  of combat), so selecting creatures and clicking Healium,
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
  drag, Shift+right-click split, Shift+left-click copy, Alt-click and tooltips work as in the bags.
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
- Item slots are secure buttons (`SecureActionButtonTemplate`):
  right-click item use runs through the secure path, so usable
  items (pets, consumables, quest items) do not trigger the
  "blocked from an action only available to the Blizzard UI"
  error. While a merchant, bank, mail, trade, auction house or
  guild bank window is open, the secure use action is switched
  off and right-click instead performs the context action
  (sell, deposit/withdraw, attach) via `UseContainerItem`, like
  the default bags — those actions are not protected. Closing
  the context window restores secure right-click use; the
  context is also re-checked against the actual windows on
  hover, on right-click and on opening the bags, so a missed
  close event (e.g. after looting an auction pet from the
  mail) cannot leave right-click stuck in context mode and
  unable to use/learn the item. Secure
  frames cannot be shown, hidden or reconfigured in combat,
  which forces a choice, made with `/bagforever combatopen`:
  - **Clean mode (combat-open off):** the Bags window really
    shows/hides like the default bags. While closed there is
    no invisible window on screen, so
    selecting mobs/players, healing frames and other addons
    (e.g. Addon Control Panel) are never blocked, and Esc
    closes Bags. The tradeoff: pressing B during combat
    queues the window to open when combat ends. Closing
    during combat hides it visually at once (transparency)
    and really hides it when combat ends. There is no click
    blocker in that brief window, so a right click landing
    exactly on an invisible slot could use that item
    (insecure interactions like pickup/split/link are guarded
    and do nothing while closed).
  - **Default (combat-open on):** the Bags window is always shown
    internally and opening/closing only changes its
    transparency, so B, the bag bar and the close button work
    instantly in combat. There is no invisible click blocker:
    slot hit rects shrink to nothing while closed (applied
    out of combat), so clicks pass through to creatures,
    Healium, Addon Control and Lua error windows behind the
    closed bags. Because hit-rect changes on secure buttons
    are protected in combat, opening in combat after closing
    out of combat leaves slots unclickable until combat ends,
    and closing in combat keeps slot hit rects (and the risk
    that a right click exactly on an invisible slot uses the
    item) until combat ends. Esc does not close Bags in
    combat-open mode (an always-shown window in
    UISpecialFrames would swallow every Esc press). The
    BACKGROUND-strata layering (see Features) also covers
    the in-combat gap: while the closed window is still
    transparent-but-present until combat ends, Healium and
    other LOW-strata unit frames are above it, so their
    buttons receive the click first.
  Toggling the mode during combat applies when combat ends.
  Moving a window is likewise protected in combat (the secure
  slot buttons make it a protected parent), so dragging during
  combat moves a ghost outline (tracked manually from the
  cursor; a mouse-disabled outline cannot use the client's
  built-in frame moving) and the real window follows to
  the dropped spot when combat ends; the title-bar drag handle
  is a plain frame, so the drag can start even when the bags
  were opened mid-combat, and it sits above Healium while the
  bags are open so an overlap cannot trap the bags in place.
  Either way, structural grid refresh (layout, slot
  attributes), sorting and selling junk are deferred or
  paused until combat ends; icons, counts, cooldowns and
  search/filter dimming update visually in combat. Text
  regions are hidden explicitly while the window is
  transparent, because the coin icons embedded in the money
  text ignore frame transparency and would otherwise stay
  visible on screen. The Bank window really shows/hides in
  both modes (banking does not work in combat anyway); its
  brief visual hide in combat shrinks slot hit rects when
  combat ends, like the Bags window.

- The installed version is shown next to the "Bags" title.
  Addons cannot access the internet, so update notification
  works through the addon comm channel: BagForever exchanges
  versions with guild and party/raid members running it
  (throttled, at most once every 5 minutes) and prints a chat
  notice once per session if someone there has a newer version.
  If nobody around you runs a newer BagForever, no notice
  appears — check https://github.com/grimgravy/BagForever
  manually for updates.

Alt+click an equippable item in the bags to equip/swap it;
hold Shift while hovering to compare with the equipped
item(s), including the stat change if you equip it (green
gains, red losses). Shift+left-click still copies/links the
item and Shift+right-click still splits a stack.
