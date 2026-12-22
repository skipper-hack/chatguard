local COOLDOWN = 60
local last = {}
local function canEdit(player)
	return not last[player] or tick() - last[player] >= COOLDOWN
end
local function clean(text, userId)
	return TextService:FilterStringAsync(text, userId):GetNonChatStringForBroadcastAsync()
end
-- Filter and limit are both visible, through helper functions.
remote.OnServerEvent:Connect(function(player, text)
	if not canEdit(player) then return end
	last[player] = tick()
	sign.Label.Text = clean(text, player.UserId)
end)
-- Not text.
remote.OnServerEvent:Connect(function(player, amount: number, position: Vector3, id)
	label.Text = `Total: {amount}`
	remote:FireAllClients(player, position, id)
	counter.Text = tostring(tonumber(id))
	folder.Value = id
end)
-- Text the developer wrote.
remote.OnServerEvent:Connect(function(player)
	status.Text = "Two minutes remaining!"
	remote:FireAllClients("Round over")
end)
-- Sent back to the player who wrote it.
remote.OnServerEvent:Connect(function(player, text)
	remote:FireClient(player, text)
end)
-- Item ids that happen to end in "Name".
remote.OnServerEvent:Connect(function(player, gunName, titleName)
	data.Gun.Name = gunName
	data.Title.Name = titleName
	player:SetAttribute("Recipient", gunName)
	remote:FireAllClients(player, gunName)
end)
remote.OnServerEvent:Connect(function(player, ...)
	log(player, ...)
	remote:FireAllClients(player, ...)
end)
