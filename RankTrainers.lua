local ADDON, NS = ...

-- Professionator: who teaches each rank in WoW Forever. In Forever a trainer teaches the rank below their title: a Journeyman Tailor (Lawrence Schneider) teaches
-- Apprentice, an Expert Tailor (Sellandus) Journeyman, an Artisan Tailor (Georgio Bolero) Expert, a Master Tailor Artisan.
-- The generated lists (TrainersForever.lua) named trainers for ranks they do not teach.
-- Cooking and First Aid: every trainer teaches Apprentice and Journeyman; Expert is a book, Artisan a quest (as generated).
-- Hand-kept: tools/mcf.py does not write this file.
NS.RANK_TRAINERS_FOREVER = {
  [2] = { -- Blacksmithing
    [1] = { 10266, 10278, 4605, 3174, 256658, 3557, 276067, 251913, 252479, 10277, 957, 28694, 6299, 1241, 514, 259250 }, -- Ug'thok, Thrag Stonehoof, Basil Frye, Dwukk, Gur'dok, Guillaume Sorouy, Angus Hammerhand, Aedi Thriceforged, Daeann Steelwind, Groum Stonebeard, Dane Lindgren, Alard Schmied, Delfrum Flintbeard, Tognus Flintfire, Smith Argus, Alphonse Dumas
    [2] = { 1383, 2998, 4596, 3478, 276067, 252479, 10276, 5511, 28694, 3136 }, -- Snarl, Karn Stonehoof, James Van Brunt, Traugh, Angus Hammerhand, Daeann Steelwind, Rotgath Stonebeard, Therum Deepforge, Alard Schmied, Clarise Gnarltree
    [3] = { 3355, 4258, 28694 }, -- Saru Steelfury, Bengus Deepforge, Alard Schmied
    [4] = { 2836 }, -- Brikk Keencraft
  },
  [3] = { -- Leatherworking
    [1] = { 5811, 3008, 223, 3069, 5784, 3549, 252376, 251993, 11083, 1466, 11096, 1632, 3605 }, -- Kamari, Mak, Dan Golthas, Chaw Stronghide, Waldor, Shelene Rhobart, Emerii Tallgust, Indari Sunseam, Darianna, Gretta Finespindle, Randal Worth, Adele Fielder, Nadyia Maneweaver
    [2] = { 3365, 11084, 4588, 1385, 3703, 252376, 11081, 5127, 5564, 3967 }, -- Karolek, Tarn, Arthur Moore, Brawn, Krulmoo Fullmoon, Emerii Tallgust, Faldron, Fimble Finespindle, Simon Tanner, Aayndia Floralwind
    [3] = { 3007, 4212 }, -- Una, Telonis
    [4] = { 11098, 11097 }, -- Hahrana Ironhide, Drakk Stonehand
  },
  [4] = { -- Alchemy
    [1] = { 11046, 11047, 11044, 3184, 259585, 2132, 253004, 257019, 257005, 11041, 1246, 5500, 246795, 1215, 1470, 3603 }, -- Whuut, Kray, Doctor Martin Felben, Miao'zan, Master Mycologist Shurome, Carolai Anise, Iaadaria Bitterwind, Nyassa Swiftdraught, Valiena Swiftgale, Milla Fairancora, Vosur Brakthel, Tel'Athir, Linzy Blackbolt, Alchemist Mallory, Ghak Healtouch, Cyndra Kindwhisper
    [2] = { 3347, 3009, 4609, 259585, 2391, 2837, 11042, 5177, 5499, 3964, 246795, 4900 }, -- Yelmak, Bena Winterhoof, Doctor Marsh, Master Mycologist Shurome, Serge Hinott, Jaxin Chong, Sylvanna Forestmoon, Tally Berryfizz, Lilyssia Nightbreeze, Kylanna, Linzy Blackbolt, Alchemist Narett
    [3] = { 4611, 259585, 4160, 246795 }, -- Doctor Herbert Halsey, Master Mycologist Shurome, Ainethil, Linzy Blackbolt
    [4] = { 259585, 1386, 7948 }, -- Master Mycologist Shurome, Rogvar, Kylanna Windwhisper
  },
  [8] = { -- Tailoring
    [1] = { 2855, 11051, 11048, 3484, 3523, 252380, 251991, 11050, 1703, 1300, 251972, 4193, 1103 }, -- Snang, Vhan, Victor Ward, Kil'hala, Bowen Brisboise, Othesia Evengale, Taleen Shimmerthread, Trianna, Uthrar Threx, Lawrence Schneider, Charles Worth, Grondal Moonbreeze, Eldrin
    [2] = { 3363, 3004, 11049, 2627, 3704, 252380, 251991, 4159, 5153, 5567, 251972 }, -- Magar, Tepa, Rhiannon Davis, Grarnik Goodstitch, Mahani, Othesia Evengale, Taleen Shimmerthread, Me'lynn, Jormund Stonebrow, Sellandus, Charles Worth
    [3] = { 4576, 1346, 251972 }, -- Josef Gregorian, Georgio Bolero, Charles Worth
    [4] = { 2399, 11052 }, -- Daryl Stack, Timothy Worthington
  },
  [9] = { -- Engineering
    [1] = { 2857, 4586, 11025, 249235, 10993, 3494, 251684, 11028, 11026, 11037, 1702, 3290 }, -- Thund, Graham Van Talen, Mukdrak, Kaylaena Springwhisper, Twizwick Sprocketgrind, Tinkerwiz, Strange Hermit, Jemma Quikswitch, Sprite Jumpsprocket, Jenna Lemkenilli, Bronk Guzzlegear, Deek Fizzlebizz
    [2] = { 3412, 11031, 249235, 11029, 5518, 1676 }, -- Nogg, Franklin Lloyd, Kaylaena Springwhisper, Trixie Quikswitch, Lilliam Sparkspindle, Finbus Geargrind
    [3] = { 11017, 249235, 5174 }, -- Roxxik, Kaylaena Springwhisper, Springspindle Fizzlegear
    [4] = { 249235, 8736 }, -- Kaylaena Springwhisper, Buzzek Bracketswing
  },
  [10] = { -- Enchanting
    [1] = { 11066, 11071, 11067, 266881, 5695, 257004, 257020, 11070, 11065, 11068, 251978, 3606 }, -- Jhag, Mot Dawnstrider, Malcomb Wynn, Pa'zula, Vance Undergloom, Eaysaa Brightgust, Nasalanna Windsinger, Lalina Summermoon, Thonys Pillarstone, Betty Quin, Vanessa Sellers, Alanna Raveneye
    [2] = { 3345, 3011, 4616, 4213, 5157, 1317, 251978, 7949 }, -- Godan, Teg Dawnstrider, Lavinia Crowe, Taladan, Gimble Thistlefuzz, Lucan Cordell, Vanessa Sellers, Xylinnia Starshine
    [3] = { 11074, 251978, 11072, 259287 }, -- Hgarth, Vanessa Sellers, Kitta Firewind, Melanie Sable
    [4] = { 11073 }, -- Annora
  },
}

