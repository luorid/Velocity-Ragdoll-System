local players = game:GetService("Players")
local player = players.LocalPlayer
local char: Model = player.Character or player.CharacterAdded:Wait()
local hrp: Part = char:WaitForChild("HumanoidRootPart")
local humanoid: Humanoid = char:WaitForChild("Humanoid")
local ragdollEvent = game:GetService("ReplicatedStorage").Remotes:WaitForChild("RagdollEvent")
local currentSpeed = humanoid.WalkSpeed

local getUpPrams = RaycastParams.new()
getUpPrams.FilterType = Enum.RaycastFilterType.Exclude
getUpPrams.IgnoreWater = true
getUpPrams.FilterDescendantsInstances = { char }

-- Local unragdolling
ragdollEvent.OnClientEvent:Connect(function(ragdoll)
	if not char or not humanoid or not hrp then
		return
	end
	if not ragdoll then
		task.defer(function()
			humanoid.Sit = true
			task.wait(0.01)
			humanoid.Sit = false
		end)
		hrp.Anchored = true
		local getUpRayEnd = hrp.Position + Vector3.new(0, -3, 0) - hrp.Position
		local getUpRay = workspace:Raycast(hrp.Position, getUpRayEnd, getUpPrams)
		local getUpCFrame = getUpRay and CFrame.new(getUpRay.Position + Vector3.new(0, 3, 0))
			or CFrame.new(hrp.Position)
		hrp.CFrame = getUpCFrame
		hrp.Anchored = false
		humanoid.PlatformStand = false
		humanoid.AutoRotate = true
		humanoid.WalkSpeed = currentSpeed
		humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
end)

-- Return to previous speed on unragdoll
humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
	if humanoid.WalkSpeed == 0 then
		return
	end
	currentSpeed = humanoid.WalkSpeed
end)
