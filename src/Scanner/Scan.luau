-- Finds code likely to be affected by Roblox's 2027 chat changes.
-- Pure Luau: takes source text, returns findings. It never runs the source.
--
-- shortcut: works on tokens with a rough scope and type model instead of a full Luau parser,
-- and looks at one script at a time. Move to an AST if type tracking needs to get deeper.

local Rules = require("./Rules")
local Tokenizer = require("./Tokenizer")

export type Finding = {
	rule: string,
	severity: Rules.Severity,
	line: number,
	column: number,
	snippet: string,
	note: string?,
}

type Decl = {
	name: string,
	first: number, -- token range where the name is visible
	last: number,
	type: string?,
	param: boolean?,
	text: { name: string }?, -- set when the value is GUI text, with the GUI object's name
	number: number?,
	init: { number }?, -- token range of the value
	func: any?,
}

local function set(words: string): { [string]: boolean }
	local result = {}
	for word in string.gmatch(words, "%S+") do
		result[word] = true
	end
	return result
end

local OPEN = { ["("] = ")", ["["] = "]", ["{"] = "}", ["{|"] = "|}" }
local CLOSE = set(") ] } |}")
local COMPARE = set("== ~= < > <= >=")
local BINARY = set("+ - * / // % ^ .. == ~= < > <= >= and or")
local EXPRESSION_BEFORE_IF = set("return and or not in if elseif while until")

-- Callbacks and events whose first argument is a TextChatMessage.
local MESSAGE_HOOKS = set("OnIncomingMessage MessageReceived SendingMessage ShouldDeliverCallback OnBubbleAdded")
local CONNECT = set("Connect Once connect")
local MESSAGE_FIELDS = set("Text Translation PrefixText")
local MESSAGE_NAMES = set("message msg chatmessage textchatmessage chatmsg")
local CLASS_FROM_STRING =
	set("GetService FindService FindFirstChildOfClass FindFirstChildWhichIsA FindFirstAncestorOfClass FindFirstAncestorWhichIsA")
local LABELS = set("TextLabel TextButton")
local LEGACY_CHAT_NAMES = set("DefaultChatSystemChatEvents ChatServiceRunner")

-- Words that suggest standing text (rule 4) and words that suggest a conversation (rule 3).
local STANDING_TEXT = set("sign signs pet pets name nickname rename plate board note notes bio title caption")
local CONVERSATION = set("chat message msg dm whisper reply say radio")
local TEXT_WORDS = set("text string caption description desc status chat message msg reply comment")
for word in STANDING_TEXT do
	TEXT_WORDS[word] = true
end
-- "petName" is written by a player; "gunName" is almost always an item id.
local NAMED_BY_PLAYER = set("pet nick display custom new sign plate guild clan team")
-- Input that only the player who typed it sees.
local PRIVATE_INPUT = set("code codes promo promocode redeem voucher search query")

local CLOCKS = set("clock time tick now wait delay GetServerTimeNow")
-- Names that contain "filter" but have nothing to do with text.
local NOT_TEXT_FILTER = { "filtertype", "filterdesc", "filterinst", "raycast", "addtofilter", "collision" }

-- "petNameBox" -> pet, name, box
local function words(name: string): { string }
	local result = {}
	local spaced = string.gsub(string.gsub(name, "(%l)(%u)", "%1 %2"), "(%u)(%u%l)", "%1 %2")
	for word in string.gmatch(spaced, "%a+") do
		table.insert(result, string.lower(word))
	end
	return result
end

local function hasWord(name: string, wanted: { [string]: boolean }): boolean
	for _, word in words(name) do
		if wanted[word] then
			return true
		end
	end
	return false
end

local function soundsLikeText(name: string): boolean
	local parts = words(name)
	if #parts > 1 and parts[#parts] == "name" then
		return hasWord(name, NAMED_BY_PLAYER)
	end
	return hasWord(name, TEXT_WORDS)
end

local function isItemId(name: string): boolean
	return hasWord(name, { name = true, id = true, key = true }) and not soundsLikeText(name)
end

