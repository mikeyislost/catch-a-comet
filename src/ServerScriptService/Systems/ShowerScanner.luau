-- ShowerScanner (ModuleScript in ServerScriptService.Systems)
-- A shared co-op bar during each shower: bring enough comets home together and everyone
-- who delivered gets a bonus (Config.Scanner). The HUD reads the Workspace attributes.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local ShowerScanner = {}

local ctx
local scanner = nil -- { Until, Goal, Progress, Done, Who = { [Player] = true } }

local function open()
	local cfg = ctx.Config.Scanner
	local run = { Until = os.time() + cfg.Window, Goal = math.clamp(cfg.PerPlayer * #Players:GetPlayers(), cfg.MinGoal, cfg.MaxGoal), Progress = 0, Done = false, Who = {} }
	scanner = run
	Workspace:SetAttribute("ScannerGoal", run.Goal)
	Workspace:SetAttribute("ScannerProgress", 0)
	Workspace:SetAttribute("ScannerUntil", run.Until)
	task.delay(cfg.Window, function()
		if scanner == run and not run.Done then
			ctx.NotifyAll(("The Shower Scanner got %d/%d. Try again next shower!"):format(run.Progress, run.Goal))
		end
	end)
end

local function onDeposit(player: Player)
	if not scanner or scanner.Done or os.time() > scanner.Until then
		return
	end
	scanner.Progress += 1
	scanner.Who[player] = true
	Workspace:SetAttribute("ScannerProgress", scanner.Progress)
	if scanner.Progress < scanner.Goal then
		return
	end
	scanner.Done = true
	local cfg = ctx.Config.Scanner
	ctx.NotifyAll("SHOWER SCANNER COMPLETE! Everyone who brought a comet home gets a bonus.", "Big")
	for p in scanner.Who do
		local profile = p.Parent and ctx.PlayerData.Get(p)
		if profile then
			local pay = math.max(cfg.MinStardust, math.floor(ctx.IncomeRate(profile.Data) * cfg.Seconds))
			ctx.Earn(profile.Data, pay)
			profile.Data.ResearchPoints = (profile.Data.ResearchPoints or 0) + cfg.RP
			profile.Data.StarTokens = (profile.Data.StarTokens or 0) + cfg.Tokens
			ctx.BumpStat(profile.Data, "Scanners")
			ctx.Notify:FireClient(p, ("Scanner bonus: +%s Stardust, +%d RP, +%d Star Tokens"):format(ctx.Config.FormatNumber(pay), cfg.RP, cfg.Tokens), "Good")
			ctx.Fx:FireClient(p, "Upgrade")
			ctx.Track(p, "ScannerDone", scanner.Goal)
			ctx.RefreshAttributes(p)
		end
	end
end

function ShowerScanner.Init(c)
	ctx = c
	ctx.Events.ShowerStarted:Connect(open)
	ctx.Events.Deposit:Connect(onDeposit)
end

return ShowerScanner
