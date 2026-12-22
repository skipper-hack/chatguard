local Chat = game:GetService("Chat") -- expect: legacy-chat-service LEGACY
local again = game:GetService'Chat' -- expect: legacy-chat-service LEGACY
local viaIndex = game.Chat -- expect: legacy-chat-service LEGACY
local events = game.ReplicatedStorage:WaitForChild("DefaultChatSystemChatEvents") -- expect: legacy-chat-service LEGACY
game:GetService("StarterGui"):SetCore("ChatMakeSystemMessage", { Text = "hi" }) -- expect: legacy-system-message LEGACY
pcall(StarterGui.SetCore, StarterGui, "ChatMakeSystemMessage", {}) -- expect: legacy-system-message LEGACY
if TextChatService.ChatVersion == Enum.ChatVersion.LegacyChatService then -- expect: legacy-chat-version LEGACY
	print("old")
end
