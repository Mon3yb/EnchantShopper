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

## State at 0.3.0 (2026-12-29)

Installed and pushed. Seen in the game by the user (2026-12-29, no screenshots or error text given):

- 0.1.5 bigger window and 0.2.0 flat design: "the look is much better"
- 0.3.0 editable whisper in "Preview plan": "seems to work" (not confirmed that the enchanter received it,
  nor the "First Surname" target form)
- 0.3.0 reading a clicked `[Enchanting]` link: opened enchanters show up as knowing the planned enchant.
  Which of `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, `TRADE_SKILL_DATA_SOURCE_CHANGED` fires is still
  unknown; all three stay registered.

Not yet seen in the game:

- 0.1.4 spell descriptions preloaded at login
- trade panel position, and that a finished enchant leaves the plan and marks the partner "recently used"
- Trade channel `zoneChannelID` = 2 for the chat watch
- source notes of bind-on-pickup enchant items (written from memory of Classic Era)

## Ideas not built

- Trade panel: say whether the trade partner knows the planned enchants (data is in `DB.known`).
- Put the mats into the trade window automatically (needs a probe run first).
- Confirm where the bind-on-pickup enchant items come from.
