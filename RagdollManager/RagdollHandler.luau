local RagdollHandler = {}

-- Constants
local MIN_SPEED_TO_UNRAGDOLL = 5
local MAX_RAGDOLL_TIME = 1.5
local MIN_RAGDOLL_TIME = 1
local RAGDOLL_FORCE = 200

-- Services
local world = game:GetService("Workspace")
local serverScriptService = game:GetService("ServerScriptService")
local collectionService = game:GetService("CollectionService")
local replicatedStorage = game:GetService("ReplicatedStorage")
local players = game:GetService("Players")

-- Events
local remotes = replicatedStorage:WaitForChild("Remotes")
local ragdollEvent = remotes:WaitForChild("RagdollEvent")

local r6JointToggles = {
	["Right Shoulder"] = true,
	["Left Shoulder"] = true,
	["Right Hip"] = true,
	["Left Hip"] = true,
	["Neck"] = false,
	["RootJoint"] = true,
}

-- R15 joints
local r15JointToggles = {
	["Neck"] = false,
	["Root"] = true,
	["RootJoint"] = true,
	["Waist"] = true,
	-- Right Arm
	["RightShoulder"] = true,
	["RightElbow"] = true,
	["RightWrist"] = false,
	-- Left Arm
	["LeftShoulder"] = true,
	["LeftElbow"] = true,
	["LeftWrist"] = false,
	-- Right Leg
	["RightHip"] = true,
	["RightKnee"] = true,
	["RightAnkle"] = false,
	-- Left Leg
	["LeftHip"] = true,
	["LeftKnee"] = true,
	["LeftAnkle"] = false,
}

-- Stores per-model state (NPC or Player)
local modelStates = {}

local function cleanupModel(model)
	if modelStates[model] then
		modelStates[model] = nil
	end
end

-- Detect if model is R15 or R6
local function isR15(model)
	local humanoid = model:FindFirstChildWhichIsA("Humanoid")
	if not humanoid then
		return false
	end
	return humanoid.RigType == Enum.HumanoidRigType.R15
end

-- Initialize motors for a model (NPC or Player)
function RagdollHandler.setupModel(model)
	local humanoid = model:FindFirstChildWhichIsA("Humanoid")
	if not humanoid then
		return
	end
	humanoid.BreakJointsOnDeath = false

	local jointToggles = isR15(model) and r15JointToggles or r6JointToggles

	local motors = {}
	local sockets = {}
	for _, joint in model:GetDescendants() do
		if joint:IsA("Motor6D") then
			if not jointToggles[joint.Name] then
				continue
			end
			motors[joint.Name] = joint
			-- Pre-create sockets
			local socket = Instance.new("BallSocketConstraint")
			local a1 = Instance.new("Attachment")
			local a2 = Instance.new("Attachment")
			a1.Parent = joint.Part0
			a2.Parent = joint.Part1
			a1.CFrame = joint.C0
			a2.CFrame = joint.C1
			socket.Attachment0 = a1
			socket.Attachment1 = a2
			socket.LimitsEnabled = true
			socket.TwistLimitsEnabled = true
			socket.Name = "RagdollSocket"
			socket.Parent = joint.Parent
			socket.Enabled = false
			sockets[joint.Name] = socket
		end
	end

	modelStates[model] = {
		humanoid = humanoid,
		motors = motors,
		sockets = sockets,
		ragdolling = false,
		initialized = true,
	}

	-- Set custom physical properties for all model parts
	for _, part in model:GetDescendants() do
		if not part:IsA("BasePart") then
			continue
		end
		local properties = PhysicalProperties.new(0.5, 0.7, 0.5, 1, 1)
		part.CustomPhysicalProperties = properties
	end
end

local function forceStand(humanoid: Humanoid)
	if humanoid.Sit then
		humanoid.Sit = false
		humanoid.Jump = true
	end
end

function RagdollHandler.changeHumanoidState(humanoid: Humanoid, ragdoll, player: Player, hrp, model)
	if player then -- unragdoll locally
		ragdollEvent:FireClient(player, ragdoll) -- for player unragdolling
	end

	if ragdoll then
		humanoid.Sit = false
		humanoid.PlatformStand = true
		humanoid.AutoRotate = false
		humanoid.WalkSpeed = 0
		humanoid:ChangeState(Enum.HumanoidStateType.Ragdoll) -- To stop getting up
		humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
	elseif not player then -- npc unragdolling
		local getUpPrams = RaycastParams.new()
		getUpPrams.FilterType = Enum.RaycastFilterType.Exclude
		getUpPrams.IgnoreWater = true
		getUpPrams.FilterDescendantsInstances = { model }
		hrp.Anchored = true
		local getUpRayEnd = hrp.Position + Vector3.new(0, -3, 0) - hrp.Position
		local getUpRay = world:Raycast(hrp.Position, getUpRayEnd, getUpPrams)
		local getUpCFrame = getUpRay and CFrame.new(getUpRay.Position + Vector3.new(0, 3, 0))
			or CFrame.new(hrp.Position)
		hrp.CFrame = getUpCFrame
		humanoid.PlatformStand = false
		humanoid.AutoRotate = true
		humanoid.WalkSpeed = 16
		humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		hrp.Anchored = false
	end
