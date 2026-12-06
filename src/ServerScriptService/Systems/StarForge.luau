-- StarForge (ModuleScript in ServerScriptService.Systems)
-- The Rebirth 5 wing: forge comets of one rarity into a higher Forged Star.

local StarForge = {}

local Config, PlayerData, Notify, Fx
local upLevel, applySpeed, storeComet, renderPlot, refreshAttributes, carrying

local function now(): number
	return os.time()
end

-- Star Forge: load the comet you carry (Inputs of one rarity start a burn), or collect a
-- finished Forged Star, which is stored like a comet brought home. Numbers: Config.StarForge
local function forgeLevel(data)
	return Config.StarForge.Levels[upLevel(data, "Forge")] or Config.StarForge.Levels[0]
end

local function forgeText(data): string
	local f = data.Forge
	if f and f.ReadyAt then
		local left = f.ReadyAt - os.time()
		return left > 0 and ("Star Forge\nForged %s in %d s"):format(f.Out, left) or ("Star Forge\nForged %s ready! (E)"):format(f.Out)
	elseif f and f.Rarity then
		return ("Star Forge\n%d/%d %s"):format(f.Count, Config.StarForge.Inputs, f.Rarity)
	end
	return ("Star Forge\nBring %d comets of one rarity"):format(Config.StarForge.Inputs)
end

local function rollBooster()
	local total = 0
	for _, b in Config.StarForge.Boosters do
		total += b.Weight
	end
	local pick = math.random() * total
	for _, b in Config.StarForge.Boosters do
		pick -= b.Weight
		if pick <= 0 then
			return b
		end
	end
	return Config.StarForge.Boosters[1]
end

local function applyBooster(player: Player, data, booster, fusedRarity: string): string
	if booster.Kind == "Income" then
		data.IncomeBoostMult = booster.Mult
		data.IncomeBoostUntil = math.max(now(), data.IncomeBoostUntil or 0) + booster.Seconds
	elseif booster.Kind == "Speed" then
		data.SpeedBoostAmount = math.max(booster.Amount, data.SpeedBoostUntil > now() and data.SpeedBoostAmount or 0)
		data.SpeedBoostUntil = math.max(now(), data.SpeedBoostUntil) + booster.Seconds
		applySpeed(player)
	elseif booster.Kind == "Comet" then
		storeComet(player, fusedRarity)
	end
	return booster.Name
end

local function useForge(player: Player)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	local data = profile.Data
	if not (data.Built and data.Built.Forge) then
		return
	end
	local f = data.Forge or {}
	data.Forge = f
	if f.ReadyAt then
		if os.time() < f.ReadyAt then
			Notify:FireClient(player, ("The forge is still burning: %d s left."):format(f.ReadyAt - os.time()))
			return
		end
		local name = "Forged " .. f.Out
		local message = storeComet(player, name)
		if f.Booster then
			message ..= "  Booster: " .. f.Booster .. "!"
		end
		data.Forge = nil
		renderPlot(player)
		refreshAttributes(player)
		Fx:FireClient(player, "Upgrade")
		Notify:FireClient(player, message, "Good")
		return
	end
	local comet = carrying[player]
	if not comet then
		Notify:FireClient(player, (string.gsub(forgeText(data), "\n", ": ")))
		return
	end
	local rarityName = comet:GetAttribute("Rarity") :: string?
	if not rarityName then
		return
	end
	local idx = Config.RarityIndex(rarityName)
	if Config.IsForged(rarityName) then
		Notify:FireClient(player, "A Forged Star can't be forged again.", "Bad")
		return
	elseif idx >= #Config.Rarities then
		Notify:FireClient(player, "Singularity is already the top rarity.", "Bad")
		return
	elseif f.Rarity and f.Rarity ~= rarityName then
		Notify:FireClient(player, ("The forge is loaded with %s comets. Bring %s, or place this one."):format(f.Rarity, f.Rarity), "Bad")
		return
	end
	carrying[player] = nil
	comet:Destroy()
	applySpeed(player)
	f.Rarity = rarityName
	f.Count = (f.Count or 0) + 1
	if f.Count >= Config.StarForge.Inputs then
		local lv = forgeLevel(data)
		local double = math.random() < lv.Double
		f.Out = Config.Rarities[math.min(#Config.Rarities, idx + (double and 2 or 1))].Name
		f.ReadyAt = os.time() + lv.Burn
		f.Booster = math.random() < lv.Booster and applyBooster(player, data, rollBooster(), rarityName) or nil
		f.Rarity, f.Count = nil, nil
		local extra = (double and "  DOUBLE TIER-UP!" or "") .. (f.Booster and ("  Booster: " .. f.Booster .. "!") or "")
		Notify:FireClient(player, ("Forging a Forged %s! Ready in %d s.%s"):format(f.Out, lv.Burn, extra), "Good")
	else
		Notify:FireClient(player, ("%d/%d %s comets in the forge."):format(f.Count, Config.StarForge.Inputs, rarityName), "Good")
	end
	renderPlot(player)
	refreshAttributes(player)
end

function StarForge.Init(ctx)
	Config, PlayerData, Notify, Fx = ctx.Config, ctx.PlayerData, ctx.Notify, ctx.Fx
	upLevel, applySpeed, storeComet, renderPlot, refreshAttributes, carrying = ctx.UpLevel, ctx.ApplySpeed, ctx.StoreComet, ctx.RenderPlot, ctx.RefreshAttributes, ctx.Carrying
	ctx.Stations.ForgeCore = {
		Action = "Use forge",
		Object = "Star Forge",
		Owner = "forge",
		Label = { Size = UDim2.fromOffset(200, 56), Offset = Vector3.new(0, 5, 0), Color = Color3.fromRGB(255, 200, 120) },
		Use = useForge,
		Tick = function(_, data, _, text)
			text.Text = forgeText(data)
		end,
	}
end

return StarForge
