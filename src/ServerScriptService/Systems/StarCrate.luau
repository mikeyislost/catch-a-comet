-- StarCrate (ModuleScript in ServerScriptService.Systems)
-- Crates opened with Star Tokens (Config.Crates): a tier by weight, then an item in that tier.
-- Pity guarantees Epic+ every Pity opens; a duplicate refunds Star Tokens.

local StarCrate = {}

local ctx

-- { { Id = "Cat.Key", Name, Tier } } for every item in this crate
local function itemsOf(crateKey: string)
	local list = {}
	for _, cat in ctx.Config.CosmeticCategories do
		for _, item in ctx.Config.Cosmetics[cat.Key] or {} do
			if item.Crate == crateKey then
				table.insert(list, { Id = cat.Key .. "." .. item.Key, Name = item.Name .. " " .. string.lower((string.gsub(cat.Name, "s$", ""))), Tier = item.Tier })
			end
		end
	end
	return list
end

local function rollTier(crate, epicPlus: boolean)
	local total = 0
	for i, t in crate.Tiers do
		if not epicPlus or i >= 3 then
			total += t.Weight
		end
	end
	local r = math.random() * total
	for i, t in crate.Tiers do
		if not epicPlus or i >= 3 then
			r -= t.Weight
			if r <= 0 then
				return t
			end
		end
	end
	return crate.Tiers[#crate.Tiers]
end

local function open(player: Player, crateKey: unknown)
	local crate = type(crateKey) == "string" and ctx.Config.Crates[crateKey]
	local profile = ctx.PlayerData.Get(player)
	if not crate or not profile then
		return
	end
	local data = profile.Data
	if (data.StarTokens or 0) < crate.Cost then
		ctx.Notify:FireClient(player, ("You need %d Star Tokens. Earn them from the weekly set and Shower Scanners."):format(crate.Cost), "NotEnough")
		return
	end
	data.StarTokens -= crate.Cost
	data.CratePity = data.CratePity or {}
	local count = (data.CratePity[crateKey] or 0) + 1
	local tier = rollTier(crate, count >= crate.Pity)
	local pool = {}
	for _, item in itemsOf(crateKey) do
		if item.Tier == tier.Name then
			table.insert(pool, item)
		end
	end
	local item = pool[math.random(#pool)]
	data.CratePity[crateKey] = (tier.Name == "Epic" or tier.Name == "Legendary") and 0 or count
	local owned = data.Cosmetics.Owned
	local duplicate = owned[item.Id] == true
	if duplicate then
		data.StarTokens += tier.Refund
	else
		owned[item.Id] = true
	end
	ctx.Track(player, "CrateOpen", 1, tier.Name)
	ctx.Fx:FireClient(player, "CrateResult", { Name = item.Name, Tier = tier.Name, Duplicate = duplicate, Refund = tier.Refund })
	if tier.Name == "Legendary" then
		ctx.NotifyAll(("%s opened a LEGENDARY %s!"):format(player.DisplayName, item.Name), "Big")
	end
	ctx.RefreshAttributes(player)
end

function StarCrate.Init(c)
	ctx = c
	for key, crate in ctx.Config.Crates do
		for _, t in crate.Tiers do
			local n = 0
			for _, item in itemsOf(key) do
				n += item.Tier == t.Name and 1 or 0
			end
			assert(n > 0, ("Crate %s has no %s items"):format(key, t.Name))
		end
	end
	ctx.Net.On("OpenCrate", open)
	table.insert(ctx.AttributeProviders, function(player: Player, data)
		for key in ctx.Config.Crates do
			player:SetAttribute("CratePity_" .. key, (data.CratePity or {})[key] or 0)
		end
	end)
end

return StarCrate
