# Probe plan: learning an enchanter's recipes from a profession link

**Run on 2026-12-27; built in 0.3.0.** Q1, Q3 and Q4 answered yes (see wow-data `forever/FACTS.md`, Enchanting).
Q2 (which events fire) was not recorded: the addon listens to all three tradeskill events instead.

Written 2026-12-25 for EnchantShopper. Needs WowDataProbe 0.4.3 (adds `/probe tradeskill`) and about ten minutes.
Nothing in EnchantShopper is built on this until the run is read.

## What the run has to answer

| # | Question | Decides |
|---|----------|---------|
| Q1 | Can a profession be linked in chat on Forever, and what does the link text look like? | Whether the feature exists at all; how the trade-chat watch spots a link |
| Q2 | Does clicking the link open the other player's recipe list, and which events fire? | When the addon reads the list |
| Q3 | Does the client say whose list is open (`IsTradeSkillLinked()` second value)? | Whether the name comes from the window or must be taken from the clicked link |
| Q4 | Is `learned` right for someone else's recipes (true for known, false or missing for unknown)? | Whether "knows X of your Y enchants" can be trusted |

## Part A: your own link (no second player needed)

Use any character with a crafting profession; it does not have to be Enchanting.

1. Type these once (each toggles recording of one more event):
   ```
   /probe event CHAT_MSG_SAY
   /probe event TRADE_SKILL_SHOW
   /probe event TRADE_SKILL_CLOSE
   /probe event TRADE_SKILL_DATA_SOURCE_CHANGED
   /probe event TRADE_SKILL_LIST_UPDATE
   ```
2. `/probe start linked professions`
3. Open your profession window and type `/probe tradeskill` (the baseline: your own, unlinked list).
4. Look for a link button (retail has a small chain icon near the title), or shift-click the profession
   in the spellbook with the chat box open. Send the link in `/say`.
   - No way to make a link: `/probe mark no link possible`, then go to step 7. That answers Q1 with "no".
5. Close your profession window, then click the link in chat.
   `/probe mark clicked own link: <what opened, e.g. "recipe list, title says ...">`
6. With that window still open: `/probe tradeskill`

## Part B: an enchanter's link

Needs one enchanter (guild mate, friend, or a link somebody posts in Trade chat).

7. If the link will come from a channel or a whisper, also record that chat first:
   `/probe event CHAT_MSG_CHANNEL` or `/probe event CHAT_MSG_WHISPER` (channel chat in a city is noisy;
   switch it on just before the link is posted and off again right after with the same command).
8. Have the enchanter post their Enchanting link. `/probe mark enchanter link from <name>`
9. Click it. With the window open: `/probe tradeskill 7418 20034`
   (7418 Inferior Stamina is a trainer recipe every enchanter has; 20034 is Crusader.)
10. Look at their list and mark one enchant that is NOT in it and whether Crusader is:
    `/probe mark not in their list: <enchant name>; Crusader in list: <yes/no>`
    That is the check for Q4: a recipe they lack must not be saved as learned.

## Finish

11. `/probe stop`, then `/reload` (the recording is only written to disk on reload or logout).
12. Switch the extra events off again: repeat each `/probe event ...` line from steps 1 and 7.
13. Tell me it is done. I read it with
    `python3 tools/probe_report.py ".../_forever_/WTF/Account/<ACCOUNT>/SavedVariables/WowDataProbe.lua" --dumps`.

`/probe tradeskill` prints a short summary in chat (linked or not and the name, recipe counts) and saves
the full answer: every recipe with its learned flag, and all fields of the first recipe.

## What gets built from the answers

- Q1 no: the feature is dropped; enchanters keep the "recipes unknown" state.
- Q1-Q2 yes, Q4 yes: on `TRADE_SKILL_SHOW` (or whichever event the run shows) with a linked list open,
  EnchantShopper stores which of its 180 enchants are learned, under the name from Q3. The Enchanters
  tab shows "knows X of your Y planned enchants" and gets a filter for "can do the whole plan".
- Q3 no name: the addon remembers the last profession link you clicked and uses its sender.
- Q4 unreliable: fall back to "recipe is in their list at all" if the count differs per player,
  otherwise drop the feature.
