local Players = game:GetService("Players")
Players.PlayerAdded:Connect(function(someone)
	someone.Chatted:Connect(function(text) -- expect: player-chatted BREAKS
		print(text)
	end)
end)
Players.LocalPlayer.Chatted:Connect(print) -- expect: player-chatted BREAKS
for _, guest in Players:GetPlayers() do
	guest.Chatted:Once(print) -- expect: player-chatted BREAKS
end
local function watch(who: Player)
	who.Chatted:Wait() -- expect: player-chatted BREAKS
end
local target = bind
target.Chatted:Connect(print) -- expect: player-chatted REVIEW
return watch
