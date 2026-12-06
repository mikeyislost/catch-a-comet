-- StarCrate (ModuleScript in StarterPlayerScripts.Controllers)
-- The crate window: odds for every item before you open, pity counter, Star Tokens, Open button.
-- Sets ctx.OpenCrates for other controllers (the Weekly Set window links here).

local StarCrate = {}

local TIER_COLORS = {
	Common = Color3.fromRGB(170, 190, 210),
	Rare = Color3.fromRGB(70, 150, 255),
	Epic = Color3.fromRGB(180, 90, 255),
	Legendary = Color3.fromRGB(255, 170, 40),
}

function StarCrate.Init(ctx)
	local Config, player, COLORS = ctx.Config, ctx.Player, ctx.COLORS
	local key = Config.CrateOrder[1]
	local crate = Config.Crates[key]

	local window, body = ctx.MakeWindow(crate.Name, 470)
	local y = 0
	local total = 0
	for _, t in crate.Tiers do
		total += t.Weight
	end
	-- Odds shown before opening (Roblox rules ask for this on paid random items; we show it anyway)
	for _, t in crate.Tiers do
		local names = {}
		for _, cat in Config.CosmeticCategories do
			for _, item in Config.Cosmetics[cat.Key] or {} do
				if item.Crate == key and item.Tier == t.Name then
					table.insert(names, item.Name .. " " .. string.lower((string.gsub(cat.Name, "s$", ""))))
				end
			end
		end
		local pct = t.Weight / total * 100
		local head = ctx.Label(body, ("%s  %g%%"):format(t.Name, math.floor(pct * 10 + 0.5) / 10), UDim2.new(1, 0, 0, 22), UDim2.fromOffset(0, y), TIER_COLORS[t.Name])
		head.TextXAlignment = Enum.TextXAlignment.Left
		local each = math.floor(pct / #names * 10 + 0.5) / 10
		local list = ctx.Label(body, ("%s  (%g%% each)"):format(table.concat(names, ", "), each), UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, y + 22), COLORS.Muted)
		list.TextWrapped = true
		local cap = Instance.new("UITextSizeConstraint")
		cap.MaxTextSize = 16 -- same size on every row
		cap.Parent = list
		list.TextXAlignment = Enum.TextXAlignment.Left
		y += 62
	end
	local status = ctx.Label(body, "", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, y), COLORS.Text)
	status.TextWrapped = true
	status.TextXAlignment = Enum.TextXAlignment.Left
	local result = ctx.Label(body, "", UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, y + 44), COLORS.Gold)
	local openButton = ctx.Button(body, ("OPEN  ·  %d Star Tokens"):format(crate.Cost), UDim2.new(1, 0, 0, 50), UDim2.fromOffset(0, y + 76), COLORS.Good)

	local function paint()
		local tokens = player:GetAttribute("StarTokens") or 0
		local left = crate.Pity - (player:GetAttribute("CratePity_" .. key) or 0)
		status.Text = ("Star Tokens: %d. Epic or better guaranteed within %d open%s. Duplicates refund tokens."):format(tokens, left, left == 1 and "" or "s")
		openButton.BackgroundColor3 = tokens >= crate.Cost and COLORS.Good or COLORS.Muted
	end
	player:GetAttributeChangedSignal("StarTokens"):Connect(paint)
	player:GetAttributeChangedSignal("CratePity_" .. key):Connect(paint)
	openButton.MouseButton1Click:Connect(function()
		ctx.Request:FireServer("OpenCrate", key)
	end)
	ctx.OnFx("CrateResult", function(r)
		result.TextColor3 = TIER_COLORS[r.Tier] or COLORS.Gold
		result.Text = r.Duplicate and ("%s %s (duplicate, +%d tokens)"):format(string.upper(r.Tier), r.Name, r.Refund) or ("%s: %s! Equip in Customize."):format(string.upper(r.Tier), r.Name)
		ctx.Play((r.Tier == "Epic" or r.Tier == "Legendary") and "Deposit" or "Pickup")
	end)

	ctx.OpenCrates = function()
		paint()
		result.Text = ""
		ctx.ShowWindow(window)
	end
end

return StarCrate
