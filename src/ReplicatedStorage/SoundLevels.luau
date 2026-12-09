-- SoundLevels (ModuleScript in ReplicatedStorage)
-- Every sound's base volume: the real volume with the player's sliders at 100%.
-- Final = Volume x Sound Effects slider (Music: Music slider) x Main.
-- Tune by ear with the admin Sound Panel (F7); its Export prints the table below.
return {
	Alarm = { Volume = 0.32, Category = "Alarm", Desc = "Warnings: your base is being raided", Id = "rbxassetid://80890994815283" },
	Bonk = { Volume = 0.26, Category = "SFX", Desc = "Bat hit", Id = "rbxassetid://137499859855978" },
	Chime = { Volume = 0.62, Category = "SFX", Desc = "Showers and rebirths", Id = "rbxassetid://4612374393", Speed = 0.75 },
	Click = { Volume = 1.2, Category = "UI", Desc = "Menu buttons", Id = "rbxassetid://88442833509532" },
	Deposit = { Volume = 0.2, Category = "SFX", Desc = "Banking a comet", Id = "rbxassetid://4612377122" },
	Footstep = { Volume = 0.92, Category = "SFX", Desc = "Your steps (custom mover)", Id = "rbxasset://sounds/action_footsteps_plastic.mp3", Region = { 0.035, 0.13 } },
	Impact = { Volume = 0.34, Category = "SFX", Desc = "Comet landing", Id = "rbxassetid://138533090376585" },
	Music = { Volume = 0.02, Category = "Music", Desc = "Background playlist" },
	Pickup = { Volume = 0.14, Category = "SFX", Desc = "Catching a comet", Id = "rbxassetid://4612374393" },
	Purchase = { Volume = 0.16, Category = "SFX", Desc = "Buying something", Id = "rbxassetid://134810204798705" },
	Swing = { Volume = 0.26, Category = "SFX", Desc = "Bat swing", Id = "rbxassetid://85027090379188" },
}
