local TextChatService = game:GetService("TextChatService")
TextChatService.OnIncomingMessage = function(m: TextChatMessage) -- expect: on-incoming-message BREAKS
	local props = Instance.new("TextChatMessageProperties")
	props.PrefixText = "[VIP]" -- expect: message-content REVIEW
	if m.TextSource then
		props.PrefixText = m.PrefixText -- expect: message-content BREAKS
	end
	return props
end
function TextChatService.OnIncomingMessage(m) -- expect: on-incoming-message BREAKS
	print(m.Text) -- expect: message-content BREAKS
end
thing.OnIncomingMessage = nil -- expect: on-incoming-message REVIEW
TextChatService.MessageReceived:connect(function(m)
	print(m.Text) -- expect: message-content BREAKS
end)
