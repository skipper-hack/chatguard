-- Luau tokenizer. Comments are dropped; string contents only ever appear in "string" tokens.
-- Code inside an interpolated string (`{like.this}`) is real code, so it is tokenized
-- between "{|" and "|}" symbols.

export type Token = {
	kind: "ident" | "keyword" | "string" | "number" | "sym",
	text: string,
	line: number,
	column: number,
}

local KEYWORDS = {}
for word in
	string.gmatch(
		"and break do else elseif end false for function if in local nil not or repeat return then true until while",
		"%a+"
	)
do
	KEYWORDS[word] = true
end

-- Longest first.
local SYMBOLS = {
	{ "...", "..=", "//=" },
	{ "..", "::", "==", "~=", "<=", ">=", "->", "+=", "-=", "*=", "/=", "%=", "^=", "//" },
}
local SYMBOL_SET = { {}, {} }
for size, list in SYMBOLS do
	for _, symbol in list do
		SYMBOL_SET[size][symbol] = true
	end
end

-- Returns the index after a long bracket starting at `i`, and its contents, or nil.
local function longBracket(source: string, i: number): (number?, string?)
	local _, openEnd, equals = string.find(source, "^%[(=*)%[", i)
	if not openEnd then
		return nil
	end
	local closeStart, closeEnd = string.find(source, "]" .. equals .. "]", openEnd + 1, true)
	if not closeStart then
		return #source + 1, string.sub(source, openEnd + 1)
	end
	return closeEnd + 1, string.sub(source, openEnd + 1, closeStart - 1)
end

-- Returns the index of the first unescaped delimiter at or after `i`.
local function scanQuoted(source: string, i: number, stopSet: string): number
	while true do
		local at = string.find(source, stopSet, i)
		if not at then
			return #source + 1
		end
		if string.sub(source, at, at) ~= "\\" then
			return at
		end
		local _, skipEnd = string.find(source, "^\\z%s*", at)
		if not skipEnd then
			_, skipEnd = string.find(source, "^\\\r\n", at)
		end
		i = (skipEnd or at + 1) + 1
	end
end

local function tokenize(source: string): { Token }
	local tokens: { Token } = {}
	local line, lineStart = 1, 1
	local nextNewline = string.find(source, "\n", 1, true)

	local function push(kind: any, text: string, at: number)
		while nextNewline and nextNewline < at do
			line += 1
			lineStart = nextNewline + 1
			nextNewline = string.find(source, "\n", lineStart, true)
		end
		table.insert(tokens, { kind = kind, text = text, line = line, column = at - lineStart + 1 })
	end

	-- Brace depth at which each open interpolation resumes its string.
	local interpolations: { number } = {}
	local depth = 0
	local i, size = 1, #source

	-- `at` is the opening backtick or the "}" that ends an interpolated expression.
	local function interpolated(at: number): number
		local stop = scanQuoted(source, at + 1, "[\\`{]")
		push("string", string.sub(source, at + 1, stop - 1), at)
		if string.sub(source, stop, stop) == "{" then
			push("sym", "{|", stop)
			depth += 1
			table.insert(interpolations, depth)
		end
		return stop + 1
	end

	if string.sub(source, 1, 2) == "#!" then
		i = string.find(source, "\n", 1, true) or size + 1
	end

	while true do
		i = string.find(source, "[^%s]", i) or size + 1
		if i > size then
			return tokens
		end
		local char = string.sub(source, i, i)
		local _, wordEnd = string.find(source, "^[%a_][%w_]*", i)
		if wordEnd then
			local word = string.sub(source, i, wordEnd)
			push(if KEYWORDS[word] then "keyword" else "ident", word, i)
			i = wordEnd + 1
		elseif string.find(source, "^%-%-", i) then
			local after = longBracket(source, i + 2)
			i = after or string.find(source, "\n", i, true) or size + 1
		elseif string.find(source, "^%.?%d", i) then
			local _, numberEnd = string.find(source, "^0[xXbB][%x_]+", i)
			if not numberEnd then
				_, numberEnd = string.find(source, "^[%d_]*", i)
				-- "1..2" is a concat, not a decimal point.
				if string.find(source, "^%.[^%.]", numberEnd + 1) or numberEnd + 1 == size then
					_, numberEnd = string.find(source, "^%.?[%d_]*", numberEnd + 1)
				end
				local _, exponentEnd = string.find(source, "^[eE][%+%-]?[%d_]+", numberEnd + 1)
				numberEnd = exponentEnd or numberEnd
			end
			push("number", string.sub(source, i, numberEnd), i)
			i = numberEnd + 1
		elseif char == '"' or char == "'" then
			local stop = scanQuoted(source, i + 1, "[\\\n" .. char .. "]")
			push("string", string.sub(source, i + 1, stop - 1), i)
			i = stop + 1
		elseif char == "`" then
			i = interpolated(i)
		else
			local after, contents = longBracket(source, i)
			if after then
				push("string", contents :: string, i)
				i = after
			elseif char == "}" and #interpolations > 0 and interpolations[#interpolations] == depth then
				push("sym", "|}", i)
				table.remove(interpolations)
				depth -= 1
				i = interpolated(i)
			else
				local symbol = string.sub(source, i, i + 2)
				if not SYMBOL_SET[1][symbol] then
					symbol = string.sub(source, i, i + 1)
					if not SYMBOL_SET[2][symbol] then
						symbol = char
					end
				end
				if symbol == "{" then
					depth += 1
				elseif symbol == "}" then
					depth -= 1
				end
				push("sym", symbol, i)
				i += #symbol
			end
		end
	end
end

return { tokenize = tokenize }
