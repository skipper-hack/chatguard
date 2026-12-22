local remote = game.ReplicatedStorage.Say
local box = script.Parent.TextBox
box.FocusLost:Connect(function()
	remote:FireServer(box.Text) -- expect: textbox-remote REVIEW
	local text = box.Text
	local trimmed = string.sub(text, 1, 100)
	remote:FireServer({ body = trimmed:lower() }) -- expect: textbox-remote REVIEW
	remote:InvokeServer("say", text) -- expect: textbox-remote REVIEW
end)
local made = Instance.new("TextBox")
remote:FireServer(made.Text) -- expect: textbox-remote REVIEW
remote:FireServer(frame.Thing.Text) -- expect: textbox-remote REVIEW
game.ReplicatedStorage.RenamePet:FireServer(box.Text) -- expect: player-text REVIEW
remote:FireServer(frame.SignInput.Text) -- expect: player-text REVIEW
remotes.Edit:FireServer(frame.SignInput.Text) -- expect: player-text REVIEW
remotes.Chat:FireServer("title", box.Text) -- expect: textbox-remote REVIEW
remotes.ChatCode:FireServer(box.Text) -- expect: textbox-remote REVIEW
