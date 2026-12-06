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

-- Player settings (Settings menu); real values are applied once the saved ones load
local masterVolume = Config.Audio.DefaultMasterVolume
local gameVolume = Config.Audio.DefaultGameVolume
local musicVolume = Config.Audio.DefaultMusicVolume
local highDetailOn = true
local shakeOn = true -- Settings > Screen Shake (reduced motion when off)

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
-- Sounds (free Creator Store SFX; all verified to load on 2026-12-04)
-------------------------------------------------------------------------------

-- Each sound's own level; play() scales it by the player's Game Volume
local baseVolume: { [Sound]: number } = {}

local function makeSound(id: string, volume: number, speed: number?): Sound
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Parent = SoundService
	baseVolume[s] = volume
	return s
end

local sounds = {
	Pickup = makeSound("rbxassetid://4612374393", 0.7),      -- bling_diamond_pickup_2
	Deposit = makeSound("rbxassetid://4612377122", 0.8),     -- powerup_collect
	Swing = makeSound("rbxassetid://85027090379188", 0.6),   -- Whoosh_22
	Bonk = makeSound("rbxassetid://137499859855978", 0.9),   -- heavy punch hit
	Impact = makeSound("rbxassetid://138533090376585", 0.5), -- Explosion Blast Impact Boom
	Alarm = makeSound("rbxassetid://80890994815283", 0.3),   -- Warning Beeps, Daily Sounds (synthesized, free); the old synth alarm was too harsh
	-- other free alarm candidates that load: 17761221095 (Warning Tone Beep, BunnyNabbit), 17669542615 (mixkit dry pop-up alert)
	Chime = makeSound("rbxassetid://4612374393", 0.5, 0.75), -- the pickup bling, lower: showers and rebirths (were the alarm)
	Purchase = makeSound("rbxassetid://134810204798705", 0.8), -- Cash Register
	Click = makeSound("rbxassetid://88442833509532", 0.5),   -- ui-simple-button-click
}

local function play(name: string)
	local s = sounds[name]
	if s and gameVolume * masterVolume > 0 then
		s.Volume = baseVolume[s] * gameVolume * masterVolume
		SoundService:PlayLocalSound(s)
	end
end

-- Background music: Config.Audio.Music in order, on a loop; the music player (top right) controls it
local music = Instance.new("Sound")
music.Name = "Music"
music.Parent = SoundService
local function applyMusicVolume()
	music.Volume = Config.Audio.MusicLevel * musicVolume * masterVolume
end
applyMusicVolume()

local function shake(strength: number, duration: number)
	if not shakeOn then
		return
	end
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
screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets -- stays clear of the Roblox top bar and phone notches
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
-- Under it: the 3 bounties with progress bars, and the daily streak (server sends both)
-------------------------------------------------------------------------------

local bountyPanel = Instance.new("Frame")
bountyPanel.Name = "Bounties"
bountyPanel.Size = UDim2.fromOffset(250, 116)
bountyPanel.BackgroundColor3 = COLORS.Panel
bountyPanel.BackgroundTransparency = 0.15
bountyPanel.Parent = screen
corner(bountyPanel, 14)
stroke(bountyPanel, COLORS.Button, 2)
local bountyTitle = label(bountyPanel, "BOUNTIES", UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 6), COLORS.Gold)
bountyTitle.TextXAlignment = Enum.TextXAlignment.Left
local bountyRows = {}
for i = 1, 3 do
	local y = 28 + (i - 1) * 29
	local text = label(bountyPanel, "", UDim2.new(1, -74, 0, 18), UDim2.fromOffset(10, y))
	text.TextXAlignment = Enum.TextXAlignment.Left
	local cap = Instance.new("UITextSizeConstraint")
	cap.MaxTextSize = 15 -- same size on every row
	cap.Parent = text
	local count = label(bountyPanel, "", UDim2.fromOffset(54, 18), UDim2.new(1, -62, 0, y), COLORS.Muted)
	count.TextXAlignment = Enum.TextXAlignment.Right
	local track = Instance.new("Frame")
	track.Size = UDim2.new(1, -20, 0, 5)
	track.Position = UDim2.fromOffset(10, y + 21)
	track.BackgroundColor3 = Color3.fromRGB(50, 50, 80)
	track.BorderSizePixel = 0
	track.Parent = bountyPanel
	corner(track, 3)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = COLORS.Good
	fill.BorderSizePixel = 0
	fill.Parent = track
	corner(fill, 3)
	bountyRows[i] = { Text = text, Count = count, Track = track, Fill = fill }
end

local function paintBounties()
	local ok, list = pcall(game:GetService("HttpService").JSONDecode, game:GetService("HttpService"), player:GetAttribute("Bounties") or "[]")
	list = ok and list or {}
	local streak = player:GetAttribute("DailyStreak") or 0
	bountyTitle.Text = streak > 0 and ("BOUNTIES  ·  Daily streak: day %d"):format(streak) or "BOUNTIES"
	for i, row in bountyRows do
		local b = list[i]
		row.Text.Text = b and b.Text or ""
		row.Count.Text = b and ("%d/%d"):format(b.Progress, b.Goal) or ""
		row.Track.Visible = b ~= nil
		row.Fill.Size = UDim2.fromScale(b and math.clamp(b.Progress / b.Goal, 0, 1) or 0, 1)
	end
end
player:GetAttributeChangedSignal("Bounties"):Connect(paintBounties)
player:GetAttributeChangedSignal("DailyStreak"):Connect(paintBounties)
paintBounties()

-------------------------------------------------------------------------------
-- Top-right: music player (current track's cover, name and artist; previous, play/pause, next)
-------------------------------------------------------------------------------

-- Its own ScreenGui that ignores the top bar (the right side of the bar is empty), so the
-- panel can sit in the very corner: the same gap above it as beside it. Device safe insets
-- still keep it clear of a phone's camera cut-out.
local cornerGui = Instance.new("ScreenGui")
cornerGui.Name = "CornerHUD"
cornerGui.ResetOnSpawn = false
cornerGui.IgnoreGuiInset = true
cornerGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
cornerGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
cornerGui.Parent = playerGui

local musicPanel = Instance.new("Frame")
musicPanel.Name = "MusicPlayer"
musicPanel.AnchorPoint = Vector2.new(1, 0)
musicPanel.Size = UDim2.fromOffset(260, 118)
musicPanel.BackgroundColor3 = COLORS.Panel
musicPanel.BackgroundTransparency = 0.15
musicPanel.Parent = cornerGui
corner(musicPanel, 14)
stroke(musicPanel, COLORS.Button, 2)

local trackCover = Instance.new("ImageLabel")
trackCover.Size = UDim2.fromOffset(56, 56)
trackCover.Position = UDim2.fromOffset(8, 8)
trackCover.BackgroundColor3 = COLORS.Button
trackCover.ScaleType = Enum.ScaleType.Crop
trackCover.Parent = musicPanel
corner(trackCover, 10)
local coverNote = label(trackCover, "♪", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0)) -- shown when the track has no cover
local trackName = label(musicPanel, "", UDim2.new(1, -80, 0, 30), UDim2.fromOffset(72, 8))
trackName.TextXAlignment = Enum.TextXAlignment.Left
trackName.TextTruncate = Enum.TextTruncate.AtEnd
local trackArtist = label(musicPanel, "", UDim2.new(1, -80, 0, 22), UDim2.fromOffset(72, 40), COLORS.Muted)
trackArtist.TextXAlignment = Enum.TextXAlignment.Left
trackArtist.TextTruncate = Enum.TextTruncate.AtEnd
local prevButton = button(musicPanel, "◀◀", UDim2.fromOffset(70, 40), UDim2.fromOffset(12, 70), COLORS.Panel)
local playButton = button(musicPanel, "❚❚", UDim2.fromOffset(84, 40), UDim2.fromOffset(88, 70), COLORS.Button)
local nextButton = button(musicPanel, "▶▶", UDim2.fromOffset(70, 40), UDim2.fromOffset(178, 70), COLORS.Panel)

-- Each track: { Id = "rbxassetid://...", Name = "...", Artist = "...", Icon = "rbxassetid://..." (optional) }
-- shuffled once per join (mikey: "shuffle the songs at random"); previous/next walk this order
local tracks = table.clone(Config.Audio.Music)
local shuffleRng = Random.new()
for i = #tracks, 2, -1 do
	local j = shuffleRng:NextInteger(1, i)
	tracks[i], tracks[j] = tracks[j], tracks[i]
end
local trackIndex = 1
local musicPaused = false

