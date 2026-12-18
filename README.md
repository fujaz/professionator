# Professionator

**Level every crafting profession to 150 or 300 in WoW Forever: fast, with everything bought on the auction house.**

Professionator looks at your character's profession skills and works out:

- **Which recipe to craft at each skill**, and how many times. It accounts for recipe colors, skill-up chance, points
  per craft and level requirements.
- **One shopping list** with every material, recipe, rank book and tool still missing, minus what is in your bags,
  bank and mailbox. You buy it on the auction house with one button per item.
- **When to train**, and where the nearest trainer is, with a map pin.

Then it crafts with you, step by step, and the plan follows your skill as it rises.

The plan is built for **speed**, not for earning the gold back: it buys everything on the auction house rather than
farming.

---

## Installation

1. Download or clone this repository.
2. Put the folder in your WoW Forever addons folder and name it `Professionator`:
   ```
   World of Warcraft\_forever_\Interface\AddOns\Professionator\
   ```
   `Professionator.toc` must sit directly in that folder, not one level deeper.
3. Start the game or type `/reload`. Make sure **Professionator** is ticked in the AddOns list on the character
   screen.

---

## Getting started

Do this once per character:

1. **Open each profession window** you have (Alchemy, Cooking, First Aid ...), so the addon learns your known
   recipes and what each one gives in skill.
2. **Go to the auction house** and press **Scan AH** at the top of the Professionator window. The scan takes a minute
   or two and shows its progress; prices come from it.
3. Type `/pd` to open the window, and choose **Target 150** or **300** at the top.

Trainers you visit are remembered (their fees and exact position), which makes the plan and the map pins more
precise over time.

---

## The window

Open it with `/pd`, `/professionator`, or the **Professionator** button above the auction house and the profession
windows. It has three pages.

### Overview

One row per profession:

| Column | Meaning |
|---|---|
| Skill / Target | where you are and where you are going |
| Crafts | crafts left to the target |
| Cost | what the whole way would cost, buying everything on the AH |
| To buy | what you still need to buy (what you own is counted as free) |
| Notes | gaps, recipes to buy, level limits |
| List box | ticked = the profession's materials go on the shopping list |

Click a row to open its guide.

### Guide

Pick a profession with the icons at the top. Each row is one step:

- **Skill range, recipe, crafts, color, cost.** The crafts number is the safe amount (enough 9 times out of 10); the
  green number next to it is how many your bags allow right now.
- The **highlighted row** is where you are. It updates on every skill-up: "170 - 175", crafts left, and so on.
- **Recipe labels:** *(recipe in bag)* / *(recipe in bank)* in green means you own the recipe item, *(buy recipe)*
  means it is on the shopping list, *(train …)* means a trainer teaches it.
- **Rank rows** (Journeyman / Expert / Artisan) say where to learn the next rank. The **pin icon** sets a waypoint to
  the nearest trainer. A rank book in your bags (Expert Cookbook, Expert First Aid) gets a **Learn** button.
- At your rank's **skill cap** (e.g. 225/225), the rank row turns orange with **>> DO THIS NOW**, and crafting is
  greyed out until you have learned it: crafts would give no skill.

