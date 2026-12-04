-- Leaderboards (ModuleScript in ServerScriptService)
-- Two global boards next to the crater: Most Stardust Earned (lifetime) and Best Income (per second).
-- Scores are pushed to OrderedDataStores every minute and the top 10 are read back.
-- Reads player stats from the "TotalEarned" and "Rate" player attributes, so it
-- doesn't need to know anything about GameServer's internals.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))

local Leaderboards = {}

local UPDATE_INTERVAL = 60
local TOP_N = 10
local BOARD_RADIUS = 100

local BOARDS = {
	{ Key = "TotalEarned", Title = "MOST STARDUST EARNED", Store = "CatchAComet_TopEarned_v1", Angle = 30, Color = Color3.fromRGB(255, 200, 60) },
	{ Key = "Rate", Title = "BEST INCOME /s", Store = "CatchAComet_TopIncome_v1", Angle = 210, Color = Color3.fromRGB(120, 255, 255) },
}

local nameCache = {}
local function nameFor(userId: number): string
	if nameCache[userId] then
		return nameCache[userId]
	end
	local name = "Player" .. math.abs(userId) -- Studio test players have negative ids
	if userId > 0 then
		local ok, result = pcall(function()
			return Players:GetNameFromUserIdAsync(userId)
		end)
		if ok and result then
			name = result
		end
	end
	nameCache[userId] = name
	return name
end

local function scoreFor(player: Player, key: string): number
	return math.floor(player:GetAttribute(key) or 0)
end

local function buildBoard(def, parent: Instance, slot: CFrame?)
	local cf = slot
	if not cf then
		local a = math.rad(def.Angle)
		local pos = Vector3.new(math.cos(a) * BOARD_RADIUS, 12, math.sin(a) * BOARD_RADIUS)
		cf = CFrame.lookAt(pos, Vector3.new(0, 12, 0)) -- front face looks at the crater
	end

	local model = Instance.new("Model")
	model.Name = "Leaderboard_" .. def.Key

	local board = Instance.new("Part")
	board.Name = "Board"
	board.Anchored = true
	board.Size = Vector3.new(22, 18, 1)
	board.CFrame = cf
	board.Color = Color3.fromRGB(25, 25, 45)
	board.Material = Enum.Material.SmoothPlastic
	board.Parent = model

	for _, x in { -9, 9 } do
		local post = Instance.new("Part")
		post.Name = "Post"
		post.Anchored = true
		post.Size = Vector3.new(1, 12, 1)
		post.CFrame = cf * CFrame.new(x, -12, 0.5)
		post.Color = Color3.fromRGB(60, 60, 80)
		post.Material = Enum.Material.Metal
		post.Parent = model
	end

	-- Glowing frame: four thin edges (a solid neon backing looked like a giant slab from behind)
	for _, edge in {
		{ Vector3.new(23, 0.6, 1.2), Vector3.new(0, 9.3, 0) },
		{ Vector3.new(23, 0.6, 1.2), Vector3.new(0, -9.3, 0) },
		{ Vector3.new(0.6, 19.2, 1.2), Vector3.new(-11.3, 0, 0) },
		{ Vector3.new(0.6, 19.2, 1.2), Vector3.new(11.3, 0, 0) },
	} do
		local trim = Instance.new("Part")
		trim.Name = "Trim"
		trim.Anchored = true
		trim.CanCollide = false
		trim.CanQuery = false
		trim.CastShadow = false
		trim.Size = edge[1]
		trim.CFrame = cf * CFrame.new(edge[2])
		trim.Color = def.Color
		trim.Material = Enum.Material.Neon
		trim.Parent = model
	end

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0
	gui.MaxDistance = 220
	gui.Parent = board

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.16)
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.TextColor3 = def.Color
	title.Text = def.Title
	title.Parent = gui

	local rows = {}
	for i = 1, TOP_N do
		local row = Instance.new("TextLabel")
		row.Name = "Row" .. i
		row.BackgroundTransparency = 1
		row.Position = UDim2.fromScale(0.05, 0.17 + (i - 1) * 0.082)
		row.Size = UDim2.fromScale(0.9, 0.075)
		row.Font = Enum.Font.GothamBold
		row.TextScaled = true
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextColor3 = i == 1 and Color3.fromRGB(255, 215, 90) or Color3.new(1, 1, 1)
		row.Text = i == 1 and "Loading..." or ""
		row.Parent = gui
		rows[i] = row
	end

	model.Parent = parent
	return rows
end

-- slots: optional CFrames (front face = -Z) from MapBuilder's Starport hub
function Leaderboards.Start(slots: { CFrame }?)
	local folder = Instance.new("Folder")
	folder.Name = "Leaderboards"
	folder.Parent = Workspace

	for i, def in BOARDS do
		def.Rows = buildBoard(def, folder, slots and slots[i])
		local ok, store = pcall(function()
			return DataStoreService:GetOrderedDataStore(def.Store)
		end)
		def.DataStore = ok and store or nil
	end

	task.spawn(function()
		task.wait(8) -- let players load in so the first refresh has real scores
		while true do
			for _, def in BOARDS do
				local store = def.DataStore
				if not store then
					def.Rows[1].Text = "Leaderboard offline"
					continue
				end
				-- Push current scores for everyone in this server
				for _, player in Players:GetPlayers() do
					local score = scoreFor(player, def.Key)
					if score and score > 0 then
						pcall(function()
							store:UpdateAsync(tostring(player.UserId), function(old)
								return math.max(old or 0, score) -- all-time best, never goes down
							end)
						end)
					end
				end
				-- Read the top N back
				local ok, pages = pcall(function()
					return store:GetSortedAsync(false, TOP_N)
				end)
				if ok and pages then
					local entries = pages:GetCurrentPage()
					for i = 1, TOP_N do
						local e = entries[i]
						if e then
							local suffix = def.Key == "Rate" and "/s" or ""
							def.Rows[i].Text = ("%d. %s  -  %s%s"):format(i, nameFor(tonumber(e.key) or 0), Config.FormatNumber(e.value), suffix)
						else
							def.Rows[i].Text = i == 1 and "Be the first!" or ""
						end
					end
				else
					warn("[Leaderboards] Could not read", def.Store, pages)
				end
			end
			task.wait(UPDATE_INTERVAL)
		end
	end)
end

return Leaderboards
