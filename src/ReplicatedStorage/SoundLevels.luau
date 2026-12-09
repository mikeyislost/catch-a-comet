-- SoundLevels (ModuleScript in ReplicatedStorage)
-- Every sound's base volume: the real volume with the player's sliders at 100%.
-- Final = Volume x Sound Effects slider (Music: Music slider) x Main.
-- Tune by ear with the admin Sound Panel (F7); its Export prints the table below.
return {
	Alarm = { Volume = 0.16, Category = "Alarm", Desc = "Warnings: your base is being raided", Id = "rbxassetid://80890994815283" },
	Bonk = { Volume = 0.13, Category = "SFX", Desc = "Bat hit", Id = "rbxassetid://137499859855978" },
	Chime = { Volume = 0.31, Category = "SFX", Desc = "Showers and rebirths", Id = "rbxassetid://4612374393", Speed = 0.75 },
	Click = { Volume = 0.6, Category = "UI", Desc = "Menu buttons", Id = "rbxassetid://88442833509532" },
	Deposit = { Volume = 0.1, Category = "SFX", Desc = "Banking a comet", Id = "rbxassetid://4612377122" },
	Footstep = { Volume = 0.46, Category = "SFX", Desc = "Your steps (custom mover)", Id = "rbxasset://sounds/action_footsteps_plastic.mp3", Region = { 0.035, 0.13 } },
	Impact = { Volume = 0.17, Category = "SFX", Desc = "Comet landing", Id = "rbxassetid://138533090376585" },
	Music = { Volume = 0.01, Category = "Music", Desc = "Background playlist" },
	Pickup = { Volume = 0.07, Category = "SFX", Desc = "Catching a comet", Id = "rbxassetid://4612374393" },
	Purchase = { Volume = 0.08, Category = "SFX", Desc = "Buying something", Id = "rbxassetid://134810204798705" },
	Swing = { Volume = 0.13, Category = "SFX", Desc = "Bat swing", Id = "rbxassetid://85027090379188" },
}
