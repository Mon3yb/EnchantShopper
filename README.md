# EnchantShopper

WoW: Forever addon for players who are not enchanters: pick enchants for your gear, see what the
mats cost, put the missing ones on an Auctionator shopping list, and hand them to an enchanter.

Open it with `/eshop` (or `/enchantshopper`).

## Enchants tab

- Left: your equipped gear. Drop an item from your bags on "Add item" to plan for gear you are not
  wearing (right-click such a row to remove it).
- Right: what fits the selected item, cheapest first. "From an enchanter" lists the Enchanting
  recipes with their mats (have/need), the cost of all mats and what you still have to buy.
  "Without an enchanter" lists items you use yourself: tradable ones (armor kits, scopes, ...) and
  bind-on-pickup quest or reputation rewards.
- Click an enchant to plan it, click again to clear it. The bottom line totals the plan, counting
  shared mats once (hover it for the list). "Send to Auctionator" replaces the shopping list
  "EnchantShopper" with what is still missing.
- A cost with an orange "+" has a mat without an auction price: it is a lower bound.

## Enchanters tab

- Saved: names you added. Recently used: filled in when a planned enchant lands on your item in a trade.
- Seen in trade chat (unverified): people whose Trade-channel message mentions enchanting and does
  not read like a request. Kept for 24 hours; nothing is read during chat lockdown.
- "Whisper plan" sends the planned enchants and their mats, one line each.
- "Preview plan" (both tabs) shows the whole plan and the whisper before you send it. The whisper is
  editable there: the opening line stays changed, edited enchant lines last until the plan changes,
  "Reset text" puts the generated text back.
- Click an enchanter's Enchanting link in chat: the addon reads which enchants they know, saves them as
  an enchanter, and shows per enchanter how much of your plan they can do ("Only who knows my plan"
  hides the rest). An enchant's tooltip lists who knows it.

## Trade panel

When a trade opens and the plan has enchants, a panel next to the trade window shows per enchant
which item goes into the bottom ("will not be traded") slot and how many of each mat are in the trade.
A planned enchant that is on the item afterwards leaves the plan.

## Data

`Data.lua` is generated from the client tables: `python3 tools/gen_data.py <folder with the DB2 CSVs>`
(see the script's header; the CSVs come from wow-data's `tools/db2.py`). The source notes on
bind-on-pickup items are not from the client tables and are unconfirmed.

## Tests

`luajit tests/run.lua` from the addon folder runs the logic and a smoke run of the window against
stand-ins for the WoW API.

## Licence

MIT, see [LICENSE](LICENSE).
