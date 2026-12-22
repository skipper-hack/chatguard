local label = Instance.new("TextLabel")
label.Text = "Hello"
local box: TextBox = script.Parent.TextBox
label.Text = box.Text
box.Text = ""
script.Parent.Message.Text = "Welcome"
print(script.Parent.Message.Text)
local message = script.Parent.MessageLabel
print(message.Text)
local function notify(message)
	message.Text = "Saved"
end
local function setText(message: TextLabel)
	print(message.Text)
end
local Translation = CFrame.new()
part.CFrame.Translation = Translation
print(part.CFrame.Translation)
socket.MessageReceived:Connect(function(m)
	print(m.Text)
end)
do
	local m: TextChatMessage = nil
end
m.Text = "different m"
print(m.Text)
return { notify, setText }