local function paintMusicPlayer()
	local t = tracks[trackIndex]
	trackName.Text = t and t.Name or "No music yet"
	trackArtist.Text = t and t.Artist or "Tracks coming soon"
	trackCover.Image = t and t.Icon or ""
	coverNote.Visible = trackCover.Image == ""
	playButton.Text = musicPaused and "▶" or "❚❚"
	for _, b in { prevButton, playButton, nextButton } do
		b.AutoButtonColor = #tracks > 0
		b.TextTransparency = #tracks > 0 and 0 or 0.6
	end
end

local function playTrack(i: number)
	if #tracks == 0 then
		return
	end
	trackIndex = (i - 1) % #tracks + 1
	music:Stop()
	music.SoundId = tracks[trackIndex].Id
	music.TimePosition = 0
	if not musicPaused then
		music:Play()
	end
	paintMusicPlayer()
end

music.Ended:Connect(function()
	playTrack(trackIndex + 1)
end)
prevButton.MouseButton1Click:Connect(function()
	playTrack(trackIndex - 1)
end)
nextButton.MouseButton1Click:Connect(function()
	playTrack(trackIndex + 1)
end)
playButton.MouseButton1Click:Connect(function()
	if #tracks == 0 then
		return
	end
	musicPaused = not musicPaused
	if musicPaused then
		music:Pause()
	elseif music.TimePosition > 0 then
		music:Resume()
	else
		music:Play()
	end
	paintMusicPlayer()
end)
paintMusicPlayer()
playTrack(1)

-------------------------------------------------------------------------------
-- Top-center: shower countdown + toasts
-------------------------------------------------------------------------------

-- the shower countdown sits up in the top bar's empty middle (mikey, 2026-12-05: the HUD got
-- cluttered over the comets), so the toasts get the space under it
local showerLabel = label(cornerGui, "", UDim2.fromOffset(320, 30), UDim2.new(0.5, -160, 0, 14), COLORS.Gold)

local toastHolder = Instance.new("Frame")
toastHolder.BackgroundTransparency = 1
toastHolder.Size = UDim2.fromOffset(380, 120)
toastHolder.Position = UDim2.new(0.5, -190, 0, 8)
toastHolder.Parent = screen
local toastLayout = Instance.new("UIListLayout")
toastLayout.Padding = UDim.new(0, 4)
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
	frame.Size = UDim2.fromOffset(360, kind == "Big" and 30 or 24) -- small, so comets stay visible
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
	pad.PaddingTop = UDim.new(0, 3)
	pad.PaddingBottom = UDim.new(0, 3)
	pad.Parent = frame

	-- Keep at most 3 toasts on screen
	local children = {}
	for _, c in toastHolder:GetChildren() do
		if c:IsA("TextLabel") then
			table.insert(children, c)
		end
	end
	if #children > 3 then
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

-- Dim backdrop behind any open window, so the window is the focus (clicks still reach the world)
local scrim = Instance.new("Frame")
scrim.Name = "Scrim"
scrim.Size = UDim2.new(1, 0, 1, 200)
scrim.Position = UDim2.fromOffset(0, -100)
scrim.BackgroundColor3 = Color3.new(0, 0, 0)
scrim.BackgroundTransparency = 0.55
scrim.Visible = false
scrim.ZIndex = 4
scrim.Parent = screen
local windows = {}
local function updateScrim()
	local any = false
	for _, w in windows do
		any = any or w.Visible
	end
	scrim.Visible = any
end

local function makeWindow(title: string, height: number): (Frame, Frame)
	local win = Instance.new("Frame")
	win.Size = UDim2.fromOffset(420, height)
	win.AnchorPoint = Vector2.new(0.5, 0.5)
	win.Position = UDim2.fromScale(0.5, 0.5)
	win.BackgroundColor3 = COLORS.Panel
	win.Visible = false
	win.ZIndex = 5 -- draw above the bottom buttons
	win.Parent = screen
	corner(win, 16)
	stroke(win, COLORS.Gold, 3)

	win:SetAttribute("BaseHeight", height)
	table.insert(windows, win)
	win:GetPropertyChangedSignal("Visible"):Connect(updateScrim)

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
	local fit
	if viewport.Y < 520 then
		-- Phones: keep text and the close button big enough to tap, and make tall
		-- windows shorter instead (the shop list scrolls)
		fit = math.min(0.68, (viewport.X - 24) / 420)
		win.Size = UDim2.fromOffset(420, math.min(height, (viewport.Y - 90) / fit))
	else
		fit = math.min(1, (viewport.Y - 60) / height, (viewport.X - 24) / 420)
		win.Size = UDim2.fromOffset(420, height)
	end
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

-- Paid random items policy: the Lucky Shower boosts random odds, so it's hidden for players
-- whose policy restricts paid random items (and if the check fails)
local paidRandomAllowed = false
task.spawn(function()
	local ok, info = pcall(function()
		return game:GetService("PolicyService"):GetPolicyInfoForPlayerAsync(player)
	end)
	paidRandomAllowed = ok and info ~= nil and info.ArePaidRandomItemsRestricted == false
end)

local function promptProduct(key: string)
	local product = Config.Products[key]
	if not product or product.Id == 0 then
		toast(("%s isn't set up yet. Add its product ID in Config."):format(product and product.Name or key), "Bad")
		return
	end
	-- Roblox silently ignores prompts for off-sale products, so say so instead of doing nothing
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(product.Id, Enum.InfoType.Product)
	end)
	if ok and info and info.IsForSale == false then
		toast(("%s isn't on sale yet. Coming soon!"):format(product.Name), "Bad")
		return
	end
	if key == "LuckyShower" and not paidRandomAllowed then
		toast("Lucky Shower isn't available in your region.", "Bad")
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
	if key == "LuckyShower" then
		-- the real odds for this player, before buying (server keeps them current)
		card.Size = UDim2.new(1, -10, 0, 184)
		local head = label(card, "Your odds per meteor: normal -> shower (plus the pity guarantee)", UDim2.new(1, -20, 0, 16), UDim2.fromOffset(10, 70), COLORS.Gold)
		head.TextXAlignment = Enum.TextXAlignment.Left
		local odds = label(card, "", UDim2.new(1, -20, 0, 90), UDim2.fromOffset(10, 88), COLORS.Text)
		odds.TextXAlignment = Enum.TextXAlignment.Left
		odds.TextYAlignment = Enum.TextYAlignment.Top
		local cap = Instance.new("UITextSizeConstraint")
		cap.MaxTextSize = 14
		cap.Parent = odds
		local function paintOdds()
			odds.Text = player:GetAttribute("ShowerOdds") or ""
		end
		player:GetAttributeChangedSignal("ShowerOdds"):Connect(paintOdds)
		paintOdds()
	end
	shopCards[key] = card
end

local function openShop()
	shopCards.StarterPack.Visible = not player:GetAttribute("StarterPackBought")
	shopCards.LuckyShower.Visible = paidRandomAllowed
	showWindow(shopWindow)
end

plusButton.MouseButton1Click:Connect(openShop)

-------------------------------------------------------------------------------
-- Upgrades
-------------------------------------------------------------------------------

local upgradeWindow, upgradeBody = makeWindow("Upgrades", 520)

-- Two tabs: personal upgrades, and the Rebirth Shop (filled in further down)
local upgradeTabs = {}
local showUpgradeTab: (perks: boolean) -> () -- set once the Rebirth Shop page exists
local perkBody = Instance.new("Frame")
perkBody.BackgroundTransparency = 1
perkBody.Position = UDim2.fromOffset(0, 48)
perkBody.Size = UDim2.new(1, 0, 1, -48)
perkBody.Visible = false
perkBody.Parent = upgradeBody

local upgradeScroll = Instance.new("ScrollingFrame")
upgradeScroll.Position = UDim2.fromOffset(0, 48)
upgradeScroll.Size = UDim2.new(1, 0, 1, -48)
upgradeScroll.BackgroundTransparency = 1
upgradeScroll.ScrollBarThickness = 6
upgradeScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
upgradeScroll.CanvasSize = UDim2.new()
upgradeScroll.Parent = upgradeBody
local upgradeLayout = Instance.new("UIListLayout")
upgradeLayout.Padding = UDim.new(0, 6)
upgradeLayout.SortOrder = Enum.SortOrder.LayoutOrder
upgradeLayout.Parent = upgradeScroll

