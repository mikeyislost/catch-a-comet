-- AdminApi (ModuleScript in ServerScriptService)
-- Shared, server-only table: GameServer fills in the hooks, the Admin script uses them.
-- It lives in ServerScriptService, so clients can never see or require it.

return {
	IncomeMult = setmetatable({}, { __mode = "k" }), -- [profile.Data] = test income multiplier
	Pacing = {}, -- [Player] = { { T, Action, Cost } } while a pacing measurement runs
	DropsPaused = false,
}
