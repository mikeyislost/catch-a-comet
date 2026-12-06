-- Self-test for ReplicatedStorage.Shared (Signal, Net). Paste into Studio's execute_luau (Edit mode).
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local function fresh(m) local c = m:Clone() return require(c) end -- a clone so the live module's state is untouched
local Signal, Net = fresh(Shared.Signal), fresh(Shared.Net)
local out = {}
local function check(c, msg) table.insert(out, (c and "PASS " or "FAIL ") .. msg) end
local s, got = Signal.new(), {}
local c1 = s:Connect(function(a) table.insert(got, "1" .. a) end)
s:Connect(function() error("expected test error") end)
s:Connect(function(a) table.insert(got, "3" .. a) end)
s:Fire("x") check(#got == 2, "Signal: every listener runs even if one errors")
c1:Disconnect() got = {} s:Fire("y") check(#got == 1 and got[1] == "3y", "Signal: Disconnect")
local bus = Signal.Bus() check(bus.Deposit == bus.Deposit, "Bus: one signal per name")
local p, ok = {}, 0
for _ = 1, 15 do if Net.Allow(p, "Spam", 10) then ok += 1 end end
check(ok == 10, "Allow: burst of 10, got " .. ok)
local t = os.clock() while os.clock() - t < 0.25 do end
local more = 0 for _ = 1, 5 do if Net.Allow(p, "Spam", 10) then more += 1 end end
check(more >= 2 and more <= 3, "Allow: refills ~10/s, got " .. more .. " after 0.25 s")
local seen Net.On("Hello", function(_, a, b) seen = a .. b end, 4)
check(Net.Dispatch(p, "Hello", "a", "b") and seen == "ab", "Dispatch runs the handler")
check(Net.Dispatch(p, "Nope") == false, "Dispatch of an unknown action is false")
check(not pcall(Net.On, "Hello", function() end), "Net.On twice errors")
local n = 0 for _ = 1, 10 do if Net.Allow(p, "Hello") then n += 1 end end
check(n == 4, "rate from Net.On: " .. n)
return table.concat(out, "\n")