local upgradeRows = {} -- [key] = { Title = TextLabel, Button = TextButton }
local function upgradeRow(order: number, key: string, desc: string, onClick: () -> ())
	local card = Instance.new("Frame")
	card.LayoutOrder = order
	card.Size = UDim2.new(1, -10, 0, 66)
	card.BackgroundColor3 = Color3.fromRGB(40, 40, 70)
	card.Parent = upgradeScroll
	corner(card)
	local title = label(card, "", UDim2.new(1, -140, 0, 30), UDim2.fromOffset(10, 4))
	title.TextXAlignment = Enum.TextXAlignment.Left
	local info = label(card, desc, UDim2.new(1, -140, 0, 24), UDim2.fromOffset(10, 36), COLORS.Muted)
	info.TextXAlignment = Enum.TextXAlignment.Left
	local b = button(card, "", UDim2.fromOffset(120, 50), UDim2.new(1, -128, 0, 8), COLORS.Good)
	b.MouseButton1Click:Connect(onClick)
	upgradeRows[key] = { Title = title, Button = b }
end

local openRebirthConfirm: () -> () = function() end -- set up once the Rebirth dialog exists

upgradeRow(1, "Speed", "Walk faster: +2 speed per level", function()
	Request:FireServer("BuySpeed")
end)
upgradeRow(2, "Pads", "More pads, more comets earning at once", function()
	Request:FireServer("BuyPad")
end)
for i, def in Config.Upgrades do
	upgradeRow(2 + i, def.Key, def.Desc, function()
		Request:FireServer("BuyUpgrade", def.Key)
	end)
end
upgradeRow(50, "Rebirth", "Reset your run and earn Star Cores for the Rebirth Shop", function()
	openRebirthConfirm()
end)

-- Comet Index card at the bottom of the list
local indexCard = Instance.new("Frame")
indexCard.LayoutOrder = 100
indexCard.Size = UDim2.new(1, -10, 0, 92)
indexCard.BackgroundColor3 = Color3.fromRGB(30, 30, 55)
indexCard.Parent = upgradeScroll
corner(indexCard)
local indexLabel = label(indexCard, "", UDim2.new(1, -20, 0, 30), UDim2.fromOffset(10, 4), COLORS.Muted)
indexLabel.TextXAlignment = Enum.TextXAlignment.Left
local indexRow = Instance.new("Frame")
indexRow.BackgroundTransparency = 1
indexRow.Size = UDim2.new(1, -20, 0, 40)
indexRow.Position = UDim2.fromOffset(10, 42)
indexRow.Parent = indexCard
local indexLayout = Instance.new("UIListLayout")
indexLayout.FillDirection = Enum.FillDirection.Horizontal
indexLayout.Padding = UDim.new(0, 4)
indexLayout.Parent = indexRow
local indexDots = {}
for i, r in Config.Rarities do
	local dot = Instance.new("Frame")
	dot.LayoutOrder = i
	dot.Size = UDim2.fromOffset(26, 26) -- 12 rarities fit in one row
	dot.BackgroundColor3 = r.Color
	dot.Parent = indexRow
	corner(dot, 13)
	stroke(dot)
	indexDots[r.Name] = dot
end

local function stardust(): number
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and ls:FindFirstChild("Stardust")
	return v and (v :: NumberValue).Value or 0
end

-- Convention: the price shows red when you can't afford it, grey when maxed
local function setPrice(b: TextButton, cost: number?, money: number)
	if not cost then
		b.Text = "MAX"
		b.BackgroundColor3 = COLORS.Muted
	else
		b.Text = Config.FormatNumber(cost)
		b.BackgroundColor3 = money >= cost and COLORS.Good or COLORS.Bad
	end
end

local function refreshUpgrades()
	local level = player:GetAttribute("SpeedLevel") or 0
	local pads = player:GetAttribute("Pads") or Config.StartPads
	local money = stardust()

	upgradeRows.Speed.Title.Text = ("Speed  Lv %d/%d"):format(level, Config.MaxSpeedLevel)
	setPrice(upgradeRows.Speed.Button, level < Config.MaxSpeedLevel and Config.SpeedCost(level) or nil, money)

	upgradeRows.Pads.Title.Text = ("Comet Pads  %d/%d"):format(pads, Config.MaxPads)
	setPrice(upgradeRows.Pads.Button, pads < Config.MaxPads and Config.PadCost(pads) or nil, money)

	for _, def in Config.Upgrades do
		local lv = player:GetAttribute("Up_" .. def.Key) or 0
		local row = upgradeRows[def.Key]
		-- wing upgrades (Star Forge) stay hidden until their rebirth
		row.Title.Parent.Visible = (player:GetAttribute("Rebirths") or 0) >= (def.MinRebirths or 0)
		row.Title.Text = ("%s  Lv %d/%d"):format(def.Name, lv, def.Max)
		setPrice(row.Button, lv < def.Max and Config.UpgradeCost(def, lv) or nil, money)
	end

	local rebirths = player:GetAttribute("Rebirths") or 0
	local rebirthRow = upgradeRows.Rebirth
	rebirthRow.Title.Text = ("Rebirth  #%d"):format(rebirths + 1)
	if player:GetAttribute("RebirthReady") then
		setPrice(rebirthRow.Button, player:GetAttribute("RebirthCost") or 0, money)
	else
		rebirthRow.Button.Text = "LOCKED"
		rebirthRow.Button.BackgroundColor3 = COLORS.Muted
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
bar.Size = UDim2.fromOffset(760, 64)
bar.Position = UDim2.new(0.5, 0, 1, -80) -- sits above the Roblox tool hotbar (Bonker slot)
bar.Parent = screen

local upgradesButton = button(bar, "Upgrades", UDim2.fromOffset(150, 60), UDim2.fromOffset(0, 0), COLORS.Button)
local shieldButton = button(bar, "Shield", UDim2.fromOffset(150, 60), UDim2.fromOffset(160, 0), Color3.fromRGB(60, 170, 220))
local shopButton = button(bar, "Shop", UDim2.fromOffset(150, 60), UDim2.fromOffset(320, 0), COLORS.Robux)

-------------------------------------------------------------------------------
-- Responsive layout: on short screens (phones) shrink the HUD and keep the
-- middle of the screen clear for the character
-------------------------------------------------------------------------------

local function scaleOf(gui: GuiObject): UIScale
	local s = gui:FindFirstChild("HudScale") :: UIScale?
	if not s then
		s = Instance.new("UIScale")
		s.Name = "HudScale"
		s.Parent = gui
	end
	return s :: UIScale
end

local function applyLayout()
	local vp = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local compact = vp.Y < 520
	local k = compact and math.clamp(vp.Y / 560, 0.55, 0.8) or 1

	-- corner panels: the same small gap to the screen edges on every side (smaller on phones).
	-- The Stardust panel sits just under the Roblox buttons; the music player in the top-right corner.
	local margin = compact and 6 or 10
	currencyPanel.Position = UDim2.fromOffset(margin, margin)
	scaleOf(currencyPanel).Scale = k
	bountyPanel.Position = UDim2.fromOffset(margin, margin + 78 * k)
	scaleOf(bountyPanel).Scale = k
	musicPanel.Position = UDim2.new(1, -margin, 0, margin)
	scaleOf(musicPanel).Scale = k

	showerLabel.AnchorPoint = Vector2.new(0.5, 0)
	showerLabel.Position = UDim2.new(0.5, 0, 0, compact and 4 or 14) -- in the top bar
	scaleOf(showerLabel).Scale = k

	toastHolder.AnchorPoint = Vector2.new(0.5, 0)
	toastHolder.Position = UDim2.new(0.5, 0, 0, compact and 4 or 8)
	scaleOf(toastHolder).Scale = k

	-- Bottom buttons: above the tool hotbar on desktop, near the bottom edge on phones
	-- (the touch hotbar is small and the thumbstick/jump buttons sit to the sides)
	bar.Position = UDim2.new(0.5, 0, 1, compact and -8 or -80)
	scaleOf(bar).Scale = k
	return compact, k
end

upgradesButton.MouseButton1Click:Connect(function()
	refreshUpgrades()
	showUpgradeTab(false)
	showWindow(upgradeWindow)
end)
shopButton.MouseButton1Click:Connect(openShop)

-------------------------------------------------------------------------------
-- Customize menu: a tab per category, each item with Try / Buy / Equip
-------------------------------------------------------------------------------

local customizeWindow, customizeBody = makeWindow("Customize", 520)

local tabRow = Instance.new("ScrollingFrame")
tabRow.Size = UDim2.new(1, 0, 0, 44)
tabRow.BackgroundTransparency = 1
tabRow.ScrollBarThickness = 4
tabRow.ScrollingDirection = Enum.ScrollingDirection.X
tabRow.AutomaticCanvasSize = Enum.AutomaticSize.X
tabRow.CanvasSize = UDim2.new()
tabRow.Parent = customizeBody
local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 6)
tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabLayout.Parent = tabRow

