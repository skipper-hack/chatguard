local TextChatService = game:GetService("TextChatService")
local general = TextChatService.TextChannels.RBXGeneral
local typed: TextChannel = getIt()
TextChatService.TextChannels.RBXGeneral:SendAsync("hi") -- expect: send-async BREAKS
TextChatService:WaitForChild("TextChannels"):WaitForChild("RBXGeneral"):SendAsync("hi") -- expect: send-async BREAKS
TextChatService.ChatInputBarConfiguration.TargetTextChannel:SendAsync("hi") -- expect: send-async BREAKS
typed:SendAsync("hi") -- expect: send-async BREAKS
pcall(typed.SendAsync, typed, "hi") -- expect: send-async BREAKS
socket:SendAsync("hi") -- expect: send-async REVIEW
local sent = typed:SendAsync("x") -- expect: send-async BREAKS
print(sent.Text) -- expect: message-content BREAKS
print(general)
