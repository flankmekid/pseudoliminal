const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")
const UserInputService = game:GetService("UserInputService")

const HeldProp = require(ReplicatedStorage:WaitForChild("HeldProp"))
const remotes = ReplicatedStorage:WaitForChild("PerspectiveRemotes")
const grabRemote = remotes:WaitForChild("Grab")
const updateViewRemote = remotes:WaitForChild("UpdateView")
const releaseRemote = remotes:WaitForChild("Release")

const SEND_INTERVAL = 1 / 30
const TURN_SPEED = math.rad(120)

const plr = Players.LocalPlayer
const camera = workspace.CurrentCamera

const crosshair = plr:WaitForChild("PlayerGui"):WaitForChild("Crosshair")
const dot = crosshair:WaitForChild("Dot")
const openHand = crosshair:WaitForChild("OpenHand")
const closedHand = crosshair:WaitForChild("ClosedHand")

const context = Instance.new("InputContext")
local held: HeldProp.HeldProp? = nil
local isWaiting = false
local lastSent = 0

const function getTarget(): PVInstance?
	return if plr.Character then HeldProp.findTarget(camera.CFrame, plr.Character) else nil
end

const function toggleGrab(): ()
	if held then
		releaseRemote:FireServer(camera.CFrame, held.turn)
		held = nil
		return
	end
	if isWaiting or not getTarget() then
		return
	end

	local view = camera.CFrame
	isWaiting = true
	local target = grabRemote:InvokeServer(view)
	isWaiting = false
	if target and plr.Character then
		held = HeldProp.new(target, view, plr.Character)
	end
end

const function createAction(name: string, actionType: Enum.InputActionType, bindings: { { [string]: Enum.KeyCode } }): InputAction
	local action = Instance.new("InputAction")
	action.Name = name
	action.Type = actionType
	for _, keys in bindings do
		local binding = Instance.new("InputBinding")
		for property, key in keys do
			binding[property] = key
		end
		binding.Parent = action
	end
	action.Parent = context
	return action
end

const grabAction = createAction("Grab", Enum.InputActionType.Bool, {
	{ KeyCode = Enum.KeyCode.MouseLeftButton },
	{ KeyCode = Enum.KeyCode.ButtonR2 },
})
const turnAction = createAction("Turn", Enum.InputActionType.Direction2D, {
	{ Left = Enum.KeyCode.Q, Right = Enum.KeyCode.E, Up = Enum.KeyCode.R, Down = Enum.KeyCode.F },
	{ Left = Enum.KeyCode.DPadLeft, Right = Enum.KeyCode.DPadRight, Up = Enum.KeyCode.DPadUp, Down = Enum.KeyCode.DPadDown },
})

const function updateHeld(prop: HeldProp.HeldProp, deltaTime: number): ()
	prop.turn += turnAction:GetState() * TURN_SPEED * deltaTime
	prop:update(camera.CFrame)
	if os.clock() - lastSent >= SEND_INTERVAL then
		lastSent = os.clock()
		updateViewRemote:FireServer(camera.CFrame, prop.turn)
	end
end

const function onRenderStep(deltaTime: number): ()
	if held and not held:isHeldBy(plr) then
		held = nil
	end
	if held then
		updateHeld(held, deltaTime)
	end

	local canGrab = not held and getTarget() ~= nil
	closedHand.Visible = held ~= nil
	openHand.Visible = canGrab
	dot.Visible = not held and not canGrab
end

plr.CameraMode = Enum.CameraMode.LockFirstPerson
UserInputService.MouseIconEnabled = false
context.Name = "PerspectiveContext"
context.Parent = ReplicatedStorage
grabAction.Pressed:Connect(toggleGrab)
RunService:BindToRenderStep("Perspective", Enum.RenderPriority.Camera.Value + 1, onRenderStep)
