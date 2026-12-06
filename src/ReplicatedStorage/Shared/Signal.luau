-- Signal (ModuleScript in ReplicatedStorage.Shared)
-- A tiny event: systems talk through ctx.Events instead of calling each other.
-- Each listener runs in its own thread, so one erroring listener can't stop the rest.

local Signal = {}
Signal.__index = Signal

export type Connection = { Connected: boolean, Disconnect: (Connection) -> () }

function Signal.new()
	return setmetatable({ _listeners = {} }, Signal)
end

function Signal:Connect(fn: (...any) -> ()): Connection
	local listeners = self._listeners
	local conn = { Connected = true, Fn = fn }
	function conn.Disconnect(c)
		c.Connected = false
		local i = table.find(listeners, c)
		if i then
			table.remove(listeners, i)
		end
	end
	table.insert(listeners, conn)
	return conn :: any
end

function Signal:Fire(...: any)
	for _, conn in table.clone(self._listeners) do
		if conn.Connected then
			task.spawn(conn.Fn, ...)
		end
	end
end

-- A table of named signals that makes each one the first time it's used: Events.Deposit:Fire(...)
function Signal.Bus()
	return setmetatable({}, {
		__index = function(bus, name)
			local s = Signal.new()
			rawset(bus, name, s)
			return s
		end,
	})
end

return Signal
