local Rules = require("./Rules")

local Report = {}

Report.EMPTY = "No known patterns found. This is not proof of compliance."
Report.DISCLAIMER =
	"ChatGuard looks for known code patterns and can miss things or be wrong. It is not affiliated with Roblox."

local function code(text: string): string
	local fence = "`"
	while string.find(text, fence, 1, true) do
		fence ..= "`"
	end
	local pad = if string.find(text, "^`") or string.find(text, "`$") then " " else ""
	return fence .. pad .. string.gsub(text, "%s+", " ") .. pad .. fence
end

-- `findings` items are Scan findings plus `path`, the script's full name.
-- `maxLength` keeps the text under Roblox's limit for a TextBox; dropped findings are counted in the output.
function Report.markdown(findings: { any }, scanned: number, unreadable: { string }, maxLength: number?): string
	local limit = maxLength or math.huge
	local out = { "# ChatGuard report", "", `Scripts scanned: {scanned}. Findings: {#findings}.`, "" }
	local length, omitted = 0, 0

	for _, path in unreadable do
		local line = "- Could not scan " .. code(path)
		length += #line + 1
		if length > limit / 4 then
			table.insert(out, "- More scripts could not be scanned.")
			break
		end
		table.insert(out, line)
	end
	if #findings == 0 then
		table.insert(out, "\n" .. Report.EMPTY)
	end

	for _, severity in Rules.severities do
		local lastRule
		local headed = false
		for _, finding in findings do
			if finding.severity ~= severity.id then
				continue
			end
			local rule = Rules.byId[finding.rule]
			local entry = ""
			if not headed then
				entry ..= `\n## {severity.title}\n`
			end
			if finding.rule ~= lastRule then
				entry ..= `\n### {rule.title} (\`{finding.rule}\`)\n\n{rule.explanation}\n\n**Suggested fix:** {rule.fix}\n\n[Roblox docs]({rule.link})\n\n`
			end
			local where = if finding.line > 0 then `{finding.path}:{finding.line}` else finding.path
			entry ..= "- " .. code(where)
			if finding.snippet ~= "" then
				entry ..= " " .. code(finding.snippet)
			end
			if finding.note then
				entry ..= " " .. finding.note
			end
			-- 1000 leaves room for the heading and the closing lines.
			if length + #entry + 1000 > limit then
				omitted += 1
				continue
			end
			headed = true
			lastRule = finding.rule
			length += #entry + 1
			table.insert(out, entry)
		end
	end

	if omitted > 0 then
		table.insert(out, `\n**{omitted} more findings did not fit in this report.** Fix some of the ones above, then scan again to see the rest.`)
	end
	table.insert(out, "\n" .. Report.DISCLAIMER .. "\n")
	return table.concat(out, "\n")
end

-- Severity order, then rule, script and line, so the panel and the report match.
function Report.sort(findings: { any })
	local rank = {}
	for index, severity in Rules.severities do
		rank[severity.id] = index
	end
	table.sort(findings, function(a, b)
		if a.severity ~= b.severity then
			return rank[a.severity] < rank[b.severity]
		elseif a.rule ~= b.rule then
			return a.rule < b.rule
		elseif a.path ~= b.path then
			return a.path < b.path
		end
		return a.line < b.line
	end)
end

return Report
