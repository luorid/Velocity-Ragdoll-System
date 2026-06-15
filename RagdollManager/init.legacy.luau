local world = game:GetService("Workspace")
local players = game:GetService("Players")
local replicatedStorage = game:GetService("ReplicatedStorage")
local ragdollEvent = Instance.new("RemoteEvent")
ragdollEvent.Name = "RagdollEvent"
ragdollEvent.Parent = replicatedStorage.Remotes

local RagdollHandler = require(script.RagdollHandler)

local function RagdollWhenMovingFast(model: Model, player: Player?)
	local humanoidRootPart: Part = model:WaitForChild("HumanoidRootPart")
	local speedThreshold = 200
	task.spawn(function()
		while model do
			task.wait(0.1)
			if model:GetAttribute("InRagdoll") then
				continue
			end
			if humanoidRootPart.AssemblyLinearVelocity.Magnitude > speedThreshold then
				RagdollHandler.forceRagdoll(model, player)
			end
		end
	end)
end

for _, npcModel in world.NPCs:GetChildren() do
	local humanoid: Humanoid = npcModel:FindFirstChildWhichIsA("Humanoid")
	if not humanoid then
		continue
	end
	RagdollHandler.init(npcModel)
	RagdollWhenMovingFast(npcModel)
end

players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(character)
		RagdollHandler.init(character, player)
		RagdollWhenMovingFast(character, player)
	end)
end)
