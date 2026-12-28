const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const HeldProp = require(ReplicatedStorage.HeldProp)
const remotes = ReplicatedStorage.PerspectiveRemotes

const MAX_CAMERA_OFFSET = 10
const MAX_TURN = 10000

type Grab = {
	prop: HeldProp.HeldProp,
	nextView: CFrame?,
}

const grabs: { [Player]: Grab } = {}

const function getLivingCharacter(player: Player): Model?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		return character
	end
	return nil
end

const function isValidView(character: Model, view: unknown): boolean
	local head = character:FindFirstChild("Head")
	if not head or typeof(view) ~= "CFrame" then
		return false
	end
	return (view.Position - head.Position).Magnitude <= MAX_CAMERA_OFFSET
		and math.abs(view.LookVector.Magnitude - 1) < 0.01
		and math.abs(view.UpVector.Magnitude - 1) < 0.01
end

const function release(player: Player): ()
	local grab = grabs[player]
	if grab then
		grabs[player] = nil
		grab.prop:release()
	end
end

const function onGrab(player: Player, view: unknown): PVInstance?
	release(player)
	local character = getLivingCharacter(player)
	if not character or not isValidView(character, view) then
		return nil
	end
	local target = HeldProp.findTarget(view :: CFrame, character)
	if not target then
		return nil
	end

	local prop = HeldProp.new(target, view :: CFrame, character)
	prop:hold(player)
	grabs[player] = { prop = prop }
	return target
end

const function onUpdateView(player: Player, view: unknown, turn: unknown): ()
	local grab = grabs[player]
	local character = getLivingCharacter(player)
	if not grab or not character or not isValidView(character, view) then
		return
	end
	if typeof(turn) == "Vector2" and turn.Magnitude < MAX_TURN then
		grab.prop.turn = turn
		grab.nextView = view :: CFrame
	end
end

const function onRelease(player: Player, view: unknown, turn: unknown): ()
	onUpdateView(player, view, turn)
	local grab = grabs[player]
	if grab and grab.nextView then
		grab.prop:update(grab.nextView)
	end
	release(player)
end

const function onHeartbeat(): ()
	for player, grab in grabs do
		if not getLivingCharacter(player) then
			release(player)
		elseif grab.nextView then
			grab.prop:update(grab.nextView)
			grab.nextView = nil
		end
	end
end

remotes.Grab.OnServerInvoke = onGrab
remotes.UpdateView.OnServerEvent:Connect(onUpdateView)
remotes.Release.OnServerEvent:Connect(onRelease)
Players.PlayerRemoving:Connect(release)
RunService.Heartbeat:Connect(onHeartbeat)
