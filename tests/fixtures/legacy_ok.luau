-- game:GetService("Chat"), LegacyChatService, ChatMakeSystemMessage
local TextChatService = game:GetService("TextChatService")
print("ChatMakeSystemMessage", "LegacyChatService", "game.Chat")
local isNew = TextChatService.ChatVersion == Enum.ChatVersion.TextChatService
local Chat = require(script.Chat)
Chat:Open()
gui.Chat.Visible = true
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
StarterGui:SetCore("SendNotification", { Title = "Hi", Text = "there" })
TextChatService.TextChannels.RBXGeneral:DisplaySystemMessage("Round over")
return isNew
