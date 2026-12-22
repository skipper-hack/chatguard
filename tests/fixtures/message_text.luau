local TextChatService = game:GetService("TextChatService")
local function show(m)
	print(m.Text, m.Status) -- expect: message-content BREAKS
end
TextChatService.MessageReceived:Connect(show)
TextChatService.SendingMessage:Connect(function(m)
	local copy = m
	print(`{copy.Translation}!`) -- expect: message-content BREAKS
	if m.TextSource then print("x") elseif m.Text == "/kill" then print("y") end -- expect: message-content BREAKS
end)
local Handlers = {}
function Handlers.onMessage(m)
	return if m.Text == "a" then 1 elseif m.TextSource then 2 else 3 -- expect: message-content BREAKS
end
TextChatService.MessageReceived:Connect(Handlers.onMessage)
TextChatService.MessageReceived:Connect(Imported.onMessage) -- expect: message-content REVIEW
local function log(message)
	print(message.Text) -- expect: message-content REVIEW
end
local function cast(value)
	return (value :: TextChatMessage).Text -- expect: message-content BREAKS
end
local x: { TextChatMessage } | nil = nil
item.PrefixText = "hello" -- expect: message-content REVIEW
return { log, cast, x }
