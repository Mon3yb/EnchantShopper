# EnchantShopper

WoW: Forever addon for players who are not enchanters: plan enchants per gear slot, price the mats
(Auctionator), make a shopping list, keep a list of enchanters, follow the trade. Usage is in `README.md`.

## Layout

- `Data.lua`: generated, never edit by hand. `python3 tools/gen_data.py <db2 csv folder>` rebuilds it from the
  client tables (the CSVs come from the wow-data repo's `tools/db2.py` cache).
- `Core.lua`: saved data, matching, costs, the plan, whisper text, enchanters, linked Enchanting lists, events.
- `UI.lua`: main window (tabs Enchants / Enchanters), plan preview, shared flat widgets
  (`ns.UI_Button`, `ns.UI_Skin`).
- `Trade.lua`: panel beside the trade window.
- `tests/run.lua`: offline test with stand-ins for the WoW API. Run with LuaJIT from the repo root:
  `luajit tests/run.lua` (must end in "N checks, 0 failed"). Also `luajit -bl <file>` as a syntax check.
- `docs/probe-linked-professions.md`: the probe plan behind the linked-list feature (run 2026-12-27).

## Rules for changes

- Bump `## Version` in the `.toc` with every build that gets installed.
- Extend `tests/run.lua` for new logic; the mock frame only returns functions for keys that start with an
  uppercase letter.
- Game facts and API pitfalls live in the wow-data repo (`forever/FACTS.md`, `shared/addon-notes.md`): read
  them first, add new verified facts there.
- Unclear client behaviour: write a `/probe` plan, do not guess and install.

## State at 0.3.0 (2026-12-28)

Installed and pushed. Seen in the game: only up to 0.1.3 (window opens, gear and options listed,
"Missing Enchant" label). Not yet seen in the game:

- 0.1.4 spell descriptions preloaded at login
- 0.1.5 bigger window (860x606), roomier rows
- 0.2.0 flat design (title strip, underlined tabs, flat buttons, scroll marker, custom checkbox and edit box)
- 0.3.0 editable whisper in "Preview plan" (multi-line edit box height, pink text colour are guesses)
- 0.3.0 reading a clicked `[Enchanting]` link: listens to `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE` and
  `TRADE_SKILL_DATA_SOURCE_CHANGED` because the probe did not record which one fires

Never confirmed in the game since 0.1.0:

- whisper target as "First Surname"
- Trade channel `zoneChannelID` = 2 for the chat watch
- trade panel position, and that a finished enchant leaves the plan and marks the partner "recently used"
- source notes of bind-on-pickup enchant items (written from memory of Classic Era)

## Ideas not built

- Trade panel: say whether the trade partner knows the planned enchants (data is in `DB.known`).
- Put the mats into the trade window automatically (needs a probe run first).
- Confirm where the bind-on-pickup enchant items come from.
