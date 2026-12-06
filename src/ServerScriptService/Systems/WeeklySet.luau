-- WeeklySet (ModuleScript in ServerScriptService.Systems)
-- 5 bigger goals per week (Config.Weekly), counted from lifetime stats since Monday 00:00 UTC.
-- Finishing all 5 pays Star Tokens and bumps the WeeklySets stat (earned cosmetics).

local HttpService = game:GetService("HttpService")

local WeeklySet = {}

local ctx
local WEEK, MONDAY = 7 * 86400, 4 * 86400 -- the Unix epoch was a Thursday

local function provide(player: Player, data)
	local cfg = ctx.Config.Weekly
	local week = math.floor((os.time() - MONDAY) / WEEK)
	local startsAt = week * WEEK + MONDAY
	local w = data.Weekly
	if w.Week ~= week then
		w.Week, w.Done, w.Base = week, false, {}
		for _, t in cfg.Tasks do
			w.Base[t.Stat] = ctx.StatValue(data, t.Stat)
		end
		-- today's daily claim already counted a day played this week
		if (data.DailyDay or 0) * 86400 >= startsAt and w.Base.DaysPlayed then
			w.Base.DaysPlayed -= 1
		end
	end
	local tasks, done = {}, 0
	for _, t in cfg.Tasks do
		local progress = math.clamp(ctx.StatValue(data, t.Stat) - (w.Base[t.Stat] or 0), 0, t.Goal)
		done += progress >= t.Goal and 1 or 0
		table.insert(tasks, { Text = t.Text:format(t.Goal), Progress = progress, Goal = t.Goal })
	end
	if done == #cfg.Tasks and not w.Done then
		w.Done = true
		data.StarTokens = (data.StarTokens or 0) + cfg.Tokens
		ctx.BumpStat(data, "WeeklySets")
		ctx.Notify:FireClient(player, ("WEEKLY SET COMPLETE! +%d Star Tokens"):format(cfg.Tokens), "Big")
		ctx.Fx:FireClient(player, "Upgrade")
		ctx.Track(player, "WeeklyDone", ctx.StatValue(data, "WeeklySets"))
		task.defer(ctx.RefreshAttributes, player) -- unlocks the WeeklySets cosmetics right away
	end
	player:SetAttribute("StarTokens", data.StarTokens or 0)
	player:SetAttribute("Weekly", HttpService:JSONEncode({ Tasks = tasks, Done = w.Done, ResetsAt = startsAt + WEEK }))
end

function WeeklySet.Init(c)
	ctx = c
	table.insert(ctx.AttributeProviders, provide)
	ctx.Events.Deposit:Connect(function(player: Player, rarityName: string)
		local profile = ctx.PlayerData.Get(player)
		if profile and ctx.Config.RarityIndex(rarityName) >= 4 then -- Epic or better
			ctx.BumpStat(profile.Data, "EpicHome")
		end
	end)
end

return WeeklySet
