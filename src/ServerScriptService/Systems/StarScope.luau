-- StarScope (ModuleScript in ServerScriptService.Systems)
-- The Dome's telescope: mark a rival base; stealing from it pays a heist bonus.

local Players = game:GetService("Players")

local StarScope = {}

local Config, PlayerData, Notify, Fx
local upLevel, incomeRate, earn, isShielded, track, record

local function now(): number
	return os.time()
end

-- Star Scope (the Dome, B11): mark a rival base; a heist on it pays a bonus. Config.StarScope
local scopeMark = {} -- [Player] = { Target = Player, Until = unix time }
local scopeReady = {} -- [Player] = unix time
local scopeLast = {} -- [Player] = UserId of the last base they marked (no marking it twice in a row)

local function heistSeconds(data): number
	return Config.StarScope.HeistSeconds + Config.StarScope.PerTelescope * math.max(0, upLevel(data, "Telescope") - 8)
end

-- x(their income / yours), 1..LeaderMax: robbing someone richer pays more
local function leaderMult(thiefData, targetData): number
	return math.clamp(incomeRate(targetData) / math.max(incomeRate(thiefData), 1), 1, Config.StarScope.LeaderMax)
end

local function clearMark(player: Player)
	scopeMark[player] = nil
	player:SetAttribute("ScopeTarget", nil)
end

local function bestComet(data): string?
	local best, bestRate = nil, -1
	for _, r in data.Comets do
		local rate = Config.GetRarity(r).Rate
		if rate > bestRate then
			best, bestRate = r, rate
		end
	end
	return best
end

local function useScope(player: Player)
	local profile = PlayerData.Get(player)
	if not (profile and profile.Data.Built and profile.Data.Built.B11) then
		return
	end
	local rivals = {}
	for _, other in Players:GetPlayers() do
		local p = other ~= player and PlayerData.Get(other)
		if p then
			table.insert(rivals, { Id = other.UserId, Name = other.DisplayName, Best = bestComet(p.Data), Count = #p.Data.Comets, Shielded = isShielded(other), New = (p.Data.GraceLeft or 0) > 0, Last = scopeLast[player] == other.UserId, Mult = leaderMult(profile.Data, p.Data) })
		end
	end
	local mark = scopeMark[player]
	Fx:FireClient(player, "OpenScope", rivals, {
		Target = mark and mark.Target.DisplayName,
		MarkLeft = mark and math.max(0, mark.Until - now()) or 0,
		ReadyIn = math.max(0, (scopeReady[player] or 0) - now()),
		HeistSeconds = heistSeconds(profile.Data),
		Record = profile.Data.PvP or {},
	})
end

local function scopeMarkRequest(player: Player, targetId: unknown)
	local profile = PlayerData.Get(player)
	if not (profile and profile.Data.Built and profile.Data.Built.B11) or type(targetId) ~= "number" then
		return
	end
	if (scopeReady[player] or 0) > now() then
		Notify:FireClient(player, ("The Star Scope is recalibrating: %d s."):format(scopeReady[player] - now()))
		return
	end
	local target = Players:GetPlayerByUserId(targetId)
	local tp = target and target ~= player and PlayerData.Get(target)
	if not tp then
		Notify:FireClient(player, "That player isn't here any more.", "Bad")
		return
	end
	if #tp.Data.Comets <= 1 then
		Notify:FireClient(player, "They're down to their last comet. Nothing to steal!", "Bad")
		return
	end
	if scopeLast[player] == target.UserId then
		Notify:FireClient(player, ("You marked %s last time. Pick a different base!"):format(target.DisplayName), "Bad")
		return
	end
	if isShielded(target) then
		Notify:FireClient(player, "Their shield is up. Pick another base!", "Bad")
		return
	end
	scopeLast[player] = target.UserId
	track(player, "ScopeMark")
	local mark = { Target = target, Until = now() + Config.StarScope.MarkSeconds }
	scopeMark[player] = mark
	scopeReady[player] = now() + Config.StarScope.Cooldown
	player:SetAttribute("ScopeTarget", target.UserId) -- clients draw the pillar / the red glow
	task.delay(Config.StarScope.MarkSeconds, function()
		if scopeMark[player] == mark then
			clearMark(player)
		end
	end)
	Notify:FireClient(target, ("%s marked your base with their Star Scope! Guard your pads or raise your shield."):format(player.DisplayName), "Bad")
	Fx:FireClient(target, "Alarm")
	Notify:FireClient(player, ("Marked %s's base for %d s. Steal a comet and get it home for a heist bonus!"):format(target.DisplayName, Config.StarScope.MarkSeconds), "Good")
end

-- Deposit of a comet stolen from your marked target: one-off bonus. Returns a message suffix.
local function heistBonus(player: Player, stolenFrom: number?, rarityName: string): string
	local mark = scopeMark[player]
	local profile = PlayerData.Get(player)
	if not (stolenFrom and mark and profile and mark.Until > now() and mark.Target.UserId == stolenFrom) then
		return ""
	end
	local tp = PlayerData.Get(mark.Target)
	local mult = tp and leaderMult(profile.Data, tp.Data) or 1
	local bonus = Config.GetRarity(rarityName).Rate * heistSeconds(profile.Data) * mult
	earn(profile.Data, bonus)
	track(player, "Heist", math.floor(mult * 10) / 10)
	record(player, "Heists")
	clearMark(player)
	if mark.Target.Parent then
		Notify:FireClient(mark.Target, ("%s pulled off a heist on your base."):format(player.DisplayName), "Bad")
	end
	return ("  HEIST! +%s Stardust"):format(Config.FormatNumber(bonus))
end

function StarScope.Init(ctx)
	Config, PlayerData, Notify, Fx = ctx.Config, ctx.PlayerData, ctx.Notify, ctx.Fx
	upLevel, incomeRate, earn, isShielded, track, record = ctx.UpLevel, ctx.IncomeRate, ctx.Earn, ctx.IsShielded, ctx.Track, ctx.Record
	ctx.Net.On("ScopeMark", scopeMarkRequest)
	table.insert(ctx.DepositHooks, function(player, rarityName, stolenFrom)
		local note = heistBonus(player, stolenFrom, rarityName)
		return note, note ~= ""
	end)
	ctx.Events.PlayerRemoving:Connect(function(player)
		scopeMark[player] = nil
		scopeReady[player] = nil
		scopeLast[player] = nil
	end)
	ctx.Stations.GreatPier = { Action = "Scope rivals", Object = "Star Scope", Owner = "Star Scope", Use = useScope }
end

return StarScope
