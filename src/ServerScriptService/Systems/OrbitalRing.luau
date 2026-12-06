-- OrbitalRing (ModuleScript in ServerScriptService.Systems)
-- The Rebirth 6 wing: chain deliveries to charge the ring, then fire it for boosted income.

local Players = game:GetService("Players")
local BaseBuild = require(script.Parent.Parent:WaitForChild("BaseBuild"))

local OrbitalRing = {}

local Config, PlayerData, Notify, Map
local upLevel, refreshAttributes, getRoot

local function now(): number
	return os.time()
end

-- Orbital Ring (Rebirth 6 wing): comets brought home within the level's Window seconds of each
-- other build a chain; at Links the ring is charged, and its owner presses it for Seconds of
-- x Mult income while arena comets near them slide toward them. Numbers: Config.OrbitalRing
local ringChain = {} -- [Player] = { Count = links, At = os.clock() of the last delivery }

local function ringLevel(data)
	return Config.OrbitalRing.Levels[upLevel(data, "Ring")] or Config.OrbitalRing.Levels[0]
end

local function ringChainCount(player: Player, data): number
	local c = ringChain[player]
	if not c then
		return 0
	end
	local lv = ringLevel(data)
	if c.Count >= lv.Links then
		return lv.Links -- a charged ring keeps its charge until it's used
	end
	return os.clock() - c.At <= lv.Window and c.Count or 0
end

local function ringText(player: Player, data): string
	local lv = ringLevel(data)
	local left = (data.RingUntil or 0) - now()
	if left > 0 then
		return ("Orbital Ring\nACTIVE: x%d income, %d s"):format(Config.OrbitalRing.Mult, left)
	end
	local n = ringChainCount(player, data)
	if n >= lv.Links then
		return "Orbital Ring\nCHARGED! Press E"
	end
	return ("Orbital Ring\nChain %d/%d\nBring comets home %d s apart"):format(n, lv.Links, lv.Window)
end

-- Counts a delivery toward the chain. Returns text for the deposit message.
local function ringOnDeposit(player: Player): string
	local profile = PlayerData.Get(player)
	local data = profile and profile.Data
	if not data or not (data.Built and data.Built.Ring) or (data.RingUntil or 0) > now() then
		return ""
	end
	local lv = ringLevel(data)
	local n = ringChainCount(player, data)
	if n >= lv.Links then
		return ""
	end
	n += 1
	ringChain[player] = { Count = n, At = os.clock() }
	if n >= lv.Links then
		Notify:FireClient(player, "Orbital Ring CHARGED! Press it in your Refinery wing.", "Big")
	end
	return ("  Ring chain %d/%d"):format(n, lv.Links)
end

local function useRing(player: Player)
	local profile = PlayerData.Get(player)
	local data = profile and profile.Data
	if not data or not (data.Built and data.Built.Ring) then
		return
	end
	local lv = ringLevel(data)
	if (data.RingUntil or 0) > now() then
		Notify:FireClient(player, "The Orbital Ring is already active.")
		return
	elseif ringChainCount(player, data) < lv.Links then
		Notify:FireClient(player, ("Charge the ring first: bring %d comets home, each within %d s of the last."):format(lv.Links, lv.Window), "Bad")
		return
	end
	ringChain[player] = nil
	data.RingUntil = now() + lv.Seconds
	refreshAttributes(player)
	Notify:FireClient(player, ("ORBITAL RING! x%d income for %d s, and comets near you drift your way."):format(Config.OrbitalRing.Mult, lv.Seconds), "Big")
end

-- While a player's ring is active, arena comets within PullRadius slide toward them
function OrbitalRing.Start()
	local cfg = Config.OrbitalRing
	while true do
		local dt = task.wait(0.1)
		for _, player in Players:GetPlayers() do
			local profile = PlayerData.Get(player)
			local root = getRoot(player)
			if profile and root and (profile.Data.RingUntil or 0) > now() then
				for _, comet in Map.Comets:GetChildren() do
					if comet:IsA("BasePart") and comet:GetAttribute("State") == "Arena" then
						-- shortcut: slides flat at the comet's own height; drop to the ground if the crater floor needs it
						local offset = Vector3.new(root.Position.X - comet.Position.X, 0, root.Position.Z - comet.Position.Z)
						local d = offset.Magnitude
						if d > 4 and d < cfg.PullRadius then
							comet.CFrame += offset.Unit * math.min(d - 4, cfg.PullSpeed * dt)
						end
					end
				end
			end
		end
	end
end

function OrbitalRing.Init(ctx)
	Config, PlayerData, Notify, Map = ctx.Config, ctx.PlayerData, ctx.Notify, ctx.Map
	upLevel, refreshAttributes, getRoot = ctx.UpLevel, ctx.RefreshAttributes, ctx.GetRoot
	table.insert(ctx.DepositHooks, ringOnDeposit)
	ctx.Events.Rebirth:Connect(function(player)
		ringChain[player] = nil
	end)
	ctx.Events.PlayerRemoving:Connect(function(player)
		ringChain[player] = nil
	end)
	ctx.Stations.RingConsole = {
		Action = "Fire ring",
		Object = "Orbital Ring",
		Owner = "Orbital Ring",
		Label = { Size = UDim2.fromOffset(220, 66), Offset = Vector3.new(0, 4, 0), Color = Color3.fromRGB(150, 210, 255) },
		Use = useRing,
		Every = 0.5,
		-- the ring's 10 segments light up with the chain; all of them glow while it's active
		Tick = function(player, data, plot, text)
			text.Text = ringText(player, data)
			local lv = ringLevel(data)
			local active = (data.RingUntil or 0) > now()
			local lit = active and 10 or math.floor(ringChainCount(player, data) / lv.Links * 10)
			for i = 1, 10 do
				local seg = plot.UpgradeVisuals:FindFirstChild("RingSeg" .. i)
				if seg and seg:IsA("BasePart") then
					seg.Material = i <= lit and Enum.Material.Neon or Enum.Material.Metal
					seg.Color = i <= lit and (active and Color3.fromRGB(255, 220, 120) or Color3.fromRGB(120, 200, 255)) or BaseBuild.Palette.Steel
				end
			end
		end,
	}
end

return OrbitalRing
