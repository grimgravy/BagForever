# BagForever

A single-window bag addon for World of Warcraft 3.3.5a (WotLK,
Interface 30300), styled after the WoW Forever bag. All equipped
bags — backpack plus bags 1–4 — are shown in one "Bags" window with
a search box, instead of one window per bag, and the bank gets a
matching "Bank" window. UI text is in English.

Version: 1.2.0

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
- **Category grouping** (WoW Forever style, on by default): items
  are shown in sections — Equipment, Consumables, Trade Goods,
  Quest, Miscellaneous, Junk and Empty Slots — ordered by quality
  and name inside each section. Grouping is display-only; it never
  moves items in your bags. Untick **Group** in the title row (or
  `/bagforever group`) for the flat grid; the choice is shared by
  both windows and remembered. Tall windows are clamped to the
  screen and the grid scrolls with the mouse wheel.
- **Search box** at the top of each window: type part of an item
  name and non-matching items dim out. Esc clears the search.
- **Quality and type filters** under the search box in both
  windows: quality (All, Poor, Common, Uncommon, Rare, Epic+) and
  type (All, Equip, Consum., Trade, Quest, Misc). Filters combine
  with the text search — an item must match all of them to stay
  lit. Click the active filter again (or All) to clear it. The
  selected filter is outlined in gold; choices last for the
  session and are independent per window.
- Left-click / drag to move items, right-click to use (or sell at a
  vendor), Shift-click to link in chat, Ctrl-click to dress up,
  Alt-click to split a stack. Hover for the normal item tooltip.
- Footer shows your gold and free/total slots.
- **"Sell junk"** button: while a merchant window is open, sells all
  grey (poor quality) items one at a time.
- **"Sort"** button: merges partial stacks, then orders items by
  category (equipment, consumables, trade goods/profession, quest,
  miscellaneous, grey junk last), then quality (highest first) and
  name, with empty slots at the end. Items move one at a time;
  closing the window stops the sort.
- Draggable windows; positions and scale are remembered per account
  (`BagForeverDB` SavedVariables). Esc closes a window.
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
- `/bagforever group` — toggle category grouping on/off
- `/bagforever sort` — sort bags; `/bagforever sortbank` — sort bank
- `/bagforever reset` — reset window positions and scale
- `/bagforever default` — toggle back to the default Blizzard bags
  and bank window (run again to return to BagForever)
- `/bagforever scale 1.2` — set window scale (0.5 to 2, both windows)
- `/bagforever scan` — list grey items and quality counts in chat
  (diagnostic for Sell junk)
- `/bagforever help` — list commands in chat

## Notes / limitations

- Uses only the 3.3.5 API (`GetContainerItemInfo`,
  `PickupContainerItem`, `GetNumBankSlots`, etc.); no modern
  `C_Container` calls.
- Item slots are secure buttons (`SecureActionButtonTemplate`):
  right-click item use, selling and bag/bank moves run through
  the secure path, so usable items (pets, consumables, quest
  items) do not trigger the "blocked from an action only
  available to the Blizzard UI" error. Because secure frames
  cannot be reconfigured in combat, opening/closing the windows,
  refreshing the grid, sorting and selling junk are deferred or
  paused until combat ends; right-click use of items already
  shown keeps working in combat.
