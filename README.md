# BagForever

A single-window bag addon for World of Warcraft 3.3.5a (WotLK,
Interface 30300), styled after the WoW Forever bag. All equipped
bags — backpack plus bags 1–4 — are shown in one "Bags" window with
a search box, instead of one window per bag, and the bank gets a
matching "Bank" window. UI text is in English.

Version: 1.3.8

## Install

1. Create a `BagForever` folder inside `Interface/AddOns/` in your
   WoW 3.3.5 folder and put `BagForever.lua` and `BagForever.toc`
   inside it, so you end up with
   `Interface/AddOns/BagForever/BagForever.toc`.
2. Log in (or `/reload` if you are already in game) and make sure
   BagForever is enabled on the character select AddOns list.
3. Press **B** or click a bag on the bag bar — BagForever opens
   instead of the default bags.

## Features

- One grid with every bag slot: icon, stack count, quality-colored
  border, cooldown spiral, locked items dimmed, `!` marker on quest
  items, dark empty slots.
- Items are shown in a flat grid in bag order. Tall windows are
  clamped to the screen and the grid scrolls with the mouse wheel
  (the scrollbar only appears when the grid does not fit).
- **Search box** at the top of each window: type part of an item
  name and non-matching items dim out. Esc clears the search.
- **Quality and type filters** under the search box in both
  windows: quality (All, Poor, Common, Uncommon, Rare, Epic+) and
  type (All, Equip, Consum., Trade, Quest, Misc). Filters combine
  with the text search — an item must match all of them to stay
  lit. Click the active filter again (or All) to clear it. The
  selected filter is outlined in gold; choices last for the
  session and are independent per window.
- Left-click / drag to move items, right-click to use — or, while
  a merchant, bank, mail, trade, auction house or guild bank
  window is open, to sell / deposit / withdraw / attach the item
  like the default bags. Shift-click to split a stack (or link in chat
  while the chat edit box is open), Ctrl-click to dress up,
  Alt-click also splits a stack. Hover for the normal
  item tooltip, with the default context cursors: the sell
  (coin bag) cursor over a sellable item at a merchant, and the
  inspect (magnifier) cursor while Ctrl is held over an
  equippable item.
- Footer shows your gold and free/total slots.
- **"Sell junk"** button: while a merchant window is open, sells all
  grey (poor quality) items one at a time.
- **"Sort"** button: merges partial stacks, then orders items by
  category (equipment, consumables, trade goods/profession, quest,
  miscellaneous, grey junk last), then quality (highest first) and
  name, with empty slots at the end. Items move one at a time;
  closing the window stops the sort.
- Draggable windows; positions and scale are remembered per account
  (`BagForeverDB` SavedVariables). The Bags window opens and
  closes during combat (B, bag bar or close button); Esc closes
  the Bank window but not Bags (see Notes).
- Bags open automatically when you talk to a merchant.

## Bank

- Talking to a banker opens the **Bank** window next to your bags
  (the default Blizzard bank window is hidden). It lists the bank
  container plus every purchased bank bag in the same grid style,
  with its own search box and free/total slot count.
- Right-click moves an item between your bags and the bank;
  drag, Shift-click, Alt-click and tooltips work as in the bags.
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
  the context window restores secure right-click use. Secure frames cannot be
  shown, hidden or reconfigured in combat, so the Bags window
  is always shown internally and opening/closing it only
  changes its transparency — B, the bag bar and the close
  button work in combat, and right-click item use works there
  too. Structural grid refresh (layout, slot attributes),
  sorting and selling junk are still deferred or paused until
  combat ends; icons, counts, cooldowns and search/filter
  dimming update visually in combat, and opening in combat
  shows the last laid-out grid. Two caveats: Esc does not
  close the Bags window (an always-shown window in
  UISpecialFrames would swallow every Esc press, even while
  closed), and while Bags is closed an invisible blocker
  covers only the slot grid and swallows right clicks, so they
  cannot hit invisible item buttons and use an item; it does
  not register left clicks or the mouse wheel, so targeting
  players/the world and camera zoom should pass through the
  closed window's area (the 3.3.5 client has no click
  pass-through API, so this relies on unregistered clicks
  falling through). The closed window and its header/footer
  controls also have their mouse disabled, so left clicks and
  the wheel reach the world; toggling the frame's own mouse is
  protected in combat, so closing during combat only fully
  releases clicks when combat ends — if left clicks still do
  not reach players there, park the window at a screen edge. Invisible slot and
  header/footer controls also guard their own handlers while
  closed, so a click that does reach them cannot pick up, split
  or sell anything. The windows sit in the
  MEDIUM strata like the default bags, and the blocker stops
  eating clicks while the game menu or Addon Control Panel is
  open, so panels above the closed window stay usable. Text regions are hidden
  explicitly while closed, because the coin icons embedded in
  the money text ignore frame transparency and would otherwise
  stay visible on screen. The Bank window is
  unchanged (banking does not work in combat anyway).

- The installed version is shown next to the "Bags" title.
  Addons cannot access the internet, so update notification
  works through the addon comm channel: BagForever exchanges
  versions with guild and party/raid members running it
  (throttled, at most once every 5 minutes) and prints a chat
  notice once per session if someone there has a newer version.
  If nobody around you runs a newer BagForever, no notice
  appears — check https://github.com/grimgravy/BagForever
  manually for updates.
