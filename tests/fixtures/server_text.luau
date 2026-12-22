local remote = game.ReplicatedStorage.EditSign
remote.OnServerEvent:Connect(function(player, text)
	workspace.Sign.Gui.Label.Text = text -- expect: player-text REVIEW both
end)
-- Filtering without a limit is still reported.
remote.OnServerEvent:Connect(function(player, text)
	local result
	pcall(function()
		result = TextService:FilterStringAsync(text, player.UserId)
	end)
	workspace.Sign.Gui.Label.Text = result:GetNonChatStringForBroadcastAsync() -- expect: player-text REVIEW limit
end)
-- A limit under a minute does not count, and neither do unrelated large numbers.
local last = {}
local function onRename(player, petName: string)
	if os.clock() - last[player] < 5 then return end
	last[player] = os.clock()
	local clean = filterText(petName, player.UserId)
	player.Pet.Name = clean -- expect: player-text REVIEW limit
	player.Pet:SetAttribute("PetName", clean) -- expect: player-text REVIEW limit
	player.Pet.Tag.TextColor3 = Color3.fromRGB(255, 255, 255)
end
remote.OnServerEvent:Connect(onRename)
-- A limit without filtering.
remote.OnServerInvoke = function(player, message)
	if os.time() - last[player] < 60 then return end
	remote:FireAllClients(player, message) -- expect: player-text REVIEW filtering
	params.FilterType = Enum.RaycastFilterType.Exclude
end
-- Arguments collected with "...".
remote.OnServerEvent:Connect(function(player, ...)
	local args = { ... }
	sign.Label.Text = args[1] -- expect: player-text REVIEW both
end)
remote.OnServerEvent:Connect(function(player, ...: any)
	local action, message = ...
	remote:FireAllClients(message) -- expect: player-text REVIEW both
end)