local itemList = Instance.new("ScrollingFrame")
itemList.Position = UDim2.fromOffset(0, 50)
itemList.Size = UDim2.new(1, 0, 1, -50)
itemList.BackgroundTransparency = 1
itemList.ScrollBarThickness = 6
itemList.AutomaticCanvasSize = Enum.AutomaticSize.Y
itemList.CanvasSize = UDim2.new()
itemList.Parent = customizeBody
local itemLayout = Instance.new("UIListLayout")
itemLayout.Padding = UDim.new(0, 6)
itemLayout.SortOrder = Enum.SortOrder.LayoutOrder
itemLayout.Parent = itemList

local currentCategory = Config.CosmeticCategories[1].Key
local itemCards = {} -- { Item = item, Action = TextButton }
local tabButtons = {}

local function ownsCosmetic(category: string, key: string): boolean
	if key == Config.DefaultCosmetic(category) then
		return true
	end
	local owned = player:GetAttribute("CosOwned") or ""
	return string.find("," .. owned .. ",", "," .. category .. "." .. key .. ",", 1, true) ~= nil
end

local function refreshCustomize()
	local money = stardust()
	for _, card in itemCards do
		local item = card.Item
		local action = card.Action
		if player:GetAttribute("Cos_" .. currentCategory) == item.Key then
			action.Text = "EQUIPPED"
			action.BackgroundColor3 = COLORS.Muted
		elseif ownsCosmetic(currentCategory, item.Key) then
			action.Text = "EQUIP"
			action.BackgroundColor3 = COLORS.Button
		elseif item.Premium then
			local prod = Config.PremiumProducts[item.Premium]
			action.Text = prod and ("R$ " .. prod.Price) or "Premium"
			action.BackgroundColor3 = COLORS.Robux
		elseif item.Earn then
			action.Text = "LOCKED"
			action.BackgroundColor3 = COLORS.Muted
		else
			local price = item.Price or 0
			action.Text = Config.FormatNumber(price)
			action.BackgroundColor3 = money >= price and COLORS.Good or COLORS.Bad
		end
	end
end

local function buildItems()
	for _, c in itemList:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	table.clear(itemCards)
	local category = currentCategory
	for i, item in Config.Cosmetics[category] do
		local card = Instance.new("Frame")
		card.LayoutOrder = i
		card.Size = UDim2.new(1, -10, 0, 66)
		card.BackgroundColor3 = item.Premium and Color3.fromRGB(70, 40, 90) or Color3.fromRGB(40, 40, 70)
		card.Parent = itemList
		corner(card)

		local swatchColor = item.Color or (item.Floor and item.Floor[1])
		if swatchColor then
			local swatch = Instance.new("Frame")
			swatch.Size = UDim2.fromOffset(44, 44)
			swatch.Position = UDim2.fromOffset(10, 11)
			swatch.BackgroundColor3 = swatchColor
			swatch.Parent = card
			corner(swatch, 22)
			stroke(swatch)
		end

		local name = label(card, item.Name, UDim2.new(1, -262, 0, 30), UDim2.fromOffset(64, 4), item.Premium and COLORS.Gold or COLORS.Text)
		name.TextXAlignment = Enum.TextXAlignment.Left
		local desc = label(card, item.Desc or "", UDim2.new(1, -262, 0, 24), UDim2.fromOffset(64, 36), COLORS.Muted)
		desc.TextXAlignment = Enum.TextXAlignment.Left

		local id = category .. "." .. item.Key
		local try = button(card, "Try", UDim2.fromOffset(70, 50), UDim2.new(1, -196, 0, 8), COLORS.Panel)
		try.MouseButton1Click:Connect(function()
			Request:FireServer("PreviewCosmetic", id)
		end)
		local action = button(card, "", UDim2.fromOffset(110, 50), UDim2.new(1, -118, 0, 8), COLORS.Good)
		action.MouseButton1Click:Connect(function()
			if ownsCosmetic(category, item.Key) then
				Request:FireServer("EquipCosmetic", id)
			elseif item.Earn then
				toast(item.Desc or "Earn it by playing.")
			elseif item.Premium then
				local prod = Config.PremiumProducts[item.Premium]
				if not prod or prod.Id == 0 then
					toast(item.Name .. " is a premium item, coming soon!", "Big")
				else
					MarketplaceService:PromptProductPurchase(player, prod.Id)
				end
			else
				Request:FireServer("BuyCosmetic", id)
			end
		end)
		table.insert(itemCards, { Item = item, Action = action })
	end
	for key, b in tabButtons do
		b.BackgroundColor3 = key == currentCategory and COLORS.Gold or COLORS.Button
	end
	refreshCustomize()
end

for i, cat in Config.CosmeticCategories do
	local b = button(tabRow, cat.Name, UDim2.fromOffset(96, 38), UDim2.new(), COLORS.Button)
	b.LayoutOrder = i
	b.MouseButton1Click:Connect(function()
		currentCategory = cat.Key
		buildItems()
	end)
	tabButtons[cat.Key] = b
end

local function openCustomize()
	buildItems()
	showWindow(customizeWindow)
end

-------------------------------------------------------------------------------
-- Settings menu: High Detail (off by default on phones), Main, Sound Effects and Music Volume
-------------------------------------------------------------------------------

local UserInputService = game:GetService("UserInputService")
local settingsWindow, settingsBody = makeWindow("Settings", 440)

local function defaultHighDetail(): boolean
	-- Touch-only devices (phones, most tablets) start with High Detail off
	return not (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
end

local detailConn: RBXScriptConnection? = nil
local plotDetailConn: RBXScriptConnection? = nil
local function setPartDetail(inst: Instance, on: boolean)
	if inst:IsA("BasePart") then
		inst.LocalTransparencyModifier = on and 0 or 1
	end
end

local function applyHighDetail(on: boolean)
	highDetailOn = on
	for _, e in game:GetService("Lighting"):GetChildren() do
		if e:IsA("PostEffect") then
			e.Enabled = on
		end
	end
	local map = Workspace:FindFirstChild("Map")
	local zones = map and map:FindFirstChild("Zones")
	if zones then
		for _, d in zones:GetDescendants() do
			setPartDetail(d, on)
		end
		if detailConn then
			detailConn:Disconnect()
		end
		-- StreamingEnabled: parts stream in later, so apply to them too
		detailConn = zones.DescendantAdded:Connect(function(d)
			setPartDetail(d, highDetailOn)
		end)
	end
	-- Observatory extras (railings, pipes, doors) live in each base's HighDetail folder
	local plots = Workspace:FindFirstChild("Plots")
	if plots then
		for _, d in plots:GetDescendants() do
			if d:IsA("BasePart") and d:FindFirstAncestor("HighDetail") then
				setPartDetail(d, on)
			end
		end
		if plotDetailConn then
			plotDetailConn:Disconnect()
		end
		plotDetailConn = plots.DescendantAdded:Connect(function(d)
			if d:IsA("BasePart") and d:FindFirstAncestor("HighDetail") then
				setPartDetail(d, highDetailOn)
			end
		end)
	end
	local ember = map and map:FindFirstChild("EmberSource")
	local emitter = ember and ember:FindFirstChildOfClass("ParticleEmitter")
	if emitter then
		emitter.Enabled = on
	end
	-- Heavy decoration (vetted Toolbox / Blender models) lives in ReplicatedStorage.HighDetailAssets
	-- and is only copied into the world on this client when High Detail is on
	local existing = Workspace:FindFirstChild("HighDetailLocal")
	if existing then
		existing:Destroy()
	end
	local assets = ReplicatedStorage:FindFirstChild("HighDetailAssets")
	if on and assets then
		local copy = assets:Clone()
		copy.Name = "HighDetailLocal"
		copy.Parent = Workspace
	end
end

local function toggleRow(y: number, title: string, desc: string, get: () -> boolean, set: (boolean) -> ()): () -> ()
	local info = label(settingsBody, title, UDim2.new(1, -140, 0, 30), UDim2.fromOffset(4, y))
	info.TextXAlignment = Enum.TextXAlignment.Left
	local sub = label(settingsBody, desc, UDim2.new(1, -140, 0, 22), UDim2.fromOffset(4, y + 32), COLORS.Muted)
	sub.TextXAlignment = Enum.TextXAlignment.Left
	local b = button(settingsBody, "", UDim2.fromOffset(120, 50), UDim2.new(1, -124, 0, y + 2), COLORS.Good)
	local function paint()
		local v = get()
		b.Text = v and "ON" or "OFF"
		b.BackgroundColor3 = v and COLORS.Good or COLORS.Muted
	end
	b.MouseButton1Click:Connect(function()
		set(not get())
		paint()
	end)
	paint()
	return paint
end

local paintHighDetail = toggleRow(0, "High Detail", "Extra decoration and effects (off on phones)", function()
	return highDetailOn
end, function(v)
	applyHighDetail(v)
	Request:FireServer("SetSetting", "HighDetail", v)
end)
-- The admin panel flips High Detail for this client only (not saved)
player:GetAttributeChangedSignal("AdminHighDetail"):Connect(function()
	applyHighDetail(player:GetAttribute("AdminHighDetail") == true)
	paintHighDetail()
end)
-- A 0-100% slider (mouse and touch). set(v, done): done is true when the drag ends.
local function sliderRow(y: number, title: string, get: () -> number, set: (number, boolean) -> ()): () -> ()
	local info = label(settingsBody, title, UDim2.new(1, -140, 0, 30), UDim2.fromOffset(4, y))
	info.TextXAlignment = Enum.TextXAlignment.Left
	local value = label(settingsBody, "", UDim2.fromOffset(120, 30), UDim2.new(1, -124, 0, y))
	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, -8, 0, 22)
	bar.Position = UDim2.fromOffset(4, y + 36)
	bar.BackgroundColor3 = COLORS.Muted
	bar.Parent = settingsBody
	corner(bar, 11)
	stroke(bar)
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = COLORS.Good
	fill.Parent = bar
	corner(fill, 11)
	local function paint()
		local v = get()
		fill.Size = UDim2.fromScale(v, 1)
		value.Text = ("%d%%"):format(math.round(v * 100))
	end
	local dragging = false
	local function setFrom(x: number, done: boolean)
		local v = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
		set(math.round(v * 20) / 20, done)
		paint()
	end
	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFrom(input.Position.X, false)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			setFrom(input.Position.X, false)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			setFrom(input.Position.X, true)
		end
	end)
	paint()
	return paint