**Crafting buttons** (they only work with that profession's window open; **Open <profession>** opens it):

- **Craft / Enchant** on a row crafts that recipe once. An enchant goes on the item you wear in that slot, else one
  in your bags.
- **Craft next** crafts the current step once. You can bind it to a key in *Options > Key Bindings > AddOns >
  Professionator*.
- **Craft all** crafts the current step until its skill range is done, then stops. It becomes **Stop** while it runs.
- **ETA** under the buttons: the time for this step and for the whole way to the target. It learns how long each
  recipe really takes you.

The **Now:** line at the bottom says what to craft, how many are left, how many you can make, and what is missing.

### Shopping

Everything the ticked professions need (or one profession, with the icons at the top).

| Column | Meaning |
|---|---|
| Need | the total the plan needs |
| Have | in your bags, plus grey: in the bank / bought and in the mailbox |
| Buy | still to buy |
| From | AH or Vendor |

- Hover a row to see **what it is used for** and where your copies are.
- Click an item's button to **look it up / buy it** on the auction house (the AH must be open). **Buy next** goes
  down the list. Nothing is bought more than 30% above the scanned price.
- Purchases arrive by mail. Until you collect them they count as *bought and waiting in the mailbox*, so nothing is
  bought twice.
- **Vendor** items are bought at a vendor: a button under the merchant window buys the ones on your list.
- The list also holds AH recipes you don't own yet, rank books, crafting tools (rods, hammer, spanner) and the
  **Artisan Cooking quest** items (Clamlette Surprise: Giant Egg, Zesty Clam Meat, Alterac Swiss).

---

## A typical session

1. At the auction house: **Scan AH**, then on **Shopping** press **Buy next** until the list is done.
2. Collect your mail. Learn any recipes from your bags with the **Learn** buttons in the guide.
3. Open the profession window, go to **Guide**, press **Craft all**.
4. When the guide shows a rank row with **>> DO THIS NOW**, click its pin and go train.
5. Repeat until the Overview says every profession is at the target.

---

## Commands

| Command | What it does |
|---|---|
| `/pd` | open / close the window |
| `/pd 150`, `/pd 300` | set the target |
| `/pd scan` | scan the auction house (at the AH) |
| `/pd guide`, `/pd shop`, `/pd overview` | open a page |
| `/pd next` | craft the next step once |
| `/pd tools` | list the tools the plans need |
| `/pd recipe <name>` | where a recipe comes from |
| `/pd help` | all commands |

---

## Good to know

- **Restrictions in the game:** the game only lets a click start a craft, so crafting always needs a button press
  or key. Answering the "replace this enchant?" popup has to be done by hand.
- **Planned recipes:** only recipes you know, learn at a trainer, or can buy on the auction house. Vendor-only
  recipes are left out.
- **Secondary professions:** Cooking and First Aid are included. Fishing and gathering are not planned.
- **Plan freeze:** the plan stays still while Craft all runs, and is recalculated when it stops.

---

## How it plans (for the curious)

- **Skill-up chance:** orange 100%, then falling in a straight line from yellow to grey (green starts halfway).
- **Recipe choice:** a skill point costs about (materials + time) / (chance x points per craft); the planner takes
  the cheapest recipe per point, folds short runs together, and keeps the recipe you are on unless another is
  clearly cheaper.
- **Prices:** what you own is free, then vendor price, then the auction house (cheapest auctions first, for the
  whole quantity), then crafting a part yourself if that is cheaper.
- **Quantities to buy:** the expected crafts plus a margin, so you run short only about 1 time in 10.

## Data sources

Everything comes from WoW Forever itself, in this order: what your own client shows (profession windows, trainers,
vendors) > the Forever client's data. No classic data.

- `Data.lua`: every recipe of the Forever client (build 1.60.1) - skill levels, reagents, recipe items, which ones are
  seasonal or Forever-only, trainer fees, how each is learned, vendor prices. Generated by `tools/mcf.py`.
- `Professions.lua`: every profession's ranks - the skill, level and cost each asks, who teaches it (or the book / quest
  that opens it) and where they stand - by `tools/professions.py` from its list.
- `TrainersForever.lua`: which trainers teach which recipe, with their map positions, by `tools/mcf.py`.
- `Trainers.lua`: trainer titles and fallback positions, by `tools/trainers.py`.
- `Forever.lua`: where some recipes are learned. `Vendor.lua`: tools, rank books, rank quests.

## Files

| File | Contents |
|---|---|
| `Core.lua` | saved data, skills, known recipes, trainers, AH scan |
| `Planner.lua` | the plan and the shopping list |
| `Buy.lua` | auction house buying |
| `Craft.lua` | crafting, Craft all, trainers, waypoints |
| `UI.lua` | the window |
| `Send.lua` | auction house request throttle |
| `Bindings.xml` | the Craft next key binding |

Settings and recorded data are saved in `WTF/Account/<account>/SavedVariables/Professionator.lua`.
