-- Rule text shown to the user. Wording follows
-- https://create.roblox.com/docs/chat/platform-integrated-chat and /docs/chat/guidelines.

export type Severity = "BREAKS" | "LEGACY" | "REVIEW"

local DOCS = "https://create.roblox.com/docs/"
local PLATFORM_CHAT = DOCS .. "chat/platform-integrated-chat"

local Rules = {}

Rules.severities = {
	{ id = "BREAKS", title = "BREAKS BY MAY 2027" },
	{ id = "LEGACY", title = "LEGACY" },
	{ id = "REVIEW", title = "REVIEW" },
}

Rules.byId = {
	["player-chatted"] = {
		severity = "BREAKS",
		title = "Player.Chatted",
		explanation = "With platform-integrated chat (required for all games from May 2027) your code no longer receives message text from Player.Chatted. It gets an empty string and Studio logs a warning.",
		fix = "For chat commands, create a TextChatCommand for each one and handle its Triggered event.",
		link = DOCS .. "chat/examples/custom-text-chat-commands",
	},
	["on-incoming-message"] = {
		severity = "BREAKS",
		title = "OnIncomingMessage",
		explanation = "OnIncomingMessage is unsupported with platform-integrated chat, which is required for all games from May 2027. Code can no longer read or restyle messages here.",
		fix = "Use TextChatCommand for commands and TextChannelWindow for custom chat windows. Custom prefixes have no replacement yet; Roblox plans role badges for February 2027.",
		link = PLATFORM_CHAT,
	},
	["send-async"] = {
		severity = "BREAKS",
		title = "TextChannel:SendAsync",
		explanation = "TextChannel:SendAsync() is unsupported with platform-integrated chat, which is required for all games from May 2027.",
		fix = "For a custom chat window, use TextChannelWindow, which sends and receives for you. For preset phrases or chat wheels, use Quick Words.",
		link = PLATFORM_CHAT,
	},
	["message-content"] = {
		severity = "BREAKS",
		title = "TextChatMessage text",
		explanation = "TextChatMessage.Text, .Translation and .PrefixText return an empty string with platform-integrated chat, which is required for all games from May 2027. This includes text read in MessageReceived.",
		fix = "Show messages with TextChannelWindow and handle commands with TextChatCommand. Custom prefixes have no replacement yet; Roblox plans role badges for February 2027. Remove chat logging: no API will return the text.",
		link = PLATFORM_CHAT,
	},
	["legacy-chat-service"] = {
		severity = "LEGACY",
		title = "Legacy Chat service",
		explanation = "This uses the legacy Chat service or its Lua chat system. Player chat must go through TextChatService.",
		fix = "Move to TextChatService. For filtering text that is not chat, use TextService:FilterStringAsync(). The migration guide lists the replacement for each legacy API.",
		link = DOCS .. "chat/in-experience-text-chat#migrate-from-legacy-chat",
	},
	["legacy-system-message"] = {
		severity = "LEGACY",
		title = "ChatMakeSystemMessage",
		explanation = "SetCore(\"ChatMakeSystemMessage\") belongs to the legacy chat system.",
		fix = "Use TextChannel:DisplaySystemMessage() from a client script.",
		link = DOCS .. "chat/in-experience-text-chat#migrate-from-legacy-chat",
	},
	["legacy-chat-version"] = {
		severity = "LEGACY",
		title = "LegacyChatService",
		explanation = "This refers to ChatVersion.LegacyChatService, the setting that turns TextChatService off.",
		fix = "Set TextChatService.ChatVersion to TextChatService in the Properties window, then remove the legacy branch.",
		link = DOCS .. "chat/in-experience-text-chat#migrate-from-legacy-chat",
	},
	["textbox-remote"] = {
		severity = "REVIEW",
		title = "TextBox text sent to the server",
		explanation = "Text a player typed is sent through a remote. If other players can see it and answer in under 60 seconds, Roblox treats it as chat. Filtering alone does NOT make player-to-player chat acceptable: it must use TextChatService.",
		fix = "If players can talk to each other with this, replace it with TextChatService. If it is a sign, name or note, filter it and allow one submission per player per minute, both on the server. If no other player sees it (a code or a search), this finding probably does not apply.",
		link = DOCS .. "chat/guidelines",
	},
	["player-text"] = {
		severity = "REVIEW",
		title = "Other player-written text",
		explanation = "Text written by a player (such as a sign or a pet name) may be shown to others. Roblox requires both text filtering and at least one minute between submissions per player. Filtering alone is not enough.",
		fix = "On the server, filter with TextService:FilterStringAsync() and GetNonChatStringForBroadcastAsync(), and limit each player to one submission per minute. If players can hold a conversation with it, use TextChatService instead.",
		link = DOCS .. "chat/examples/rate-limit-public-text-inputs",
	},
}

return Rules