-- the lists replace the generated ones; and a trainer recipe is taught only by trainers who teach its rank or a higher
-- one (the guides: "any Expert Leatherworker trainer and above" for the recipes from 75) - the others come off its list
-- (never all of them)
do
  local top = {} -- [profession][npc] = the highest rank they teach
  for p, ranks in pairs(NS.RANK_TRAINERS_FOREVER) do
    NS.RANK_TRAINERS = NS.RANK_TRAINERS or {}
    NS.RANK_TRAINERS[p] = ranks
    top[p] = {}
    for r, ids in pairs(ranks) do
      for _, id in ipairs(ids) do if (top[p][id] or 0) < r then top[p][id] = r end end
    end
  end
  -- Shen'dralas (Dire Maul): Jarael and Melanori teach only after a quest chain - not sent there
  top[3][255721], top[8][255724] = 0, 0
  if NS.TAUGHT_BY and NS.RECIPES then
    for sid, ids in pairs(NS.TAUGHT_BY) do
      local rec = NS.RECIPES[sid]
      local t = rec and top[rec[1]]
      if t then
        local req = rec[3] or 0
        local tier = req >= 225 and 4 or req >= 150 and 3 or req >= 75 and 2 or 1
        local keep = {}
        for _, id in ipairs(ids) do
          if (t[id] or 4) >= tier then keep[#keep + 1] = id end -- (a trainer not on the lists: kept)
        end
        if #keep > 0 and #keep < #ids then NS.TAUGHT_BY[sid] = keep end
      end
    end
  end
end
