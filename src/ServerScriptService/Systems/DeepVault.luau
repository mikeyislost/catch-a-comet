-- DeepVault (ModuleScript in ServerScriptService.Systems)
-- The Rebirth 7 wing: bank comets safe from thieves; they earn more the longer they stay.

local BaseBuild = require(script.Parent.Parent:WaitForChild("BaseBuild"))

local DeepVault = {}

local Config, PlayerData, Notify, Fx
local upLevel, earn, applySpeed, sellValue, refreshAttributes, carrying

local function now(): number
	return os.time()
end

-- Deep Vault (Rebirth 7 wing): bank the comet you carry (safe from thieves, earns into the vault
-- with a growing multiplier, offline too), or press empty-handed to collect. Numbers: Config.DeepVault
local function deepLevel(data)
	return Config.DeepVault.Levels[upLevel(data, "Deep")] or Config.DeepVault.Levels[0]
end

local function deepBanked(data): number
	local max = deepLevel(data).Max
	local paid = data.DeepVaultPaid or 0
	local stop = math.min(now(), paid + Config.DeepVault.CapHours * 3600)
	local total = 0
	for _, e in data.DeepVault or {} do
		total += Config.DeepVaultEarned(Config.GetRarity(e.R).Rate, e.At, math.max(e.At, paid), stop, max)
	end
	return math.floor(total)
end

local function deepText(data): string
	local vault = data.DeepVault or {}
	local slots = deepLevel(data).Slots
	if #vault == 0 then
		return ("Deep Vault  0/%d\nBank a comet here"):format(slots)
	end
	return ("Deep Vault  %d/%d\n%s banked (E)"):format(#vault, slots, Config.FormatNumber(deepBanked(data)))
end

local function useDeep(player: Player)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	local data = profile.Data
	if not (data.Built and data.Built.Deep) then
		return
	end
	data.DeepVault = data.DeepVault or {}
	local vault = data.DeepVault
	local comet = carrying[player]
	if not comet then
		local amount = deepBanked(data)
		if amount <= 0 then
			Notify:FireClient(player, "Carry a comet here to bank it in the Deep Vault. Banked comets are safe and earn more the longer they stay.")
			return
		end
		earn(data, amount)
		data.DeepVaultPaid = now()
		refreshAttributes(player)
		Fx:FireClient(player, "Upgrade")
		Notify:FireClient(player, ("Collected %s Stardust from the Deep Vault!"):format(Config.FormatNumber(amount)), "Good")
		return
	end
	local rarityName = comet:GetAttribute("Rarity") :: string?
	if not rarityName then
		return
	end
	local note = ""
	if #vault == 0 then
		data.DeepVaultPaid = now() -- nothing was earning, so the collect window starts now
	elseif #vault >= deepLevel(data).Slots then
		-- full: pay out what's banked, then swap out the worst comet if this one is better
		local worst, worstRate = 1, math.huge
		for i, e in vault do
			local rate = Config.GetRarity(e.R).Rate
			if rate < worstRate then
				worst, worstRate = i, rate
			end
		end
		if Config.GetRarity(rarityName).Rate <= worstRate then
			Notify:FireClient(player, "The Deep Vault is full of better comets. Place this one on a pad.", "Bad")
			return
		end
		local sold = vault[worst].R
		local paid = deepBanked(data) + sellValue(sold)
		earn(data, paid)
		data.DeepVaultPaid = now()
		table.remove(vault, worst)
		note = ("  Swapped out a %s (+%s Stardust)."):format(sold, Config.FormatNumber(paid))
	end
	carrying[player] = nil
	comet:Destroy()
	applySpeed(player)
	if not Config.IsForged(rarityName) then
		data.Discovered[rarityName] = true
	end
	data.ResearchPoints = (data.ResearchPoints or 0) + Config.RarityIndex(rarityName)
	table.insert(vault, { R = rarityName, At = now() })
	refreshAttributes(player)
	Fx:FireClient(player, "Upgrade")
	Notify:FireClient(player, ("%s banked in the Deep Vault (%d/%d): safe from thieves.%s"):format(rarityName, #vault, deepLevel(data).Slots, note), "Good")
end

function DeepVault.Init(ctx)
	Config, PlayerData, Notify, Fx = ctx.Config, ctx.PlayerData, ctx.Notify, ctx.Fx
	upLevel, earn, applySpeed, sellValue, refreshAttributes, carrying = ctx.UpLevel, ctx.Earn, ctx.ApplySpeed, ctx.SellValue, ctx.RefreshAttributes, ctx.Carrying
	ctx.Stations.DeepDoor = {
		Action = "Use vault",
		Object = "Deep Vault",
		Owner = "Deep Vault",
		Label = { Size = UDim2.fromOffset(220, 60), Offset = Vector3.new(0, 12.5, 0), Color = Color3.fromRGB(255, 210, 110) }, -- clear of the bunker roof
		Use = useDeep,
		-- one lamp per slot: lit in the banked comet's colour
		Tick = function(_, data, plot, text)
			text.Text = deepText(data)
			local vault = data.DeepVault or {}
			for i = 1, 8 do
				local lamp = plot.UpgradeVisuals:FindFirstChild("DeepSlot" .. i)
				if lamp and lamp:IsA("BasePart") then
					local e = vault[i]
					lamp.Material = e and Enum.Material.Neon or Enum.Material.Metal
					lamp.Color = e and Config.GetRarity(e.R).Color or (i <= deepLevel(data).Slots and BaseBuild.Palette.Steel or BaseBuild.Palette.Dark)
				end
			end
		end,
	}
end

return DeepVault
