-- Studio layer: toolbar button, panel, and opening scripts.
-- Read-only: it reads script text and never writes to the game. It makes no network calls.

local ScriptEditorService = game:GetService("ScriptEditorService")
local Selection = game:GetService("Selection")
local TextChatService = game:GetService("TextChatService")

local Report = require(script.Scanner.Report)
local Rules = require(script.Scanner.Rules)
local Scan = require(script.Scanner.Scan)

local SERVICES = {
	"Workspace",
	"Players",
	"Lighting",
	"MaterialService",
	"ReplicatedFirst",
	"ReplicatedStorage",
	"ServerScriptService",
	"ServerStorage",
	"StarterGui",
	"StarterPack",
	"StarterPlayer",
	"Teams",
	"SoundService",
	"Chat",
	"TextChatService",
	"LocalizationService",
	"TestService",
}
local MAX_ROWS = 500 -- keeps the panel responsive; the report still lists the rest
local MAX_REPORT = 190000 -- Roblox rejects text over 200,000 characters

local toolbar = plugin:CreateToolbar("ChatGuard")
local button = toolbar:CreateButton("ChatGuardToggle", "Find code affected by Roblox's 2027 chat changes", "", "ChatGuard")
button.ClickableWhenViewportHidden = true

local widget = plugin:CreateDockWidgetPluginGuiAsync(
	"ChatGuard",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 420, 600, 280, 240)
)
widget.Name = "ChatGuard"
widget.Title = "ChatGuard"
widget.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

type Result = { findings: { any }, scanned: number, unreadable: { string } }
local result: Result? = nil
local status = "Press Scan to check every script in this place."
local showingReport = false
local scanning = false
local statusLabel: TextLabel? = nil
local render: () -> ()

local function color(name: string): Color3
	return settings().Studio.Theme:GetColor((Enum.StudioStyleGuideColor :: any)[name])
end

local function setStatus(text: string)
	status = text
	if statusLabel then
		statusLabel.Text = text
	end
end

