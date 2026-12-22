-- player.Chatted:Connect(print)
--[==[ player.Chatted:Connect(print) ]] ]==]
local doc = "player.Chatted:Connect(print)"
local long = [[
	player.Chatted:Connect(print)
]]
local tick = `player.Chatted {doc} player.Chatted`
local escaped = 'it\'s player.Chatted'
local Signal = {}
local self = {}
self.Chatted = Signal.new()
self.Chatted:Fire("hi")
local Chatted = { Chatted = true }
return { doc, long, tick, escaped, Chatted }