local function scan(source: string): { Finding }
	local tokens = Tokenizer.tokenize(source)
	local count = #tokens
	local NONE = { kind = "none", text = "", line = 0, column = 0 }

	local function at(i: number): any
		return tokens[i] or NONE
	end
	-- True when token `i` is this symbol or keyword (not a string or name spelled the same).
	local function is(i: number, text: string): boolean
		local token = at(i)
		return token.text == text and (token.kind == "sym" or token.kind == "keyword")
	end
	local function isIdent(i: number, text: string?): boolean
		local token = at(i)
		return token.kind == "ident" and (text == nil or token.text == text)
	end

	-- Pass 1: match brackets and blocks, and record the scope around every token ------------

	local match: { [number]: number } = {}
	local blockEnd: { [number]: number } = {} -- "function" token -> its "end"
	local inIfExpression: { [number]: boolean } = {} -- if/then/elseif/else tokens of `if a then b else c`
	local inTable: { [number]: boolean } = {} -- token sits directly inside { }
	local loopBody: { [number]: number } = {} -- "for" token -> its "do"
	local scopeAt: { any } = {}
	local bodyScope: { [number]: any } = {} -- block-opening token -> scope it opens

	do
		local root = { first = 1, last = count }
		local stack: { any } = { { kind = "root", scope = root } }

		local function openScope(frame: any, i: number)
			frame.scope = { first = i, last = count }
			bodyScope[i] = frame.scope
		end

		for i = 1, count do
			local token = tokens[i]
			local top = stack[#stack]
			scopeAt[i] = top.scope
			inTable[i] = top.kind == "{"
			if token.kind ~= "sym" and token.kind ~= "keyword" then
				continue
			end
			local text = token.text
			if OPEN[text] then
				table.insert(stack, { kind = text, at = i, scope = top.scope })
			elseif CLOSE[text] then
				-- Ignore stray closers so a script with a syntax error still gets scanned.
				if OPEN[top.kind] == text then
					match[i], match[top.at] = top.at, i
					table.remove(stack)
				end
			elseif text == "function" or text == "repeat" or text == "do" then
				if text == "do" and top.loop then
					loopBody[top.loop] = i
					top.loop = nil
				end
				local frame = { kind = text, at = i }
				table.insert(stack, frame)
				openScope(frame, i)
			elseif text == "for" then
				top.loop = i
			elseif text == "if" then
				local before = at(i - 1)
				local expression = if before.kind == "sym"
					then not (CLOSE[before.text] or before.text == ";" or before.text == "...")
					elseif before.kind == "keyword" then EXPRESSION_BEFORE_IF[before.text] or inIfExpression[i - 1]
					else false
				inIfExpression[i] = expression == true
				table.insert(stack, { kind = if expression then "ifexpr" else "if", at = i, scope = top.scope })
			elseif text == "then" or text == "else" or text == "elseif" then
				if top.kind == "ifexpr" then
					inIfExpression[i] = true
					if text == "else" then
						table.remove(stack)
					end
				elseif top.kind == "if" then
					if top.opened then
						top.scope.last = i
					end
					if text ~= "elseif" then
						top.opened = true
						openScope(top, i)
					end
				end
			elseif text == "end" or text == "until" then
				while #stack > 1 and (stack[#stack].kind == "ifexpr" or OPEN[stack[#stack].kind]) do
					table.remove(stack)
				end
				local frame = stack[#stack]
				if #stack > 1 then
					table.remove(stack)
					if frame.kind ~= "if" or frame.opened then
						frame.scope.last = i
					end
					if frame.kind == "function" then
						blockEnd[frame.at] = i
					end
				end
			end
		end
	end

	-- Expression helpers ------------------------------------------------------------------

	-- Reads a type at `i`. Returns the index after it and its name when it is a single named type.
	local function readType(i: number): (number, string?)
		local name
		local parts = 0
		while true do
			if is(i, "|") or is(i, "&") then
				i += 1
			end
			local token = at(i)
			parts += 1
			if match[i] and OPEN[token.text] then
				i = match[i] + 1
			elseif token.kind == "ident" then
				while is(i + 1, ".") do
					i += 2
				end
				name = at(i).text
				i += 1
				if is(i, "(") and match[i] then -- typeof(...)
					name = nil
					i = match[i] + 1
				elseif is(i, "<") then
					local angle = 0
					repeat
						if match[i] and OPEN[at(i).text] then
							i = match[i]
						elseif is(i, "<") then
							angle += 1
						elseif is(i, ">") then
							angle -= 1
						end
						i += 1
					until angle <= 0 or i > count
				end
			elseif token.text == "nil" then
				parts -= 1
				i += 1
			elseif token.kind ~= "none" then
				i += 1
			end
			while is(i, "?") do
				i += 1
			end
			if is(i, "->") then
				i += 1
				parts += 1
			elseif not (is(i, "|") or is(i, "&")) then
				return i, if parts == 1 and name ~= "any" and name ~= "unknown" then name else nil
			end
		end
	end

	-- Index of the last token of the expression starting at `i`.
	local function expressionEnd(i: number): number
		local start = i
		local complete = false -- an operand has just ended
		while i <= count do
			local token = tokens[i]
			local text = token.text
			if token.kind == "string" then
				complete = true
			elseif token.kind == "ident" or token.kind == "number" then
				if complete then
					break
				end
				complete = true
			elseif OPEN[text] then
				if not match[i] then
					break
				end
				i = match[i]
				complete = true
			elseif text == "." or text == ":" then
				i += 1
			elseif text == "::" then
				i = readType(i + 1) - 1
			elseif text == "function" then
				if complete or not blockEnd[i] then
					break
				end
				i = blockEnd[i]
				complete = true
			elseif text == "nil" or text == "true" or text == "false" or text == "..." then
				if complete then
					break
				end
				complete = true
			elseif BINARY[text] or (not complete and (text == "not" or text == "#")) then
				complete = false
			elseif inIfExpression[i] and not (text == "if" and complete) then
				complete = false
			else
				break
			end
			i += 1
		end
		return math.max(start, i - 1)
	end

	-- Index of the first token of the `a.b:c(d)[e]` chain that ends at `i`.
	local function chainStart(i: number): number
		while i >= 1 do
			if CLOSE[at(i).text] and match[i] then
				i = match[i]
				-- A bracket after a name, call or index continues the chain.
				local before = at(i - 1)
				local continues = before.kind == "ident" or (CLOSE[before.text] and match[i - 1] ~= nil)
				if not continues then
					return i
				end
				i -= 1
			elseif at(i).kind == "string" and at(i - 1).kind == "ident" then
				i -= 1 -- game:GetService "Chat"
			elseif at(i).kind == "ident" then
				if is(i - 1, ".") or is(i - 1, ":") then
					i -= 2
				else
					return i
				end
			else
				return i + 1
			end
		end
		return 1
	end

	-- "a.b.c" for a plain dotted chain, else nil.
	local function pathOf(first: number, last: number): string?
		local parts = {}
		for i = first, last do
			local token = at(i)
			if token.kind ~= "ident" and not is(i, ".") and not is(i, ":") then
				return nil
			end
			table.insert(parts, if token.kind == "ident" then token.text else ".")
		end
		return if #parts > 0 then table.concat(parts) else nil
	end

	-- The string passed to the function whose name is token `i`: f("x"), f "x".
	local function stringArgument(i: number): string?
		if is(i + 1, "(") then
			i += 1
		end
		return if at(i + 1).kind == "string" then at(i + 1).text else nil
	end

	-- Closest thing to a name for the object: `gui.Box`, `gui:WaitForChild("Box")` and `gui["Box"]` give "Box".
	local function lastName(first: number, last: number): string
		if CLOSE[at(last).text] and match[last] then
			local open = match[last]
			if open + 2 == last and at(open + 1).kind == "string" then
				return at(open + 1).text
			elseif open > first then
				local argument = at(open + 1)
				return if argument.kind == "string" then argument.text else lastName(first, open - 1)
			end
			return lastName(open + 1, last - 1)
		end
		return if at(last).kind == "ident" then at(last).text else ""
	end

	-- Splits the arguments of the call whose "(" is at `open` into token ranges.
	local function arguments(open: number): { { number } }
		local result = {}
		local close = match[open]
		local i = open + 1
		while close and i < close do
			local last = expressionEnd(i)
			table.insert(result, { i, math.min(last, close - 1) })
			i = last + 1
			while i < close and not is(i, ",") do
				i += 1
			end
			i += 1
		end
		return result
	end

	-- Pass 2: declarations, in source order --------------------------------------------------

	local decls: { [string]: { Decl } } = {}
	local allDecls: { Decl } = {}
	local fieldTypes: { [string]: string } = {}
	local fieldFunctions: { [string]: any } = {}
	local functionAt: { [number]: any } = {}
	local assigned: { [string]: boolean } = {} -- dotted paths this script writes to

	local function declare(decl: Decl)
		local list = decls[decl.name]
		if not list then
			list = {}
			decls[decl.name] = list
		end
		table.insert(list, decl)
		table.insert(allDecls, decl)
	end

	local function resolve(name: string, i: number): Decl?
		local list = decls[name]
		if list then
			for index = #list, 1, -1 do
				local decl = list[index]
				if decl.first <= i and i <= decl.last then
					return decl
				end
			end
		end
		return nil
	end

	-- True when token `i` is a variable, not a field, method or table key.
	local function isVariable(i: number): boolean
		return at(i).kind == "ident"
			and not (is(i - 1, ".") or is(i - 1, ":"))
			and not (inTable[i] and is(i + 1, "="))
	end

	local typeOf

	local function typeOfVariable(i: number): string?
		local name = tokens[i].text
		local decl = resolve(name, i)
		if decl and decl.type then
			return decl.type
		end
		return if name == "TextChatService" or name == "Players" then name else nil
	end

	function typeOf(first: number, last: number): string?
		if last < first then
			return nil
		end
		do
			local i = first
			while i <= last do
				if match[i] and OPEN[at(i).text] then
					i = match[i]
				elseif is(i, "::") then
					local _, name = readType(i + 1)
					return name
				elseif is(i, "function") or BINARY[at(i).text] and at(i).kind ~= "string" or is(i, "not") or is(i, "#") then
					return nil
				end
				i += 1
			end
		end
		if first == last then
			return if isIdent(first) then typeOfVariable(first) else nil
		end

		local callee
		if at(last).kind == "string" then
			callee = last - 1
		elseif is(last, ")") and match[last] then
			local open = match[last]
			if open == first then
				return typeOf(first + 1, last - 1)
			end
			callee = open - 1
		end
		if callee then
			local name = at(callee).text
			if CLASS_FROM_STRING[name] or (name == "new" and isIdent(callee - 2, "Instance")) then
				return stringArgument(callee)
			elseif name == "Clone" then
				return typeOf(first, callee - 2)
			elseif name == "SendAsync" then
				return "TextChatMessage"
			elseif name == "GetPlayerByUserId" or name == "GetPlayerFromCharacter" then
				return "Player"
			end
			return nil
		end

		if at(last).kind == "ident" and is(last - 1, ".") then
			local name = at(last).text
			local path = pathOf(first, last)
			if path and fieldTypes[path] then
				return fieldTypes[path]
			elseif name == "LocalPlayer" then
				return "Player"
			elseif name == "TextChatService" or name == "TextChannel" then
				return name
			elseif name == "TargetTextChannel" then
				return "TextChannel"
			elseif path == "game.Chat" then
				return "Chat"
			end
		end
		return nil
	end

	local function isChannel(first: number, last: number): boolean
		local kind = typeOf(first, last)
		if kind then
			return kind == "TextChannel"
		end
		local name = string.lower(lastName(first, last))
		return string.find(name, "channel", 1, true) ~= nil or string.find(name, "^rbx") ~= nil
	end

	local function isChatObject(first: number, last: number): boolean
		return typeOf(first, last) == "TextChatService" or isChannel(first, last)
	end

	local function isPlayer(first: number, last: number): boolean
		local kind = typeOf(first, last)
		if kind then
			return kind == "Player"
		end
		return hasWord(lastName(first, last), { player = true, plr = true })
	end

	-- If token `i` is a Text property read from something that could be a TextBox, returns the object's name.
	local function guiTextAt(i: number): string?
		if not (isIdent(i, "Text") and is(i - 1, ".")) or is(i + 1, "=") then
			return nil
		end
		local first = chainStart(i - 2)
		local kind = typeOf(first, i - 2)
		local name = lastName(first, i - 2)
		if is(first - 1, "#") or kind == "TextChatMessage" or (kind and LABELS[kind]) then
			return nil
		elseif not kind and hasWord(name, { label = true, button = true }) then
			return nil
		end
		return name
	end

	-- If the expression carries text typed into a GUI, returns the GUI object's name.
	local function guiText(first: number, last: number): string?
		local i = first
		while i <= last do
			if at(i).kind ~= "string" and COMPARE[at(i).text] or is(i, "not") then
				return nil -- true or false, not text
			elseif OPEN[at(i).text] and match[i] and at(i).kind == "sym" then
				i = match[i]
			end
			i += 1
		end
		i = first
		while i <= last do
			if is(i, "function") and blockEnd[i] then
				i = blockEnd[i]
			elseif isIdent(i, "tonumber") and match[i + 1] then
				i = match[i + 1]
			elseif isVariable(i) and not is(i - 1, "#") then
				local decl = resolve(tokens[i].text, i)
				-- `box.Text` is handled below; `text:lower()` still carries the text.
				if decl and decl.text and not is(i + 1, ".") then
					return decl.text.name
				end
			else
				local name = guiTextAt(i)
				if name then
					return name
				end
			end
			i += 1
		end
		return nil
	end

	-- Handlers passed by name (`event:Connect(onMessage)`) get their parameter type from the hook.
	local namedMessageHandlers: { [string]: boolean } = {}

	-- Index of the first token of the handler hooked up at token `i`
	-- (`X.Event:Connect(` or `X.Callback =`), or nil.
	local function handlerStart(i: number): number?
		if not is(i - 1, ".") then
			return nil
		elseif is(i + 1, "=") then
			return i + 2
		elseif is(i + 1, ":") and CONNECT[at(i + 2).text] and is(i + 3, "(") then
			return i + 4
		end
		return nil
	end

	local function isMessageHook(i: number): boolean
		if not (at(i).kind == "ident" and MESSAGE_HOOKS[at(i).text]) then
			return false
		end
		-- MessageReceived is a common name for other events, so its owner must look like chat.
		return at(i).text == "OnIncomingMessage" or isChatObject(chainStart(i - 2), i - 2)
	end

	for i = 1, count do
		if at(i).kind == "ident" and MESSAGE_HOOKS[at(i).text] then
			local handler = handlerStart(i)
			if handler and at(handler).kind == "ident" and isMessageHook(i) then
				local path = pathOf(handler, expressionEnd(handler))
				if path then
					namedMessageHandlers[path] = true
				end
			end
		end
	end

	local function readFunction(i: number, path: string?, firstParameterType: string?): any
		local func = { first = i, last = blockEnd[i] or count, params = {} }
		functionAt[i] = func
		local open = i + 1
		while open <= count and not is(open, "(") do
			open += 1
		end
		if not match[open] then
			return func
		end
		local cursor = open + 1
		while cursor < match[open] do
			if is(cursor, "...") then
				func.variadic = true
				break -- always last; a type after it is not a parameter
			elseif at(cursor).kind ~= "ident" then
				cursor += 1
				continue
			end
			local decl: Decl = { name = at(cursor).text, first = cursor, last = func.last, param = true }
			cursor += 1
			if is(cursor, ":") then
				local after, name = readType(cursor + 1)
				decl.type = name
				cursor = math.max(after, cursor + 1)
			elseif #func.params == 0 then
				decl.type = firstParameterType
					or (if path and namedMessageHandlers[path] then "TextChatMessage" else nil)
			end
			table.insert(func.params, decl)
			declare(decl)
			while cursor < match[open] and not is(cursor, ",") do
				cursor += 1
			end
		end
		return func
	end

	local function describe(decl: Decl, first: number, last: number)
		decl.init = { first, last }
		decl.type = decl.type or typeOf(first, last)
		local name = guiText(first, last)
		decl.text = if name then { name = name } else nil
		decl.number = if first == last and at(first).kind == "number" then tonumber(at(first).text) else nil
	end

	-- What a function expression at `i` is hooked up to: Connect(function(message) or Callback = function(message)
	local function inlineParameterType(i: number): string?
		local hook = if is(i - 1, "=") then i - 2 elseif is(i - 1, "(") and is(i - 3, ":") then i - 4 else nil
		if hook and handlerStart(hook) == i then
			if isMessageHook(hook) then
				return "TextChatMessage"
			elseif at(hook).text == "PlayerAdded" then
				return "Player"
			end
		end
		return nil
	end

	local pending: { [number]: { () -> () } } = {} -- declarations that start at a later token
	local localEquals: { [number]: boolean } = {}
	for i = 1, count do
		if pending[i] then
			for _, run in pending[i] do
				run()
			end
		end

		if is(i, "function") then
			if functionAt[i] then
				continue
			end
			if at(i + 1).kind == "ident" and not is(i - 1, "local") then
				-- function a.b:c(...)
				local last = i + 1
				while is(last + 1, ".") or is(last + 1, ":") do
					last += 2
				end
				local path = pathOf(i + 1, last)
				local hook = MESSAGE_HOOKS[at(last).text] and last > i + 1 and isMessageHook(last)
				local func = readFunction(i, path, if hook then "TextChatMessage" else nil)
				if path then
					fieldFunctions[path] = func
					assigned[path] = true
				end
			elseif not is(i - 1, "local") then
				readFunction(i, nil, inlineParameterType(i))
			end
		elseif is(i, "local") and is(i + 1, "function") then
			local name = at(i + 2).text
			local decl: Decl = { name = name, first = i + 1, last = scopeAt[i].last }
			declare(decl)
			decl.func = readFunction(i + 1, name, nil)
		elseif is(i, "local") then
			local names: { Decl } = {}
			local cursor = i + 1
			while at(cursor).kind == "ident" do
				local decl: Decl = { name = at(cursor).text, first = 0, last = scopeAt[i].last }
				table.insert(names, decl)
				cursor += 1
				if is(cursor, ":") then
					cursor, decl.type = readType(cursor + 1)
				end
				if not is(cursor, ",") then
					break
				end
				cursor += 1
			end
			local last = cursor - 1
			local ranges = {}
			if is(cursor, "=") then
				localEquals[cursor] = true
				repeat
					local first = cursor + 1
					last = expressionEnd(first)
					table.insert(ranges, { first, last })
					cursor = last + 1
				until not is(cursor, ",")
			end
			-- Visible only after the whole statement, but function bodies inside it need types first.
			local from = last + 1
			pending[from] = pending[from] or {}
			table.insert(pending[from], function()
				for index, decl in names do
					decl.first = from
					local range = ranges[index] or ranges[#ranges]
					if range then
						describe(decl, range[1], range[2])
						decl.func = functionAt[range[1]]
					end
					declare(decl)
				end
			end)
			-- `local f = function(message)` can be a named handler.
			if #names == 1 and ranges[1] and is(ranges[1][1], "function") then
				readFunction(ranges[1][1], names[1].name, nil)
			end
		elseif is(i, "for") and loopBody[i] then
			local body = loopBody[i]
			local scope = bodyScope[body]
			local players = false
			local names = {}
			local cursor = i + 1
			while cursor < body and not is(cursor, "in") and not is(cursor, "=") do
				if at(cursor).kind == "ident" then
					table.insert(names, at(cursor).text)
				end
				if is(cursor + 1, ":") then
					cursor = readType(cursor + 2)
				else
					cursor += 1
				end
			end
			for index = cursor, body do
				players = players or isIdent(index, "GetPlayers")
			end
			for index, name in names do
				declare({
					name = name,
					first = body,
					last = scope.last,
					param = true,
					type = if players and index == 2 then "Player" else nil,
				})
			end
		elseif is(i, "=") and not inTable[i] and not localEquals[i] and at(i - 1).kind == "ident" then
			local first = chainStart(i - 1)
			-- `a, b = 1, 2` is skipped: working out which value goes where is rarely worth it.
			if is(first - 1, ",") or isIdent(first - 1, "type") then
				continue
			end
			local valueFirst = i + 1
			local valueLast = expressionEnd(valueFirst)
			local path = pathOf(first, i - 1)
			if path then
				assigned[path] = true
				if is(valueFirst, "function") then
					fieldFunctions[path] = readFunction(valueFirst, path, inlineParameterType(valueFirst))
				end
			end
			if first == i - 1 then
				local original = resolve(at(first).text, i)
				local decl: Decl = {
					name = at(first).text,
					first = valueLast + 1,
					last = if original then original.last else count,
				}
				describe(decl, valueFirst, valueLast)
				if original then
					decl.type = decl.type or original.type
				end
				declare(decl)
			elseif path then
				fieldTypes[path] = typeOf(valueFirst, valueLast) or fieldTypes[path]
			end
		end
	end

	-- Findings --------------------------------------------------------------------------------

	local findings: { Finding } = {}
	local seen: { [string]: Finding } = {}
	local lines = string.split(source, "\n")

	local function report(i: number, rule: string, severity: Rules.Severity?, note: string?)
		local token = tokens[i]
		local key = `{rule}:{token.line}`
		local level = severity or Rules.byId[rule].severity
		local earlier = seen[key]
		if earlier then
			-- One finding per rule and line: keep the certain one.
			if earlier.severity == "REVIEW" and level ~= "REVIEW" then
				earlier.severity, earlier.column, earlier.note = level, token.column, note
			end
			return
		end
		local snippet = string.match(lines[token.line], "^%s*(.-)%s*$") :: string
		if #snippet > 160 then
			-- Cut on a character boundary: Roblox rejects text that is not valid UTF-8.
			local cut = 160
			while cut > 0 and bit32.band(string.byte(snippet, cut + 1), 0xC0) == 0x80 do
				cut -= 1
			end
			snippet = string.sub(snippet, 1, cut) .. "..."
		end
		local finding: Finding = {
			rule = rule,
			severity = level,
			line = token.line,
			column = token.column,
			snippet = snippet,
			note = note,
		}
		seen[key] = finding
		table.insert(findings, finding)
	end

	local UNCERTAIN = "ChatGuard could not tell what type this object is."

	-- Rule 1
	local function checkBreaking(i: number)
		local name = tokens[i].text
		local first = chainStart(i - 2)
		local last = i - 2

		if name == "Chatted" and is(i - 1, ".") and not is(i + 1, "=") then
			local path = pathOf(first, i)
			if path and assigned[path] then
				return -- the script's own field
			end
			local sure = isPlayer(first, last)
			report(i, "player-chatted", if sure then nil else "REVIEW", if sure then nil else UNCERTAIN)
		elseif name == "OnIncomingMessage" then
			local sure = isChatObject(first, last)
			report(i, "on-incoming-message", if sure then nil else "REVIEW", if sure then nil else UNCERTAIN)
		elseif name == "SendAsync" then
			local sure = isChannel(first, last)
			report(i, "send-async", if sure then nil else "REVIEW", if sure then nil else UNCERTAIN)
		elseif MESSAGE_FIELDS[name] and is(i - 1, ".") then
			local kind = typeOf(first, last)
			if kind == "TextChatMessage" then
				report(i, "message-content")
			elseif name == "PrefixText" then
				report(
					i,
					"message-content",
					"REVIEW",
					if kind == "TextChatMessageProperties"
						then "Prefixes set through TextChatMessageProperties are also likely to stop showing."
						else UNCERTAIN
				)
			elseif not kind and first == last and isIdent(first) and not is(i + 1, "=") then
				-- A parameter called `message` could be a TextChatMessage passed from another function.
				-- `gui.Message.Text` and assignments are ordinary UI code, so they are left alone.
				local decl = resolve(at(first).text, first)
				if decl and decl.param and MESSAGE_NAMES[string.lower(decl.name)] then
					report(i, "message-content", "REVIEW", UNCERTAIN)
				end
			end
		elseif (name == "MessageReceived" or name == "SendingMessage") and isMessageHook(i) then
			-- Only when the handler is not in this script: otherwise its text reads are reported directly.
			local handler = handlerStart(i)
			local visible = false
			if handler then
				local path = pathOf(handler, expressionEnd(handler))
				local decl = if path then resolve(path, i) else nil
				visible = is(handler, "function")
					or (path ~= nil and fieldFunctions[path] ~= nil)
					or (decl ~= nil and decl.func ~= nil)
			end
			if not visible then
				report(i, "message-content", "REVIEW", "Check whether the code that receives this message reads its text.")
			end
		end
	end

	-- Rule 2
	local function checkLegacy(i: number)
		local token = tokens[i]
		if token.kind == "string" then
			if token.text == "ChatMakeSystemMessage" then
				-- Covers SetCore("...") and pcall(gui.SetCore, gui, "..."), but not print("...").
				for back = i - 1, math.max(1, i - 12), -1 do
					if at(back).kind == "ident" and string.find(string.lower(at(back).text), "setcore", 1, true) then
						report(i, "legacy-system-message")
						break
					elseif is(back, ";") or is(back, "local") or is(back, ")") then
						break
					end
				end
			end
			-- ReplicatedStorage:WaitForChild("DefaultChatSystemChatEvents")
			if LEGACY_CHAT_NAMES[token.text] then
				local callee = if is(i - 1, "(") then i - 2 else i - 1
				if isIdent(callee, "WaitForChild") or isIdent(callee, "FindFirstChild") then
					report(i, "legacy-chat-service")
				end
			end
		elseif token.kind == "ident" then
			if (token.text == "GetService" or token.text == "FindService") and stringArgument(i) == "Chat" then
				report(i, "legacy-chat-service")
			elseif token.text == "Chat" and is(i - 1, ".") and isIdent(i - 2, "game") and not is(i - 3, ".") then
				report(i, "legacy-chat-service")
			elseif LEGACY_CHAT_NAMES[token.text] and is(i - 1, ".") then
				report(i, "legacy-chat-service")
			elseif token.text == "LegacyChatService" and is(i - 1, ".") and isIdent(i - 2, "ChatVersion") then
				report(i, "legacy-chat-version")
			end
		end
	end

	-- Rule 3, and rule 4 when the names suggest a sign, pet name or similar
	local function checkClientSend(i: number)
		if not (isIdent(i, "FireServer") or isIdent(i, "InvokeServer")) or not is(i - 1, ":") or not is(i + 1, "(") then
			return
		end
		local name
		local context = { lastName(chainStart(i - 2), i - 2) }
		for _, range in arguments(i + 1) do
			local text = guiText(range[1], range[2])
			if text and not name then
				name = text
				table.insert(context, text)
			end
			if range[1] == range[2] and at(range[1]).kind == "string" then
				table.insert(context, at(range[1]).text) -- FireServer("RenamePet", box.Text)
			end
		end
		if not name then
			return
		end
		local described = table.concat(context, " ")
		local conversation = hasWord(described, CONVERSATION)
		if hasWord(described, PRIVATE_INPUT) and not conversation then
			return
		elseif hasWord(described, STANDING_TEXT) and not conversation then
			report(
				i,
				"player-text",
				nil,
				"Check the server script that receives this: the filter and the one-minute limit must be there."
			)
		else
			report(i, "textbox-remote")
		end
	end

	-- Rule 4 on the server: what a remote handler does with the text it receives.

	-- Token ranges of a function and every function in this script it uses.
	local function reachable(func: any): { any }
		local ranges = { func }
		local known = { [func] = true }
		local index = 1
		while index <= #ranges do
			for i = ranges[index].first, ranges[index].last do
				if at(i).kind == "ident" then
					local first = chainStart(i)
					local path = pathOf(first, i)
					local decl = if first == i then resolve(at(i).text, i) else nil
					local used = if decl then decl.func elseif path then fieldFunctions[path] else nil
					if used and not known[used] then
						known[used] = true
						table.insert(ranges, used)
					end
				end
			end
			index += 1
		end
		return ranges
	end

	local function showsTextFilter(name: string): boolean
		local lower = string.lower(name)
		if string.find(lower, "getnonchatstring", 1, true) or string.find(lower, "getchatfor", 1, true) then
			return true
		elseif not string.find(lower, "filter", 1, true) then
			return false
		end
		for _, other in NOT_TEXT_FILTER do
			if string.find(lower, other, 1, true) then
				return false
			end
		end
		return true
	end

	-- A number of seconds, written directly or through a constant.
	local function isMinuteOrMore(i: number): boolean
		local token = at(i)
		local value
		if token.kind == "number" then
			value = tonumber(token.text)
		elseif isVariable(i) then
			local decl = resolve(token.text, i)
			value = if decl then decl.number else nil
		end
		return value ~= nil and value >= 60
	end

	local function protections(func: any): (boolean, boolean)
		local filtered, clock, minute, limiter = false, false, false, false
		for _, range in reachable(func) do
			for i = range.first, range.last do
				local token = at(i)
				if token.kind == "ident" then
					filtered = filtered or showsTextFilter(token.text)
					clock = clock or CLOCKS[token.text] == true
				end
				if isMinuteOrMore(i) then
					local before, after = at(i - 1), at(i + 1)
					if COMPARE[before.text] or COMPARE[after.text] or before.text == "+" then
						minute = true
					elseif is(i - 1, "(") and (isIdent(i - 2, "wait") or isIdent(i - 2, "delay")) then
						minute = true
					end
				end
				if token.kind == "ident" and is(i + 1, "(") and match[i + 1] then
					local lower = string.lower(token.text)
					local owner = if is(i - 1, ".") or is(i - 1, ":") then string.lower(at(i - 2).text) else ""
					if
						string.find(lower .. " " .. owner, "ratelimit", 1, true)
						or string.find(lower .. " " .. owner, "cooldown", 1, true)
						or string.find(lower .. " " .. owner, "throttle", 1, true)
					then
						for inner = i + 2, match[i + 1] do
							limiter = limiter or isMinuteOrMore(inner)
						end
					end
				end
			end
		end
		return filtered, limiter or (clock and minute)
	end

	local function checkHandler(func: any)
		local tainted: { [any]: boolean } = {}
		for index, param in func.params do
			if index > 1 and (param.type == nil or param.type == "string") then
				tainted[param] = true
			end
		end

		-- Name of a player-written value used in the range, or nil.
		local function taintIn(first: number, last: number): string?
			local i = first
			while i <= last do
				if isIdent(i, "tonumber") and match[i + 1] then
					i = match[i + 1]
				elseif func.variadic and is(i, "...") then
					return "..."
				elseif isVariable(i) then
					local decl = resolve(tokens[i].text, i)
					if decl and tainted[decl] then
						return decl.name
					end
				end
				i += 1
			end
			return nil
		end

		for _, decl in allDecls do
			if decl.init and decl.first > func.first and decl.init[1] <= func.last then
				if taintIn(decl.init[1], decl.init[2]) then
					tainted[decl] = true
				end
			end
		end

		local filtered, limited
		local function sink(i: number)
			if filtered == nil then
				filtered, limited = protections(func)
			end
			if filtered and limited then
				return
			end
			local missing = if not filtered and not limited
				then "text filtering or a one-per-minute limit"
				elseif not filtered then "text filtering"
				else "a one-per-minute limit"
			report(i, "player-text", nil, `ChatGuard could not see {missing} for this text.`)
		end

		for i = func.first, func.last do
			local token = at(i)
			if token.kind ~= "ident" then
				continue
			end
			local member = is(i - 1, ".")
			if member and (is(i + 1, "=") or is(i + 1, "..=")) then
				local value = taintIn(i + 2, expressionEnd(i + 2))
				if not value then
					continue
				end
				if token.text == "Text" or token.text == "DisplayName" then
					sink(i)
				elseif token.text == "Name" or token.text == "Value" then
					local target = lastName(chainStart(i - 2), i - 2)
					if soundsLikeText(value) or (hasWord(target, TEXT_WORDS) and not isItemId(value)) then
						sink(i)
					end
				end
			elseif is(i - 1, ":") and is(i + 1, "(") then
				local args = arguments(i + 1)
				if token.text == "SetAttribute" and args[2] then
					local value = taintIn(args[2][1], args[2][2])
					local key = at(args[1][1])
					if value and (soundsLikeText(value) or (soundsLikeText(key.text) and not isItemId(value))) then
						sink(i)
					end
				elseif token.text == "FireAllClients" or token.text == "FireClient" then
					local from = 1
					if token.text == "FireClient" then
						from = 2
						local target = if args[1] and args[1][1] == args[1][2]
							then resolve(at(args[1][1]).text, args[1][1])
							else nil
						if target and target == func.params[1] then
							continue -- sent back to the player who wrote it
						end
					end
					for index = from, #args do
						local value = taintIn(args[index][1], args[index][2])
						if value and soundsLikeText(value) then
							sink(i)
							break
						end
					end
				end
			end
		end
	end

	for i = 1, count do
		checkLegacy(i)
		if tokens[i].kind ~= "ident" then
			continue
		end
		if is(i - 1, ".") or is(i - 1, ":") then
			checkBreaking(i)
			checkClientSend(i)
		end
		if isIdent(i, "OnServerEvent") or isIdent(i, "OnServerInvoke") then
			local handler = handlerStart(i)
			local func
			if handler then
				local path = pathOf(handler, expressionEnd(handler))
				local decl = if path then resolve(path, i) else nil
				func = functionAt[handler]
					or (if decl then decl.func else nil)
					or (if path then fieldFunctions[path] else nil)
			elseif is(i - 1, ".") then
				-- function remote.OnServerInvoke(player, text)
				local first = chainStart(i)
				func = if is(first - 1, "function") then functionAt[first - 1] else nil
			end
			if func then
				checkHandler(func)
			end
		end
	end

	table.sort(findings, function(a, b)
		if a.line ~= b.line then
			return a.line < b.line
		end
		return a.column < b.column
	end)
	return findings
end

return { scan = scan }
