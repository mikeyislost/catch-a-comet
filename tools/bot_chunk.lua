-- 10x bot, run in chunks: each call plays for up to RUN seconds (threads spawned by the MCP
-- call stop moving the character once the call returns). State lives in _G.Bot.
local RUN = 150
local p = game.Players.LocalPlayer
local Admin = game.ReplicatedStorage.Remotes.AdminCommand
local B = _G.Bot
if not B then
	B = { log = {}, buys = 0, catches = 0, longest = 0, longestName = "", nextName = "?", nextCost = 0, showerAt = 0, wasCarrying = false }
	_G.Bot = B
	Admin:InvokeServer("ResetOwnSave", { Confirm = "RESET" })
	game.ReplicatedStorage.Remotes.Request:FireServer("Ready")
	Admin:InvokeServer("IncomeMult", { Mult = 10 })
	Admin:InvokeServer("DropInterval", { Seconds = 1 })
	Admin:InvokeServer("PacingStart", {})
	B.t0 = os.clock()
	B.lastBuy = B.t0
end
local deposit = workspace.Plots["Plot" .. p:GetAttribute("PlotIndex")]:FindFirstChild("Deposit", true)
local function stardust()
	local v = p.leaderstats:FindFirstChild("Stardust")
	return v and v.Value or 0
end
local stop = os.clock() + RUN
local target, lastPos, lastMoveT = nil, nil, os.clock()
while os.clock() < stop and not B.done do
	task.wait(0.25)
	if os.clock() >= B.showerAt then
		B.showerAt = os.clock() + 30
		Admin:InvokeServer("Shower", {})
	end
	local char = p.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and root and hum.Health > 0) then
		continue
	end
	if stardust() >= B.nextCost then
		local _, r = Admin:InvokeServer("BuyNext", {})
		local name, cost, bought = string.match(r or "", "^(.-)|(%d+)|(%a+)$")
		if not name then
			B.done = true
			break
		end
		if bought == "true" then
			B.buys += 1
			local now = os.clock()
			local wait = now - B.lastBuy
			B.lastBuy = now
			if wait > B.longest then
				B.longest, B.longestName = wait, name
			end
			table.insert(B.log, ("%d. %s %s at %.0fs (+%.0fs)"):format(B.buys, name, cost, now - B.t0, wait))
			task.wait(0.3)
			_, r = Admin:InvokeServer("BuyNext", {})
			name, cost = string.match(r or "", "^(.-)|(%d+)|")
			if not name then
				B.done = true
				break
			end
		end
		B.nextName, B.nextCost = name, tonumber(cost) or math.huge
	end
	local carrying = p:GetAttribute("Carrying") == true
	if B.wasCarrying and not carrying then
		B.catches += 1
	end
	B.wasCarrying = carrying
	local goal
	if carrying then
		goal = deposit.Position
		target = nil
	else
		if not (target and target.Parent == workspace.Comets and target:GetAttribute("State") == "Arena") then
			target = nil
			local best = math.huge
			for _, c in workspace.Comets:GetChildren() do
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
		if lastPos and (root.Position - lastPos).Magnitude > 1 then
			lastMoveT = os.clock()
		elseif os.clock() - lastMoveT > 1.5 then
			hum.Jump = true
			lastMoveT = os.clock()
		end
		lastPos = root.Position
	end
end
local head = ("t=%.0fs buys=%d catches=%d next=%s %s have=%d longest %.0fs before %s"):format(os.clock() - B.t0, B.buys, B.catches, B.nextName, tostring(B.nextCost), stardust(), B.longest, B.longestName)
if B.done and not B.pacing then
	local _, pacing = Admin:InvokeServer("PacingStop", {})
	Admin:InvokeServer("IncomeMult", { Mult = 1 })
	Admin:InvokeServer("DropInterval", { Seconds = 12 })
	B.pacing = pacing
end
return head .. (B.done and "\nDONE\n" .. table.concat(B.log, "\n") or "")
