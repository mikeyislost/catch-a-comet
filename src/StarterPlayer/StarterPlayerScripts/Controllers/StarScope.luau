-- StarScope (ModuleScript in StarterPlayerScripts.Controllers)
-- Star Scope window (the Dome's telescope): pick a rival base to mark for a heist; a red
-- pillar over the base you marked and a red glow on anyone who marked yours.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local StarScope = {}

local Config, Request, player, COLORS
local label, button, corner, makeWindow, showWindow, hideWindow
local scopeWindow, scopeBody, scopeStatus, scopeList

local function build()
	scopeWindow, scopeBody = makeWindow("Star Scope", 520)
	scopeStatus = label(scopeBody, "", UDim2.new(1, 0, 0, 70), UDim2.fromOffset(0, 0), COLORS.Muted)
	scopeStatus.TextWrapped = true
	scopeStatus.TextXAlignment = Enum.TextXAlignment.Left
	scopeList = Instance.new("ScrollingFrame")
	scopeList.Size = UDim2.new(1, 0, 1, -78)
	scopeList.Position = UDim2.fromOffset(0, 78)
	scopeList.BackgroundTransparency = 1
	scopeList.ScrollBarThickness = 6
	scopeList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scopeList.CanvasSize = UDim2.new()
	scopeList.Parent = scopeBody
	local scopeLayout = Instance.new("UIListLayout")
	scopeLayout.Padding = UDim.new(0, 8)
	scopeLayout.Parent = scopeList
end

local function openScope(rivals, status)
	for _, c in scopeList:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	if status.Target then
		scopeStatus.Text = ("Marked: %s (%d s left). Steal one of their comets and get it home!"):format(status.Target, status.MarkLeft)
	elseif status.ReadyIn > 0 then
		scopeStatus.Text = ("Recalibrating: %d s"):format(status.ReadyIn)
	else
		scopeStatus.Text = ("Mark a rival base. Steal from it and get home for a heist bonus: %d s of that comet's income. They'll be warned!"):format(status.HeistSeconds)
	end
	if #rivals == 0 then
		local card = Instance.new("Frame")
		card.Size = UDim2.new(1, -10, 0, 50)
		card.BackgroundTransparency = 1
		card.Parent = scopeList
		label(card, "No rival bases on this server right now.", UDim2.fromScale(1, 1), UDim2.new(), COLORS.Muted)
	end
	for _, r in rivals do
		local card = Instance.new("Frame")
		card.Size = UDim2.new(1, -10, 0, 70)
		card.BackgroundColor3 = Color3.fromRGB(40, 40, 70)
		card.Parent = scopeList
		corner(card)
		local name = label(card, r.Name, UDim2.new(1, -140, 0, 28), UDim2.fromOffset(10, 6))
		name.TextXAlignment = Enum.TextXAlignment.Left
		local best = r.Best and Config.GetRarity(r.Best)
		local info = label(card, best and ("Best: %s  (%d)%s"):format(r.Best, r.Count, r.Mult > 1.05 and ("  heist x%.1f"):format(r.Mult) or "") or "No comets", UDim2.new(1, -140, 0, 26), UDim2.fromOffset(10, 38), best and best.Color or COLORS.Muted)
		info.TextXAlignment = Enum.TextXAlignment.Left
		local can = r.Count > 1 and not r.Shielded and not r.Last and status.ReadyIn <= 0
		local b = button(card, r.New and "NEW PLAYER" or r.Shielded and "SHIELDED" or r.Last and "MARKED LAST" or r.Count <= 1 and "LAST COMET" or "MARK", UDim2.fromOffset(120, 54), UDim2.new(1, -128, 0, 8), can and COLORS.Bad or COLORS.Muted)
		b.MouseButton1Click:Connect(function()
			if can then
				Request:FireServer("ScopeMark", r.Id)
				hideWindow(scopeWindow)
			end
		end)
	end
	local rec = status.Record
	scopeStatus.Text ..= ("\nYour record: %d heists, %d steals, %d recovered, robbed %d times"):format(rec.Heists or 0, rec.Steals or 0, rec.Recovered or 0, rec.Robbed or 0)
	showWindow(scopeWindow)
end

-- Marks: a red pillar over the base you marked; a red glow on anyone who marked yours
local markPillar = Instance.new("Part")
markPillar.Name = "ScopePillar"
markPillar.Anchored = true
markPillar.CanCollide = false
markPillar.CanQuery = false
markPillar.CanTouch = false
markPillar.Material = Enum.Material.Neon
markPillar.Color = Color3.fromRGB(255, 60, 60)
markPillar.Transparency = 0.45
markPillar.Shape = Enum.PartType.Cylinder
markPillar.Size = Vector3.new(400, 4, 4)
local markGlows = {} -- [Player] = Highlight

function StarScope.Init(ctx)
	Config, Request, player, COLORS = ctx.Config, ctx.Request, ctx.Player, ctx.COLORS
	label, button, corner = ctx.Label, ctx.Button, ctx.Corner
	makeWindow, showWindow, hideWindow = ctx.MakeWindow, ctx.ShowWindow, ctx.HideWindow
	build()
	ctx.OnFx("OpenScope", openScope)
end

function StarScope.Start()
	while true do
		task.wait(0.5)
		local targetId = player:GetAttribute("ScopeTarget")
		local target = targetId and Players:GetPlayerByUserId(targetId)
		local plot = target and target:GetAttribute("PlotIndex") and Workspace.Plots:FindFirstChild("Plot" .. target:GetAttribute("PlotIndex"))
		local floor = plot and plot:FindFirstChild("Floor") :: BasePart?
		if floor then
			markPillar.CFrame = CFrame.new(floor.Position + Vector3.new(0, 200, 0)) * CFrame.Angles(0, 0, math.rad(90))
			markPillar.Parent = Workspace
		else
			markPillar.Parent = nil
		end
		for _, other in Players:GetPlayers() do
			local marking = other ~= player and other:GetAttribute("ScopeTarget") == player.UserId and other.Character
			local glow = markGlows[other]
			if marking and not (glow and glow.Parent == marking) then
				if glow then
					glow:Destroy()
				end
				glow = Instance.new("Highlight")
				glow.FillColor = Color3.fromRGB(255, 40, 40)
				glow.OutlineColor = Color3.fromRGB(255, 120, 120)
				glow.FillTransparency = 0.5
				glow.Parent = marking
				markGlows[other] = glow
			elseif not marking and glow then
				glow:Destroy()
				markGlows[other] = nil
			end
		end
		for other, glow in markGlows do
			if not other.Parent then
				glow:Destroy()
				markGlows[other] = nil
			end
		end
	end
end

return StarScope
