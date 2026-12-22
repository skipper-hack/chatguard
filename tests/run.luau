-- Run with: lune run tests/run
-- In fixtures, `-- expect: <rule> <severity> [words the note must contain]` marks a line that must be
-- reported. Any other reported line fails the test.
local fs = require("@lune/fs")
local process = require("@lune/process")

local Report = require("../src/Scanner/Report")
local Rules = require("../src/Scanner/Rules")
local Scan = require("../src/Scanner/Scan")
local Tokenizer = require("../src/Scanner/Tokenizer")

local passed, failed = 0, 0
local function check(name: string, ok: boolean, detail: string?)
	if ok then
		passed += 1
	else
		failed += 1
		print(`FAIL {name}{if detail then ": " .. detail else ""}`)
	end
end

-- Fixtures
local rulesSeen = {}
local fixtures = fs.readDir("tests/fixtures")
table.sort(fixtures)
for _, file in fixtures do
	local source = fs.readFile("tests/fixtures/" .. file)
	local expected = {}
	for number, line in string.split(source, "\n") do
		local rule, severity, note = string.match(line, "%-%- expect: (%S+) (%u+) ?(%S*)")
		if rule then
			expected[`{rule} {severity} line {number}`] = note
		end
	end
	for _, finding in Scan.scan(source) do
		local key = `{finding.rule} {finding.severity} line {finding.line}`
		local note = expected[key]
		check(file, note ~= nil, "unexpected " .. key .. " " .. finding.snippet)
		if note then
			rulesSeen[finding.rule] = true
			if note == "both" then
				note = "text filtering or a one-per-minute limit"
			elseif note == "limit" then
				note = "see a one-per-minute limit"
			end
			check(file, string.find(finding.note or "", note, 1, true) ~= nil, `{key} has note "{finding.note}"`)
		end
		expected[key] = nil
	end
	for key in expected do
		check(file, false, "missing " .. key)
	end
	check(file, true)
end
for id, rule in Rules.byId do
	check("fixture exists for " .. id, rulesSeen[id] == true)
	check(id .. " is complete", rule.explanation ~= "" and rule.fix ~= "" and string.find(rule.link, "^https://create%.roblox%.com/docs/") ~= nil)
end

-- Tokenizer
local function texts(source: string): string
	local out = {}
	for _, token in Tokenizer.tokenize(source) do
		table.insert(out, token.text)
	end
	return table.concat(out, " ")
end
local function tokenizes(source: string, expected: string)
	local got = texts(source)
	check(`tokenize {source}`, got == expected, got)
end
tokenizes("a--[[ x\n ]]b--c\nd", "a b d")
tokenizes("a--[==[ ]] ]==]b", "a b")
tokenizes("1..2", "1 .. 2")
tokenizes("0xFF_FF 1.5e-3 .5 1_000", "0xFF_FF 1.5e-3 .5 1_000")
tokenizes("a//b ..= c // d", "a // b ..= c // d")
tokenizes("`a{ {x=1}.x }b{`n{y}`}c`", "a {| { x = 1 } . x |} b {| n {| y |}  |} c")
tokenizes("'\\'' x", "\\' x")
tokenizes("'\\z  \n  a' b", "\\z  \n  a b")
tokenizes("", "")
local positioned = Tokenizer.tokenize("a\n\n  [[x\ny]] b")
check("token positions", positioned[2].line == 3 and positioned[2].column == 3 and positioned[3].line == 4)

-- Broken source must not error or hang.
for _, source in { "'", "`{", "`{`", "--[[", "[[", ")))", "end end", "function(", "local", "local x: ", "local x: (", "if if then", "x.Text", ".Text", "a:Chatted", "for", "x ::", "((", "local x = = 3", "f(,)", "\\", "\0", "}`", "x = " } do
	local ok, err = pcall(Scan.scan, source)
	check(`broken source {source}`, ok, tostring(err))
end
local crlf = Scan.scan("local a = 1\r\nplayer.Chatted:Wait()\r\n")
check("CRLF", #crlf == 1 and crlf[1].line == 2 and crlf[1].snippet == "player.Chatted:Wait()")
local long = Scan.scan("player.Chatted:Wait('" .. string.rep("é", 200) .. "')")
check("snippet stays valid UTF-8", utf8.len(long[1].snippet) ~= nil)

-- Report
local empty = Report.markdown({}, 3, {})
check("empty report", string.find(empty, "No known patterns found. This is not proof of compliance.", 1, true) ~= nil)
local findings: { any } = Scan.scan("local c = game:GetService('Chat')\nplayer.Chatted:Wait(`x`)")
for _, finding in findings do
	finding.path = "ServerScriptService.Main"
end
Report.sort(findings)
check("sorted by severity", findings[1].severity == "BREAKS")
local report = Report.markdown(findings, 1, { "Workspace.Locked" })
for _, wanted in {
	"## BREAKS BY MAY 2027",
	"## LEGACY",
	"- `ServerScriptService.Main:2` ``player.Chatted:Wait(`x`)``",
	"Could not scan `Workspace.Locked`",
} do
	check("report contains " .. wanted, string.find(report, wanted, 1, true) ~= nil, report)
end
check("no REVIEW heading without findings", string.find(report, "## REVIEW", 1, true) == nil)
local many = {}
for index = 1, 2000 do
	many[index] = table.clone(findings[1])
end
local cut = Report.markdown(many, 1, {}, 20000)
check("long report fits", #cut <= 20000 and string.find(cut, "more findings did not fit", 1, true) ~= nil)

-- Nothing the plugin says may claim a game is compliant or safe.
local plugin = string.gsub(fs.readFile("src/init.server.luau"), "This is not proof of compliance", "")
local wording = { plugin, report, string.gsub(empty, "This is not proof of compliance", "") }
for _, rule in Rules.byId do
	table.insert(wording, rule.title .. rule.explanation .. rule.fix)
end
for _, text in wording do
	local lower = string.lower(text)
	check("wording", not string.find(lower, "complian", 1, true) and not string.find(lower, "%f[%a]safe%f[%A]"), text)
end

-- The plugin must stay read-only and offline.
for _, banned in { "HttpService", "RequestAsync", "GetAsync", "PostAsync", "UpdateSourceAsync", "EditTextAsync", "SetSetting", "SetAttribute", ":Destroy()" } do
	check("plugin does not use " .. banned, string.find(plugin, banned, 1, true) == nil)
end

check("plugin does not touch Source", string.find(plugin, "%.Source%f[%W]") == nil)

print(`{passed} passed, {failed} failed`)
process.exit(if failed == 0 then 0 else 1)
