-- Scans .lua/.luau files on disk as plain text and prints a Markdown report. Nothing is executed.
-- Run with: lune run tests/scan-folder <folder>
local fs = require("@lune/fs")
local process = require("@lune/process")
local Report = require("../src/Scanner/Report")
local Scan = require("../src/Scanner/Scan")

local root = process.args[1]
assert(root, "usage: lune run tests/scan-folder <folder>")

local findings: { any }, unreadable = {}, {}
local scanned = 0
local function visit(path: string)
	for _, name in fs.readDir(path) do
		local child = path .. "/" .. name
		if fs.isDir(child) then
			visit(child)
		elseif string.find(name, "%.luau?$") then
			scanned += 1
			local relative = string.sub(child, #root + 2)
			local ok, result = pcall(Scan.scan, fs.readFile(child))
			if ok then
				for _, finding: any in result do
					finding.path = relative
					table.insert(findings, finding)
				end
			else
				table.insert(unreadable, relative)
			end
		end
	end
end
visit(root)
Report.sort(findings)
print(Report.markdown(findings, scanned, unreadable))
