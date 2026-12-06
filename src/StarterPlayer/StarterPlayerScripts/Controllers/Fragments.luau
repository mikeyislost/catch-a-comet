-- Fragments (ModuleScript in StarterPlayerScripts.Controllers)
-- Pickup feedback for Systems/Fragments: a sound and a "+N" that floats up.

local Fragments = {}

function Fragments.Init(ctx)
	ctx.OnFx("Fragment", function(position: Vector3, amount: number)
		ctx.Play("Pickup")
		local anchor = Instance.new("Part")
		anchor.Anchored, anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = true, false, false, false
		anchor.Transparency = 1
		anchor.Size = Vector3.one
		anchor.Position = position
		local gui = Instance.new("BillboardGui")
		gui.Size = UDim2.fromOffset(120, 30)
		gui.AlwaysOnTop = true
		gui.Parent = anchor
		ctx.Label(gui, "+" .. ctx.Config.FormatNumber(amount), UDim2.fromScale(1, 1), UDim2.new(), Color3.fromRGB(170, 220, 255))
		anchor.Parent = workspace
		game:GetService("TweenService"):Create(anchor, TweenInfo.new(1), { Position = position + Vector3.new(0, 4, 0) }):Play()
		game:GetService("Debris"):AddItem(anchor, 1)
	end)
end

return Fragments
