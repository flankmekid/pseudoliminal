const PROP_TAG = "Resizable"
const HOLDER_ATTRIBUTE = "HeldBy"

const MAX_DIST = 200
const MIN_SIZE = 0.5
const MAX_SIZE = 40
const SURFACE_GAP = 0.98
const SHRINK_STEP = 0.95

type Piece = {
	part: BasePart,
	size: Vector3,
	offset: CFrame,
	canCollide: boolean,
}

type HeldPropData = {
	instance: PVInstance,
	pieces: { Piece },
	baseSize: Vector3,
	offset: Vector3,
	rotation: CFrame,
	turn: Vector2,
	minScale: number,
	maxScale: number,
	rayParams: RaycastParams,
	overlapParams: OverlapParams,
}

const HeldProp = {}
HeldProp.__index = HeldProp

export type HeldProp = typeof(setmetatable({} :: HeldPropData, HeldProp))

const samplePoints: { Vector3 } = {}
for x = -0.5, 0.5, 0.5 do
	for y = -0.5, 0.5, 0.5 do
		for z = -0.5, 0.5, 0.5 do
			local point = Vector3.new(x, y, z)
			if point ~= Vector3.zero then
				table.insert(samplePoints, point)
			end
		end
	end
end

const function getYaw(cframe: CFrame): CFrame
	local _, yaw = cframe:ToOrientation()
	return CFrame.fromOrientation(0, yaw, 0)
end

const function scaleOffset(offset: CFrame, scale: number): CFrame
	return offset.Rotation + offset.Position * scale
end

const function createRayParams(ignored: { Instance }): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignored
	params.RespectCanCollide = true
	return params
end

const function createOverlapParams(ignored: { Instance }): OverlapParams
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignored
	params.RespectCanCollide = true
	params.MaxParts = 1
	return params
end

const function getBounds(instance: PVInstance): (CFrame, Vector3)
	if instance:IsA("Model") then
		return instance:GetBoundingBox()
	end
	local part = instance :: BasePart
	return part.CFrame, part.Size
end

const function getPieces(instance: PVInstance, bounds: CFrame): { Piece }
	local pieces: { Piece } = {}
	local function addPiece(candidate: Instance): ()
		if candidate:IsA("BasePart") then
			table.insert(pieces, {
				part = candidate,
				size = candidate.Size,
				offset = bounds:ToObjectSpace(candidate.CFrame),
				canCollide = candidate.CanCollide,
			})
		end
	end

	addPiece(instance)
	for _, descendant in instance:GetDescendants() do
		addPiece(descendant)
	end
	return pieces
end

const function findProp(hitPart: Instance): PVInstance?
	local current: Instance? = hitPart
	while current and current ~= workspace do
		if current:IsA("PVInstance") and current:HasTag(PROP_TAG) then
			return current
		end
		current = current.Parent
	end
	return nil
end

function HeldProp.findTarget(view: CFrame, character: Model): PVInstance?
	local hit = workspace:Raycast(view.Position, view.LookVector * MAX_DIST, createRayParams({ character }))
	local prop = hit and findProp(hit.Instance)
	if prop and not prop:GetAttribute(HOLDER_ATTRIBUTE) then
		return prop
	end
	return nil
end

function HeldProp.new(instance: PVInstance, view: CFrame, character: Model): HeldProp
	local bounds, size = getBounds(instance)
	local longestSide = math.max(size.X, size.Y, size.Z)
	local ignored = { character, instance } :: { Instance }

	return setmetatable({
		instance = instance,
		pieces = getPieces(instance, bounds),
		baseSize = size,
		offset = view:PointToObjectSpace(bounds.Position),
		rotation = getYaw(view):ToObjectSpace(bounds).Rotation,
		turn = Vector2.zero,
		minScale = MIN_SIZE / longestSide,
		maxScale = MAX_SIZE / longestSide,
		rayParams = createRayParams(ignored),
		overlapParams = createOverlapParams(ignored),
	}, HeldProp)
end

function HeldProp.isHeldBy(self: HeldProp, player: Player): boolean
	return self.instance:GetAttribute(HOLDER_ATTRIBUTE) == player.UserId
end

function HeldProp.hold(self: HeldProp, player: Player): ()
	self.instance:SetAttribute(HOLDER_ATTRIBUTE, player.UserId)
	for _, descendant in self.instance:GetDescendants() do
		if descendant:IsA("WeldConstraint") then
			descendant:Destroy()
		end
	end
	for _, piece in self.pieces do
		piece.part.Anchored = true
		piece.part.CanCollide = false
	end
end

function HeldProp.release(self: HeldProp): ()
	local root = self.pieces[1].part
	for _, piece in self.pieces do
		if piece.part ~= root then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = piece.part
			weld.Parent = piece.part
		end
		piece.part.CanCollide = piece.canCollide
	end
	for _, piece in self.pieces do
		piece.part.Anchored = false
	end
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root:SetNetworkOwner(nil)
	self.instance:SetAttribute(HOLDER_ATTRIBUTE, nil)
end

function HeldProp.getPose(self: HeldProp, view: CFrame, scale: number): CFrame
	local turn = CFrame.fromOrientation(self.turn.Y, self.turn.X, 0)
	return CFrame.new(view:PointToWorldSpace(self.offset * scale)) * getYaw(view) * turn * self.rotation
end

function HeldProp.isTouching(self: HeldProp, view: CFrame, scale: number): boolean
	local pose = self:getPose(view, scale)
	return #workspace:GetPartBoundsInBox(pose, self.baseSize * scale, self.overlapParams) > 0
end

function HeldProp.findScale(self: HeldProp, view: CFrame): number
	local origin = view.Position
	local pose = self:getPose(view, 1)
	local scale = self.maxScale

	for _, point in samplePoints do
		local toPoint = pose:PointToWorldSpace(point * self.baseSize) - origin
		local hit = workspace:Raycast(origin, toPoint * scale, self.rayParams)
		if hit then
			scale = hit.Distance / toPoint.Magnitude
		end
	end
	scale *= SURFACE_GAP

	while scale >= self.minScale and self:isTouching(view, scale) do
		scale *= SHRINK_STEP
	end
	return scale
end

function HeldProp.findSmallestPose(self: HeldProp, view: CFrame): CFrame
	local pose = self:getPose(view, self.minScale)
	local start = pose.Rotation + view.Position
	local path = pose.Position - view.Position
	local hit = workspace:Blockcast(start, self.baseSize * self.minScale, path, self.rayParams)
	if hit then
		path = path.Unit * hit.Distance * SURFACE_GAP
	end
	return start + path
end

function HeldProp.update(self: HeldProp, view: CFrame): ()
	local scale = self:findScale(view)
	local pose = if scale >= self.minScale then self:getPose(view, scale) else self:findSmallestPose(view)
	scale = math.max(scale, self.minScale)

	for _, piece in self.pieces do
		piece.part.Size = piece.size * scale
		piece.part.CFrame = pose * scaleOffset(piece.offset, scale)
	end
end

return HeldProp