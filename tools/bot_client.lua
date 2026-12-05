-- Catch a Comet test bot (Client). Plays a fresh sandboxed save: grabs the nearest comet,
-- walks it home, buys the cheapest next buy when affordable. Results in player attribute BotLog.
local MAX_BUYS = 10 -- how many buys to make
local INCOME_MULT = 1 -- 10 for a time-scaled run (also set DropInterval 1)
local Players = game:GetService("Players")
local p = Players.LocalPlayer
local Admin = game.ReplicatedStorage.Remotes.AdminCommand
p:SetAttribute("BotStop", false)
p:SetAttribute("BotLog", "starting")
task.spawn(function()
	local ok, msg = Admin:InvokeServer("ResetOwnSave", { Confirm = "RESET" })
	Admin:InvokeServer("IncomeMult", { Mult = INCOME_MULT })
	Admin:InvokeServer("PacingStart", {})
	local plot = workspace.Plots:WaitForChild("Plot" .. p:GetAttribute("PlotIndex"))
	local deposit = plot:FindFirstChild("Deposit", true)
	local cometFolder
	for _, f in workspace:GetDescendants() do
		if f.Name == "Comets" and f:IsA("Folder") and not f:IsDescendantOf(workspace.Plots) then
			cometFolder = f
		end
	end
	local t0 = os.clock()
	local log, buys, lastBuy = {}, 0, t0
	local nextName, nextCost = "?", 0
	local longest, longestName = 0, ""
	local catches = 0
	local wasCarrying = false
	local lastPos, lastMoveT = nil, os.clock()
	local target
	local function stardust()
		local ls = p:FindFirstChild("leaderstats")
		local v = ls and ls:FindFirstChild("Stardust")
		return v and v.Value or 0
	end
	local function status(extra)
		p:SetAttribute("BotLog", ("t=%.0fs buys=%d catches=%d next=%s %d have=%d %s\n%s"):format(os.clock() - t0, buys, catches, nextName, nextCost, stardust(), extra or "", table.concat(log, "\n")))
	end
	while buys < MAX_BUYS and not p:GetAttribute("BotStop") do
		task.wait(0.25)
		local char = p.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not (hum and root and hum.Health > 0) then
			continue
		end
		-- buying
		if stardust() >= nextCost then
			local _, r = Admin:InvokeServer("BuyNext", {})
			local name, cost, bought = string.match(r or "", "^(.-)|(%d+)|(%a+)$")
			if not name then
				break
			end
			if bought == "true" then
				buys += 1
				local now = os.clock()
				local wait = now - lastBuy
				lastBuy = now
				if wait > longest then
					longest, longestName = wait, name
				end
				table.insert(log, ("%d. %s  %s  at %.0fs  (+%.0fs)"):format(buys, name, cost, now - t0, wait))
				task.wait(0.3)
				_, r = Admin:InvokeServer("BuyNext", {})
				name, cost = string.match(r or "", "^(.-)|(%d+)|")
			end
			nextName, nextCost = name or "none", tonumber(cost) or math.huge
		end
		-- moving
		local carrying = p:GetAttribute("Carrying") == true
		if wasCarrying and not carrying then
			catches += 1
		end
		wasCarrying = carrying
		local goal
		if carrying then
			goal = deposit.Position
			target = nil
		else
			if not (target and target.Parent == cometFolder and target:GetAttribute("State") == "Arena") then
				target = nil
				local best = math.huge
				for _, c in cometFolder:GetChildren() do
					if c:IsA("BasePart") and c:GetAttribute("State") == "Arena" then
						local d = (c.Position - root.Position).Magnitude
						if d < best then
							target, best = c, d
						end
					end
				end
			end
			if target then
				goal = target.Position
				if (target.Position - root.Position).Magnitude < 7 then
					local pr = target:FindFirstChildOfClass("ProximityPrompt")
					if pr and pr.Enabled then
						pr:InputHoldBegin()
						task.wait(0.05)
						pr:InputHoldEnd()
					end
				end
			end
		end
		if goal then
			hum:MoveTo(goal)
			-- stuck: jump
			if lastPos and (root.Position - lastPos).Magnitude > 1 then
				lastMoveT = os.clock()
			elseif os.clock() - lastMoveT > 1.5 then
				hum.Jump = true
				lastMoveT = os.clock()
			end
			lastPos = root.Position
		end
		status()
	end
	local _, pacing = Admin:InvokeServer("PacingStop", {})
	Admin:InvokeServer("IncomeMult", { Mult = 1 })
	status(("DONE longest %.0fs before %s\nreset:%s\n---pacing---\n%s"):format(longest, longestName, tostring(msg), tostring(pacing)))
	p:SetAttribute("BotDone", true)
end)
return "bot started"
