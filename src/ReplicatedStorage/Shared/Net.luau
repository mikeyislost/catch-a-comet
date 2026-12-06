-- Net (ModuleScript in ReplicatedStorage.Shared)
-- Remotes by name (the server makes them, clients wait for them) and the server's
-- action table for the Request remote, with a per-player rate limit.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local IS_SERVER = RunService:IsServer()
local DEFAULT_RATE = 10 -- requests per second per action, with a burst of the same size

local Net = {}

local folder: Folder? = nil
local function remotes(): Folder
	if not folder then
		if IS_SERVER then
			folder = ReplicatedStorage:FindFirstChild("Remotes") :: Folder?
			if not folder then
				local f = Instance.new("Folder")
				f.Name = "Remotes"
				f.Parent = ReplicatedStorage
				folder = f
			end
		else
			folder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
		end
	end
	return folder :: Folder
end

-- The RemoteEvent called `name` (made on the server the first time it's asked for)
function Net.Remote(name: string): RemoteEvent
	local f = remotes()
	if not IS_SERVER then
		return f:WaitForChild(name) :: RemoteEvent
	end
	local r = f:FindFirstChild(name) :: RemoteEvent?
	if not r then
		local made = Instance.new("RemoteEvent")
		made.Name = name
		made.Parent = f
		r = made
	end
	return r :: RemoteEvent
end

-------------------------------------------------------------------------------
-- Server: rate limit and the action table
-------------------------------------------------------------------------------

local buckets = {} -- [Player] = { [key] = { Tokens, At } }
local rates = {} -- [action] = requests per second

-- true if `player` may do `key` now (token bucket: `rate` per second, burst of `rate`)
function Net.Allow(player: Player, key: string, rate: number?): boolean
	local r = rate or rates[key] or DEFAULT_RATE
	local mine = buckets[player]
	if not mine then
		mine = {}
		buckets[player] = mine
	end
	local t = os.clock()
	local b = mine[key]
	if not b then
		b = { Tokens = r, At = t }
		mine[key] = b
	end
	b.Tokens = math.min(r, b.Tokens + (t - b.At) * r)
	b.At = t
	if b.Tokens < 1 then
		return false
	end
	b.Tokens -= 1
	return true
end

local handlers = {} -- [action] = fn(player, arg, arg2)

-- Handle a Request action. `rate` is how many per second one player may send (default 10).
function Net.On(action: string, fn: (Player, unknown, unknown) -> (), rate: number?)
	assert(handlers[action] == nil, "Net.On: " .. action .. " is already handled")
	handlers[action] = fn
	rates[action] = rate
end

-- Run the handler for `action`; false if nobody handles it
function Net.Dispatch(player: Player, action: string, arg: unknown, arg2: unknown): boolean
	local fn = handlers[action]
	if not fn then
		return false
	end
	fn(player, arg, arg2)
	return true
end

if IS_SERVER then
	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
	end)
end

return Net