end

function RagdollHandler.setNetworkOwner(model, player, ragdoll)
	local rootPart: Part = model:FindFirstChild("HumanoidRootPart")
	if not rootPart then
		return
	end
	if ragdoll then
		rootPart:SetNetworkOwner(nil)
	else
		rootPart:SetNetworkOwner(player)
	end
end

function RagdollHandler.setRagdollState(model, enable)
	local state = modelStates[model]
	if not state then
		return
	end

	if enable then
		model:SetAttribute("InRagdoll", true)
		state.ragdolling = true
	else
		model:SetAttribute("InRagdoll", nil)
		state.ragdolling = false
	end

	for name, joint in state.motors do
		joint.Enabled = not enable
		state.sockets[name].Enabled = enable
	end
end

function RagdollHandler.waitToUnragdoll(rootPart)
	local rayParams = RaycastParams.new()
	rayParams.FilterDescendantsInstances = { rootPart.Parent }
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	while true do
		task.wait(0.1)

		local vel = rootPart.AssemblyLinearVelocity
		local speed = vel.Magnitude

		-- ground check
		local result = world:Raycast(rootPart.Position, Vector3.new(0, -6, 0), rayParams)

		local grounded = result ~= nil

		if grounded and speed < MIN_SPEED_TO_UNRAGDOLL then
			break
		end
	end
end

function RagdollHandler.ragdoll(model: Model, player: Player?, selfRagdolled)
	local state = modelStates[model]
	if not state then
		return
	end
	if state.ragdolling then
		return
	end
	if model:GetAttribute("RagdollImmune") then
		return
	end
	local humanoid = state.humanoid
	local rootPart = model:FindFirstChild("HumanoidRootPart")
	if not rootPart then
		return
	end

	forceStand(humanoid)
	RagdollHandler.setRagdollState(model, true)
	RagdollHandler.changeHumanoidState(humanoid, true, player)
	RagdollHandler.setNetworkOwner(model, player, true)
	local impulse = rootPart.CFrame.LookVector
		* (math.random(0, 1) == 0 and -1 or 1)
		* rootPart.AssemblyMass
		* RAGDOLL_FORCE
	rootPart:ApplyImpulse(impulse)
	task.spawn(function()
		RagdollHandler.waitToUnragdoll(rootPart)
		local duration
		if selfRagdolled then
			duration = MIN_RAGDOLL_TIME
		else
			duration = math.random() * (MAX_RAGDOLL_TIME - MIN_RAGDOLL_TIME) + MIN_RAGDOLL_TIME
		end
		task.wait(duration)
		if humanoid.Health == 0 or not model then
			return
		end -- don't unragdoll if already dead
		RagdollHandler.setRagdollState(model, false)
		RagdollHandler.changeHumanoidState(humanoid, false, player, rootPart, model)
		RagdollHandler.setNetworkOwner(model, player, false)
	end)
end

function RagdollHandler.init(model: Model, player: Player)
	-- If already initialised, prevent double setup
	if modelStates[model] and modelStates[model].initialized then
		return
	end

	RagdollHandler.setupModel(model)
	local state = modelStates[model]
	if not state then
		return
	end
	local humanoid: Humanoid = state.humanoid
	local rootPart: BasePart = model:FindFirstChild("HumanoidRootPart")
	if not rootPart then
		return
	end

	rootPart.CustomPhysicalProperties = PhysicalProperties.new(0.1, 0, 1, 1, 1)

	local head = model:FindFirstChild("Head")

	humanoid.Died:Connect(function()
		if state then
			RagdollHandler.setRagdollState(model, true)
		end
		task.delay(MAX_RAGDOLL_TIME + 1, function()
			cleanupModel(model)
		end)
	end)

	model.Destroying:Connect(function()
		cleanupModel(model)
	end)

	if player then
		player.AncestryChanged:Connect(function(_, parent)
			if not parent then
				cleanupModel(player.Character)
			end
		end)
	end
end

function RagdollHandler.forceRagdoll(model, player, selfRagdoll)
	local state = modelStates[model]
	if not state then
		return
	end
	RagdollHandler.ragdoll(model, player, selfRagdoll)
end

return RagdollHandler