end

local paintMasterVolume = sliderRow(76, "Main Volume", function()
	return masterVolume
end, function(v, done)
	masterVolume = v
	applyMusicVolume()
	if done then
		play("Click") -- a sample at the new level
		Request:FireServer("SetSetting", "MasterVolume", v)
	end
end)
local paintGameVolume = sliderRow(152, "Sound Effects Volume", function()
	return gameVolume
end, function(v, done)
	gameVolume = v
	if done then
		play("Click") -- a sample at the new level
		Request:FireServer("SetSetting", "GameVolume", v)
	end
end)
local paintMusicVolume = sliderRow(228, "Music Volume", function()
	return musicVolume
end, function(v, done)
	musicVolume = v
	applyMusicVolume()
	if done then
		Request:FireServer("SetSetting", "MusicVolume", v)
	end
end)

local paintShake = toggleRow(304, "Screen Shake", "Camera shake on impacts, bonks and alarms", function()
	return shakeOn
end, function(v)
	shakeOn = v
	Request:FireServer("SetSetting", "Shake", v)
end)

-- Apply the saved settings once the server has loaded them (else the device default)
task.spawn(function()
	while (player:GetAttribute("PlotIndex") or 0) == 0 do
		task.wait(0.5)
	end
	local savedDetail = player:GetAttribute("Set_HighDetail")
	if savedDetail == nil then
		applyHighDetail(defaultHighDetail())
	else
		applyHighDetail(savedDetail == true)
	end
	-- older saves only have the Sound Effects on/off switch: off means Game Volume 0
	local savedGame = player:GetAttribute("Set_GameVolume")
	if type(savedGame) == "number" then
		gameVolume = savedGame
	elseif player:GetAttribute("Set_Sfx") == false then
		gameVolume = 0
	end
	local savedMaster = player:GetAttribute("Set_MasterVolume")
	if type(savedMaster) == "number" then
		masterVolume = savedMaster
	end
	local savedMusic = player:GetAttribute("Set_MusicVolume")
	if type(savedMusic) == "number" then
		musicVolume = savedMusic
	end
	shakeOn = player:GetAttribute("Set_Shake") ~= false
	applyMusicVolume()
	paintShake()
	paintHighDetail()
	paintMasterVolume()
	paintGameVolume()
	paintMusicVolume()
end)

-- Extra HUD buttons on the bottom bar
local customizeButton = button(bar, "Customize", UDim2.fromOffset(150, 60), UDim2.fromOffset(480, 0), Color3.fromRGB(150, 90, 230))
customizeButton.MouseButton1Click:Connect(openCustomize)
local settingsButton = button(bar, "Settings", UDim2.fromOffset(120, 60), UDim2.fromOffset(640, 0), COLORS.Panel)
settingsButton.MouseButton1Click:Connect(function()
	showWindow(settingsWindow)
end)

-------------------------------------------------------------------------------
-- Rebirth confirm dialog
-------------------------------------------------------------------------------

local rebirthWindow, rebirthBody = makeWindow("Rebirth?", 330)
local rebirthText = label(rebirthBody, "", UDim2.new(1, 0, 0, 170), UDim2.fromOffset(0, 0))
rebirthText.TextWrapped = true
local rebirthYes = button(rebirthBody, "REBIRTH", UDim2.new(0.48, 0, 0, 64), UDim2.new(0, 0, 0, 190), Color3.fromRGB(170, 90, 255))
local rebirthNo = button(rebirthBody, "Not yet", UDim2.new(0.48, 0, 0, 64), UDim2.new(0.52, 0, 0, 190), COLORS.Bad)

openRebirthConfirm = function()
	if not player:GetAttribute("RebirthReady") then
		toast(("Rebirth unlocks at Observatory Lv %d with %d pads."):format(Config.RebirthMinObsLevel, Config.RebirthMinPads), "Bad")
		return
	end
	rebirthText.Text = ("Reset your Stardust, Speed, pads and upgrades.\nKeep your cosmetics, Comet Index, perks and Robux items.\n\nCost: %s Stardust\nReward: +%d Star Cores for the Rebirth Shop"):format(
		Config.FormatNumber(player:GetAttribute("RebirthCost") or 0),
		Config.StarCoresFor((player:GetAttribute("Rebirths") or 0) + 1)
	)
	showWindow(rebirthWindow)
end

rebirthYes.MouseButton1Click:Connect(function()
	Request:FireServer("Rebirth")
	rebirthWindow.Visible = false
	openWindow = nil
end)
rebirthNo.MouseButton1Click:Connect(function()
	rebirthWindow.Visible = false
	openWindow = nil
end)

-------------------------------------------------------------------------------
-- Rebirth Shop (Phase 4): perks bought with Star Cores. The server checks every buy.
-- A tab of the Upgrades window, unlocked by your first rebirth.
-------------------------------------------------------------------------------

local coresLabel = label(perkBody, "", UDim2.new(1, 0, 0, 30), UDim2.fromOffset(0, 0), Color3.fromRGB(200, 140, 255))
coresLabel.TextXAlignment = Enum.TextXAlignment.Left
local perkHint = label(perkBody, "Perks are kept through every rebirth. Each rebirth pays 3 + its number in Star Cores.", UDim2.new(1, 0, 0, 36), UDim2.fromOffset(0, 32), COLORS.Muted)
perkHint.TextWrapped = true
perkHint.TextXAlignment = Enum.TextXAlignment.Left
local perkRows = {} -- [key] = { Title, Button }
for i, perk in Config.Perks do
	local card = Instance.new("Frame")
	card.Size = UDim2.new(1, 0, 0, 66)
	card.Position = UDim2.fromOffset(0, 76 + (i - 1) * 74)
	card.BackgroundColor3 = Color3.fromRGB(50, 35, 80)
	card.Parent = perkBody
	corner(card)
	local title = label(card, "", UDim2.new(1, -140, 0, 30), UDim2.fromOffset(10, 4))
	title.TextXAlignment = Enum.TextXAlignment.Left
	local info = label(card, perk.Desc, UDim2.new(1, -140, 0, 24), UDim2.fromOffset(10, 36), COLORS.Muted)
	info.TextXAlignment = Enum.TextXAlignment.Left
	local b = button(card, "", UDim2.fromOffset(120, 50), UDim2.new(1, -128, 0, 8), COLORS.Good)
	b.MouseButton1Click:Connect(function()
		Request:FireServer("BuyPerk", perk.Key)
	end)
	perkRows[perk.Key] = { Title = title, Button = b }