local function scanGame()
	if scanning then
		return
	end
	scanning = true
	showingReport = false
	result = nil
	setStatus("Scanning...")
	render()

	local findings: { any }, unreadable: { string } = {}, {}
	local scanned = 0
	local resumed = os.clock()

	for _, serviceName in SERVICES do
		local exists, service = pcall(game.GetService, game, serviceName)
		if not exists then
			continue
		end
		for _, object in service:GetDescendants() do
			if not object:IsA("LuaSourceContainer") then
				continue
			end
			local path = object:GetFullName()
			-- GetEditorSource includes unsaved edits, so line numbers match what the editor shows.
			local ok, found = pcall(function()
				return Scan.scan(ScriptEditorService:GetEditorSource(object))
			end)
			if ok then
				scanned += 1
				for _, finding: any in found do
					finding.path = path
					finding.object = object
					table.insert(findings, finding)
				end
			else
				table.insert(unreadable, path)
			end
			if os.clock() - resumed > 0.03 then
				setStatus(`Scanning... {scanned} scripts`)
				task.wait()
				resumed = os.clock()
			end
		end
	end

	-- This setting lives on the service, not in a script.
	if TextChatService.ChatVersion == Enum.ChatVersion.LegacyChatService then
		table.insert(findings, {
			rule = "legacy-chat-version",
			severity = Rules.byId["legacy-chat-version"].severity,
			line = 0,
			column = 0,
			snippet = "",
			note = "This place has TextChatService.ChatVersion set to LegacyChatService.",
			path = "TextChatService",
			object = TextChatService,
		})
	end

	Report.sort(findings)
	result = { findings = findings, scanned = scanned, unreadable = unreadable }
	scanning = false
	setStatus(
		`Scripts scanned: {scanned}. Findings: {#findings}.`
			.. (if #unreadable > 0 then ` Could not scan: {#unreadable} (listed in the report).` else "")
	)
	render()
end

local function openFinding(finding: any)
	if finding.object == TextChatService then
		Selection:Set({ TextChatService })
		return
	end
	local ok, opened, problem = pcall(function()
		return ScriptEditorService:OpenScriptDocumentAsync(finding.object)
	end)
	if not ok or not opened then
		setStatus(`Could not open {finding.path}: {if ok then problem else opened}`)
		return
	end
	local document = ScriptEditorService:FindScriptDocument(finding.object)
	local moved = document
		and pcall(function()
			assert(document:ForceSetSelectionAsync(finding.line, 1))
		end)
	if not moved then
		setStatus(`Opened {finding.path}. Go to line {finding.line}.`)
	end
end

local function create(className: string, parent: Instance, properties: { [string]: any }): any
	local object: any = Instance.new(className)
	for name, value in properties do
		object[name] = value
	end
	object.Parent = parent
	return object
end

local order = 0
-- Wrapped text that grows downwards. `className` is TextLabel, TextButton or TextBox.
local function text(className: string, parent: Instance, content: string, colorName: string, extra: { [string]: any }?): any
	order += 1
	local object = create(className, parent, {
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = Enum.Font.SourceSans,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 0),
		Text = content,
		TextColor3 = color(colorName),
		TextSize = 16,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	for name, value in extra or {} :: { [string]: any } do
		object[name] = value
	end
	return object
end

local function copyableText(parent: Instance, content: string, colorName: string): TextBox
	return text("TextBox", parent, content, colorName, {
		ClearTextOnFocus = false,
		MultiLine = true,
		TextEditable = false,
	})
end

local function renderReport(list: Instance, current: Result)
	text(
		"TextLabel",
		list,
		"Press Ctrl+C (Cmd+C on Mac) to copy the report. If it is not selected, click it first.",
		"MainText",
		{ Font = Enum.Font.SourceSansBold }
	)
	local box = copyableText(
		list,
		Report.markdown(current.findings, current.scanned, current.unreadable, MAX_REPORT),
		"MainText"
	)
	-- Plugins cannot write to the clipboard, so select everything ready for the shortcut.
	box.Focused:Connect(function()
		task.defer(function()
			box.CursorPosition = #box.Text + 1
			box.SelectionStart = 1
		end)
	end)
	task.defer(box.CaptureFocus, box)
end

local function renderFindings(list: Instance, current: Result)
	if #current.findings == 0 then
		text(
			"TextLabel",
			list,
			if current.scanned == 0 and #current.unreadable > 0
				then "No scripts could be read, so nothing was checked."
				else Report.EMPTY,
			"MainText"
		)
		return
	end

	local rows = 0
	for _, severity in Rules.severities do
		local total = 0
		for _, finding in current.findings do
			if finding.severity == severity.id then
				total += 1
			end
		end
		if total == 0 then
			continue
		end
		text("TextLabel", list, `{severity.title} ({total})`, "MainText", {
			Font = Enum.Font.SourceSansBold,
			TextSize = 20,
		})

		local lastRule
		for _, finding in current.findings do
			if finding.severity ~= severity.id then
				continue
			end
			rows += 1
			if rows > MAX_ROWS then
				text("TextLabel", list, `Showing the first {MAX_ROWS} findings. Use Copy report to see more.`, "MainText")
				return
			end
			if finding.rule ~= lastRule then
				lastRule = finding.rule
				local rule = Rules.byId[finding.rule]
				text("TextLabel", list, `{rule.title} ({finding.rule})`, "MainText", { Font = Enum.Font.SourceSansBold })
				text("TextLabel", list, rule.explanation, "MainText")
				text("TextLabel", list, "Suggested fix: " .. rule.fix, "MainText")
				copyableText(list, "Docs: " .. rule.link, "LinkText")
			end
			local where = if finding.line > 0 then `{finding.path}:{finding.line}` else finding.path
			local details = if finding.snippet ~= "" then "\n" .. finding.snippet else ""
			if finding.note then
				details ..= "\n" .. finding.note
			end
			local row = text("TextButton", list, where .. details, "ButtonText", {
				AutoButtonColor = true,
				BackgroundColor3 = color("Button"),
				BackgroundTransparency = 0,
			})
			create("UIPadding", row, {
				PaddingBottom = UDim.new(0, 6),
				PaddingLeft = UDim.new(0, 8),
				PaddingRight = UDim.new(0, 8),
				PaddingTop = UDim.new(0, 6),
			})
			row.Activated:Connect(function()
				openFinding(finding)
			end)
		end
	end
end

function render()
	widget:ClearAllChildren()
	order = 0
	local current = result

	local root = create("Frame", widget, {
		BackgroundColor3 = color("MainBackground"),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
	})
	local function headerButton(label: string, position: UDim2, enabled: boolean, activated: () -> ())
		local headerItem: TextButton = create("TextButton", root, {
			Active = enabled,
			AutoButtonColor = enabled,
			BackgroundColor3 = color("Button"),
			BorderColor3 = color("Border"),
			Font = Enum.Font.SourceSansBold,
			Position = position,
			Size = UDim2.new(0.5, -12, 0, 30),
			Text = label,
			TextColor3 = color(if enabled then "ButtonText" else "DimmedText"),
			TextSize = 16,
		})
		if enabled then
			headerItem.Activated:Connect(activated)
		end
	end
	headerButton("Scan", UDim2.fromOffset(8, 8), not scanning, scanGame)
	headerButton(
		if showingReport then "Back to findings" else "Copy report",
		UDim2.new(0.5, 4, 0, 8),
		current ~= nil,
		function()
			showingReport = not showingReport
			render()
		end
	)
	statusLabel = create("TextLabel", root, {
		BackgroundTransparency = 1,
		Font = Enum.Font.SourceSans,
		Position = UDim2.fromOffset(8, 42),
		Size = UDim2.new(1, -16, 0, 36),
		Text = status,
		TextColor3 = color("MainText"),
		TextSize = 16,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	})

	local list = create("ScrollingFrame", root, {
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		Position = UDim2.fromOffset(8, 84),
		ScrollBarImageColor3 = color("ScrollBar"),
		ScrollBarThickness = 8,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Size = UDim2.new(1, -8, 1, -84),
	})
	create("UIListLayout", list, { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder })
	create("UIPadding", list, { PaddingBottom = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) })

	if current then
		if showingReport then
			renderReport(list, current)
		else
			renderFindings(list, current)
		end
	end
	text("TextLabel", list, Report.DISCLAIMER, "MainText")
end

button.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)
widget:GetPropertyChangedSignal("Enabled"):Connect(function()
	button:SetActive(widget.Enabled)
end)
button:SetActive(widget.Enabled)
settings().Studio.ThemeChanged:Connect(render)
render()
