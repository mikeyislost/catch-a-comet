-- WeeklySet (ModuleScript in StarterPlayerScripts.Controllers)
-- A "Weekly set" line under the bounties; click it for the 5 goals, reward and reset time.

local HttpService = game:GetService("HttpService")

local WeeklySet = {}

function WeeklySet.Init(ctx)
	local player, COLORS = ctx.Player, ctx.COLORS
	local panel = ctx.Screen:WaitForChild("Bounties")
	panel.Size += UDim2.fromOffset(0, 20)
	local line = Instance.new("TextButton") -- styled like the panel's other lines, not a big HUD button
	line.Size = UDim2.new(1, -20, 0, 16)
	line.Position = UDim2.fromOffset(10, 134)
	line.BackgroundTransparency = 1
	line.Font = Enum.Font.GothamBold
	line.TextScaled = true
	line.TextColor3 = COLORS.Gold
	line.TextXAlignment = Enum.TextXAlignment.Left
	line.Parent = panel
	local outline = Instance.new("UIStroke")
	outline.Thickness = 1.5
	outline.Parent = line

	local window, body = ctx.MakeWindow("Weekly Set", 400)
	local rows = {}
	for i = 1, 5 do
		rows[i] = ctx.Label(body, "", UDim2.new(1, 0, 0, 24), UDim2.fromOffset(0, (i - 1) * 32))
		rows[i].TextXAlignment = Enum.TextXAlignment.Left
	end
	local footer = ctx.Label(body, "", UDim2.new(1, 0, 0, 60), UDim2.fromOffset(0, 168), COLORS.Muted)
	footer.TextWrapped = true
	footer.TextXAlignment = Enum.TextXAlignment.Left
	local crates = ctx.Button(body, "Spend Star Tokens: Crates", UDim2.new(1, 0, 0, 46), UDim2.fromOffset(0, 236), COLORS.Button)
	crates.MouseButton1Click:Connect(function()
		if ctx.OpenCrates then
			ctx.OpenCrates()
		end
	end)

	local function paint()
		local ok, w = pcall(HttpService.JSONDecode, HttpService, player:GetAttribute("Weekly") or "")
		if not ok or type(w) ~= "table" then
			line.Text = ""
			return
		end
		local done = 0
		for i, t in w.Tasks do
			done += t.Progress >= t.Goal and 1 or 0
			if rows[i] then
				rows[i].Text = ("%s  %s  %d/%d"):format(t.Progress >= t.Goal and "✓" or "○", t.Text, t.Progress, t.Goal)
				rows[i].TextColor3 = t.Progress >= t.Goal and COLORS.Good or COLORS.Text
			end
		end
		local secs = math.max(0, w.ResetsAt - ctx.ServerNow())
		local left = secs >= 86400 and ("%dd %dh"):format(secs // 86400, (secs % 86400) // 3600) or ctx.FormatTime(secs)
		line.Text = w.Done and "WEEKLY SET DONE ✓" or ("WEEKLY SET %d/%d  ·  %s ›"):format(done, #w.Tasks, left)
		footer.Text = ("Finish all 5 for %d Star Tokens and a step toward the weekly cosmetics. Star Tokens: %d. Resets Monday 00:00 UTC (%s).")
			:format(ctx.Config.Weekly.Tokens, player:GetAttribute("StarTokens") or 0, left)
	end
	player:GetAttributeChangedSignal("Weekly"):Connect(paint)
	player:GetAttributeChangedSignal("StarTokens"):Connect(paint)
	line.MouseButton1Click:Connect(function()
		paint()
		ctx.ShowWindow(window)
	end)
	task.spawn(function()
		while true do
			paint() -- keeps the countdown fresh
			task.wait(30)
		end
	end)
end

return WeeklySet