end

local function refreshPerks()
	local cores = player:GetAttribute("StarCores") or 0
	coresLabel.Text = ("Star Cores: %d"):format(cores)
	for _, perk in Config.Perks do
		local lv = player:GetAttribute("Perk_" .. perk.Key) or 0
		local row = perkRows[perk.Key]
		row.Title.Text = ("%s  Lv %d/%d"):format(perk.Name, lv, perk.Max)
		if lv >= perk.Max then
			row.Button.Text = "MAX"
			row.Button.BackgroundColor3 = COLORS.Muted
		else
			local cost = Config.PerkCost(perk, lv)
			row.Button.Text = ("%d Core%s"):format(cost, cost == 1 and "" or "s")
			row.Button.BackgroundColor3 = cores >= cost and COLORS.Good or COLORS.Bad
		end
	end
end

function showUpgradeTab(perks: boolean)
	if perks and (player:GetAttribute("Rebirths") or 0) < 1 then
		toast("The Rebirth Shop opens after your first rebirth.", "Bad")
		perks = false
	end
	upgradeScroll.Visible = not perks
	perkBody.Visible = perks
	upgradeTabs.Upgrades.BackgroundColor3 = perks and COLORS.Button or COLORS.Gold
	upgradeTabs.Perks.BackgroundColor3 = perks and COLORS.Gold or COLORS.Button
	if perks then
		refreshPerks()
	end
end
upgradeTabs.Upgrades = button(upgradeBody, "Upgrades", UDim2.fromOffset(150, 40), UDim2.new(), COLORS.Gold)
upgradeTabs.Upgrades.MouseButton1Click:Connect(function()
	showUpgradeTab(false)
end)
upgradeTabs.Perks = button(upgradeBody, "Rebirth Shop", UDim2.fromOffset(170, 40), UDim2.fromOffset(158, 0), COLORS.Button)
upgradeTabs.Perks.MouseButton1Click:Connect(function()
	showUpgradeTab(true)
end)

-- Drop a carried comet where you stand: a button above Shield while carrying, or Q / B
local dropButton = button(bar, "Drop (Q)", UDim2.fromOffset(150, 40), UDim2.fromOffset(160, -48), Color3.fromRGB(230, 120, 60))
dropButton.Visible = false
local function dropComet()
	if player:GetAttribute("Carrying") then
		Request:FireServer("DropComet")
	end
end
dropButton.MouseButton1Click:Connect(dropComet)
game:GetService("ContextActionService"):BindAction("DropComet", function(_, state)
	if state == Enum.UserInputState.Begin and player:GetAttribute("Carrying") then
		dropComet()
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end, false, Enum.KeyCode.Q, Enum.KeyCode.ButtonB)
player:GetAttributeChangedSignal("Carrying"):Connect(function()
	dropButton.Visible = player:GetAttribute("Carrying") == true
end)

-- The Rebirth Shop tab shows your Star Cores once you've rebirthed
local function refreshPerkEntry()
	local unlocked = (player:GetAttribute("Rebirths") or 0) >= 1
	upgradeTabs.Perks.Text = unlocked and ("Rebirth Shop (%d)"):format(player:GetAttribute("StarCores") or 0) or "Rebirth Shop"
	upgradeTabs.Perks.TextTransparency = unlocked and 0 or 0.5
	if perkBody.Visible then
		refreshPerks()
	end
end
refreshPerkEntry()
player.AttributeChanged:Connect(function(name)
	if name == "Rebirths" or name == "StarCores" or string.sub(name, 1, 5) == "Perk_" then
		refreshPerkEntry()
	end
end)

-------------------------------------------------------------------------------
-- Research Lab window (opened from the terminal in your lab)
-------------------------------------------------------------------------------

local labWindow, labBody = makeWindow("Research Lab", 550)
local rpLabel = label(labBody, "", UDim2.new(1, 0, 0, 30), UDim2.fromOffset(0, 0), Color3.fromRGB(120, 230, 255))
rpLabel.TextXAlignment = Enum.TextXAlignment.Left
local labHint = label(labBody, "Bring comets home to earn Research Points. Research is kept when you rebirth.", UDim2.new(1, 0, 0, 36), UDim2.fromOffset(0, 32), COLORS.Muted)
labHint.TextWrapped = true
labHint.TextXAlignment = Enum.TextXAlignment.Left
-- one card per research, except a Group (Quick Rebuild I-IV) shares one card showing its next level
local labSlots = {} -- { Key, Defs }
local slotOf = {}
for _, def in Config.Research do
	local slot = def.Group and slotOf[def.Group]
	if not slot then
		slot = { Key = def.Group or def.Key, Defs = {} }
		table.insert(labSlots, slot)
		if def.Group then
			slotOf[def.Group] = slot
		end
	end
	table.insert(slot.Defs, def)
end
local labRows = {} -- [slot key] = { Title, Info, Button, Def }
for i, slot in labSlots do
	local card = Instance.new("Frame")
	card.Size = UDim2.new(1, 0, 0, 74)
	card.Position = UDim2.fromOffset(0, 76 + (i - 1) * 80)
	card.BackgroundColor3 = Color3.fromRGB(40, 40, 70)
	card.Parent = labBody
	corner(card)
	local title = label(card, slot.Defs[1].Name, UDim2.new(1, -150, 0, 28), UDim2.fromOffset(10, 4))
	title.TextXAlignment = Enum.TextXAlignment.Left
	local info = label(card, "", UDim2.new(1, -150, 0, 34), UDim2.fromOffset(10, 34), COLORS.Muted)
	info.TextXAlignment = Enum.TextXAlignment.Left
	info.TextWrapped = true
	local cap = Instance.new("UITextSizeConstraint")
	cap.MaxTextSize = 16 -- short texts like "Researched" would otherwise blow up
	cap.Parent = info
	local b = button(card, "", UDim2.fromOffset(130, 58), UDim2.new(1, -138, 0, 8), COLORS.Good)
	local row = { Title = title, Info = info, Button = b, Def = slot.Defs[1] }
	b.MouseButton1Click:Connect(function()
		Request:FireServer("Research", row.Def.Key)
	end)
	labRows[slot.Key] = row
end

