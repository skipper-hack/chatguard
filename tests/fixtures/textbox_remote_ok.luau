local box = Instance.new("TextBox")
local label: TextLabel = script.Parent.Title
remote:FireServer(tonumber(box.Text))
remote:FireServer(#box.Text)
remote:FireServer(label.Text)
remote:FireServer(gui.BuyButton.Text)
local empty = box.Text == ""
remote:FireServer(empty)
local amount = tonumber(box.Text)
remote:FireServer(amount)
remote:FireServer("box.Text")
local text = box.Text
print(text)
do
	local text = 5
	remote:FireServer(text)
end
remote:FireServer({ text = 5 })
bindable:Fire(box.Text)
-- Only the player who typed it sees these.
remotes.RedeemCode:FireServer(box.Text)
remotes.Get:InvokeServer(gui.SearchBox.Text)
