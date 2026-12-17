local ADDON, NS = ...

-- Professionator: where some recipes are learned. The recipes themselves come from the
-- Forever client (Data.lua, tools/mcf.py); what a profession window shows in game goes over them (db.reagents, db.obs).

-- Where a recipe is learned when it is not an ordinary trainer's
NS.RECIPE_SOURCE = {
  [11459] = "Recipe from a vendor: Alchemist Pestlezugg", -- Philosopher's Stone
  [17553] = "Recipe from a vendor: Ulthir (Alliance) or Algernon (Horde)", -- Superior Mana Potion
  [10013] = "Plans from a vendor: Magnus Frostwake", -- Ebon Shiv
  [16969] = "Plans from a vendor: Magnus Frostwake", -- Ornate Thorium Handaxe
  [13419] = "Formula from a vendor: Dalria (Alliance) or Kulwia (Horde)", -- 13419
  [13536] = "Formula from a vendor: Dalria (Alliance) or Kulwia (Horde)", -- 13536
  [25127] = "Formula from a vendor (also Lokhtos Darkbargainer)", -- 25127
  [20017] = "Formula from a vendor: Mythrin'dir (Alliance) or Daniel Bartlett (Horde)", -- 20017
  [20051] = "Formula from a vendor: Lorelae Wintersong", -- 20051
  [20015] = "Formula from a vendor: Lorelae Wintersong", -- 20015
  [19791] = "Schematic from a vendor: Gearcutter Cogspinner (Alliance) or Sovik (Horde)", -- Thorium Widget
  [19795] = "Schematic from a vendor: Xizzer Fizzbolt", -- Thorium Tube
  [3778] = "Pattern from a vendor: Rikqiz", -- Gem-studded Leather Belt
  [19049] = "Pattern from a vendor: Leonard Porter (Alliance) or Werg Thickblade (Horde)", -- Wicked Leather Gauntlets
  [19048] = "Pattern from a vendor: Zannok Hidepiercer", -- Heavy Scorpid Bracers
  [19088] = "Pattern from a vendor: Zannok Hidepiercer", -- Heavy Scorpid Helm
  [18409] = "Pattern from a vendor: Darnall", -- Runecloth Cloak
  [18423] = "Pattern from a vendor: Darnall", -- Runecloth Boots
  [23662] = "Pattern from a vendor: Meilosh", -- Wisdom of the Timbermaw
  [7753] = "Recipe from a vendor: Tharynn Bouden (Alliance) or Naal Mistrunner (Horde)", -- Longjaw Mud Snapper
  [7755] = "Recipe from a vendor: Kilxx", -- Bristle Whisker Catfish
  [20916] = "Recipe from a vendor: Kelsey Yance", -- Mithril Head Trout
  [18238] = "Recipe from a vendor: Gikkix", -- Spotted Yellowtail
  [18246] = "Recipe from a vendor: Vivianna (Alliance) or Sheendra Tallgrass (Horde)", -- Mightfish Steak
  [7929] = "Manual from a vendor: Deneb Walker (Alliance) or Balai Lok'Wein (Horde)", -- Heavy Silk Bandage
  [10840] = "Manual from a vendor: Deneb Walker (Alliance) or Balai Lok'Wein (Horde)", -- Mageweave Bandage
  [10841] = "Trainer: Doctor Gustaf VanHowzen (Theramore) or Doctor Gregory Victor (Hammerfall)", -- Heavy Mageweave Bandage
  [18629] = "Trainer: Doctor Gustaf VanHowzen (Theramore) or Doctor Gregory Victor (Hammerfall)", -- Runecloth Bandage
  [18630] = "Trainer: Doctor Gustaf VanHowzen (Theramore) or Doctor Gregory Victor (Hammerfall)", -- Heavy Runecloth Bandage
}