local function refreshLab()
	local rp = player:GetAttribute("ResearchPoints") or 0
	local money = stardust()
	local done = {}
	for key in string.gmatch(player:GetAttribute("Research") or "", "[^,]+") do
		done[key] = true
	end
	rpLabel.Text = ("Research Points: %s"):format(Config.FormatNumber(rp))
	local unlocked = player:GetAttribute("UnlockedTiers") or Config.BaseTiers
	local nextRarity = Config.Rarities[unlocked + 1]
	for _, slot in labSlots do
		local def = slot.Defs[#slot.Defs] -- a group's next level, or its last when all are done
		for _, d in slot.Defs do
			if not done[d.Key] then
				def = d
				break
			end
		end
		local row = labRows[slot.Key]
		row.Def = def
		row.Title.Text = def.Name
		if def.Tier then
			row.Info.Text = nextRarity and ("Unlocks the next rarity: %s"):format(nextRarity.Name) or "Every rarity is unlocked"
		else
			row.Info.Text = def.Desc or ""
		end
		if done[def.Key] then
			row.Button.Text = "DONE"
			row.Button.BackgroundColor3 = COLORS.Muted
			row.Info.Text = def.Desc or "Researched"
		elseif def.Needs and not done[def.Needs] then
			row.Button.Text = "LOCKED"
			row.Button.BackgroundColor3 = COLORS.Muted
			row.Info.Text = ("Needs %s"):format(Config.GetResearch(def.Needs).Name)
		else
			row.Button.Text = ("%d RP + %s"):format(def.RP, Config.FormatNumber(def.Stardust))
			row.Button.BackgroundColor3 = (rp >= def.RP and money >= def.Stardust) and COLORS.Good or COLORS.Bad
		end
	end
end

local function openLab()
	refreshLab()
	showWindow(labWindow)
end

-------------------------------------------------------------------------------
-- Star Scope window (the Dome's telescope): pick a rival base to mark for a heist
-------------------------------------------------------------------------------

local scopeWindow, scopeBody = makeWindow("Star Scope", 520)
local scopeStatus = label(scopeBody, "", UDim2.new(1, 0, 0, 70), UDim2.fromOffset(0, 0), COLORS.Muted)
scopeStatus.TextWrapped = true
scopeStatus.TextXAlignment = Enum.TextXAlignment.Left
local scopeList = Instance.new("ScrollingFrame")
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
				scopeWindow.Visible = false
				openWindow = nil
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
task.spawn(function()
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
end)

-- Starport kiosks open the same windows as the HUD buttons
game:GetService("ProximityPromptService").PromptTriggered:Connect(function(prompt)
	if prompt.Name == "OpenUpgrades" then
		refreshUpgrades()
		showUpgradeTab(false)
		showWindow(upgradeWindow)
	elseif prompt.Name == "OpenShop" then
		openShop()
	elseif prompt.Name == "OpenCustomize" then
		openCustomize()
	end
end)

-- Ambient shooting stars (local only, purely visual)
task.spawn(function()
	local colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 210, 255), Color3.fromRGB(255, 220, 160) }
	while true do
		task.wait(math.random(30, 80) / 10)
		local camera = Workspace.CurrentCamera
		if camera and highDetailOn then
			local base = camera.CFrame.Position
			local a = math.random() * math.pi * 2
			local start = base + Vector3.new(math.cos(a) * 400, math.random(220, 320), math.sin(a) * 400)
			local dir = Vector3.new(math.cos(a + 2), -0.35, math.sin(a + 2)).Unit
			local star = Instance.new("Part")
			star.Anchored = true
			star.CanCollide = false
			star.CanQuery = false
			star.CanTouch = false
			star.CastShadow = false
			star.Material = Enum.Material.Neon
			star.Color = colors[math.random(1, #colors)]
			star.Size = Vector3.new(0.8, 0.8, 26)
			star.CFrame = CFrame.lookAt(start, start + dir)
			star.Parent = Workspace
			local t = TweenService:Create(star, TweenInfo.new(1.1, Enum.EasingStyle.Linear), {
				CFrame = CFrame.lookAt(start + dir * 320, start + dir * 321),
				Transparency = 1,
			})
			t:Play()
			t.Completed:Connect(function()
				star:Destroy()
			end)
		end
	end
end)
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
			-- a pointer, not a forced pop-up (Roblox: no pushy offers)
			toast("Bounties and bigger comets speed things up. Boosts are in the Shop (+).")
		end
	elseif kind == "Bad" then
		play("Alarm")
	end
end)

-- After a moment worth sharing (Epic+ deposit or a heist), offer an invite once per session:
-- a small button for 10 s, never a forced prompt
local inviteShown = false
local function showInvite()
	if inviteShown then
		return
	end
	local SocialService = game:GetService("SocialService")
	local ok, can = pcall(SocialService.CanSendGameInviteAsync, SocialService, player)
	if not (ok and can) then
		return
	end
	inviteShown = true
	local b = button(screen, "Nice catch! Invite a friend", UDim2.fromOffset(300, 44), UDim2.new(0.5, -150, 0, 70), COLORS.Robux)
	b.MouseButton1Click:Connect(function()
		b:Destroy()
		pcall(SocialService.PromptGameInvite, SocialService, player)
	end)
	task.delay(10, function()
		if b.Parent then
			b:Destroy()
		end
	end)
end

local lastAlarm = -math.huge
Fx.OnClientEvent:Connect(function(kind: string, position: any, color: Color3?)
	if kind == "MeteorHint" and typeof(position) == "Instance" and color then
		-- a faint tint of the rarity this meteor would be for you (other players see their own)
		local meteor = position :: BasePart
		if meteor:GetAttribute("Rarity") then
			return
		end
		meteor.Color = meteor.Color:Lerp(color, 0.25)
		local light = meteor:FindFirstChildOfClass("PointLight")
		if light then
			light.Color = light.Color:Lerp(color, 0.5)
		end
		local sparkles = meteor:FindFirstChild("Sparkles") :: ParticleEmitter?
		if sparkles then
			sparkles.Color = ColorSequence.new(sparkles.Color.Keypoints[1].Value, color)
		end
	elseif kind == "Impact" and position then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local dist = root and (root.Position - position).Magnitude or 1000
		if dist < 120 then
			play("Impact")
			shake(math.clamp(2.5 - dist / 50, 0.3, 2.5), 0.35)
		end
	elseif kind == "InviteMoment" then
		showInvite()
	elseif kind == "Pickup" then
		play("Pickup")
		shake(0.3, 0.15)
	elseif kind == "Deposit" then
		play("Deposit")
		shake(0.6, 0.25)
	elseif kind == "Bonk" then
		play("Bonk")
	elseif kind == "Alarm" then
		-- thieves and intruders: at most one alarm sound every 20 s (the notice still shows)
		if os.clock() - lastAlarm > 20 then
			lastAlarm = os.clock()
			play("Alarm")
		end
		shake(1, 0.4)
	elseif kind == "Purchase" or kind == "Upgrade" then
		play("Purchase")
	elseif kind == "Shower" then
		play("Chime")
		shake(1.2, 0.8)
	elseif kind == "Uplink" and position then
		-- Satellite Uplink: a tall beam of light where a rare comet is about to land (only you see it)
		play("Pickup")
		local beamPart = Instance.new("Part")
		beamPart.Anchored = true
		beamPart.CanCollide = false
		beamPart.CanQuery = false
		beamPart.CanTouch = false
		beamPart.CastShadow = false
		beamPart.Material = Enum.Material.Neon
		beamPart.Color = color or Color3.new(1, 1, 1)
		beamPart.Transparency = 0.4
		beamPart.Size = Vector3.new(2, 120, 2)
		beamPart.CFrame = CFrame.new(position + Vector3.new(0, 60, 0))
		beamPart.Parent = Workspace
		TweenService:Create(beamPart, TweenInfo.new(Config.LandingWarning + 1.5), { Transparency = 1 }):Play()
		task.delay(Config.LandingWarning + 1.6, function()
			beamPart:Destroy()
		end)
	elseif kind == "RebirthPrompt" then
		openRebirthConfirm()
	elseif kind == "OpenLab" then
		openLab()
	elseif kind == "OpenScope" then
		openScope(position, color)
	elseif kind == "Build" and position then
		-- Tycoon build-in: a sparkle burst where the new machinery appears
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and (root.Position - position).Magnitude < 90 then
			play("Purchase")
		end
		local holder = Instance.new("Part")
		holder.Anchored = true
		holder.CanCollide = false
		holder.CanQuery = false
		holder.CanTouch = false
		holder.Transparency = 1
		holder.Size = Vector3.new(1, 1, 1)
		holder.Position = position
		holder.Parent = Workspace
		local burst = Instance.new("ParticleEmitter")
		burst.Color = ColorSequence.new(color or Color3.fromRGB(255, 220, 120), Color3.new(1, 1, 1))
		burst.LightEmission = 1
		burst.Size = NumberSequence.new(0.7, 0)
		burst.Lifetime = NumberRange.new(0.6, 1.2)
		burst.Speed = NumberRange.new(8, 14)
		burst.SpreadAngle = Vector2.new(180, 180)
		burst.Rate = 0
		burst.Parent = holder
		burst:Emit(40)
		task.delay(2, function()
			holder:Destroy()
		end)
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

-- Tycoon button labels (name + price). The buttons on your own lot always show a small
-- label, readable from across the lot and through walls, so you can find the next buy.
-- The nearest button within 18 studs (any lot) shows the big one.
local LABEL_RANGE = 18
local FAR_SIZE = UDim2.fromOffset(150, 40)
local nextBeam = Instance.new("Part") -- local only: a light pillar over your next buy
nextBeam.Name = "NextBuyBeam"
nextBeam.Shape = Enum.PartType.Cylinder
nextBeam.Size = Vector3.new(40, 1.2, 1.2)
nextBeam.Material = Enum.Material.Neon
nextBeam.Color = Color3.fromRGB(255, 210, 80)
nextBeam.Transparency = 0.45
nextBeam.Anchored = true
nextBeam.CanCollide = false
nextBeam.CanQuery = false
nextBeam.CanTouch = false
nextBeam.CastShadow = false
local NEAR_SIZE = UDim2.fromOffset(180, 56)
local buyButtons: { BasePart } = {}
local function trackButton(inst: Instance)
	if inst:IsA("BasePart") and inst:GetAttribute("BuyButton") then
		table.insert(buyButtons, inst)
	end
end
plotsFolder.DescendantAdded:Connect(trackButton)
for _, d in plotsFolder:GetDescendants() do
	trackButton(d)
end
task.spawn(function()
	while true do
		task.wait(0.2)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local nearest, best = nil, LABEL_RANGE
		if root then
			for _, b in buyButtons do
				if b.Parent and b.Transparency < 1 then
					local d = (b.Position - root.Position).Magnitude
					if d < best then
						nearest, best = b, d
					end
				end
			end
		end
		local myPlot = plotsFolder:FindFirstChild("Plot" .. (player:GetAttribute("PlotIndex") or 0))
		-- the cheapest button on your lot is "next": a tall beam over it and a gold label
		local nextButton, nextCost = nil, math.huge
		for _, b in buyButtons do
			local cost = b:GetAttribute("Cost")
			if cost and cost < nextCost and b.Parent and b.Transparency < 1 and myPlot and b:IsDescendantOf(myPlot) then
				nextButton, nextCost = b, cost
			end
		end
		for _, b in buyButtons do
			local gui = b:FindFirstChild("NearLabel") :: BillboardGui?
			if gui then
				local own = myPlot ~= nil and b:IsDescendantOf(myPlot)
				gui.Enabled = b.Parent ~= nil and b.Transparency < 1 and (b == nearest or own)
				gui.Size = (b == nearest or b == nextButton) and NEAR_SIZE or FAR_SIZE
				local text = gui:FindFirstChildOfClass("TextLabel")
				if text then
					text.TextStrokeColor3 = b == nextButton and Color3.fromRGB(150, 100, 0) or Color3.new(0, 0, 0)
				end
			end
		end
		if nextButton then
			nextBeam.CFrame = CFrame.new(nextButton.Position + Vector3.new(0, 20, 0)) * CFrame.Angles(0, 0, math.rad(90))
			nextBeam.Parent = Workspace
		else
			nextBeam.Parent = nil
		end
	end
end)

-- Make your own observatory sign stand out (gold, visible from farther, local-only)
task.spawn(function()
	while (player:GetAttribute("PlotIndex") or 0) == 0 do
		task.wait(0.5)
	end
	local plot = plotsFolder:WaitForChild("Plot" .. player:GetAttribute("PlotIndex"))
	local anchor = plot:WaitForChild("SignAnchor")
	local gui = anchor:FindFirstChildOfClass("BillboardGui")
	local text = gui and gui:FindFirstChildOfClass("TextLabel")
	if gui and text then
		gui.Size = UDim2.fromOffset(300, 50)
		gui.MaxDistance = 400
		gui.AlwaysOnTop = true
	end
end)

-------------------------------------------------------------------------------
-- Tutorial: a beam that shows where to go, one short line per step
-------------------------------------------------------------------------------

local tutorialLabel = label(screen, "", UDim2.fromOffset(520, 40), UDim2.new(0.5, -260, 1, -196), COLORS.Text)
tutorialLabel.Visible = false
tutorialLabel.AnchorPoint = Vector2.new(0.5, 1)

local function layoutAll()
	local compact, k = applyLayout()
	-- the tutorial line sits just above the bottom buttons
	tutorialLabel.Position = UDim2.new(0.5, 0, 1, compact and -(8 + 64 * k + 6) or -156)
	-- the Drop button sits in the scaled bar: keep it at least 44 px tall on phones
	local dropH = compact and math.max(40, 44 / k) or 40
	dropButton.Size = UDim2.fromOffset(150, dropH)
	dropButton.Position = UDim2.fromOffset(160, -(dropH + 8))
	scaleOf(tutorialLabel).Scale = k
end
layoutAll()
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(layoutAll)
end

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
		local scanUntil = Workspace:GetAttribute("ScannerUntil") or 0
		local scanGoal = Workspace:GetAttribute("ScannerGoal") or 0
		local scanDone = (Workspace:GetAttribute("ScannerProgress") or 0)
		if scanUntil > serverNow() and scanGoal > 0 then
			-- during a shower the top line is the co-op Shower Scanner
			showerLabel.Text = scanDone >= scanGoal and "Shower Scanner complete!"
				or ("Shower Scanner: %d/%d comets home (%s)"):format(scanDone, scanGoal, formatTime(scanUntil - serverNow()))
		elseif nextShower then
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
		if customizeWindow.Visible then
			refreshCustomize()
		end
		if labWindow.Visible then
			refreshLab() -- Stardust changes every tick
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

-------------------------------------------------------------------------------
-- First-join intro: a skippable ~7 s fly-through for players who haven't done
-- the tutorial. Client-only (the falling comet here is a local effect).
-------------------------------------------------------------------------------

local function playIntro()
	local camera = Workspace.CurrentCamera
	local plot = plotsFolder:WaitForChild("Plot" .. player:GetAttribute("PlotIndex"), 10)
	local character = player.Character or player.CharacterAdded:Wait()
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not plot or not root then
		return
	end
	local floor = plot:WaitForChild("Floor") :: BasePart
	local depositPart = plot:WaitForChild("Deposit") :: BasePart

	local gui = Instance.new("ScreenGui")
	gui.Name = "IntroGui"
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 10
	gui.ResetOnSpawn = false
	gui.Parent = playerGui

	for _, y in { 0, 1 } do -- cinematic letterbox bars
		local bar = Instance.new("Frame")
		bar.BackgroundColor3 = Color3.new(0, 0, 0)
		bar.BorderSizePixel = 0
		bar.AnchorPoint = Vector2.new(0, y)
		bar.Position = UDim2.fromScale(0, y)
		bar.Size = UDim2.fromScale(1, 0.11)
		bar.Parent = gui
	end

	local caption = label(gui, "", UDim2.fromScale(0.8, 0.1), UDim2.fromScale(0.1, 0.72), COLORS.Gold)
	caption.Font = Enum.Font.GothamBlack
	caption.TextTransparency = 1

	local skip = button(gui, "Skip", UDim2.fromOffset(110, 48), UDim2.new(1, -126, 1, -64), COLORS.Panel)

	local skipped = false
	local current: Tween? = nil
	skip.MouseButton1Click:Connect(function()
		skipped = true
		if current then
			current:Cancel()
		end
	end)

	local function say(text: string)
		caption.Text = text
		caption.TextTransparency = 1
		TweenService:Create(caption, TweenInfo.new(0.3), { TextTransparency = 0 }):Play()
	end

	local function fly(to: CFrame, seconds: number)
		if skipped then
			return
		end
		current = TweenService:Create(camera, TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { CFrame = to })
		current:Play()
		current.Completed:Wait()
	end

	screen.Enabled = false
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 190, 160), Vector3.zero)

	-- Shot 1: a comet slams into the crater
	say("Catch falling comets!")
	task.delay(0.9, function()
		local target = Vector3.new(8, 2.5, -6)
		local comet = Instance.new("Part")
		comet.Shape = Enum.PartType.Ball
		comet.Size = Vector3.new(5, 5, 5)
		comet.Material = Enum.Material.Neon
		comet.Color = Color3.fromRGB(255, 170, 40)
		comet.Anchored = true
		comet.CanCollide = false
		comet.CanQuery = false
		comet.CFrame = CFrame.new(target + Vector3.new(60, 200, 40))
		comet.Parent = Workspace
		local fall = TweenService:Create(comet, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = CFrame.new(target) })
		fall:Play()
		fall.Completed:Wait()
		play("Impact")
		local boom = Instance.new("Explosion")
		boom.Position = target
		boom.BlastPressure = 0
		boom.BlastRadius = 0
		boom.DestroyJointRadiusPercent = 0
		boom.Parent = Workspace
		task.delay(1.5, function()
			comet:Destroy()
		end)
	end)
	fly(CFrame.lookAt(Vector3.new(30, 45, 70), Vector3.new(8, 0, -6)), 2.4)

	-- Shot 2: your observatory
	if not skipped then
		say("Bring them home to your observatory")
	end
	fly(CFrame.lookAt((floor.CFrame * CFrame.new(18, 22, -48)).Position, depositPart.Position), 2.2)

	-- Shot 3: behind your character
	if not skipped then
		say("...and don't get bonked!")
	end
	fly(root.CFrame * CFrame.new(0, 6, 14) * CFrame.Angles(math.rad(-12), 0, 0), 1.6)
	if not skipped then
		task.wait(0.6)
	end

	-- Hand control back
	camera.CameraType = Enum.CameraType.Custom
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
	screen.Enabled = true
	gui:Destroy()
end

task.spawn(function()
	while (player:GetAttribute("PlotIndex") or 0) == 0 do
		task.wait(0.25)
	end
	-- Studio-only test hook: set the "DebugForceIntro" attribute on ReplicatedStorage to replay it
	local force = game:GetService("RunService"):IsStudio() and ReplicatedStorage:GetAttribute("DebugForceIntro") == true
	if force or not player:GetAttribute("TutorialDone") then
		local ok, err = pcall(playIntro)
		if not ok then
			warn("[Intro] skipped:", err)
			Workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
			screen.Enabled = true
		end
	end
end)
