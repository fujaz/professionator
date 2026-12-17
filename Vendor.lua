local ADDON, NS = ...

-- Professionator: vendor prices are the Forever client's (Data.lua: NS.VENDOR_FOREVER), and every merchant you open
-- is read (Core.lua, MERCHANT_SHOW) - its price replaces both (db.vendor). Here only what the client data lacks:
NS.VENDOR = {
  [2665] = 20, -- Stormwind Seasoning Herbs
  [5956] = 1800, -- Blacksmith Hammer (a tool; the price is read at the vendor)
}

-- Tools: kept in the bags, not used up. prof: the profession that needs it; spell: the recipe that makes it (none:
-- bought). Which recipe needs which tool is read from the profession window (GetCraftSpellFocus /
-- GetTradeSkillTools, db.tools); until then the guess in Planner.lua (NS.ToolsFor).
NS.TOOLS = {
  [6218] = { prof = 10, spell = 7421, name = "Runed Copper Rod" },
  [6339] = { prof = 10, spell = 7795, name = "Runed Silver Rod" },
  [11130] = { prof = 10, spell = 13628, name = "Runed Golden Rod" },
  [11145] = { prof = 10, spell = 13702, name = "Runed Truesilver Rod" },
  [16207] = { prof = 10, spell = 20051, name = "Runed Arcanite Rod" },
  [5956] = { prof = 2, name = "Blacksmith Hammer" },
  [6219] = { prof = 9, spell = 7430, name = "Arclight Spanner" },
  [10498] = { prof = 9, spell = 12590, name = "Gyromatic Micro-Adjustor" },
}

-- The books that open Expert (150-225) in First Aid and Cooking - items: on the auction house or from their vendor
-- (NS.RANK_NPCS in Trainers.lua). { item, the skill cap it lifts }
-- rank quests that take items (Artisan Cooking: Clamlette Surprise, Dirge Quikcleave in Gadgetzan - Forever's counts
-- as the quest window shows them). First Aid's Artisan quest (Triage) takes no items; the other professions learn
-- Artisan at a trainer.
NS.RANK_QUESTS = {
  [6] = { cap = 225, name = "Clamlette Surprise", items = { { 12207, 12 }, { 7974, 10 }, { 8932, 20 } } },
}
NS.VENDOR[8932] = NS.VENDOR[8932] or 800 -- Alterac Swiss: 40s for 5 at innkeepers / cheese vendors

NS.RANK_BOOKS = {
  [1] = { item = 16084, cap = 150, name = "Expert First Aid - Under Wraps" },
  [6] = { item = 16072, cap = 150, name = "Expert Cookbook" },
}
