-- GameClient (LocalScript in StarterPlayer > StarterPlayerScripts)
-- HUD, shop, upgrades, offline-earnings popup, tutorial beam, and juice
-- (sounds, camera shake, knockback).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent
local Fx = Remotes:WaitForChild("Fx") :: RemoteEvent
local Knockback = Remotes:WaitForChild("Knockback") :: RemoteEvent
local OfflinePopup = Remotes:WaitForChild("OfflinePopup") :: RemoteEvent
local Request = Remotes:WaitForChild("Request") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local function serverNow(): number
	return Workspace:GetServerTimeNow()
end

local function formatTime(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then
		return ("%dh %02dm"):format(seconds // 3600, (seconds % 3600) // 60)
	end
	return ("%d:%02d"):format(seconds // 60, seconds % 60)
end

-------------------------------------------------------------------------------
-- Sounds (built-in Roblox sounds as placeholders; swap for your own asset IDs)
-------------------------------------------------------------------------------

local function makeSound(id: string, volume: number, speed: number?): Sound
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Parent = SoundService
	return s
end

local sounds = {
	Pickup = makeSound("rbxasset://sounds/electronicpingshort.wav", 0.6, 1.2),
	Deposit = makeSound("rbxasset://sounds/electronicpingshort.wav", 0.8, 0.8),
	Swing = makeSound("rbxasset://sounds/swordslash.wav", 0.5),
	Bonk = makeSound("rbxasset://sounds/collide.wav", 0.9),
	Impact = makeSound("rbxasset://sounds/collide.wav", 0.6, 0.5),
	Alarm = makeSound("rbxasset://sounds/electronicpingshort.wav", 1, 0.5),
	Purchase = makeSound("rbxasset://sounds/electronicpingshort.wav", 1, 1.5),
	Click = makeSound("rbxasset://sounds/electronicpingshort.wav", 0.3, 2),
}

local function play(name: string)
	local s = sounds[name]
	if s then
		SoundService:PlayLocalSound(s)
	end
end

local function shake(strength: number, duration: number)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	task.spawn(function()
		local t0 = os.clock()
		while os.clock() - t0 < duration do
			local k = 1 - (os.clock() - t0) / duration
			humanoid.CameraOffset = Vector3.new(
				(math.random() - 0.5) * strength * k,
				(math.random() - 0.5) * strength * k,
				0
			)
			task.wait()
		end
		humanoid.CameraOffset = Vector3.zero
	end)
end

-------------------------------------------------------------------------------
-- UI helpers
-------------------------------------------------------------------------------

local COLORS = {
	Panel = Color3.fromRGB(25, 25, 45),
	Button = Color3.fromRGB(70, 120, 255),
	Good = Color3.fromRGB(70, 200, 110),
	Bad = Color3.fromRGB(230, 70, 70),
	Gold = Color3.fromRGB(255, 200, 60),
	Text = Color3.new(1, 1, 1),
	Muted = Color3.fromRGB(150, 150, 170),
	Robux = Color3.fromRGB(0, 176, 111),
}

local function corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 12)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3?, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = color or Color3.new(0, 0, 0)
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function label(parent: Instance, text: string, size: UDim2, pos: UDim2, textColor: Color3?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.Font = Enum.Font.GothamBold
	l.TextScaled = true
	l.TextColor3 = textColor or COLORS.Text
	l.Text = text
	l.Parent = parent
	local s = Instance.new("UIStroke")
	s.Thickness = 1.5
	s.Parent = l
	return l
end

local function button(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.BackgroundColor3 = color
	b.Font = Enum.Font.GothamBlack
	b.TextScaled = true
	b.TextColor3 = COLORS.Text
	b.Text = text
	b.AutoButtonColor = true
	b.Parent = parent
	corner(b)
	stroke(b, Color3.new(0, 0, 0), 2.5)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = b
	-- Press feedback on every button
	b.MouseButton1Down:Connect(function()
		play("Click")
	end)
	return b
end

local screen = Instance.new("ScreenGui")
screen.Name = "CometHUD"
screen.ResetOnSpawn = false
screen.IgnoreGuiInset = false
screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screen.Parent = playerGui

-------------------------------------------------------------------------------
-- Top-left: Stardust counter with a "+" that opens the shop
-------------------------------------------------------------------------------

local currencyPanel = Instance.new("Frame")
currencyPanel.Size = UDim2.fromOffset(250, 70)
currencyPanel.Position = UDim2.fromOffset(12, 12)
currencyPanel.BackgroundColor3 = COLORS.Panel
currencyPanel.BackgroundTransparency = 0.15
currencyPanel.Parent = screen
corner(currencyPanel, 14)
stroke(currencyPanel, COLORS.Gold, 2)

local stardustLabel = label(currencyPanel, "0", UDim2.new(1, -80, 0, 38), UDim2.fromOffset(12, 4), COLORS.Gold)
stardustLabel.TextXAlignment = Enum.TextXAlignment.Left
local rateLabel = label(currencyPanel, "+0/s", UDim2.new(1, -80, 0, 22), UDim2.fromOffset(12, 42), COLORS.Muted)
rateLabel.TextXAlignment = Enum.TextXAlignment.Left
local plusButton = button(currencyPanel, "+", UDim2.fromOffset(54, 54), UDim2.new(1, -62, 0, 8), COLORS.Good)

-------------------------------------------------------------------------------
-- Top-center: shower countdown + toasts
-------------------------------------------------------------------------------

local showerLabel = label(screen, "", UDim2.fromOffset(320, 30), UDim2.new(0.5, -160, 0, 12), COLORS.Gold)

local toastHolder = Instance.new("Frame")
toastHolder.BackgroundTransparency = 1
toastHolder.Size = UDim2.fromOffset(460, 200)
toastHolder.Position = UDim2.new(0.5, -230, 0, 48)
toastHolder.Parent = screen
local toastLayout = Instance.new("UIListLayout")
toastLayout.Padding = UDim.new(0, 6)
toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
toastLayout.SortOrder = Enum.SortOrder.LayoutOrder
toastLayout.Parent = toastHolder

local toastOrder = 0
local function toast(text: string, kind: string?)
	toastOrder += 1
	local color = COLORS.Panel
	if kind == "Good" then
		color = COLORS.Good
	elseif kind == "Bad" or kind == "NotEnough" then
		color = COLORS.Bad
	elseif kind == "Big" then
		color = Color3.fromRGB(150, 70, 230)
	end
	local frame = Instance.new("TextLabel")
	frame.LayoutOrder = toastOrder
	frame.Size = UDim2.fromOffset(440, kind == "Big" and 44 or 34)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 0.1
	frame.Font = Enum.Font.GothamBold
	frame.TextScaled = true
	frame.TextColor3 = COLORS.Text
	frame.Text = text
	frame.Parent = toastHolder
	corner(frame, 10)
	stroke(frame)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = frame

	-- Keep at most 4 toasts on screen
	local children = {}
	for _, c in toastHolder:GetChildren() do
		if c:IsA("TextLabel") then
			table.insert(children, c)
		end
	end
	if #children > 4 then
		table.sort(children, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		children[1]:Destroy()
	end

	task.delay(kind == "Big" and 5 or 3.5, function()
		if frame.Parent then
			local t = TweenService:Create(frame, TweenInfo.new(0.3), { BackgroundTransparency = 1, TextTransparency = 1 })
			t:Play()
			t.Completed:Wait()
			frame:Destroy()
		end
	end)
end

-------------------------------------------------------------------------------
-- Modal windows
-------------------------------------------------------------------------------

local openWindow: Frame? = nil

local function makeWindow(title: string, height: number): (Frame, Frame)
	local win = Instance.new("Frame")
	win.Size = UDim2.fromOffset(420, height)
	win.AnchorPoint = Vector2.new(0.5, 0.5)
	win.Position = UDim2.fromScale(0.5, 0.5)
	win.BackgroundColor3 = COLORS.Panel
	win.Visible = false
	win.Parent = screen
	corner(win, 16)
	stroke(win, COLORS.Gold, 3)

	win:SetAttribute("BaseHeight", height)

	local titleLabel = label(win, title, UDim2.new(1, -80, 0, 40), UDim2.fromOffset(16, 10), COLORS.Gold)
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left

	-- Convention: red square close button, top right
	local close = button(win, "X", UDim2.fromOffset(44, 44), UDim2.new(1, -54, 0, 8), COLORS.Bad)
	close.MouseButton1Click:Connect(function()
		win.Visible = false
		openWindow = nil
	end)

	local body = Instance.new("Frame")
	body.BackgroundTransparency = 1
	body.Size = UDim2.new(1, -24, 1, -64)
	body.Position = UDim2.fromOffset(12, 58)
	body.Parent = win
	return win, body
end

local function showWindow(win: Frame)
	if openWindow and openWindow ~= win then
		openWindow.Visible = false
	end
	win.Visible = true
	openWindow = win
	-- Shrink windows to fit small phone screens
	local viewport = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local height = win:GetAttribute("BaseHeight") or 400
	local fit = math.min(1, (viewport.Y - 60) / height, (viewport.X - 24) / 420)
	local s = win:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	s.Parent = win
	s.Scale = fit * 0.85
	TweenService:Create(s, TweenInfo.new(0.15, Enum.EasingStyle.Back), { Scale = fit }):Play()
end

-------------------------------------------------------------------------------
-- Shop
-------------------------------------------------------------------------------

local shopWindow, shopBody = makeWindow("Comet Shop", 520)

local shopScroll = Instance.new("ScrollingFrame")
shopScroll.Size = UDim2.fromScale(1, 1)
shopScroll.BackgroundTransparency = 1
shopScroll.ScrollBarThickness = 6
shopScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
shopScroll.CanvasSize = UDim2.new()
shopScroll.Parent = shopBody
local shopLayout = Instance.new("UIListLayout")
shopLayout.Padding = UDim.new(0, 8)
shopLayout.SortOrder = Enum.SortOrder.LayoutOrder
shopLayout.Parent = shopScroll

local function promptProduct(key: string)
	local product = Config.Products[key]
	if not product or product.Id == 0 then
		toast(("%s isn't set up yet. Add its product ID in Config."):format(product and product.Name or key), "Bad")
		return
	end
	MarketplaceService:PromptProductPurchase(player, product.Id)
end

local shopCards = {}
for order, key in Config.ShopOrder do
	local product = Config.Products[key]
	local card = Instance.new("Frame")
	card.LayoutOrder = order
	card.Size = UDim2.new(1, -10, 0, 70)
	card.BackgroundColor3 = key == "StarterPack" and Color3.fromRGB(90, 60, 20) or Color3.fromRGB(40, 40, 70)
	card.Parent = shopScroll
	corner(card)
	if key == "StarterPack" then
		stroke(card, COLORS.Gold, 3) -- highlight the cheap first offer
	end

	local name = label(card, product.Name, UDim2.new(1, -130, 0, 28), UDim2.fromOffset(10, 6), key == "StarterPack" and COLORS.Gold or COLORS.Text)
	name.TextXAlignment = Enum.TextXAlignment.Left
	local desc = label(card, product.Desc, UDim2.new(1, -130, 0, 28), UDim2.fromOffset(10, 36), COLORS.Muted)
	desc.TextXAlignment = Enum.TextXAlignment.Left
	local buy = button(card, ("R$ %d"):format(product.Price), UDim2.fromOffset(110, 52), UDim2.new(1, -118, 0, 9), COLORS.Robux)
	buy.MouseButton1Click:Connect(function()
		promptProduct(key)
	end)
	shopCards[key] = card
end

local function openShop()
	shopCards.StarterPack.Visible = not player:GetAttribute("StarterPackBought")
	showWindow(shopWindow)
end

plusButton.MouseButton1Click:Connect(openShop)

-------------------------------------------------------------------------------
-- Upgrades
-------------------------------------------------------------------------------

local upgradeWindow, upgradeBody = makeWindow("Upgrades", 330)

local function upgradeRow(y: number, title: string, onClick: () -> ()): (TextLabel, TextButton)
	local info = label(upgradeBody, title, UDim2.new(1, -170, 0, 56), UDim2.fromOffset(4, y))
	info.TextXAlignment = Enum.TextXAlignment.Left
	local b = button(upgradeBody, "", UDim2.fromOffset(160, 56), UDim2.new(1, -164, 0, y), COLORS.Good)
	b.MouseButton1Click:Connect(onClick)
	return info, b
end

local speedInfo, speedButton = upgradeRow(0, "", function()
	Request:FireServer("BuySpeed")
end)
local padInfo, padButton = upgradeRow(70, "", function()
	Request:FireServer("BuyPad")
end)
local indexLabel = label(upgradeBody, "", UDim2.new(1, 0, 0, 30), UDim2.fromOffset(4, 146), COLORS.Muted)
indexLabel.TextXAlignment = Enum.TextXAlignment.Left
local indexRow = Instance.new("Frame")
indexRow.BackgroundTransparency = 1
indexRow.Size = UDim2.new(1, 0, 0, 40)
indexRow.Position = UDim2.fromOffset(4, 182)
indexRow.Parent = upgradeBody
local indexLayout = Instance.new("UIListLayout")
indexLayout.FillDirection = Enum.FillDirection.Horizontal
indexLayout.Padding = UDim.new(0, 8)
indexLayout.Parent = indexRow
local indexDots = {}
for i, r in Config.Rarities do
	local dot = Instance.new("Frame")
	dot.LayoutOrder = i
	dot.Size = UDim2.fromOffset(40, 40)
	dot.BackgroundColor3 = r.Color
	dot.Parent = indexRow
	corner(dot, 20)
	stroke(dot)
	indexDots[r.Name] = dot
end

local function stardust(): number
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and ls:FindFirstChild("Stardust")
	return v and (v :: NumberValue).Value or 0
end

local function refreshUpgrades()
	local level = player:GetAttribute("SpeedLevel") or 0
	local pads = player:GetAttribute("Pads") or Config.StartPads
	local money = stardust()

	speedInfo.Text = ("Speed  Lv %d/%d"):format(level, Config.MaxSpeedLevel)
	if level >= Config.MaxSpeedLevel then
		speedButton.Text = "MAX"
		speedButton.BackgroundColor3 = COLORS.Muted
	else
		local cost = Config.SpeedCost(level)
		speedButton.Text = Config.FormatNumber(cost)
		-- Convention: price shows red when you can't afford it
		speedButton.BackgroundColor3 = money >= cost and COLORS.Good or COLORS.Bad
	end

	padInfo.Text = ("Comet Pads  %d/%d"):format(pads, Config.MaxPads)
	if pads >= Config.MaxPads then
		padButton.Text = "MAX"
		padButton.BackgroundColor3 = COLORS.Muted
	else
		local cost = Config.PadCost(pads)
		padButton.Text = Config.FormatNumber(cost)
		padButton.BackgroundColor3 = money >= cost and COLORS.Good or COLORS.Bad
	end

	local discovered = {}
	for name in string.gmatch(player:GetAttribute("Discovered") or "", "[^,]+") do
		discovered[name] = true
	end
	local count = 0
	for name, dot in indexDots do
		local found = discovered[name] == true
		if found then
			count += 1
		end
		dot.BackgroundTransparency = found and 0 or 0.8
	end
	indexLabel.Text = ("Comet Index: %d/%d found"):format(count, #Config.Rarities)
end

-------------------------------------------------------------------------------
-- Bottom buttons: Upgrades, Shield, Shop
-------------------------------------------------------------------------------

local bar = Instance.new("Frame")
bar.BackgroundTransparency = 1
bar.AnchorPoint = Vector2.new(0.5, 1)
bar.Size = UDim2.fromOffset(470, 64)
bar.Position = UDim2.new(0.5, 0, 1, -12)
bar.Parent = screen

local upgradesButton = button(bar, "Upgrades", UDim2.fromOffset(150, 60), UDim2.fromOffset(0, 0), COLORS.Button)
local shieldButton = button(bar, "Shield", UDim2.fromOffset(150, 60), UDim2.fromOffset(160, 0), Color3.fromRGB(60, 170, 220))
local shopButton = button(bar, "Shop", UDim2.fromOffset(150, 60), UDim2.fromOffset(320, 0), COLORS.Robux)

upgradesButton.MouseButton1Click:Connect(function()
	refreshUpgrades()
	showWindow(upgradeWindow)
end)
shopButton.MouseButton1Click:Connect(openShop)
shieldButton.MouseButton1Click:Connect(function()
	local readyAt = player:GetAttribute("FreeShieldReadyAt") or 0
	if readyAt > serverNow() then
		-- Free shield recharging: offer the paid one right where the pain is
		toast("Shield recharging. Want 24 hours of protection?", "Bad")
		promptProduct("Shield24h")
	else
		Request:FireServer("Shield")
	end
end)

-------------------------------------------------------------------------------
-- Offline earnings popup (with the 2x offer at the moment of collection)
-------------------------------------------------------------------------------

local offlineWindow, offlineBody = makeWindow("Welcome back!", 300)
local offlineText = label(offlineBody, "", UDim2.new(1, 0, 0, 90), UDim2.fromOffset(0, 0))
local collectButton = button(offlineBody, "Collect", UDim2.new(0.48, 0, 0, 70), UDim2.new(0, 0, 0, 120), COLORS.Button)
local doubleButton = button(offlineBody, "Collect 2x\nR$ " .. Config.Products.DoubleOffline.Price, UDim2.new(0.48, 0, 0, 70), UDim2.new(0.52, 0, 0, 120), COLORS.Robux)

collectButton.MouseButton1Click:Connect(function()
	Request:FireServer("CollectOffline")
	offlineWindow.Visible = false
	openWindow = nil
end)
doubleButton.MouseButton1Click:Connect(function()
	promptProduct("DoubleOffline")
	offlineWindow.Visible = false
	openWindow = nil
end)

OfflinePopup.OnClientEvent:Connect(function(amount: number)
	offlineText.Text = ("While you were away, your comets made\n%s Stardust"):format(Config.FormatNumber(amount))
	showWindow(offlineWindow)
end)

-------------------------------------------------------------------------------
-- Notifications and effects
-------------------------------------------------------------------------------

local misses = 0
Notify.OnClientEvent:Connect(function(text: string, kind: string?)
	toast(text, kind)
	if kind == "NotEnough" then
		misses += 1
		if misses % Config.MissesBeforeShop == 0 then
			openShop() -- third miss opens the shop directly
		end
	elseif kind == "Bad" then
		play("Alarm")
	end
end)

Fx.OnClientEvent:Connect(function(kind: string, position: Vector3?, color: Color3?)
	if kind == "Impact" and position then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local dist = root and (root.Position - position).Magnitude or 1000
		if dist < 120 then
			play("Impact")
			shake(math.clamp(2.5 - dist / 50, 0.3, 2.5), 0.35)
		end
	elseif kind == "Pickup" then
		play("Pickup")
		shake(0.3, 0.15)
	elseif kind == "Deposit" then
		play("Deposit")
		shake(0.6, 0.25)
	elseif kind == "Bonk" then
		play("Bonk")
	elseif kind == "Alarm" then
		play("Alarm")
		shake(1, 0.4)
	elseif kind == "Purchase" or kind == "Upgrade" then
		play("Purchase")
	elseif kind == "Shower" then
		play("Alarm")
		shake(1.2, 0.8)
	end
end)

-- Getting bonked: fling the local character (the client owns its physics)
Knockback.OnClientEvent:Connect(function(velocity: Vector3)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or not root then
		return
	end
	humanoid.PlatformStand = true
	root.AssemblyLinearVelocity = velocity
	root.AssemblyAngularVelocity = Vector3.new(math.random(-8, 8), math.random(-8, 8), math.random(-8, 8))
	shake(2, 0.4)
	task.delay(1.2, function()
		if humanoid.Parent then
			humanoid.PlatformStand = false
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end)
end)

-- Swing sound for your own bonker
local function watchTool(tool: Instance)
	if tool:IsA("Tool") and tool.Name == "Bonker" and not tool:GetAttribute("Hooked") then
		tool:SetAttribute("Hooked", true)
		tool.Activated:Connect(function()
			play("Swing")
		end)
	end
end
player.CharacterAdded:Connect(function(character)
	character.ChildAdded:Connect(watchTool)
end)
if player.Character then
	player.Character.ChildAdded:Connect(watchTool)
end

-- Hide "Steal" prompts on your own comets (a local-only change)
local function hideOwnPrompt(inst: Instance)
	if inst:IsA("ProximityPrompt") and inst:GetAttribute("OwnerUserId") == player.UserId then
		inst.Enabled = false
	end
end
local plotsFolder = Workspace:WaitForChild("Plots")
plotsFolder.DescendantAdded:Connect(hideOwnPrompt)
for _, d in plotsFolder:GetDescendants() do
	hideOwnPrompt(d)
end

-------------------------------------------------------------------------------
-- Tutorial: a beam that shows where to go, one short line per step
-------------------------------------------------------------------------------

local tutorialLabel = label(screen, "", UDim2.fromOffset(520, 40), UDim2.new(0.5, -260, 1, -130), COLORS.Text)
tutorialLabel.Visible = false

local beam = Instance.new("Beam")
beam.Color = ColorSequence.new(Color3.fromRGB(120, 255, 255))
beam.LightEmission = 1
beam.Width0 = 0.8
beam.Width1 = 0.8
beam.FaceCamera = true
beam.Enabled = false
beam.Parent = Workspace

local fromAttachment = Instance.new("Attachment")
local toAttachment = Instance.new("Attachment")
toAttachment.Parent = Workspace.Terrain
beam.Attachment0 = fromAttachment
beam.Attachment1 = toAttachment

local tutorialFinishing = false

local function nearestArenaComet(root: BasePart): BasePart?
	local best, bestDist = nil, math.huge
	local folder = Workspace:FindFirstChild("Comets")
	if not folder then
		return nil
	end
	for _, c in folder:GetChildren() do
		if c:IsA("BasePart") and c:GetAttribute("State") == "Arena" then
			local d = (c.Position - root.Position).Magnitude
			if d < bestDist then
				best, bestDist = c, d
			end
		end
	end
	return best
end

local function updateTutorial()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if player:GetAttribute("TutorialDone") or not root then
		beam.Enabled = false
		tutorialLabel.Visible = tutorialFinishing
		return
	end
	if fromAttachment.Parent ~= root then
		fromAttachment.Parent = root
	end

	local plotIndex = player:GetAttribute("PlotIndex") or 0
	local plot = plotsFolder:FindFirstChild("Plot" .. plotIndex)
	local depositPart = plot and plot:FindFirstChild("Deposit") :: BasePart?

	if player:GetAttribute("Carrying") and depositPart then
		tutorialLabel.Text = "Bring it home! Follow the beam to your observatory."
		toAttachment.WorldPosition = depositPart.Position + Vector3.new(0, 2, 0)
		beam.Enabled = true
	elseif (player:GetAttribute("CometCount") or 0) == 0 then
		local target = nearestArenaComet(root)
		tutorialLabel.Text = "Grab a comet from the crater! Watch for red landing circles."
		if target then
			toAttachment.WorldPosition = target.Position
			beam.Enabled = true
		else
			beam.Enabled = false
		end
	elseif not tutorialFinishing then
		tutorialFinishing = true
		beam.Enabled = false
		tutorialLabel.Text = "Your comet earns Stardust every second. Open Upgrades to get faster!"
		Request:FireServer("TutorialDone")
		task.delay(7, function()
			tutorialFinishing = false
			tutorialLabel.Visible = false
		end)
	end
	tutorialLabel.Visible = true
end

-------------------------------------------------------------------------------
-- HUD refresh loop
-------------------------------------------------------------------------------

local shownStardust = 0
task.spawn(function()
	while true do
		-- Count the number up smoothly so income feels alive
		local target = stardust()
		shownStardust = shownStardust + (target - shownStardust) * 0.35
		if math.abs(target - shownStardust) < 1 then
			shownStardust = target
		end
		stardustLabel.Text = Config.FormatNumber(shownStardust)
		rateLabel.Text = ("+%s/s"):format(Config.FormatNumber(player:GetAttribute("Rate") or 0))

		local nextShower = Workspace:GetAttribute("NextShowerAt")
		if nextShower then
			showerLabel.Text = "Meteor Shower in " .. formatTime(nextShower - serverNow())
		end

		local t = serverNow()
		local shieldUntil = player:GetAttribute("ShieldUntil") or 0
		local readyAt = player:GetAttribute("FreeShieldReadyAt") or 0
		if shieldUntil > t then
			shieldButton.Text = "Shielded " .. formatTime(shieldUntil - t)
		elseif readyAt > t then
			shieldButton.Text = "Recharge " .. formatTime(readyAt - t)
		else
			shieldButton.Text = "Shield"
		end

		if upgradeWindow.Visible then
			refreshUpgrades()
		end
		updateTutorial()
		task.wait(0.1)
	end
end)

-- Ask the server for the offline popup once our data has loaded
task.spawn(function()
	while (player:GetAttribute("PlotIndex") or 0) == 0 do
		task.wait(0.5)
	end
	Request:FireServer("Ready")
end)
