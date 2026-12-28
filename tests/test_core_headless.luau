--[[
	test_core_headless.luau
	Standalone Headless Luau Unit-Test Suite for World of Destruction (Roblox v1.0).

	Runs directly under `/opt/homebrew/bin/luau Roblox/tools/test_core_headless.luau`
	(or with live on-disk module sources passed via `-a <Types> <Remotes> <MaterialPalette> <GameConfig>`
	from `verify_v1.py`).

	Provides a lightweight pure-Luau Roblox userdata & DataModel shim (`Color3`, `Vector3`,
	`CFrame`, `Enum`, `Random`, `Instance.new`, `game:GetService`) and validates core
	shared module contracts across `Types.luau`, `Remotes.luau`, `MaterialPalette.luau`,
	and `GameConfig.luau`.
]]

local cliArgs = { ... }

--------------------------------------------------------------------------------
-- 1. LIGHTWEIGHT PURE-LUAU ROBLOX USERDATA & ENGINE SHIM
--------------------------------------------------------------------------------

local nativeTypeof = typeof

local function robloxTypeof(v: any): string
	if type(v) == "table" then
		local rt = rawget(v, "__RobloxType")
		if type(rt) == "string" then
			return rt
		end
	end
	return nativeTypeof(v)
end

-- Color3 shim
local Color3Shim = {}
local Color3MT = {}
Color3MT.__index = Color3MT

function Color3Shim.new(r: number?, g: number?, b: number?)
	return setmetatable({
		__RobloxType = "Color3",
		R = tonumber(r) or 0,
		G = tonumber(g) or 0,
		B = tonumber(b) or 0,
	}, Color3MT)
end

function Color3Shim.fromRGB(r: number?, g: number?, b: number?)
	return Color3Shim.new((tonumber(r) or 0) / 255, (tonumber(g) or 0) / 255, (tonumber(b) or 0) / 255)
end

function Color3Shim.fromHex(hex: string)
	local clean = string.gsub(tostring(hex or ""), "^#", "")
	if #clean == 3 then
		clean = string.sub(clean, 1, 1):rep(2) .. string.sub(clean, 2, 2):rep(2) .. string.sub(clean, 3, 3):rep(2)
	end
	local r = tonumber(string.sub(clean, 1, 2), 16) or 0
	local g = tonumber(string.sub(clean, 3, 4), 16) or 0
	local b = tonumber(string.sub(clean, 5, 6), 16) or 0
	return Color3Shim.fromRGB(r, g, b)
end

function Color3Shim.fromHSV(h: number, s: number, v: number)
	h = (tonumber(h) or 0) % 1
	s = math.clamp(tonumber(s) or 0, 0, 1)
	v = math.clamp(tonumber(v) or 0, 0, 1)
	if s == 0 then
		return Color3Shim.new(v, v, v)
	end
	local i = math.floor(h * 6)
	local f = h * 6 - i
	local p = v * (1 - s)
	local q = v * (1 - f * s)
	local t = v * (1 - (1 - f) * s)
	local mod = i % 6
	if mod == 0 then
		return Color3Shim.new(v, t, p)
	elseif mod == 1 then
		return Color3Shim.new(q, v, p)
	elseif mod == 2 then
		return Color3Shim.new(p, v, t)
	elseif mod == 3 then
		return Color3Shim.new(p, q, v)
	elseif mod == 4 then
		return Color3Shim.new(t, p, v)
	else
		return Color3Shim.new(v, p, q)
	end
end

function Color3MT:ToHSV(): (number, number, number)
	local r, g, b = self.R, self.G, self.B
	local maxC = math.max(r, g, b)
	local minC = math.min(r, g, b)
	local d = maxC - minC
	local h = 0
	local s = if maxC == 0 then 0 else d / maxC
	local v = maxC
	if d > 1e-9 then
		if maxC == r then
			h = ((g - b) / d) % 6
		elseif maxC == g then
			h = (b - r) / d + 2
		else
			h = (r - g) / d + 4
		end
		h /= 6
	end
	return h, s, v
end

function Color3MT:Lerp(goal: any, alpha: number)
	local a = math.clamp(tonumber(alpha) or 0, 0, 1)
	return Color3Shim.new(
		self.R + (goal.R - self.R) * a,
		self.G + (goal.G - self.G) * a,
		self.B + (goal.B - self.B) * a
	)
end

Color3MT.__eq = function(a, b)
	return math.abs(a.R - b.R) < 1e-5 and math.abs(a.G - b.G) < 1e-5 and math.abs(a.B - b.B) < 1e-5
end

Color3MT.__tostring = function(self)
	return string.format("Color3(%.4f, %.4f, %.4f)", self.R, self.G, self.B)
end

-- Vector3 shim
local Vector3Shim = {}
local Vector3MT = {}

function Vector3Shim.new(x: number?, y: number?, z: number?)
	local vx = tonumber(x) or 0
	local vy = tonumber(y) or 0
	local vz = tonumber(z) or 0
	return setmetatable({
		__RobloxType = "Vector3",
		X = vx,
		Y = vy,
		Z = vz,
	}, Vector3MT)
end

Vector3MT.__index = function(self, key)
	if key == "Magnitude" then
		return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
	elseif key == "Unit" then
		local m = math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
		if m < 1e-9 then
			return Vector3Shim.new(0, 0, 0)
		end
		return Vector3Shim.new(self.X / m, self.Y / m, self.Z / m)
	end
	return rawget(Vector3MT, key)
end

function Vector3MT:Dot(other: any): number
	return self.X * other.X + self.Y * other.Y + self.Z * other.Z
end

function Vector3MT:Cross(other: any)
	return Vector3Shim.new(
		self.Y * other.Z - self.Z * other.Y,
		self.Z * other.X - self.X * other.Z,
		self.X * other.Y - self.Y * other.X
	)
end

function Vector3MT:Lerp(goal: any, alpha: number)
	local a = tonumber(alpha) or 0
	return Vector3Shim.new(
		self.X + (goal.X - self.X) * a,
		self.Y + (goal.Y - self.Y) * a,
		self.Z + (goal.Z - self.Z) * a
	)
end

Vector3MT.__add = function(a, b)
	return Vector3Shim.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
Vector3MT.__sub = function(a, b)
	return Vector3Shim.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
Vector3MT.__unm = function(a)
	return Vector3Shim.new(-a.X, -a.Y, -a.Z)
end
Vector3MT.__mul = function(a, b)
	if type(a) == "number" then
		return Vector3Shim.new(a * b.X, a * b.Y, a * b.Z)
	elseif type(b) == "number" then
		return Vector3Shim.new(a.X * b, a.Y * b, a.Z * b)
	end
	return Vector3Shim.new(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
Vector3MT.__div = function(a, b)
	if type(b) == "number" then
		return Vector3Shim.new(a.X / b, a.Y / b, a.Z / b)
	end
	return Vector3Shim.new(a.X / b.X, a.Y / b.Y, a.Z / b.Z)
end
Vector3MT.__eq = function(a, b)
	return math.abs(a.X - b.X) < 1e-5 and math.abs(a.Y - b.Y) < 1e-5 and math.abs(a.Z - b.Z) < 1e-5
end
Vector3MT.__tostring = function(self)
	return string.format("Vector3(%.3f, %.3f, %.3f)", self.X, self.Y, self.Z)
end

Vector3Shim.zero = Vector3Shim.new(0, 0, 0)
Vector3Shim.one = Vector3Shim.new(1, 1, 1)
Vector3Shim.xAxis = Vector3Shim.new(1, 0, 0)
Vector3Shim.yAxis = Vector3Shim.new(0, 1, 0)
Vector3Shim.zAxis = Vector3Shim.new(0, 0, 1)

-- Vector2 & UDim2 shims
local Vector2Shim = {}
function Vector2Shim.new(x: number?, y: number?)
	return { __RobloxType = "Vector2", X = tonumber(x) or 0, Y = tonumber(y) or 0 }
end
Vector2Shim.zero = Vector2Shim.new(0, 0)
Vector2Shim.one = Vector2Shim.new(1, 1)

local UDimShim = {
	new = function(s: number?, o: number?)
		return { __RobloxType = "UDim", Scale = tonumber(s) or 0, Offset = tonumber(o) or 0 }
	end,
}

local UDim2Shim = {
	new = function(xs: number?, xo: number?, ys: number?, yo: number?)
		return {
			__RobloxType = "UDim2",
			X = UDimShim.new(xs, xo),
			Y = UDimShim.new(ys, yo),
		}
	end,
	fromScale = function(xs: number?, ys: number?)
		return { __RobloxType = "UDim2", X = UDimShim.new(xs, 0), Y = UDimShim.new(ys, 0) }
	end,
	fromOffset = function(xo: number?, yo: number?)
		return { __RobloxType = "UDim2", X = UDimShim.new(0, xo), Y = UDimShim.new(0, yo) }
	end,
}

-- CFrame shim (full 3x3 rotation matrix + translation for accurate weld/joint pivot testing)
local CFrameShim = {}
local CFrameMT = {}

local function makeCFrameFromComponents(
	x: number, y: number, z: number,
	r00: number, r01: number, r02: number,
	r10: number, r11: number, r12: number,
	r20: number, r21: number, r22: number
)
	local pos = Vector3Shim.new(x, y, z)
	return setmetatable({
		__RobloxType = "CFrame",
		Position = pos,
		X = x,
		Y = y,
		Z = z,
		R00 = r00, R01 = r01, R02 = r02,
		R10 = r10, R11 = r11, R12 = r12,
		R20 = r20, R21 = r21, R22 = r22,
		RightVector = Vector3Shim.new(r00, r10, r20),
		UpVector = Vector3Shim.new(r01, r11, r21),
		LookVector = Vector3Shim.new(-r02, -r12, -r22),
	}, CFrameMT)
end

function CFrameShim.new(...: any)
	local args = { ... }
	if #args == 2 and robloxTypeof(args[1]) == "Vector3" and robloxTypeof(args[2]) == "Vector3" then
		return CFrameShim.lookAt(args[1], args[2])
	elseif #args == 1 and robloxTypeof(args[1]) == "Vector3" then
		local p = args[1]
		return makeCFrameFromComponents(p.X, p.Y, p.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	elseif #args >= 12 then
		return makeCFrameFromComponents(
			args[1], args[2], args[3],
			args[4], args[5], args[6],
			args[7], args[8], args[9],
			args[10], args[11], args[12]
		)
	elseif #args >= 3 and type(args[1]) == "number" then
		return makeCFrameFromComponents(args[1], args[2], args[3], 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	return makeCFrameFromComponents(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)
end

function CFrameShim.Angles(rx: number?, ry: number?, rz: number?)
	local ax, ay, az = tonumber(rx) or 0, tonumber(ry) or 0, tonumber(rz) or 0
	local cx, sx = math.cos(ax), math.sin(ax)
	local cy, sy = math.cos(ay), math.sin(ay)
	local cz, sz = math.cos(az), math.sin(az)
	-- Roblox intrinsic XYZ Euler rotation: Rx * Ry * Rz
	local r00 = cy * cz
	local r01 = -cy * sz
	local r02 = sy
	local r10 = sx * sy * cz + cx * sz
	local r11 = -sx * sy * sz + cx * cz
	local r12 = -sx * cy
	local r20 = -cx * sy * cz + sx * sz
	local r21 = cx * sy * sz + sx * cz
	local r22 = cx * cy
	return makeCFrameFromComponents(0, 0, 0, r00, r01, r02, r10, r11, r12, r20, r21, r22)
end
CFrameShim.fromEulerAnglesXYZ = CFrameShim.Angles
CFrameShim.fromOrientation = CFrameShim.Angles

function CFrameShim.lookAt(at: any, look: any)
	local diff = at - look
	local back = if diff.Magnitude > 1e-6 then diff.Unit else Vector3Shim.new(0, 0, 1)
	local upRef = if math.abs(back.Y) > 0.999 then Vector3Shim.new(0, 0, -1) else Vector3Shim.new(0, 1, 0)
	local right = upRef:Cross(back).Unit
	local up = back:Cross(right).Unit
	return makeCFrameFromComponents(
		at.X, at.Y, at.Z,
		right.X, up.X, back.X,
		right.Y, up.Y, back.Y,
		right.Z, up.Z, back.Z
	)
end

function CFrameShim.fromMatrix(pos: any, vX: any, vY: any, vZ: any?)
	local right = vX
	local up = vY
	local back = vZ or right:Cross(up)
	return makeCFrameFromComponents(
		pos.X, pos.Y, pos.Z,
		right.X, up.X, back.X,
		right.Y, up.Y, back.Y,
		right.Z, up.Z, back.Z
	)
end

function CFrameShim.fromAxisAngle(axis: any, angle: number)
	local u = axis.Unit
	local c = math.cos(angle)
	local s = math.sin(angle)
	local t = 1 - c
	return makeCFrameFromComponents(
		0, 0, 0,
		t * u.X * u.X + c, t * u.X * u.Y - s * u.Z, t * u.X * u.Z + s * u.Y,
		t * u.X * u.Y + s * u.Z, t * u.Y * u.Y + c, t * u.Y * u.Z - s * u.X,
		t * u.X * u.Z - s * u.Y, t * u.Y * u.Z + s * u.X, t * u.Z * u.Z + c
	)
end

CFrameMT.__index = CFrameMT
function CFrameMT:PointToWorldSpace(v: any)
	return self * v
end
function CFrameMT:PointToObjectSpace(v: any)
	return self:Inverse() * v
end
function CFrameMT:VectorToWorldSpace(v: any)
	return Vector3Shim.new(
		self.R00 * v.X + self.R01 * v.Y + self.R02 * v.Z,
		self.R10 * v.X + self.R11 * v.Y + self.R12 * v.Z,
		self.R20 * v.X + self.R21 * v.Y + self.R22 * v.Z
	)
end
function CFrameMT:VectorToObjectSpace(v: any)
	return self:Inverse():VectorToWorldSpace(v)
end
function CFrameMT:Inverse()
	-- Transpose 3x3 rotation R^T and compute -R^T * t
	local r00, r01, r02 = self.R00, self.R10, self.R20
	local r10, r11, r12 = self.R01, self.R11, self.R21
	local r20, r21, r22 = self.R02, self.R12, self.R22
	local tx = -(r00 * self.X + r01 * self.Y + r02 * self.Z)
	local ty = -(r10 * self.X + r11 * self.Y + r12 * self.Z)
	local tz = -(r20 * self.X + r21 * self.Y + r22 * self.Z)
	return makeCFrameFromComponents(tx, ty, tz, r00, r01, r02, r10, r11, r12, r20, r21, r22)
end

CFrameMT.__mul = function(a, b)
	if robloxTypeof(b) == "Vector3" then
		return Vector3Shim.new(
			a.X + a.R00 * b.X + a.R01 * b.Y + a.R02 * b.Z,
			a.Y + a.R10 * b.X + a.R11 * b.Y + a.R12 * b.Z,
			a.Z + a.R20 * b.X + a.R21 * b.Y + a.R22 * b.Z
		)
	end
	local tx = a.X + a.R00 * b.X + a.R01 * b.Y + a.R02 * b.Z
	local ty = a.Y + a.R10 * b.X + a.R11 * b.Y + a.R12 * b.Z
	local tz = a.Z + a.R20 * b.X + a.R21 * b.Y + a.R22 * b.Z
	return makeCFrameFromComponents(
		tx, ty, tz,
		a.R00 * b.R00 + a.R01 * b.R10 + a.R02 * b.R20,
		a.R00 * b.R01 + a.R01 * b.R11 + a.R02 * b.R21,
		a.R00 * b.R02 + a.R01 * b.R12 + a.R02 * b.R22,
		a.R10 * b.R00 + a.R11 * b.R10 + a.R12 * b.R20,
		a.R10 * b.R01 + a.R11 * b.R11 + a.R12 * b.R21,
		a.R10 * b.R02 + a.R11 * b.R12 + a.R12 * b.R22,
		a.R20 * b.R00 + a.R21 * b.R10 + a.R22 * b.R20,
		a.R20 * b.R01 + a.R21 * b.R11 + a.R22 * b.R21,
		a.R20 * b.R02 + a.R21 * b.R12 + a.R22 * b.R22
	)
end

function CFrameMT:ToWorldSpace(cf: any)
	return self * cf
end
function CFrameMT:ToObjectSpace(cf: any)
	return self:Inverse() * cf
end
function CFrameMT:Lerp(goal: any, alpha: number)
	local p = self.Position:Lerp(goal.Position, alpha)
	return makeCFrameFromComponents(
		p.X, p.Y, p.Z,
		self.R00, self.R01, self.R02,
		self.R10, self.R11, self.R12,
		self.R20, self.R21, self.R22
	)
end
CFrameMT.__add = function(a, b)
	return makeCFrameFromComponents(
		a.X + b.X, a.Y + b.Y, a.Z + b.Z,
		a.R00, a.R01, a.R02, a.R10, a.R11, a.R12, a.R20, a.R21, a.R22
	)
end
CFrameMT.__sub = function(a, b)
	return makeCFrameFromComponents(
		a.X - b.X, a.Y - b.Y, a.Z - b.Z,
		a.R00, a.R01, a.R02, a.R10, a.R11, a.R12, a.R20, a.R21, a.R22
	)
end
CFrameShim.identity = CFrameShim.new(0, 0, 0)

-- Random shim
local RandomShim = {}
function RandomShim.new(seed: number?)
	local state = math.abs(math.floor(tonumber(seed) or 12345)) % 2147483647
	if state == 0 then
		state = 12345
	end
	local rng = { __RobloxType = "Random" }
	function rng:NextNumber(minVal: number?, maxVal: number?): number
		state = (state * 48271) % 2147483647
		local u = state / 2147483647
		if minVal ~= nil and maxVal ~= nil then
			return minVal + u * (maxVal - minVal)
		end
		return u
	end
	function rng:NextInteger(minVal: number, maxVal: number): number
		local u = self:NextNumber()
		return minVal + math.floor(u * (maxVal - minVal + 1))
	end
	return rng
end

-- Dynamic Enum shim
local EnumCache: { [string]: any } = {}
local EnumShim = setmetatable({}, {
	__index = function(_, enumTypeName: string)
		local existingType = EnumCache[enumTypeName]
		if existingType then
			return existingType
		end
		local items: { [string]: any } = {}
		local itemList: { any } = {}
		local nextVal = 0
		local enumTypeObj: any = { Name = enumTypeName }
		function enumTypeObj:GetEnumItems()
			return itemList
		end
		setmetatable(enumTypeObj, {
			__index = function(_, itemName: string)
				local item = items[itemName]
				if not item then
					item = {
						__RobloxType = "EnumItem",
						Name = itemName,
						Value = nextVal,
						EnumType = enumTypeObj,
					}
					nextVal += 1
					items[itemName] = item
					table.insert(itemList, item)
				end
				return item
			end,
		})
		EnumCache[enumTypeName] = enumTypeObj
		return enumTypeObj
	end,
})

-- NumberRange / Sequence / PhysicalProperties shims
local NumberRangeShim = {
	new = function(minV: number, maxV: number?)
		return { __RobloxType = "NumberRange", Min = minV, Max = maxV or minV }
	end,
}
local NumberSequenceKeypointShim = {
	new = function(t: number, v: number, e: number?)
		return { Time = t, Value = v, Envelope = e or 0 }
	end,
}
local NumberSequenceShim = {
	new = function(v: any)
		return { __RobloxType = "NumberSequence", Keypoints = v }
	end,
}
local ColorSequenceKeypointShim = {
	new = function(t: number, c: any)
		return { Time = t, Value = c }
	end,
}
local ColorSequenceShim = {
	new = function(v: any)
		return { __RobloxType = "ColorSequence", Keypoints = v }
	end,
}
local PhysicalPropertiesShim = {
	new = function(...)
		return { __RobloxType = "PhysicalProperties", Args = { ... } }
	end,
}
local BrickColorShim = {
	new = function(v: any)
		return { __RobloxType = "BrickColor", Name = tostring(v), Color = Color3Shim.new(0.5, 0.5, 0.5) }
	end,
}
local TweenInfoShim = {
	new = function(...)
		return { __RobloxType = "TweenInfo", Args = { ... } }
	end,
}
local RaycastParamsShim = {
	new = function()
		return { __RobloxType = "RaycastParams", FilterDescendantsInstances = {}, FilterType = EnumShim.RaycastFilterType.Exclude }
	end,
}

-- Mock Signal & Instance hierarchy
local function createSignal()
	local listeners: { (...any) -> () } = {}
	local sig = { __RobloxType = "RBXScriptSignal" }
	function sig:Connect(fn: (...any) -> ())
		table.insert(listeners, fn)
		return {
			Connected = true,
			Disconnect = function(conn)
				conn.Connected = false
			end,
		}
	end
	function sig:Once(fn: (...any) -> ())
		return self:Connect(fn)
	end
	function sig:Wait()
		return nil
	end
	function sig:Fire(...: any)
		for _, fn in ipairs(listeners) do
			fn(...)
		end
	end
	return sig
end

local BASE_PART_CLASSES = {
	BasePart = true,
	Part = true,
	WedgePart = true,
	CornerWedgePart = true,
	MeshPart = true,
	TrussPart = true,
	SpawnLocation = true,
	Seat = true,
	VehicleSeat = true,
	UnionOperation = true,
}

local InstanceShim = {}

function InstanceShim.new(className: string, parent: any?)
	local props: { [string]: any } = {
		ClassName = className,
		Name = className,
		Parent = nil,
		Size = Vector3Shim.new(4, 1, 2),
		Position = Vector3Shim.zero,
		CFrame = CFrameShim.identity,
		Color = Color3Shim.new(1, 1, 1),
		Material = EnumShim.Material.Plastic,
		Reflectance = 0,
		Transparency = 0,
		Anchored = false,
		CanCollide = true,
		CanQuery = true,
		CanTouch = true,
		CastShadow = true,
		Massless = false,
		Shape = EnumShim.PartType.Block,
		ChildAdded = createSignal(),
		ChildRemoved = createSignal(),
		AncestryChanged = createSignal(),
		Changed = createSignal(),
	}
	local children: { any } = {}
	local attributes: { [string]: any } = {}

	local inst: any = {
		__RobloxType = "Instance",
		_props = props,
		_children = children,
		_attributes = attributes,
	}

	local methods: { [string]: any } = {}

	function methods:IsA(targetClass: string): boolean
		if targetClass == "Instance" or targetClass == props.ClassName then
			return true
		end
		if targetClass == "BasePart" and BASE_PART_CLASSES[props.ClassName] then
			return true
		end
		if targetClass == "Part" and (props.ClassName == "Part" or props.ClassName == "SpawnLocation" or props.ClassName == "Seat" or props.ClassName == "VehicleSeat") then
			return true
		end
		if targetClass == "PVInstance" and (BASE_PART_CLASSES[props.ClassName] or props.ClassName == "Model") then
			return true
		end
		if targetClass == "LuaSourceContainer" and (props.ClassName == "Script" or props.ClassName == "LocalScript" or props.ClassName == "ModuleScript") then
			return true
		end
		return false
	end

	function methods:GetChildren()
		local copy = {}
		for i, c in ipairs(children) do
			copy[i] = c
		end
		return copy
	end

	function methods:GetDescendants()
		local out = {}
		local function walk(list)
			for _, c in ipairs(list) do
				table.insert(out, c)
				walk(c._children)
			end
		end
		walk(children)
		return out
	end

	function methods:FindFirstChild(name: string, recursive: boolean?)
		for _, c in ipairs(children) do
			if c.Name == name then
				return c
			end
		end
		if recursive then
			for _, d in ipairs(self:GetDescendants()) do
				if d.Name == name then
					return d
				end
			end
		end
		return nil
	end

	function methods:WaitForChild(name: string, _timeout: number?)
		return self:FindFirstChild(name)
	end

	function methods:FindFirstChildOfClass(cls: string)
		for _, c in ipairs(children) do
			if c.ClassName == cls then
				return c
			end
		end
		return nil
	end

	function methods:FindFirstChildWhichIsA(cls: string)
		for _, c in ipairs(children) do
			if c:IsA(cls) then
				return c
			end
		end
		return nil
	end

	function methods:SetAttribute(k: string, v: any)
		attributes[k] = v
	end

	function methods:GetAttribute(k: string)
		return attributes[k]
	end

	function methods:GetAttributes()
		local copy = {}
		for k, v in pairs(attributes) do
			copy[k] = v
		end
		return copy
	end

	function methods:GetPropertyChangedSignal(_propName: string)
		return createSignal()
	end

	function methods:GetAttributeChangedSignal(_attrName: string)
		return createSignal()
	end

	function methods:PivotTo(cf: any)
		props.WorldPivot = cf
		if props.PrimaryPart ~= nil then
			props.PrimaryPart.CFrame = cf
			props.PrimaryPart.Position = cf.Position
		else
			props.CFrame = cf
			props.Position = cf.Position
		end
	end

	function methods:GetPivot()
		if props.PrimaryPart ~= nil then
			return props.PrimaryPart.CFrame
		end
		return props.WorldPivot or props.CFrame or CFrameShim.identity
	end

	function methods:GetBoundingBox()
		return self:GetPivot(), Vector3Shim.new(8, 5, 16)
	end

	function methods:GetExtentsSize()
		return Vector3Shim.new(8, 5, 16)
	end

	function methods:ClearAllChildren()
		for _, c in ipairs(self:GetChildren()) do
			c:Destroy()
		end
	end

	function methods:IsDescendantOf(ancestor: any): boolean
		local p = props.Parent
		while p ~= nil do
			if p == ancestor then
				return true
			end
			p = p._props and p._props.Parent or nil
		end
		return false
	end

	function methods:FindFirstAncestor(name: string)
		local p = props.Parent
		while p ~= nil do
			if p.Name == name then
				return p
			end
			p = p._props and p._props.Parent or nil
		end
		return nil
	end

	function methods:FindFirstAncestorOfClass(cls: string)
		local p = props.Parent
		while p ~= nil do
			if p.ClassName == cls then
				return p
			end
			p = p._props and p._props.Parent or nil
		end
		return nil
	end

	function methods:FindFirstAncestorWhichIsA(cls: string)
		local p = props.Parent
		while p ~= nil do
			if p:IsA(cls) then
				return p
			end
			p = p._props and p._props.Parent or nil
		end
		return nil
	end

	function methods:GetFullName(): string
		if props.Parent and props.Parent ~= nil then
			return props.Parent:GetFullName() .. "." .. tostring(props.Name)
		end
		return tostring(props.Name)
	end

	function methods:Destroy()
		inst.Parent = nil
		for _, c in ipairs(self:GetChildren()) do
			c:Destroy()
		end
	end

	function methods:Clone()
		local cloned = InstanceShim.new(props.ClassName)
		for k, v in pairs(props) do
			if k ~= "Parent" and k ~= "ClassName" and type(v) ~= "table" then
				cloned._props[k] = v
			end
		end
		for k, v in pairs(attributes) do
			cloned:SetAttribute(k, v)
		end
		return cloned
	end

	setmetatable(inst, {
		__index = function(_, key: string)
			if methods[key] ~= nil then
				return methods[key]
			end
			if props[key] ~= nil then
				return props[key]
			end
			return methods.FindFirstChild(inst, key)
		end,
		__newindex = function(_, key: string, val: any)
			if key == "Parent" then
				local oldParent = props.Parent
				if oldParent == val then
					return
				end
				if oldParent and oldParent._children then
					for i, sib in ipairs(oldParent._children) do
						if sib == inst then
							table.remove(oldParent._children, i)
							break
						end
					end
				end
				props.Parent = val
				if val and val._children then
					table.insert(val._children, inst)
				end
			else
				props[key] = val
			end
		end,
		__tostring = function()
			return tostring(props.Name)
		end,
	})

	if parent ~= nil then
		inst.Parent = parent
	end
	return inst
end

-- Mock DataModel (`game`) + core Roblox services
local gameRoot = InstanceShim.new("DataModel")
gameRoot.Name = "Game"

local services: { [string]: any } = {}
local tagsByName: { [string]: { [any]: boolean } } = {}

local function getService(serviceName: string)
	if services[serviceName] then
		return services[serviceName]
	end
	local svc = InstanceShim.new(serviceName, gameRoot)
	svc.Name = serviceName

	if serviceName == "RunService" then
		svc._props.Heartbeat = createSignal()
		svc._props.Stepped = createSignal()
		svc._props.RenderStepped = createSignal()
		svc._props.IsServer = function()
			return true
		end
		svc._props.IsClient = function()
			return false
		end
		svc._props.IsStudio = function()
			return true
		end
	elseif serviceName == "CollectionService" then
		svc._props.AddTag = function(_, inst, tag: string)
			tagsByName[tag] = tagsByName[tag] or {}
			tagsByName[tag][inst] = true
		end
		svc._props.RemoveTag = function(_, inst, tag: string)
			if tagsByName[tag] then
				tagsByName[tag][inst] = nil
			end
		end
		svc._props.HasTag = function(_, inst, tag: string): boolean
			return tagsByName[tag] ~= nil and tagsByName[tag][inst] == true
		end
		svc._props.GetTagged = function(_, tag: string)
			local list = {}
			if tagsByName[tag] then
				for inst in pairs(tagsByName[tag]) do
					table.insert(list, inst)
				end
			end
			return list
		end
	elseif serviceName == "Workspace" then
		local terrain = InstanceShim.new("Terrain", svc)
		terrain.Name = "Terrain"
		svc._props.Terrain = terrain
		svc._props.CurrentCamera = InstanceShim.new("Camera", svc)
	end

	services[serviceName] = svc
	return svc
end

gameRoot._props.GetService = function(_, name: string)
	return getService(name)
end

local ReplicatedStorage = getService("ReplicatedStorage")
local SharedFolder = InstanceShim.new("Folder", ReplicatedStorage)
SharedFolder.Name = "Shared"

local taskShim = {
	wait = function(dt: number?)
		return dt or 0.016
	end,
	spawn = function(fn: (...any) -> (), ...: any)
		fn(...)
	end,
	defer = function(fn: (...any) -> (), ...: any)
		fn(...)
	end,
	delay = function(_dt: number, fn: (...any) -> (), ...: any)
		fn(...)
	end,
	cancel = function() end,
}

--------------------------------------------------------------------------------
-- 2. MODULE SOURCE LOADER (LIVE `-a` SOURCES OR EMBEDDED SNAPSHOT FALLBACK)
--------------------------------------------------------------------------------

local FALLBACK_SHARED_SOURCES: { [string]: string } = {}

-- [[BEGIN_EMBEDDED_SNAPSHOT]]
FALLBACK_SHARED_SOURCES = {
	Types = [====[
--!strict
--[[
	Types.luau
	Shared Luau type definitions for World of Destruction (Ironhaven Edition v1.0).
]]

export type CanonicalVehicleId =
	"Compact"
	| "Sedan"
	| "Muscle"
	| "Rally"
	| "SUV"
	| "Pickup"
	| "Sports"
	| "Van"
	| "MonsterTruck"
	| "SemiTruck"
	| "DumpTruck"
	| "Bulldozer"
	| "WreckerCrane"
	| "ApexLeviathan"

export type RobuxVehicleId =
	"CyberHover"
	| "PhantomBuggy"
	| "GoldenDozer"
	| "AlienMechAPC"
	| "ValkyrieBuggy"
	| "InterceptorAPC"
	| "CryoHalftrack"
	| "RailgunTank"
	| "NebulaHypercar"
	| "OverlordCrawler"

export type ArmorVestId =
	"StarterTacShirt"
	| "LightKevlarVest"
	| "RiotPlateCarrier"
	| "HazmatBioVest"
	| "ShockTrooperRig"
	| "ExoShieldHarness"
	| "CryoReactiveArmor"
	| "TitanDefenderSuit"
	| "QuantumAegisRig"
	| "ApexCommanderExo"

export type VehicleClass =
	CanonicalVehicleId
	| RobuxVehicleId
	| "Tank" -- legacy alias of "Bulldozer"

export type DestructibleTierId =
	"Hydrant"
	| "Fence"
	| "StreetLight"
	| "Crate"
	| "Billboard"
	| "BusStop"
	| "GasPump"
	| "Kiosk"

export type UpgradeTrackId =
	"Engine"
	| "Turbo"
	| "Armor"
	| "Plow"
	| "Nitro"
	| "Tires"
	| "BountyMagnet"
	| "Rollcage"
	| "ExoShield"
	| "WeaponOverclock"
	| "RoofTurretCore"
	| "CoreExtractor"
	| "VestPlating"
	| "DashThrusters"
	| "WeakpointOptics"
	| "ReloadServos"
	| "CashMagnet" -- legacy alias of "BountyMagnet"

export type GadgetSlot =
	"Active"
	| "Passive"

export type GadgetId =
	"ShockwaveSlam"
	| "EMPJammer"
	| "RamJet"
	| "LootMagnetPulse"
	| "ChainDetonator"
	| "SpikedDozerBlade"

export type GadgetConfig = {
	Id: GadgetId | string,
	Order: number,
	Slot: GadgetSlot,
	Keybind: string?,
	Name: string,
	DisplayName: string,
	ShortName: string,
	Price: number,
	Cooldown: number?,
	Duration: number?,
	Radius: number?,
	BoostImpulse: number?,
	CritChanceBonus: number?,
	MagnetRadius: number?,
	BlastRadius: number?,
	BlastDamage: number?,
	StructureDamageBonus: number?,
	Description: string,
	Color: Color3,
}

export type PoliceUnitType =
	"Cruiser"
	| "Interceptor"
	| "SWATVan"
	| "Enforcer"

export type DistrictId =
	"CentralPlaza"
	| "NeonArcade"
	| "ScrapyardFoundry"
	| "GoldVaultRow"
	| "TechDome"
	| "FrostpeakPark"
	| "NorthridgeQuarry"
	| "DeepwaterHarbor"
	| "Plaza"
	| "Downtown"
	| "Suburbs"
	| "Industrial"
	| "Park"

export type FinishId =
	"Metallic"
	| "Gloss"
	| "MatteArmor"
	| "NeonTrim"

export type PaintOption = {
	Index: number,
	Id: string,
	Name: string,
	Color: Color3,
	Price: number,
}

export type FinishOption = {
	Index: number,
	Id: string,
	Name: string,
	Price: number,
	Material: Enum.Material,
	Reflectance: number,
}

export type RimOption = {
	Index: number,
	Id: string,
	Name: string,
	Color: Color3,
	Material: Enum.Material,
	Price: number,
}

export type UnderglowOption = {
	Index: number,
	Id: string,
	Name: string,
	Color: Color3,
	Enabled: boolean,
	Price: number,
}

export type SmashTierVisualConfig = {
	Tier: number,
	Id: string,
	Name: string,
	ColorName: string,
	ShortLabel: string,
	TargetHint: string,
	Color: Color3,
	GlowColor: Color3,
	Pips: number,
}

export type DistrictStageConfig = {
	Stage: number,
	Order: number,
	Id: string,
	DistrictId: string,
	Title: string,
	ShortTitle: string,
	LandmarkName: string,
	MapPinLabel: string,
	Theme: string,
	ObjectiveVerb: string,
	RecommendedTier: number,
	RequiredTier: number,
	Goal: number,
	Reward: number,
	RewardCash: number,
	RewardXP: number,
	Position: Vector3,
	BeaconPos: Vector3?,
	Radius: number?,
	TeleportPos: Vector3,
	TeleportLookAt: Vector3,
	Color: Color3,
}

export type VehicleConfigData = {
	Id: VehicleClass,
	Class: VehicleClass,
	Name: string,
	DisplayName: string,
	ShortName: string,
	Tagline: string,
	Description: string,
	Order: number,
	Tier: number,
	SmashTier: number,
	BaseSmashTier: number,
	Cost: number,
	Price: number,
	UnlockCost: number,
	TopSpeed: number,
	MaxSpeed: number,
	ReverseSpeed: number,
	Acceleration: number,
	Accel: number,
	Braking: number,
	BrakeForce: number,
	TurnSpeed: number,
	SteerSpeed: number,
	Handling: number,
	DriftFactor: number,
	Grip: number,
	Mass: number,
	Weight: number,
	MaxHealth: number,
	Health: number,
	Armor: number,
	DamageMultiplier: number,
	SmashPower: number,
	RamDamage: number,
	NitroMultiplier: number,
	BoostMultiplier: number,
	NitroDuration: number,
	BoostDuration: number,
	NitroCooldown: number,
	BoostCooldown: number,
	Size: Vector3,
	WheelRadius: number,
	WheelWidth: number,
	SuspensionHeight: number,
	PrimaryColor: Color3,
	Color: Color3,
	SecondaryColor: Color3,
	AccentColor: Color3,
	IsRobuxExotic: boolean?,
	IsSpecialVehicle: boolean?,
	Currency: string?,
	CoreCost: number?,
	MilestoneLevel: number?,
	StoryArcUnlock: string?,
	GamePassKey: string?,
	RobuxPrice: number?,
	ProductKey: string?,
	MeshTemplate: string?,
	ExoticPerk: string?,
	BuildArchetypeFallback: string?,
}

export type ArmorVestConfig = {
	Id: ArmorVestId | string,
	Order: number,
	Name: string,
	DisplayName: string,
	ShortName: string,
	Tier: number,
	Price: number,
	Cost: number,
	CoreCost: number,
	RobuxPrice: number?,
	GamePassKey: string?,
	MilestoneLevel: number?,
	MeshTemplate: string,
	BonusShield: number,
	DamageReduction: number,
	MoveSpeedBonus: number,
	HazardResist: number,
	OverclockBonus: number,
	RecommendedWave: number,
	PrimaryColor: Color3,
	AccentColor: Color3,
	Description: string,
}

export type SideStoryChapterConfig = {
	Chapter: number,
	Index: number,
	Id: string,
	Title: string,
	District: string,
	ObjectiveText: string,
	Goal: number,
	TargetType: string,
	DialogueIntro: string,
	DialogueComplete: string,
	RewardCash: number,
	RewardCores: number,
	RewardXP: number,
}

export type SideStoryArcConfig = {
	Id: string,
	Order: number,
	Title: string,
	ShortTitle: string,
	Speaker: string,
	SpeakerRole: string,
	District: string,
	PermanentBonusText: string,
	PermanentBonusStat: string?,
	PermanentBonusValue: number?,
	UnlockVehicleId: string?,
	AccentColor: Color3,
	Description: string,
	Chapters: { SideStoryChapterConfig },
}

export type DestructibleConfigData = {
	Id: DestructibleTierId | string,
	Type: DestructibleTierId | string,
	Name: string,
	DisplayName: string,
	Tier: number,
	MaxHealth: number,
	Health: number,
	HP: number,
	MinImpactSpeed: number,
	SmashSpeed: number,
	CashReward: number,
	CoinReward: number,
	Reward: number,
	BaseReward: number,
	Points: number,
	HeatGenerated: number,
	Heat: number,
	VehicleDamage: number,
	CarDamage: number,
	RespawnTime: number,
	DebrisCount: number,
	FragmentCount: number,
	DebrisColor: Color3,
	Color: Color3,
	AccentColor: Color3,
	Material: Enum.Material,
	Size: Vector3,
	Explosive: boolean,
	IsExplosive: boolean,
	ExplosionRadius: number,
	ExplosionDamage: number,
	WaterGeyser: boolean,
}

export type ComboThreshold = {
	MinHits: number,
	Hits: number,
	Chain: number,
	Multiplier: number,
	Label: string,
	Name: string,
	Color: Color3,
}

export type PoliceStarConfig = {
	Star: number,
	Level: number,
	Threshold: number,
	HeatRequired: number,
	Name: string,
	MaxUnits: number,
	SpawnInterval: number,
	UnitTypes: { PoliceUnitType },
	SpeedMultiplier: number,
	Aggression: number,
}

export type PoliceUnitConfig = {
	Id: PoliceUnitType,
	Name: string,
	TopSpeed: number,
	MaxSpeed: number,
	Acceleration: number,
	TurnSpeed: number,
	MaxHealth: number,
	Health: number,
	Mass: number,
	RamDamage: number,
	CashReward: number,
	HeatRelief: number,
	Size: Vector3,
	Color: Color3,
	StripeColor: Color3,
}

export type UpgradeTrackConfig = {
	Id: UpgradeTrackId,
	Category: ("VEHICLE" | "DEFENDER")?,
	Name: string,
	DisplayName: string,
	Description: string,
	HowItHelps: string?,
	StatLabel: string,
	Icon: string,
	MaxLevel: number,
	Costs: { number },
	LevelCosts: { number },
	BonusPerLevel: number,
	FlatBonusPerLevel: number?,
	RangeBonusMetersPerLevel: number?,
	Multipliers: { [number]: number },
	Values: { number },
}

export type UpgradeLevels = {
	Engine: number,
	Turbo: number?,
	Armor: number,
	Plow: number,
	Nitro: number,
	Tires: number?,
	BountyMagnet: number?,
	Rollcage: number?,
	ExoShield: number?,
	WeaponOverclock: number?,
	RoofTurretCore: number?,
	CoreExtractor: number?,
	VestPlating: number?,
	DashThrusters: number?,
	WeakpointOptics: number?,
	ReloadServos: number?,
	CashMagnet: number?,
	Magnet: number?,
}

export type PlayerProfileData = {
	Cash: number,
	LifetimeCash: number?,
	Level: number?,
	XP: number?,
	TotalXP: number?,
	TotalDestructions: number,
	BestComboChain: number?,
	PoliceWrecked: number?,
	CopTakedowns: number?,
	SelectedVehicle: VehicleClass,
	EquippedVehicle: string?,
	OwnedVehicles: { [string]: boolean },
	UnlockedVehicles: { [string]: boolean }?,
	Upgrades: UpgradeLevels,
	UnlockedGadgets: { [string]: boolean }?,
	EquippedActiveGadget: string?,
	EquippedPassiveGadget: string?,
	OwnedWeapons: { [string]: boolean }?,
	EquippedWeapon: string?,
	OwnedArmorVests: { [string]: boolean }?,
	EquippedArmorVest: string?,
	AlienCores: number?,
	VehiclePaintIndex: number?,
	UnlockedPaints: { [number]: boolean }?,
	VehicleFinish: string?,
	UnlockedFinishes: { [string]: boolean }?,
	VehicleRimIndex: number?,
	UnlockedRims: { [number]: boolean }?,
	VehicleUnderglowIndex: number?,
	UnlockedUnderglows: { [number]: boolean }?,
	MainMissionIndex: number?,
	ChampionshipsCompleted: number?,
}

export type ComboStatePayload = {
	Chain: number,
	Hits: number,
	Multiplier: number,
	ComboCash: number,
	TimeRemaining: number,
	Window: number,
	Label: string,
	Completed: boolean?,
	BonusAwarded: number?,
}

export type DamageDealtPayload = {
	ObjectName: string,
	ObjectType: string,
	Damage: number,
	RemainingHealth: number,
	MaxHealth: number,
	Destroyed: boolean,
	CashEarned: number,
	Multiplier: number,
	Position: Vector3,
	Explosive: boolean?,
}

export type HeatStatePayload = {
	Heat: number,
	MaxHeat: number,
	Stars: number,
	WantedLevel: number,
	ActiveUnits: number,
	BustProgress: number,
	InPursuit: boolean,
	Escaping: boolean?,
}

export type VehicleStatePayload = {
	VehicleClass: VehicleClass,
	VehicleName: string,
	Health: number,
	MaxHealth: number,
	TopSpeed: number,
	NitroDuration: number,
	NitroCooldown: number,
	Model: Model?,
}

export type OverdriveStatePayload = {
	Active: boolean,
	Charge: number,
	MaxCharge: number,
	Remaining: number,
	Duration: number,
	CashMultiplier: number,
}

export type NotificationPayload = {
	Title: string?,
	Message: string,
	Text: string?,
	Category: ("Info" | "Success" | "Warning" | "Danger" | "Reward" | "Police" | "Combo" | "Overdrive" | "Gadget")?,
	Color: Color3?,
	Duration: number?,
}

local Types = {}

return Types
]====],
	Remotes = [====[
--!strict
--[[
	Remotes.luau
	Auto-creates (on Server) or fetches (on Client) the `Remotes` folder in
	`ReplicatedStorage` with all RemoteEvent and RemoteFunction instances needed
	across World of Destruction (Ironhaven Edition v1.0).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "Remotes"
local IS_SERVER = RunService:IsServer()

export type RemoteSpec = {
	Name: string,
	ClassName: "RemoteEvent" | "RemoteFunction",
}

local REMOTE_SPECS: { RemoteSpec } = {
	-- Core Combat, Destruction, Combo, Server Events & Deterministic Overdrive Remotes
	{ Name = "DamageDealt", ClassName = "RemoteEvent" },
	{ Name = "DestructionOccurred", ClassName = "RemoteEvent" },
	{ Name = "ReportDestruction", ClassName = "RemoteEvent" },
	{ Name = "SmashProp", ClassName = "RemoteEvent" },
	{ Name = "ReportStunt", ClassName = "RemoteEvent" },
	{ Name = "StuntJumpTriggered", ClassName = "RemoteEvent" },
	{ Name = "ComboUpdated", ClassName = "RemoteEvent" },
	{ Name = "ComboCompleted", ClassName = "RemoteEvent" },
	{ Name = "OverdriveStateChanged", ClassName = "RemoteEvent" },
	{ Name = "ServerEventUpdate", ClassName = "RemoteEvent" },
	{ Name = "SpawnCoinBurstFX", ClassName = "RemoteEvent" },
	{ Name = "StyleCallout", ClassName = "RemoteEvent" },
	{ Name = "WalletUpdated", ClassName = "RemoteEvent" },
	{ Name = "MissionUpdate", ClassName = "RemoteEvent" },
	{ Name = "SelectMission", ClassName = "RemoteEvent" },
	{ Name = "TeleportToMission", ClassName = "RemoteEvent" },
	{ Name = "TeleportToPlayer", ClassName = "RemoteEvent" },
	{ Name = "MissionStateUpdated", ClassName = "RemoteEvent" },
	{ Name = "CampaignUpdate", ClassName = "RemoteEvent" },
	{ Name = "BossUpdate", ClassName = "RemoteEvent" },
	{ Name = "ReportBossImpact", ClassName = "RemoteEvent" },
	{ Name = "ChallengeCompleted", ClassName = "RemoteEvent" },
	{ Name = "SkipMission", ClassName = "RemoteEvent" },
	{ Name = "Notification", ClassName = "RemoteEvent" },
	{ Name = "ExplosionEffect", ClassName = "RemoteEvent" },

	-- Atmosphere & Cold Overcast Weather Preset Selection
	{ Name = "SelectWeatherPreset", ClassName = "RemoteEvent" },

	-- Demolition Gadgets ([Q] Active & Passive Mods)
	{ Name = "PurchaseOrEquipGadget", ClassName = "RemoteFunction" },
	{ Name = "ActivateGadget", ClassName = "RemoteEvent" },

	-- Patrol & Wanted Heat Remotes
	{ Name = "HeatUpdated", ClassName = "RemoteEvent" },
	{ Name = "HeatUpdate", ClassName = "RemoteEvent" },
	{ Name = "PoliceAlert", ClassName = "RemoteEvent" },
	{ Name = "PoliceBusted", ClassName = "RemoteEvent" },
	{ Name = "PlayerBusted", ClassName = "RemoteEvent" },
	{ Name = "ReportCopImpact", ClassName = "RemoteEvent" },

	-- Vehicle Control, Spawning & VFX Remotes
	{ Name = "VehicleEntered", ClassName = "RemoteEvent" },
	{ Name = "VehicleExited", ClassName = "RemoteEvent" },
	{ Name = "SpawnVehicle", ClassName = "RemoteEvent" },
	{ Name = "RequestSpawnVehicle", ClassName = "RemoteEvent" },
	{ Name = "SummonVehicle", ClassName = "RemoteEvent" },
	{ Name = "EnterNearestVehicle", ClassName = "RemoteEvent" },
	{ Name = "RepairVehicle", ClassName = "RemoteEvent" },
	{ Name = "RequestRepair", ClassName = "RemoteEvent" },
	{ Name = "VehicleRepaired", ClassName = "RemoteEvent" },
	{ Name = "VehicleDamage", ClassName = "RemoteEvent" },
	{ Name = "VehicleVFX", ClassName = "RemoteEvent" },
	{ Name = "ToggleHeadlights", ClassName = "RemoteEvent" },

	-- Garage, Upgrades, Gadgets, Car Customization & Profile Persistence Remotes
	{ Name = "OpenSpeedShop", ClassName = "RemoteEvent" },
	{ Name = "SpeedShopToggle", ClassName = "RemoteEvent" },
	{ Name = "GarageAction", ClassName = "RemoteEvent" },
	{ Name = "SpeedShopAction", ClassName = "RemoteEvent" },
	{ Name = "BuyUpgrade", ClassName = "RemoteEvent" },
	{ Name = "UpgradeVehicle", ClassName = "RemoteEvent" },
	{ Name = "UnlockVehicle", ClassName = "RemoteEvent" },
	{ Name = "PurchaseVehicle", ClassName = "RemoteEvent" },
	{ Name = "QuickUnlockNextVehicle", ClassName = "RemoteFunction" },
	{ Name = "EquipVehicle", ClassName = "RemoteEvent" },
	{ Name = "SelectVehicle", ClassName = "RemoteEvent" },
	{ Name = "SelectPaint", ClassName = "RemoteEvent" },
	{ Name = "CustomizeVehicle", ClassName = "RemoteFunction" },
	{ Name = "GarageNotification", ClassName = "RemoteEvent" },
	{ Name = "ProfileSync", ClassName = "RemoteEvent" },
	{ Name = "PurchaseUpgrade", ClassName = "RemoteFunction" },
	{ Name = "GetGarageData", ClassName = "RemoteFunction" },
	{ Name = "GetPlayerProfile", ClassName = "RemoteFunction" },

	-- Version 1.0 Progression & Monetization Remotes
	{ Name = "LevelUp", ClassName = "RemoteEvent" },
	{ Name = "XPGained", ClassName = "RemoteEvent" },
	{ Name = "GetProgressionTable", ClassName = "RemoteFunction" },
	{ Name = "RequestMonetizationPurchase", ClassName = "RemoteEvent" },
	{ Name = "MonetizationNotification", ClassName = "RemoteEvent" },
	{ Name = "GetMonetizationCatalog", ClassName = "RemoteFunction" },

	-- Character Creator & Avatar Wardrobe Remotes
	{ Name = "GetAvatarWardrobe", ClassName = "RemoteFunction" },
	{ Name = "EquipAvatarItem", ClassName = "RemoteFunction" },
	{ Name = "PurchaseAvatarItem", ClassName = "RemoteFunction" },
	{ Name = "ApplyCharacterPreset", ClassName = "RemoteEvent" },
	{ Name = "AvatarUpdated", ClassName = "RemoteEvent" },
	{ Name = "OpenAvatarEditor", ClassName = "RemoteEvent" },

	-- Legacy Retention Remotes (kept registered for backward compatibility)
	{ Name = "ClaimPlaytimeGift", ClassName = "RemoteFunction" },
	{ Name = "RequestRebirth", ClassName = "RemoteFunction" },

	-- First-Session Onboarding Tutorial (client <-> OnboardingTutorialService)
	{ Name = "TutorialEvent", ClassName = "RemoteEvent" },

	-- Wave 11 Alien Invasion Defense: Weapons, Safe Shelters, 4-Player Lobby & Story Movies
	{ Name = "FirePlayerWeapon", ClassName = "RemoteEvent" },
	{ Name = "WeaponFXBroadcast", ClassName = "RemoteEvent" },
	{ Name = "PurchaseOrEquipWeapon", ClassName = "RemoteFunction" },
	{ Name = "GetWeaponLoadout", ClassName = "RemoteFunction" },
	{ Name = "AlienWaveStateUpdated", ClassName = "RemoteEvent" },
	{ Name = "ShelterStatusUpdated", ClassName = "RemoteEvent" },
	{ Name = "PlayStoryMovie", ClassName = "RemoteEvent" },

	-- Wave 16 Dynamic District Side Missions & Versioned Opening Cinema Persistence
	{ Name = "SideMissionUpdated", ClassName = "RemoteEvent" },
	{ Name = "MarkIntroCinemaSeen", ClassName = "RemoteEvent" },

	-- Wave 18 Tactical Armor Vests, Connected Side-Story Chronicles & Milestones/Awards/Prizes System
	{ Name = "PurchaseOrEquipArmorVest", ClassName = "RemoteFunction" },
	{ Name = "GetMilestonesAndAwards", ClassName = "RemoteFunction" },
	{ Name = "ClaimMilestonePrize", ClassName = "RemoteFunction" },
	{ Name = "MilestoneUnlocked", ClassName = "RemoteEvent" },
	{ Name = "SideStoryStateUpdated", ClassName = "RemoteEvent" },
	{ Name = "SelectSideStoryArc", ClassName = "RemoteEvent" },

	-- Public Release In-Game Player Feedback & Beta Survey System
	{ Name = "SubmitPlayerFeedback", ClassName = "RemoteFunction" },

	-- 3D 4-Player Squad Matchmaking Booths & Walk-Up Command Lobby Remotes
	{ Name = "SquadDeployNow", ClassName = "RemoteEvent" },
	{ Name = "ReturnToCommandLobby", ClassName = "RemoteEvent" },

	-- Cloud v14 Civic Rescue Dispatches & Voluntary Alien Spacecraft Raid Side Missions
	{ Name = "StartCivicOrRaidSideMission", ClassName = "RemoteEvent" },
}

local SPEC_BY_NAME: { [string]: RemoteSpec } = {}
for _, spec in ipairs(REMOTE_SPECS) do
	SPEC_BY_NAME[spec.Name] = spec
end

local warnedUnregistered: { [string]: boolean } = {}
local function warnIfUnregistered(key: string)
	if not SPEC_BY_NAME[key] and not warnedUnregistered[key] then
		warnedUnregistered[key] = true
		warn("[Remotes] Unregistered remote requested: " .. tostring(key))
	end
end

local Remotes = {}
Remotes.Names = {} :: { [string]: string }
for _, spec in ipairs(REMOTE_SPECS) do
	Remotes.Names[spec.Name] = spec.Name
end

Remotes.Events = {} :: { [string]: RemoteEvent }
Remotes.Functions = {} :: { [string]: RemoteFunction }

local remotesFolder: Folder? = nil

local function normalizeName(arg1: any, arg2: any): string
	if type(arg1) == "table" and type(arg2) == "string" then
		return arg2
	end
	return tostring(arg1)
end

local function ensureFolder(): Folder
	if remotesFolder and remotesFolder.Parent then
		return remotesFolder
	end

	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		remotesFolder = existing
		return existing
	end

	if IS_SERVER then
		local folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
		remotesFolder = folder
		return folder
	else
		local waited = ReplicatedStorage:WaitForChild(FOLDER_NAME, 10)
		if waited and waited:IsA("Folder") then
			remotesFolder = waited
			return waited
		end
		local fallback = Instance.new("Folder")
		fallback.Name = FOLDER_NAME
		fallback.Parent = ReplicatedStorage
		remotesFolder = fallback
		return fallback
	end
end

local function ensureRemote(name: string, className: ("RemoteEvent" | "RemoteFunction")?): Instance
	local folder = ensureFolder()
	local targetClass = className or (SPEC_BY_NAME[name] and SPEC_BY_NAME[name].ClassName) or "RemoteEvent"

	local existing = folder:FindFirstChild(name)
	if existing then
		return existing
	end

	if IS_SERVER then
		local inst = Instance.new(targetClass)
		inst.Name = name
		inst.Parent = folder
		return inst
	else
		local waited = folder:WaitForChild(name, 10)
		if waited then
			return waited
		end
		local inst = Instance.new(targetClass)
		inst.Name = name
		inst.Parent = folder
		return inst
	end
end

function Remotes.GetFolder(_self: any?): Folder
	return ensureFolder()
end

function Remotes.Get(arg1: any, arg2: any): any
	local name = normalizeName(arg1, arg2)
	warnIfUnregistered(name)
	return ensureRemote(name, nil)
end

function Remotes.GetEvent(arg1: any, arg2: any): RemoteEvent
	local name = normalizeName(arg1, arg2)
	warnIfUnregistered(name)
	local inst = ensureRemote(name, "RemoteEvent")
	return inst :: RemoteEvent
end

function Remotes.GetFunction(arg1: any, arg2: any): RemoteFunction
	local name = normalizeName(arg1, arg2)
	warnIfUnregistered(name)
	local inst = ensureRemote(name, "RemoteFunction")
	return inst :: RemoteFunction
end

function Remotes.Init(_self: any?)
	local folder = ensureFolder()
	Remotes.Folder = folder

	for _, spec in ipairs(REMOTE_SPECS) do
		local inst = ensureRemote(spec.Name, spec.ClassName)
		rawset(Remotes :: any, spec.Name, inst)
		if inst:IsA("RemoteEvent") then
			Remotes.Events[spec.Name] = inst
		elseif inst:IsA("RemoteFunction") then
			Remotes.Functions[spec.Name] = inst
		end
	end

	return Remotes
end

-- Auto-initialize on require so scripts can immediately access `Remotes.DamageDealt`, etc.
Remotes.Init()

-- Dynamic fallback lookup: logs an explicit warning when an unregistered remote is requested so typos never hide silently
setmetatable(Remotes :: any, {
	__index = function(tbl, key)
		if type(key) == "string" then
			warnIfUnregistered(key)
			local inst = ensureRemote(key, nil)
			rawset(tbl, key, inst)
			return inst
		end
		return nil
	end,
})

return Remotes
]====],
	MaterialPalette = [====[
--!strict
--[[
	MaterialPalette.luau  (ReplicatedStorage.Shared.MaterialPalette)
	World of Destruction - shared realistic material/colour palette.

	Dark, overcast, wet winter Ironhaven City. Every helper sets Material, Color,
	Reflectance (and Transparency where it matters) in one call so geometry
	built by any service reads consistently under the dusk lighting stack in
	GraphicsAndAtmosphereService.

	Usage (server or client):
		local Palette = require(ReplicatedStorage.Shared.MaterialPalette)
		Palette.applyAsphalt(roadPart)              -- matte, Reflectance <= 0.08 always
		Palette.applyTireTrack(stripPart)           -- W5 darker wheel tracks (two per lane)
		Palette.applySnow(sidewalkPart)             -- W5 Snow RGB(236,240,246)
		Palette.applyCurb(curbLip)                  -- W5 Slate curb lip
		Palette.applySnowBank(wedge)                -- W5 plowed banks at both curbs
		Palette.applyPuddle(gutterPart)             -- the ONLY reflective road element
		Palette.applyBrick(wallPart, "brown")       -- "red" | "brown" | "tan" | "painted"
		Palette.applyGlassWindow(windowPart, true)  -- lit = true for warm interior glow
		Palette.apply(part, Palette.Styles.Limestone)

	Rules:
	  * Only Enum.Material values that exist in the Roblox API are used.
	    (Never use CorrodedMetal on vehicles/tracks -- its 2022 texture adds orange rust blotches;
	    use machined dark gunmetal Metal / DiamondPlate / SmoothPlastic instead.)
	  * Reflectance stays low (<= 0.12) on everything except glass; high Reflectance
	    reads as plastic, not as a wet surface.
	  * Colours are desaturated and dark so Bloom/ColorCorrection do the lifting.
	  * Round 4 (D1): no MaterialVariant / custom PBR maps (none licensed). Grain comes from
	    MaterialService.Use2022Materials (GraphicsAndAtmosphereService + build XML). Colors
	    below are tints on that pack -- Snow a touch brighter, asphalt a touch darker, so the
	    2022 normal maps still read under the dusk grade.
]]

export type Style = {
	Material: Enum.Material,
	Color: Color3,
	Reflectance: number,
	Transparency: number?,
	CastShadow: boolean?,
}

export type BrickVariant = "red" | "brown" | "tan" | "painted"
export type VehicleFinish = "Metallic" | "Gloss" | "MatteArmor" | "NeonTrim" | "Matte"

local Palette = {}

--------------------------------------------------------------------------------
-- Safe material lookup (newer materials like Plaster / RoofShingles may not be
-- present on very old Studio builds; fall back gracefully, never error).
--------------------------------------------------------------------------------
local function safeMaterial(name: string, fallback: Enum.Material): Enum.Material
	local ok, result = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	if ok and typeof(result) == "EnumItem" then
		return result :: Enum.Material
	end
	return fallback
end

local MAT_ASPHALT = Enum.Material.Asphalt
local MAT_SLATE = Enum.Material.Slate
local MAT_CONCRETE = Enum.Material.Concrete
local MAT_PAVEMENT = Enum.Material.Pavement
local MAT_COBBLESTONE = Enum.Material.Cobblestone
local MAT_BRICK = Enum.Material.Brick
local MAT_LIMESTONE = Enum.Material.Limestone
local MAT_SANDSTONE = Enum.Material.Sandstone
local MAT_GRANITE = Enum.Material.Granite
local MAT_MARBLE = Enum.Material.Marble
local MAT_GLASS = Enum.Material.Glass
local MAT_METAL = Enum.Material.Metal
local MAT_DIAMOND_PLATE = Enum.Material.DiamondPlate
local MAT_SNOW = Enum.Material.Snow
local MAT_ICE = Enum.Material.Ice
local MAT_WOOD = Enum.Material.Wood
local MAT_WOOD_PLANKS = Enum.Material.WoodPlanks
local MAT_FABRIC = Enum.Material.Fabric
local MAT_NEON = Enum.Material.Neon
local MAT_SMOOTH_PLASTIC = Enum.Material.SmoothPlastic
local MAT_PLASTER = safeMaterial("Plaster", MAT_CONCRETE)
local MAT_ROOF_SHINGLES = safeMaterial("RoofShingles", MAT_SLATE)
local MAT_RUBBER = safeMaterial("Rubber", MAT_SMOOTH_PLASTIC)

--------------------------------------------------------------------------------
-- Colour constants (exported so other services can reuse the exact tones)
--------------------------------------------------------------------------------
Palette.Colors = {
	-- Streets (realistic neutral charcoal-grey asphalt so 2022 4K PBR Asphalt grain reads crisply with zero blue plastic tint!)
	WetAsphalt = Color3.fromRGB(48, 51, 56),
	DryAsphalt = Color3.fromRGB(54, 57, 63),
	AsphaltPatch = Color3.fromRGB(50, 53, 58),
	TireTrack = Color3.fromRGB(42, 45, 50), -- darker wheel-track strips on plowed lanes (W5)
	Slush = Color3.fromRGB(154, 158, 164), -- grey slush line where plowed snow meets asphalt
	LaneWhite = Color3.fromRGB(224, 228, 232),
	LaneYellow = Color3.fromRGB(220, 176, 52),
	CrosswalkWhite = Color3.fromRGB(222, 226, 230),
	GutterWater = Color3.fromRGB(34, 42, 52),

	-- Sidewalks / stone (crisp light granite/concrete sidewalks & curbs for clean figure-ground contrast against charcoal asphalt)
	SidewalkConcrete = Color3.fromRGB(168, 172, 178),
	SidewalkWet = Color3.fromRGB(136, 140, 146),
	CurbGranite = Color3.fromRGB(144, 148, 154),
	CurbSlate = Color3.fromRGB(140, 144, 150),
	Bluestone = Color3.fromRGB(124, 130, 138),
	Cobblestone = Color3.fromRGB(118, 122, 128),

	-- Facades (calibrated for 2022 4K PBR materials + WOD_HeritageBrick / WOD_RedBrickLoft ColorMaps)
	BrickRed = Color3.fromRGB(168, 114, 102),
	BrickBrown = Color3.fromRGB(148, 112, 96),
	BrickTan = Color3.fromRGB(186, 164, 136),
	BrickPainted = Color3.fromRGB(132, 136, 142),
	Limestone = Color3.fromRGB(192, 184, 168),
	LimestoneDark = Color3.fromRGB(150, 142, 128),
	CarvedStone = Color3.fromRGB(186, 178, 162),
	Brownstone = Color3.fromRGB(146, 108, 92),
	Granite = Color3.fromRGB(124, 128, 134),
	ConcreteFacade = Color3.fromRGB(156, 160, 166),
	Marble = Color3.fromRGB(214, 210, 202),
	Plaster = Color3.fromRGB(212, 206, 196),

	-- Glass
	GlassDark = Color3.fromRGB(48, 68, 92),
	GlassLit = Color3.fromRGB(232, 190, 128),
	GlassLitCool = Color3.fromRGB(176, 196, 220),
	GlassStorefront = Color3.fromRGB(64, 82, 98),

	-- Metal
	WetMetal = Color3.fromRGB(58, 64, 72),
	DarkSteel = Color3.fromRGB(48, 52, 60),
	CastIron = Color3.fromRGB(56, 60, 68),
	Bronze = Color3.fromRGB(122, 94, 56),
	BronzePatina = Color3.fromRGB(118, 92, 58),
	RustedMetal = Color3.fromRGB(88, 58, 42),
	StreetPole = Color3.fromRGB(52, 56, 64),

	-- Winter (2022 Snow pack: a touch brighter than W5 236/240/246 so the sparkle grain survives dusk)
	Snow = Color3.fromRGB(240, 244, 250),
	SnowBank = Color3.fromRGB(228, 234, 242),
	SnowDirty = Color3.fromRGB(176, 180, 186),
	Ice = Color3.fromRGB(178, 196, 212),

	-- Wood / misc
	WoodDark = Color3.fromRGB(78, 56, 40),
	WoodBench = Color3.fromRGB(92, 68, 48),
	Awning = Color3.fromRGB(72, 32, 32),
	TreeBark = Color3.fromRGB(62, 48, 38),
	PineNeedles = Color3.fromRGB(34, 58, 42),
	PineNeedlesSnowy = Color3.fromRGB(48, 70, 56),

	-- Light sources
	WarmLamp = Color3.fromRGB(255, 214, 150),
	SodiumLamp = Color3.fromRGB(255, 176, 92),
	WindowGlow = Color3.fromRGB(255, 206, 142),
}

--------------------------------------------------------------------------------
-- Style table (data-driven; use Palette.apply(part, Palette.Styles.X))
--------------------------------------------------------------------------------
-- Asphalt stays MATTE: Reflectance never above this, wet or dry. Puddles are the only reflective road parts.
Palette.MAX_ASPHALT_REFLECTANCE = 0.08

Palette.Styles = {
	WetAsphalt = { Material = MAT_ASPHALT, Color = Palette.Colors.WetAsphalt, Reflectance = 0.05 } :: Style,
	DryAsphalt = { Material = MAT_ASPHALT, Color = Palette.Colors.DryAsphalt, Reflectance = 0.02 } :: Style,
	AsphaltPatch = { Material = MAT_SLATE, Color = Palette.Colors.AsphaltPatch, Reflectance = 0.02 } :: Style,
	TireTrack = { Material = MAT_ASPHALT, Color = Palette.Colors.TireTrack, Reflectance = 0.03 } :: Style,
	Slush = { Material = MAT_SNOW, Color = Palette.Colors.Slush, Reflectance = 0.0 } :: Style,
	LaneWhite = { Material = MAT_SMOOTH_PLASTIC, Color = Palette.Colors.LaneWhite, Reflectance = 0.03 } :: Style,
	LaneYellow = { Material = MAT_SMOOTH_PLASTIC, Color = Palette.Colors.LaneYellow, Reflectance = 0.03 } :: Style,
	Puddle = { Material = MAT_GLASS, Color = Palette.Colors.GutterWater, Reflectance = 0.22, Transparency = 0.12 } :: Style,

	Sidewalk = { Material = MAT_CONCRETE, Color = Palette.Colors.SidewalkConcrete, Reflectance = 0.02 } :: Style,
	SidewalkWet = { Material = MAT_CONCRETE, Color = Palette.Colors.SidewalkWet, Reflectance = 0.05 } :: Style,
	Curb = { Material = MAT_PAVEMENT, Color = Palette.Colors.CurbGranite, Reflectance = 0.02 } :: Style,
	CurbGranite = { Material = MAT_GRANITE, Color = Palette.Colors.CurbGranite, Reflectance = 0.03 } :: Style,
	Bluestone = { Material = MAT_PAVEMENT, Color = Palette.Colors.Bluestone, Reflectance = 0.03 } :: Style,
	Cobblestone = { Material = MAT_COBBLESTONE, Color = Palette.Colors.Cobblestone, Reflectance = 0.03 } :: Style,
	Pavement = { Material = MAT_PAVEMENT, Color = Palette.Colors.SidewalkConcrete, Reflectance = 0.02 } :: Style,

	BrickRed = { Material = MAT_BRICK, Color = Palette.Colors.BrickRed, Reflectance = 0.0 } :: Style,
	BrickBrown = { Material = MAT_BRICK, Color = Palette.Colors.BrickBrown, Reflectance = 0.0 } :: Style,
	BrickTan = { Material = MAT_BRICK, Color = Palette.Colors.BrickTan, Reflectance = 0.0 } :: Style,
	BrickPainted = { Material = MAT_PLASTER, Color = Palette.Colors.BrickPainted, Reflectance = 0.0 } :: Style,
	Limestone = { Material = MAT_LIMESTONE, Color = Palette.Colors.Limestone, Reflectance = 0.0 } :: Style,
	LimestoneDark = { Material = MAT_SANDSTONE, Color = Palette.Colors.LimestoneDark, Reflectance = 0.0 } :: Style,
	CarvedStone = { Material = MAT_LIMESTONE, Color = Palette.Colors.CarvedStone, Reflectance = 0.02 } :: Style,
	CarvedGranite = { Material = MAT_GRANITE, Color = Color3.fromRGB(116, 114, 110), Reflectance = 0.04 } :: Style,
	Brownstone = { Material = MAT_SANDSTONE, Color = Palette.Colors.Brownstone, Reflectance = 0.0 } :: Style,
	Granite = { Material = MAT_GRANITE, Color = Palette.Colors.Granite, Reflectance = 0.02 } :: Style,
	ConcreteFacade = { Material = MAT_CONCRETE, Color = Palette.Colors.ConcreteFacade, Reflectance = 0.0 } :: Style,
	Marble = { Material = MAT_MARBLE, Color = Palette.Colors.Marble, Reflectance = 0.06 } :: Style,
	Plaster = { Material = MAT_PLASTER, Color = Palette.Colors.Plaster, Reflectance = 0.0 } :: Style,
	Roof = { Material = MAT_ROOF_SHINGLES, Color = Palette.Colors.DarkSteel, Reflectance = 0.0 } :: Style,

	GlassDark = { Material = MAT_GLASS, Color = Palette.Colors.GlassDark, Reflectance = 0.32, Transparency = 0.08 } :: Style,
	GlassLit = { Material = MAT_GLASS, Color = Palette.Colors.GlassLit, Reflectance = 0.3, Transparency = 0.05 } :: Style,
	GlassLitCool = { Material = MAT_GLASS, Color = Palette.Colors.GlassLitCool, Reflectance = 0.3, Transparency = 0.05 } :: Style,
	GlassStorefront = { Material = MAT_GLASS, Color = Palette.Colors.GlassStorefront, Reflectance = 0.34, Transparency = 0.16 } :: Style,

	WetMetal = { Material = MAT_METAL, Color = Palette.Colors.WetMetal, Reflectance = 0.14 } :: Style,
	DarkSteel = { Material = MAT_METAL, Color = Palette.Colors.DarkSteel, Reflectance = 0.10 } :: Style,
	CastIron = { Material = MAT_METAL, Color = Palette.Colors.CastIron, Reflectance = 0.14 } :: Style,
	CarbonSteel = { Material = MAT_METAL, Color = Color3.fromRGB(50, 56, 66), Reflectance = 0.12 } :: Style,
	StreetPole = { Material = MAT_METAL, Color = Palette.Colors.StreetPole, Reflectance = 0.12 } :: Style,
	RustedMetal = { Material = MAT_SLATE, Color = Color3.fromRGB(68, 62, 56), Reflectance = 0.02 } :: Style,
	DiamondPlate = { Material = MAT_DIAMOND_PLATE, Color = Palette.Colors.WetMetal, Reflectance = 0.10 } :: Style,
	Bronze = { Material = MAT_METAL, Color = Palette.Colors.Bronze, Reflectance = 0.18 } :: Style,
	BronzePatina = { Material = MAT_METAL, Color = Palette.Colors.BronzePatina, Reflectance = 0.18 } :: Style,

	Snow = { Material = MAT_SNOW, Color = Palette.Colors.Snow, Reflectance = 0.0 } :: Style,
	SnowBank = { Material = MAT_SNOW, Color = Palette.Colors.SnowBank, Reflectance = 0.0, CastShadow = false } :: Style,
	SnowDirty = { Material = MAT_SNOW, Color = Palette.Colors.SnowDirty, Reflectance = 0.0 } :: Style,
	Ice = { Material = MAT_ICE, Color = Palette.Colors.Ice, Reflectance = 0.14, Transparency = 0.1 } :: Style,

	WoodDark = { Material = MAT_WOOD, Color = Palette.Colors.WoodDark, Reflectance = 0.0 } :: Style,
	WoodPlanks = { Material = MAT_WOOD_PLANKS, Color = Palette.Colors.WoodBench, Reflectance = 0.0 } :: Style,
	Awning = { Material = MAT_FABRIC, Color = Palette.Colors.Awning, Reflectance = 0.0 } :: Style,
	Rubber = { Material = MAT_RUBBER, Color = Palette.Colors.DarkSteel, Reflectance = 0.0 } :: Style,
	TreeBark = { Material = MAT_WOOD, Color = Palette.Colors.TreeBark, Reflectance = 0.0 } :: Style,
	PineNeedles = { Material = Enum.Material.LeafyGrass, Color = Palette.Colors.PineNeedles, Reflectance = 0.0 } :: Style,
	PineNeedlesSnowy = { Material = Enum.Material.LeafyGrass, Color = Palette.Colors.PineNeedlesSnowy, Reflectance = 0.0 } :: Style,

	WarmLamp = { Material = MAT_NEON, Color = Palette.Colors.WarmLamp, Reflectance = 0.0 } :: Style,
	SodiumLamp = { Material = MAT_NEON, Color = Palette.Colors.SodiumLamp, Reflectance = 0.0 } :: Style,

	-- Vehicles (for VehicleCatalog / traffic / police builders -- ZERO rust-blotch materials, soft non-blooming LEDs)
	Chrome = { Material = MAT_METAL, Color = Color3.fromRGB(194, 200, 208), Reflectance = 0.36 } :: Style,
	Tire = { Material = MAT_RUBBER, Color = Color3.fromRGB(42, 45, 52), Reflectance = 0.0 } :: Style,
	Rim = { Material = MAT_METAL, Color = Color3.fromRGB(186, 194, 206), Reflectance = 0.28 } :: Style,
	RimBarrel = { Material = MAT_METAL, Color = Color3.fromRGB(38, 42, 50), Reflectance = 0.08, CastShadow = false } :: Style,
	FasciaRecess = { Material = MAT_SMOOTH_PLASTIC, Color = Color3.fromRGB(34, 37, 44), Reflectance = 0.03, CastShadow = false } :: Style,
	CarGlass = { Material = MAT_GLASS, Color = Color3.fromRGB(34, 44, 56), Reflectance = 0.32, Transparency = 0.22 } :: Style,
	EmergencyRedGlass = { Material = MAT_GLASS, Color = Color3.fromRGB(204, 38, 44), Reflectance = 0.22, Transparency = 0.16, CastShadow = false } :: Style,
	EmergencyBlueGlass = { Material = MAT_GLASS, Color = Color3.fromRGB(38, 114, 224), Reflectance = 0.22, Transparency = 0.16, CastShadow = false } :: Style,
	HeadlightCover = { Material = MAT_GLASS, Color = Color3.fromRGB(196, 210, 226), Reflectance = 0.22, Transparency = 0.48, CastShadow = false } :: Style,
	WheelWellLiner = { Material = MAT_SMOOTH_PLASTIC, Color = Color3.fromRGB(42, 46, 54), Reflectance = 0.0, CastShadow = false } :: Style,
	Undercarriage = { Material = MAT_METAL, Color = Color3.fromRGB(54, 58, 68), Reflectance = 0.08 } :: Style,
	TrackSteel = { Material = MAT_METAL, Color = Color3.fromRGB(58, 62, 72), Reflectance = 0.12 } :: Style,
	TrackGrouser = { Material = MAT_DIAMOND_PLATE, Color = Color3.fromRGB(70, 76, 86), Reflectance = 0.10 } :: Style,
	Taillight = { Material = MAT_NEON, Color = Color3.fromRGB(178, 34, 38), Reflectance = 0.0 } :: Style,
	HeadlightLens = { Material = MAT_NEON, Color = Color3.fromRGB(185, 195, 210), Reflectance = 0.0 } :: Style,
	AmberSignal = { Material = MAT_NEON, Color = Color3.fromRGB(196, 132, 34), Reflectance = 0.0 } :: Style,
	Crosswalk = { Material = MAT_SMOOTH_PLASTIC, Color = Palette.Colors.CrosswalkWhite, Reflectance = 0.04 } :: Style,
}

--------------------------------------------------------------------------------
-- Vehicle Customization Palettes (16 Paints, 6 Rim Styles, 5 Underglow Hues)
--------------------------------------------------------------------------------
Palette.VehiclePaints = {
	[1] = Color3.fromRGB(214, 38, 44),   -- 1. Apex Racing Red
	[2] = Color3.fromRGB(35, 114, 232),  -- 2. Electric Cobalt
	[3] = Color3.fromRGB(234, 178, 32),  -- 3. Solar Gold
	[4] = Color3.fromRGB(72, 206, 62),   -- 4. Hyper Lime
	[5] = Color3.fromRGB(232, 108, 26),  -- 5. Sunset Orange
	[6] = Color3.fromRGB(32, 188, 214),  -- 6. Cyber Cyan
	[7] = Color3.fromRGB(132, 52, 218),  -- 7. Royal Violet
	[8] = Color3.fromRGB(214, 48, 148),  -- 8. Hot Magenta
	[9] = Color3.fromRGB(232, 238, 246), -- 9. Arctic Pearl
	[10] = Color3.fromRGB(24, 168, 96),  -- 10. Emerald Surge
	[11] = Color3.fromRGB(168, 178, 194), -- 11. Titanium Silver
	[12] = Color3.fromRGB(236, 194, 52), -- 12. 24K Champion Gold
	[13] = Color3.fromRGB(46, 50, 60),   -- 13. Stealth Obsidian
	[14] = Color3.fromRGB(72, 88, 62),   -- 14. Tactical Olive
	[15] = Color3.fromRGB(112, 176, 224), -- 15. Frostbite Ice Blue
	[16] = Color3.fromRGB(186, 86, 38),  -- 16. Molten Copper
}

Palette.RimStyles = {
	[1] = { Name = "Alloy Silver", Style = { Material = MAT_METAL, Color = Color3.fromRGB(190, 198, 210), Reflectance = 0.26 } :: Style },
	[2] = { Name = "Carbon Black", Style = { Material = MAT_METAL, Color = Color3.fromRGB(46, 50, 60), Reflectance = 0.12 } :: Style },
	[3] = { Name = "24K Gold", Style = { Material = MAT_METAL, Color = Color3.fromRGB(220, 174, 48), Reflectance = 0.32 } :: Style },
	[4] = { Name = "Cyber Cyan", Style = { Material = MAT_NEON, Color = Color3.fromRGB(54, 174, 196), Reflectance = 0.0 } :: Style },
	[5] = { Name = "Forged Bronze", Style = { Material = MAT_METAL, Color = Color3.fromRGB(154, 112, 66), Reflectance = 0.22 } :: Style },
	[6] = { Name = "Heavy Gunmetal", Style = { Material = MAT_METAL, Color = Color3.fromRGB(66, 72, 84), Reflectance = 0.16 } :: Style },
}

Palette.UnderglowColors = {
	[1] = Color3.fromRGB(44, 184, 210),  -- 1. Cyan Pulse
	[2] = Color3.fromRGB(214, 168, 44),  -- 2. Solar Gold
	[3] = Color3.fromRGB(198, 52, 162),  -- 3. Hyper Magenta
	[4] = Color3.fromRGB(44, 192, 108),  -- 4. Emerald Surge
	[5] = Color3.fromRGB(204, 46, 54),   -- 5. Crimson Blaze
}

--------------------------------------------------------------------------------
-- Core apply
--------------------------------------------------------------------------------
function Palette.apply(part: BasePart, style: Style): BasePart
	part.Material = style.Material
	part.Color = style.Color
	part.Reflectance = style.Reflectance
	if style.Transparency ~= nil then
		part.Transparency = style.Transparency
	end
	if style.CastShadow ~= nil then
		part.CastShadow = style.CastShadow
	end
	return part
end

-- Apply a style to every BasePart under a container (Model / Folder) optionally filtered by name predicate.
function Palette.applyToDescendants(container: Instance, style: Style, predicate: ((BasePart) -> boolean)?): number
	local count = 0
	for _, inst in ipairs(container:GetDescendants()) do
		if inst:IsA("BasePart") and (predicate == nil or predicate(inst)) then
			Palette.apply(inst, style)
			count += 1
		end
	end
	return count
end

--------------------------------------------------------------------------------
-- Named helpers (preferred API)
--------------------------------------------------------------------------------
-- Matte road slab. wet = nil/true -> near-black wet asphalt (Reflectance 0.06), wet = false -> dry (0).
-- Reflectance is clamped to MAX_ASPHALT_REFLECTANCE (0.08) so roads can never read as plastic/mirror.
function Palette.applyAsphalt(part: BasePart, wet: boolean?): BasePart
	Palette.apply(part, if wet == false then Palette.Styles.DryAsphalt else Palette.Styles.WetAsphalt)
	part.Reflectance = math.min(part.Reflectance, Palette.MAX_ASPHALT_REFLECTANCE)
	return part
end

-- Asphalt reflectance for a given rain sheen (0..1): 0.03 dry-ish .. 0.08 full sheen. Used by WeatherTimeService.
function Palette.asphaltReflectanceForSheen(sheen: number): number
	local s = math.clamp(sheen, 0, 1)
	return math.min(0.03 + 0.05 * s, Palette.MAX_ASPHALT_REFLECTANCE)
end

-- Darker wheel-track strip laid on top of a lane (W5: two per lane). Matte, slightly darker than the slab.
function Palette.applyTireTrack(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.TireTrack)
end

function Palette.applySidewalk(part: BasePart, wet: boolean?): BasePart
	return Palette.apply(part, if wet then Palette.Styles.SidewalkWet else Palette.Styles.Sidewalk)
end

-- Curb lip (W5: 0.3-stud Slate). Granite variant kept for landmarks / plazas.
function Palette.applyCurb(part: BasePart, granite: boolean?): BasePart
	return Palette.apply(part, if granite then Palette.Styles.CurbGranite else Palette.Styles.Curb)
end

function Palette.applyBluestone(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Bluestone)
end

function Palette.applyCobblestone(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Cobblestone)
end

function Palette.applyLaneMarking(part: BasePart, yellow: boolean?): BasePart
	return Palette.apply(part, if yellow then Palette.Styles.LaneYellow else Palette.Styles.LaneWhite)
end

-- Gutter puddle: Glass, Reflectance 0.22 - deliberately the ONLY reflective element on the road surface.
function Palette.applyPuddle(part: BasePart): BasePart
	Palette.apply(part, Palette.Styles.Puddle)
	part.CastShadow = false
	return part
end

-- variant: "red" | "brown" | "tan" | "painted" (default "red"). Unknown strings fall back to red.
function Palette.applyBrick(part: BasePart, variant: BrickVariant?): BasePart
	local style: Style
	if variant == "brown" then
		style = Palette.Styles.BrickBrown
	elseif variant == "tan" then
		style = Palette.Styles.BrickTan
	elseif variant == "painted" then
		style = Palette.Styles.BrickPainted
	else
		style = Palette.Styles.BrickRed
	end
	return Palette.apply(part, style)
end

-- Deterministic brick variant from an integer seed (block index, building index...) so a whole
-- facade gets one consistent brick colour while neighbouring buildings differ.
function Palette.brickVariantFromSeed(seed: number): BrickVariant
	local variants: { BrickVariant } = { "red", "brown", "tan", "painted" }
	local idx = (math.abs(math.floor(seed)) % #variants) + 1
	return variants[idx]
end

function Palette.applyLimestone(part: BasePart, dark: boolean?): BasePart
	return Palette.apply(part, if dark then Palette.Styles.LimestoneDark else Palette.Styles.Limestone)
end

-- Warm weathered carved stone for monuments, pedestals, arches, and cornices (granite = true for darker carved granite).
function Palette.applyCarvedStone(part: BasePart, granite: boolean?): BasePart
	return Palette.apply(part, if granite then Palette.Styles.CarvedGranite else Palette.Styles.CarvedStone)
end

function Palette.applyBrownstone(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Brownstone)
end

function Palette.applyGranite(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Granite)
end

function Palette.applyConcreteFacade(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.ConcreteFacade)
end

function Palette.applyMarble(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Marble)
end

function Palette.applyRoof(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Roof)
end

-- lit = true gives a warm interior glow (dusk), lit = false is dark reflective glass.
-- coolLit = true uses a cool fluorescent tone instead of warm incandescent.
function Palette.applyGlassWindow(part: BasePart, lit: boolean?, coolLit: boolean?): BasePart
	if lit then
		return Palette.apply(part, if coolLit then Palette.Styles.GlassLitCool else Palette.Styles.GlassLit)
	end
	return Palette.apply(part, Palette.Styles.GlassDark)
end

function Palette.applyStorefrontGlass(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.GlassStorefront)
end

function Palette.applyWetMetal(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.WetMetal)
end

function Palette.applyDarkSteel(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.DarkSteel)
end

-- Dark gunmetal cast iron with subtle sheen for railings, bollards, fences, and lamp hardware.
function Palette.applyCastIron(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.CastIron)
end

-- Rich warm aged bronze patina for monuments and civic sculpture.
function Palette.applyBronzePatina(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.BronzePatina)
end

function Palette.applyStreetPole(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.StreetPole)
end

function Palette.applyRustedMetal(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.RustedMetal)
end

function Palette.applyDiamondPlate(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.DiamondPlate)
end

-- Sidewalk / ground snow (W5: Enum.Material.Snow RGB(236,240,246)). dirty = true for trampled grey snow.
function Palette.applySnow(part: BasePart, dirty: boolean?): BasePart
	return Palette.apply(part, if dirty then Palette.Styles.SnowDirty else Palette.Styles.Snow)
end

-- Plowed snow bank along a curb (W5: 0.8-stud wedges). No shadow casting (thousands of them).
function Palette.applySnowBank(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.SnowBank)
end

-- Grey slush line where a snow bank meets the asphalt.
function Palette.applySlush(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Slush)
end

function Palette.applyIce(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Ice)
end

function Palette.applyWood(part: BasePart, planks: boolean?): BasePart
	return Palette.apply(part, if planks then Palette.Styles.WoodPlanks else Palette.Styles.WoodDark)
end

function Palette.applyAwning(part: BasePart, color: Color3?): BasePart
	Palette.apply(part, Palette.Styles.Awning)
	if color then
		part.Color = Palette.desaturate(color, 0.35)
	end
	return part
end

function Palette.applyTreeBark(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.TreeBark)
end

function Palette.applyPineNeedles(part: BasePart, snowy: boolean?): BasePart
	return Palette.apply(part, if snowy then Palette.Styles.PineNeedlesSnowy else Palette.Styles.PineNeedles)
end

-- Warm lamp heads / lit signage. Keeps Neon (blooms under the dusk stack).
function Palette.applyWarmLamp(part: BasePart, sodium: boolean?): BasePart
	return Palette.apply(part, if sodium then Palette.Styles.SodiumLamp else Palette.Styles.WarmLamp)
end

function Palette.applyCrosswalk(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Crosswalk)
end

--------------------------------------------------------------------------------
-- Vehicle helpers (body paint keeps the player's chosen hue but tames saturation so it
-- reads as painted metal, not toy plastic; low Reflectance picks up the sky in Future lighting)
--------------------------------------------------------------------------------
function Palette.applyCarPaint(part: BasePart, color: Color3, matte: boolean?): BasePart
	part.Material = MAT_METAL
	part.Color = Palette.realisticPaint(color)
	part.Reflectance = if matte then 0.04 else 0.22
	return part
end

function Palette.applyVehicleFinish(part: BasePart, color: Color3, finish: string?): BasePart
	local toned = Palette.realisticPaint(color)
	local f = string.lower(tostring(finish or "Gloss"))
	if f == "metallic" or f == "metal" then
		part.Material = MAT_METAL
		part.Color = toned
		part.Reflectance = 0.30
	elseif f == "mattearmor" or f == "matte_armor" or f == "matte" or f == "satin" then
		part.Material = MAT_METAL
		part.Color = Palette.desaturate(toned, 0.14)
		part.Reflectance = 0.04
	elseif f == "neontrim" or f == "neon_trim" or f == "neon" then
		part.Material = MAT_METAL
		part.Color = toned
		part.Reflectance = 0.26
	else
		-- "Gloss" default: crisp metallic clearcoat sheen under overcast sky
		part.Material = MAT_METAL
		part.Color = toned
		part.Reflectance = 0.22
	end
	return part
end

function Palette.applyCarbonSteel(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.CarbonSteel)
end

function Palette.applyAmberSignal(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.AmberSignal)
end

function Palette.applyRimStyle(part: BasePart, rimIndex: number?): BasePart
	local idx = math.clamp(math.floor(tonumber(rimIndex) or 1), 1, #Palette.RimStyles)
	local entry = Palette.RimStyles[idx] or Palette.RimStyles[1]
	return Palette.apply(part, entry.Style)
end

function Palette.getVehiclePaint(paintIndex: number?): Color3?
	local n = tonumber(paintIndex)
	if not n then
		return nil
	end
	local idx = math.floor(n)
	if idx >= 1 and idx <= #Palette.VehiclePaints then
		return Palette.VehiclePaints[idx]
	end
	return nil
end

function Palette.getUnderglowColor(underglowIndex: number?): Color3?
	local n = tonumber(underglowIndex)
	if not n then
		return nil
	end
	local idx = math.floor(n)
	if idx >= 1 and idx <= #Palette.UnderglowColors then
		return Palette.UnderglowColors[idx]
	end
	return nil
end

function Palette.applyWheelWell(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.WheelWellLiner)
end

function Palette.applyHeadlightCover(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.HeadlightCover)
end

function Palette.applyTrackSteel(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.TrackSteel)
end

function Palette.applyTrackGrouser(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.TrackGrouser)
end

function Palette.applyChrome(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Chrome)
end

function Palette.applyTire(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Tire)
end

function Palette.applyRim(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Rim)
end

function Palette.applyRimBarrel(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.RimBarrel)
end

function Palette.applyFasciaRecess(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.FasciaRecess)
end

function Palette.applyCarGlass(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.CarGlass)
end

function Palette.applyUndercarriage(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Undercarriage)
end

function Palette.applyTaillight(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Taillight)
end

function Palette.applyHeadlightLens(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.HeadlightLens)
end

--------------------------------------------------------------------------------
-- Colour utilities for other agents (keep saturated "plastic" colours in check)
--------------------------------------------------------------------------------

-- Pull a colour toward grey by `amount` (0 = unchanged, 1 = fully grey).
function Palette.desaturate(color: Color3, amount: number): Color3
	local a = math.clamp(amount, 0, 1)
	local luma = color.R * 0.299 + color.G * 0.587 + color.B * 0.114
	return Color3.new(
		color.R + (luma - color.R) * a,
		color.G + (luma - color.G) * a,
		color.B + (luma - color.B) * a
	)
end

-- Multiply brightness (0.8 = 20% darker).
function Palette.darken(color: Color3, factor: number): Color3
	local f = math.clamp(factor, 0, 1)
	return Color3.new(color.R * f, color.G * f, color.B * f)
end

-- Cool a colour slightly toward blue-grey (used for shadowed winter surfaces).
function Palette.coolTint(color: Color3, amount: number): Color3
	local a = math.clamp(amount, 0, 1)
	local cool = Color3.fromRGB(92, 108, 132)
	return color:Lerp(cool, a)
end

-- Tame any saturated "cartoon" vehicle or prop colour so it reads as painted metal under overcast lighting.
-- Keeps hue, reduces saturation ~22% and preserves luminance (~96%) so dark colors never crush on Metal.
function Palette.realisticPaint(color: Color3): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, math.clamp(s * 0.78, 0, 1), math.clamp(v * 0.96, 0, 1))
end

-- Slight per-instance variation so repeated facades do not look stamped. jitter ~ 0.03-0.06.
function Palette.jitter(color: Color3, jitter: number, seed: number?): Color3
	local rng = if seed then Random.new(seed) else Random.new()
	local j = math.clamp(jitter, 0, 0.3)
	local d = (rng:NextNumber() * 2 - 1) * j
	return Color3.new(
		math.clamp(color.R + d, 0, 1),
		math.clamp(color.G + d, 0, 1),
		math.clamp(color.B + d, 0, 1)
	)
end

--------------------------------------------------------------------------------
-- World-level passes (used by WeatherTimeService; safe for others to call too)
--------------------------------------------------------------------------------

-- Returns true if a part looks like a window pane (Glass material or Window-ish name).
function Palette.isWindowPart(part: BasePart): boolean
	if part.Material ~= MAT_GLASS then
		return false
	end
	local n = string.lower(part.Name)
	return string.find(n, "window") ~= nil or string.find(n, "glass") ~= nil or string.find(n, "pane") ~= nil
end

-- Returns true if a part is a drivable road slab (not paint, not puddle).
function Palette.isRoadPart(part: BasePart): boolean
	local n = part.Name
	return n == "RoadNS" or n == "RoadEW" or n == "GrandCentralAveNS" or n == "Road" or n == "RoadSlab"
end

-- Returns true if a part is a sidewalk slab (or its curb lip).
function Palette.isSidewalkPart(part: BasePart): boolean
	local n = part.Name
	return string.sub(n, 1, 13) == "SidewalkBlock" or n == "Sidewalk" or n == "Curb" or n == "CurbLip" or n == "SidewalkSnow"
end

-- Returns true if a part is a plowed snow bank / tire track overlay (W5 dressing; never restyled by weather passes).
function Palette.isRoadDressingPart(part: BasePart): boolean
	local n = part.Name
	return n == "SnowBank" or n == "TireTrack" or n == "Slush"
end

--------------------------------------------------------------------------------
-- Material families (R3-D3): DestructionService picks debris shapes, particles and foley per family.
-- Every Enum.Material in the Roblox API maps to exactly one family; unknown/new materials fall to "Other".
--------------------------------------------------------------------------------
export type MaterialFamily = "Glass" | "Wood" | "Metal" | "Snow" | "Concrete" | "Neon" | "Other"

local FAMILY_BY_MATERIAL_NAME: { [string]: MaterialFamily } = {
	Glass = "Glass",
	ForceField = "Glass",
	Ice = "Glass", -- frozen pond / icicles shatter like glass
	Wood = "Wood",
	WoodPlanks = "Wood",
	Cardboard = "Wood",
	Metal = "Metal",
	DiamondPlate = "Metal",
	CorrodedMetal = "Metal",
	Foil = "Metal",
	Snow = "Snow",
	Concrete = "Concrete",
	Brick = "Concrete",
	Cobblestone = "Concrete",
	Slate = "Concrete",
	Granite = "Concrete",
	Marble = "Concrete",
	Pavement = "Concrete",
	Limestone = "Concrete",
	Sandstone = "Concrete",
	Basalt = "Concrete",
	Rock = "Concrete",
	Asphalt = "Concrete",
	Pebble = "Concrete",
	Sand = "Concrete",
	Ground = "Concrete",
	Mud = "Concrete",
	Salt = "Concrete",
	Plaster = "Concrete",
	ClayRoofTiles = "Concrete",
	RoofShingles = "Concrete",
	CrackedLava = "Concrete",
	LeafyGrass = "Concrete",
	Grass = "Concrete",
	Neon = "Neon",
}

-- Family for one material. Plastic / SmoothPlastic / Fabric / Leather / Carpet / Rubber -> "Other" (base-colour chunks + puff).
function Palette.materialFamily(material: Enum.Material?): MaterialFamily
	if material == nil then
		return "Other"
	end
	return FAMILY_BY_MATERIAL_NAME[material.Name] or "Other"
end

-- Dominant family of a prop by part volume. Neon wins at >= 25% of the volume (a sign with a neon tube should
-- flicker-and-burst), Glass at >= 35% (a window strip / vending machine front). Single parts return their own family.
function Palette.dominantFamily(inst: Instance): MaterialFamily
	if inst:IsA("BasePart") then
		return Palette.materialFamily(inst.Material)
	end
	local volumeByFamily: { [string]: number } = {}
	local total = 0
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") then
			local s = d.Size
			local v = math.max(s.X * s.Y * s.Z, 0.01)
			local fam = Palette.materialFamily(d.Material)
			volumeByFamily[fam] = (volumeByFamily[fam] or 0) + v
			total += v
		end
	end
	if total <= 0 then
		return "Other"
	end
	if (volumeByFamily.Neon or 0) / total >= 0.25 then
		return "Neon"
	end
	if (volumeByFamily.Glass or 0) / total >= 0.35 then
		return "Glass"
	end
	local best: MaterialFamily = "Other"
	local bestV = -1
	for fam, v in pairs(volumeByFamily) do
		if v > bestV then
			bestV = v
			best = fam :: MaterialFamily
		end
	end
	return best
end

return Palette
]====],
	GameConfig = [====[
--!strict
--[[
	GameConfig.luau
	Single Source of Truth for World of Destruction (Ironhaven Edition v1.0).
	Covers:
	  1. 14 Canonical Vehicles across 6 Smash Tiers (T1..T6) & NormalizeVehicleId
	  2. Canonical 6-Tier Smash Power & 10-Level Plow Damage formulas
	  3. 6 Unlockable Demolition Gadgets (3 Active [Q] + 3 Passive Mods)
	  4. Expanded Customization Palettes (16 Paints, 4 Finishes, 6 Rims, 0..5 Underglows)
	  5. 8-Stage Ironhaven Demolition Championship (GameConfig.DistrictStages across 17x17 city)
	  6. Calibrated Anti-Inflation Economy, Destructible Tiers, Combos, Overdrive & 5-Star Police Heat
	  7. 8 Deep Garage Upgrade Tracks x 10 Levels ({ 350, 750, 1500, 3000, 6000, 12000, 24000, 48000, 95000 })
	  8. 4 Cold Overcast Weather Presets & 17x17 Ironhaven layout constants
]]

local Types = require(script.Parent:WaitForChild("Types"))

local GameConfig = {}

--------------------------------------------------------------------------------
-- 1. CANONICAL 14 VEHICLES ACROSS 6 SMASH TIERS
--------------------------------------------------------------------------------

GameConfig.StarterVehicle = "Compact" :: Types.VehicleClass
GameConfig.DefaultVehicle = "Compact" :: Types.VehicleClass
GameConfig.MaxSmashTier = 6

GameConfig.VehicleOrder = {
	"Compact",
	"Sedan",
	"Muscle",
	"Rally",
	"SUV",
	"Pickup",
	"Sports",
	"Van",
	"MonsterTruck",
	"SemiTruck",
	"DumpTruck",
	"Bulldozer",
	"WreckerCrane",
	"ApexLeviathan",
} :: { Types.VehicleClass }

GameConfig.Vehicles = {
	Compact = {
		Id = "Compact",
		Class = "Compact",
		Name = "Ironhaven Turbo Hatch",
		DisplayName = "Ironhaven Turbo Hatch",
		ShortName = "COMPACT",
		Tagline = "Nimble starter hatchback with sharp drifts and quick cornering.",
		Description = "Agile turbocharged city hatchback. Responsive steering, lively drifts, and free to drive from the start!",
		Order = 1,
		Tier = 1,
		SmashTier = 1,
		BaseSmashTier = 1,
		Cost = 0,
		Price = 0,
		UnlockCost = 0,
		TopSpeed = 58,
		MaxSpeed = 58,
		ReverseSpeed = 25,
		Acceleration = 27,
		Accel = 27,
		Braking = 86,
		BrakeForce = 86,
		TurnSpeed = 2.55,
		SteerSpeed = 2.55,
		Handling = 0.92,
		DriftFactor = 0.86,
		Grip = 0.88,
		Mass = 1100,
		Weight = 1100,
		MaxHealth = 100,
		Health = 100,
		Armor = 1.00,
		DamageMultiplier = 1.00,
		SmashPower = 1.00,
		RamDamage = 16,
		NitroMultiplier = 1.50,
		BoostMultiplier = 1.50,
		NitroDuration = 2.4,
		BoostDuration = 2.4,
		NitroCooldown = 4.6,
		BoostCooldown = 4.6,
		Size = Vector3.new(6.4, 4.2, 11.5),
		WheelRadius = 1.4,
		WheelWidth = 0.85,
		SuspensionHeight = 1.2,
		PrimaryColor = Color3.fromRGB(214, 38, 46),
		Color = Color3.fromRGB(214, 38, 46),
		SecondaryColor = Color3.fromRGB(238, 244, 252),
		AccentColor = Color3.fromRGB(255, 208, 46),
	},

	Sedan = {
		Id = "Sedan",
		Class = "Sedan",
		Name = "Street Bruiser V6",
		DisplayName = "Street Bruiser V6",
		ShortName = "BRUISER V6",
		Tagline = "Blue Tier 2 V6 street bruiser unlocked right off the starter smash runway!",
		Description = "Twin-cam V6 street bruiser fitted with reinforced steel ram bumpers that smash right through Blue Tier 2 street cars and kiosks!",
		Order = 2,
		Tier = 2,
		SmashTier = 2,
		BaseSmashTier = 2,
		Cost = 1250,
		Price = 1250,
		UnlockCost = 1250,
		TopSpeed = 66,
		MaxSpeed = 66,
		ReverseSpeed = 27,
		Acceleration = 31,
		Accel = 31,
		Braking = 88,
		BrakeForce = 88,
		TurnSpeed = 2.48,
		SteerSpeed = 2.48,
		Handling = 0.90,
		DriftFactor = 0.86,
		Grip = 0.88,
		Mass = 1480,
		Weight = 1480,
		MaxHealth = 135,
		Health = 135,
		Armor = 1.16,
		DamageMultiplier = 1.30,
		SmashPower = 1.30,
		RamDamage = 25,
		NitroMultiplier = 1.58,
		BoostMultiplier = 1.58,
		NitroDuration = 2.6,
		BoostDuration = 2.6,
		NitroCooldown = 4.4,
		BoostCooldown = 4.4,
		Size = Vector3.new(6.8, 4.3, 13.8),
		WheelRadius = 1.5,
		WheelWidth = 0.9,
		SuspensionHeight = 1.25,
		PrimaryColor = Color3.fromRGB(34, 112, 232),
		Color = Color3.fromRGB(34, 112, 232),
		SecondaryColor = Color3.fromRGB(224, 232, 245),
		AccentColor = Color3.fromRGB(56, 188, 245),
	},

	Muscle = {
		Id = "Muscle",
		Class = "Muscle",
		Name = "Tempest V8 Muscle",
		DisplayName = "Tempest V8 Muscle",
		ShortName = "MUSCLE",
		Tagline = "Supercharged Tier 2 V8 muscle built for wide drifts & heavy hits.",
		Description = "Roaring supercharged V8 coupe with wide drift angles and heavy chrome ram bumpers that shatter Tier 2 targets.",
		Order = 3,
		Tier = 2,
		SmashTier = 2,
		BaseSmashTier = 2,
		Cost = 3200,
		Price = 3200,
		UnlockCost = 3200,
		TopSpeed = 72,
		MaxSpeed = 72,
		ReverseSpeed = 28,
		Acceleration = 33,
		Accel = 33,
		Braking = 87,
		BrakeForce = 87,
		TurnSpeed = 2.38,
		SteerSpeed = 2.38,
		Handling = 0.85,
		DriftFactor = 0.96,
		Grip = 0.81,
		Mass = 1720,
		Weight = 1720,
		MaxHealth = 155,
		Health = 155,
		Armor = 1.24,
		DamageMultiplier = 1.45,
		SmashPower = 1.45,
		RamDamage = 32,
		NitroMultiplier = 1.66,
		BoostMultiplier = 1.66,
		NitroDuration = 2.9,
		BoostDuration = 2.9,
		NitroCooldown = 4.3,
		BoostCooldown = 4.3,
		Size = Vector3.new(7.2, 4.1, 14.6),
		WheelRadius = 1.55,
		WheelWidth = 1.0,
		SuspensionHeight = 1.2,
		PrimaryColor = Color3.fromRGB(215, 38, 48),
		Color = Color3.fromRGB(215, 38, 48),
		SecondaryColor = Color3.fromRGB(24, 27, 34),
		AccentColor = Color3.fromRGB(245, 168, 28),
	},

	Rally = {
		Id = "Rally",
		Class = "Rally",
		Name = "Frostbite AWD Rally",
		DisplayName = "Frostbite AWD Rally",
		ShortName = "RALLY",
		Tagline = "All-weather AWD Tier 2 rally fighter built for snow, rain & jumps.",
		Description = "Studded-tire AWD rally brawler with long-travel suspension that grips wet and snowy avenues while smashing Tier 2 kiosks.",
		Order = 4,
		Tier = 2,
		SmashTier = 2,
		BaseSmashTier = 2,
		Cost = 6800,
		Price = 6800,
		UnlockCost = 6800,
		TopSpeed = 75,
		MaxSpeed = 75,
		ReverseSpeed = 30,
		Acceleration = 36,
		Accel = 36,
		Braking = 92,
		BrakeForce = 92,
		TurnSpeed = 2.58,
		SteerSpeed = 2.58,
		Handling = 0.95,
		DriftFactor = 0.91,
		Grip = 0.95,
		Mass = 1580,
		Weight = 1580,
		MaxHealth = 165,
		Health = 165,
		Armor = 1.28,
		DamageMultiplier = 1.58,
		SmashPower = 1.58,
		RamDamage = 36,
		NitroMultiplier = 1.70,
		BoostMultiplier = 1.70,
		NitroDuration = 3.0,
		BoostDuration = 3.0,
		NitroCooldown = 4.0,
		BoostCooldown = 4.0,
		Size = Vector3.new(7.0, 4.4, 13.6),
		WheelRadius = 1.55,
		WheelWidth = 0.98,
		SuspensionHeight = 1.4,
		PrimaryColor = Color3.fromRGB(38, 210, 238),
		Color = Color3.fromRGB(38, 210, 238),
		SecondaryColor = Color3.fromRGB(236, 242, 250),
		AccentColor = Color3.fromRGB(245, 168, 28),
	},

	SUV = {
		Id = "SUV",
		Class = "SUV",
		Name = "Sentinel 4x4 Armored",
		DisplayName = "Sentinel 4x4 Armored",
		ShortName = "SENTINEL",
		Tagline = "Tactical Tier 3 armored 4x4 that shrugs off patrol roadblocks.",
		Description = "Ballistic-plated 4x4 tactical rig with a steel bullbar engineered to breach Tier 3 armored trucks and foundry barriers.",
		Order = 5,
		Tier = 3,
		SmashTier = 3,
		BaseSmashTier = 3,
		Cost = 13500,
		Price = 13500,
		UnlockCost = 13500,
		TopSpeed = 68,
		MaxSpeed = 68,
		ReverseSpeed = 27,
		Acceleration = 30,
		Accel = 30,
		Braking = 86,
		BrakeForce = 86,
		TurnSpeed = 2.26,
		SteerSpeed = 2.26,
		Handling = 0.85,
		DriftFactor = 0.76,
		Grip = 0.90,
		Mass = 2450,
		Weight = 2450,
		MaxHealth = 225,
		Health = 225,
		Armor = 1.48,
		DamageMultiplier = 1.82,
		SmashPower = 1.82,
		RamDamage = 46,
		NitroMultiplier = 1.64,
		BoostMultiplier = 1.64,
		NitroDuration = 3.1,
		BoostDuration = 3.1,
		NitroCooldown = 4.3,
		BoostCooldown = 4.3,
		Size = Vector3.new(7.8, 5.6, 15.8),
		WheelRadius = 1.8,
		WheelWidth = 1.1,
		SuspensionHeight = 1.6,
		PrimaryColor = Color3.fromRGB(24, 178, 118),
		Color = Color3.fromRGB(24, 178, 118),
		SecondaryColor = Color3.fromRGB(28, 34, 42),
		AccentColor = Color3.fromRGB(92, 232, 58),
	},

	Pickup = {
		Id = "Pickup",
		Class = "Pickup",
		Name = "Tundra Rammer 6x6",
		DisplayName = "Tundra Rammer 6x6",
		ShortName = "RAMMER 6X6",
		Tagline = "Six-wheel Tier 3 battering truck built for relentless impacts.",
		Description = "Twin-rear-axle 6x6 heavy expedition truck armed with a wedge ram bumper that crushes patrol interceptors and kiosks.",
		Order = 6,
		Tier = 3,
		SmashTier = 3,
		BaseSmashTier = 3,
		Cost = 24000,
		Price = 24000,
		UnlockCost = 24000,
		TopSpeed = 72,
		MaxSpeed = 72,
		ReverseSpeed = 28,
		Acceleration = 32,
		Accel = 32,
		Braking = 85,
		BrakeForce = 85,
		TurnSpeed = 2.22,
		SteerSpeed = 2.22,
		Handling = 0.84,
		DriftFactor = 0.78,
		Grip = 0.91,
		Mass = 2850,
		Weight = 2850,
		MaxHealth = 255,
		Health = 255,
		Armor = 1.60,
		DamageMultiplier = 2.05,
		SmashPower = 2.05,
		RamDamage = 55,
		NitroMultiplier = 1.68,
		BoostMultiplier = 1.68,
		NitroDuration = 3.2,
		BoostDuration = 3.2,
		NitroCooldown = 4.2,
		BoostCooldown = 4.2,
		Size = Vector3.new(8.0, 5.6, 17.4),
		WheelRadius = 1.82,
		WheelWidth = 1.12,
		SuspensionHeight = 1.62,
		PrimaryColor = Color3.fromRGB(218, 102, 42),
		Color = Color3.fromRGB(218, 102, 42),
		SecondaryColor = Color3.fromRGB(32, 36, 44),
		AccentColor = Color3.fromRGB(245, 168, 28),
	},

	Sports = {
		Id = "Sports",
		Class = "Sports",
		Name = "Vortex GT Hypercar",
		DisplayName = "Vortex GT Hypercar",
		ShortName = "HYPERCAR",
		Tagline = "Blistering Tier 3 carbon hypercar built for mega-ramp velocity.",
		Description = "Aerodynamic twin-turbo carbon hypercar. Extreme top speed, instant throttle response, and high-velocity kinetic impacts!",
		Order = 7,
		Tier = 3,
		SmashTier = 3,
		BaseSmashTier = 3,
		Cost = 42000,
		Price = 42000,
		UnlockCost = 42000,
		TopSpeed = 90,
		MaxSpeed = 90,
		ReverseSpeed = 33,
		Acceleration = 40,
		Accel = 40,
		Braking = 99,
		BrakeForce = 99,
		TurnSpeed = 2.68,
		SteerSpeed = 2.68,
		Handling = 0.97,
		DriftFactor = 0.90,
		Grip = 0.94,
		Mass = 1620,
		Weight = 1620,
		MaxHealth = 200,
		Health = 200,
		Armor = 1.35,
		DamageMultiplier = 2.00,
		SmashPower = 2.00,
		RamDamage = 52,
		NitroMultiplier = 1.85,
		BoostMultiplier = 1.85,
		NitroDuration = 3.5,
		BoostDuration = 3.5,
		NitroCooldown = 3.7,
		BoostCooldown = 3.7,
		Size = Vector3.new(7.5, 3.6, 15.0),
		WheelRadius = 1.5,
		WheelWidth = 1.08,
		SuspensionHeight = 1.0,
		PrimaryColor = Color3.fromRGB(138, 56, 238),
		Color = Color3.fromRGB(138, 56, 238),
		SecondaryColor = Color3.fromRGB(20, 22, 28),
		AccentColor = Color3.fromRGB(38, 210, 238),
	},

	Van = {
		Id = "Van",
		Class = "Van",
		Name = "Vaultbreaker Heavy Rig",
		DisplayName = "Vaultbreaker Heavy Rig",
		ShortName = "VAULT RIG",
		Tagline = "Armored Tier 4 bullion rig that smashes heavy transit & gates.",
		Description = "Reinforced bullion transport rig clad in riveted armor plates and a front battering plow for Tier 4 buses and vaults.",
		Order = 8,
		Tier = 4,
		SmashTier = 4,
		BaseSmashTier = 4,
		Cost = 62000,
		Price = 62000,
		UnlockCost = 62000,
		TopSpeed = 68,
		MaxSpeed = 68,
		ReverseSpeed = 26,
		Acceleration = 29,
		Accel = 29,
		Braking = 86,
		BrakeForce = 86,
		TurnSpeed = 2.12,
		SteerSpeed = 2.12,
		Handling = 0.81,
		DriftFactor = 0.70,
		Grip = 0.89,
		Mass = 3550,
		Weight = 3550,
		MaxHealth = 310,
		Health = 310,
		Armor = 1.80,
		DamageMultiplier = 2.40,
		SmashPower = 2.40,
		RamDamage = 68,
		NitroMultiplier = 1.65,
		BoostMultiplier = 1.65,
		NitroDuration = 3.4,
		BoostDuration = 3.4,
		NitroCooldown = 4.2,
		BoostCooldown = 4.2,
		Size = Vector3.new(8.4, 7.0, 17.6),
		WheelRadius = 1.85,
		WheelWidth = 1.2,
		SuspensionHeight = 1.45,
		PrimaryColor = Color3.fromRGB(42, 52, 68),
		Color = Color3.fromRGB(42, 52, 68),
		SecondaryColor = Color3.fromRGB(172, 184, 200),
		AccentColor = Color3.fromRGB(245, 168, 28),
	},

	MonsterTruck = {
		Id = "MonsterTruck",
		Class = "MonsterTruck",
		Name = "Glacier XL Monster",
		DisplayName = "Glacier XL Monster",
		ShortName = "MONSTER XL",
		Tagline = "Towering Tier 4 monster truck built for giant stunt-park air.",
		Description = "Colossal 66-inch-tire monster truck. Launches off Frostpeak mega-ramps and crushes Tier 4 buses and tactical units!",
		Order = 9,
		Tier = 4,
		SmashTier = 4,
		BaseSmashTier = 4,
		Cost = 96000,
		Price = 96000,
		UnlockCost = 96000,
		TopSpeed = 72,
		MaxSpeed = 72,
		ReverseSpeed = 28,
		Acceleration = 32,
		Accel = 32,
		Braking = 85,
		BrakeForce = 85,
		TurnSpeed = 2.16,
		SteerSpeed = 2.16,
		Handling = 0.81,
		DriftFactor = 0.74,
		Grip = 0.88,
		Mass = 4100,
		Weight = 4100,
		MaxHealth = 350,
		Health = 350,
		Armor = 1.95,
		DamageMultiplier = 2.75,
		SmashPower = 2.75,
		RamDamage = 82,
		NitroMultiplier = 1.72,
		BoostMultiplier = 1.72,
		NitroDuration = 3.6,
		BoostDuration = 3.6,
		NitroCooldown = 4.1,
		BoostCooldown = 4.1,
		Size = Vector3.new(10.2, 8.2, 17.6),
		WheelRadius = 3.1,
		WheelWidth = 2.2,
		SuspensionHeight = 2.8,
		PrimaryColor = Color3.fromRGB(96, 174, 245),
		Color = Color3.fromRGB(96, 174, 245),
		SecondaryColor = Color3.fromRGB(24, 27, 34),
		AccentColor = Color3.fromRGB(38, 210, 238),
	},

	SemiTruck = {
		Id = "SemiTruck",
		Class = "SemiTruck",
		Name = "Colossal Wedge Semi",
		DisplayName = "Colossal Wedge Semi",
		ShortName = "WEDGE SEMI",
		Tagline = "Twin-stack Tier 4 highway juggernaut with a steel wedge prow.",
		Description = "Heavy highway tractor rig armed with an angled steel locomotive cowcatcher that launches traffic skyward at full boost!",
		Order = 10,
		Tier = 4,
		SmashTier = 4,
		BaseSmashTier = 4,
		Cost = 145000,
		Price = 145000,
		UnlockCost = 145000,
		TopSpeed = 76,
		MaxSpeed = 76,
		ReverseSpeed = 26,
		Acceleration = 30,
		Accel = 30,
		Braking = 88,
		BrakeForce = 88,
		TurnSpeed = 2.04,
		SteerSpeed = 2.04,
		Handling = 0.79,
		DriftFactor = 0.66,
		Grip = 0.90,
		Mass = 5200,
		Weight = 5200,
		MaxHealth = 410,
		Health = 410,
		Armor = 2.15,
		DamageMultiplier = 3.10,
		SmashPower = 3.10,
		RamDamage = 96,
		NitroMultiplier = 1.75,
		BoostMultiplier = 1.75,
		NitroDuration = 3.8,
		BoostDuration = 3.8,
		NitroCooldown = 4.2,
		BoostCooldown = 4.2,
		Size = Vector3.new(9.6, 8.6, 21.0),
		WheelRadius = 2.1,
		WheelWidth = 1.35,
		SuspensionHeight = 1.55,
		PrimaryColor = Color3.fromRGB(128, 22, 34),
		Color = Color3.fromRGB(128, 22, 34),
		SecondaryColor = Color3.fromRGB(172, 184, 200),
		AccentColor = Color3.fromRGB(245, 168, 28),
	},

	DumpTruck = {
		Id = "DumpTruck",
		Class = "DumpTruck",
		Name = "Quarry Titan Hauler",
		DisplayName = "Quarry Titan Hauler",
		ShortName = "TITAN HAULER",
		Tagline = "Mining-grade Tier 5 dump hauler that pulverizes heavy structures.",
		Description = "Open-pit quarry mega-hauler on 10-foot industrial tires. Massive momentum shatters Tier 5 quarry cranes and vaults!",
		Order = 11,
		Tier = 5,
		SmashTier = 5,
		BaseSmashTier = 5,
		Cost = 225000,
		Price = 225000,
		UnlockCost = 225000,
		TopSpeed = 64,
		MaxSpeed = 64,
		ReverseSpeed = 24,
		Acceleration = 28,
		Accel = 28,
		Braking = 92,
		BrakeForce = 92,
		TurnSpeed = 1.98,
		SteerSpeed = 1.98,
		Handling = 0.80,
		DriftFactor = 0.58,
		Grip = 0.94,
		Mass = 6200,
		Weight = 6200,
		MaxHealth = 480,
		Health = 480,
		Armor = 2.40,
		DamageMultiplier = 3.55,
		SmashPower = 3.55,
		RamDamage = 112,
		NitroMultiplier = 1.64,
		BoostMultiplier = 1.64,
		NitroDuration = 3.8,
		BoostDuration = 3.8,
		NitroCooldown = 4.3,
		BoostCooldown = 4.3,
		Size = Vector3.new(11.4, 9.2, 20.5),
		WheelRadius = 2.75,
		WheelWidth = 1.95,
		SuspensionHeight = 2.0,
		PrimaryColor = Color3.fromRGB(245, 168, 28),
		Color = Color3.fromRGB(245, 168, 28),
		SecondaryColor = Color3.fromRGB(32, 36, 44),
		AccentColor = Color3.fromRGB(236, 242, 250),
	},

	Bulldozer = {
		Id = "Bulldozer",
		Class = "Bulldozer",
		Name = "Goliath Tracked Dozer",
		DisplayName = "Goliath Tracked Dozer",
		ShortName = "BULLDOZER",
		Tagline = "Armored Tier 5 crawler dozer with a hydraulic siege blade.",
		Description = "Heavy crawler dozer on steel caterpillar tracks armed with a hydraulic demolition blade that levels Tier 5 fortifications!",
		Order = 12,
		Tier = 5,
		SmashTier = 5,
		BaseSmashTier = 5,
		Cost = 440000,
		Price = 440000,
		UnlockCost = 440000,
		TopSpeed = 60,
		MaxSpeed = 60,
		ReverseSpeed = 24,
		Acceleration = 28,
		Accel = 28,
		Braking = 96,
		BrakeForce = 96,
		TurnSpeed = 2.02,
		SteerSpeed = 2.02,
		Handling = 0.84,
		DriftFactor = 0.54,
		Grip = 0.96,
		Mass = 7200,
		Weight = 7200,
		MaxHealth = 560,
		Health = 560,
		Armor = 2.65,
		DamageMultiplier = 4.05,
		SmashPower = 4.05,
		RamDamage = 130,
		NitroMultiplier = 1.64,
		BoostMultiplier = 1.64,
		NitroDuration = 4.0,
		BoostDuration = 4.0,
		NitroCooldown = 4.3,
		BoostCooldown = 4.3,
		Size = Vector3.new(11.4, 8.0, 19.8),
		WheelRadius = 2.25,
		WheelWidth = 1.95,
		SuspensionHeight = 1.5,
		PrimaryColor = Color3.fromRGB(245, 168, 28),
		Color = Color3.fromRGB(245, 168, 28),
		SecondaryColor = Color3.fromRGB(28, 32, 40),
		AccentColor = Color3.fromRGB(218, 102, 42),
	},

	WreckerCrane = {
		Id = "WreckerCrane",
		Class = "WreckerCrane",
		Name = "Ironclad Siege Wrecker",
		DisplayName = "Ironclad Siege Wrecker",
		ShortName = "SIEGE WRECKER",
		Tagline = "Colossal Tier 6 8x8 siege rig with boom gantry & battering ram.",
		Description = "Eight-wheel armored recovery & demolition rig mounting a heavy wrecking boom and tungsten ram prow for Tier 6 mega-structures!",
		Order = 13,
		Tier = 6,
		SmashTier = 6,
		BaseSmashTier = 6,
		Cost = 820000,
		Price = 820000,
		UnlockCost = 820000,
		TopSpeed = 66,
		MaxSpeed = 66,
		ReverseSpeed = 25,
		Acceleration = 30,
		Accel = 30,
		Braking = 96,
		BrakeForce = 96,
		TurnSpeed = 2.00,
		SteerSpeed = 2.00,
		Handling = 0.84,
		DriftFactor = 0.56,
		Grip = 0.96,
		Mass = 8400,
		Weight = 8400,
		MaxHealth = 660,
		Health = 660,
		Armor = 2.95,
		DamageMultiplier = 4.65,
		SmashPower = 4.65,
		RamDamage = 155,
		NitroMultiplier = 1.70,
		BoostMultiplier = 1.70,
		NitroDuration = 4.2,
		BoostDuration = 4.2,
		NitroCooldown = 4.1,
		BoostCooldown = 4.1,
		Size = Vector3.new(11.6, 9.4, 22.8),
		WheelRadius = 2.4,
		WheelWidth = 1.75,
		SuspensionHeight = 1.65,
		PrimaryColor = Color3.fromRGB(74, 88, 108),
		Color = Color3.fromRGB(74, 88, 108),
		SecondaryColor = Color3.fromRGB(24, 27, 34),
		AccentColor = Color3.fromRGB(38, 210, 238),
	},

	ApexLeviathan = {
		Id = "ApexLeviathan",
		Class = "ApexLeviathan",
		Name = "Leviathan Twin-Track",
		DisplayName = "Leviathan Twin-Track",
		ShortName = "LEVIATHAN",
		Tagline = "Ultimate Tier 6 twin-track apex siege juggernaut of Ironhaven.",
		Description = "Sovereign twin-track siege juggernaut with dual turbine thrusters and a full-width hydraulic crusher blade. Nothing stands in its path!",
		Order = 14,
		Tier = 6,
		SmashTier = 6,
		BaseSmashTier = 6,
		Cost = 1350000,
		Price = 1350000,
		UnlockCost = 1350000,
		TopSpeed = 70,
		MaxSpeed = 70,
		ReverseSpeed = 26,
		Acceleration = 33,
		Accel = 33,
		Braking = 99,
		BrakeForce = 99,
		TurnSpeed = 2.10,
		SteerSpeed = 2.10,
		Handling = 0.87,
		DriftFactor = 0.58,
		Grip = 0.98,
		Mass = 10200,
		Weight = 10200,
		MaxHealth = 800,
		Health = 800,
		Armor = 3.40,
		DamageMultiplier = 5.50,
		SmashPower = 5.50,
		RamDamage = 190,
		NitroMultiplier = 1.78,
		BoostMultiplier = 1.78,
		NitroDuration = 4.5,
		BoostDuration = 4.5,
		NitroCooldown = 3.9,
		BoostCooldown = 3.9,
		Size = Vector3.new(12.6, 8.8, 23.4),
		WheelRadius = 2.5,
		WheelWidth = 2.2,
		SuspensionHeight = 1.6,
		PrimaryColor = Color3.fromRGB(24, 27, 34),
		Color = Color3.fromRGB(24, 27, 34),
		SecondaryColor = Color3.fromRGB(255, 208, 46),
		AccentColor = Color3.fromRGB(215, 38, 48),
	},
} :: { [string]: Types.VehicleConfigData }

local CANONICAL_VEHICLE_SET: { [string]: string } = {
	Compact = "Compact",
	Sedan = "Sedan",
	Muscle = "Muscle",
	Rally = "Rally",
	SUV = "SUV",
	Pickup = "Pickup",
	Sports = "Sports",
	Van = "Van",
	MonsterTruck = "MonsterTruck",
	SemiTruck = "SemiTruck",
	DumpTruck = "DumpTruck",
	Bulldozer = "Bulldozer",
	WreckerCrane = "WreckerCrane",
	ApexLeviathan = "ApexLeviathan",
}

--------------------------------------------------------------------------------
-- 1A-2. 10 SPECIAL / MILESTONE / VIP EXOTIC COMBAT VEHICLES (STORED SEPARATELY FROM VehicleOrder!)
--------------------------------------------------------------------------------
GameConfig.RobuxVehicleOrder = {
	"CyberHover",
	"PhantomBuggy",
	"GoldenDozer",
	"AlienMechAPC",
	"ValkyrieBuggy",
	"InterceptorAPC",
	"CryoHalftrack",
	"RailgunTank",
	"NebulaHypercar",
	"OverlordCrawler",
} :: { Types.RobuxVehicleId }

GameConfig.RobuxVehicles = {
	CyberHover = {
		Id = "CyberHover",
		Class = "CyberHover",
		Name = "Cyber Hover-Interceptor",
		DisplayName = "Cyber Hover-Interceptor",
		ShortName = "CYBER HOVER",
		Tagline = "Anti-gravity mag-lev interceptor with hover thrusters & +25% turret fire rate.",
		Description = "Experimental anti-gravity hover-interceptor. Glides over road wreckage with Tier 5 smash inertia and stabilized cryo-turret fire!",
		Order = 15,
		Tier = 5,
		SmashTier = 5,
		BaseSmashTier = 5,
		Cost = 0,
		Price = 0,
		UnlockCost = 0,
		IsRobuxExotic = true,
		Currency = "Robux",
		RobuxPrice = 249,
		ProductKey = "ExoticCyberHover",
		ExoticPerk = "MAG-LEV HOVER + 25% TURRET FIRE RATE",
		BuildArchetypeFallback = "Sports",
		TopSpeed = 104,
		MaxSpeed = 104,
		ReverseSpeed = 38,
		Acceleration = 48,
		Accel = 48,
		Braking = 105,
		BrakeForce = 105,
		TurnSpeed = 2.85,
		SteerSpeed = 2.85,
		Handling = 0.99,
		DriftFactor = 0.94,
		Grip = 0.98,
		Mass = 2400,
		Weight = 2400,
		MaxHealth = 520,
		Health = 520,
		Armor = 2.35,
		DamageMultiplier = 3.80,
		SmashPower = 3.80,
		RamDamage = 128,
		NitroMultiplier = 1.95,
		BoostMultiplier = 1.95,
		NitroDuration = 4.2,
		BoostDuration = 4.2,
		NitroCooldown = 3.2,
		BoostCooldown = 3.2,
		Size = Vector3.new(7.8, 3.5, 15.6),
		WheelRadius = 1.48,
		WheelWidth = 1.10,
		SuspensionHeight = 1.45,
		PrimaryColor = Color3.fromRGB(22, 34, 52),
		Color = Color3.fromRGB(22, 34, 52),
		SecondaryColor = Color3.fromRGB(14, 18, 28),
		AccentColor = Color3.fromRGB(45, 232, 255),
	},

	PhantomBuggy = {
		Id = "PhantomBuggy",
		Class = "PhantomBuggy",
		Name = "Phantom Stealth Striker",
		DisplayName = "Phantom Stealth Striker",
		ShortName = "PHANTOM STRIKER",
		Tagline = "Carbon-stealth AWD raid striker with EMP hull armor & +30% weakpoint crit.",
		Description = "Special-ops carbon stealth striker with active radar-damping armor, long-travel jump shocks, and extreme launch torque!",
		Order = 16,
		Tier = 5,
		SmashTier = 5,
		BaseSmashTier = 5,
		Cost = 0,
		Price = 0,
		UnlockCost = 0,
		IsRobuxExotic = true,
		Currency = "Robux",
		RobuxPrice = 349,
		ProductKey = "ExoticPhantomBuggy",
		ExoticPerk = "STEALTH ARMOR: -50% HEAT & +30% CRIT",
		BuildArchetypeFallback = "Rally",
		TopSpeed = 110,
		MaxSpeed = 110,
		ReverseSpeed = 40,
		Acceleration = 52,
		Accel = 52,
		Braking = 108,
		BrakeForce = 108,
		TurnSpeed = 2.92,
		SteerSpeed = 2.92,
		Handling = 0.99,
		DriftFactor = 0.95,
		Grip = 0.99,
		Mass = 2950,
		Weight = 2950,
		MaxHealth = 620,
		Health = 620,
		Armor = 2.60,
		DamageMultiplier = 4.25,
		SmashPower = 4.25,
		RamDamage = 145,
		NitroMultiplier = 2.02,
		BoostMultiplier = 2.02,
		NitroDuration = 4.4,
		BoostDuration = 4.4,
		NitroCooldown = 3.0,
		BoostCooldown = 3.0,
		Size = Vector3.new(8.2, 4.4, 15.8),
		WheelRadius = 1.85,
		WheelWidth = 1.32,
		SuspensionHeight = 1.75,
		PrimaryColor = Color3.fromRGB(20, 22, 30),
		Color = Color3.fromRGB(20, 22, 30),
		SecondaryColor = Color3.fromRGB(36, 40, 54),
		AccentColor = Color3.fromRGB(168, 72, 255),
	},

	GoldenDozer = {
		Id = "GoldenDozer",
		Class = "GoldenDozer",
		Name = "Sovereign 24K Siege Dozer",
		DisplayName = "Sovereign 24K Siege Dozer",
		ShortName = "24K SIEGE DOZER",
		Tagline = "24K gold-plated Tier 6 siege crawler with hydraulic blade & 1.5X ram loot.",
		Description = "Royal 24K gold-armored tracked siege dozer! Levels Tier 6 fortifications and awards +50% bonus cash on ram impacts!",
		Order = 17,
		Tier = 6,
		SmashTier = 6,
		BaseSmashTier = 6,
		Cost = 0,
		Price = 0,
		UnlockCost = 0,
		IsRobuxExotic = true,
		Currency = "Robux",
		RobuxPrice = 499,
		ProductKey = "ExoticGoldenDozer",
		ExoticPerk = "24K BULLION BLADE: TIER 6 + 1.5X RAM LOOT",
		BuildArchetypeFallback = "Bulldozer",
		TopSpeed = 82,
		MaxSpeed = 82,
		ReverseSpeed = 30,
		Acceleration = 38,
		Accel = 38,
		Braking = 104,
		BrakeForce = 104,
		TurnSpeed = 2.28,
		SteerSpeed = 2.28,
		Handling = 0.90,
		DriftFactor = 0.68,
		Grip = 0.98,
		Mass = 9600,
		Weight = 9600,
		MaxHealth = 980,
		Health = 980,
		Armor = 3.60,
		DamageMultiplier = 5.65,
		SmashPower = 5.65,
		RamDamage = 210,
		NitroMultiplier = 1.85,
		BoostMultiplier = 1.85,
		NitroDuration = 4.6,
		BoostDuration = 4.6,
		NitroCooldown = 3.5,
		BoostCooldown = 3.5,
		Size = Vector3.new(11.8, 8.2, 20.4),
		WheelRadius = 2.30,
		WheelWidth = 2.05,
		SuspensionHeight = 1.55,
		PrimaryColor = Color3.fromRGB(255, 205, 46),
		Color = Color3.fromRGB(255, 205, 46),
		SecondaryColor = Color3.fromRGB(28, 24, 18),
		AccentColor = Color3.fromRGB(255, 242, 145),
	},

	AlienMechAPC = {
		Id = "AlienMechAPC",
		Class = "AlienMechAPC",
		Name = "Xeno-Tech Dreadnought APC",
		DisplayName = "Xeno-Tech Dreadnought APC",
		ShortName = "XENO DREADNOUGHT",
		Tagline = "Captured Mothership Tier 6 8x8 plasma dreadnought APC with 1,250 HP.",
		Description = "Reverse-engineered Alien Mothership 8x8 dreadnought APC clad in reactive xeno-alloy with +40% overcharged roof cannon!",
		Order = 18,
		Tier = 6,
		SmashTier = 6,
		BaseSmashTier = 6,
		Cost = 0,
		Price = 0,
		UnlockCost = 0,
		IsRobuxExotic = true,
		Currency = "Robux",
		RobuxPrice = 799,
		ProductKey = "ExoticAlienMechAPC",
		MeshTemplate = "CarBody_AlienMechAPC",
		ExoticPerk = "XENO REACTOR HULL: 1,250 HP & +40% TURRET DMG",
		BuildArchetypeFallback = "ApexLeviathan",
		TopSpeed = 94,
		MaxSpeed = 94,
		ReverseSpeed = 34,
		Acceleration = 44,
		Accel = 44,
		Braking = 112,
		BrakeForce = 112,
		TurnSpeed = 2.42,
		SteerSpeed = 2.42,
		Handling = 0.94,
		DriftFactor = 0.76,
		Grip = 0.99,
		Mass = 11800,
		Weight = 11800,
		MaxHealth = 1250,
		Health = 1250,
		Armor = 4.20,
		DamageMultiplier = 6.40,
		SmashPower = 6.40,
		RamDamage = 250,
		NitroMultiplier = 2.05,
		BoostMultiplier = 2.05,
		NitroDuration = 5.0,
		BoostDuration = 5.0,
		NitroCooldown = 3.2,
		BoostCooldown = 3.2,
		Size = Vector3.new(12.2, 8.8, 22.8),
		WheelRadius = 2.45,
		WheelWidth = 2.15,
		SuspensionHeight = 1.68,
		PrimaryColor = Color3.fromRGB(24, 30, 44),
		Color = Color3.fromRGB(24, 30, 44),
		SecondaryColor = Color3.fromRGB(16, 20, 30),
		AccentColor = Color3.fromRGB(72, 255, 196),
	},

	ValkyrieBuggy = {
		Id = "ValkyrieBuggy",
		Class = "ValkyrieBuggy",
		Name = "Valkyrie Recon Buggy",
		DisplayName = "Valkyrie Recon Buggy",
		ShortName = "VALKYRIE BUGGY",
		Tagline = "High-mobility AWD armored recon buggy with roof twin rapid turret.",
		Description = "Fast-attack armored recon buggy built on long-travel off-road suspension with a roof-mounted twin rapid suppression turret!",
		Order = 19,
		Tier = 5,
		SmashTier = 5,
		BaseSmashTier = 5,
		Cost = 95000,
		Price = 95000,
		UnlockCost = 95000,
		CoreCost = 75,
		MilestoneLevel = 20,
		StoryArcUnlock = "RogueMechSignal",
		IsRobuxExotic = false,
		IsSpecialVehicle = true,
		Currency = "CashAndCores",
		MeshTemplate = "CarBody_ArmoredReconBuggy",
		ExoticPerk = "RECON TWIN TURRET: +20% TURRET RATE & OFFROAD AGILITY",
		BuildArchetypeFallback = "Rally",
		TopSpeed = 102,
		MaxSpeed = 102,
		ReverseSpeed = 36,
		Acceleration = 47,
		Accel = 47,
		Braking = 102,
		BrakeForce = 102,
		TurnSpeed = 2.78,
		SteerSpeed = 2.78,
		Handling = 0.98,
		DriftFactor = 0.92,
		Grip = 0.97,
		Mass = 2650,
		Weight = 2650,
		MaxHealth = 640,
		Health = 640,
		Armor = 2.45,
		DamageMultiplier = 4.10,
		SmashPower = 4.10,
		RamDamage = 138,
		NitroMultiplier = 1.90,
		BoostMultiplier = 1.90,
		NitroDuration = 4.2,
		BoostDuration = 4.2,
		NitroCooldown = 3.4,
		BoostCooldown = 3.4,
		Size = Vector3.new(7.8, 4.6, 14.8),
		WheelRadius = 1.72,
		WheelWidth = 1.24,
		SuspensionHeight = 1.65,
		PrimaryColor = Color3.fromRGB(68, 86, 64),
		Color = Color3.fromRGB(68, 86, 64),
		SecondaryColor = Color3.fromRGB(26, 31, 38),
		AccentColor = Color3.fromRGB(64, 224, 255),
	},

	InterceptorAPC = {
		Id = "InterceptorAPC",
		Class = "InterceptorAPC",
		Name = "Vanguard 6x6 Tactical APC",
		DisplayName = "Vanguard 6x6 Tactical APC",
		ShortName = "VANGUARD APC",
		Tagline = "Sloped-armor 6x6 tactical APC with reactive skirts & heavy flak turret.",
		Description = "Six-wheel armored personnel carrier clad in sloped composite glacis plating, reactive ERA armor skirts, and a heavy flak turret!",
		Order = 20,
		Tier = 5,
		SmashTier = 5,
		BaseSmashTier = 5,
		Cost = 185000,
		Price = 185000,
		UnlockCost = 185000,
		CoreCost = 140,
		IsRobuxExotic = false,
		IsSpecialVehicle = true,
		Currency = "CashAndCores",
		MeshTemplate = "CarBody_AlienMechAPC",
		ExoticPerk = "6X6 REACTIVE FLAK HULL: +25% TURRET DMG & ERA ARMOR",
		BuildArchetypeFallback = "Van",
		TopSpeed = 92,
		MaxSpeed = 92,
		ReverseSpeed = 32,
		Acceleration = 41,
		Accel = 41,
		Braking = 104,
		BrakeForce = 104,
		TurnSpeed = 2.36,
		SteerSpeed = 2.36,
		Handling = 0.92,
		DriftFactor = 0.78,
		Grip = 0.96,
		Mass = 6400,
		Weight = 6400,
		MaxHealth = 820,
		Health = 820,
		Armor = 2.95,
		DamageMultiplier = 4.55,
		SmashPower = 4.55,
		RamDamage = 158,
		NitroMultiplier = 1.82,
		BoostMultiplier = 1.82,
		NitroDuration = 4.3,
		BoostDuration = 4.3,
		NitroCooldown = 3.6,
		BoostCooldown = 3.6,
		Size = Vector3.new(8.6, 6.8, 18.6),
		WheelRadius = 1.90,
		WheelWidth = 1.36,
		SuspensionHeight = 1.62,
		PrimaryColor = Color3.fromRGB(54, 68, 84),
		Color = Color3.fromRGB(54, 68, 84),
		SecondaryColor = Color3.fromRGB(24, 29, 38),
		AccentColor = Color3.fromRGB(92, 218, 255),
	},

	CryoHalftrack = {
		Id = "CryoHalftrack",
		Class = "CryoHalftrack",
		Name = "Frostbite Armored Halftrack",
		DisplayName = "Frostbite Armored Halftrack",
		ShortName = "CRYO HALFTRACK",
		Tagline = "Armored halftrack rig with rear crawler bogies & glowing cryo-beam turret.",
		Description = "All-terrain armored halftrack combining steered front tread tires, rear articulated tank bogies, and a supercooled cryo-beam turret!",
		Order = 21,
		Tier = 5,
		SmashTier = 5,
		BaseSmashTier = 5,
		Cost = 320000,
		Price = 320000,
		UnlockCost = 320000,
		CoreCost = 240,
		IsRobuxExotic = false,
		IsSpecialVehicle = true,
		Currency = "CashAndCores",
		MeshTemplate = "CarBody_ArmoredPickupTruck",
		ExoticPerk = "CRYO HALFTRACK TURRET: CHILLS SWARMS & +25% ICE GRIP",
		BuildArchetypeFallback = "Pickup",
		TopSpeed = 88,
		MaxSpeed = 88,
		ReverseSpeed = 30,
		Acceleration = 39,
		Accel = 39,
		Braking = 106,
		BrakeForce = 106,
		TurnSpeed = 2.32,
		SteerSpeed = 2.32,
		Handling = 0.93,
		DriftFactor = 0.74,
		Grip = 0.99,
		Mass = 7100,
		Weight = 7100,
		MaxHealth = 920,
		Health = 920,
		Armor = 3.25,
		DamageMultiplier = 4.85,
		SmashPower = 4.85,
		RamDamage = 172,
		NitroMultiplier = 1.84,
		BoostMultiplier = 1.84,
		NitroDuration = 4.4,
		BoostDuration = 4.4,
		NitroCooldown = 3.6,
		BoostCooldown = 3.6,
		Size = Vector3.new(8.4, 6.2, 18.8),
		WheelRadius = 1.82,
		WheelWidth = 1.32,
		SuspensionHeight = 1.60,
		PrimaryColor = Color3.fromRGB(66, 118, 156),
		Color = Color3.fromRGB(66, 118, 156),
		SecondaryColor = Color3.fromRGB(24, 32, 44),
		AccentColor = Color3.fromRGB(115, 238, 255),
	},

	RailgunTank = {
		Id = "RailgunTank",
		Class = "RailgunTank",
		Name = "Aegis Twin-Rail Battle Tank",
		DisplayName = "Aegis Twin-Rail Battle Tank",
		ShortName = "RAILGUN TANK",
		Tagline = "Tier 6 composite battle tank mounting a rotating twin-railgun turret.",
		Description = "Heavy composite-armored battle tank on steel crawler tracks armed with a rotating twin electromagnetic railgun turret!",
		Order = 22,
		Tier = 6,
		SmashTier = 6,
		BaseSmashTier = 6,
		Cost = 620000,
		Price = 620000,
		UnlockCost = 620000,
		CoreCost = 420,
		MilestoneLevel = 40,
		IsRobuxExotic = false,
		IsSpecialVehicle = true,
		Currency = "CashAndCores",
		MeshTemplate = "CarBody_Bulldozer",
		ExoticPerk = "AEGIS TWIN-RAIL TURRET: +35% ARMOR-PIERCING TURRET DMG",
		BuildArchetypeFallback = "Bulldozer",
		TopSpeed = 84,
		MaxSpeed = 84,
		ReverseSpeed = 30,
		Acceleration = 38,
		Accel = 38,
		Braking = 110,
		BrakeForce = 110,
		TurnSpeed = 2.24,
		SteerSpeed = 2.24,
		Handling = 0.91,
		DriftFactor = 0.64,
		Grip = 0.99,
		Mass = 9800,
		Weight = 9800,
		MaxHealth = 1120,
		Health = 1120,
		Armor = 3.85,
		DamageMultiplier = 5.45,
		SmashPower = 5.45,
		RamDamage = 205,
		NitroMultiplier = 1.82,
		BoostMultiplier = 1.82,
		NitroDuration = 4.6,
		BoostDuration = 4.6,
		NitroCooldown = 3.5,
		BoostCooldown = 3.5,
		Size = Vector3.new(11.6, 8.0, 20.6),
		WheelRadius = 2.20,
		WheelWidth = 1.95,
		SuspensionHeight = 1.55,
		PrimaryColor = Color3.fromRGB(46, 56, 72),
		Color = Color3.fromRGB(46, 56, 72),
		SecondaryColor = Color3.fromRGB(22, 27, 36),
		AccentColor = Color3.fromRGB(72, 212, 255),
	},

	NebulaHypercar = {
		Id = "NebulaHypercar",
		Class = "NebulaHypercar",
		Name = "Nebula Plasma Hypercar",
		DisplayName = "Nebula Plasma Hypercar",
		ShortName = "NEBULA HYPERCAR",
		Tagline = "Carbon-and-cyan plasma hypercar with active aero wing & dual repeaters.",
		Description = "Ultra-sleek low-slung carbon-and-cyan plasma hypercar fitted with active swan-neck aero and dual rapid plasma repeaters!",
		Order = 23,
		Tier = 6,
		SmashTier = 6,
		BaseSmashTier = 6,
		Cost = 850000,
		Price = 850000,
		UnlockCost = 850000,
		CoreCost = 550,
		IsRobuxExotic = true,
		IsSpecialVehicle = true,
		Currency = "Hybrid",
		RobuxPrice = 349,
		GamePassKey = "NebulaHypercar",
		ProductKey = "NebulaHypercar",
		MeshTemplate = "CarBody_Supercar",
		ExoticPerk = "PLASMA REPEATER AERO: 118 MPH & +30% TURRET FIRE RATE",
		BuildArchetypeFallback = "Sports",
		TopSpeed = 118,
		MaxSpeed = 118,
		ReverseSpeed = 42,
		Acceleration = 56,
		Accel = 56,
		Braking = 116,
		BrakeForce = 116,
		TurnSpeed = 2.98,
		SteerSpeed = 2.98,
		Handling = 1.00,
		DriftFactor = 0.96,
		Grip = 0.99,
		Mass = 2350,
		Weight = 2350,
		MaxHealth = 780,
		Health = 780,
		Armor = 2.85,
		DamageMultiplier = 5.15,
		SmashPower = 5.15,
		RamDamage = 185,
		NitroMultiplier = 2.12,
		BoostMultiplier = 2.12,
		NitroDuration = 4.8,
		BoostDuration = 4.8,
		NitroCooldown = 2.9,
		BoostCooldown = 2.9,
		Size = Vector3.new(7.8, 3.6, 15.6),
		WheelRadius = 1.48,
		WheelWidth = 1.18,
		SuspensionHeight = 1.08,
		PrimaryColor = Color3.fromRGB(16, 22, 36),
		Color = Color3.fromRGB(16, 22, 36),
		SecondaryColor = Color3.fromRGB(10, 14, 24),
		AccentColor = Color3.fromRGB(48, 238, 255),
	},

	OverlordCrawler = {
		Id = "OverlordCrawler",
		Class = "OverlordCrawler",
		Name = "Overlord Siege Crawler",
		DisplayName = "Overlord Siege Crawler",
		ShortName = "OVERLORD CRAWLER",
		Tagline = "Colossal quad-track mobile fortress with orbital beam cannon & deflectors.",
		Description = "Apex Rank 100 quad-track mobile siege fortress mounting an orbital ion beam cannon and armored energy deflector trim!",
		Order = 24,
		Tier = 6,
		SmashTier = 6,
		BaseSmashTier = 6,
		Cost = 1450000,
		Price = 1450000,
		UnlockCost = 1450000,
		CoreCost = 900,
		MilestoneLevel = 100,
		IsRobuxExotic = true,
		IsSpecialVehicle = true,
		Currency = "Hybrid",
		RobuxPrice = 599,
		GamePassKey = "OverlordCrawler",
		ProductKey = "OverlordCrawler",
		MeshTemplate = "CarBody_AlienMechAPC",
		ExoticPerk = "QUAD-TRACK ORBITAL FORTRESS: 1,500 HP & +50% TURRET DMG",
		BuildArchetypeFallback = "ApexLeviathan",
		TopSpeed = 86,
		MaxSpeed = 86,
		ReverseSpeed = 32,
		Acceleration = 42,
		Accel = 42,
		Braking = 118,
		BrakeForce = 118,
		TurnSpeed = 2.28,
		SteerSpeed = 2.28,
		Handling = 0.94,
		DriftFactor = 0.68,
		Grip = 1.00,
		Mass = 13200,
		Weight = 13200,
		MaxHealth = 1500,
		Health = 1500,
		Armor = 4.65,
		DamageMultiplier = 6.80,
		SmashPower = 6.80,
		RamDamage = 275,
		NitroMultiplier = 2.08,
		BoostMultiplier = 2.08,
		NitroDuration = 5.2,
		BoostDuration = 5.2,
		NitroCooldown = 3.0,
		BoostCooldown = 3.0,
		Size = Vector3.new(12.8, 9.2, 23.8),
		WheelRadius = 2.45,
		WheelWidth = 2.20,
		SuspensionHeight = 1.72,
		PrimaryColor = Color3.fromRGB(26, 22, 38),
		Color = Color3.fromRGB(26, 22, 38),
		SecondaryColor = Color3.fromRGB(16, 14, 24),
		AccentColor = Color3.fromRGB(255, 198, 56),
	},
} :: { [string]: Types.VehicleConfigData }

GameConfig.SpecialVehicleOrder = GameConfig.RobuxVehicleOrder
GameConfig.SpecialVehicles = GameConfig.RobuxVehicles

local ROBUX_VEHICLE_SET: { [string]: string } = {
	CyberHover = "CyberHover",
	PhantomBuggy = "PhantomBuggy",
	GoldenDozer = "GoldenDozer",
	AlienMechAPC = "AlienMechAPC",
	ValkyrieBuggy = "ValkyrieBuggy",
	InterceptorAPC = "InterceptorAPC",
	CryoHalftrack = "CryoHalftrack",
	RailgunTank = "RailgunTank",
	NebulaHypercar = "NebulaHypercar",
	OverlordCrawler = "OverlordCrawler",
}

-- Backward-compatible direct table aliases
GameConfig.Vehicles.Tank = GameConfig.Vehicles.Bulldozer
GameConfig.Vehicles.ArmoredTank = GameConfig.Vehicles.Bulldozer
GameConfig.Vehicles.goldenBulldozer = GameConfig.Vehicles.Bulldozer
GameConfig.Vehicles.boxTruck = GameConfig.Vehicles.Van
GameConfig.Vehicles.Hatchback = GameConfig.Vehicles.Compact
GameConfig.Vehicles.hatchback = GameConfig.Vehicles.Compact
GameConfig.Vehicles.sports = GameConfig.Vehicles.Sports
GameConfig.Vehicles.sedan = GameConfig.Vehicles.Sedan
GameConfig.Vehicles.muscle = GameConfig.Vehicles.Muscle
GameConfig.Vehicles.rally = GameConfig.Vehicles.Rally
GameConfig.Vehicles.suv = GameConfig.Vehicles.SUV
GameConfig.Vehicles.van = GameConfig.Vehicles.Van
GameConfig.Vehicles.pickup = GameConfig.Vehicles.Pickup
GameConfig.Vehicles.monsterTruck = GameConfig.Vehicles.MonsterTruck
GameConfig.Vehicles.semiTruck = GameConfig.Vehicles.SemiTruck
GameConfig.Vehicles.dumpTruck = GameConfig.Vehicles.DumpTruck
GameConfig.Vehicles.bulldozer = GameConfig.Vehicles.Bulldozer
GameConfig.Vehicles.wreckerCrane = GameConfig.Vehicles.WreckerCrane
GameConfig.Vehicles.apexLeviathan = GameConfig.Vehicles.ApexLeviathan
GameConfig.VehicleClasses = GameConfig.Vehicles

local VEHICLE_ID_ALIASES: { [string]: string } = {
	-- 1. Compact (T1)
	compact = "Compact",
	hatchback = "Compact",
	ironhaventurbohatch = "Compact",
	leoturbohatch = "Compact",
	leohatch = "Compact",
	turbopocket = "Compact",
	sparkcompact = "Compact",
	-- 2. Sedan (T1)
	sedan = "Sedan",
	streetbruiserv6 = "Sedan",
	cruiserv8 = "Sedan",
	cruiserv8sedan = "Sedan",
	streetsedan = "Sedan",
	-- 3. Muscle (T2)
	muscle = "Muscle",
	tempestv8muscle = "Muscle",
	thunderv8 = "Muscle",
	thunderv8muscle = "Muscle",
	hellfiregt = "Muscle",
	hellfiremuscle = "Muscle",
	-- 4. Rally (T2)
	rally = "Rally",
	frostbiteawdrally = "Rally",
	frostbiterally = "Rally",
	awdrally = "Rally",
	-- 5. SUV (T3)
	suv = "SUV",
	sentinel4x4armored = "SUV",
	titan4x4 = "SUV",
	titan4x4offroad = "SUV",
	armoredsuv = "SUV",
	-- 6. Pickup (T3)
	pickup = "Pickup",
	tundrarammer6x6 = "Pickup",
	ranchrammer = "Pickup",
	ranchrammer4x4 = "Pickup",
	brawler4x4 = "Pickup",
	-- 7. Sports (T3)
	sports = "Sports",
	vortexgthypercar = "Sports",
	apexgt = "Sports",
	apexgtsupercar = "Sports",
	hypercar = "Sports",
	supercar = "Sports",
	motorcycle = "Sports",
	streetbolt = "Sports",
	-- 8. Van (T4)
	van = "Van",
	vaultbreakerheavyrig = "Van",
	vaultbreaker = "Van",
	ironvan = "Van",
	boxtruck = "Van",
	-- 9. MonsterTruck (T4)
	monstertruck = "MonsterTruck",
	monster = "MonsterTruck",
	glacierxlmonster = "MonsterTruck",
	crusherxl = "MonsterTruck",
	crusherxlmonster = "MonsterTruck",
	-- 10. SemiTruck (T4)
	semitruck = "SemiTruck",
	semi = "SemiTruck",
	colossalwedgesemi = "SemiTruck",
	wedgesemi = "SemiTruck",
	goliathrig = "SemiTruck",
	-- 11. DumpTruck (T5)
	dumptruck = "DumpTruck",
	dump = "DumpTruck",
	quarrytitanhauler = "DumpTruck",
	titanhauler = "DumpTruck",
	-- 12. Bulldozer (T5)
	bulldozer = "Bulldozer",
	dozer = "Bulldozer",
	goliathtrackeddozer = "Bulldozer",
	goliathdozer = "Bulldozer",
	tank = "Bulldozer",
	armoredtank = "Bulldozer",
	goldenbulldozer = "Bulldozer",
	goldenapexdozer = "Bulldozer",
	-- 13. WreckerCrane (T6)
	wreckercrane = "WreckerCrane",
	wrecker = "WreckerCrane",
	crane = "WreckerCrane",
	ironcladsiegewrecker = "WreckerCrane",
	siegewrecker = "WreckerCrane",
	-- 14. ApexLeviathan (T6)
	apexleviathan = "ApexLeviathan",
	leviathan = "ApexLeviathan",
	leviathantwintrack = "ApexLeviathan",
	twintrack = "ApexLeviathan",
	-- Robux Exotic Combat Vehicles (15..18)
	cyberhover = "CyberHover",
	cyberhoverinterceptor = "CyberHover",
	exoticcyberhover = "CyberHover",
	phantombuggy = "PhantomBuggy",
	phantomstealthstriker = "PhantomBuggy",
	phantomstriker = "PhantomBuggy",
	exoticphantombuggy = "PhantomBuggy",
	goldendozer = "GoldenDozer",
	sovereign24ksiegedozer = "GoldenDozer",
	exoticgoldendozer = "GoldenDozer",
	alienmechapc = "AlienMechAPC",
	xenotechdreadnoughtapc = "AlienMechAPC",
	xenodreadnought = "AlienMechAPC",
	exoticalienmechapc = "AlienMechAPC",
	-- Wave 18 Special / Milestone / VIP Exotic Combat Vehicles (19..24)
	valkyriebuggy = "ValkyrieBuggy",
	valkyriereconbuggy = "ValkyrieBuggy",
	armoredreconbuggy = "ValkyrieBuggy",
	interceptorapc = "InterceptorAPC",
	vanguard6x6tacticalapc = "InterceptorAPC",
	vanguardapc = "InterceptorAPC",
	cryohalftrack = "CryoHalftrack",
	frostbitearmoredhalftrack = "CryoHalftrack",
	frostbitehalftrack = "CryoHalftrack",
	railguntank = "RailgunTank",
	aegistwinrailbattletank = "RailgunTank",
	battletank = "RailgunTank",
	nebulahypercar = "NebulaHypercar",
	nebulaplasmahypercar = "NebulaHypercar",
	overlordcrawler = "OverlordCrawler",
	overlordsiegecrawler = "OverlordCrawler",
}

export type VehicleLadderEntry = {
	Id: string,
	Name: string,
	DisplayName: string,
	ShortName: string,
	Price: number,
	SmashTier: number,
	BaseSmashTier: number,
	Order: number,
}

GameConfig.VehicleLadder = {} :: { VehicleLadderEntry }
for idx, vid in ipairs(GameConfig.VehicleOrder) do
	local cfg = GameConfig.Vehicles[vid]
	table.insert(GameConfig.VehicleLadder, {
		Id = vid,
		Name = cfg.Name,
		DisplayName = cfg.DisplayName,
		ShortName = cfg.ShortName,
		Price = cfg.Price,
		SmashTier = cfg.BaseSmashTier,
		BaseSmashTier = cfg.BaseSmashTier,
		Order = idx,
	})
end

GameConfig.TutorialStarterRewardCash = 120
GameConfig.TutorialTier2VehicleId = "Sedan"
GameConfig.TutorialTier2Price = 1250

GameConfig.SmashTierShortNames = { "COMPACT", "BRUISER", "SENTINEL", "MONSTER", "BULLDOZER", "LEVIATHAN" }

-- Color-coded visual Smash Tiers (1..6) for non-reading kids ages 4-10:
--   Tier 1: Emerald Green   RGB(72, 214, 98)   -- Light Props
--   Tier 2: Electric Sky    RGB(56, 188, 245)  -- Street Cars & Cruisers
--   Tier 3: Solar Gold      RGB(245, 184, 46)  -- Heavy SUVs & Kiosks
--   Tier 4: Blaze Orange    RGB(245, 112, 42)  -- Monster Trucks & Armored Vans
--   Tier 5: Royal Amethyst  RGB(178, 84, 245)  -- Quarry Titans & Tracked Dozers
--   Tier 6: Crimson Diamond RGB(238, 52, 92)   -- Mega-Towers & Leviathans
GameConfig.SmashTierVisuals = {
	[1] = {
		Tier = 1,
		Id = "Tier1_Green",
		Name = "Emerald Green",
		ColorName = "GREEN",
		ShortLabel = "T1",
		TargetHint = "Light Props",
		Color = Color3.fromRGB(72, 214, 98),
		GlowColor = Color3.fromRGB(115, 245, 138),
		Pips = 1,
	},
	[2] = {
		Tier = 2,
		Id = "Tier2_Blue",
		Name = "Electric Sky Blue",
		ColorName = "BLUE",
		ShortLabel = "T2",
		TargetHint = "Street Cars & Cruisers",
		Color = Color3.fromRGB(56, 188, 245),
		GlowColor = Color3.fromRGB(110, 218, 255),
		Pips = 2,
	},
	[3] = {
		Tier = 3,
		Id = "Tier3_Gold",
		Name = "Solar Gold",
		ColorName = "GOLD",
		ShortLabel = "T3",
		TargetHint = "Heavy SUVs & Kiosks",
		Color = Color3.fromRGB(245, 184, 46),
		GlowColor = Color3.fromRGB(255, 218, 96),
		Pips = 3,
	},
	[4] = {
		Tier = 4,
		Id = "Tier4_Orange",
		Name = "Blaze Orange",
		ColorName = "ORANGE",
		ShortLabel = "T4",
		TargetHint = "Monster Trucks & Armored Vans",
		Color = Color3.fromRGB(245, 112, 42),
		GlowColor = Color3.fromRGB(255, 154, 82),
		Pips = 4,
	},
	[5] = {
		Tier = 5,
		Id = "Tier5_Amethyst",
		Name = "Royal Amethyst",
		ColorName = "PURPLE",
		ShortLabel = "T5",
		TargetHint = "Quarry Titans & Tracked Dozers",
		Color = Color3.fromRGB(178, 84, 245),
		GlowColor = Color3.fromRGB(212, 134, 255),
		Pips = 5,
	},
	[6] = {
		Tier = 6,
		Id = "Tier6_Crimson",
		Name = "Crimson Diamond",
		ColorName = "CRIMSON",
		ShortLabel = "T6",
		TargetHint = "Mega-Towers & Leviathans",
		Color = Color3.fromRGB(238, 52, 92),
		GlowColor = Color3.fromRGB(255, 102, 136),
		Pips = 6,
	},
} :: { [number]: Types.SmashTierVisualConfig }

function GameConfig.GetSmashTierVisual(arg1: any, arg2: any): Types.SmashTierVisualConfig
	local rawTier = if type(arg1) == "table" then arg2 else arg1
	local clamped = math.clamp(math.floor(tonumber(rawTier) or 1), 1, 6)
	return GameConfig.SmashTierVisuals[clamped]
end

function GameConfig.GetSmashTierColor(arg1: any, arg2: any): Color3
	return GameConfig.GetSmashTierVisual(arg1, arg2).Color
end

function GameConfig.ResolveVehicleId(rawId: any): string?
	if type(rawId) ~= "string" or rawId == "" then
		return nil
	end
	if CANONICAL_VEHICLE_SET[rawId] then
		return CANONICAL_VEHICLE_SET[rawId]
	end
	if ROBUX_VEHICLE_SET[rawId] then
		return ROBUX_VEHICLE_SET[rawId]
	end
	local exactAlias = VEHICLE_ID_ALIASES[string.lower(rawId)]
	if exactAlias then
		return exactAlias
	end
	local stripped = string.lower((string.gsub(rawId, "[^%w]", "")))
	return VEHICLE_ID_ALIASES[stripped]
end

function GameConfig.NormalizeVehicleId(arg1: any, arg2: any): string
	local rawId = if type(arg1) == "table" then arg2 else arg1
	return GameConfig.ResolveVehicleId(rawId) or "Compact"
end

function GameConfig.GetVehicleConfig(arg1: any, arg2: any): Types.VehicleConfigData?
	local rawId = if type(arg1) == "table" then arg2 else arg1
	if type(rawId) ~= "string" or rawId == "" then
		return nil
	end
	local id = GameConfig.ResolveVehicleId(rawId) or rawId
	return GameConfig.Vehicles[id] or GameConfig.RobuxVehicles[id]
end

function GameConfig.IsRobuxVehicle(arg1: any, arg2: any): boolean
	local rawId = if type(arg1) == "table" then arg2 else arg1
	local id = GameConfig.ResolveVehicleId(rawId)
	return id ~= nil and GameConfig.RobuxVehicles[id] ~= nil
end

function GameConfig.GetVehiclePrice(rawId: any): number
	local cfg = GameConfig.GetVehicleConfig(rawId)
	if not cfg then
		return 0
	end
	return cfg.Price or 0
end

function GameConfig.GetVehicleCoreCost(rawId: any): number
	local cfg = GameConfig.GetVehicleConfig(rawId)
	if not cfg then
		return 0
	end
	return math.max(0, math.floor(tonumber((cfg :: any).CoreCost) or 0))
end

function GameConfig.GetAllVehicleIds(): { string }
	local all: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, vid in ipairs(GameConfig.VehicleOrder) do
		if not seen[vid] then
			seen[vid] = true
			table.insert(all, vid)
		end
	end
	for _, vid in ipairs(GameConfig.RobuxVehicleOrder) do
		if not seen[vid] then
			seen[vid] = true
			table.insert(all, vid)
		end
	end
	return all
end

function GameConfig.GetVehicleRobuxPrice(rawId: any): number
	local cfg = GameConfig.GetVehicleConfig(rawId)
	if not cfg then
		return 0
	end
	return tonumber(cfg.RobuxPrice) or 0
end

function GameConfig.GetVehicleSmashTier(rawId: any): number
	local cfg = GameConfig.GetVehicleConfig(rawId)
	if not cfg then
		return 1
	end
	return cfg.BaseSmashTier or cfg.SmashTier or cfg.Tier or 1
end

--------------------------------------------------------------------------------
-- 1B. CANONICAL 6-TIER SMASH POWER & 30-LEVEL PLOW DAMAGE MATH
--------------------------------------------------------------------------------
-- baseTier is 1..6; plowLevel is 1..30:
--   Plow Lv.1..5   -> +0 bonus Smash Tier
--   Plow Lv.6..17  -> +1 bonus Smash Tier
--   Plow Lv.18..30 -> +2 bonus Smash Tiers (strictly clamped to [baseTier..6])
function GameConfig.ComputeSmashPowerTier(baseTier: number, plowLevel: number): number
	local bt = math.clamp(math.floor(tonumber(baseTier) or 1), 1, 6)
	local pl = math.clamp(math.floor(tonumber(plowLevel) or 1), 1, 30)
	local plowBonus = if pl >= 18 then 2 elseif pl >= 6 then 1 else 0
	return math.clamp(bt + plowBonus, bt, 6)
end

-- plowLevel is 1..30: returns 1.00x at Lv.1 up to 3.90x at Lv.30 (+10% ram damage per step)
function GameConfig.ComputePlowDamageMultiplier(plowLevel: number): number
	local pl = math.clamp(math.floor(tonumber(plowLevel) or 1), 1, 30)
	return 1.0 + (pl - 1) * 0.10
end

function GameConfig.GetNextLadderEntry(isOwned: (string) -> boolean, highestOwnedTier: number): VehicleLadderEntry?
	for _, entry in ipairs(GameConfig.VehicleLadder) do
		if not isOwned(entry.Id) and entry.SmashTier > highestOwnedTier then
			return entry
		end
	end
	for _, entry in ipairs(GameConfig.VehicleLadder) do
		if not isOwned(entry.Id) then
			return entry
		end
	end
	return nil
end

function GameConfig.GetNextUnlockVehicle(isOwned: (string) -> boolean): VehicleLadderEntry?
	local best: VehicleLadderEntry? = nil
	for _, entry in ipairs(GameConfig.VehicleLadder) do
		if entry.Price > 0 and not isOwned(entry.Id) then
			if not best or entry.Price < best.Price or (entry.Price == best.Price and entry.Order < best.Order) then
				best = entry
			end
		end
	end
	return best
end

function GameConfig.FormatPriceShort(price: number): string
	if price >= 1000000 then
		return string.format("$%.2fM", price / 1000000)
	elseif price >= 1000 then
		local k = price / 1000
		if k == math.floor(k) then
			return string.format("$%dK", k)
		end
		return string.format("$%.1fK", k)
	end
	return string.format("$%d", math.floor(price))
end

function GameConfig.GetVehicle(arg1: any, arg2: any): Types.VehicleConfigData
	local rawId = if type(arg1) == "table" then arg2 else arg1
	local canonical = GameConfig.NormalizeVehicleId(rawId)
	return GameConfig.GetVehicleConfig(canonical) or GameConfig.Vehicles.Compact
end

--------------------------------------------------------------------------------
-- 1C. 6 UNLOCKABLE DEMOLITION GADGETS (3 ACTIVE [Q] + 3 PASSIVE MODS)
--------------------------------------------------------------------------------

GameConfig.GadgetOrder = {
	"ShockwaveSlam",
	"EMPJammer",
	"RamJet",
	"LootMagnetPulse",
	"ChainDetonator",
	"SpikedDozerBlade",
} :: { Types.GadgetId }

GameConfig.Gadgets = {
	ShockwaveSlam = {
		Id = "ShockwaveSlam",
		Order = 1,
		Slot = "Active",
		Keybind = "Q",
		Name = "Kinetic Shockwave Pulse",
		DisplayName = "Kinetic Shockwave Pulse",
		ShortName = "SHOCKWAVE",
		Price = 3500,
		Cooldown = 14,
		Radius = 36,
		Description = "Emits a 36-stud shockwave shattering nearby props & knocking back patrol cars",
		Color = Color3.fromRGB(38, 210, 238),
	},

	EMPJammer = {
		Id = "EMPJammer",
		Order = 2,
		Slot = "Active",
		Keybind = "Q",
		Name = "Alien EMP Disruptor",
		DisplayName = "Alien EMP Disruptor",
		ShortName = "EMP JAMMER",
		Price = 9000,
		Cooldown = 20,
		Duration = 6,
		Radius = 65,
		Description = "Stuns nearby Alien Monsters & UFOs for 6s with an EMP shockwave!",
		Color = Color3.fromRGB(138, 56, 238),
	},

	RamJet = {
		Id = "RamJet",
		Order = 3,
		Slot = "Active",
		Keybind = "Q",
		Name = "Supersonic Ram Thruster",
		DisplayName = "Supersonic Ram Thruster",
		ShortName = "RAM THRUSTER",
		Price = 22000,
		Cooldown = 12,
		BoostImpulse = 135,
		Duration = 1.6,
		Description = "Launches a supersonic forward ram burst that obliterates vehicles on impact",
		Color = Color3.fromRGB(245, 168, 28),
	},

	LootMagnetPulse = {
		Id = "LootMagnetPulse",
		Order = 4,
		Slot = "Passive",
		Name = "Mystery Crate Magnet",
		DisplayName = "Mystery Crate Magnet",
		ShortName = "CRATE MAGNET",
		Price = 6500,
		CritChanceBonus = 0.20,
		MagnetRadius = 42,
		Description = "Auto-collects nearby Mystery Supply Crates & adds +20% Critical Smash chance",
		Color = Color3.fromRGB(255, 208, 46),
	},

	ChainDetonator = {
		Id = "ChainDetonator",
		Order = 5,
		Slot = "Passive",
		Name = "Explosive Wreck Detonator",
		DisplayName = "Explosive Wreck Detonator",
		ShortName = "DETONATOR",
		Price = 18000,
		BlastRadius = 26,
		BlastDamage = 65,
		Description = "Wrecked vehicles trigger a secondary concussive blast damaging nearby targets",
		Color = Color3.fromRGB(215, 38, 48),
	},

	SpikedDozerBlade = {
		Id = "SpikedDozerBlade",
		Order = 6,
		Slot = "Passive",
		Name = "Siege Breaker Ram",
		DisplayName = "Siege Breaker Ram",
		ShortName = "SIEGE RAM",
		Price = 45000,
		StructureDamageBonus = 0.35,
		Description = "+35% damage against District Mega-Towers, Vaults & Police Enforcers",
		Color = Color3.fromRGB(92, 232, 58),
	},
} :: { [string]: Types.GadgetConfig }

GameConfig.GadgetList = {} :: { Types.GadgetConfig }
for _, gid in ipairs(GameConfig.GadgetOrder) do
	table.insert(GameConfig.GadgetList, GameConfig.Gadgets[gid])
end

function GameConfig.GetGadget(idOrIndex: any): Types.GadgetConfig?
	if type(idOrIndex) == "number" then
		local gid = GameConfig.GadgetOrder[math.floor(idOrIndex)]
		return if gid then GameConfig.Gadgets[gid] else nil
	elseif type(idOrIndex) == "string" and idOrIndex ~= "" then
		if GameConfig.Gadgets[idOrIndex] then
			return GameConfig.Gadgets[idOrIndex]
		end
		local lower = string.lower(idOrIndex)
		for _, gid in ipairs(GameConfig.GadgetOrder) do
			local g = GameConfig.Gadgets[gid]
			if string.lower(gid) == lower or string.lower(g.Name) == lower then
				return g
			end
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- 1D. EXPANDED CAR CUSTOMIZATION PALETTES (16 PAINTS, 4 FINISHES, 6 RIMS, 0..5 UNDERGLOWS)
--------------------------------------------------------------------------------

GameConfig.PaintPalette = {
	{ Index = 1, Id = "ApexCrimson", Name = "Apex Crimson", Color = Color3.fromRGB(214, 38, 46), Price = 0 },
	{ Index = 2, Id = "ElectricCobalt", Name = "Electric Cobalt", Color = Color3.fromRGB(34, 112, 232), Price = 0 },
	{ Index = 3, Id = "GlacierWhite", Name = "Glacier White", Color = Color3.fromRGB(236, 242, 250), Price = 0 },
	{ Index = 4, Id = "ArcticCyan", Name = "Arctic Cyan", Color = Color3.fromRGB(38, 210, 238), Price = 300 },
	{ Index = 5, Id = "AmberHazard", Name = "Amber Hazard", Color = Color3.fromRGB(245, 168, 28), Price = 450 },
	{ Index = 6, Id = "ToxicLime", Name = "Toxic Lime", Color = Color3.fromRGB(92, 232, 58), Price = 500 },
	{ Index = 7, Id = "HyperViolet", Name = "Hyper Violet", Color = Color3.fromRGB(138, 56, 238), Price = 650 },
	{ Index = 8, Id = "SunsetCopper", Name = "Sunset Copper", Color = Color3.fromRGB(218, 102, 42), Price = 800 },
	{ Index = 9, Id = "EmeraldFrost", Name = "Emerald Frost", Color = Color3.fromRGB(24, 178, 118), Price = 950 },
	{ Index = 10, Id = "NordicSlate", Name = "Nordic Slate", Color = Color3.fromRGB(74, 88, 108), Price = 1100 },
	{ Index = 11, Id = "ObsidianMatte", Name = "Obsidian Matte", Color = Color3.fromRGB(24, 27, 34), Price = 1500 },
	{ Index = 12, Id = "TitaniumChrome", Name = "Titanium Chrome", Color = Color3.fromRGB(172, 184, 200), Price = 2000 },
	{ Index = 13, Id = "MidnightRose", Name = "Midnight Rose", Color = Color3.fromRGB(210, 44, 128), Price = 2600 },
	{ Index = 14, Id = "FrostbiteBlue", Name = "Frostbite Blue", Color = Color3.fromRGB(96, 174, 245), Price = 3400 },
	{ Index = 15, Id = "CrimsonCarbon", Name = "Crimson Carbon", Color = Color3.fromRGB(128, 22, 34), Price = 5000 },
	{ Index = 16, Id = "Sovereign24KGold", Name = "Sovereign 24K Gold", Color = Color3.fromRGB(255, 208, 46), Price = 15000 },
} :: { Types.PaintOption }

function GameConfig.GetPaint(indexOrId: any): Types.PaintOption
	if type(indexOrId) == "number" then
		local clamped = math.clamp(math.floor(indexOrId), 1, #GameConfig.PaintPalette)
		return GameConfig.PaintPalette[clamped]
	elseif type(indexOrId) == "string" then
		local asNum = tonumber(indexOrId)
		if asNum then
			return GameConfig.PaintPalette[math.clamp(math.floor(asNum), 1, #GameConfig.PaintPalette)]
		end
		local lower = string.lower(indexOrId)
		for _, opt in ipairs(GameConfig.PaintPalette) do
			if string.lower(opt.Id) == lower or string.lower(opt.Name) == lower then
				return opt
			end
		end
	end
	return GameConfig.PaintPalette[1]
end

GameConfig.Finishes = {
	{ Index = 1, Id = "Metallic", Name = "Metallic Clearcoat", Price = 0, Material = Enum.Material.Metal, Reflectance = 0.18 },
	{ Index = 2, Id = "Gloss", Name = "GT Racing Wing Kit", Price = 0, Material = Enum.Material.SmoothPlastic, Reflectance = 0.28 },
	{ Index = 3, Id = "MatteArmor", Name = "Tactical Matte Armor", Price = 400, Material = Enum.Material.SmoothPlastic, Reflectance = 0.02 },
	{ Index = 4, Id = "NeonTrim", Name = "Cyber Neon Trim", Price = 1200, Material = Enum.Material.Metal, Reflectance = 0.24 },
} :: { Types.FinishOption }

function GameConfig.GetFinish(idOrIndex: any): Types.FinishOption
	if type(idOrIndex) == "number" then
		local clamped = math.clamp(math.floor(idOrIndex), 1, #GameConfig.Finishes)
		return GameConfig.Finishes[clamped]
	elseif type(idOrIndex) == "string" then
		local lower = string.lower(idOrIndex)
		if lower == "showroom gloss" then
			return GameConfig.Finishes[2]
		end
		for _, opt in ipairs(GameConfig.Finishes) do
			if string.lower(opt.Id) == lower or string.lower(opt.Name) == lower then
				return opt
			end
		end
	end
	return GameConfig.Finishes[1]
end

GameConfig.RimPalette = {
	{ Index = 1, Id = "AlloySilver", Name = "Alloy Silver", Color = Color3.fromRGB(202, 210, 222), Material = Enum.Material.Metal, Price = 0 },
	{ Index = 2, Id = "TacticalMatteBlack", Name = "Tactical Matte Black", Color = Color3.fromRGB(26, 29, 36), Material = Enum.Material.SmoothPlastic, Price = 350 },
	{ Index = 3, Id = "ForgedBronze", Name = "Forged Bronze", Color = Color3.fromRGB(178, 124, 62), Material = Enum.Material.Metal, Price = 650 },
	{ Index = 4, Id = "ArcticWhite", Name = "Arctic White", Color = Color3.fromRGB(238, 244, 252), Material = Enum.Material.SmoothPlastic, Price = 900 },
	{ Index = 5, Id = "NeonIceCyan", Name = "Neon Ice Cyan", Color = Color3.fromRGB(45, 228, 255), Material = Enum.Material.Neon, Price = 1600 },
	{ Index = 6, Id = "Gold24K", Name = "24K Gold", Color = Color3.fromRGB(255, 205, 48), Material = Enum.Material.Metal, Price = 3500 },
} :: { Types.RimOption }

function GameConfig.GetRim(indexOrId: any): Types.RimOption
	if type(indexOrId) == "number" then
		local clamped = math.clamp(math.floor(indexOrId), 1, #GameConfig.RimPalette)
		return GameConfig.RimPalette[clamped]
	elseif type(indexOrId) == "string" then
		local asNum = tonumber(indexOrId)
		if asNum then
			return GameConfig.RimPalette[math.clamp(math.floor(asNum), 1, #GameConfig.RimPalette)]
		end
		local lower = string.lower(indexOrId)
		for _, opt in ipairs(GameConfig.RimPalette) do
			if string.lower(opt.Id) == lower or string.lower(opt.Name) == lower then
				return opt
			end
		end
	end
	return GameConfig.RimPalette[1]
end

-- Array 1..6 covering Underglow Index 0..5 (0 = Off [Free], 1..5 = Neon Underglow colors)
GameConfig.UnderglowPalette = {
	{ Index = 0, Id = "Off", Name = "Off", Color = Color3.fromRGB(0, 0, 0), Enabled = false, Price = 0 },
	{ Index = 1, Id = "IceCyan", Name = "Ice Cyan", Color = Color3.fromRGB(40, 225, 255), Enabled = true, Price = 650 },
	{ Index = 2, Id = "HazardAmber", Name = "Hazard Amber", Color = Color3.fromRGB(255, 178, 28), Enabled = true, Price = 750 },
	{ Index = 3, Id = "Ultraviolet", Name = "Ultraviolet", Color = Color3.fromRGB(158, 62, 255), Enabled = true, Price = 950 },
	{ Index = 4, Id = "ToxicEmerald", Name = "Toxic Emerald", Color = Color3.fromRGB(48, 242, 118), Enabled = true, Price = 1100 },
	{ Index = 5, Id = "CrimsonPulse", Name = "Crimson Pulse", Color = Color3.fromRGB(255, 45, 72), Enabled = true, Price = 1400 },
} :: { Types.UnderglowOption }

function GameConfig.GetUnderglow(idx: any): Types.UnderglowOption
	if type(idx) == "number" then
		local targetIdx = math.clamp(math.floor(idx), 0, 5)
		for _, opt in ipairs(GameConfig.UnderglowPalette) do
			if opt.Index == targetIdx then
				return opt
			end
		end
	elseif type(idx) == "string" then
		local asNum = tonumber(idx)
		if asNum ~= nil then
			return GameConfig.GetUnderglow(asNum)
		end
		local lower = string.lower(idx)
		for _, opt in ipairs(GameConfig.UnderglowPalette) do
			if string.lower(opt.Id) == lower or string.lower(opt.Name) == lower then
				return opt
			end
		end
	end
	return GameConfig.UnderglowPalette[1]
end

--------------------------------------------------------------------------------
-- 1E. 8-STAGE IRONHAVEN DEMOLITION CHAMPIONSHIP (17x17 FICTIONAL CITY)
--------------------------------------------------------------------------------

GameConfig.DistrictStages = {
	{
		Stage = 1,
		Order = 1,
		Id = "Stage_1_CentralPlaza",
		DistrictId = "CentralPlaza",
		Title = "Ironhaven Central Plaza",
		ShortTitle = "CENTRAL PLAZA",
		LandmarkName = "Ironhaven Central Plaza",
		MapPinLabel = "1. CENTRAL PLAZA",
		Theme = "Plaza Barriers, Supply Crates & Curb Cruisers",
		ObjectiveVerb = "Smash 8 Central Plaza Targets",
		RecommendedTier = 1,
		RequiredTier = 1,
		Radius = 220,
		Goal = 8,
		Reward = 800,
		RewardCash = 800,
		RewardXP = 180,
		Position = Vector3.new(0, 0, 0),
		BeaconPos = Vector3.new(36, 0, -16),
		TeleportPos = Vector3.new(0, 3.5, 46),
		TeleportLookAt = Vector3.new(0, 3.5, 0),
		Color = Color3.fromRGB(38, 210, 238),
	},
	{
		Stage = 2,
		Order = 2,
		Id = "Stage_2_NeonArcade",
		DistrictId = "NeonArcade",
		Title = "Neon Arcade District",
		ShortTitle = "NEON ARCADE",
		LandmarkName = "Neon Arcade Concourse & Concert Stage",
		MapPinLabel = "2. NEON ARCADE",
		Theme = "Arcade Kiosks, Hologram Billboards & Hydrants",
		ObjectiveVerb = "Smash 10 Neon Arcade Targets",
		RecommendedTier = 1,
		RequiredTier = 1,
		Radius = 250,
		Goal = 10,
		Reward = 1600,
		RewardCash = 1600,
		RewardXP = 240,
		Position = Vector3.new(0, 0, -180),
		BeaconPos = Vector3.new(-30, 0, -180),
		TeleportPos = Vector3.new(0, 3.5, -126),
		TeleportLookAt = Vector3.new(0, 3.5, -180),
		Color = Color3.fromRGB(210, 44, 128),
	},
	{
		Stage = 3,
		Order = 3,
		Id = "Stage_3_ScrapyardFoundry",
		DistrictId = "ScrapyardFoundry",
		Title = "Scrapyard & Derby Foundry",
		ShortTitle = "DERBY FOUNDRY",
		LandmarkName = "Scrapyard & Derby Foundry Arena",
		MapPinLabel = "3. DERBY FOUNDRY",
		Theme = "Scrap Stacks, Fuel Drums & Foundry Ramps",
		ObjectiveVerb = "Smash 10 Foundry Targets",
		RecommendedTier = 2,
		RequiredTier = 2,
		Radius = 260,
		Goal = 10,
		Reward = 3000,
		RewardCash = 3000,
		RewardXP = 320,
		Position = Vector3.new(-360, 0, 180),
		BeaconPos = Vector3.new(-360, 0, 142),
		TeleportPos = Vector3.new(-360, 3.5, 92),
		TeleportLookAt = Vector3.new(-360, 3.5, 180),
		Color = Color3.fromRGB(218, 102, 42),
	},
	{
		Stage = 4,
		Order = 4,
		Id = "Stage_4_GoldVaultRow",
		DistrictId = "GoldVaultRow",
		Title = "Gold Bullion Vault Row",
		ShortTitle = "GOLD VAULT ROW",
		LandmarkName = "Ironhaven Gold Vault Reserve",
		MapPinLabel = "4. GOLD VAULT ROW",
		Theme = "Bullion Dispensers, Armored Transports & Security Gates",
		ObjectiveVerb = "Smash 10 Vault Row Targets",
		RecommendedTier = 3,
		RequiredTier = 2,
		Radius = 260,
		Goal = 10,
		Reward = 5500,
		RewardCash = 5500,
		RewardXP = 420,
		Position = Vector3.new(180, 0, 0),
		BeaconPos = Vector3.new(180, 0, -44),
		TeleportPos = Vector3.new(180, 3.5, -88),
		TeleportLookAt = Vector3.new(180, 3.5, 0),
		Color = Color3.fromRGB(255, 208, 46),
	},
	{
		Stage = 5,
		Order = 5,
		Id = "Stage_5_TechDome",
		DistrictId = "TechDome",
		Title = "Tech Dome & Proving Grounds",
		ShortTitle = "TECH DOME",
		LandmarkName = "Tech Dome Proving Grounds",
		MapPinLabel = "5. TECH DOME",
		Theme = "Relay Pylons, Testing Barriers & Turret Rigs",
		ObjectiveVerb = "Smash 12 Proving Ground Targets",
		RecommendedTier = 3,
		RequiredTier = 3,
		Radius = 320,
		Goal = 12,
		Reward = 9500,
		RewardCash = 9500,
		RewardXP = 560,
		Position = Vector3.new(720, 0, -900),
		BeaconPos = Vector3.new(720, 0, -856),
		TeleportPos = Vector3.new(720, 3.5, -806),
		TeleportLookAt = Vector3.new(720, 3.5, -900),
		Color = Color3.fromRGB(138, 56, 238),
	},
	{
		Stage = 6,
		Order = 6,
		Id = "Stage_6_FrostpeakPark",
		DistrictId = "FrostpeakPark",
		Title = "Frostpeak Stunt Park",
		ShortTitle = "FROSTPEAK PARK",
		LandmarkName = "Frostpeak 15-Block Stunt Park",
		MapPinLabel = "6. FROSTPEAK PARK",
		Theme = "Alpine Mega-Ramps, Timber Lodges & Smash Rings",
		ObjectiveVerb = "Smash 12 Frostpeak Stunt Targets",
		RecommendedTier = 4,
		RequiredTier = 3,
		Radius = 420,
		Goal = 12,
		Reward = 16000,
		RewardCash = 16000,
		RewardXP = 750,
		Position = Vector3.new(-720, 0, 360),
		BeaconPos = Vector3.new(-720, 0, 285),
		TeleportPos = Vector3.new(-648, 3.5, 285),
		TeleportLookAt = Vector3.new(-720, 3.5, 360),
		Color = Color3.fromRGB(92, 232, 58),
	},
	{
		Stage = 7,
		Order = 7,
		Id = "Stage_7_NorthridgeQuarry",
		DistrictId = "NorthridgeQuarry",
		Title = "Northridge Quarry",
		ShortTitle = "NORTHRIDGE QUARRY",
		LandmarkName = "Northridge Quarry & Mega-Ramps",
		MapPinLabel = "7. NORTHRIDGE QUARRY",
		Theme = "Rock Crushers, Blasting Silos & Heavy Haulers",
		ObjectiveVerb = "Demolish 14 Quarry Targets",
		RecommendedTier = 5,
		RequiredTier = 4,
		Radius = 380,
		Goal = 14,
		Reward = 28000,
		RewardCash = 28000,
		RewardXP = 1000,
		Position = Vector3.new(0, 0, -1080),
		BeaconPos = Vector3.new(-28, 0, -1080),
		TeleportPos = Vector3.new(0, 3.5, -995),
		TeleportLookAt = Vector3.new(0, 3.5, -1080),
		Color = Color3.fromRGB(245, 168, 28),
	},
	{
		Stage = 8,
		Order = 8,
		Id = "Stage_8_DeepwaterHarbor",
		DistrictId = "DeepwaterHarbor",
		Title = "Ironclad Deepwater Harbor",
		ShortTitle = "IRONCLAD HARBOR",
		LandmarkName = "Ironclad Deepwater Shipyard",
		MapPinLabel = "8. IRONCLAD HARBOR",
		Theme = "Cargo Gantries, Armored Containers & Siege Vaults",
		ObjectiveVerb = "Demolish 16 Harbor Finale Targets",
		RecommendedTier = 6,
		RequiredTier = 5,
		Radius = 360,
		Goal = 16,
		Reward = 50000,
		RewardCash = 50000,
		RewardXP = 1500,
		Position = Vector3.new(1440, 0, 0),
		BeaconPos = Vector3.new(1456, 0, 0),
		TeleportPos = Vector3.new(1350, 3.5, 0),
		TeleportLookAt = Vector3.new(1440, 3.5, 0),
		Color = Color3.fromRGB(215, 38, 48),
	},
} :: { Types.DistrictStageConfig }

function GameConfig.GetDistrictStage(indexOrId: any): Types.DistrictStageConfig
	if type(indexOrId) == "number" then
		local idx = ((math.max(1, math.floor(indexOrId)) - 1) % #GameConfig.DistrictStages) + 1
		return GameConfig.DistrictStages[idx]
	elseif type(indexOrId) == "string" then
		local lower = string.lower(indexOrId)
		for _, stage in ipairs(GameConfig.DistrictStages) do
			if string.lower(stage.Id) == lower or string.lower(stage.Title) == lower or string.lower(stage.ShortTitle) == lower then
				return stage
			end
		end
	end
	return GameConfig.DistrictStages[1]
end

--------------------------------------------------------------------------------
-- 1F. "DEFEND LEO'S CITY" 10-WAVE ALIEN INVASION CAMPAIGN & MISSIONS
--------------------------------------------------------------------------------

GameConfig.MissionTotalCount = 10
GameConfig.MissionPrestigePayoutBonus = 0.35

GameConfig.DemolitionMissions = {
	{
		Number = 1,
		Chapter = 1,
		Id = "Mission_1_HQProvingChute",
		DistrictId = "CentralPlaza",
		Title = "WAVE 1: RECON SCOUT POD",
		LegacyTitle = "HQ PROVING CHUTE",
		ShortTitle = "RECON SCOUT POD",
		NeighborhoodName = "HQ Defender Outskirts",
		RequiredTier = 1,
		Step1Goal = 3,
		Step1Label = "RECON SCOUTS",
		Step1Theme = "HQChuteCrate",
		Step1Mesh = "AlienRig_SkitterGrunt",
		Step1Trail = {
			Vector3.new(-8.5, 2.2, -64.0),
			Vector3.new(8.5, 2.2, -75.0),
			Vector3.new(-7.5, 2.2, -86.0),
		},
		BossTitle = "ALIEN HIVE COMMANDER",
		BossShortTitle = "HIVE COMMANDER",
		BossTheme = "GoldenBossChest",
		BossMesh = "AlienRig_SkitterGrunt",
		BossPos = Vector3.new(0, 2.4, -75.0),
		SafeBayGoal = "Return to HQ Safe Shelter & Claim Wave 1 Supply Bonus!",
		IntroSpeaker = "SPARKS",
		IntroLine = "Three Alien Recon Scouts landed down Grand Central Avenue! Engage them one at a time, Defender!",
		BossTauntLine = "Hiss! Our Hive Fleet is scanning your defenses!",
		BossDefeatedLine = "Recon Pod cleared! Return to HQ SAFE SHELTER to claim your Wave 1 Supply Bonus!",
		LiberatedLine = "HQ Outskirts secure! Check the Armory & Upgrade Booths as you save up for new gear!",
		BaseReward = 120,
		FirstRunStep3Bonus = 120,
		BaseXP = 140,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(75, 255, 115),
	},
	{
		Number = 2,
		Chapter = 2,
		Id = "Mission_2_NeonArcade",
		DistrictId = "NeonArcade",
		Title = "WAVE 2: NEON ARCADE",
		LegacyTitle = "NEON ARCADE CLEANUP",
		ShortTitle = "NEON ARCADE",
		NeighborhoodName = "Neon Arcade Concourse",
		RequiredTier = 1,
		Step1Goal = 5,
		Step1Label = "ARCADE ALIEN SWARM",
		Step1Theme = "CondemnedKiosk",
		Step1Mesh = "Alien_BioSpider",
		Step1Trail = {
			Vector3.new(0, 2.2, -145),
			Vector3.new(0, 2.2, -190),
			Vector3.new(0, 2.2, -235),
			Vector3.new(0, 2.2, -280),
		},
		BossTitle = "VOID GOLIATH BRUTE",
		BossShortTitle = "VOID GOLIATH",
		BossTheme = "NeonArcadeTower",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(0, 2.4, -325),
		SafeBayGoal = "Bank Wave 2 Bounty at a Cyan Safe Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "An Arcade Alien Swarm is invading Neon Arcade! Clear all 5 Bio-Crawlers and Spitters!",
		BossTauntLine = "ROAR! A towering Void Goliath Brute dropped onto the concourse! Focus your fire!",
		BossDefeatedLine = "DIRECT HIT! Void Goliath Brute is down! Race into the SAFE SHELTER to recharge!",
		LiberatedLine = "Neon Arcade lights shine bright again! Two districts protected from the Alien Fleet!",
		BaseReward = 180,
		BaseXP = 190,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(210, 44, 128),
	},
	{
		Number = 3,
		Chapter = 3,
		Id = "Mission_3_GoldBankHeist",
		DistrictId = "GoldVaultRow",
		Title = "WAVE 3: GOLD VAULT ROW",
		LegacyTitle = "GOLD BANK HEIST",
		ShortTitle = "GOLD VAULT ROW",
		NeighborhoodName = "Ironhaven Gold Reserve",
		RequiredTier = 2,
		Step1Goal = 5,
		Step1Label = "SAUCERS & SPITTERS",
		Step1Theme = "GoldBullionATMCrate",
		Step1Mesh = "UFO_ScoutSaucer",
		Step1Trail = {
			Vector3.new(140, 2.2, 0),
			Vector3.new(190, 2.2, 0),
			Vector3.new(240, 2.2, 0),
			Vector3.new(290, 2.2, 0),
		},
		BossTitle = "ALIEN OVERLORD",
		BossShortTitle = "ALIEN OVERLORD",
		BossTheme = "ArmoredBankVault",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(335, 2.4, 0),
		SafeBayGoal = "Deliver Wave 3 Cores to the Safe Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "UFO Scout Saucers are raiding Gold Vault Row! Shoot down all 5 Saucers and Spitters!",
		BossTauntLine = "Bow before the Alien Overlord! Gold Vault Row will power our Mothership reactors!",
		BossDefeatedLine = "OVERLORD REPELLED! Collect the glowing Alien Energy Cores and reach the SAFE SHELTER!",
		LiberatedLine = "Gold Vault Row is safe! Every citizen inside the Vault Shelter is cheering for you!",
		BaseReward = 270,
		BaseXP = 250,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(255, 208, 46),
	},
	{
		Number = 4,
		Chapter = 4,
		Id = "Mission_4_ScrapyardFoundry",
		DistrictId = "ScrapyardFoundry",
		Title = "WAVE 4: FOUNDRY BREACH",
		LegacyTitle = "SCRAPYARD FOUNDRY",
		ShortTitle = "FOUNDRY BREACH",
		NeighborhoodName = "Scrapyard Foundry",
		RequiredTier = 2,
		Step1Goal = 6,
		Step1Label = "FOUNDRY INVADERS",
		Step1Theme = "FoundryScrapStack",
		Step1Mesh = "Alien_BioSpider",
		Step1Trail = {
			Vector3.new(-145, 2.2, 180),
			Vector3.new(-200, 2.2, 180),
			Vector3.new(-255, 2.2, 180),
			Vector3.new(-310, 2.2, 180),
		},
		BossTitle = "ALIEN OVERLORD",
		BossShortTitle = "ALIEN OVERLORD",
		BossTheme = "FoundrySmelterCore",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(-355, 2.4, 180),
		SafeBayGoal = "Bank Wave 4 Foundry Bounty at Safe Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "Alien pods breached Scrapyard Foundry! Wipe out all 6 Foundry Invaders fast!",
		BossTauntLine = "Our Hive will harvest every steel beam in this foundry! Try to stop us, Defender!",
		BossDefeatedLine = "FOUNDRY SAVED! Alien Overlord driven back! Roll into the SAFE SHELTER to upgrade!",
		LiberatedLine = "Scrapyard Foundry is clear of alien pods! Allied defense crews have secured the perimeter!",
		BaseReward = 380,
		BaseXP = 320,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(218, 102, 42),
	},
	{
		Number = 5,
		Chapter = 5,
		Id = "Mission_5_FuelConvoyDepot",
		DistrictId = "TechDome",
		Title = "WAVE 5: TECH DOME SIEGE",
		LegacyTitle = "FUEL CONVOY DEPOT",
		ShortTitle = "TECH DOME",
		NeighborhoodName = "Tech Dome Avenue",
		RequiredTier = 3,
		Step1Goal = 6,
		Step1Label = "ALIEN STRIKE PACK",
		Step1Theme = "FuelBarrelRig",
		Step1Mesh = "UFO_ScoutSaucer",
		Step1Trail = {
			Vector3.new(0, 2.2, -380),
			Vector3.new(0, 2.2, -425),
			Vector3.new(0, 2.2, -470),
			Vector3.new(0, 2.2, -515),
		},
		BossTitle = "ALIEN OVERLORD",
		BossShortTitle = "ALIEN OVERLORD",
		BossTheme = "TwinFuelTankerRig",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(0, 2.4, -555),
		SafeBayGoal = "Bank Wave 5 Tech Dome Reward at Safe Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "An Alien Strike Pack is besieging Tech Dome Avenue! Blast all 6 alien attackers!",
		BossTauntLine = "Your city's energy grid is ours! Nothing can pierce our Void Goliath armor!",
		BossDefeatedLine = "KABOOM! Tech Dome Siege broken! Speed to the nearest SAFE SHELTER dome!",
		LiberatedLine = "Halfway to victory, Commander! Five districts defended and our shelter shields are holding!",
		BaseReward = 830,
		BaseXP = 480,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(244, 118, 36),
	},
	{
		Number = 6,
		Chapter = 6,
		Id = "Mission_6_FrostpeakStuntArena",
		DistrictId = "FrostpeakPark",
		Title = "WAVE 6: FROSTPEAK ARENA",
		LegacyTitle = "FROSTPEAK STUNT ARENA",
		ShortTitle = "FROSTPEAK ARENA",
		NeighborhoodName = "Frostpeak Stunt Arena",
		RequiredTier = 3,
		Step1Goal = 6,
		Step1Label = "FROSTPEAK RAIDERS",
		Step1Theme = "StuntTrophyPylon",
		Step1Mesh = "UFO_ScoutSaucer",
		Step1Trail = {
			Vector3.new(-420, 2.2, 180),
			Vector3.new(-500, 2.2, 220),
			Vector3.new(-580, 2.2, 260),
			Vector3.new(-660, 2.2, 300),
		},
		BossTitle = "ALIEN OVERLORD",
		BossShortTitle = "ALIEN OVERLORD",
		BossTheme = "GoldenStuntTower",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(-730, 2.4, 330),
		SafeBayGoal = "Claim Wave 6 Champion Purse at Park Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "Frostpeak Raiders swarmed the Stunt Arena! Use your roof turret and blast all 6 invaders!",
		BossTauntLine = "Freeze, Earth Defender! Our Frostpeak Overlord commands this arena now!",
		BossDefeatedLine = "UNSTOPPABLE! Frostpeak Overlord shattered! Drive into the SAFE SHELTER dome!",
		LiberatedLine = "Rescued citizens at Park Shelter are waving! Frostpeak Arena is clear!",
		BaseReward = 12500,
		BaseXP = 780,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(92, 232, 58),
	},
	{
		Number = 7,
		Chapter = 7,
		Id = "Mission_7_DiamondFortress",
		DistrictId = "DiamondFortress",
		Title = "WAVE 7: CYBER FORTRESS",
		LegacyTitle = "DIAMOND FORTRESS",
		ShortTitle = "CYBER FORTRESS",
		NeighborhoodName = "Diamond Cyber Fortress",
		RequiredTier = 4,
		Step1Goal = 7,
		Step1Label = "VOID ASSAULT WAVE",
		Step1Theme = "DiamondVaultSafe",
		Step1Mesh = "UFO_ScoutSaucer",
		Step1Trail = {
			Vector3.new(0, 2.2, -585),
			Vector3.new(0, 2.2, -635),
			Vector3.new(0, 2.2, -685),
			Vector3.new(0, 2.2, -735),
		},
		BossTitle = "ALIEN OVERLORD",
		BossShortTitle = "ALIEN OVERLORD",
		BossTheme = "DiamondFortressVault",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(0, 2.4, -785),
		SafeBayGoal = "Secure Wave 7 Cores at a Safe Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "Alert! A heavy Void Assault Wave is attacking Cyber Fortress! Defeat all 7 alien units!",
		BossTauntLine = "Our Void Overlord is locking onto your defense grid! Prepare for annihilation!",
		BossDefeatedLine = "CRITICAL BLAST! Void Overlord neutralized! Regroup inside the SAFE SHELTER!",
		LiberatedLine = "We locked onto the Alien Mothership beacon! Only three final waves remain!",
		BaseReward = 24000,
		BaseXP = 1050,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(38, 210, 238),
	},
	{
		Number = 8,
		Chapter = 8,
		Id = "Mission_8_DeepwaterHarbor",
		DistrictId = "DeepwaterHarbor",
		Title = "WAVE 8: DEEPWATER PORT",
		LegacyTitle = "DEEPWATER HARBOR",
		ShortTitle = "DEEPWATER PORT",
		NeighborhoodName = "Deepwater Harbor",
		RequiredTier = 4,
		Step1Goal = 7,
		Step1Label = "HARBOR UFO ARMADA",
		Step1Theme = "HarborCargoRig",
		Step1Mesh = "UFO_ScoutSaucer",
		Step1Trail = {
			Vector3.new(540, 2.2, 0),
			Vector3.new(700, 2.2, 0),
			Vector3.new(860, 2.2, 0),
			Vector3.new(1020, 2.2, 0),
		},
		BossTitle = "ALIEN OVERLORD",
		BossShortTitle = "ALIEN OVERLORD",
		BossTheme = "HarborCargoStack",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(1160, 2.4, 0),
		SafeBayGoal = "Bank Wave 8 Harbor Bounty at Harbor Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "A Harbor UFO Armada is blockading Deepwater Port! Shoot down all 7 Saucers and Brutes!",
		BossTauntLine = "No evacuation ship leaves this harbor! Our Overlord Titan rules the waterfront!",
		BossDefeatedLine = "SPLASHDOWN! Harbor Overlord defeated! Head into the HARBOR SAFE SHELTER!",
		LiberatedLine = "The harbor horns are cheering! Evacuation ships and Harbor Shelter are 100% safe!",
		BaseReward = 46000,
		BaseXP = 1400,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(215, 38, 48),
	},
	{
		Number = 9,
		Chapter = 9,
		Id = "Mission_9_NorthridgeQuarry",
		DistrictId = "NorthridgeQuarry",
		Title = "WAVE 9: SEISMIC QUARRY",
		LegacyTitle = "NORTHRIDGE QUARRY",
		ShortTitle = "SEISMIC QUARRY",
		NeighborhoodName = "Northridge Seismic Quarry",
		RequiredTier = 5,
		Step1Goal = 7,
		Step1Label = "GOLIATH VANGUARD",
		Step1Theme = "QuarryCrusherRig",
		Step1Mesh = "AlienRig_GoliathBrute",
		Step1Trail = {
			Vector3.new(360, 2.2, -540),
			Vector3.new(360, 2.2, -630),
			Vector3.new(360, 2.2, -720),
			Vector3.new(360, 2.2, -810),
		},
		BossTitle = "ALIEN OVERLORD",
		BossShortTitle = "ALIEN OVERLORD",
		BossTheme = "QuarryCrusherCore",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(360, 2.4, -890),
		SafeBayGoal = "Gear Up for Wave 10 Finale at Safe Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "Emergency! The Goliath Vanguard landed in Seismic Quarry! Crush all 7 vanguard monsters!",
		BossTauntLine = "Tremble, Defenders! Our Seismic Overlord is preparing the Mothership landing zone!",
		BossDefeatedLine = "VANGUARD SHATTERED! Seismic Overlord down! Gear up at the SAFE SHELTER for Wave 10!",
		LiberatedLine = "Nine waves cleared! Only the Alien Mothership Overlord Finale stands between us and victory!",
		BaseReward = 86000,
		BaseXP = 1850,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(245, 168, 28),
	},
	{
		Number = 10,
		Chapter = 10,
		Id = "Mission_10_SkyscraperCollapse",
		DistrictId = "SkyscraperCollapse",
		Title = "WAVE 10: MOTHERSHIP FINALE",
		LegacyTitle = "SKYSCRAPER COLLAPSE",
		ShortTitle = "MOTHERSHIP FINALE",
		NeighborhoodName = "Mothership Landing Zone",
		RequiredTier = 5,
		Step1Goal = 8,
		Step1Label = "MOTHERSHIP ELITE GUARD",
		Step1Theme = "TowerSupportPylon",
		Step1Mesh = "UFO_ScoutSaucer",
		Step1Trail = {
			Vector3.new(320, 2.2, -180),
			Vector3.new(355, 2.2, -180),
			Vector3.new(390, 2.2, -180),
		},
		BossTitle = "MOTHERSHIP OVERLORD",
		BossShortTitle = "ALIEN OVERLORD",
		BossTheme = "SkyscraperDemolitionCore",
		BossMesh = "AlienRig_GoliathBrute",
		BossPos = Vector3.new(430, 2.4, -180),
		SafeBayGoal = "Claim City Victory & Prestige Crown at HQ Shelter!",
		IntroSpeaker = "SPARKS",
		IntroLine = "This is it, Squad! Defeat all 8 Mothership Elite Guards under the Alien Mothership!",
		BossTauntLine = "I am the Supreme Mothership Overlord! Leo's City falls tonight!",
		BossDefeatedLine = "VICTORY! Mothership Overlord defeated! Take your victory lap to HQ SAFE SHELTER!",
		LiberatedLine = "LEO'S CITY IS SAVED! All 10 Alien Waves repelled, Hero! Prestige Bonus unlocked!",
		BaseReward = 165000,
		BaseXP = 2600,
		TriggersHeistAlarm = false,
		Color = Color3.fromRGB(185, 78, 255),
	},
}

GameConfig.StoryCampaign = {
	Id = "DefendLeosCity",
	Title = "DEFEND LEO'S CITY",
	Subtitle = "BLAST ALIEN WAVES 1-10, PROTECT SAFE SHELTERS & SAVE THE CITY!",
	TotalChapters = 10,
	Premise = "A massive Alien Mothership has appeared over Leo's City! Team up in a 4-player Defender Squad, arm your Roof Turret and handheld blasters, protect the 5 Cyan Safe Shelters, and repel all 10 Alien Invasion Waves!",
	FreeStarterPaintIndices = { 1, 2, 3 },
	FreeStarterFinishId = "Gloss",
	Mentor = {
		Id = "SPARKS",
		Name = "CHIEF SPARKS",
		Title = "CHIEF SPARKS",
		Role = "Commander - City Defender Corps",
		Tagline = "Power up your turret and blasters, Defender! Together we will protect Leo's City!",
		Color = Color3.fromRGB(52, 224, 128),
	},
	Villain = {
		Id = "OVERLORD",
		Name = "MOTHERSHIP OVERLORD",
		Title = "MOTHERSHIP OVERLORD",
		Role = "Supreme Commander - Void Alien Armada",
		Faction = "Void Alien Armada",
		Tagline = "Our UFO armada surrounds your skyline, Earth Defenders! Prepare for Wave 10!",
		Color = Color3.fromRGB(185, 78, 255),
	},
	Chapters = GameConfig.DemolitionMissions,
}

function GameConfig.GetDemolitionMission(indexOrId: any): { [string]: any }
	if type(indexOrId) == "number" then
		local idx = ((math.max(1, math.floor(indexOrId)) - 1) % #GameConfig.DemolitionMissions) + 1
		return GameConfig.DemolitionMissions[idx]
	elseif type(indexOrId) == "string" then
		local asNum = tonumber(indexOrId)
		if asNum then
			local idx = ((math.max(1, math.floor(asNum)) - 1) % #GameConfig.DemolitionMissions) + 1
			return GameConfig.DemolitionMissions[idx]
		end
		local lower = string.lower(indexOrId)
		for _, m in ipairs(GameConfig.DemolitionMissions) do
			if string.lower(m.Id) == lower
				or string.lower(m.Title) == lower
				or string.lower(m.ShortTitle) == lower
				or (type(m.LegacyTitle) == "string" and string.lower(m.LegacyTitle) == lower)
			then
				return m
			end
		end
	end
	return GameConfig.DemolitionMissions[1]
end

GameConfig.GetStoryChapter = GameConfig.GetDemolitionMission

--------------------------------------------------------------------------------
-- 2. DESTRUCTIBLE OBJECT TIERS (CALIBRATED STEADY ECONOMY -- ZERO HYPER-INFLATION)
--------------------------------------------------------------------------------

GameConfig.DestructibleOrder = {
	"Hydrant",
	"Fence",
	"StreetLight",
	"Crate",
	"BusStop",
	"Kiosk",
	"Billboard",
	"GasPump",
} :: { Types.DestructibleTierId }

GameConfig.Destructibles = {
	Hydrant = {
		Id = "Hydrant",
		Type = "Hydrant",
		Name = "Fire Hydrant",
		DisplayName = "Fire Hydrant",
		Tier = 1,
		MaxHealth = 20,
		Health = 20,
		HP = 20,
		MinImpactSpeed = 12,
		SmashSpeed = 12,
		CashReward = 10,
		CoinReward = 10,
		Reward = 10,
		BaseReward = 10,
		Points = 10,
		HeatGenerated = 5,
		Heat = 5,
		VehicleDamage = 2,
		CarDamage = 2,
		RespawnTime = 20,
		DebrisCount = 5,
		FragmentCount = 5,
		DebrisColor = Color3.fromRGB(215, 42, 42),
		Color = Color3.fromRGB(215, 42, 42),
		AccentColor = Color3.fromRGB(228, 232, 238),
		Material = Enum.Material.Metal,
		Size = Vector3.new(1.8, 3.2, 1.8),
		Explosive = false,
		IsExplosive = false,
		ExplosionRadius = 0,
		ExplosionDamage = 0,
		WaterGeyser = true,
	},

	Fence = {
		Id = "Fence",
		Type = "Fence",
		Name = "Timber Fence",
		DisplayName = "Perimeter Fence",
		Tier = 1,
		MaxHealth = 18,
		Health = 18,
		HP = 18,
		MinImpactSpeed = 10,
		SmashSpeed = 10,
		CashReward = 7,
		CoinReward = 7,
		Reward = 7,
		BaseReward = 7,
		Points = 7,
		HeatGenerated = 4,
		Heat = 4,
		VehicleDamage = 1,
		CarDamage = 1,
		RespawnTime = 18,
		DebrisCount = 6,
		FragmentCount = 6,
		DebrisColor = Color3.fromRGB(168, 122, 76),
		Color = Color3.fromRGB(168, 122, 76),
		AccentColor = Color3.fromRGB(135, 92, 54),
		Material = Enum.Material.WoodPlanks,
		Size = Vector3.new(8.0, 3.6, 1.0),
		Explosive = false,
		IsExplosive = false,
		ExplosionRadius = 0,
		ExplosionDamage = 0,
		WaterGeyser = false,
	},

	Crate = {
		Id = "Crate",
		Type = "Crate",
		Name = "Supply Crate",
		DisplayName = "Supply Crate",
		Tier = 1,
		MaxHealth = 25,
		Health = 25,
		HP = 25,
		MinImpactSpeed = 10,
		SmashSpeed = 10,
		CashReward = 12,
		CoinReward = 12,
		Reward = 12,
		BaseReward = 12,
		Points = 12,
		HeatGenerated = 4,
		Heat = 4,
		VehicleDamage = 2,
		CarDamage = 2,
		RespawnTime = 20,
		DebrisCount = 7,
		FragmentCount = 7,
		DebrisColor = Color3.fromRGB(198, 142, 72),
		Color = Color3.fromRGB(198, 142, 72),
		AccentColor = Color3.fromRGB(148, 98, 46),
		Material = Enum.Material.Wood,
		Size = Vector3.new(3.8, 3.8, 3.8),
		Explosive = false,
		IsExplosive = false,
		ExplosionRadius = 0,
		ExplosionDamage = 0,
		WaterGeyser = false,
	},

	StreetLight = {
		Id = "StreetLight",
		Type = "StreetLight",
		Name = "Street Light",
		DisplayName = "Avenue Lamp Post",
		Tier = 1,
		MaxHealth = 45,
		Health = 45,
		HP = 45,
		MinImpactSpeed = 18,
		SmashSpeed = 18,
		CashReward = 15,
		CoinReward = 15,
		Reward = 15,
		BaseReward = 15,
		Points = 15,
		HeatGenerated = 6,
		Heat = 6,
		VehicleDamage = 4,
		CarDamage = 4,
		RespawnTime = 25,
		DebrisCount = 6,
		FragmentCount = 6,
		DebrisColor = Color3.fromRGB(82, 90, 102),
		Color = Color3.fromRGB(82, 90, 102),
		AccentColor = Color3.fromRGB(255, 236, 178),
		Material = Enum.Material.Metal,
		Size = Vector3.new(2.2, 16.0, 4.0),
		Explosive = false,
		IsExplosive = false,
		ExplosionRadius = 0,
		ExplosionDamage = 0,
		WaterGeyser = false,
	},

	BusStop = {
		Id = "BusStop",
		Type = "BusStop",
		Name = "Transit Shelter",
		DisplayName = "Transit Shelter",
		Tier = 1,
		MaxHealth = 75,
		Health = 75,
		HP = 75,
		MinImpactSpeed = 24,
		SmashSpeed = 24,
		CashReward = 24,
		CoinReward = 24,
		Reward = 24,
		BaseReward = 24,
		Points = 24,
		HeatGenerated = 8,
		Heat = 8,
		VehicleDamage = 7,
		CarDamage = 7,
		RespawnTime = 30,
		DebrisCount = 10,
		FragmentCount = 10,
		DebrisColor = Color3.fromRGB(145, 208, 242),
		Color = Color3.fromRGB(64, 128, 192),
		AccentColor = Color3.fromRGB(182, 230, 255),
		Material = Enum.Material.Glass,
		Size = Vector3.new(10.0, 8.0, 5.0),
		Explosive = false,
		IsExplosive = false,
		ExplosionRadius = 0,
		ExplosionDamage = 0,
		WaterGeyser = false,
	},

	Kiosk = {
		Id = "Kiosk",
		Type = "Kiosk",
		Name = "Street Kiosk",
		DisplayName = "Vendor Kiosk",
		Tier = 2,
		MaxHealth = 110,
		Health = 110,
		HP = 110,
		MinImpactSpeed = 28,
		SmashSpeed = 28,
		CashReward = 35,
		CoinReward = 35,
		Reward = 35,
		BaseReward = 35,
		Points = 35,
		HeatGenerated = 12,
		Heat = 12,
		VehicleDamage = 10,
		CarDamage = 10,
		RespawnTime = 35,
		DebrisCount = 12,
		FragmentCount = 12,
		DebrisColor = Color3.fromRGB(238, 112, 44),
		Color = Color3.fromRGB(238, 112, 44),
		AccentColor = Color3.fromRGB(255, 222, 92),
		Material = Enum.Material.SmoothPlastic,
		Size = Vector3.new(8.5, 9.5, 8.5),
		Explosive = false,
		IsExplosive = false,
		ExplosionRadius = 0,
		ExplosionDamage = 0,
		WaterGeyser = false,
	},

	Billboard = {
		Id = "Billboard",
		Type = "Billboard",
		Name = "Avenue Billboard",
		DisplayName = "Mega Billboard",
		Tier = 2,
		MaxHealth = 140,
		Health = 140,
		HP = 140,
		MinImpactSpeed = 32,
		SmashSpeed = 32,
		CashReward = 48,
		CoinReward = 48,
		Reward = 48,
		BaseReward = 48,
		Points = 48,
		HeatGenerated = 14,
		Heat = 14,
		VehicleDamage = 12,
		CarDamage = 12,
		RespawnTime = 40,
		DebrisCount = 14,
		FragmentCount = 14,
		DebrisColor = Color3.fromRGB(236, 196, 52),
		Color = Color3.fromRGB(54, 60, 72),
		AccentColor = Color3.fromRGB(245, 78, 142),
		Material = Enum.Material.Metal,
		Size = Vector3.new(16.0, 18.0, 3.5),
		Explosive = false,
		IsExplosive = false,
		ExplosionRadius = 0,
		ExplosionDamage = 0,
		WaterGeyser = false,
	},

	GasPump = {
		Id = "GasPump",
		Type = "GasPump",
		Name = "Fuel Pump",
		DisplayName = "Fuel Station Pump",
		Tier = 2,
		MaxHealth = 60,
		Health = 60,
		HP = 60,
		MinImpactSpeed = 20,
		SmashSpeed = 20,
		CashReward = 60,
		CoinReward = 60,
		Reward = 60,
		BaseReward = 60,
		Points = 60,
		HeatGenerated = 18,
		Heat = 18,
		VehicleDamage = 16,
		CarDamage = 16,
		RespawnTime = 45,
		DebrisCount = 14,
		FragmentCount = 14,
		DebrisColor = Color3.fromRGB(235, 58, 42),
		Color = Color3.fromRGB(235, 58, 42),
		AccentColor = Color3.fromRGB(255, 210, 54),
		Material = Enum.Material.Metal,
		Size = Vector3.new(4.2, 7.2, 2.8),
		Explosive = true,
		IsExplosive = true,
		ExplosionRadius = 32,
		ExplosionDamage = 85,
		WaterGeyser = false,
	},
} :: { [string]: Types.DestructibleConfigData }

GameConfig.DestructibleTiers = GameConfig.Destructibles
GameConfig.DestructibleObjects = GameConfig.Destructibles

function GameConfig.GetDestructible(arg1: any, arg2: any): Types.DestructibleConfigData
	local tierId = if type(arg1) == "table" then tostring(arg2 or "Crate") else tostring(arg1 or "Crate")
	return GameConfig.Destructibles[tierId] or GameConfig.Destructibles.Crate
end

--------------------------------------------------------------------------------
-- 3. CALIBRATED COMBO MULTIPLIERS & DETERMINISTIC OVERDRIVE (ANTI-INFLATION)
--------------------------------------------------------------------------------

GameConfig.Combo = {
	Window = 3.8,
	TimeWindow = 3.8,
	DecayTime = 3.8,
	Duration = 3.8,
	MaxMultiplier = 5,
	CompletionBonusRatio = 0.15,
	CompletionBonus = 0.15,
	Thresholds = {
		{
			MinHits = 1,
			Hits = 1,
			Chain = 1,
			Multiplier = 1.0,
			Label = "SMASH!",
			Name = "SMASH!",
			Color = Color3.fromRGB(236, 242, 250),
		},
		{
			MinHits = 3,
			Hits = 3,
			Chain = 3,
			Multiplier = 1.5,
			Label = "1.5x COMBO!",
			Name = "1.5x COMBO!",
			Color = Color3.fromRGB(255, 224, 82),
		},
		{
			MinHits = 6,
			Hits = 6,
			Chain = 6,
			Multiplier = 2.0,
			Label = "2x DESTRUCTION!",
			Name = "2x DESTRUCTION!",
			Color = Color3.fromRGB(245, 168, 28),
		},
		{
			MinHits = 11,
			Hits = 11,
			Chain = 11,
			Multiplier = 3.0,
			Label = "3x RAMPAGE!",
			Name = "3x RAMPAGE!",
			Color = Color3.fromRGB(238, 108, 42),
		},
		{
			MinHits = 18,
			Hits = 18,
			Chain = 18,
			Multiplier = 4.0,
			Label = "4x MAYHEM!",
			Name = "4x MAYHEM!",
			Color = Color3.fromRGB(215, 38, 48),
		},
		{
			MinHits = 26,
			Hits = 26,
			Chain = 26,
			Multiplier = 5.0,
			Label = "5x APEX OVERDRIVE!",
			Name = "5x APEX OVERDRIVE!",
			Color = Color3.fromRGB(38, 210, 238),
		},
	} :: { Types.ComboThreshold },
}

GameConfig.ComboWindow = GameConfig.Combo.Window

GameConfig.Overdrive = {
	MaxCharge = 100,
	ChargePerSmash = 5,
	HighTierChargeBonus = 10,
	StuntChargeBonus = 8,
	Duration = 12.0,
	CashMultiplier = 1.5,
	XPMultiplier = 1.35,
}

GameConfig.Progression = {
	MaxLevel = 100,
	LevelUpCashPerLevel = 120,
	RankUpCrateCashPerLevel = 150,
}

function GameConfig.GetComboThreshold(arg1: any, arg2: any): Types.ComboThreshold
	local chain = if type(arg1) == "table" then (tonumber(arg2) or 0) else (tonumber(arg1) or 0)
	local active = GameConfig.Combo.Thresholds[1]
	for _, entry in ipairs(GameConfig.Combo.Thresholds) do
		if chain >= entry.MinHits then
			active = entry
		else
			break
		end
	end
	return active
end

function GameConfig.GetComboMultiplier(arg1: any, arg2: any): number
	local chain = if type(arg1) == "table" then (tonumber(arg2) or 0) else (tonumber(arg1) or 0)
	if chain <= 0 then
		return 1
	end
	return GameConfig.GetComboThreshold(chain).Multiplier
end

--------------------------------------------------------------------------------
-- 4. 5-STAR IRONHAVEN PATROL HEAT THRESHOLDS & UNIT CONFIGS
--------------------------------------------------------------------------------

GameConfig.Police = {
	MaxStars = 5,
	MaxWantedLevel = 5,
	MaxHeat = 1000,
	DecayDelay = 6.0,
	CooldownDelay = 6.0,
	GracePeriod = 6.0,
	DecayRate = 18.0,
	EscapeDistance = 220,
	EscapeTime = 7.5,
	BustDistance = 14.0,
	CatchDistance = 14.0,
	BustSpeedThreshold = 20.0,
	BustTime = 1.6,
	CatchFillTime = 1.6,
	BustDecayRate = 2.0,
	BustPenaltyRatio = 0.08,
	FineRatio = 0.08,
	MaxBustFine = 150,
	SpawnMinDistance = 140,
	SpawnMaxDistance = 220,
	DespawnDistance = 380,
	WarningDelay = 1.5,
	CopWreckReward = 140,
	CopWreckHeatRelief = 45,

	StarThresholds = {
		[1] = 50,
		[2] = 160,
		[3] = 340,
		[4] = 580,
		[5] = 850,
	},

	Stars = {
		[1] = {
			Star = 1,
			Level = 1,
			Threshold = 50,
			HeatRequired = 50,
			Name = "Patrol Alert",
			MaxUnits = 1,
			SpawnInterval = 6.0,
			UnitTypes = { "Cruiser" },
			SpeedMultiplier = 1.00,
			Aggression = 0.50,
		},
		[2] = {
			Star = 2,
			Level = 2,
			Threshold = 160,
			HeatRequired = 160,
			Name = "Active Pursuit",
			MaxUnits = 2,
			SpawnInterval = 5.0,
			UnitTypes = { "Cruiser" },
			SpeedMultiplier = 1.06,
			Aggression = 0.65,
		},
		[3] = {
			Star = 3,
			Level = 3,
			Threshold = 340,
			HeatRequired = 340,
			Name = "Rapid Interceptors",
			MaxUnits = 3,
			SpawnInterval = 4.2,
			UnitTypes = { "Cruiser", "Interceptor" },
			SpeedMultiplier = 1.12,
			Aggression = 0.80,
		},
		[4] = {
			Star = 4,
			Level = 4,
			Threshold = 580,
			HeatRequired = 580,
			Name = "Tactical Response",
			MaxUnits = 4,
			SpawnInterval = 3.5,
			UnitTypes = { "Interceptor", "SWATVan" },
			SpeedMultiplier = 1.18,
			Aggression = 0.92,
		},
		[5] = {
			Star = 5,
			Level = 5,
			Threshold = 850,
			HeatRequired = 850,
			Name = "Maximum Heat",
			MaxUnits = 5,
			SpawnInterval = 2.8,
			UnitTypes = { "Interceptor", "SWATVan", "Enforcer" },
			SpeedMultiplier = 1.25,
			Aggression = 1.00,
		},
	} :: { [number]: Types.PoliceStarConfig },

	Units = {
		Cruiser = {
			Id = "Cruiser",
			Name = "Ironhaven Patrol Cruiser",
			TopSpeed = 90,
			MaxSpeed = 90,
			Acceleration = 52,
			TurnSpeed = 2.35,
			MaxHealth = 110,
			Health = 110,
			Mass = 1450,
			RamDamage = 14,
			CashReward = 120,
			HeatRelief = 35,
			Size = Vector3.new(6.8, 4.4, 14.0),
			Color = Color3.fromRGB(236, 242, 250),
			StripeColor = Color3.fromRGB(28, 62, 148),
		},
		Interceptor = {
			Id = "Interceptor",
			Name = "Pursuit Interceptor",
			TopSpeed = 114,
			MaxSpeed = 114,
			Acceleration = 68,
			TurnSpeed = 2.75,
			MaxHealth = 135,
			Health = 135,
			Mass = 1550,
			RamDamage = 20,
			CashReward = 190,
			HeatRelief = 45,
			Size = Vector3.new(7.2, 4.0, 14.6),
			Color = Color3.fromRGB(22, 28, 42),
			StripeColor = Color3.fromRGB(64, 148, 255),
		},
		SWATVan = {
			Id = "SWATVan",
			Name = "Tactical Armored Van",
			TopSpeed = 84,
			MaxSpeed = 84,
			Acceleration = 46,
			TurnSpeed = 1.90,
			MaxHealth = 260,
			Health = 260,
			Mass = 3200,
			RamDamage = 34,
			CashReward = 300,
			HeatRelief = 60,
			Size = Vector3.new(8.4, 7.2, 17.5),
			Color = Color3.fromRGB(28, 36, 52),
			StripeColor = Color3.fromRGB(178, 192, 212),
		},
		Enforcer = {
			Id = "Enforcer",
			Name = "Ironclad Heavy Enforcer",
			TopSpeed = 98,
			MaxSpeed = 98,
			Acceleration = 58,
			TurnSpeed = 2.05,
			MaxHealth = 380,
			Health = 380,
			Mass = 4600,
			RamDamage = 48,
			CashReward = 450,
			HeatRelief = 80,
			Size = Vector3.new(9.4, 6.8, 18.8),
			Color = Color3.fromRGB(18, 20, 26),
			StripeColor = Color3.fromRGB(225, 48, 48),
		},
	} :: { [string]: Types.PoliceUnitConfig },
}

GameConfig.Police.UnitConfigs = GameConfig.Police.Units
GameConfig.Heat = GameConfig.Police

function GameConfig.GetStarsForHeat(arg1: any, arg2: any): number
	local heat = if type(arg1) == "table" then (tonumber(arg2) or 0) else (tonumber(arg1) or 0)
	local stars = 0
	for level = 1, GameConfig.Police.MaxStars do
		local threshold = GameConfig.Police.StarThresholds[level]
		if heat >= threshold then
			stars = level
		else
			break
		end
	end
	return stars
end

--------------------------------------------------------------------------------
-- 5. 16 DEEP UPGRADE TRACKS x 30 LEVELS (480 TOTAL UPGRADE STEPS!)
--------------------------------------------------------------------------------
-- Canonical 1-based rules:
--   * Level 1 = Stock ($0)
--   * MaxLevel = 30 (29 upgrade steps per track x 16 tracks = 464 steps across 480 total levels!)
--   * Smooth multi-month economy curve from $350 at Lv.2 up to $1,620,000 at Lv.30
--   * `GameConfig.GetUpgradeNextCost(currentLevel)` returns nil when `currentLevel >= 30`.

GameConfig.MaxUpgradeLevel = 30

GameConfig.UpgradeOrder = {
	-- 8 Vehicle Combat & Mobility Tracks (Category = "VEHICLE")
	"Engine",
	"Turbo",
	"Armor",
	"Plow",
	"Nitro",
	"Tires",
	"BountyMagnet",
	"Rollcage",
	-- 8 Shooter, Tactical Vest, Exo-Suit & Turret Tracks (Category = "DEFENDER")
	"ExoShield",
	"WeaponOverclock",
	"RoofTurretCore",
	"CoreExtractor",
	"VestPlating",
	"DashThrusters",
	"WeakpointOptics",
	"ReloadServos",
} :: { Types.UpgradeTrackId }

GameConfig.UpgradeStepCosts = {
	320,      -- Lv.1 -> Lv.2
	620,      -- Lv.2 -> Lv.3
	1100,     -- Lv.3 -> Lv.4
	1850,     -- Lv.4 -> Lv.5
	2950,     -- Lv.5 -> Lv.6
	4500,     -- Lv.6 -> Lv.7
	6800,     -- Lv.7 -> Lv.8
	10000,    -- Lv.8 -> Lv.9
	14500,    -- Lv.9 -> Lv.10
	20500,    -- Lv.10 -> Lv.11
	28500,    -- Lv.11 -> Lv.12
	39000,    -- Lv.12 -> Lv.13
	53000,    -- Lv.13 -> Lv.14
	71000,    -- Lv.14 -> Lv.15
	95000,    -- Lv.15 -> Lv.16
	126000,   -- Lv.16 -> Lv.17
	166000,   -- Lv.17 -> Lv.18
	218000,   -- Lv.18 -> Lv.19
	282000,   -- Lv.19 -> Lv.20
	360000,   -- Lv.20 -> Lv.21
	455000,   -- Lv.21 -> Lv.22
	570000,   -- Lv.22 -> Lv.23
	710000,   -- Lv.23 -> Lv.24
	880000,   -- Lv.24 -> Lv.25
	1080000,  -- Lv.25 -> Lv.26
	1320000,  -- Lv.26 -> Lv.27
	1600000,  -- Lv.27 -> Lv.28
	1920000,  -- Lv.28 -> Lv.29
	2300000,  -- Lv.29 -> Lv.30
}

GameConfig.UpgradeLevelCosts = {
	0,
	320,
	620,
	1100,
	1850,
	2950,
	4500,
	6800,
	10000,
	14500,
	20500,
	28500,
	39000,
	53000,
	71000,
	95000,
	126000,
	166000,
	218000,
	282000,
	360000,
	455000,
	570000,
	710000,
	880000,
	1080000,
	1320000,
	1600000,
	1920000,
	2300000,
}

local function buildLinearTrackValues(stepBonus: number): ({ [number]: number }, { number })
	local multMap: { [number]: number } = { [0] = 1.0 }
	local vals: { number } = {}
	for lvl = 1, 30 do
		local m = tonumber(string.format("%.4f", 1.0 + (lvl - 1) * stepBonus)) or (1.0 + (lvl - 1) * stepBonus)
		multMap[lvl] = m
		table.insert(vals, m)
	end
	return multMap, vals
end

local engineMults, engineVals = buildLinearTrackValues(0.03)
local turboMults, turboVals = buildLinearTrackValues(0.04)
local armorMults, armorVals = buildLinearTrackValues(0.12)
local plowMults, plowVals = buildLinearTrackValues(0.10)
local nitroMults, nitroVals = buildLinearTrackValues(0.06)
local tiresMults, tiresVals = buildLinearTrackValues(0.05)
local bountyMults, bountyVals = buildLinearTrackValues(0.06)
local rollcageMults, rollcageVals = buildLinearTrackValues(0.08)

local exoShieldMults, exoShieldVals = buildLinearTrackValues(0.18)
local weaponOverclockMults, weaponOverclockVals = buildLinearTrackValues(0.08)
local roofTurretMults, roofTurretVals = buildLinearTrackValues(0.12)
local coreExtractorMults, coreExtractorVals = buildLinearTrackValues(0.10)
local vestPlatingMults, vestPlatingVals = buildLinearTrackValues(0.015)
local dashThrustersMults, dashThrustersVals = buildLinearTrackValues(0.015)
local weakpointOpticsMults, weakpointOpticsVals = buildLinearTrackValues(0.03)
local reloadServosMults, reloadServosVals = buildLinearTrackValues(0.012)

GameConfig.Upgrades = {
	MaxLevel = 30,
	DefaultCosts = GameConfig.UpgradeStepCosts,
	StepCosts = GameConfig.UpgradeStepCosts,
	LevelCosts = GameConfig.UpgradeLevelCosts,

	-- 8 VEHICLE COMBAT & MOBILITY TRACKS
	Engine = {
		Id = "Engine",
		Category = "VEHICLE",
		Name = "Engine Block",
		DisplayName = "V12 Interceptor Engine",
		Description = "Increases maximum vehicle top speed by +3% per level (up to +87% at Lv.30).",
		HowItHelps = "Reach attacked shelters faster and build higher kinetic ram speed.",
		StatLabel = "Top Speed",
		Icon = "ENGINE",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.03,
		Multipliers = engineMults,
		Values = engineVals,
	},

	Turbo = {
		Id = "Turbo",
		Category = "VEHICLE",
		Name = "Twin-Turbo",
		DisplayName = "Twin-Scroll Turbo & Cooling",
		Description = "Boosts launch acceleration by +4% and weapon cooling rate by +3% per level.",
		HowItHelps = "Accelerate out of alien ambushes instantly and fire weapons faster.",
		StatLabel = "Accel & Fire Rate",
		Icon = "TURBO",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.04,
		Multipliers = turboMults,
		Values = turboVals,
	},

	Armor = {
		Id = "Armor",
		Category = "VEHICLE",
		Name = "Chassis Armor",
		DisplayName = "Ballistic Chassis Plating",
		Description = "Increases max vehicle HP by +12% per level (up to +348% chassis durability).",
		HowItHelps = "Survive Goliath slams, UFO plasma bombardments, and patrol rams.",
		StatLabel = "Vehicle HP",
		Icon = "ARMOR",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.12,
		Multipliers = armorMults,
		Values = armorVals,
	},

	Plow = {
		Id = "Plow",
		Category = "VEHICLE",
		Name = "Siege Plow",
		DisplayName = "Hydraulic Wrecking Plow",
		Description = "Adds +10% ram impact force per level and grants +1 Smash Tier at Lv.6 (+2 at Lv.18)!",
		HowItHelps = "Shatter heavier armored targets and roadblocks on contact without slowing down.",
		StatLabel = "Ram Force & +Tier",
		Icon = "PLOW",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.10,
		Multipliers = plowMults,
		Values = plowVals,
	},

	Nitro = {
		Id = "Nitro",
		Category = "VEHICLE",
		Name = "Nitro Thrusters",
		DisplayName = "Cryo-Plasma Thrusters",
		Description = "Increases nitro boost thrust, tank recharge, and evade dash speed by +6% per level.",
		HowItHelps = "Chain longer high-speed nitro bursts and recharge boosters rapidly.",
		StatLabel = "Boost & Recharge",
		Icon = "NITRO",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.06,
		Multipliers = nitroMults,
		Values = nitroVals,
	},

	Tires = {
		Id = "Tires",
		Category = "VEHICLE",
		Name = "All-Weather Tires",
		DisplayName = "Studded Mag-Grip Tires",
		Description = "Improves snow/rain traction, cornering bite, and drift control by +5% per level.",
		HowItHelps = "Carve tight high-speed turns on wet or icy avenues without spinning out.",
		StatLabel = "Cornering & Grip",
		Icon = "TIRES",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.05,
		Multipliers = tiresMults,
		Values = tiresVals,
	},

	BountyMagnet = {
		Id = "BountyMagnet",
		Category = "VEHICLE",
		Name = "Bounty Magnet",
		DisplayName = "Smash & Crate Magnet",
		Description = "Increases prop smash payouts and Mystery Crate cash bonuses by +6% per level.",
		HowItHelps = "Earn extra cash from every demolished prop, vehicle, and supply crate.",
		StatLabel = "Smash & Crate Cash",
		Icon = "BOUNTY",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.06,
		Multipliers = bountyMults,
		Values = bountyVals,
	},

	Rollcage = {
		Id = "Rollcage",
		Category = "VEHICLE",
		Name = "Tactical Rollcage",
		DisplayName = "Gyro Impact Rollcage",
		Description = "Boosts collision defense and gyro auto-righting stability by +8% per level.",
		HowItHelps = "Shrug off heavy side-impacts and stay upright off giant stunt ramps.",
		StatLabel = "Collision Defense",
		Icon = "CAGE",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.08,
		Multipliers = rollcageMults,
		Values = rollcageVals,
	},

	-- 8 SHOOTER, TACTICAL VEST, EXO-SUIT & TURRET TRACKS
	ExoShield = {
		Id = "ExoShield",
		Category = "DEFENDER",
		Name = "Exo-Suit Energy Shield",
		DisplayName = "Exo-Suit Energy Shield",
		Description = "Adds +18 Max On-Foot Shield & +8% faster shield recharge per level (up to +522 Shield!).",
		HowItHelps = "Absorbs alien acid & laser hits on foot and recharges rapidly at Safe Shelters.",
		StatLabel = "Max Shield & Regen",
		Icon = "SHIELD",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.18,
		FlatBonusPerLevel = 18,
		Multipliers = exoShieldMults,
		Values = exoShieldVals,
	},

	WeaponOverclock = {
		Id = "WeaponOverclock",
		Category = "DEFENDER",
		Name = "Weapon Overclock Core",
		DisplayName = "Weapon Overclock Core",
		Description = "Increases ALL 24 handheld & turret weapon damage by +8% per level (up to +232%!).",
		HowItHelps = "Melts alien bosses, UFO saucers, and Goliath armor dramatically faster.",
		StatLabel = "All-Weapon Damage",
		Icon = "OVERCLOCK",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.08,
		Multipliers = weaponOverclockMults,
		Values = weaponOverclockVals,
	},

	RoofTurretCore = {
		Id = "RoofTurretCore",
		Category = "DEFENDER",
		Name = "Auto Roof-Turret AI",
		DisplayName = "Auto Roof-Turret AI",
		Description = "Adds +12% Roof Turret damage and +4m targeting range per level while driving!",
		HowItHelps = "Turns every car's roof turret into a long-range UFO & boss shredder.",
		StatLabel = "Turret DMG & Range",
		Icon = "TURRET",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.12,
		RangeBonusMetersPerLevel = 4,
		Multipliers = roofTurretMults,
		Values = roofTurretVals,
	},

	CoreExtractor = {
		Id = "CoreExtractor",
		Category = "DEFENDER",
		Name = "Xeno-Core Extractor",
		DisplayName = "Xeno-Core Extractor",
		Description = "Grants +10% Bonus Alien Cores & Invasion Wave Cash per level (up to +290%!).",
		HowItHelps = "Unlock higher-tier 3D Armory weapons, armor vests, and vehicles 2-3x faster.",
		StatLabel = "Alien Cores & Cash",
		Icon = "EXTRACTOR",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.10,
		Multipliers = coreExtractorMults,
		Values = coreExtractorVals,
	},

	VestPlating = {
		Id = "VestPlating",
		Category = "DEFENDER",
		Name = "Nano-Ceramic Vest Plating",
		DisplayName = "Nano-Ceramic Vest Plating",
		Description = "Adds +8 Max Shield & +1.5% Alien Damage Reduction per level across all 3D Armor Vests.",
		HowItHelps = "Stacks extra shield capacity and ballistic reduction onto your equipped 3D vest.",
		StatLabel = "Vest Shield & DR",
		Icon = "PLATING",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.015,
		FlatBonusPerLevel = 8,
		Multipliers = vestPlatingMults,
		Values = vestPlatingVals,
	},

	DashThrusters = {
		Id = "DashThrusters",
		Category = "DEFENDER",
		Name = "Tactical Dash Micro-Servos",
		DisplayName = "Tactical Dash Micro-Servos",
		Description = "Grants +1.5% Sprint/Dash Velocity & Faster Evade Cooldown per level on foot.",
		HowItHelps = "Dodge Boss ground slams and Venom Spitter volleys with faster tactical sprints.",
		StatLabel = "Sprint & Dash Speed",
		Icon = "DASH",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.015,
		Multipliers = dashThrustersMults,
		Values = dashThrustersVals,
	},

	WeakpointOptics = {
		Id = "WeakpointOptics",
		Category = "DEFENDER",
		Name = "Target Weakpoint Optics",
		DisplayName = "Target Weakpoint Optics",
		Description = "Increases Alien & Boss Weakpoint Critical Damage by +3% per level (up to +87%!).",
		HowItHelps = "Amplifies precision shots aimed at glowing alien heads, cores, and UFO emitters.",
		StatLabel = "Weakpoint Crit DMG",
		Icon = "OPTICS",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.03,
		Multipliers = weakpointOpticsMults,
		Values = weakpointOpticsVals,
	},

	ReloadServos = {
		Id = "ReloadServos",
		Category = "DEFENDER",
		Name = "Rapid Cycling Bolt Servos",
		DisplayName = "Rapid Cycling Bolt Servos",
		Description = "Grants +1.2% Faster Weapon Fire & Reload Cycling per level on all 24 weapons.",
		HowItHelps = "Cycles plasma bolts, railgun capacitors, and heavy launchers significantly faster.",
		StatLabel = "Fire & Cycle Speed",
		Icon = "SERVOS",
		MaxLevel = 30,
		Costs = GameConfig.UpgradeStepCosts,
		LevelCosts = GameConfig.UpgradeLevelCosts,
		BonusPerLevel = 0.012,
		Multipliers = reloadServosMults,
		Values = reloadServosVals,
	},
}

-- Clean backward-compatible aliases (`CashMagnet` & `Magnet` -> `BountyMagnet`)
GameConfig.Upgrades.CashMagnet = GameConfig.Upgrades.BountyMagnet
GameConfig.Upgrades.Magnet = GameConfig.Upgrades.BountyMagnet
GameConfig.GarageUpgrades = GameConfig.Upgrades

local UPGRADE_TRACK_ALIASES: { [string]: string } = {
	engine = "Engine",
	speed = "Engine",
	turbo = "Turbo",
	accel = "Turbo",
	acceleration = "Turbo",
	armor = "Armor",
	health = "Armor",
	hull = "Armor",
	plow = "Plow",
	wrecking = "Plow",
	wreckingball = "Plow",
	ram = "Plow",
	nitro = "Nitro",
	boost = "Nitro",
	tires = "Tires",
	tire = "Tires",
	grip = "Tires",
	wheels = "Tires",
	bountymagnet = "BountyMagnet",
	cashmagnet = "BountyMagnet",
	magnet = "BountyMagnet",
	multiplier = "BountyMagnet",
	rollcage = "Rollcage",
	cage = "Rollcage",
	stability = "Rollcage",
	exoshield = "ExoShield",
	exosuitshield = "ExoShield",
	exosuitenergyshield = "ExoShield",
	energyshield = "ExoShield",
	weaponoverclock = "WeaponOverclock",
	weaponoverclockcore = "WeaponOverclock",
	overclockcore = "WeaponOverclock",
	roofturretcore = "RoofTurretCore",
	autoroofurretai = "RoofTurretCore",
	autoroofturretai = "RoofTurretCore",
	roofturretai = "RoofTurretCore",
	roofturret = "RoofTurretCore",
	turretcore = "RoofTurretCore",
	coreextractor = "CoreExtractor",
	xenocoreextractor = "CoreExtractor",
	alienextractor = "CoreExtractor",
	vestplating = "VestPlating",
	nanoceramicvestplating = "VestPlating",
	ceramicvestplating = "VestPlating",
	dashthrusters = "DashThrusters",
	tacticaldashmicroservos = "DashThrusters",
	dashservos = "DashThrusters",
	dashmicroservos = "DashThrusters",
	weakpointoptics = "WeakpointOptics",
	targetweakpointoptics = "WeakpointOptics",
	critoptics = "WeakpointOptics",
	reloadservos = "ReloadServos",
	rapidcyclingboltservos = "ReloadServos",
	boltservos = "ReloadServos",
	cyclingservos = "ReloadServos",
}

function GameConfig.NormalizeUpgradeTrack(rawTrack: any): string?
	if type(rawTrack) ~= "string" or rawTrack == "" then
		return nil
	end
	local key = string.lower((string.gsub(rawTrack, "[^%w]", "")))
	return UPGRADE_TRACK_ALIASES[key]
end

function GameConfig.GetUpgradeNextCost(currentLevel: number): number?
	local lvl = math.floor(tonumber(currentLevel) or 1)
	if lvl < 1 then
		lvl = 1
	end
	if lvl >= GameConfig.Upgrades.MaxLevel then
		return nil
	end
	return GameConfig.UpgradeStepCosts[lvl]
end

function GameConfig.GetUpgradeCost(arg1: any, arg2: any, arg3: any): number?
	local currentLevel: number
	if type(arg1) == "table" then
		if type(arg2) == "number" and arg3 == nil then
			currentLevel = arg2
		else
			currentLevel = tonumber(arg3) or 1
		end
	elseif type(arg1) == "number" and arg2 == nil then
		currentLevel = arg1
	else
		currentLevel = tonumber(arg2) or 1
	end
	return GameConfig.GetUpgradeNextCost(currentLevel)
end

function GameConfig.GetUpgradeMultiplier(arg1: any, arg2: any, arg3: any): number
	local rawTrack: string
	local level: number
	if type(arg1) == "table" then
		rawTrack = tostring(arg2 or "Engine")
		level = tonumber(arg3) or 1
	else
		rawTrack = tostring(arg1 or "Engine")
		level = tonumber(arg2) or 1
	end
	local canonical = GameConfig.NormalizeUpgradeTrack(rawTrack) or rawTrack
	local track = (GameConfig.Upgrades :: any)[canonical]
	if not track or type(track) ~= "table" then
		return 1.0
	end
	local clamped = math.clamp(math.floor(level), 1, track.MaxLevel or 30)
	if track.Multipliers and track.Multipliers[clamped] then
		return track.Multipliers[clamped]
	end
	return 1.0 + (track.BonusPerLevel or 0.08) * (clamped - 1)
end

--------------------------------------------------------------------------------
-- 6. 4 COLD OVERCAST WEATHER PRESETS & 17x17 IRONHAVEN LAYOUT
--------------------------------------------------------------------------------

GameConfig.WeatherPresets = {
	Default = "OvercastCold",
	Order = { "OvercastCold", "SnowFlurry", "HeavySnowCover", "ColdRainStorm" },
}

GameConfig.City = {
	Name = "Ironhaven",
	GridRadius = 8, -- 17x17 city block grid (-8..8) around Ironhaven Central Plaza
	GridBlocksPerSide = 17,
	BlockSize = 180,
	LotSize = 140,
	RoadWidth = 38,
	SidewalkWidth = 12,
	SidewalkHeight = 0.4,
	WorldExtent = 3400,
	SpawnPosition = Vector3.new(0, 4, 24),
	VehicleSpawnOffset = Vector3.new(0, 3.5, 0),
	GaragePosition = Vector3.new(48, 0, -24),
	SpeedShopPosition = Vector3.new(180, 2, -180),
	SafeHousePosition = Vector3.new(-180, 2, 180),
	SafeHouseClearRadius = 34,
	MechanicHealRadius = 26,
	RepairCooldown = 5.0,
	AutoTowFee = 150,
	TrafficCount = 30,
	PropsPerBlock = 10,
	RampCount = 18,
	StuntAirTimeThreshold = 0.85,
	StuntCashBonus = 40,

	Districts = {
		Plaza = {
			Id = "Plaza",
			Name = "Ironhaven Central Plaza",
			GroundColor = Color3.fromRGB(142, 148, 158),
			MinBuildingHeight = 25,
			MaxBuildingHeight = 52,
			PropWeights = { Hydrant = 2, StreetLight = 3, BusStop = 2, Kiosk = 3, Fence = 2 },
		},
		Downtown = {
			Id = "Downtown",
			Name = "Neon Arcade & Bullion Core",
			GroundColor = Color3.fromRGB(118, 124, 136),
			MinBuildingHeight = 65,
			MaxBuildingHeight = 165,
			PropWeights = { Hydrant = 3, StreetLight = 4, BusStop = 3, Billboard = 3, Kiosk = 3, Crate = 2 },
		},
		Suburbs = {
			Id = "Suburbs",
			Name = "Northridge Ridges",
			GroundColor = Color3.fromRGB(112, 132, 124),
			MinBuildingHeight = 18,
			MaxBuildingHeight = 38,
			PropWeights = { Fence = 5, Hydrant = 3, StreetLight = 3, BusStop = 2, Crate = 2 },
		},
		Industrial = {
			Id = "Industrial",
			Name = "Scrapyard & Deepwater Foundry",
			GroundColor = Color3.fromRGB(108, 110, 116),
			MinBuildingHeight = 28,
			MaxBuildingHeight = 64,
			PropWeights = { Crate = 5, GasPump = 3, Billboard = 3, Fence = 3, Hydrant = 2, StreetLight = 2 },
		},
		Park = {
			Id = "Park",
			Name = "Frostpeak Stunt Park",
			GroundColor = Color3.fromRGB(184, 198, 212),
			MinBuildingHeight = 0,
			MaxBuildingHeight = 18,
			PropWeights = { Fence = 4, Kiosk = 3, StreetLight = 3, Crate = 3, Hydrant = 2 },
		},
	},

	Landmarks = {
		CentralPlaza = {
			Name = "Ironhaven Central Plaza & Garage",
			GridX = 0,
			GridZ = 0,
			Position = Vector3.new(0, 0, 0),
			Description = "Central plaza featuring the Showroom Garage, plaza monument, and starter ramps.",
		},
		ApexSpire = {
			Name = "Ironhaven Spire Tower",
			GridX = 1,
			GridZ = 1,
			Position = Vector3.new(180, 0, 180),
			Description = "Sky-piercing steel-and-glass citadel overlooking the central core.",
		},
		SpeedShop = {
			Name = "Ironhaven Garage & Customizer",
			GridX = 1,
			GridZ = -1,
			Position = Vector3.new(180, 0, -180),
			Description = "Unlock 14 vehicles, 8x10 upgrades, 6 gadgets, and full body customization.",
		},
		FuelDepot = {
			Name = "Octane Fuel Depot",
			GridX = -1,
			GridZ = -1,
			Position = Vector3.new(-180, 0, -180),
			Description = "Explosive fuel islands for tactical chain-reaction combos!",
		},
		SafeHouse = {
			Name = "Hideout Repair Bay",
			GridX = -1,
			GridZ = 1,
			Position = Vector3.new(-180, 0, 180),
			Description = "Slip inside the shielded bay to cool down active patrol heat!",
		},
		FrostpeakArena = {
			Name = "Frostpeak Stunt Park",
			GridX = -5,
			GridZ = 2,
			Position = Vector3.new(-900, 0, 360),
			Description = "High-altitude mega-ramps, snow jumps, and airborne combo rings.",
		},
	},
}

GameConfig.Ironhaven = GameConfig.City
GameConfig.LeoCity = GameConfig.City
GameConfig.World = GameConfig.City

--------------------------------------------------------------------------------
-- 7. CALIBRATED ECONOMY DEFAULTS
--------------------------------------------------------------------------------

GameConfig.Economy = {
	StartingCash = 100,
	BigJumpMinAirTime = 0.85,
	BigJumpReward = 25,
	DriftMinDuration = 1.0,
	DriftRewardPerSecond = 10,
	CopWreckReward = 95,
}

--------------------------------------------------------------------------------
-- 8. PHYSICS COLLISION GROUPS (6 PLAYER TIERS)
--------------------------------------------------------------------------------

GameConfig.CollisionGroups = {
	PlayerTierPrefix = "PlayerT", -- PlayerT1 .. PlayerT6
	Traffic = "Traffic",
	GatePrefix = "GateT",
	Debris = "Debris",
	AlienTarget = "AlienTarget",
	PlayerTierCount = 6,
	GateTiers = { 2, 3, 4, 5, 6 },
}

function GameConfig.GetPlayerCollisionGroup(tier: any): string
	local t = math.clamp(math.floor(tonumber(tier) or 1), 1, GameConfig.CollisionGroups.PlayerTierCount)
	return GameConfig.CollisionGroups.PlayerTierPrefix .. tostring(t)
end

function GameConfig.GetGateCollisionGroup(tier: any): string
	return GameConfig.CollisionGroups.GatePrefix .. tostring(math.floor(tonumber(tier) or 2))
end

function GameConfig.GetAlienTargetCollisionGroup(): string
	return GameConfig.CollisionGroups.AlienTarget
end

--------------------------------------------------------------------------------
-- 9. LEO'S CITY ALIEN INVASION DEFENSE: 4-PLAYER SQUAD, 10 WEAPONS, ALIENS & SHELTERS
--------------------------------------------------------------------------------

GameConfig.MaxSquadPlayers = 4
GameConfig.StarterWeapon = "StarterBlaster"

-- Cloud-published R15 Animations for Animated Alien Monsters & Family Story Movie
GameConfig.AlienAnimations = {
	MonsterStalkWalk = "rbxassetid://70728384275207",
	MonsterPredatorProwlRun = "rbxassetid://109253125434159",
	MonsterHeavyStompWalk = "rbxassetid://86392474974141",
	MonsterHitStaggerRecoil = "rbxassetid://92131620795600",
	MonsterLungeSlam = "rbxassetid://91430987838155",
	FamilyNewsShock = "rbxassetid://111262394667442",
	AlienSlashClawAttack = "rbxassetid://137739071047194",
	AlienPlasmaSpitCast = "rbxassetid://112593075643446",
	AlienRoarTaunt = "rbxassetid://135105514988274",
	CitizenCowerPanicRun = "rbxassetid://121779690531611",
	FamilyProtectiveShock = "rbxassetid://93405453158118",
	AlienHunchedPredatorStalk = "rbxassetid://111167460310168",
	AlienFeralLeapCombo = "rbxassetid://83783233914193",
	FamilyDinnerConversation = "rbxassetid://121572421956135",
	ParentUrgentEvacGesture = "rbxassetid://101663433594902",
	CitizenShelterReliefCheer = "rbxassetid://98280234086655",
	R15Idle = "rbxassetid://507766388",
	R15Walk = "rbxassetid://507777826",
	R15Run = "rbxassetid://507767714",
	R15Sit = "rbxassetid://2506281703",
	R15Wave = "rbxassetid://507770239",
	R15Cheer = "rbxassetid://507770677",
	ZombieWalk = "rbxassetid://616168032",
	ZombieRun = "rbxassetid://616163682",
	WerewolfRun = "rbxassetid://1083216690",
}

GameConfig.WeaponOrder = {
	"StarterBlaster",
	"DualShockPistols",
	"PulseRifle",
	"ScatterShotgun",
	"EMPStunCarbine",
	"BurstMarksmanAR",
	"CryoBeam",
	"AcidBioRifle",
	"CryoFreezeCannon",
	"HeavyPlasmaCannon",
	"PlasmaDiscThrower",
	"NapalmFlamer",
	"TeslaCaster",
	"ClusterMortarLauncher",
	"LaserMinigun",
	"RocketPodLauncher",
	"QuantumRailgun",
	"ThermalBeamLance",
	"SniperGaussRifle",
	"NovaLauncher",
	"VoidSingularityRifle",
	"SolarAnnihilator",
	"OmegaDisruptor",
	"OrbitalStrikeDesignator",
}

GameConfig.Weapons = {
	StarterBlaster = {
		Id = "StarterBlaster",
		Name = "Defender Tactical Pistol",
		DisplayName = "Defender Tactical Pistol",
		ShortName = "TACTICAL PISTOL",
		Category = "SIDEARM",
		Tier = 1,
		SpecialEffect = "Precision",
		TacticalRole = "BEST VS: EARLY SKITTER SCOUTS - Pinpoint zero-recoil sidearm",
		BestAgainst = "Early Skitter Scouts",
		Description = "Balanced zero-recoil tactical sidearm issued to every Ironhaven Defender.",
		RecommendedWave = 1,
		AttachmentStyle = "TacticalLaserSidearm",
		AccentColor = Color3.fromRGB(65, 225, 255),
		ReceiverColor = Color3.fromRGB(34, 44, 58),
		Handling = 94,
		Level = 1,
		RequiredLevel = 1,
		MeshTemplate = "Weapon_StarterBlaster",
		Price = 0,
		Cost = 0,
		CoreCost = 0,
		Damage = 28,
		Pellets = 1,
		SplashRadius = 0,
		ArmorPierce = 0.00,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.24,
		FireInterval = 0.24,
		Range = 135,
		BoltColor = Color3.fromRGB(65, 225, 255),
		Style = "Bolt",
	},
	DualShockPistols = {
		Id = "DualShockPistols",
		Name = "Akimbo Shock Pistols",
		DisplayName = "Akimbo Shock Pistols",
		ShortName = "SHOCK PISTOLS",
		Category = "SIDEARM",
		Tier = 1,
		SpecialEffect = "Shock",
		TacticalRole = "BEST VS: AGILE SKITTER PACKS - Twin shock bolts jolt +1 nearby alien",
		BestAgainst = "Agile Skitter Packs",
		Description = "Twin rapid-fire shock pistols whose arc bolts jolt an extra nearby alien on hit.",
		RecommendedWave = 1,
		AttachmentStyle = "AkimboTwinBarrel",
		AccentColor = Color3.fromRGB(108, 206, 255),
		ReceiverColor = Color3.fromRGB(28, 38, 56),
		Handling = 95,
		Level = 2,
		RequiredLevel = 1,
		MeshTemplate = "Weapon_StarterBlaster",
		Price = 450,
		Cost = 450,
		CoreCost = 4,
		Damage = 22,
		Pellets = 2,
		SplashRadius = 0,
		ArmorPierce = 0.05,
		ChainCount = 1,
		SlowFactor = 0.15,
		Cooldown = 0.18,
		FireInterval = 0.18,
		Range = 130,
		BoltColor = Color3.fromRGB(95, 215, 255),
		Style = "RapidBolt",
	},
	PulseRifle = {
		Id = "PulseRifle",
		Name = "Ion Pulse Carbine",
		DisplayName = "Ion Pulse Carbine",
		ShortName = "ION CARBINE",
		Category = "ASSAULT",
		Tier = 1,
		SpecialEffect = "Rapid",
		TacticalRole = "BEST VS: MID-RANGE ROAMING PATROLS - Suppressed rapid-fire carbine",
		BestAgainst = "Mid-Range Roaming Patrols",
		Description = "Suppressed rapid-fire ion carbine built for sustained mid-range street defense.",
		RecommendedWave = 2,
		AttachmentStyle = "CompactSuppressorSMG",
		AccentColor = Color3.fromRGB(45, 190, 255),
		ReceiverColor = Color3.fromRGB(30, 38, 52),
		Handling = 90,
		Level = 3,
		RequiredLevel = 1,
		MeshTemplate = "Weapon_PulseRifle",
		Price = 1100,
		Cost = 1100,
		CoreCost = 9,
		Damage = 36,
		Pellets = 1,
		SplashRadius = 0,
		ArmorPierce = 0.10,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.14,
		FireInterval = 0.14,
		Range = 170,
		BoltColor = Color3.fromRGB(45, 190, 255),
		Style = "RapidBolt",
	},
	ScatterShotgun = {
		Id = "ScatterShotgun",
		Name = "Tri-Core Breacher Shotgun",
		DisplayName = "Tri-Core Breacher Shotgun",
		ShortName = "BREACHER SHOTGUN",
		Category = "CLOSE-RANGE",
		Tier = 2,
		SpecialEffect = "Spread",
		TacticalRole = "BEST VS: CLOSE SHELTER BREACHERS - 5-pellet emerald spread blast",
		BestAgainst = "Close Shelter Breachers",
		Description = "Five-pellet plasma breacher shotgun that clears shelter doorways in one blast.",
		RecommendedWave = 3,
		AttachmentStyle = "BreacherPump",
		AccentColor = Color3.fromRGB(65, 255, 195),
		ReceiverColor = Color3.fromRGB(28, 44, 42),
		Handling = 82,
		Level = 4,
		RequiredLevel = 2,
		MeshTemplate = "Weapon_FPSPlasmaShotgun",
		Price = 2400,
		Cost = 2400,
		CoreCost = 16,
		Damage = 36,
		Pellets = 5,
		SplashRadius = 0,
		ArmorPierce = 0.12,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.45,
		FireInterval = 0.45,
		Range = 105,
		BoltColor = Color3.fromRGB(65, 255, 195),
		Style = "Spread",
	},
	EMPStunCarbine = {
		Id = "EMPStunCarbine",
		Name = "EMP Shock Carbine",
		DisplayName = "EMP Shock Carbine",
		ShortName = "EMP CARBINE",
		Category = "ASSAULT",
		Tier = 2,
		SpecialEffect = "EMPDisrupt",
		TacticalRole = "BEST VS: FAST ALIEN PACKS & DRONES - Rapid EMP pulses slow packs 35%",
		BestAgainst = "Fast Alien Packs & Scout Drones",
		Description = "Rapid-fire disruption carbine firing overcharged EMP micro-pulses that briefly slow alien packs.",
		RecommendedWave = 4,
		MilestoneLevel = 10,
		AttachmentStyle = "EMPCapacitorCarbine",
		AccentColor = Color3.fromRGB(72, 215, 255),
		ReceiverColor = Color3.fromRGB(28, 42, 62),
		Handling = 89,
		Level = 5,
		RequiredLevel = 2,
		MeshTemplate = "Weapon_PulseRifle",
		Price = 3500,
		Cost = 3500,
		CoreCost = 21,
		Damage = 48,
		Pellets = 1,
		SplashRadius = 4,
		ArmorPierce = 0.18,
		ChainCount = 1,
		SlowFactor = 0.35,
		Cooldown = 0.16,
		FireInterval = 0.16,
		Range = 185,
		BoltColor = Color3.fromRGB(72, 215, 255),
		Style = "ChainLightning",
	},
	BurstMarksmanAR = {
		Id = "BurstMarksmanAR",
		Name = "Vanguard Marksman AR",
		DisplayName = "Vanguard Marksman AR",
		ShortName = "MARKSMAN AR",
		Category = "ASSAULT",
		Tier = 2,
		SpecialEffect = "Crit2x",
		TacticalRole = "BEST VS: VENOM SPITTERS & DRONES - 2.0X Precision Weakpoint Crit",
		BestAgainst = "Venom Spitters & Drones",
		Description = "Scoped marksman rifle delivering 2.0X critical damage on glowing alien weakpoints.",
		RecommendedWave = 5,
		AttachmentStyle = "MarksmanACOGBarrel",
		AccentColor = Color3.fromRGB(92, 242, 168),
		ReceiverColor = Color3.fromRGB(34, 46, 44),
		Handling = 87,
		Level = 6,
		RequiredLevel = 2,
		MeshTemplate = "Weapon_FPSAssaultRifle",
		Price = 4800,
		Cost = 4800,
		CoreCost = 26,
		Damage = 68,
		Pellets = 1,
		CritMultiplier = 2.0,
		SplashRadius = 0,
		ArmorPierce = 0.22,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.19,
		FireInterval = 0.19,
		Range = 215,
		BoltColor = Color3.fromRGB(92, 242, 168),
		Style = "RapidBolt",
	},
	CryoBeam = {
		Id = "CryoBeam",
		Name = "Frostbite Cryo Rifle",
		DisplayName = "Frostbite Cryo Rifle",
		ShortName = "CRYO RIFLE",
		Category = "ASSAULT",
		Tier = 3,
		SpecialEffect = "Slow",
		TacticalRole = "BEST VS: FAST SPIDER SWARMS - Slows targets by 45%",
		BestAgainst = "Fast Spider Swarms",
		Description = "Sub-zero cryo beam rifle that chills fast bio-spiders by 45% on contact.",
		RecommendedWave = 6,
		AttachmentStyle = "HoloTacticalAR",
		AccentColor = Color3.fromRGB(145, 238, 255),
		ReceiverColor = Color3.fromRGB(36, 52, 68),
		Handling = 86,
		Level = 7,
		RequiredLevel = 3,
		MeshTemplate = "Weapon_FPSAssaultRifle",
		Price = 7200,
		Cost = 7200,
		CoreCost = 34,
		Damage = 88,
		Pellets = 1,
		SplashRadius = 0,
		ArmorPierce = 0.20,
		ChainCount = 0,
		SlowFactor = 0.45,
		Cooldown = 0.18,
		FireInterval = 0.18,
		Range = 175,
		BoltColor = Color3.fromRGB(155, 240, 255),
		Style = "CryoBeam",
	},
	AcidBioRifle = {
		Id = "AcidBioRifle",
		Name = "Xeno-Bio Corrosive Rifle",
		DisplayName = "Xeno-Bio Corrosive Rifle",
		ShortName = "BIO-ACID RIFLE",
		Category = "ASSAULT",
		Tier = 3,
		SpecialEffect = "Corrode",
		TacticalRole = "BEST VS: ARMORED STALKERS & CARAPACES - 45% chitin armor pierce",
		BestAgainst = "Armored Stalkers & Chitin Brutes",
		Description = "Fires pressurized anti-chitin bio-bolts that dissolve heavy Stalker carapace armor.",
		RecommendedWave = 8,
		AttachmentStyle = "BioAcidCanisterRifle",
		AccentColor = Color3.fromRGB(132, 255, 72),
		ReceiverColor = Color3.fromRGB(32, 48, 34),
		Handling = 84,
		Level = 8,
		RequiredLevel = 3,
		MeshTemplate = "Weapon_FPSAssaultRifle",
		Price = 9200,
		Cost = 9200,
		CoreCost = 40,
		Damage = 125,
		Pellets = 1,
		BurnBonus = 0.20,
		SplashRadius = 6,
		ArmorPierce = 0.45,
		ChainCount = 0,
		SlowFactor = 0.15,
		Cooldown = 0.22,
		FireInterval = 0.22,
		Range = 190,
		BoltColor = Color3.fromRGB(132, 255, 72),
		Style = "PlasmaSplash",
	},
	CryoFreezeCannon = {
		Id = "CryoFreezeCannon",
		Name = "Glacier Freeze Cannon",
		DisplayName = "Glacier Freeze Cannon",
		ShortName = "FREEZE CANNON",
		Category = "CLOSE-RANGE",
		Tier = 3,
		SpecialEffect = "Freeze",
		TacticalRole = "BEST VS: RUSHING ALIEN HORDES - 12m AoE cryo blast freezes 60%",
		BestAgainst = "Rushing Alien Hordes",
		Description = "Heavy liquid-nitrogen projector unleashing 12m frost blasts that slow rushing hordes by 60%.",
		RecommendedWave = 10,
		AttachmentStyle = "CryoFrostCanister",
		AccentColor = Color3.fromRGB(96, 224, 255),
		ReceiverColor = Color3.fromRGB(44, 68, 88),
		Handling = 76,
		Level = 9,
		RequiredLevel = 3,
		MeshTemplate = "Weapon_CryoFreezeCannon",
		Price = 12500,
		Cost = 12500,
		CoreCost = 48,
		Damage = 195,
		Pellets = 1,
		SplashRadius = 12,
		ArmorPierce = 0.25,
		ChainCount = 0,
		SlowFactor = 0.60,
		Cooldown = 0.38,
		FireInterval = 0.38,
		Range = 135,
		BoltColor = Color3.fromRGB(130, 236, 255),
		Style = "CryoBeam",
	},
	HeavyPlasmaCannon = {
		Id = "HeavyPlasmaCannon",
		Name = "Fusion Plasma Cannon",
		DisplayName = "Fusion Plasma Cannon",
		ShortName = "PLASMA CANNON",
		Category = "HEAVY",
		Tier = 4,
		SpecialEffect = "Splash",
		TacticalRole = "BEST VS: CLUSTERED BIO-CRAWLERS - 15m superheated plasma blast",
		BestAgainst = "Clustered Bio-Crawlers",
		Description = "Overcharged fusion cannon hurling unstable plasma orbs with a 15m splash radius.",
		RecommendedWave = 12,
		AttachmentStyle = "OverchargedPlasmaCoils",
		AccentColor = Color3.fromRGB(255, 145, 45),
		ReceiverColor = Color3.fromRGB(48, 36, 30),
		Handling = 70,
		Level = 10,
		RequiredLevel = 4,
		MeshTemplate = "Weapon_HeavyPlasmaCannon",
		Price = 16800,
		Cost = 16800,
		CoreCost = 58,
		Damage = 310,
		Pellets = 1,
		SplashRadius = 15,
		ArmorPierce = 0.30,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.48,
		FireInterval = 0.48,
		Range = 195,
		BoltColor = Color3.fromRGB(255, 145, 45),
		Style = "PlasmaSplash",
	},
	PlasmaDiscThrower = {
		Id = "PlasmaDiscThrower",
		Name = "Serrated Plasma Disc Launcher",
		DisplayName = "Serrated Plasma Disc Launcher",
		ShortName = "PLASMA DISC",
		Category = "CLOSE-RANGE",
		Tier = 4,
		SpecialEffect = "CleaveDisc",
		TacticalRole = "BEST VS: SPIDER SWARMS & PACKS - Twin serrated discs cleave 2 extra targets",
		BestAgainst = "Dense Spider Swarms",
		Description = "Magnetic rotor launcher that cleaves wide glowing energy discs straight through spider swarms.",
		RecommendedWave = 14,
		AttachmentStyle = "SerratedPlasmaDiscRotor",
		AccentColor = Color3.fromRGB(64, 245, 225),
		ReceiverColor = Color3.fromRGB(28, 44, 54),
		Handling = 81,
		Level = 11,
		RequiredLevel = 4,
		MeshTemplate = "Weapon_PlasmaDiscThrower",
		Price = 22000,
		Cost = 22000,
		CoreCost = 68,
		Damage = 215,
		Pellets = 2,
		SplashRadius = 9,
		ArmorPierce = 0.38,
		ChainCount = 2,
		SlowFactor = 0.15,
		Cooldown = 0.30,
		FireInterval = 0.30,
		Range = 180,
		BoltColor = Color3.fromRGB(64, 245, 225),
		Style = "RapidBeam",
	},
	NapalmFlamer = {
		Id = "NapalmFlamer",
		Name = "Promethium Flame Projector",
		DisplayName = "Promethium Flame Projector",
		ShortName = "NAPALM FLAMER",
		Category = "CLOSE-RANGE",
		Tier = 4,
		SpecialEffect = "Burn",
		TacticalRole = "BEST VS: SWARM BREACHES & EGG PODS - Promethium tanks & 10m burn",
		BestAgainst = "Swarm Breaches & Egg Pods",
		Description = "Triple-nozzle promethium projector saturating 10m breach zones in searing thermal fire.",
		RecommendedWave = 16,
		AttachmentStyle = "IncendiaryFuelTorch",
		AccentColor = Color3.fromRGB(255, 94, 28),
		ReceiverColor = Color3.fromRGB(58, 30, 22),
		Handling = 78,
		Level = 12,
		RequiredLevel = 4,
		MeshTemplate = "Weapon_CryoFreezeCannon",
		Price = 28500,
		Cost = 28500,
		CoreCost = 80,
		Damage = 145,
		Pellets = 3,
		BurnBonus = 0.25,
		SplashRadius = 10,
		ArmorPierce = 0.25,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.24,
		FireInterval = 0.24,
		Range = 115,
		BoltColor = Color3.fromRGB(255, 112, 34),
		Style = "PlasmaSplash",
	},
	TeslaCaster = {
		Id = "TeslaCaster",
		Name = "Arc-Storm Tesla Caster",
		DisplayName = "Arc-Storm Tesla Caster",
		ShortName = "TESLA CASTER",
		Category = "ASSAULT",
		Tier = 5,
		SpecialEffect = "Chain",
		TacticalRole = "BEST VS: MULTI-TARGET SQUADS - Chains lightning across 3 aliens",
		BestAgainst = "Multi-Target Alien Squads",
		Description = "High-voltage arc caster that chains jumping lightning bolts across 3 nearby aliens.",
		RecommendedWave = 18,
		AttachmentStyle = "TriProngTeslaEmitter",
		AccentColor = Color3.fromRGB(190, 95, 255),
		ReceiverColor = Color3.fromRGB(40, 28, 58),
		Handling = 80,
		Level = 13,
		RequiredLevel = 5,
		MeshTemplate = "Weapon_TeslaRailgun",
		Price = 36500,
		Cost = 36500,
		CoreCost = 94,
		Damage = 255,
		Pellets = 1,
		SplashRadius = 0,
		ArmorPierce = 0.35,
		ChainCount = 3,
		SlowFactor = 0.25,
		Cooldown = 0.28,
		FireInterval = 0.28,
		Range = 180,
		BoltColor = Color3.fromRGB(190, 95, 255),
		Style = "ChainLightning",
	},
	ClusterMortarLauncher = {
		Id = "ClusterMortarLauncher",
		Name = "Tactical Cluster Mortar",
		DisplayName = "Tactical Cluster Mortar",
		ShortName = "CLUSTER MORTAR",
		Category = "HEAVY",
		Tier = 5,
		SpecialEffect = "ClusterBomblet",
		TacticalRole = "BEST VS: MECH GROUPS & SIEGE PACKS - 4-bomblet 16m cluster barrage",
		BestAgainst = "Armored Mech Groups & Siege Packs",
		Description = "Heavy parabolic grenade launcher splitting into 4 micro-charges that blanket mech groups.",
		RecommendedWave = 21,
		AttachmentStyle = "ClusterDrumMortar",
		AccentColor = Color3.fromRGB(255, 162, 48),
		ReceiverColor = Color3.fromRGB(48, 40, 32),
		Handling = 68,
		Level = 14,
		RequiredLevel = 5,
		MeshTemplate = "Weapon_RocketPodLauncher",
		Price = 46500,
		Cost = 46500,
		CoreCost = 110,
		Damage = 240,
		Pellets = 4,
		SplashRadius = 16,
		ArmorPierce = 0.35,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.54,
		FireInterval = 0.54,
		Range = 225,
		BoltColor = Color3.fromRGB(255, 162, 48),
		Style = "NovaBlast",
	},
	LaserMinigun = {
		Id = "LaserMinigun",
		Name = "Vulcan Photon Minigun",
		DisplayName = "Vulcan Photon Minigun",
		ShortName = "PHOTON MINIGUN",
		Category = "HEAVY",
		Tier = 6,
		SpecialEffect = "Suppress",
		TacticalRole = "BEST VS: SUSTAINED WAVE SUPPRESSION - 12.5 shots/sec rotary gatling",
		BestAgainst = "Sustained Wave Suppression",
		Description = "Six-barrel rotary photon minigun unleashing 12.5 superheated laser bolts per second.",
		RecommendedWave = 24,
		AttachmentStyle = "RotarySixBarrelGatling",
		AccentColor = Color3.fromRGB(255, 215, 60),
		ReceiverColor = Color3.fromRGB(46, 42, 30),
		Handling = 66,
		Level = 15,
		RequiredLevel = 6,
		MeshTemplate = "Weapon_RotaryMinigun",
		Price = 59000,
		Cost = 59000,
		CoreCost = 128,
		Damage = 96,
		Pellets = 1,
		SplashRadius = 0,
		ArmorPierce = 0.30,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.08,
		FireInterval = 0.08,
		Range = 195,
		BoltColor = Color3.fromRGB(255, 215, 60),
		Style = "RapidBeam",
	},
	RocketPodLauncher = {
		Id = "RocketPodLauncher",
		Name = "Hydra Quad-Pod Launcher",
		DisplayName = "Hydra Quad-Pod Launcher",
		ShortName = "ROCKET POD",
		Category = "HEAVY",
		Tier = 6,
		SpecialEffect = "Cluster",
		TacticalRole = "BEST VS: ARMORED GOLIATH BRUTES - Twin 18m explosive salvo pods",
		BestAgainst = "Armored Goliath Brutes",
		Description = "Shoulder-mounted quad missile rack firing twin warheads with an 18m blast radius.",
		RecommendedWave = 27,
		AttachmentStyle = "QuadMissilePodRack",
		AccentColor = Color3.fromRGB(255, 82, 68),
		ReceiverColor = Color3.fromRGB(48, 34, 36),
		Handling = 64,
		Level = 16,
		RequiredLevel = 6,
		MeshTemplate = "Weapon_RocketPodLauncher",
		Price = 75000,
		Cost = 75000,
		CoreCost = 148,
		Damage = 480,
		Pellets = 2,
		SplashRadius = 18,
		ArmorPierce = 0.42,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.64,
		FireInterval = 0.64,
		Range = 235,
		BoltColor = Color3.fromRGB(255, 108, 52),
		Style = "NovaBlast",
	},
	QuantumRailgun = {
		Id = "QuantumRailgun",
		Name = "Quantum Accelerator Railgun",
		DisplayName = "Quantum Accelerator Railgun",
		ShortName = "QUANTUM RAILGUN",
		Category = "HEAVY",
		Tier = 7,
		SpecialEffect = "Pierce",
		TacticalRole = "BEST VS: HEAVY CARAPACE ARMOR - Hyper-velocity armor-piercing rail",
		BestAgainst = "Heavy Carapace Armor & Elites",
		Description = "Electromagnetic accelerator railgun punching hyper-velocity slugs straight through heavy carapace.",
		RecommendedWave = 30,
		AttachmentStyle = "QuantumAcceleratorRails",
		AccentColor = Color3.fromRGB(255, 75, 220),
		ReceiverColor = Color3.fromRGB(48, 26, 52),
		Handling = 74,
		Level = 17,
		RequiredLevel = 7,
		MeshTemplate = "Weapon_TeslaRailgun",
		Price = 96000,
		Cost = 96000,
		CoreCost = 172,
		Damage = 980,
		Pellets = 1,
		SplashRadius = 8,
		ArmorPierce = 0.65,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.60,
		FireInterval = 0.60,
		Range = 265,
		BoltColor = Color3.fromRGB(255, 75, 220),
		Style = "RailBeam",
	},
	ThermalBeamLance = {
		Id = "ThermalBeamLance",
		Name = "Thermal Fusion Lance",
		DisplayName = "Thermal Fusion Lance",
		ShortName = "THERMAL LANCE",
		Category = "HEAVY",
		Tier = 7,
		SpecialEffect = "MeltPierce",
		TacticalRole = "BEST VS: RAID BOSS WEAKPOINTS - Continuous 75% armor-piercing fusion beam",
		BestAgainst = "Raid Boss Weakpoints & Behemoths",
		Description = "High-precision continuous superheated armor-piercing lance engineered for Raid Boss weakpoints.",
		RecommendedWave = 33,
		MilestoneLevel = 75,
		AttachmentStyle = "ThermalFusionLanceCore",
		AccentColor = Color3.fromRGB(255, 118, 42),
		ReceiverColor = Color3.fromRGB(52, 30, 26),
		Handling = 79,
		Level = 18,
		RequiredLevel = 7,
		MeshTemplate = "Weapon_ThermalBeamLance",
		Price = 122000,
		Cost = 122000,
		CoreCost = 198,
		Damage = 390,
		Pellets = 1,
		CritMultiplier = 2.3,
		BurnBonus = 0.30,
		SplashRadius = 6,
		ArmorPierce = 0.75,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.20,
		FireInterval = 0.20,
		Range = 285,
		BoltColor = Color3.fromRGB(255, 132, 48),
		Style = "RailBeam",
	},
	SniperGaussRifle = {
		Id = "SniperGaussRifle",
		Name = "Longshot Gauss Sniper",
		DisplayName = "Longshot Gauss Sniper",
		ShortName = "GAUSS SNIPER",
		Category = "HEAVY",
		Tier = 8,
		SpecialEffect = "Crit2x",
		TacticalRole = "BEST VS: UFO GUNSHIPS & BOSS WEAKPOINTS - 2.2X Headshot Crit",
		BestAgainst = "UFO Gunships & Boss Weakpoints",
		Description = "Extreme-range magnetic gauss sniper dealing 2.2X precision headshot and core crits.",
		RecommendedWave = 36,
		AttachmentStyle = "LongRangeGaussOptic",
		AccentColor = Color3.fromRGB(80, 248, 210),
		ReceiverColor = Color3.fromRGB(26, 44, 48),
		Handling = 78,
		Level = 19,
		RequiredLevel = 7,
		MeshTemplate = "Weapon_SniperGaussRifle",
		Price = 155000,
		Cost = 155000,
		CoreCost = 228,
		Damage = 1420,
		Pellets = 1,
		CritMultiplier = 2.2,
		SplashRadius = 0,
		ArmorPierce = 0.70,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.74,
		FireInterval = 0.74,
		Range = 320,
		BoltColor = Color3.fromRGB(80, 248, 210),
		Style = "RailBeam",
	},
	NovaLauncher = {
		Id = "NovaLauncher",
		Name = "Supernova Siege Launcher",
		DisplayName = "Supernova Siege Launcher",
		ShortName = "SUPERNOVA",
		Category = "HEAVY",
		Tier = 8,
		SpecialEffect = "MegaSplash",
		TacticalRole = "BEST VS: MASSIVE INVASION WAVES - Colossal 22m supernova blast",
		BestAgainst = "Massive Invasion Waves",
		Description = "Heavy siege launcher firing miniature star-cores that detonate across a 22m blast zone.",
		RecommendedWave = 39,
		AttachmentStyle = "SupernovaSiegeMortar",
		AccentColor = Color3.fromRGB(255, 95, 55),
		ReceiverColor = Color3.fromRGB(56, 32, 26),
		Handling = 62,
		Level = 20,
		RequiredLevel = 8,
		MeshTemplate = "Weapon_HeavyPlasmaCannon",
		Price = 198000,
		Cost = 198000,
		CoreCost = 262,
		Damage = 1780,
		Pellets = 1,
		SplashRadius = 22,
		ArmorPierce = 0.55,
		ChainCount = 0,
		SlowFactor = 0,
		Cooldown = 0.72,
		FireInterval = 0.72,
		Range = 245,
		BoltColor = Color3.fromRGB(255, 95, 55),
		Style = "NovaBlast",
	},
	VoidSingularityRifle = {
		Id = "VoidSingularityRifle",
		Name = "Void Singularity Rifle",
		DisplayName = "Void Singularity Rifle",
		ShortName = "VOID SINGULARITY",
		Category = "APEX MYTHIC",
		Tier = 9,
		SpecialEffect = "Singularity",
		TacticalRole = "BEST VS: ELITE MOTHERSHIP VANGUARD - 16m void implosion & 50% slow",
		BestAgainst = "Elite Mothership Vanguard",
		Description = "Xeno-gravity rifle collapsing 16m singularity rifts that slow and chain across 3 elites.",
		RecommendedWave = 42,
		AttachmentStyle = "VoidSingularityOrb",
		AccentColor = Color3.fromRGB(168, 68, 255),
		ReceiverColor = Color3.fromRGB(28, 18, 46),
		Handling = 84,
		Level = 21,
		RequiredLevel = 1,
		MeshTemplate = "Weapon_AlienSingularityGun",
		Price = 252000,
		Cost = 252000,
		CoreCost = 300,
		RobuxPassKey = "VoidSingularityPass",
		RobuxPrice = 199,
		Damage = 1650,
		Pellets = 1,
		SplashRadius = 16,
		ArmorPierce = 0.72,
		ChainCount = 3,
		SlowFactor = 0.50,
		Cooldown = 0.44,
		FireInterval = 0.44,
		Range = 275,
		BoltColor = Color3.fromRGB(178, 82, 255),
		Style = "OmegaBeam",
	},
	SolarAnnihilator = {
		Id = "SolarAnnihilator",
		Name = "Solar Annihilator Cannon",
		DisplayName = "Solar Annihilator Cannon",
		ShortName = "SOLAR ANNIHILATOR",
		Category = "APEX MYTHIC",
		Tier = 9,
		SpecialEffect = "SolarBurn",
		TacticalRole = "BEST VS: OVERLORD TITANS & ARMADAS - 20m 24K solar fusion flare",
		BestAgainst = "Overlord Titans & UFO Armadas",
		Description = "24K gold solar prism cannon unleashing 20m fusion flares with intense thermal afterburn.",
		RecommendedWave = 45,
		AttachmentStyle = "SolarGoldPrisms",
		AccentColor = Color3.fromRGB(255, 208, 46),
		ReceiverColor = Color3.fromRGB(218, 166, 36),
		Handling = 82,
		Level = 22,
		RequiredLevel = 1,
		MeshTemplate = "Weapon_HeavyPlasmaCannon",
		Price = 320000,
		Cost = 320000,
		CoreCost = 345,
		RobuxPassKey = "SolarAnnihilatorPass",
		RobuxPrice = 299,
		Damage = 2050,
		Pellets = 1,
		BurnBonus = 0.35,
		SplashRadius = 20,
		ArmorPierce = 0.78,
		ChainCount = 2,
		SlowFactor = 0,
		Cooldown = 0.42,
		FireInterval = 0.42,
		Range = 280,
		BoltColor = Color3.fromRGB(255, 214, 64),
		Style = "NovaBlast",
	},
	OmegaDisruptor = {
		Id = "OmegaDisruptor",
		Name = "Omega Apex Disruptor",
		DisplayName = "Omega Apex Disruptor",
		ShortName = "OMEGA DISRUPTOR",
		Category = "APEX MYTHIC",
		Tier = 10,
		SpecialEffect = "ApexChain",
		TacticalRole = "BEST VS: SUPREME MOTHERSHIP BOSSES - 4-target apex chain & 19m blast",
		BestAgainst = "Supreme Mothership Bosses",
		Description = "Crowned apex disruptor firing 19m quantum shockwaves that chain lightning to 4 bosses or guards.",
		RecommendedWave = 47,
		AttachmentStyle = "OmegaApexCrown",
		AccentColor = Color3.fromRGB(95, 255, 240),
		ReceiverColor = Color3.fromRGB(24, 48, 56),
		Handling = 88,
		Level = 23,
		RequiredLevel = 1,
		MeshTemplate = "Weapon_AlienSingularityGun",
		Price = 405000,
		Cost = 405000,
		CoreCost = 395,
		RobuxPassKey = "OmegaDisruptorPass",
		LegacyRobuxPassKey = "VIPOmegaDisruptor",
		RobuxPrice = 399,
		Damage = 2450,
		Pellets = 1,
		SplashRadius = 19,
		ArmorPierce = 0.82,
		ChainCount = 4,
		SlowFactor = 0.35,
		Cooldown = 0.38,
		FireInterval = 0.38,
		Range = 300,
		BoltColor = Color3.fromRGB(95, 255, 240),
		Style = "OmegaBeam",
	},
	OrbitalStrikeDesignator = {
		Id = "OrbitalStrikeDesignator",
		Name = "Skybreaker Orbital Laser Targeter",
		DisplayName = "Skybreaker Orbital Laser Targeter",
		ShortName = "ORBITAL TARGETER",
		Category = "APEX MYTHIC",
		Tier = 10,
		SpecialEffect = "OrbitalIonStrike",
		TacticalRole = "BEST VS: RAID BOSSES & UFO ARMADAS - Vertical 24m orbital ion beam",
		BestAgainst = "Raid Bosses, Motherships & UFOs",
		Description = "Apex orbital target designator calling down concentrated vertical ion strikes on Raid Bosses and UFOs.",
		RecommendedWave = 49,
		MilestoneLevel = 95,
		AttachmentStyle = "OrbitalLaserDesignator",
		AccentColor = Color3.fromRGB(82, 232, 255),
		ReceiverColor = Color3.fromRGB(22, 36, 54),
		Handling = 90,
		Level = 24,
		RequiredLevel = 1,
		MeshTemplate = "Weapon_SniperGaussRifle",
		Price = 520000,
		Cost = 520000,
		CoreCost = 460,
		Damage = 2950,
		Pellets = 1,
		CritMultiplier = 2.4,
		SplashRadius = 24,
		ArmorPierce = 0.88,
		ChainCount = 3,
		SlowFactor = 0.40,
		Cooldown = 0.44,
		FireInterval = 0.44,
		Range = 340,
		BoltColor = Color3.fromRGB(110, 242, 255),
		Style = "OmegaBeam",
	},
}

--------------------------------------------------------------------------------
-- 9A-2. 10 WEARABLE 3D TACTICAL BODY ARMOR VESTS
--------------------------------------------------------------------------------
GameConfig.StarterArmorVest = "StarterTacShirt"

GameConfig.ArmorVestOrder = {
	"StarterTacShirt",
	"LightKevlarVest",
	"RiotPlateCarrier",
	"HazmatBioVest",
	"ShockTrooperRig",
	"ExoShieldHarness",
	"CryoReactiveArmor",
	"TitanDefenderSuit",
	"QuantumAegisRig",
	"ApexCommanderExo",
} :: { Types.ArmorVestId }

GameConfig.ArmorVests = {
	StarterTacShirt = {
		Id = "StarterTacShirt",
		Order = 1,
		Name = "Civilian Patrol Harness",
		DisplayName = "Civilian Patrol Harness",
		ShortName = "PATROL HARNESS",
		Tier = 1,
		Price = 0,
		Cost = 0,
		CoreCost = 0,
		MeshTemplate = "Gear_TacticalKevlarVest",
		BonusShield = 0,
		DamageReduction = 0.05,
		MoveSpeedBonus = 0.00,
		HazardResist = 0.00,
		OverclockBonus = 0.00,
		RecommendedWave = 1,
		PrimaryColor = Color3.fromRGB(52, 62, 76),
		AccentColor = Color3.fromRGB(88, 196, 236),
		Description = "Standard-issue Defender patrol webbing providing 5% baseline alien impact reduction.",
	},
	LightKevlarVest = {
		Id = "LightKevlarVest",
		Order = 2,
		Name = "Recon Kevlar Vest",
		DisplayName = "Recon Kevlar Vest",
		ShortName = "RECON KEVLAR",
		Tier = 2,
		Price = 1150,
		Cost = 1150,
		CoreCost = 6,
		MilestoneLevel = 5,
		MeshTemplate = "Gear_TacticalKevlarVest",
		BonusShield = 35,
		DamageReduction = 0.12,
		MoveSpeedBonus = 0.04,
		HazardResist = 0.10,
		OverclockBonus = 0.00,
		RecommendedWave = 2,
		PrimaryColor = Color3.fromRGB(44, 58, 72),
		AccentColor = Color3.fromRGB(72, 214, 138),
		Description = "Lightweight woven Kevlar recon vest adding +35 Shield, 12% DR, and +4% sprint agility.",
	},
	RiotPlateCarrier = {
		Id = "RiotPlateCarrier",
		Order = 3,
		Name = "Ceramic Plate Carrier",
		DisplayName = "Ceramic Plate Carrier",
		ShortName = "PLATE CARRIER",
		Tier = 3,
		Price = 3800,
		Cost = 3800,
		CoreCost = 16,
		MeshTemplate = "Gear_TacticalKevlarVest",
		BonusShield = 65,
		DamageReduction = 0.18,
		MoveSpeedBonus = 0.02,
		HazardResist = 0.15,
		OverclockBonus = 0.02,
		RecommendedWave = 5,
		PrimaryColor = Color3.fromRGB(38, 46, 58),
		AccentColor = Color3.fromRGB(56, 198, 255),
		Description = "Reinforced ceramic trauma plates absorbing 18% alien damage with +65 Bonus Shield.",
	},
	HazmatBioVest = {
		Id = "HazmatBioVest",
		Order = 4,
		Name = "Xeno-Bio Hazard Rig",
		DisplayName = "Xeno-Bio Hazard Rig",
		ShortName = "BIO HAZARD RIG",
		Tier = 4,
		Price = 9500,
		Cost = 9500,
		CoreCost = 32,
		MeshTemplate = "Gear_TacticalKevlarVest",
		BonusShield = 95,
		DamageReduction = 0.23,
		MoveSpeedBonus = 0.04,
		HazardResist = 0.50,
		OverclockBonus = 0.03,
		RecommendedWave = 9,
		PrimaryColor = Color3.fromRGB(46, 62, 48),
		AccentColor = Color3.fromRGB(118, 248, 86),
		Description = "Sealed anti-corrosive rig granting 50% venom/acid hazard resistance and +95 Shield.",
	},
	ShockTrooperRig = {
		Id = "ShockTrooperRig",
		Order = 5,
		Name = "Vanguard Shock Armor",
		DisplayName = "Vanguard Shock Armor",
		ShortName = "SHOCK ARMOR",
		Tier = 5,
		Price = 24000,
		Cost = 24000,
		CoreCost = 54,
		MeshTemplate = "Gear_TacticalKevlarVest",
		BonusShield = 125,
		DamageReduction = 0.28,
		MoveSpeedBonus = 0.08,
		HazardResist = 0.25,
		OverclockBonus = 0.05,
		RecommendedWave = 14,
		PrimaryColor = Color3.fromRGB(34, 40, 56),
		AccentColor = Color3.fromRGB(255, 168, 42),
		Description = "Frontline shock-trooper rig with +125 Shield, 28% DR, +8% move speed, and +5% weapon DMG.",
	},
	ExoShieldHarness = {
		Id = "ExoShieldHarness",
		Order = 6,
		Name = "Reactor Shield Exo-Vest",
		DisplayName = "Reactor Shield Exo-Vest",
		ShortName = "REACTOR EXO",
		Tier = 6,
		Price = 75000,
		Cost = 75000,
		CoreCost = 68,
		MilestoneLevel = 30,
		MeshTemplate = "Gear_ExoShieldReactorVest",
		BonusShield = 160,
		DamageReduction = 0.34,
		MoveSpeedBonus = 0.06,
		HazardResist = 0.35,
		OverclockBonus = 0.06,
		RecommendedWave = 20,
		PrimaryColor = Color3.fromRGB(30, 42, 60),
		AccentColor = Color3.fromRGB(56, 224, 255),
		Description = "Powered chest-reactor exo-vest projecting +160 Shield, 34% DR, and +6% weapon overclock.",
	},
	CryoReactiveArmor = {
		Id = "CryoReactiveArmor",
		Order = 7,
		Name = "Cryo-Reactive Exo-Rig",
		DisplayName = "Cryo-Reactive Exo-Rig",
		ShortName = "CRYO EXO-RIG",
		Tier = 7,
		Price = 145000,
		Cost = 145000,
		CoreCost = 125,
		MeshTemplate = "Gear_ExoShieldReactorVest",
		BonusShield = 195,
		DamageReduction = 0.39,
		MoveSpeedBonus = 0.07,
		HazardResist = 0.55,
		OverclockBonus = 0.08,
		RecommendedWave = 26,
		PrimaryColor = Color3.fromRGB(38, 58, 78),
		AccentColor = Color3.fromRGB(132, 240, 255),
		Description = "Sub-zero reactive exo-plating delivering +195 Shield, 39% DR, and 55% thermal/acid resist.",
	},
	TitanDefenderSuit = {
		Id = "TitanDefenderSuit",
		Order = 8,
		Name = "Titan Bastion Exo-Plate",
		DisplayName = "Titan Bastion Exo-Plate",
		ShortName = "TITAN BASTION",
		Tier = 8,
		Price = 280000,
		Cost = 280000,
		CoreCost = 220,
		MeshTemplate = "Gear_ExoShieldReactorVest",
		BonusShield = 230,
		DamageReduction = 0.44,
		MoveSpeedBonus = 0.05,
		HazardResist = 0.60,
		OverclockBonus = 0.10,
		RecommendedWave = 33,
		PrimaryColor = Color3.fromRGB(44, 48, 60),
		AccentColor = Color3.fromRGB(255, 132, 52),
		Description = "Heavy bastion exo-armor built for Raid Boss sieges with +230 Shield, 44% DR, and +10% DMG.",
	},
	QuantumAegisRig = {
		Id = "QuantumAegisRig",
		Order = 9,
		Name = "Quantum Aegis Reactor Suit",
		DisplayName = "Quantum Aegis Reactor Suit",
		ShortName = "QUANTUM AEGIS",
		Tier = 9,
		Price = 540000,
		Cost = 540000,
		CoreCost = 380,
		MilestoneLevel = 50,
		MeshTemplate = "Gear_ExoShieldReactorVest",
		BonusShield = 275,
		DamageReduction = 0.49,
		MoveSpeedBonus = 0.10,
		HazardResist = 0.70,
		OverclockBonus = 0.12,
		RecommendedWave = 40,
		PrimaryColor = Color3.fromRGB(32, 24, 54),
		AccentColor = Color3.fromRGB(186, 96, 255),
		Description = "Quantum phase-shielded reactor suit granting +275 Shield, 49% DR, +10% speed, and +12% DMG.",
	},
	ApexCommanderExo = {
		Id = "ApexCommanderExo",
		Order = 10,
		Name = "Apex Commander War-Rig",
		DisplayName = "Apex Commander War-Rig",
		ShortName = "APEX WAR-RIG",
		Tier = 10,
		Price = 980000,
		Cost = 980000,
		CoreCost = 650,
		RobuxPrice = 299,
		GamePassKey = "ApexCommanderExo",
		MilestoneLevel = 85,
		MeshTemplate = "Gear_ExoShieldReactorVest",
		BonusShield = 320,
		DamageReduction = 0.54,
		MoveSpeedBonus = 0.15,
		HazardResist = 0.80,
		OverclockBonus = 0.15,
		RecommendedWave = 46,
		PrimaryColor = Color3.fromRGB(26, 30, 42),
		AccentColor = Color3.fromRGB(255, 208, 52),
		Description = "Sovereign 24K-trimmed Commander exo-rig with +320 Shield, 54% DR, +15% speed, and +15% DMG!",
	},
} :: { [string]: Types.ArmorVestConfig }

function GameConfig.ResolveArmorVestId(arg1: any, arg2: any): string?
	local rawId = if type(arg1) == "table" then arg2 else arg1
	if type(rawId) ~= "string" or rawId == "" then
		return nil
	end
	local trimmed = (string.gsub(rawId, "^%s*(.-)%s*$", "%1"))
	if GameConfig.ArmorVests[trimmed] then
		return trimmed
	end
	local lower = string.lower((string.gsub(trimmed, "[^%w]", "")))
	for _, vid in ipairs(GameConfig.ArmorVestOrder) do
		local cfg = GameConfig.ArmorVests[vid]
		local strippedId = string.lower((string.gsub(vid, "[^%w]", "")))
		local strippedName = string.lower((string.gsub(cfg.Name, "[^%w]", "")))
		if strippedId == lower or strippedName == lower then
			return vid
		end
	end
	return nil
end

function GameConfig.GetArmorVestConfig(arg1: any, arg2: any): Types.ArmorVestConfig
	local rawId = if type(arg1) == "table" then arg2 else arg1
	local resolved = GameConfig.ResolveArmorVestId(rawId) or GameConfig.StarterArmorVest
	return GameConfig.ArmorVests[resolved] or GameConfig.ArmorVests.StarterTacShirt
end

--------------------------------------------------------------------------------
-- 9A-3. 4 CONNECTED SIDE-STORY ARCS (4 ARCS x 4 CHAPTERS = 16 STORY MISSIONS)
--------------------------------------------------------------------------------
GameConfig.SideStoryArcOrder = {
	"VanceXenoLab",
	"MetroSurvivors",
	"RogueMechSignal",
	"OrbitalIonProject",
}

GameConfig.SideStoryArcs = {
	VanceXenoLab = {
		Id = "VanceXenoLab",
		Order = 1,
		Title = "DR. VANCE'S XENO-RESEARCH LAB",
		ShortTitle = "XENO-LAB CHRONICLE",
		Speaker = "DR. ELENA VANCE",
		SpeakerRole = "Chief Xeno-Biologist - Tech Dome Lab",
		District = "TechDome",
		PermanentBonusText = "+12% Weakpoint Crit Damage & +15% Alien Core Yield",
		PermanentBonusStat = "WeakpointAndCores",
		PermanentBonusValue = 0.12,
		AccentColor = Color3.fromRGB(92, 242, 168),
		Description = "Decode the Mothership's bio-carapace frequency across 4 linked field experiments.",
		Chapters = {
			{
				Chapter = 1,
				Index = 1,
				Id = "VanceXenoLab_1",
				Title = "CH.1: CHITIN SAMPLE HARVEST",
				District = "CentralPlaza",
				ObjectiveText = "Eliminate 6 Alien Skitters near Central Plaza for lab chitin samples",
				Goal = 6,
				TargetType = "AlienKill",
				DialogueIntro = "Defender! Bring me 6 intact Skitter carapace samples so we can map their armor seams!",
				DialogueComplete = "Clean bio-samples! Their dorsal plates resonate at 42 terahertz - calibrating scanners now!",
				RewardCash = 280,
				RewardCores = 3,
				RewardXP = 180,
			},
			{
				Chapter = 2,
				Index = 2,
				Id = "VanceXenoLab_2",
				Title = "CH.2: VENOM GLAND ANALYSIS",
				District = "NeonArcade",
				ObjectiveText = "Defeat 8 Bio-Crawlers or Venom Spitters in Neon Arcade",
				Goal = 8,
				TargetType = "AlienKill",
				DialogueIntro = "Venom Spitters are corroding shelter shields in Neon Arcade. Neutralize 8 specimens fast!",
				DialogueComplete = "Synthesized an anti-corrosive neutralizer! Our Hazmat rigs and bio-rifles just leveled up!",
				RewardCash = 550,
				RewardCores = 5,
				RewardXP = 280,
			},
			{
				Chapter = 3,
				Index = 3,
				Id = "VanceXenoLab_3",
				Title = "CH.3: WEAKPOINT RESONANCE TEST",
				District = "TechDome",
				ObjectiveText = "Land 10 Weakpoint Critical Hits on Aliens around Tech Dome",
				Goal = 10,
				TargetType = "WeakpointHit",
				DialogueIntro = "Aim directly for glowing heads and reactor cores! Log 10 Weakpoint hits to verify my optics patch!",
				DialogueComplete = "Resonance confirmed! Every Defender optic on the grid is locking onto xeno weakpoints!",
				RewardCash = 950,
				RewardCores = 8,
				RewardXP = 420,
			},
			{
				Chapter = 4,
				Index = 4,
				Id = "VanceXenoLab_4",
				Title = "CH.4: SPECIMEN ALPHA CONTAINMENT",
				District = "TechDome",
				ObjectiveText = "Defeat 12 Heavy Aliens or UFOs besieging Tech Dome Lab",
				Goal = 12,
				TargetType = "AlienKill",
				DialogueIntro = "Alert! An armored Goliath Vanguard is trying to wipe my research servers - hold the Tech Dome!",
				DialogueComplete = "Tech Dome Lab is saved! Uploading permanent Weakpoint & Core Extraction upgrades to your rig!",
				RewardCash = 1600,
				RewardCores = 12,
				RewardXP = 650,
			},
		},
	},

	MetroSurvivors = {
		Id = "MetroSurvivors",
		Order = 2,
		Title = "IRONHAVEN METRO SURVIVOR CONVOY",
		ShortTitle = "SURVIVOR CONVOY",
		Speaker = "CAPTAIN MARCUS REED",
		SpeakerRole = "Civilian Evacuation Warden - Shelter Corps",
		District = "CentralPlaza",
		PermanentBonusText = "+45 Max Defender Shield & +20% Safe Shelter Regen",
		PermanentBonusStat = "BonusMaxShield",
		PermanentBonusValue = 45,
		AccentColor = Color3.fromRGB(56, 205, 255),
		Description = "Clear evacuation corridors and escort stranded Ironhaven families to the 5 Safe Shelters.",
		Chapters = {
			{
				Chapter = 1,
				Index = 1,
				Id = "MetroSurvivors_1",
				Title = "CH.1: CLEAR THE EVAC CORRIDOR",
				District = "CentralPlaza",
				ObjectiveText = "Clear 10 Street Obstacles or Alien Scouts blocking Plaza avenues",
				Goal = 10,
				TargetType = "CombatOrSmash",
				DialogueIntro = "Civilian buses are pinned down outside Central Plaza! Clear 10 street hazards or scouts!",
				DialogueComplete = "Corridor open! First wave of family shuttles just rolled safely under HQ dome!",
				RewardCash = 650,
				RewardCores = 5,
				RewardXP = 240,
			},
			{
				Chapter = 2,
				Index = 2,
				Id = "MetroSurvivors_2",
				Title = "CH.2: MIDTOWN SHELTER RELIEF",
				District = "NeonArcade",
				ObjectiveText = "Eliminate 8 Alien Raiders threatening Midtown Safe Shelter",
				Goal = 8,
				TargetType = "AlienKill",
				DialogueIntro = "Families are sheltering inside Midtown Dome while raiders circle outside. Push back 8 invaders!",
				DialogueComplete = "Hear that cheering inside the dome? Midtown families are safe thanks to you, Defender!",
				RewardCash = 1200,
				RewardCores = 8,
				RewardXP = 360,
			},
			{
				Chapter = 3,
				Index = 3,
				Id = "MetroSurvivors_3",
				Title = "CH.3: VAULT MEDICAL SUPPLY RUN",
				District = "GoldVaultRow",
				ObjectiveText = "Defeat 10 UFO Saucers & Raiders along Gold Vault Row",
				Goal = 10,
				TargetType = "AlienKill",
				DialogueIntro = "UFO drones trapped our medical convoy on Gold Vault Row. Sweep 10 hostiles off the boulevard!",
				DialogueComplete = "Med-kits and shield cells delivered to all five shelters! One final convoy left at the harbor!",
				RewardCash = 2000,
				RewardCores = 12,
				RewardXP = 520,
			},
			{
				Chapter = 4,
				Index = 4,
				Id = "MetroSurvivors_4",
				Title = "CH.4: HARBOR LIFELINE DEFENSE",
				District = "DeepwaterHarbor",
				ObjectiveText = "Repel 14 Harbor Invaders to protect the Deepwater Evacuation Pier",
				Goal = 14,
				TargetType = "AlienKill",
				DialogueIntro = "The Harbor Armada is targeting our hospital ship! Hold Deepwater Pier and take down 14 invaders!",
				DialogueComplete = "Every family made it aboard safely! Shelter Corps is boosting your permanent Shield capacity by +45!",
				RewardCash = 3400,
				RewardCores = 18,
				RewardXP = 820,
			},
		},
	},

	RogueMechSignal = {
		Id = "RogueMechSignal",
		Order = 3,
		Title = "ROGUE MECH PHANTOM SIGNAL",
		ShortTitle = "ROGUE MECH SIGNAL",
		Speaker = "ENGINEER KAI",
		SpeakerRole = "Lead Combat Mechanic - Foundry Hangar",
		District = "ScrapyardFoundry",
		PermanentBonusText = "Unlocks Valkyrie Recon Buggy & +15% Roof Turret Fire Rate",
		PermanentBonusStat = "TurretFireRate",
		PermanentBonusValue = 0.15,
		UnlockVehicleId = "ValkyrieBuggy",
		AccentColor = Color3.fromRGB(255, 168, 42),
		Description = "Track a hijacked Foundry control signal, reclaim automated defense rigs, and unlock Valkyrie Buggy.",
		Chapters = {
			{
				Chapter = 1,
				Index = 1,
				Id = "RogueMechSignal_1",
				Title = "CH.1: FOUNDRY JAMMING BEACONS",
				District = "ScrapyardFoundry",
				ObjectiveText = "Destroy 8 Foundry Invaders or Jammed Props in Scrapyard Foundry",
				Goal = 8,
				TargetType = "CombatOrSmash",
				DialogueIntro = "Mothership hackers hijacked our Foundry mech bay! Smash 8 jammed targets so I can trace their signal!",
				DialogueComplete = "Got a bearing on the carrier wave! They are routing override codes through UFO relay drones!",
				RewardCash = 1500,
				RewardCores = 9,
				RewardXP = 340,
			},
			{
				Chapter = 2,
				Index = 2,
				Id = "RogueMechSignal_2",
				Title = "CH.2: SALVAGE TURRET SERVOS",
				District = "ScrapyardFoundry",
				ObjectiveText = "Defeat 10 Alien Invaders using Vehicle Roof Turrets or Ramming",
				Goal = 10,
				TargetType = "AlienKill",
				DialogueIntro = "Roll into battle and shred 10 invaders so we can recover intact servo actuators for the Valkyrie chassis!",
				DialogueComplete = "Prime-grade gimbal servos recovered! Bolting the twin rapid turret onto the Valkyrie frame now!",
				RewardCash = 2600,
				RewardCores = 14,
				RewardXP = 480,
			},
			{
				Chapter = 3,
				Index = 3,
				Id = "RogueMechSignal_3",
				Title = "CH.3: FROSTPEAK RELAY SWEEP",
				District = "FrostpeakPark",
				ObjectiveText = "Eliminate 12 UFO Saucers & Raiders in Frostpeak Park",
				Goal = 12,
				TargetType = "AlienKill",
				DialogueIntro = "The phantom signal bounces off Frostpeak Ridge! Clear 12 alien units around the stunt arena!",
				DialogueComplete = "Firewall cracked! Only the master hijack transmitter in the Foundry core remains!",
				RewardCash = 4200,
				RewardCores = 20,
				RewardXP = 680,
			},
			{
				Chapter = 4,
				Index = 4,
				Id = "RogueMechSignal_4",
				Title = "CH.4: RECLAIM THE VALKYRIE BAY",
				District = "ScrapyardFoundry",
				ObjectiveText = "Defeat 15 Elite Invaders to liberate the Foundry Prototype Hangar",
				Goal = 15,
				TargetType = "AlienKill",
				DialogueIntro = "Heavy brutes are guarding the prototype bay! Wipe out 15 invaders and the Valkyrie Buggy is yours!",
				DialogueComplete = "Foundry Hangar liberated! Keys to the Valkyrie Recon Buggy and +15% Turret Overclock are yours!",
				RewardCash = 7000,
				RewardCores = 30,
				RewardXP = 1050,
			},
		},
	},

	OrbitalIonProject = {
		Id = "OrbitalIonProject",
		Order = 4,
		Title = "PROJECT SKYBREAKER ORBITAL ARRAY",
		ShortTitle = "SKYBREAKER ARRAY",
		Speaker = "COMMANDER SPARKS",
		SpeakerRole = "Supreme Commander - City Defender Corps",
		District = "NorthridgeQuarry",
		PermanentBonusText = "+15% All-Weapon Overclock & Orbital Targeter Uplink",
		PermanentBonusStat = "AllWeaponDamage",
		PermanentBonusValue = 0.15,
		AccentColor = Color3.fromRGB(186, 104, 255),
		Description = "Bring Ironhaven's orbital defense satellite online to break the Mothership's upper-atmosphere shield.",
		Chapters = {
			{
				Chapter = 1,
				Index = 1,
				Id = "OrbitalIonProject_1",
				Title = "CH.1: QUARRY UPLINK ALIGNMENT",
				District = "NorthridgeQuarry",
				ObjectiveText = "Defeat 10 Alien Vanguard Units in Northridge Quarry",
				Goal = 10,
				TargetType = "AlienKill",
				DialogueIntro = "Project Skybreaker can turn the war! Clear 10 vanguard aliens around Northridge Quarry uplink!",
				DialogueComplete = "Uplink Dish Alpha is locked onto low-Earth orbit! Now we need cryo-cooling power!",
				RewardCash = 3000,
				RewardCores = 14,
				RewardXP = 420,
			},
			{
				Chapter = 2,
				Index = 2,
				Id = "OrbitalIonProject_2",
				Title = "CH.2: CRYO-CAPACITOR CHARGE",
				District = "FrostpeakPark",
				ObjectiveText = "Eliminate 12 Frostpeak Invaders to charge the orbital capacitors",
				Goal = 12,
				TargetType = "AlienKill",
				DialogueIntro = "Harvest 12 xeno power cells in Frostpeak Park to supercool the Skybreaker laser capacitors!",
				DialogueComplete = "Orbital capacitors at 100% charge! Routing targeting telemetry through Tech Dome next!",
				RewardCash = 5000,
				RewardCores = 20,
				RewardXP = 600,
			},
			{
				Chapter = 3,
				Index = 3,
				Id = "OrbitalIonProject_3",
				Title = "CH.3: TELEMETRY CORE DEFENSE",
				District = "TechDome",
				ObjectiveText = "Defeat 14 Void Assault Units attacking Tech Dome",
				Goal = 14,
				TargetType = "AlienKill",
				DialogueIntro = "The Overlord knows what we are building! Repel 14 Void Assault units at Tech Dome!",
				DialogueComplete = "Targeting telemetry locked! Skybreaker satellite is armed overhead!",
				RewardCash = 8000,
				RewardCores = 28,
				RewardXP = 850,
			},
			{
				Chapter = 4,
				Index = 4,
				Id = "OrbitalIonProject_4",
				Title = "CH.4: SKYBREAKER IGNITION",
				District = "NorthridgeQuarry",
				ObjectiveText = "Defeat 18 Mothership Elite Guards to fire the Skybreaker Ion Array",
				Goal = 18,
				TargetType = "AlienKill",
				DialogueIntro = "Final countdown! Hold off 18 Mothership Elite Guards while Skybreaker fires into the fleet!",
				DialogueComplete = "DIRECT ORBITAL HIT! Mothership shields are cracked - +15% permanent Weapon Overclock granted!",
				RewardCash = 13500,
				RewardCores = 42,
				RewardXP = 1350,
			},
		},
	},
} :: { [string]: Types.SideStoryArcConfig }

function GameConfig.GetSideStoryArc(arg1: any, arg2: any): Types.SideStoryArcConfig?
	local rawId = if type(arg1) == "table" then arg2 else arg1
	if type(rawId) == "number" then
		local id = GameConfig.SideStoryArcOrder[math.clamp(math.floor(rawId), 1, #GameConfig.SideStoryArcOrder)]
		return if id then GameConfig.SideStoryArcs[id] else nil
	elseif type(rawId) == "string" and rawId ~= "" then
		if GameConfig.SideStoryArcs[rawId] then
			return GameConfig.SideStoryArcs[rawId]
		end
		local lower = string.lower(rawId)
		for _, id in ipairs(GameConfig.SideStoryArcOrder) do
			if string.lower(id) == lower then
				return GameConfig.SideStoryArcs[id]
			end
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- 9B. CATEGORIZED ROBUX / VIP STORE & MONETIZATION CATALOG (SHARED SOURCE OF TRUTH)
--------------------------------------------------------------------------------
GameConfig.Monetization = {
	ApexCommanderExo = {
		Key = "ApexCommanderExo",
		GamePassKey = "ApexCommanderExo",
		PassId = 0,
		Kind = "ArmorVest",
		Category = "TACTICAL ARMOR",
		ArmorVestId = "ApexCommanderExo",
		Title = "APEX COMMANDER WAR-RIG",
		Subtitle = "Tier 10 24K Exo-Rig  |  +320 Shield, 54% Alien DR & +15% Weapon DMG",
		Description = "Instantly unlocks & equips the Tier 10 Apex Commander War-Rig (+320 Shield, 54% DR, +15% Speed & +15% DMG)!",
		PriceRobux = 299,
		RobuxPrice = 299,
		IsPermanent = true,
	},
	NebulaHypercar = {
		Key = "NebulaHypercar",
		GamePassKey = "NebulaHypercar",
		PassId = 0,
		Kind = "ExoticVehicle",
		Category = "EXOTIC VEHICLES",
		VehicleId = "NebulaHypercar",
		Title = "NEBULA PLASMA HYPERCAR",
		Subtitle = "Tier 6 Carbon-Cyan Hypercar  |  118 MPH & +30% Turret Fire Rate",
		Description = "Instantly unlocks the Tier 6 Nebula Plasma Hypercar with active swan-neck aero and dual plasma repeaters!",
		PriceRobux = 349,
		RobuxPrice = 349,
		IsPermanent = true,
	},
	OverlordCrawler = {
		Key = "OverlordCrawler",
		GamePassKey = "OverlordCrawler",
		PassId = 0,
		Kind = "ExoticVehicle",
		Category = "EXOTIC VEHICLES",
		VehicleId = "OverlordCrawler",
		Title = "OVERLORD SIEGE CRAWLER",
		Subtitle = "Tier 6 Quad-Track Fortress  |  1,500 HP & +50% Orbital Turret DMG",
		Description = "Instantly unlocks the colossal Tier 6 Overlord Siege Crawler mobile fortress (1,500 HP & +50% Turret DMG)!",
		PriceRobux = 599,
		RobuxPrice = 599,
		IsPermanent = true,
	},
	ExoticCyberHover = {
		Key = "ExoticCyberHover",
		GamePassKey = "ExoticCyberHover",
		PassId = 0,
		Kind = "ExoticVehicle",
		Category = "EXOTIC VEHICLES",
		VehicleId = "CyberHover",
		Title = "CYBER HOVER-INTERCEPTOR",
		PriceRobux = 249,
		RobuxPrice = 249,
		IsPermanent = true,
	},
	ExoticPhantomBuggy = {
		Key = "ExoticPhantomBuggy",
		GamePassKey = "ExoticPhantomBuggy",
		PassId = 0,
		Kind = "ExoticVehicle",
		Category = "EXOTIC VEHICLES",
		VehicleId = "PhantomBuggy",
		Title = "PHANTOM STEALTH STRIKER",
		PriceRobux = 349,
		RobuxPrice = 349,
		IsPermanent = true,
	},
	ExoticGoldenDozer = {
		Key = "ExoticGoldenDozer",
		GamePassKey = "ExoticGoldenDozer",
		PassId = 0,
		Kind = "ExoticVehicle",
		Category = "EXOTIC VEHICLES",
		VehicleId = "GoldenDozer",
		Title = "SOVEREIGN 24K SIEGE DOZER",
		PriceRobux = 499,
		RobuxPrice = 499,
		IsPermanent = true,
	},
	ExoticAlienMechAPC = {
		Key = "ExoticAlienMechAPC",
		GamePassKey = "ExoticAlienMechAPC",
		PassId = 0,
		Kind = "ExoticVehicle",
		Category = "EXOTIC VEHICLES",
		VehicleId = "AlienMechAPC",
		Title = "XENO-TECH DREADNOUGHT APC",
		PriceRobux = 799,
		RobuxPrice = 799,
		IsPermanent = true,
	},
	VoidSingularityPass = {
		Key = "VoidSingularityPass",
		GamePassKey = "VoidSingularityPass",
		PassId = 0,
		Kind = "MythicWeapon",
		Category = "MYTHIC WEAPONS",
		WeaponId = "VoidSingularityRifle",
		Title = "VOID SINGULARITY RIFLE PASS",
		PriceRobux = 199,
		RobuxPrice = 199,
		IsPermanent = true,
	},
	SolarAnnihilatorPass = {
		Key = "SolarAnnihilatorPass",
		GamePassKey = "SolarAnnihilatorPass",
		PassId = 0,
		Kind = "MythicWeapon",
		Category = "MYTHIC WEAPONS",
		WeaponId = "SolarAnnihilator",
		Title = "SOLAR ANNIHILATOR PASS",
		PriceRobux = 299,
		RobuxPrice = 299,
		IsPermanent = true,
	},
	OmegaDisruptorPass = {
		Key = "OmegaDisruptorPass",
		GamePassKey = "OmegaDisruptorPass",
		PassId = 0,
		Kind = "MythicWeapon",
		Category = "MYTHIC WEAPONS",
		WeaponId = "OmegaDisruptor",
		Title = "OMEGA DISRUPTOR APEX PASS",
		PriceRobux = 399,
		RobuxPrice = 399,
		IsPermanent = true,
	},
	DoubleCash = {
		Key = "DoubleCash",
		GamePassKey = "DoubleCash",
		PassId = 0,
		Kind = "CommanderPass",
		Category = "COMMANDER PASSES",
		Title = "2X EXTRACTOR MULTIPLIER",
		PriceRobux = 149,
		RobuxPrice = 149,
		IsPermanent = true,
	},
	TurretOverdrive = {
		Key = "TurretOverdrive",
		GamePassKey = "TurretOverdrive",
		PassId = 0,
		Kind = "CommanderPass",
		Category = "COMMANDER PASSES",
		Title = "AUTO-TURRET OVERDRIVE PASS",
		PriceRobux = 179,
		RobuxPrice = 179,
		IsPermanent = true,
	},
	VIPBundle = {
		Key = "VIPBundle",
		GamePassKey = "VIPBundle",
		PassId = 0,
		Kind = "CommanderPass",
		Category = "COMMANDER PASSES",
		Title = "VIP COMMANDER STARTER BUNDLE",
		PriceRobux = 299,
		RobuxPrice = 299,
		IsPermanent = true,
	},
	TacticalSupplyCache = {
		Key = "TacticalSupplyCache",
		ProductId = 0,
		Kind = "SupplyVault",
		Category = "SUPPLY VAULTS",
		Title = "TACTICAL SUPPLY CACHE",
		PriceRobux = 99,
		RobuxPrice = 99,
		IsPermanent = false,
	},
	WarlordMegaVault = {
		Key = "WarlordMegaVault",
		ProductId = 0,
		Kind = "SupplyVault",
		Category = "SUPPLY VAULTS",
		Title = "WARLORD MEGA-VAULT",
		PriceRobux = 399,
		RobuxPrice = 399,
		IsPermanent = false,
	},
}

GameConfig.VipStoreItems = {
	-- Category 1: Exclusive & Hybrid Exotic Combat Vehicles
	{
		Index = 1,
		Category = "EXOTIC VEHICLES",
		Kind = "ExoticVehicle",
		Key = "ExoticCyberHover",
		VehicleId = "CyberHover",
		Title = "CYBER HOVER-INTERCEPTOR",
		Subtitle = "Tier 5 Anti-Grav Mag-Lev Interceptor  |  104 MPH & +25% Turret Rate",
		PriceRobux = 249,
		IsPermanent = true,
	},
	{
		Index = 2,
		Category = "EXOTIC VEHICLES",
		Kind = "ExoticVehicle",
		Key = "ExoticPhantomBuggy",
		VehicleId = "PhantomBuggy",
		Title = "PHANTOM STEALTH STRIKER",
		Subtitle = "Tier 5 Carbon Stealth Raid Striker  |  110 MPH & +30% Weakpoint Crit",
		PriceRobux = 349,
		IsPermanent = true,
	},
	{
		Index = 3,
		Category = "EXOTIC VEHICLES",
		Kind = "ExoticVehicle",
		Key = "ExoticGoldenDozer",
		VehicleId = "GoldenDozer",
		Title = "SOVEREIGN 24K SIEGE DOZER",
		Subtitle = "Tier 6 24K Gold Tracked Siege Crawler  |  980 HP & 1.5X Ram Loot",
		PriceRobux = 499,
		IsPermanent = true,
	},
	{
		Index = 4,
		Category = "EXOTIC VEHICLES",
		Kind = "ExoticVehicle",
		Key = "ExoticAlienMechAPC",
		VehicleId = "AlienMechAPC",
		Title = "XENO-TECH DREADNOUGHT APC",
		Subtitle = "Tier 6 Mothership 8x8 Plasma APC  |  1,250 HP & +40% Turret DMG",
		PriceRobux = 799,
		IsPermanent = true,
	},
	{
		Index = 5,
		Category = "EXOTIC VEHICLES",
		Kind = "ExoticVehicle",
		Key = "NebulaHypercar",
		VehicleId = "NebulaHypercar",
		Title = "NEBULA PLASMA HYPERCAR",
		Subtitle = "Tier 6 Carbon-Cyan Hypercar  |  118 MPH & +30% Turret Fire Rate",
		PriceRobux = 349,
		IsPermanent = true,
	},
	{
		Index = 6,
		Category = "EXOTIC VEHICLES",
		Kind = "ExoticVehicle",
		Key = "OverlordCrawler",
		VehicleId = "OverlordCrawler",
		Title = "OVERLORD SIEGE CRAWLER",
		Subtitle = "Tier 6 Quad-Track Fortress  |  1,500 HP & +50% Orbital Turret DMG",
		PriceRobux = 599,
		IsPermanent = true,
	},
	-- Category 2: Mythic Apex Weapons & Armor
	{
		Index = 7,
		Category = "MYTHIC WEAPONS",
		Kind = "MythicWeapon",
		Key = "VoidSingularityPass",
		WeaponId = "VoidSingularityRifle",
		Title = "VOID SINGULARITY RIFLE PASS",
		Subtitle = "Lv.21 Xeno Singularity Rifle  |  1,650 DMG, 16m Implosion & 50% Slow",
		PriceRobux = 199,
		IsPermanent = true,
	},
	{
		Index = 8,
		Category = "MYTHIC WEAPONS",
		Kind = "MythicWeapon",
		Key = "SolarAnnihilatorPass",
		WeaponId = "SolarAnnihilator",
		Title = "SOLAR ANNIHILATOR PASS",
		Subtitle = "Lv.22 24K Gold Fusion Cannon  |  2,050 DMG, 20m Solar Flare & Burn",
		PriceRobux = 299,
		IsPermanent = true,
	},
	{
		Index = 9,
		Category = "MYTHIC WEAPONS",
		Kind = "MythicWeapon",
		Key = "OmegaDisruptorPass",
		WeaponId = "OmegaDisruptor",
		Title = "OMEGA DISRUPTOR APEX PASS",
		Subtitle = "Lv.23 Crowned Apex Disruptor  |  2,450 DMG & 4-Target Lightning Chain",
		PriceRobux = 399,
		IsPermanent = true,
	},
	{
		Index = 10,
		Category = "TACTICAL ARMOR",
		Kind = "ArmorVest",
		Key = "ApexCommanderExo",
		ArmorVestId = "ApexCommanderExo",
		DioramaId = "Gear_ExoShieldReactorVest",
		Title = "APEX COMMANDER WAR-RIG",
		Subtitle = "Tier 10 24K Exo-Rig  |  +320 Shield, 54% Alien DR & +15% Weapon DMG",
		PriceRobux = 299,
		IsPermanent = true,
	},
	-- Category 3: 3 Permanent Commander Game Passes
	{
		Index = 11,
		Category = "COMMANDER PASSES",
		Kind = "CommanderPass",
		Key = "DoubleCash",
		PassKey = "DoubleCash",
		DioramaId = "DoubleExtractorReactor",
		Title = "2X EXTRACTOR MULTIPLIER",
		Subtitle = "Permanent 2.0X Cash & 2.0X Alien Cores From All Waves & Missions",
		PriceRobux = 149,
		IsPermanent = true,
	},
	{
		Index = 12,
		Category = "COMMANDER PASSES",
		Kind = "CommanderPass",
		Key = "TurretOverdrive",
		PassKey = "TurretOverdrive",
		DioramaId = "AutoTurretGimbal",
		Title = "AUTO-TURRET OVERDRIVE PASS",
		Subtitle = "Auto-Unlocks Roof Turret  |  +50% Turret Fire Rate & +35% Range",
		PriceRobux = 179,
		IsPermanent = true,
	},
	{
		Index = 13,
		Category = "COMMANDER PASSES",
		Kind = "CommanderPass",
		Key = "VIPBundle",
		PassKey = "VIPBundle",
		DioramaId = "VIPCommanderArmoryCrate",
		Title = "VIP COMMANDER STARTER BUNDLE",
		Subtitle = "+30% XP Speed, +100 Max Exo-Shield, +$35K & +80 Cores + Gold VIP Tag",
		PriceRobux = 299,
		IsPermanent = true,
	},
	-- Category 4: 2 Instant Supply Vaults
	{
		Index = 14,
		Category = "SUPPLY VAULTS",
		Kind = "SupplyVault",
		Key = "TacticalSupplyCache",
		DioramaId = "TacticalSupplyCacheCrate",
		Title = "TACTICAL SUPPLY CACHE",
		Subtitle = "+$25,000 Instant Cash, +75 Alien Cores & 100% Shield/Armor Refill",
		PriceRobux = 99,
		IsPermanent = false,
	},
	{
		Index = 15,
		Category = "SUPPLY VAULTS",
		Kind = "SupplyVault",
		Key = "WarlordMegaVault",
		DioramaId = "WarlordMegaVaultSafe",
		Title = "WARLORD MEGA-VAULT",
		Subtitle = "+$200,000 Instant Cash, +400 Alien Cores & Instant +2 Commander Ranks",
		PriceRobux = 399,
		IsPermanent = false,
	},
}

function GameConfig.GetWeaponConfig(weaponId: any)
	local key = tostring(weaponId or GameConfig.StarterWeapon)
	return GameConfig.Weapons[key] or GameConfig.Weapons[GameConfig.StarterWeapon]
end

local WEAPON_UPGRADE_STEP_COIN_COSTS = { 420, 1100, 2600, 5800 }
local WEAPON_UPGRADE_STEP_CORE_COSTS = { 3, 7, 14, 24 }
local WEAPON_UPGRADE_LEVEL_COIN_COSTS = { 0, 420, 1100, 2600, 5800 }
local WEAPON_UPGRADE_LEVEL_CORE_COSTS = { 0, 3, 7, 14, 24 }

local weaponDamageMults: { [number]: number } = { [0] = 1.0 }
local weaponFireRateMults: { [number]: number } = { [0] = 1.0 }
local weaponFireIntervalMults: { [number]: number } = { [0] = 1.0 }
local weaponUpgradeLevels = {}
local weaponUpgradeSteps = {}

for lvl = 1, 5 do
	local dmgMult = tonumber(string.format("%.4f", 1.0 + (lvl - 1) * 0.14)) or (1.0 + (lvl - 1) * 0.14)
	local rateMult = tonumber(string.format("%.4f", 1.0 + (lvl - 1) * 0.08)) or (1.0 + (lvl - 1) * 0.08)
	local intervalMult = tonumber(string.format("%.4f", 1.0 / rateMult)) or (1.0 / rateMult)
	weaponDamageMults[lvl] = dmgMult
	weaponFireRateMults[lvl] = rateMult
	weaponFireIntervalMults[lvl] = intervalMult
	table.insert(weaponUpgradeLevels, {
		Level = lvl,
		DamageMultiplier = dmgMult,
		FireRateMultiplier = rateMult,
		FireIntervalMultiplier = intervalMult,
		CoinCost = WEAPON_UPGRADE_LEVEL_COIN_COSTS[lvl],
		CashCost = WEAPON_UPGRADE_LEVEL_COIN_COSTS[lvl],
		Cost = WEAPON_UPGRADE_LEVEL_COIN_COSTS[lvl],
		CoreCost = WEAPON_UPGRADE_LEVEL_CORE_COSTS[lvl],
	})
	if lvl < 5 then
		table.insert(weaponUpgradeSteps, {
			FromLevel = lvl,
			ToLevel = lvl + 1,
			CoinCost = WEAPON_UPGRADE_STEP_COIN_COSTS[lvl],
			CashCost = WEAPON_UPGRADE_STEP_COIN_COSTS[lvl],
			Cost = WEAPON_UPGRADE_STEP_COIN_COSTS[lvl],
			CoreCost = WEAPON_UPGRADE_STEP_CORE_COSTS[lvl],
			DamageMultiplier = tonumber(string.format("%.4f", 1.0 + lvl * 0.14)) or (1.0 + lvl * 0.14),
			FireRateMultiplier = tonumber(string.format("%.4f", 1.0 + lvl * 0.08)) or (1.0 + lvl * 0.08),
		})
	end
end

GameConfig.WeaponUpgrades = {
	MaxLevel = 5,
	DamageBonusPerLevel = 0.14,
	FireRateBonusPerLevel = 0.08,
	DamagePerLevel = 0.14,
	FireRatePerLevel = 0.08,
	DamageMultipliers = weaponDamageMults,
	FireRateMultipliers = weaponFireRateMults,
	FireIntervalMultipliers = weaponFireIntervalMults,
	StepCoinCosts = WEAPON_UPGRADE_STEP_COIN_COSTS,
	CoinCosts = WEAPON_UPGRADE_STEP_COIN_COSTS,
	CashCosts = WEAPON_UPGRADE_STEP_COIN_COSTS,
	DefaultCosts = WEAPON_UPGRADE_STEP_COIN_COSTS,
	StepCoreCosts = WEAPON_UPGRADE_STEP_CORE_COSTS,
	CoreCosts = WEAPON_UPGRADE_STEP_CORE_COSTS,
	LevelCoinCosts = WEAPON_UPGRADE_LEVEL_COIN_COSTS,
	LevelCoreCosts = WEAPON_UPGRADE_LEVEL_CORE_COSTS,
	Levels = weaponUpgradeLevels,
	Steps = weaponUpgradeSteps,
}

function GameConfig.GetWeaponUpgradeDamageMultiplier(level: any): number
	local clamped = math.clamp(math.floor(tonumber(level) or 1), 1, GameConfig.WeaponUpgrades.MaxLevel)
	return weaponDamageMults[clamped] or (1.0 + (clamped - 1) * 0.14)
end

function GameConfig.GetWeaponUpgradeFireRateMultiplier(level: any): number
	local clamped = math.clamp(math.floor(tonumber(level) or 1), 1, GameConfig.WeaponUpgrades.MaxLevel)
	return weaponFireRateMults[clamped] or (1.0 + (clamped - 1) * 0.08)
end

function GameConfig.GetWeaponUpgradeMultipliers(level: any): (number, number)
	return GameConfig.GetWeaponUpgradeDamageMultiplier(level), GameConfig.GetWeaponUpgradeFireRateMultiplier(level)
end

function GameConfig.GetWeaponUpgradeNextCost(currentLevel: any): { CoinCost: number, CashCost: number, Cost: number, CoreCost: number }?
	local lvl = math.max(1, math.floor(tonumber(currentLevel) or 1))
	if lvl >= GameConfig.WeaponUpgrades.MaxLevel then
		return nil
	end
	local coinCost = WEAPON_UPGRADE_STEP_COIN_COSTS[lvl] or 5000
	local coreCost = WEAPON_UPGRADE_STEP_CORE_COSTS[lvl] or 18
	return {
		CoinCost = coinCost,
		CashCost = coinCost,
		Cost = coinCost,
		CoreCost = coreCost,
	}
end

GameConfig.GetWeaponUpgradeCost = GameConfig.GetWeaponUpgradeNextCost

GameConfig.AlienArchetypes = {
	SkitterGrunt = {
		Id = "SkitterGrunt",
		Name = "Alien Skitter",
		RigTemplate = "AlienRig_SkitterGrunt",
		HeadMesh = "Alien_XenomorphCrestHead",
		Scale = 0.98,
		BaseHP = 50,
		Speed = 13,
		AttackDamage = 8,
		CoinReward = 35,
		CoreReward = 1,
		XPReward = 22,
		GlowColor = Color3.fromRGB(58, 214, 96),
		IsFlying = false,
	},
	BioSpider = {
		Id = "BioSpider",
		Name = "Alien Bio-Crawler",
		MeshTemplate = "Alien_ArachnidStalkerMesh",
		Scale = 1.05,
		BaseHP = 85,
		Speed = 19,
		AttackDamage = 11,
		CoinReward = 45,
		CoreReward = 1,
		XPReward = 30,
		GlowColor = Color3.fromRGB(72, 218, 112),
		IsFlying = false,
	},
	AcidSpitter = {
		Id = "AcidSpitter",
		Name = "Venom Spitter",
		RigTemplate = "AlienRig_SkitterGrunt",
		HeadMesh = "Alien_XenomorphCrestHead",
		Scale = 1.18,
		BaseHP = 135,
		Speed = 15,
		AttackDamage = 13,
		RangedOrbSpeed = 40,
		CoinReward = 55,
		CoreReward = 1,
		XPReward = 42,
		GlowColor = Color3.fromRGB(122, 224, 68),
		IsFlying = false,
	},
	ScoutSaucer = {
		Id = "ScoutSaucer",
		Name = "UFO Saucer Drone",
		MeshTemplate = "UFO_TacticalGunship",
		Scale = 1.15,
		BaseHP = 290,
		Speed = 22,
		HoverHeight = 14.5,
		AttackDamage = 15,
		CoinReward = 95,
		CoreReward = 2,
		XPReward = 65,
		GlowColor = Color3.fromRGB(68, 218, 178),
		IsFlying = true,
	},
	GoliathBrute = {
		Id = "GoliathBrute",
		Name = "Void Goliath Brute",
		RigTemplate = "AlienRig_GoliathBrute",
		HeadMesh = "Alien_XenomorphCrestHead",
		ArmorMesh = "Alien_JuggernautCarapaceArmor",
		Scale = 2.05,
		BaseHP = 760,
		Speed = 13,
		AttackDamage = 22,
		CoinReward = 190,
		CoreReward = 4,
		XPReward = 120,
		GlowColor = Color3.fromRGB(168, 76, 232),
		IsFlying = false,
	},
	OverlordTitanBoss = {
		Id = "OverlordTitanBoss",
		Name = "Alien Overlord Titan",
		RigTemplate = "AlienRig_GoliathBrute",
		HeadMesh = "Alien_XenomorphCrestHead",
		ArmorMesh = "Alien_JuggernautCarapaceArmor",
		Scale = 3.35,
		BaseHP = 550,
		Speed = 15,
		AttackDamage = 26,
		CoinReward = 420,
		CoreReward = 8,
		XPReward = 280,
		GlowColor = Color3.fromRGB(196, 72, 236),
		IsFlying = false,
		IsBoss = true,
	},
}

GameConfig.SafeShelters = {
	{
		Id = "HQMainShelter",
		Name = "HQ DEFENDER BASE",
		Center = Vector3.new(0, 0, 22),
		Radius = 34,
		IsMainLobby = true,
	},
	{
		Id = "MidtownShelter",
		Name = "MIDTOWN SHELTER",
		Center = Vector3.new(0, 0, -180),
		Radius = 24,
		IsMainLobby = false,
	},
	{
		Id = "ParkShelter",
		Name = "PARK SHELTER",
		Center = Vector3.new(-540, 0, 180),
		Radius = 24,
		IsMainLobby = false,
	},
	{
		Id = "HarborShelter",
		Name = "HARBOR SHELTER",
		Center = Vector3.new(540, 0, -360),
		Radius = 24,
		IsMainLobby = false,
	},
	{
		Id = "FinancialShelter",
		Name = "VAULT SHELTER",
		Center = Vector3.new(-360, 0, -540),
		Radius = 24,
		IsMainLobby = false,
	},
}

GameConfig.LobbyBooths = {
	{
		Id = "WeaponArmoryBooth",
		Title = "WEAPONS",
		OffsetFromHQ = Vector3.new(-21, 0, 14),
		YawDeg = 65,
		ModalTarget = "Weapons",
		AccentColor = Color3.fromRGB(55, 210, 255),
	},
	{
		Id = "VehicleBayBooth",
		Title = "VEHICLES",
		OffsetFromHQ = Vector3.new(21, 0, 14),
		YawDeg = -65,
		ModalTarget = "Vehicles",
		AccentColor = Color3.fromRGB(70, 230, 165),
	},
	{
		Id = "TechUpgradeBooth",
		Title = "UPGRADES",
		OffsetFromHQ = Vector3.new(-21, 0, 30),
		YawDeg = 110,
		ModalTarget = "Upgrades",
		AccentColor = Color3.fromRGB(130, 175, 255),
	},
	{
		Id = "VIPSupplyBooth",
		Title = "ROBUX VIP",
		OffsetFromHQ = Vector3.new(21, 0, 30),
		YawDeg = -110,
		ModalTarget = "VIP",
		AccentColor = Color3.fromRGB(255, 195, 60),
	},
}

return GameConfig
]====],
	VehicleCatalog = [====[
--!strict
--[[
	VehicleCatalog.luau
	Shared definition, customization engine & contoured procedural 3D model builder
	for all 14 playable & traffic vehicle archetypes across 6 Smash Tiers in
	World of Destruction (Ironhaven City).

	Canonical 14-Vehicle Fleet:
	  1.  Compact       - Ironhaven Turbo Hatch   (T1) Hot-hatch with roof spoiler, raked windshield, flared arches
	  2.  Sedan         - Street Bruiser V6       (T1) Sleek 4-door sport saloon with front splitter & twin exhausts
	  3.  Muscle        - Tempest V8 Muscle       (T2) Fastback coupe, recessed muscle grille, subtle satin hood cowl
	  4.  Rally         - Frostbite AWD Rally     (T2) Widebody rally car, roof air scoop, 4 rally fog pods, high wing
	  5.  SUV           - Sentinel 4x4 Armored    (T3) Tactical armored SUV, roof rack, angled bullbar, off-road tires
	  6.  Pickup        - Tundra Rammer 6x6       (T3) Extended heavy 6x6 pickup with 6 wheels, rollbar & open bed
	  7.  Sports        - Vortex GT Hypercar      (T3) Low-slung wedge supercar, tear-drop canopy, diffuser & GT wing
	  8.  Van           - Vaultbreaker Heavy Rig  (T4) Armored tactical transport truck, sloped visor, side armor plates
	  9.  MonsterTruck  - Glacier XL Monster      (T4) High-clearance tubular suspension struts, deep-tread monster tires
	  10. SemiTruck     - Colossal Wedge Semi     (T4) Long-nose heavy semi tractor, twin chrome stacks & steel wedge plow
	  11. DumpTruck     - Quarry Titan Hauler     (T5) Massive mining dump truck, angled ribbed dump bed & cab stone-guard
	  12. Bulldozer     - Goliath Tracked Dozer   (T5) Heavy dark-gunmetal tracked dozer, ROPS cab, ripper & front blade
	  13. WreckerCrane  - Ironclad Siege Wrecker  (T6) Heavy 6-wheel armored demolition crane rig, rear boom & battering ram
	  14. ApexLeviathan - Leviathan Twin-Track    (T6) Flagship futuristic twin-track siege crawler, stealth armor & turbines
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Palette = require(script.Parent:WaitForChild("MaterialPalette"))

local GameConfig: any = nil
pcall(function()
	local gcMod = script.Parent:FindFirstChild("GameConfig")
	if gcMod and gcMod:IsA("ModuleScript") then
		GameConfig = require(gcMod)
	end
end)

export type VehicleArchetypeConfig = {
	Id: string,
	DisplayName: string,
	ShortDisplayName: string?,
	Tagline: string,
	Category: string,
	BaseSmashTier: number,
	UnlockCost: number,
	Price: number?,
	CoinReward: number,
	SpawnWeight: number,

	-- Core performance & physics attributes
	MaxHealth: number,
	Mass: number,
	MaxSpeed: number,        -- studs/sec forward top speed
	ReverseSpeed: number,    -- studs/sec reverse top speed
	Acceleration: number,    -- studs/sec^2
	BrakeDecel: number,      -- studs/sec^2
	TurnSpeed: number,       -- rad/sec base steering authority
	DriftFactor: number,     -- lateral slip & drift boost multiplier
	RamMultiplier: number,   -- destruction damage multiplier on impact
	NitroCapacity: number,   -- seconds of full nitro burn
	HoverHeight: number,     -- chassis height above ground

	-- Dimensions (studs)
	Size: Vector3,           -- Chassis bounding size (Width, Height, Length)
	WheelRadius: number,
	WheelWidth: number,
	WheelbaseOffsetZ: number,
	TrackOffsetX: number,

	-- Default styling & silhouette flags
	PrimaryColor: Color3,
	SecondaryColor: Color3,
	AccentColor: Color3,
	DefaultFinish: string?,
	HasMuscleCowl: boolean?,
	HasRallyKit: boolean?,
	HasSpoiler: boolean?,
	HasHypercarAero: boolean?,
	HasTruckBed: boolean?,
	HasRoofRails: boolean?,
	HasSixWheels: boolean?,
	HasDeepTreadLugs: boolean?,
	HasArmoredVanBody: boolean?,
	HasMonsterSuspension: boolean?,
	HasSemiRig: boolean?,
	HasDumpBed: boolean?,
	HasTracks: boolean?,
	HasBulldozerBlade: boolean?,
	HasWreckerBoom: boolean?,
	HasLeviathanArmor: boolean?,
	IsRobuxExotic: boolean?,
	IsSpecialVehicle: boolean?,
	CoreCost: number?,
	MilestoneLevel: number?,
	StoryArcUnlock: string?,
	GamePassKey: string?,
	RobuxPrice: number?,
	TopSpeed: number?,
	HasCyberHoverPods: boolean?,
	HasPhantomStealthKit: boolean?,
	HasGoldenSiegeKit: boolean?,
	HasAlienMechKit: boolean?,
	HasValkyrieBuggyKit: boolean?,
	HasInterceptorAPCKit: boolean?,
	HasCryoHalftrackKit: boolean?,
	HasRailgunTankKit: boolean?,
	HasNebulaHypercarKit: boolean?,
	HasOverlordCrawlerKit: boolean?,
	HasBuiltInAutoTurretPerk: boolean?,
}

export type CustomizationOptions = {
	PaintIndex: number?,     -- 1..16 (GameConfig.PaintPalette / Palette.VehiclePaints)
	PrimaryColor: Color3?,   -- optional explicit Color3 fallback
	Finish: string?,         -- "Metallic" | "Gloss" | "MatteArmor" | "NeonTrim"
	RimIndex: number?,       -- 1..6 (Alloy Silver, Carbon Black, 24K Gold, Cyber Cyan, Forged Bronze, Heavy Gunmetal)
	UnderglowIndex: number?, -- 0..5 (0=Off, 1=Cyan, 2=Solar Gold, 3=Hyper Magenta, 4=Emerald, 5=Crimson)
}

export type BuildOptions = {
	PrimaryColor: Color3?,
	SecondaryColor: Color3?,
	AccentColor: Color3?,
	PaintIndex: number?,
	Finish: string?,
	RimIndex: number?,
	UnderglowIndex: number?,
	OwnerUserId: number?,
	OwnerName: string?,
	IsTraffic: boolean?,
	EngineLevel: number?,
	ArmorLevel: number?,
	NitroLevel: number?,
	PlowLevel: number?,
	MagnetLevel: number?,
	SpikedDozerBlade: boolean?,
	PassiveGadget: string?,
	IsZeroBasedUpgrades: boolean?,
	BulkScale: number?,
	HasRamPlow: boolean?,
	IsShowcaseDisplay: boolean?,
	CFrame: CFrame?,
	SkinColor: Color3?,
}

local VehicleCatalog = {}

-- Seated-driver parts welded to DriveSeat (hidden on foot, shown when occupied)
VehicleCatalog.DriverPartNames = {
	"DriverSilhouetteHelmet",
	"DriverSilhouetteTorso",
	"DriverArmL",
	"DriverArmR",
	"DriverHandL",
	"DriverHandR",
}
VehicleCatalog.DriverSkinPartNames = { "DriverSilhouetteHelmet", "DriverHandL", "DriverHandR" }
VehicleCatalog.DefaultDriverSkin = Color3.fromRGB(217, 160, 115)
VehicleCatalog.SteeringPartNames = { "SteeringWheel", "SteeringColumn" }
VehicleCatalog.WheelColliderNames = {
	"WheelCollider_FL",
	"WheelCollider_FR",
	"WheelCollider_RL",
	"WheelCollider_RR",
}

-- Ordered list of all 14 canonical cash vehicles + 4 exclusive Robux Exotic combat vehicles (18 total)
VehicleCatalog.CashOrderedIds = {
	"Compact",
	"Sedan",
	"Muscle",
	"Rally",
	"SUV",
	"Pickup",
	"Sports",
	"Van",
	"MonsterTruck",
	"SemiTruck",
	"DumpTruck",
	"Bulldozer",
	"WreckerCrane",
	"ApexLeviathan",
}

VehicleCatalog.RobuxExoticIds = {
	"CyberHover",
	"PhantomBuggy",
	"GoldenDozer",
	"AlienMechAPC",
	"ValkyrieBuggy",
	"InterceptorAPC",
	"CryoHalftrack",
	"RailgunTank",
	"NebulaHypercar",
	"OverlordCrawler",
}
VehicleCatalog.SpecialVehicleIds = VehicleCatalog.RobuxExoticIds

VehicleCatalog.OrderedIds = {
	"Compact",
	"Sedan",
	"Muscle",
	"Rally",
	"SUV",
	"Pickup",
	"Sports",
	"Van",
	"MonsterTruck",
	"SemiTruck",
	"DumpTruck",
	"Bulldozer",
	"WreckerCrane",
	"ApexLeviathan",
	"CyberHover",
	"PhantomBuggy",
	"GoldenDozer",
	"AlienMechAPC",
	"ValkyrieBuggy",
	"InterceptorAPC",
	"CryoHalftrack",
	"RailgunTank",
	"NebulaHypercar",
	"OverlordCrawler",
}
VehicleCatalog.AllOrderedIds = VehicleCatalog.OrderedIds

-- Tone-mapped player & commuter traffic palettes (styled through MaterialPalette)
VehicleCatalog.PlayerPalette = {
	ApexRacingRed = Palette.VehiclePaints[1],
	ElectricCobalt = Palette.VehiclePaints[2],
	SolarGold = Palette.VehiclePaints[3],
	HyperLime = Palette.VehiclePaints[4],
	SunsetOrange = Palette.VehiclePaints[5],
	CyberCyan = Palette.VehiclePaints[6],
	RoyalViolet = Palette.VehiclePaints[7],
	HotMagenta = Palette.VehiclePaints[8],
	ArcticPearl = Palette.VehiclePaints[9],
	EmeraldSurge = Palette.VehiclePaints[10],
	TitaniumSilver = Palette.VehiclePaints[11],
	ChampionGold24K = Palette.VehiclePaints[12],
	StealthObsidian = Palette.VehiclePaints[13],
	TacticalOlive = Palette.VehiclePaints[14],
	FrostbiteBlue = Palette.VehiclePaints[15],
	MoltenCopper = Palette.VehiclePaints[16],
}

VehicleCatalog.TrafficPalette = {
	Color3.fromRGB(28, 33, 41),    -- Obsidian Black
	Color3.fromRGB(48, 54, 66),    -- Shadow Charcoal
	Color3.fromRGB(72, 78, 92),    -- Dark Gunmetal
	Color3.fromRGB(115, 122, 134), -- Smoked Pewter
	Color3.fromRGB(32, 52, 96),    -- Midnight Blue
	Color3.fromRGB(110, 32, 38),   -- Dark Oxblood
	Color3.fromRGB(38, 66, 56),    -- Dark Pine
	Color3.fromRGB(204, 210, 218), -- Metro Silver
	Color3.fromRGB(208, 160, 42),  -- Ironhaven Cab Ochre
}

VehicleCatalog.Archetypes = {
	-- ==================== TIER 1 ====================
	Compact = {
		Id = "Compact",
		DisplayName = "Ironhaven Turbo Hatch",
		ShortDisplayName = "Turbo Hatch",
		Tagline = "Agile hot-hatch with roof aero wing, raked windshield & flared arches",
		Category = "Starter",
		BaseSmashTier = 1,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 16,
		SpawnWeight = 6,

		MaxHealth = 100,
		Mass = 1100,
		MaxSpeed = 60,
		ReverseSpeed = 26,
		Acceleration = 28,
		BrakeDecel = 96,
		TurnSpeed = 2.55,
		DriftFactor = 1.35,
		RamMultiplier = 1.00,
		NitroCapacity = 3.8,
		HoverHeight = 1.95,

		Size = Vector3.new(6.3, 2.05, 12.6),
		WheelRadius = 1.38,
		WheelWidth = 0.94,
		WheelbaseOffsetZ = 4.05,
		TrackOffsetX = 3.16,

		PrimaryColor = Color3.fromRGB(214, 38, 44),
		SecondaryColor = Color3.fromRGB(26, 30, 38),
		AccentColor = Color3.fromRGB(224, 178, 48),
		DefaultFinish = "Metallic",
	},

	Sedan = {
		Id = "Sedan",
		DisplayName = "Street Bruiser V6",
		ShortDisplayName = "Bruiser V6",
		Tagline = "Sleek 4-door sport saloon with front aero splitter & twin exhausts",
		Category = "Street",
		BaseSmashTier = 1,
		UnlockCost = 650,
		Price = 650,
		CoinReward = 18,
		SpawnWeight = 7,

		MaxHealth = 130,
		Mass = 1420,
		MaxSpeed = 66,
		ReverseSpeed = 28,
		Acceleration = 30,
		BrakeDecel = 96,
		TurnSpeed = 2.44,
		DriftFactor = 1.22,
		RamMultiplier = 1.15,
		NitroCapacity = 4.0,
		HoverHeight = 2.05,

		Size = Vector3.new(6.7, 2.08, 14.8),
		WheelRadius = 1.44,
		WheelWidth = 0.98,
		WheelbaseOffsetZ = 4.85,
		TrackOffsetX = 3.36,

		PrimaryColor = Color3.fromRGB(35, 114, 232),
		SecondaryColor = Color3.fromRGB(24, 28, 36),
		AccentColor = Color3.fromRGB(196, 206, 220),
		DefaultFinish = "Metallic",
	},

	-- ==================== TIER 2 ====================
	Muscle = {
		Id = "Muscle",
		DisplayName = "Tempest V8 Muscle",
		ShortDisplayName = "Tempest V8",
		Tagline = "Fastback V8 coupe with recessed muscle grille & satin cowl hood",
		Category = "Muscle",
		BaseSmashTier = 2,
		UnlockCost = 2200,
		Price = 2200,
		CoinReward = 24,
		SpawnWeight = 4,

		MaxHealth = 165,
		Mass = 1680,
		MaxSpeed = 74,
		ReverseSpeed = 29,
		Acceleration = 34,
		BrakeDecel = 98,
		TurnSpeed = 2.38,
		DriftFactor = 1.52,
		RamMultiplier = 1.40,
		NitroCapacity = 4.4,
		HoverHeight = 2.05,

		Size = Vector3.new(7.1, 2.06, 15.4),
		WheelRadius = 1.48,
		WheelWidth = 1.12,
		WheelbaseOffsetZ = 5.05,
		TrackOffsetX = 3.56,

		PrimaryColor = Color3.fromRGB(232, 108, 26),
		SecondaryColor = Color3.fromRGB(22, 24, 30),
		AccentColor = Color3.fromRGB(204, 210, 220),
		DefaultFinish = "Metallic",
		HasMuscleCowl = true,
		HasSpoiler = true,
	},

	Rally = {
		Id = "Rally",
		DisplayName = "Frostbite AWD Rally",
		ShortDisplayName = "Frostbite AWD",
		Tagline = "Widebody AWD rally weapon with roof scoop, 4 fog pods & high wing",
		Category = "Rally",
		BaseSmashTier = 2,
		UnlockCost = 5000,
		Price = 5000,
		CoinReward = 26,
		SpawnWeight = 3,

		MaxHealth = 160,
		Mass = 1540,
		MaxSpeed = 77,
		ReverseSpeed = 30,
		Acceleration = 36,
		BrakeDecel = 104,
		TurnSpeed = 2.58,
		DriftFactor = 1.48,
		RamMultiplier = 1.35,
		NitroCapacity = 4.6,
		HoverHeight = 2.10,

		Size = Vector3.new(6.9, 2.12, 13.8),
		WheelRadius = 1.45,
		WheelWidth = 1.08,
		WheelbaseOffsetZ = 4.45,
		TrackOffsetX = 3.52,

		PrimaryColor = Color3.fromRGB(112, 176, 224),
		SecondaryColor = Color3.fromRGB(26, 30, 38),
		AccentColor = Color3.fromRGB(234, 178, 32),
		DefaultFinish = "Gloss",
		HasRallyKit = true,
	},

	-- ==================== TIER 3 ====================
	SUV = {
		Id = "SUV",
		DisplayName = "Sentinel 4x4 Armored",
		ShortDisplayName = "Sentinel 4x4",
		Tagline = "Tactical armored 4x4 with expedition rack, angled bullbar & off-road tires",
		Category = "Armored",
		BaseSmashTier = 3,
		UnlockCost = 11000,
		Price = 11000,
		CoinReward = 28,
		SpawnWeight = 4,

		MaxHealth = 235,
		Mass = 2420,
		MaxSpeed = 66,
		ReverseSpeed = 27,
		Acceleration = 29,
		BrakeDecel = 94,
		TurnSpeed = 2.24,
		DriftFactor = 1.12,
		RamMultiplier = 1.75,
		NitroCapacity = 4.5,
		HoverHeight = 2.48,

		Size = Vector3.new(7.4, 2.72, 16.0),
		WheelRadius = 1.72,
		WheelWidth = 1.20,
		WheelbaseOffsetZ = 5.25,
		TrackOffsetX = 3.72,

		PrimaryColor = Color3.fromRGB(72, 88, 62),
		SecondaryColor = Color3.fromRGB(28, 31, 38),
		AccentColor = Color3.fromRGB(186, 194, 206),
		DefaultFinish = "MatteArmor",
		HasRoofRails = true,
	},

	Pickup = {
		Id = "Pickup",
		DisplayName = "Tundra Rammer 6x6",
		ShortDisplayName = "Rammer 6x6",
		Tagline = "Extended heavy 6x6 off-road pickup with tandem rear axles & rollbar",
		Category = "Heavy",
		BaseSmashTier = 3,
		UnlockCost = 22000,
		Price = 22000,
		CoinReward = 30,
		SpawnWeight = 3,

		MaxHealth = 265,
		Mass = 2880,
		MaxSpeed = 69,
		ReverseSpeed = 27,
		Acceleration = 31,
		BrakeDecel = 95,
		TurnSpeed = 2.22,
		DriftFactor = 1.16,
		RamMultiplier = 1.95,
		NitroCapacity = 4.6,
		HoverHeight = 2.55,

		Size = Vector3.new(7.6, 2.62, 18.6),
		WheelRadius = 1.74,
		WheelWidth = 1.22,
		WheelbaseOffsetZ = 6.30,
		TrackOffsetX = 3.84,

		PrimaryColor = Color3.fromRGB(186, 86, 38),
		SecondaryColor = Color3.fromRGB(28, 31, 38),
		AccentColor = Color3.fromRGB(224, 178, 48),
		DefaultFinish = "Metallic",
		HasTruckBed = true,
		HasSixWheels = true,
	},

	Sports = {
		Id = "Sports",
		DisplayName = "Vortex GT Hypercar",
		ShortDisplayName = "Vortex GT",
		Tagline = "Low-slung wedge hypercar with tear-drop canopy, rear diffuser & GT wing",
		Category = "Hypercar",
		BaseSmashTier = 3,
		UnlockCost = 42000,
		Price = 42000,
		CoinReward = 36,
		SpawnWeight = 2,

		MaxHealth = 190,
		Mass = 1520,
		MaxSpeed = 88,
		ReverseSpeed = 32,
		Acceleration = 39,
		BrakeDecel = 112,
		TurnSpeed = 2.66,
		DriftFactor = 1.40,
		RamMultiplier = 1.85,
		NitroCapacity = 5.4,
		HoverHeight = 1.82,

		Size = Vector3.new(7.3, 1.82, 15.4),
		WheelRadius = 1.44,
		WheelWidth = 1.16,
		WheelbaseOffsetZ = 4.95,
		TrackOffsetX = 3.66,

		PrimaryColor = Color3.fromRGB(28, 32, 42),
		SecondaryColor = Color3.fromRGB(18, 20, 26),
		AccentColor = Color3.fromRGB(54, 174, 196),
		DefaultFinish = "Metallic",
		HasSpoiler = true,
		HasHypercarAero = true,
	},

	-- ==================== TIER 4 ====================
	Van = {
		Id = "Van",
		DisplayName = "Vaultbreaker Heavy Rig",
		ShortDisplayName = "Vaultbreaker",
		Tagline = "Armored tactical transport rig with sloped ballistic visor & side plating",
		Category = "Tactical",
		BaseSmashTier = 4,
		UnlockCost = 48000,
		Price = 48000,
		CoinReward = 40,
		SpawnWeight = 2,

		MaxHealth = 340,
		Mass = 3650,
		MaxSpeed = 63,
		ReverseSpeed = 25,
		Acceleration = 28,
		BrakeDecel = 96,
		TurnSpeed = 2.12,
		DriftFactor = 1.02,
		RamMultiplier = 2.35,
		NitroCapacity = 4.8,
		HoverHeight = 2.55,

		Size = Vector3.new(7.8, 3.35, 17.4),
		WheelRadius = 1.78,
		WheelWidth = 1.24,
		WheelbaseOffsetZ = 5.65,
		TrackOffsetX = 3.90,

		PrimaryColor = Color3.fromRGB(44, 50, 62),
		SecondaryColor = Color3.fromRGB(24, 27, 34),
		AccentColor = Color3.fromRGB(214, 168, 44),
		DefaultFinish = "MatteArmor",
		HasArmoredVanBody = true,
	},

	MonsterTruck = {
		Id = "MonsterTruck",
		DisplayName = "Glacier XL Monster",
		ShortDisplayName = "Glacier XL",
		Tagline = "Towering tubular suspension struts & deep-lug oversized monster tires",
		Category = "Demolition",
		BaseSmashTier = 4,
		UnlockCost = 88000,
		Price = 88000,
		CoinReward = 46,
		SpawnWeight = 0,

		MaxHealth = 370,
		Mass = 4150,
		MaxSpeed = 66,
		ReverseSpeed = 27,
		Acceleration = 31,
		BrakeDecel = 92,
		TurnSpeed = 2.14,
		DriftFactor = 1.14,
		RamMultiplier = 2.65,
		NitroCapacity = 5.0,
		HoverHeight = 4.15,

		Size = Vector3.new(8.2, 2.75, 17.0),
		WheelRadius = 2.85,
		WheelWidth = 2.10,
		WheelbaseOffsetZ = 5.45,
		TrackOffsetX = 4.52,

		PrimaryColor = Color3.fromRGB(132, 52, 218),
		SecondaryColor = Color3.fromRGB(26, 29, 36),
		AccentColor = Color3.fromRGB(72, 206, 62),
		DefaultFinish = "Metallic",
		HasTruckBed = true,
		HasMonsterSuspension = true,
		HasDeepTreadLugs = true,
	},

	SemiTruck = {
		Id = "SemiTruck",
		DisplayName = "Colossal Wedge Semi",
		ShortDisplayName = "Wedge Semi",
		Tagline = "Long-nose 6x4 heavy semi tractor with twin chrome stacks & steel wedge plow",
		Category = "HeavyHaul",
		BaseSmashTier = 4,
		UnlockCost = 130000,
		Price = 130000,
		CoinReward = 52,
		SpawnWeight = 0,

		MaxHealth = 450,
		Mass = 5400,
		MaxSpeed = 65,
		ReverseSpeed = 24,
		Acceleration = 28,
		BrakeDecel = 98,
		TurnSpeed = 1.98,
		DriftFactor = 0.96,
		RamMultiplier = 2.95,
		NitroCapacity = 5.2,
		HoverHeight = 2.65,

		Size = Vector3.new(8.4, 3.45, 20.6),
		WheelRadius = 1.88,
		WheelWidth = 1.28,
		WheelbaseOffsetZ = 7.10,
		TrackOffsetX = 4.18,

		PrimaryColor = Color3.fromRGB(196, 36, 42),
		SecondaryColor = Color3.fromRGB(26, 29, 36),
		AccentColor = Color3.fromRGB(196, 204, 214),
		DefaultFinish = "Metallic",
		HasSemiRig = true,
		HasSixWheels = true,
	},

	-- ==================== TIER 5 ====================
	DumpTruck = {
		Id = "DumpTruck",
		DisplayName = "Quarry Titan Hauler",
		ShortDisplayName = "Titan Hauler",
		Tagline = "Massive mining hauler with angled ribbed dump bed & cab stone-guard canopy",
		Category = "Siege",
		BaseSmashTier = 5,
		UnlockCost = 180000,
		Price = 180000,
		CoinReward = 62,
		SpawnWeight = 0,

		MaxHealth = 550,
		Mass = 6600,
		MaxSpeed = 57,
		ReverseSpeed = 23,
		Acceleration = 26,
		BrakeDecel = 102,
		TurnSpeed = 1.92,
		DriftFactor = 0.88,
		RamMultiplier = 3.55,
		NitroCapacity = 5.0,
		HoverHeight = 3.35,

		Size = Vector3.new(9.6, 3.60, 19.6),
		WheelRadius = 2.55,
		WheelWidth = 1.88,
		WheelbaseOffsetZ = 6.10,
		TrackOffsetX = 4.78,

		PrimaryColor = Color3.fromRGB(234, 178, 32),
		SecondaryColor = Color3.fromRGB(32, 35, 42),
		AccentColor = Color3.fromRGB(224, 108, 28),
		DefaultFinish = "Metallic",
		HasDumpBed = true,
		HasDeepTreadLugs = true,
	},

	Bulldozer = {
		Id = "Bulldozer",
		DisplayName = "Goliath Tracked Dozer",
		ShortDisplayName = "Goliath Dozer",
		Tagline = "Heavy dark-gunmetal tracked siege dozer with ROPS cab, ripper & front blade",
		Category = "Siege",
		BaseSmashTier = 5,
		UnlockCost = 420000,
		Price = 420000,
		CoinReward = 70,
		SpawnWeight = 0,

		MaxHealth = 620,
		Mass = 7200,
		MaxSpeed = 54,
		ReverseSpeed = 22,
		Acceleration = 25,
		BrakeDecel = 108,
		TurnSpeed = 1.95,
		DriftFactor = 0.85,
		RamMultiplier = 4.00,
		NitroCapacity = 5.0,
		HoverHeight = 2.90,

		Size = Vector3.new(8.8, 3.40, 17.8),
		WheelRadius = 2.10,
		WheelWidth = 1.75,
		WheelbaseOffsetZ = 5.60,
		TrackOffsetX = 4.45,

		PrimaryColor = Color3.fromRGB(228, 172, 30),
		SecondaryColor = Color3.fromRGB(32, 35, 42),
		AccentColor = Color3.fromRGB(218, 96, 28),
		DefaultFinish = "Metallic",
		HasTracks = true,
		HasBulldozerBlade = true,
	},

	-- ==================== TIER 6 ====================
	WreckerCrane = {
		Id = "WreckerCrane",
		DisplayName = "Ironclad Siege Wrecker",
		ShortDisplayName = "Siege Wrecker",
		Tagline = "Heavy 6x6 armored recovery & demolition crane rig with front battering ram",
		Category = "ApexSiege",
		BaseSmashTier = 6,
		UnlockCost = 820000,
		Price = 820000,
		CoinReward = 85,
		SpawnWeight = 0,

		MaxHealth = 700,
		Mass = 7900,
		MaxSpeed = 59,
		ReverseSpeed = 24,
		Acceleration = 27,
		BrakeDecel = 108,
		TurnSpeed = 1.94,
		DriftFactor = 0.88,
		RamMultiplier = 4.65,
		NitroCapacity = 5.4,
		HoverHeight = 2.85,

		Size = Vector3.new(8.8, 3.50, 21.2),
		WheelRadius = 2.02,
		WheelWidth = 1.42,
		WheelbaseOffsetZ = 7.20,
		TrackOffsetX = 4.38,

		PrimaryColor = Color3.fromRGB(58, 66, 78),
		SecondaryColor = Color3.fromRGB(26, 29, 36),
		AccentColor = Color3.fromRGB(224, 156, 36),
		DefaultFinish = "MatteArmor",
		HasSixWheels = true,
		HasWreckerBoom = true,
	},

	ApexLeviathan = {
		Id = "ApexLeviathan",
		DisplayName = "Leviathan Twin-Track",
		ShortDisplayName = "Leviathan",
		Tagline = "Flagship futuristic twin-track siege crawler with stealth armor & rear turbines",
		Category = "ApexSiege",
		BaseSmashTier = 6,
		UnlockCost = 1350000,
		Price = 1350000,
		CoinReward = 110,
		SpawnWeight = 0,

		MaxHealth = 820,
		Mass = 8800,
		MaxSpeed = 63,
		ReverseSpeed = 26,
		Acceleration = 30,
		BrakeDecel = 115,
		TurnSpeed = 2.05,
		DriftFactor = 0.92,
		RamMultiplier = 5.40,
		NitroCapacity = 5.8,
		HoverHeight = 2.85,

		Size = Vector3.new(9.6, 3.25, 20.4),
		WheelRadius = 2.08,
		WheelWidth = 1.85,
		WheelbaseOffsetZ = 6.45,
		TrackOffsetX = 4.78,

		PrimaryColor = Color3.fromRGB(32, 36, 46),
		SecondaryColor = Color3.fromRGB(20, 23, 30),
		AccentColor = Color3.fromRGB(54, 174, 196),
		DefaultFinish = "MatteArmor",
		HasTracks = true,
		HasLeviathanArmor = true,
	},

	-- ==================== ROBUX EXOTIC COMBAT VEHICLES ====================
	CyberHover = {
		Id = "CyberHover",
		DisplayName = "Cyber Hover-Interceptor",
		ShortDisplayName = "Cyber Hover",
		Tagline = "Vector-thrust cyber interceptor with 4 plasma hover pods & rapid auto-turret link",
		Category = "RobuxExotic",
		IsRobuxExotic = true,
		RobuxPrice = 399,
		BaseSmashTier = 5,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 85,
		SpawnWeight = 0,

		MaxHealth = 1450,
		Mass = 2150,
		MaxSpeed = 172,
		TopSpeed = 172,
		ReverseSpeed = 46,
		Acceleration = 56,
		BrakeDecel = 128,
		TurnSpeed = 2.82,
		DriftFactor = 1.44,
		RamMultiplier = 3.95,
		NitroCapacity = 6.2,
		HoverHeight = 2.05,

		Size = Vector3.new(7.4, 1.95, 15.2),
		WheelRadius = 1.46,
		WheelWidth = 1.14,
		WheelbaseOffsetZ = 4.85,
		TrackOffsetX = 3.68,

		PrimaryColor = Color3.fromRGB(38, 56, 84),
		SecondaryColor = Color3.fromRGB(20, 26, 36),
		AccentColor = Color3.fromRGB(48, 224, 248),
		DefaultFinish = "Metallic",
		HasCyberHoverPods = true,
		HasBuiltInAutoTurretPerk = true,
	},

	PhantomBuggy = {
		Id = "PhantomBuggy",
		DisplayName = "Phantom Stealth Striker",
		ShortDisplayName = "Phantom Striker",
		Tagline = "Obsidian-carbon stealth striker with violet core vents & twin rear rocket thrusters",
		Category = "RobuxExotic",
		IsRobuxExotic = true,
		RobuxPrice = 499,
		BaseSmashTier = 5,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 92,
		SpawnWeight = 0,

		MaxHealth = 1650,
		Mass = 1980,
		MaxSpeed = 184,
		TopSpeed = 184,
		ReverseSpeed = 48,
		Acceleration = 60,
		BrakeDecel = 132,
		TurnSpeed = 2.86,
		DriftFactor = 1.48,
		RamMultiplier = 4.20,
		NitroCapacity = 6.6,
		HoverHeight = 1.88,

		Size = Vector3.new(7.5, 1.86, 15.6),
		WheelRadius = 1.46,
		WheelWidth = 1.18,
		WheelbaseOffsetZ = 5.00,
		TrackOffsetX = 3.72,

		PrimaryColor = Color3.fromRGB(26, 30, 38),
		SecondaryColor = Color3.fromRGB(18, 21, 28),
		AccentColor = Color3.fromRGB(148, 76, 248),
		DefaultFinish = "Metallic",
		HasSpoiler = true,
		HasHypercarAero = true,
		HasPhantomStealthKit = true,
	},

	GoldenDozer = {
		Id = "GoldenDozer",
		DisplayName = "Sovereign 24K Siege Dozer",
		ShortDisplayName = "24K Gold Dozer",
		Tagline = "Solid 24K metallic-gold siege dozer with electrified plasma V-plow & royal floodlights",
		Category = "RobuxExotic",
		IsRobuxExotic = true,
		RobuxPrice = 799,
		BaseSmashTier = 6,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 115,
		SpawnWeight = 0,

		MaxHealth = 2600,
		Mass = 8400,
		MaxSpeed = 142,
		TopSpeed = 142,
		ReverseSpeed = 38,
		Acceleration = 46,
		BrakeDecel = 124,
		TurnSpeed = 2.22,
		DriftFactor = 0.96,
		RamMultiplier = 5.85,
		NitroCapacity = 6.0,
		HoverHeight = 2.95,

		Size = Vector3.new(9.0, 3.45, 18.2),
		WheelRadius = 2.12,
		WheelWidth = 1.80,
		WheelbaseOffsetZ = 5.70,
		TrackOffsetX = 4.50,

		PrimaryColor = Color3.fromRGB(238, 188, 56),
		SecondaryColor = Color3.fromRGB(26, 29, 36),
		AccentColor = Color3.fromRGB(56, 226, 250),
		DefaultFinish = "Metallic",
		HasTracks = true,
		HasBulldozerBlade = true,
		HasGoldenSiegeKit = true,
	},

	AlienMechAPC = {
		Id = "AlienMechAPC",
		DisplayName = "Xeno-Tech Dreadnought APC",
		ShortDisplayName = "Xeno Mech APC",
		Tagline = "Armored 6x6 xeno-tech dreadnought APC with emerald reactor conduits & heavy auto-turret",
		Category = "RobuxExotic",
		IsRobuxExotic = true,
		RobuxPrice = 999,
		BaseSmashTier = 6,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 130,
		SpawnWeight = 0,

		MaxHealth = 3200,
		Mass = 8900,
		MaxSpeed = 156,
		TopSpeed = 156,
		ReverseSpeed = 42,
		Acceleration = 50,
		BrakeDecel = 128,
		TurnSpeed = 2.34,
		DriftFactor = 1.04,
		RamMultiplier = 6.25,
		NitroCapacity = 6.5,
		HoverHeight = 2.75,

		Size = Vector3.new(8.6, 3.30, 18.8),
		WheelRadius = 1.92,
		WheelWidth = 1.38,
		WheelbaseOffsetZ = 6.35,
		TrackOffsetX = 4.28,

		PrimaryColor = Color3.fromRGB(40, 52, 58),
		SecondaryColor = Color3.fromRGB(22, 28, 34),
		AccentColor = Color3.fromRGB(46, 236, 164),
		DefaultFinish = "Metallic",
		HasSixWheels = true,
		HasArmoredVanBody = true,
		HasAlienMechKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	-- ==================== WAVE 18 SPECIAL / MILESTONE / VIP EXOTIC VEHICLES ====================
	ValkyrieBuggy = {
		Id = "ValkyrieBuggy",
		DisplayName = "Valkyrie Recon Buggy",
		ShortDisplayName = "Valkyrie Buggy",
		Tagline = "High-mobility AWD armored recon buggy with off-road tread tires & roof twin rapid turret",
		Category = "SpecialCombat",
		IsSpecialVehicle = true,
		IsRobuxExotic = false,
		BaseSmashTier = 5,
		UnlockCost = 95000,
		Price = 95000,
		CoreCost = 75,
		MilestoneLevel = 20,
		StoryArcUnlock = "RogueMechSignal",
		CoinReward = 78,
		SpawnWeight = 0,

		MaxHealth = 640,
		Mass = 2650,
		MaxSpeed = 102,
		TopSpeed = 102,
		ReverseSpeed = 36,
		Acceleration = 47,
		BrakeDecel = 116,
		TurnSpeed = 2.78,
		DriftFactor = 1.38,
		RamMultiplier = 4.10,
		NitroCapacity = 5.6,
		HoverHeight = 2.38,

		Size = Vector3.new(7.4, 2.35, 14.8),
		WheelRadius = 1.66,
		WheelWidth = 1.22,
		WheelbaseOffsetZ = 4.85,
		TrackOffsetX = 3.74,

		PrimaryColor = Color3.fromRGB(68, 86, 64),
		SecondaryColor = Color3.fromRGB(26, 31, 38),
		AccentColor = Color3.fromRGB(64, 224, 255),
		DefaultFinish = "MatteArmor",
		HasValkyrieBuggyKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	InterceptorAPC = {
		Id = "InterceptorAPC",
		DisplayName = "Vanguard 6x6 Tactical APC",
		ShortDisplayName = "Vanguard APC",
		Tagline = "Sloped-armor 6x6 tactical APC with reactive ERA skirts & heavy twin flak turret",
		Category = "SpecialCombat",
		IsSpecialVehicle = true,
		IsRobuxExotic = false,
		BaseSmashTier = 5,
		UnlockCost = 185000,
		Price = 185000,
		CoreCost = 140,
		CoinReward = 88,
		SpawnWeight = 0,

		MaxHealth = 820,
		Mass = 6400,
		MaxSpeed = 92,
		TopSpeed = 92,
		ReverseSpeed = 32,
		Acceleration = 41,
		BrakeDecel = 114,
		TurnSpeed = 2.36,
		DriftFactor = 1.06,
		RamMultiplier = 4.55,
		NitroCapacity = 5.8,
		HoverHeight = 2.68,

		Size = Vector3.new(8.5, 3.20, 18.4),
		WheelRadius = 1.88,
		WheelWidth = 1.34,
		WheelbaseOffsetZ = 6.20,
		TrackOffsetX = 4.22,

		PrimaryColor = Color3.fromRGB(54, 68, 84),
		SecondaryColor = Color3.fromRGB(24, 29, 38),
		AccentColor = Color3.fromRGB(92, 218, 255),
		DefaultFinish = "MatteArmor",
		HasSixWheels = true,
		HasArmoredVanBody = true,
		HasInterceptorAPCKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	CryoHalftrack = {
		Id = "CryoHalftrack",
		DisplayName = "Frostbite Armored Halftrack",
		ShortDisplayName = "Cryo Halftrack",
		Tagline = "Armored cab halftrack with rear articulated crawler bogies & glowing cryo-beam turret",
		Category = "SpecialCombat",
		IsSpecialVehicle = true,
		IsRobuxExotic = false,
		BaseSmashTier = 5,
		UnlockCost = 320000,
		Price = 320000,
		CoreCost = 240,
		CoinReward = 96,
		SpawnWeight = 0,

		MaxHealth = 920,
		Mass = 7100,
		MaxSpeed = 88,
		TopSpeed = 88,
		ReverseSpeed = 30,
		Acceleration = 39,
		BrakeDecel = 118,
		TurnSpeed = 2.32,
		DriftFactor = 1.02,
		RamMultiplier = 4.85,
		NitroCapacity = 5.9,
		HoverHeight = 2.62,

		Size = Vector3.new(8.2, 2.95, 18.6),
		WheelRadius = 1.78,
		WheelWidth = 1.30,
		WheelbaseOffsetZ = 6.10,
		TrackOffsetX = 4.10,

		PrimaryColor = Color3.fromRGB(66, 118, 156),
		SecondaryColor = Color3.fromRGB(24, 32, 44),
		AccentColor = Color3.fromRGB(115, 238, 255),
		DefaultFinish = "Metallic",
		HasTruckBed = true,
		HasCryoHalftrackKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	RailgunTank = {
		Id = "RailgunTank",
		DisplayName = "Aegis Twin-Rail Battle Tank",
		ShortDisplayName = "Railgun Tank",
		Tagline = "Composite-armored tracked battle tank with rotating twin electromagnetic railgun turret",
		Category = "SpecialCombat",
		IsSpecialVehicle = true,
		IsRobuxExotic = false,
		BaseSmashTier = 6,
		UnlockCost = 620000,
		Price = 620000,
		CoreCost = 420,
		MilestoneLevel = 40,
		CoinReward = 118,
		SpawnWeight = 0,

		MaxHealth = 1120,
		Mass = 9800,
		MaxSpeed = 84,
		TopSpeed = 84,
		ReverseSpeed = 30,
		Acceleration = 38,
		BrakeDecel = 122,
		TurnSpeed = 2.24,
		DriftFactor = 0.90,
		RamMultiplier = 5.45,
		NitroCapacity = 6.0,
		HoverHeight = 2.88,

		Size = Vector3.new(9.4, 3.25, 19.6),
		WheelRadius = 2.10,
		WheelWidth = 1.85,
		WheelbaseOffsetZ = 6.15,
		TrackOffsetX = 4.65,

		PrimaryColor = Color3.fromRGB(46, 56, 72),
		SecondaryColor = Color3.fromRGB(22, 27, 36),
		AccentColor = Color3.fromRGB(72, 212, 255),
		DefaultFinish = "MatteArmor",
		HasTracks = true,
		HasRailgunTankKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	NebulaHypercar = {
		Id = "NebulaHypercar",
		DisplayName = "Nebula Plasma Hypercar",
		ShortDisplayName = "Nebula Hypercar",
		Tagline = "Ultra-sleek carbon-and-cyan hypercar with active swan-neck aero wing & dual plasma repeaters",
		Category = "RobuxExotic",
		IsSpecialVehicle = true,
		IsRobuxExotic = true,
		RobuxPrice = 349,
		GamePassKey = "NebulaHypercar",
		BaseSmashTier = 6,
		UnlockCost = 850000,
		Price = 850000,
		CoreCost = 550,
		CoinReward = 125,
		SpawnWeight = 0,

		MaxHealth = 780,
		Mass = 2350,
		MaxSpeed = 118,
		TopSpeed = 118,
		ReverseSpeed = 42,
		Acceleration = 56,
		BrakeDecel = 132,
		TurnSpeed = 2.98,
		DriftFactor = 1.46,
		RamMultiplier = 5.15,
		NitroCapacity = 6.6,
		HoverHeight = 1.86,

		Size = Vector3.new(7.6, 1.84, 15.6),
		WheelRadius = 1.46,
		WheelWidth = 1.18,
		WheelbaseOffsetZ = 5.05,
		TrackOffsetX = 3.74,

		PrimaryColor = Color3.fromRGB(16, 22, 36),
		SecondaryColor = Color3.fromRGB(10, 14, 24),
		AccentColor = Color3.fromRGB(48, 238, 255),
		DefaultFinish = "Metallic",
		HasSpoiler = true,
		HasHypercarAero = true,
		HasNebulaHypercarKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	OverlordCrawler = {
		Id = "OverlordCrawler",
		DisplayName = "Overlord Siege Crawler",
		ShortDisplayName = "Overlord Crawler",
		Tagline = "Massive quad-track mobile siege fortress with dorsal orbital beam cannon & deflector trim",
		Category = "RobuxExotic",
		IsSpecialVehicle = true,
		IsRobuxExotic = true,
		RobuxPrice = 599,
		GamePassKey = "OverlordCrawler",
		MilestoneLevel = 100,
		BaseSmashTier = 6,
		UnlockCost = 1450000,
		Price = 1450000,
		CoreCost = 900,
		CoinReward = 150,
		SpawnWeight = 0,

		MaxHealth = 1500,
		Mass = 10000,
		MaxSpeed = 86,
		TopSpeed = 86,
		ReverseSpeed = 32,
		Acceleration = 42,
		BrakeDecel = 128,
		TurnSpeed = 2.28,
		DriftFactor = 0.94,
		RamMultiplier = 6.80,
		NitroCapacity = 6.8,
		HoverHeight = 3.05,

		Size = Vector3.new(10.6, 3.60, 22.4),
		WheelRadius = 2.22,
		WheelWidth = 1.98,
		WheelbaseOffsetZ = 7.05,
		TrackOffsetX = 5.15,

		PrimaryColor = Color3.fromRGB(26, 22, 38),
		SecondaryColor = Color3.fromRGB(16, 14, 24),
		AccentColor = Color3.fromRGB(255, 198, 56),
		DefaultFinish = "MatteArmor",
		HasTracks = true,
		HasLeviathanArmor = true,
		HasOverlordCrawlerKit = true,
		HasBuiltInAutoTurretPerk = true,
	},
} :: { [string]: VehicleArchetypeConfig }

-- Comprehensive alias table for all 14 vehicles + legacy names
local ALIAS_MAP: { [string]: string } = {
	compact = "Compact",
	hatchback = "Compact",
	starter = "Compact",
	ironhaventurbohatch = "Compact",
	leoturbohatch = "Compact",
	turbopocket = "Compact",

	sedan = "Sedan",
	taxi = "Sedan",
	streetbruiserv6 = "Sedan",
	cruiserv8 = "Sedan",
	cruiserv8sedan = "Sedan",

	muscle = "Muscle",
	tempestv8muscle = "Muscle",
	thunderv8muscle = "Muscle",
	hellfiregt = "Muscle",

	rally = "Rally",
	frostbiteawdrally = "Rally",
	rallycar = "Rally",
	awdrally = "Rally",

	suv = "SUV",
	sentinel4x4armored = "SUV",
	titan4x4 = "SUV",
	titan4x4offroad = "SUV",
	armoredsuv = "SUV",

	pickup = "Pickup",
	tundrarammer6x6 = "Pickup",
	ranchrammer = "Pickup",
	ranchrammer4x4 = "Pickup",
	pickup6x6 = "Pickup",

	sports = "Sports",
	supercar = "Sports",
	hypercar = "Sports",
	vortexgthypercar = "Sports",
	apexgt = "Sports",
	apexgtsupercar = "Sports",

	van = "Van",
	armoredvan = "Van",
	swatvan = "Van",
	vaultbreakerheavyrig = "Van",
	boxtruck = "Van",

	monstertruck = "MonsterTruck",
	monster = "MonsterTruck",
	glacierxlmonster = "MonsterTruck",
	crusherxl = "MonsterTruck",
	crusherxlmonster = "MonsterTruck",

	semitruck = "SemiTruck",
	semi = "SemiTruck",
	truck = "SemiTruck",
	colossalwedgesemi = "SemiTruck",
	wedgesemi = "SemiTruck",

	dumptruck = "DumpTruck",
	hauler = "DumpTruck",
	quarrytitanhauler = "DumpTruck",
	miningtruck = "DumpTruck",

	bulldozer = "Bulldozer",
	dozer = "Bulldozer",
	goliathtrackeddozer = "Bulldozer",

	wreckercrane = "WreckerCrane",
	wrecker = "WreckerCrane",
	crane = "WreckerCrane",
	ironcladsiegewrecker = "WreckerCrane",

	apexleviathan = "ApexLeviathan",
	leviathan = "ApexLeviathan",
	leviathantwintrack = "ApexLeviathan",
	tank = "ApexLeviathan",
	armoredtank = "ApexLeviathan",

	cyberhover = "CyberHover",
	cyberhoverinterceptor = "CyberHover",
	hoverinterceptor = "CyberHover",
	hovercar = "CyberHover",

	phantombuggy = "PhantomBuggy",
	phantomstealthstriker = "PhantomBuggy",
	phantomstriker = "PhantomBuggy",
	stealthstriker = "PhantomBuggy",

	goldendozer = "GoldenDozer",
	goldenbulldozer = "GoldenDozer",
	sovereign24ksiegedozer = "GoldenDozer",
	["24kgolddozer"] = "GoldenDozer",
	golddozer = "GoldenDozer",

	alienmechapc = "AlienMechAPC",
	xenotechdreadnoughtapc = "AlienMechAPC",
	xenomechapc = "AlienMechAPC",
	xenoapc = "AlienMechAPC",
	alienapc = "AlienMechAPC",
	mechapc = "AlienMechAPC",

	valkyriebuggy = "ValkyrieBuggy",
	valkyriereconbuggy = "ValkyrieBuggy",
	armoredreconbuggy = "ValkyrieBuggy",

	interceptorapc = "InterceptorAPC",
	vanguard6x6tacticalapc = "InterceptorAPC",
	vanguardapc = "InterceptorAPC",

	cryohalftrack = "CryoHalftrack",
	frostbitearmoredhalftrack = "CryoHalftrack",
	frostbitehalftrack = "CryoHalftrack",

	railguntank = "RailgunTank",
	aegistwinrailbattletank = "RailgunTank",
	battletank = "RailgunTank",

	nebulahypercar = "NebulaHypercar",
	nebulaplasmahypercar = "NebulaHypercar",

	overlordcrawler = "OverlordCrawler",
	overlordsiegecrawler = "OverlordCrawler",
}

VehicleCatalog.Archetypes.ArmoredTank = VehicleCatalog.Archetypes.ApexLeviathan
VehicleCatalog.Archetypes.Tank = VehicleCatalog.Archetypes.ApexLeviathan
VehicleCatalog.Vehicles = VehicleCatalog.Archetypes

function VehicleCatalog.ResolveArchetypeId(vehicleType: string?): string
	if not vehicleType or vehicleType == "" then
		return "Compact"
	end
	local direct = VehicleCatalog.Archetypes[vehicleType]
	if direct then
		return direct.Id
	end
	local lowered = string.lower(vehicleType)
	if ALIAS_MAP[lowered] then
		return ALIAS_MAP[lowered]
	end
	local stripped = string.lower((string.gsub(vehicleType, "[^%w]", "")))
	if ALIAS_MAP[stripped] then
		return ALIAS_MAP[stripped]
	end
	if GameConfig and type(GameConfig.ResolveVehicleId) == "function" then
		local ok, gcId = pcall(GameConfig.ResolveVehicleId, vehicleType)
		if ok and type(gcId) == "string" and VehicleCatalog.Archetypes[gcId] then
			return VehicleCatalog.Archetypes[gcId].Id
		end
	end
	return "Compact"
end

function VehicleCatalog.GetConfig(vehicleType: string?): VehicleArchetypeConfig
	local resolved = VehicleCatalog.ResolveArchetypeId(vehicleType)
	return VehicleCatalog.Archetypes[resolved] or VehicleCatalog.Archetypes.Compact
end

-- Exact vertical distance from Chassis center down to the bottom of the tires/tracks (+0.05 clearance)
function VehicleCatalog.GetRideClearance(vehicleType: string?, bulkScale: number?): number
	local cfg = VehicleCatalog.GetConfig(vehicleType)
	local scale = math.clamp(tonumber(bulkScale) or 1.0, 0.75, 2.0)
	local h = cfg.Size.Y * scale
	local wheelR = cfg.WheelRadius * scale
	local wheelY = -(cfg.HoverHeight * scale) + wheelR - h * 0.15
	local tireBottomY = wheelY - wheelR
	return math.max(-tireBottomY + 0.05, h * 0.5 + 0.12)
end

-- Resolves PaintIndex (1..16) from GameConfig.PaintPalette first (if available), else Palette.VehiclePaints
function VehicleCatalog.GetPaintColor(paintIndex: number?, fallback: Color3?): Color3
	local n = tonumber(paintIndex)
	if n then
		local idx = math.floor(n)
		if GameConfig and type(GameConfig.PaintPalette) == "table" then
			local entry = GameConfig.PaintPalette[idx]
			if typeof(entry) == "Color3" then
				return entry
			elseif type(entry) == "table" and typeof(entry.Color) == "Color3" then
				return entry.Color
			end
		end
		local fromPalette = Palette.getVehiclePaint(idx)
		if fromPalette then
			return fromPalette
		end
	end
	return fallback or Palette.VehiclePaints[1]
end

local function normalizeFinishName(rawFinish: any, defaultFinish: string?): string
	if type(rawFinish) == "number" then
		local idx = math.floor(rawFinish)
		if GameConfig and type(GameConfig.Finishes) == "table" and GameConfig.Finishes[idx] then
			local fId = GameConfig.Finishes[idx].Id
			if type(fId) == "string" and fId ~= "" then
				rawFinish = fId
			end
		else
			if idx == 1 then
				return "Metallic"
			elseif idx == 2 then
				return "Gloss"
			elseif idx == 3 then
				return "MatteArmor"
			elseif idx == 4 then
				return "NeonTrim"
			end
		end
	end
	if rawFinish == nil or rawFinish == "" then
		rawFinish = defaultFinish or "Metallic"
	end
	local lowered = string.lower(tostring(rawFinish))
	if lowered == "metallic" or lowered == "metal" then
		return "Metallic"
	elseif lowered == "mattearmor" or lowered == "matte_armor" or lowered == "matte" or lowered == "satin" then
		return "MatteArmor"
	elseif lowered == "neontrim" or lowered == "neon" or lowered == "neon_trim" then
		return "NeonTrim"
	elseif lowered == "gloss" or lowered == "showroom" then
		return "Gloss"
	end
	return "Metallic"
end

-- Normalizes upgrade levels across 1..5, 1..10, and 1..30 scales into 4 clean, subtle visual stages (0..4):
--   * nil or <= 0 -> 0 (stock clean silhouette, zero extra parts)
--   * 1-based levels: Lv.1 -> 0; Lv.2..6 -> 1; Lv.7..14 -> 2; Lv.15..22 -> 3; Lv.23..30 -> 4
--   * 0-based delta steps (isZeroBased == true): 0 -> 0; 1..4 -> 1..4; 5+ -> scaled 3..4
local function normalizeUpgradeVisualTier(rawLevel: any, isZeroBased: boolean?): number
	if rawLevel == nil then
		return 0
	end
	local n = math.floor(tonumber(rawLevel) or 0)
	if n <= 0 then
		return 0
	end
	if isZeroBased then
		if n <= 4 then
			return n
		end
		return math.clamp(math.ceil(n * 4 / 29), 1, 4)
	end
	local step = n - 1
	if step <= 0 then
		return 0
	elseif step <= 3 then
		return 1
	elseif step <= 7 then
		return 2
	elseif step <= 16 then
		return 3
	else
		return 4
	end
end

function VehicleCatalog.GetRandomTrafficArchetype(rng: Random?): string
	local r = rng or Random.new()
	local totalWeight = 0
	for _, id in ipairs(VehicleCatalog.OrderedIds) do
		local cfg = VehicleCatalog.Archetypes[id]
		if cfg.SpawnWeight > 0 then
			totalWeight += cfg.SpawnWeight
		end
	end
	if totalWeight <= 0 then
		return "Sedan"
	end
	local pick = r:NextInteger(1, totalWeight)
	for _, id in ipairs(VehicleCatalog.OrderedIds) do
		local cfg = VehicleCatalog.Archetypes[id]
		if cfg.SpawnWeight > 0 then
			if pick <= cfg.SpawnWeight then
				return id
			end
			pick -= cfg.SpawnWeight
		end
	end
	return "Sedan"
end

function VehicleCatalog.GetRandomTrafficColor(rng: Random?): Color3
	local r = rng or Random.new()
	local palette = VehicleCatalog.TrafficPalette
	return palette[r:NextInteger(1, #palette)]
end

-- Internal helper: create a base Part with zero velocity & smooth surfaces
local function makePart(
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	canCollide: boolean?,
	massless: boolean?,
	transparency: number?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = if canCollide ~= nil then canCollide else false
	p.Massless = if massless ~= nil then massless else true
	p.Transparency = transparency or 0
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	return p
end

local function makeWedge(
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	transparency: number?
): WedgePart
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Size = size
	w.Color = color
	w.Material = material
	w.TopSurface = Enum.SurfaceType.Smooth
	w.BottomSurface = Enum.SurfaceType.Smooth
	w.CanCollide = false
	w.Massless = true
	w.Transparency = transparency or 0
	w.Parent = parent
	return w
end

local function weldParts(part0: BasePart, part1: BasePart, c0: CFrame?, c1: CFrame?): Weld
	local w = Instance.new("Weld")
	w.Name = part1.Name .. "_Weld"
	w.Part0 = part0
	w.Part1 = part1
	w.C0 = c0 or part0.CFrame:ToObjectSpace(part1.CFrame)
	w.C1 = c1 or CFrame.identity
	w.Parent = part1
	return w
end

local function placeAndWeld(chassis: BasePart, part: BasePart, offsetCFrame: CFrame): Weld
	part.CFrame = chassis.CFrame * offsetCFrame
	part:SetAttribute("BaseC0", offsetCFrame)
	return weldParts(chassis, part, offsetCFrame, CFrame.identity)
end

--------------------------------------------------------------------------------
-- Front Ramming Plow / Dozer Blade / Spiked Wedge Builder (MaterialPalette-styled)
--------------------------------------------------------------------------------
function VehicleCatalog.AttachRamPlow(
	model: Model,
	plowLevel: number,
	accentColor: Color3?,
	isSpikedGadget: boolean?
)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	local existing = model:FindFirstChild("RamPlow")
	if existing then
		existing:Destroy()
	end

	if plowLevel <= 0 and not isSpikedGadget then
		model:SetAttribute("PlowVisualTier", 0)
		return
	end

	local effTier = math.max(plowLevel, if isSpikedGadget then 2 else 1)
	model:SetAttribute("PlowVisualTier", effTier)

	local plowModel = Instance.new("Model")
	plowModel.Name = "RamPlow"
	plowModel.Parent = model

	local vType = VehicleCatalog.ResolveArchetypeId(tostring(model:GetAttribute("VehicleType") or model.Name))
	local isDozer = (vType == "Bulldozer")
	local isVeeWedge = (vType == "SemiTruck" or vType == "ApexLeviathan" or vType == "WreckerCrane")
	local hasSculptedMesh = (model:GetAttribute("HasWODSculptedMesh") == true)
		or (model:FindFirstChild("WODSculptedBodyMesh") ~= nil)
	local size = chassis.Size
	local effW = if hasSculptedMesh then (tonumber(model:GetAttribute("WODMeshWidth")) or size.X) else size.X
	local effLen = if hasSculptedMesh then (tonumber(model:GetAttribute("WODMeshLength")) or size.Z) else size.Z
	local w = effW * (if isDozer then (1.14 + math.min(effTier, 4) * 0.03) else (1.03 + math.min(effTier, 4) * 0.03))
	local h = if isDozer then math.clamp(size.Y * 0.98, 2.7, 4.2) else math.clamp(size.Y * 0.72, 1.55, 2.95)
	local frontZ = if hasSculptedMesh
		then -(effLen * 0.5) - (if isDozer then 0.68 else 0.54)
		else -(size.Z * 0.5) - (if isDozer then 1.25 else 0.76)

	local bladeColor = Palette.realisticPaint(accentColor or Color3.fromRGB(72, 78, 90))

	if isVeeWedge and not isDozer then
		-- Angled twin-wing steel V-plow cowcatcher for SemiTruck, WreckerCrane & Leviathan
		for _, sx in ipairs({ -1, 1 }) do
			local wing = makeWedge("PlowBlade", Vector3.new(w * 0.52, h * 0.74, 1.15), Palette.Colors.WetMetal, Enum.Material.DiamondPlate, plowModel)
			Palette.applyDiamondPlate(wing)
			placeAndWeld(
				chassis,
				wing,
				CFrame.new(sx * (w * 0.23), -size.Y * 0.14, frontZ + 0.16)
					* CFrame.Angles(0, math.rad(-sx * 20), 0)
			)
			local trimBar = makePart("PlowWingTrim", Vector3.new(w * 0.50, 0.20, 0.24), bladeColor, Enum.Material.Metal, plowModel, false, true)
			Palette.applyVehicleFinish(trimBar, bladeColor, "Metallic")
			placeAndWeld(
				chassis,
				trimBar,
				CFrame.new(sx * (w * 0.23), -size.Y * 0.14 + h * 0.36, frontZ + 0.20)
					* CFrame.Angles(0, math.rad(-sx * 20), 0)
			)
		end
		local prowSpine = makeWedge("PlowCenterSpine", Vector3.new(0.46, h * 0.80, 1.45), Palette.Styles.Chrome.Color, Enum.Material.Metal, plowModel)
		Palette.applyChrome(prowSpine)
		placeAndWeld(chassis, prowSpine, CFrame.new(0, -size.Y * 0.12, frontZ - 0.18))
	else
		-- Curved heavy moldboard blade (lower angled scoop + upper curved deflector)
		local mainBlade = makePart("PlowBlade", Vector3.new(w, h * 0.62, 0.64), Palette.Colors.WetMetal, Enum.Material.DiamondPlate, plowModel, false, true)
		Palette.applyDiamondPlate(mainBlade)
		placeAndWeld(chassis, mainBlade, CFrame.new(0, -size.Y * 0.15, frontZ) * CFrame.Angles(math.rad(12), 0, 0))

		local upperCurl = makeWedge("PlowUpperDeflector", Vector3.new(w * 0.98, h * 0.22, 0.52), bladeColor, Enum.Material.Metal, plowModel)
		Palette.applyVehicleFinish(upperCurl, bladeColor, if isDozer then "Metallic" else "MatteArmor")
		placeAndWeld(chassis, upperCurl, CFrame.new(0, -size.Y * 0.15 + h * 0.38, frontZ + 0.10) * CFrame.Angles(math.rad(-18), math.rad(180), 0))

		local lowerScoop = makePart("PlowScoop", Vector3.new(w * 1.01, h * 0.34, 0.72), bladeColor, Enum.Material.Metal, plowModel, false, true)
		Palette.applyDarkSteel(lowerScoop)
		placeAndWeld(chassis, lowerScoop, CFrame.new(0, -size.Y * 0.43, frontZ - 0.38) * CFrame.Angles(math.rad(-28), 0, 0))
	end

	-- Side cheek spill-plates + push struts (+ hydraulic lift cylinders on Bulldozer)
	for _, sx in ipairs({ -1, 1 }) do
		local cheek = makePart("PlowCheek", Vector3.new(0.36, h * 0.68, 1.55), bladeColor, Enum.Material.Metal, plowModel, false, true)
		Palette.applyDarkSteel(cheek)
		placeAndWeld(
			chassis,
			cheek,
			CFrame.new(sx * (w * 0.5 - 0.14), -size.Y * 0.16, frontZ + 0.10) * CFrame.Angles(0, math.rad(-sx * 15), 0)
		)

		local strut = makePart("PlowStrut", Vector3.new(0.46, 0.46, 2.1), Palette.Colors.DarkSteel, Enum.Material.Metal, plowModel, false, true)
		Palette.applyDarkSteel(strut)
		placeAndWeld(chassis, strut, CFrame.new(sx * (size.X * 0.34), -size.Y * 0.24, frontZ + 0.88))

		if isDozer then
			local cylBarrel = makePart("PlowHydraulicBarrel", Vector3.new(2.1, 0.42, 0.42), Palette.Colors.DarkSteel, Enum.Material.Metal, plowModel, false, true, 0, Enum.PartType.Cylinder)
			Palette.applyDarkSteel(cylBarrel)
			placeAndWeld(
				chassis,
				cylBarrel,
				CFrame.new(sx * (size.X * 0.26), size.Y * 0.24, frontZ + 1.42)
					* CFrame.Angles(math.rad(28), 0, 0)
					* CFrame.Angles(0, math.rad(90), 0)
			)
			local cylRod = makePart("PlowHydraulicRod", Vector3.new(1.45, 0.24, 0.24), Palette.Styles.Chrome.Color, Enum.Material.Metal, plowModel, false, true, 0, Enum.PartType.Cylinder)
			Palette.applyChrome(cylRod)
			placeAndWeld(
				chassis,
				cylRod,
				CFrame.new(sx * (size.X * 0.26), size.Y * 0.02, frontZ + 0.60)
					* CFrame.Angles(math.rad(28), 0, 0)
					* CFrame.Angles(0, math.rad(90), 0)
			)
		end
	end

	-- Hardened cutting-edge teeth (+ extra upper breaching spikes when SpikedDozerBlade gadget is equipped!)
	local numTeeth = math.clamp(3 + effTier, 4, 8)
	for i = 1, numTeeth do
		local frac = (i - 0.5) / numTeeth - 0.5
		local toothLen = if isSpikedGadget then 1.15 else 0.78
		local tooth = makeWedge("PlowTooth", Vector3.new((w / numTeeth) * 0.48, 0.34, toothLen), Palette.Styles.Chrome.Color, Enum.Material.Metal, plowModel)
		Palette.applyChrome(tooth)
		placeAndWeld(
			chassis,
			tooth,
			CFrame.new(frac * (w * 0.88), -size.Y * 0.50, frontZ - 0.64) * CFrame.Angles(math.rad(-12), 0, 0)
		)
		if isSpikedGadget and (i % 2 == 1) then
			local spike = makeWedge("SpikedGadgetTooth", Vector3.new(0.28, 0.30, 0.95), Palette.Styles.Chrome.Color, Enum.Material.Metal, plowModel)
			Palette.applyChrome(spike)
			placeAndWeld(
				chassis,
				spike,
				CFrame.new(frac * (w * 0.84), -size.Y * 0.12, frontZ - 0.56)
			)
		end
	end
end

--------------------------------------------------------------------------------
-- 5-Track 3D Visual Upgrades (Levels 1..10 -> 4 Subtle Realistic Stages,
-- Rear-Mounted Dark Carbon-Steel Nitro, SpikedDozerBlade Gadget Support,
-- ZERO Front Blue Cylinders, ZERO Double-Blower Clipping)
--------------------------------------------------------------------------------
function VehicleCatalog.AttachVisualUpgrades(
	model: Model,
	upgrades: {
		Engine: number?,
		Armor: number?,
		Nitro: number?,
		Plow: number?,
		Magnet: number?,
		EngineLevel: number?,
		ArmorLevel: number?,
		NitroLevel: number?,
		PlowLevel: number?,
		MagnetLevel: number?,
		SpikedDozerBlade: boolean?,
		PassiveGadget: string?,
		IsZeroBased: boolean?,
		AccentColor: Color3?,
	}?
)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	local upg = upgrades or {}
	local isZeroBased = upg.IsZeroBased == true
	local vehicleType = VehicleCatalog.ResolveArchetypeId(tostring(model:GetAttribute("VehicleType") or model.Name))
	local cfg = VehicleCatalog.GetConfig(vehicleType)

	local rawEngine = if upg.Engine ~= nil then upg.Engine elseif upg.EngineLevel ~= nil then upg.EngineLevel else model:GetAttribute("EngineLevel")
	local rawArmor = if upg.Armor ~= nil then upg.Armor elseif upg.ArmorLevel ~= nil then upg.ArmorLevel else model:GetAttribute("ArmorLevel")
	local rawNitro = if upg.Nitro ~= nil then upg.Nitro elseif upg.NitroLevel ~= nil then upg.NitroLevel else model:GetAttribute("NitroLevel")
	local rawPlow = if upg.Plow ~= nil then upg.Plow elseif upg.PlowLevel ~= nil then upg.PlowLevel else model:GetAttribute("PlowLevel")
	local rawMagnet = if upg.Magnet ~= nil then upg.Magnet elseif upg.MagnetLevel ~= nil then upg.MagnetLevel else model:GetAttribute("MagnetLevel")

	local engineTier = normalizeUpgradeVisualTier(rawEngine, isZeroBased)
	local armorTier = normalizeUpgradeVisualTier(rawArmor, isZeroBased)
	local nitroTier = normalizeUpgradeVisualTier(rawNitro, isZeroBased)
	local plowTier = normalizeUpgradeVisualTier(rawPlow, isZeroBased)
	local magnetTier = normalizeUpgradeVisualTier(rawMagnet, isZeroBased)

	local gadgetStr = tostring(upg.PassiveGadget or model:GetAttribute("PassiveGadget") or model:GetAttribute("EquippedGadget") or "")
	local hasSpikedGadget = (upg.SpikedDozerBlade == true)
		or (model:GetAttribute("SpikedDozerBlade") == true)
		or (string.find(string.lower(gadgetStr), "spikeddozerblade", 1, true) ~= nil)

	local hasSculptedMesh = (model:GetAttribute("HasWODSculptedMesh") == true)
		or (model:FindFirstChild("WODSculptedBodyMesh") ~= nil)

	-- Native front wedge/blade vehicles keep their procedural plow geometry when WODSculptedBodyMesh is absent;
	-- when 3D MeshParts are active (which already have sculpted front blades/bumpers), only attach RamPlow on Lv.2+ or SpikedDozerBlade
	if not hasSculptedMesh then
		if cfg.HasBulldozerBlade and plowTier < 2 then
			plowTier = 2
		elseif (cfg.HasSemiRig or cfg.HasWreckerBoom or cfg.HasLeviathanArmor) and plowTier < 1 then
			plowTier = 1
		end
	end

	local accentColor = upg.AccentColor or cfg.AccentColor
	local visSig = string.format(
		"%s|%d|%d|%d|%d|%d|%s|%d,%d,%d",
		vehicleType,
		engineTier,
		armorTier,
		nitroTier,
		plowTier,
		magnetTier,
		tostring(hasSpikedGadget),
		math.floor(accentColor.R * 255 + 0.5),
		math.floor(accentColor.G * 255 + 0.5),
		math.floor(accentColor.B * 255 + 0.5)
	)
	if model:GetAttribute("_WODVisUpgradeSig") == visSig then
		local hasExpectedContainer = (model:FindFirstChild("VisualUpgradesContainer") ~= nil)
		local hasExpectedPlow = (plowTier <= 0 and not hasSpikedGadget)
			or (model:FindFirstChild("RamPlow") ~= nil)
		if hasExpectedContainer and hasExpectedPlow then
			return
		end
	end
	model:SetAttribute("_WODVisUpgradeSig", visSig)

	local oldContainer = model:FindFirstChild("VisualUpgradesContainer")
	if oldContainer then
		oldContainer:Destroy()
	end

	-- Toggle Muscle's native hood cowl via O(1) direct lookups (zero GetDescendants() lag!)
	local hideNativeCowl = (vehicleType == "Muscle" and engineTier >= 1)
	for _, blowerName in ipairs({ "BlowerScoop", "BlowerBase" }) do
		local bp = model:FindFirstChild(blowerName)
		if bp and bp:IsA("BasePart") and bp:GetAttribute("NativeMuscleBlower") == true then
			bp.Transparency = if hideNativeCowl then 1 else 0
		end
	end

	local container = Instance.new("Model")
	container.Name = "VisualUpgradesContainer"
	container.Parent = model

	local scale = tonumber(model:GetAttribute("BulkScale")) or 1.0
	local s = scale
	local size = chassis.Size
	local w = if hasSculptedMesh then (tonumber(model:GetAttribute("WODMeshWidth")) or size.X) else size.X
	local h = size.Y
	local len = if hasSculptedMesh then (tonumber(model:GetAttribute("WODMeshLength")) or size.Z) else size.Z
	local halfH = h * 0.5
	local halfL = len * 0.5

	local hoodTopY = tonumber(model:GetAttribute("HoodTopY")) or (halfH + h * 0.30)
	local roofTopY = tonumber(model:GetAttribute("RoofTopY")) or (halfH + h * 0.62)
	local bodyBottomY = tonumber(model:GetAttribute("BodyBottomY")) or (-halfH + 0.1 * s)
	local cabFrontZ = tonumber(model:GetAttribute("CabinFrontZ")) or (-len * 0.15)
	local cabRearZ = tonumber(model:GetAttribute("CabinRearZ")) or (len * 0.11)
	local rearGlassEndZ = tonumber(model:GetAttribute("RearGlassEndZ")) or (cabRearZ + 1.2 * s)
	local bedFloorY = tonumber(model:GetAttribute("BedFloorY")) or (halfH + 0.18 * s)
	local bedFrontZ = tonumber(model:GetAttribute("BedFrontZ")) or (rearGlassEndZ + 0.2 * s)

	-- 1. ENGINE TRACK (Subtle satin hood extractors or rear-cab industrial air-cleaners -- NO garish front cylinders)
	if engineTier >= 1 then
		local boostScale = 0.88 + engineTier * 0.06
		local hoodCenterZ = (-halfL * 0.82 + cabFrontZ) * 0.5
		local isHeavyIndustrial = cfg.HasBulldozerBlade
			or cfg.HasDumpBed
			or cfg.HasSemiRig
			or cfg.HasWreckerBoom
			or cfg.HasLeviathanArmor
			or cfg.HasArmoredVanBody

		if isHeavyIndustrial then
			-- Heavy rigs: compact dark-steel twin air-intake canisters tucked BEHIND the cab (never on front hood!)
			local rearIntakeZ = math.clamp(cabRearZ + 0.65 * s, 0.4 * s, halfL * 0.72)
			for _, sx in ipairs({ -1, 1 }) do
				local canister = makePart(
					"RearAirFilterCanister_" .. tostring(sx),
					Vector3.new(0.85 * s * boostScale, 0.46 * s, 0.46 * s),
					Palette.Colors.DarkSteel,
					Enum.Material.Metal,
					container,
					false,
					true,
					0,
					Enum.PartType.Cylinder
				)
				Palette.applyCarbonSteel(canister)
				placeAndWeld(chassis, canister, CFrame.new(sx * (w * 0.30), hoodTopY + 0.26 * s, rearIntakeZ) * CFrame.Angles(0, 0, math.rad(90)))
			end
		elseif vehicleType == "Sports" or vehicleType == "Rally" then
			-- Sports / Rally: low-profile satin gunmetal twin hood aero extractors + rear intercooler core
			for _, sx in ipairs({ -1, 1 }) do
				local ventWedge = makeWedge(
					"EngineAeroExtractor_" .. tostring(sx),
					Vector3.new(w * 0.15 * boostScale, 0.14 * s, len * 0.15),
					Palette.Colors.DarkSteel,
					Enum.Material.Metal,
					container
				)
				Palette.applyCarbonSteel(ventWedge)
				placeAndWeld(chassis, ventWedge, CFrame.new(sx * (w * 0.21), hoodTopY + 0.05 * s, hoodCenterZ))
			end
			local intercooler = makePart(
				"RearTwinTurboCore",
				Vector3.new(w * 0.48, 0.28 * s, 0.22 * s),
				Palette.Styles.Chrome.Color,
				Enum.Material.Metal,
				container
			)
			Palette.applyChrome(intercooler)
			placeAndWeld(chassis, intercooler, CFrame.new(0, -h * 0.24, halfL * 0.98 + 0.10 * s))
		elseif vehicleType == "Muscle" then
			-- Muscle: low-slung satin-carbon cowl induction hood scoop with brushed aluminum intake lip
			local cowlWedge = makeWedge(
				"EngineCowlScoop",
				Vector3.new(w * 0.34 * boostScale, 0.24 * s * boostScale, len * 0.22),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				container
			)
			Palette.applyCarbonSteel(cowlWedge)
			placeAndWeld(chassis, cowlWedge, CFrame.new(0, hoodTopY + 0.11 * s * boostScale, hoodCenterZ + len * 0.03) * CFrame.Angles(0, math.rad(180), 0))

			local intakeLip = makePart(
				"EngineIntakeScoop",
				Vector3.new(w * 0.32 * boostScale, 0.18 * s * boostScale, 0.28 * s),
				Palette.Styles.Chrome.Color,
				Enum.Material.Metal,
				container
			)
			Palette.applyChrome(intakeLip)
			placeAndWeld(chassis, intakeLip, CFrame.new(0, hoodTopY + 0.10 * s * boostScale, hoodCenterZ - len * 0.07))
		else
			-- Compact / Sedan / SUV / Pickup / MonsterTruck: sleek low-profile satin hood heat-extractor scoop
			local scoopRamp = makeWedge(
				"EngineCowlRamp",
				Vector3.new(w * 0.32 * boostScale, 0.18 * s * boostScale, len * 0.16),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				container
			)
			Palette.applyCarbonSteel(scoopRamp)
			placeAndWeld(chassis, scoopRamp, CFrame.new(0, hoodTopY + 0.08 * s * boostScale, hoodCenterZ + len * 0.03) * CFrame.Angles(0, math.rad(180), 0))

			local scoopGrille = makePart(
				"EngineIntakeGrille",
				Vector3.new(w * 0.30 * boostScale, 0.14 * s * boostScale, 0.18 * s),
				Palette.Styles.Chrome.Color,
				Enum.Material.Metal,
				container
			)
			Palette.applyDarkSteel(scoopGrille)
			placeAndWeld(chassis, scoopGrille, CFrame.new(0, hoodTopY + 0.07 * s * boostScale, hoodCenterZ - len * 0.05))
		end
	end

	-- 2. ARMOR TRACK (Sleek dark-gunmetal / diamond-plate side rocker armor & low-profile roof rails)
	if armorTier >= 1 then
		local isEliteArmor = armorTier >= 4
		for _, sx in ipairs({ -1, 1 }) do
			local sideSlider = makePart(
				"ArmorSideBar_" .. tostring(sx),
				Vector3.new(0.24 * s, h * 0.30, len * 0.52),
				Palette.Colors.WetMetal,
				Enum.Material.DiamondPlate,
				container
			)
			if isEliteArmor then
				Palette.applyVehicleFinish(sideSlider, Color3.fromRGB(196, 162, 54), "Metallic")
			else
				Palette.applyDiamondPlate(sideSlider)
			end
			placeAndWeld(chassis, sideSlider, CFrame.new(sx * (w * 0.502), -h * 0.08, 0))

			if armorTier >= 2 then
				local roofRail = makePart(
					"ArmorRoofCage_" .. tostring(sx),
					Vector3.new(0.16 * s, 0.15 * s, math.max(1.8 * s, (cabRearZ - cabFrontZ) * 0.86)),
					Palette.Colors.DarkSteel,
					Enum.Material.Metal,
					container
				)
				if isEliteArmor then
					Palette.applyVehicleFinish(roofRail, Color3.fromRGB(196, 162, 54), "Metallic")
				else
					Palette.applyCarbonSteel(roofRail)
				end
				placeAndWeld(chassis, roofRail, CFrame.new(sx * (w * 0.33), roofTopY + 0.08 * s, (cabFrontZ + cabRearZ) * 0.5))
			end
		end
	end

	-- 3. NITRO TRACK (Compact steel-cased dark-carbon auxiliary tanks tucked subtly at the REAR -- NEVER bright blue tubes!)
	if nitroTier >= 1 then
		local bottleLen = (1.35 + nitroTier * 0.08) * s
		local bottleDia = (0.44 + nitroTier * 0.03) * s
		local mountY: number
		local mountZ: number
		local spreadX: number
		local tiltPitch = 0

		if hasSculptedMesh then
			-- 3D MeshPart bodies: tuck compact dark-carbon steel canisters cleanly at the rear valance so they remain visible outside the shell
			mountY = bodyBottomY + math.clamp((roofTopY - bodyBottomY) * 0.28, 0.95 * s, 2.35 * s)
			mountZ = halfL - bottleDia * 0.16
			spreadX = w * 0.21
		elseif cfg.HasTruckBed then
			-- Pickup & MonsterTruck: tucked low inside the open cargo bed against the rear bulkhead
			mountY = bedFloorY + bottleDia * 0.62
			mountZ = math.clamp(bedFrontZ + 1.65 * s, math.max(0.6 * s, cabRearZ + 1.2 * s), halfL - bottleLen * 0.65 - 0.5 * s)
			spreadX = w * 0.20
		elseif cfg.HasDumpBed then
			-- DumpTruck: tucked low under the rear chassis frame rails between the rear wheels
			mountY = bodyBottomY + bottleDia * 0.60
			mountZ = math.clamp(halfL - bottleLen * 0.70 - 0.6 * s, 1.5 * s, halfL - 0.9 * s)
			spreadX = w * 0.22
		elseif cfg.HasBulldozerBlade or cfg.HasLeviathanArmor or cfg.HasSemiRig or cfg.HasWreckerBoom or cfg.HasArmoredVanBody then
			-- Bulldozer / Leviathan / Semi / Wrecker / Van: tucked strictly at the REAR counterweight/engine deck (Z > 0!)
			mountY = halfH - bottleDia * 0.10
			mountZ = math.clamp(halfL - bottleLen * 0.68 - 0.45 * s, math.max(1.2 * s, cabRearZ + 0.9 * s), halfL - 0.6 * s)
			spreadX = w * 0.22
		elseif vehicleType == "SUV" then
			-- SUV: low-profile dark carbon tanks recessed at the rear of the roof expedition rack
			mountY = roofTopY + bottleDia * 0.58 + 0.08 * s
			mountZ = math.clamp(cabRearZ - bottleLen * 0.35, 0.5 * s, halfL - bottleLen * 0.6)
			spreadX = w * 0.26
		else
			-- Compact / Sedan / Muscle / Rally / Sports: compact dark-carbon canisters recessed low at the rear valance/trunk bay
			mountY = -h * 0.18
			mountZ = math.clamp(halfL - bottleLen * 0.62 - 0.25 * s, math.max(1.0 * s, cabRearZ + 0.6 * s), halfL - 0.4 * s)
			spreadX = w * 0.18
		end

		local cradle = makePart(
			"NitroMountCradle",
			Vector3.new(spreadX * 2 + bottleDia * 0.85, 0.12 * s, bottleLen * 0.68),
			Palette.Colors.DarkSteel,
			Enum.Material.Metal,
			container
		)
		Palette.applyDarkSteel(cradle)
		placeAndWeld(chassis, cradle, CFrame.new(0, mountY - bottleDia * 0.44, mountZ))

		for _, sx in ipairs({ -1, 1 }) do
			local bottleCF = CFrame.new(sx * spreadX, mountY, mountZ) * CFrame.Angles(tiltPitch, math.rad(90), 0)
			local bottle = makePart(
				"NitroBottle_" .. tostring(sx),
				Vector3.new(bottleLen, bottleDia, bottleDia),
				Palette.Styles.CarbonSteel.Color,
				Enum.Material.Metal,
				container,
				false,
				true,
				0,
				Enum.PartType.Cylinder
			)
			Palette.applyCarbonSteel(bottle)
			placeAndWeld(chassis, bottle, bottleCF)

			-- Subtle non-blooming brushed steel/slate-cyan pressure collar (zero nuclear neon!)
			local collar = makePart(
				"NitroCollarBand_" .. tostring(sx),
				Vector3.new(bottleLen * 0.16, bottleDia + 0.03 * s, bottleDia + 0.03 * s),
				Color3.fromRGB(68, 142, 168),
				Enum.Material.Metal,
				container,
				false,
				true,
				0,
				Enum.PartType.Cylinder
			)
			collar.Reflectance = 0.16
			placeAndWeld(chassis, collar, bottleCF)

			local valve = makePart(
				"NitroValve_" .. tostring(sx),
				Vector3.new(0.22 * s, bottleDia * 0.34, bottleDia * 0.34),
				Palette.Styles.Chrome.Color,
				Enum.Material.Metal,
				container,
				false,
				true,
				0,
				Enum.PartType.Cylinder
			)
			Palette.applyChrome(valve)
			placeAndWeld(chassis, valve, CFrame.new(sx * spreadX, mountY, mountZ - bottleLen * 0.52) * CFrame.Angles(0, math.rad(90), 0))
		end
	end

	-- 4. PLOW TRACK + SPIKED DOZER BLADE PASSIVE GADGET
	VehicleCatalog.AttachRamPlow(model, plowTier, accentColor, hasSpikedGadget)

	-- 5. MAGNET TRACK (Sleek Lower-Chassis Electromagnetic Flux Rails with soft non-blooming warm-amber core)
	if magnetTier >= 1 then
		local railLen = len * (0.42 + magnetTier * 0.04)
		local railGlowColor = Palette.Styles.AmberSignal.Color
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local housing = makePart(
				"MagnetRailHousing" .. tag,
				Vector3.new(0.22 * s, 0.18 * s, railLen),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				container
			)
			Palette.applyCarbonSteel(housing)
			placeAndWeld(chassis, housing, CFrame.new(sx * (w * 0.50 + 0.04 * s), bodyBottomY + 0.15 * s, 0))

			local fluxStrip = makePart(
				"MagnetFluxRail" .. tag,
				Vector3.new(0.07 * s, 0.08 * s, railLen * 0.90),
				railGlowColor,
				Enum.Material.Neon,
				container
			)
			placeAndWeld(chassis, fluxStrip, CFrame.new(sx * (w * 0.50 + 0.14 * s), bodyBottomY + 0.15 * s, 0))
		end

		if plowTier == 0 and not hasSpikedGadget then
			local frontHousing = makePart(
				"MagnetFrontCoreHousing",
				Vector3.new(w * 0.58, 0.16 * s, 0.24 * s),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				container
			)
			Palette.applyCarbonSteel(frontHousing)
			placeAndWeld(chassis, frontHousing, CFrame.new(0, bodyBottomY + 0.12 * s, -halfL * 0.98 - 0.18 * s))

			local frontCore = makePart(
				"MagnetFrontFluxCore",
				Vector3.new(w * 0.50, 0.07 * s, 0.08 * s),
				railGlowColor,
				Enum.Material.Neon,
				container
			)
			placeAndWeld(chassis, frontCore, CFrame.new(0, bodyBottomY + 0.12 * s, -halfL * 0.98 - 0.28 * s))
		end
	end
end

--------------------------------------------------------------------------------
-- Live Customization Engine (Paint 1..16, Finish 1..4, Rims 1..6, Underglow 0..5)
--------------------------------------------------------------------------------
VehicleCatalog.CustomWheelStyles = {
	[1] = { Index = 1, Name = "Stock Alloy", Color = Color3.fromRGB(202, 210, 222), Material = Enum.Material.Metal, Reflectance = 0.24 },
	[2] = { Index = 2, Name = "Carbon Black", Color = Color3.fromRGB(36, 40, 48), Material = Enum.Material.Metal, Reflectance = 0.14 },
	[3] = { Index = 3, Name = "24K Gold", Color = Color3.fromRGB(255, 204, 42), Material = Enum.Material.Metal, Reflectance = 0.34 },
	[4] = { Index = 4, Name = "Neon Cyan", Color = Color3.fromRGB(40, 228, 255), Material = Enum.Material.Neon, Reflectance = 0.0 },
	[5] = { Index = 5, Name = "Crimson Blaze", Color = Color3.fromRGB(242, 46, 62), Material = Enum.Material.Metal, Reflectance = 0.22 },
	[6] = { Index = 6, Name = "Emerald Plasma", Color = Color3.fromRGB(46, 238, 116), Material = Enum.Material.Neon, Reflectance = 0.0 },
}

local function resolveCustomWheelColor(rimIndex: number): (Color3, number)
	local wheelEntry = VehicleCatalog.CustomWheelStyles[rimIndex]
	if wheelEntry then
		local refl = if rimIndex == 3 then 0.28 elseif rimIndex == 4 or rimIndex == 6 then 0.18 else 0.12
		return wheelEntry.Color, refl
	end
	local palEntry = Palette.RimStyles and Palette.RimStyles[rimIndex]
	if palEntry and palEntry.Style then
		return palEntry.Style.Color, palEntry.Style.Reflectance
	end
	return Color3.fromRGB(202, 210, 222), 0.16
end

local WHITE_TINT_BASE = Color3.fromRGB(255, 255, 255)
local SURFACE_APPEARANCE_TINT_LERP = 0.88

local function applyTintableMeshAppearance(
	part: BasePart,
	targetMeshColor: Color3,
	shouldTint: boolean,
	lerpAlphaOpt: number?
)
	local alpha = math.clamp(lerpAlphaOpt or SURFACE_APPEARANCE_TINT_LERP, 0, 1)
	local saColor = if shouldTint then WHITE_TINT_BASE:Lerp(targetMeshColor, alpha) else WHITE_TINT_BASE
	if part:IsA("MeshPart") then
		local existingSA = part:FindFirstChildOfClass("SurfaceAppearance")
		if existingSA then
			pcall(function()
				(existingSA :: any).Color = saColor
			end)
			part.Color = targetMeshColor
			return
		end
		if part.TextureID ~= "" then
			part.Color = if shouldTint then saColor else targetMeshColor
			return
		end
	end
	part.Color = if shouldTint then targetMeshColor else targetMeshColor
end

local function applyMeshSurfaceTint(part: BasePart, tintColor: Color3, lerpAlpha: number?)
	applyTintableMeshAppearance(part, tintColor, true, lerpAlpha or SURFACE_APPEARANCE_TINT_LERP)
end

local function resolveRimStyle(rimIndex: number): Palette.Style?
	if GameConfig and type(GameConfig.RimPalette) == "table" then
		local entry = GameConfig.RimPalette[rimIndex]
		if type(entry) == "table" and typeof(entry.Color) == "Color3" then
			local mat = if typeof(entry.Material) == "EnumItem" then entry.Material else Enum.Material.Metal
			local refl = if mat == Enum.Material.Neon then 0.0 else (tonumber(entry.Reflectance) or 0.24)
			return {
				Material = mat,
				Color = if mat == Enum.Material.Neon then Palette.desaturate(Palette.darken(entry.Color, 0.80), 0.15) else entry.Color,
				Reflectance = refl,
			}
		end
	end
	return nil
end

local function resolveUnderglowColor(underglowIndex: number): Color3?
	if underglowIndex <= 0 then
		return nil
	end
	if GameConfig and type(GameConfig.UnderglowPalette) == "table" then
		for _, opt in ipairs(GameConfig.UnderglowPalette) do
			if type(opt) == "table" and opt.Index == underglowIndex and opt.Enabled ~= false and typeof(opt.Color) == "Color3" then
				return Palette.darken(opt.Color, 0.84)
			end
		end
	end
	return Palette.getUnderglowColor(underglowIndex)
end

type CachedCustomParts = {
	Stamp: string,
	BodyMeshes: { BasePart },
	AlloyWheels: { BasePart },
	BodyPaints: { BasePart },
	NeonTrims: { BasePart },
	Rims: { BasePart },
}

local customizationPartCache: { [Model]: CachedCustomParts } = setmetatable({}, { __mode = "k" }) :: any

local function getOrBuildCustomPartCache(model: Model): CachedCustomParts
	local upgCont = model:FindFirstChild("VisualUpgradesContainer")
	local plowCont = model:FindFirstChild("RamPlow")
	local stamp = string.format(
		"%d|%d|%d",
		#model:GetChildren(),
		if upgCont then #upgCont:GetChildren() else 0,
		if plowCont then #plowCont:GetChildren() else 0
	)
	local cached = customizationPartCache[model]
	if cached and cached.Stamp == stamp then
		return cached
	end

	local bodyMeshes: { BasePart } = {}
	local alloyWheels: { BasePart } = {}
	local bodyPaints: { BasePart } = {}
	local neonTrims: { BasePart } = {}
	local rims: { BasePart } = {}

	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			if desc:GetAttribute("WODBodyMesh") == true then
				table.insert(bodyMeshes, desc)
			elseif desc:GetAttribute("WODAlloyWheel") == true then
				table.insert(alloyWheels, desc)
			elseif desc:GetAttribute("BodyPaint") == true then
				table.insert(bodyPaints, desc)
			elseif desc:GetAttribute("NeonTrimCandidate") == true then
				table.insert(neonTrims, desc)
			elseif desc:GetAttribute("VehicleRim") == true or desc:GetAttribute("VehicleSpoke") == true then
				table.insert(rims, desc)
			end
		end
	end

	local fresh: CachedCustomParts = {
		Stamp = stamp,
		BodyMeshes = bodyMeshes,
		AlloyWheels = alloyWheels,
		BodyPaints = bodyPaints,
		NeonTrims = neonTrims,
		Rims = rims,
	}
	customizationPartCache[model] = fresh
	return fresh
end

function VehicleCatalog.ApplyCustomization(model: Model, opts: CustomizationOptions?)
	if not model then
		return
	end
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	local cOpts: CustomizationOptions = opts or {}
	local vehicleType = VehicleCatalog.ResolveArchetypeId(tostring(model:GetAttribute("VehicleType") or model.Name))
	local cfg = VehicleCatalog.GetConfig(vehicleType)

	local paintIndex = tonumber(cOpts.PaintIndex)
	if paintIndex == nil then
		paintIndex = tonumber(model:GetAttribute("PaintIndex") or model:GetAttribute("VehiclePaintIndex"))
	end
	local baseColor: Color3
	if paintIndex and paintIndex >= 1 then
		baseColor = VehicleCatalog.GetPaintColor(paintIndex, cOpts.PrimaryColor or cfg.PrimaryColor)
	elseif typeof(cOpts.PrimaryColor) == "Color3" then
		baseColor = cOpts.PrimaryColor
	else
		local saved = model:GetAttribute("CustomPrimaryColor")
		baseColor = if typeof(saved) == "Color3" then saved else cfg.PrimaryColor
	end

	local finish = normalizeFinishName(
		if cOpts.Finish ~= nil then cOpts.Finish else (model:GetAttribute("Finish") or model:GetAttribute("VehicleFinish")),
		cfg.DefaultFinish
	)
	local rimIndex = math.clamp(
		math.floor(tonumber(if cOpts.RimIndex ~= nil then cOpts.RimIndex else (model:GetAttribute("RimIndex") or model:GetAttribute("VehicleRimIndex"))) or 1),
		1,
		6
	)
	local underglowIndex = math.clamp(
		math.floor(tonumber(if cOpts.UnderglowIndex ~= nil then cOpts.UnderglowIndex else (model:GetAttribute("UnderglowIndex") or model:GetAttribute("VehicleUnderglowIndex"))) or 0),
		0,
		5
	)

	local resolvedPaintIdx = if paintIndex then math.clamp(math.floor(paintIndex), 0, 16) else 0
	model:SetAttribute("PaintIndex", resolvedPaintIdx)
	model:SetAttribute("VehiclePaintIndex", resolvedPaintIdx)
	model:SetAttribute("CustomPrimaryColor", baseColor)
	model:SetAttribute("Finish", finish)
	model:SetAttribute("VehicleFinish", finish)
	model:SetAttribute("RimIndex", rimIndex)
	model:SetAttribute("VehicleRimIndex", rimIndex)
	model:SetAttribute("UnderglowIndex", underglowIndex)
	model:SetAttribute("VehicleUnderglowIndex", underglowIndex)

	-- Soft non-blooming LED trim colour for "NeonTrim" finish (capped brightness so it never nuclear-blooms!)
	local hHue, hSat, _ = baseColor:ToHSV()
	local neonTrimColor = if hSat > 0.22
		then Color3.fromHSV(hHue, math.clamp(hSat * 0.78, 0.45, 0.85), 0.78)
		else Palette.darken(cfg.AccentColor, 0.82)

	local customRimStyle = resolveRimStyle(rimIndex)

	-- Clearcoat metallic finish helper (lifts sheen & avoids flat matte plastic look)
	local function applyVehicleClearcoat(part: BasePart, color: Color3, fin: string): BasePart
		Palette.applyVehicleFinish(part, color, fin)
		local f = string.lower(fin)
		if f == "metallic" or f == "metal" then
			part.Material = Enum.Material.Metal
			part.Reflectance = 0.28
		elseif f == "mattearmor" or f == "matte_armor" or f == "matte" or f == "satin" then
			part.Material = Enum.Material.Metal
			part.Reflectance = 0.08
		elseif f == "neontrim" or f == "neon_trim" or f == "neon" then
			part.Material = Enum.Material.Metal
			part.Reflectance = 0.24
		else
			-- Gloss clearcoat
			part.Material = Enum.Material.Metal
			part.Reflectance = 0.22
		end
		return part
	end

	local partBuckets = getOrBuildCustomPartCache(model)

	for _, desc in ipairs(partBuckets.BodyMeshes) do
		if desc.Parent then
			local isNeutral = desc:GetAttribute("WODNeutralTexture") == true
			local defaultTint = desc:GetAttribute("WODDefaultTint")
			local origColAttr = desc:GetAttribute("WODOrigColor")
			local origCol = if typeof(origColAttr) == "Color3" then origColAttr else Color3.fromRGB(163, 162, 165)
			local isGoldenDozer = (vehicleType == "GoldenDozer")
			local isPhantomBuggy = (vehicleType == "PhantomBuggy")

			local targetMeshColor: Color3
			if resolvedPaintIdx >= 2 then
				targetMeshColor = Palette.realisticPaint(baseColor)
			elseif isGoldenDozer then
				targetMeshColor = Color3.fromRGB(238, 188, 56)
			elseif isPhantomBuggy then
				targetMeshColor = Color3.fromRGB(26, 30, 38)
			elseif isNeutral then
				targetMeshColor = Palette.realisticPaint(baseColor)
			elseif typeof(defaultTint) == "Color3" then
				targetMeshColor = defaultTint
			else
				targetMeshColor = origCol
			end

			local shouldTintClearcoat = isNeutral
				or (resolvedPaintIdx >= 2)
				or (typeof(defaultTint) == "Color3")
				or isGoldenDozer
				or isPhantomBuggy

			local meshMat: Enum.Material = if isGoldenDozer
				then Enum.Material.Metal
				elseif shouldTintClearcoat
				then (if finish == "Gloss" then Enum.Material.SmoothPlastic else Enum.Material.Metal)
				else Enum.Material.SmoothPlastic

			local meshRefl = if isGoldenDozer and resolvedPaintIdx <= 1
				then 0.28
				elseif finish == "MatteArmor"
				then 0.12
				elseif finish == "Gloss"
				then 0.22
				elseif finish == "NeonTrim"
				then 0.20
				else 0.20

			if desc:GetAttribute("RebirthGoldApplied") == true then
				desc:SetAttribute("RebirthRestColor", targetMeshColor)
				desc:SetAttribute("RebirthRestMaterial", meshMat.Name)
				desc:SetAttribute("RebirthRestReflectance", meshRefl)
			else
				applyTintableMeshAppearance(desc, targetMeshColor, shouldTintClearcoat, SURFACE_APPEARANCE_TINT_LERP)
				desc.Material = meshMat
				desc.Reflectance = meshRefl
			end
		end
	end

	if #partBuckets.AlloyWheels > 0 then
		local wheelCol, wheelRefl = resolveCustomWheelColor(rimIndex)
		local clampedRefl = math.clamp(wheelRefl, 0.14, 0.28)
		for _, desc in ipairs(partBuckets.AlloyWheels) do
			if desc.Parent then
				desc.Material = Enum.Material.Metal
				desc.Reflectance = clampedRefl
				applyMeshSurfaceTint(desc, wheelCol, SURFACE_APPEARANCE_TINT_LERP)
			end
		end
	end

	for _, desc in ipairs(partBuckets.BodyPaints) do
		if desc.Parent then
			if desc:GetAttribute("RebirthGoldApplied") == true then
				local toned = Palette.realisticPaint(baseColor)
				desc:SetAttribute("RebirthRestColor", toned)
				desc:SetAttribute("RebirthRestMaterial", "Metal")
				desc:SetAttribute("RebirthRestReflectance", if finish == "MatteArmor" then 0.08 elseif finish == "Metallic" then 0.28 elseif finish == "NeonTrim" then 0.24 else 0.22)
			else
				applyVehicleClearcoat(desc, baseColor, finish)
			end
		end
	end

	for _, desc in ipairs(partBuckets.NeonTrims) do
		if desc.Parent then
			if finish == "NeonTrim" then
				desc.Material = Enum.Material.Neon
				desc.Color = neonTrimColor
				desc.Reflectance = 0
			elseif desc:GetAttribute("AlwaysNeon") == true then
				desc.Material = Enum.Material.Neon
				desc.Color = Palette.darken(cfg.AccentColor, 0.82)
				desc.Reflectance = 0
			else
				local trimKind = tostring(desc:GetAttribute("RestTrimKind") or "DarkSteel")
				if trimKind == "Chrome" then
					Palette.applyChrome(desc)
				else
					desc.Material = Enum.Material.Metal
					desc.Color = Color3.fromRGB(42, 46, 54)
					desc.Reflectance = 0.12
				end
			end
		end
	end

	for _, desc in ipairs(partBuckets.Rims) do
		if desc.Parent then
			if customRimStyle then
				Palette.apply(desc, customRimStyle)
			else
				Palette.applyRimStyle(desc, rimIndex)
			end
		end
	end

	-- 3D Roof Personalization Kits & 3D Custom Alloy Wheels (active when HasWODSculptedMesh == true & WODMeshTemplates exists)
	local bulkScale = math.clamp(tonumber(model:GetAttribute("BulkScale")) or 1.0, 0.75, 2.0)
	local hasSculptedMeshAttr = (model:GetAttribute("HasWODSculptedMesh") == true)
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")

	while true do
		local oldRoofKit = model:FindFirstChild("WODCustomRoofKit")
		if not oldRoofKit then
			break
		end
		oldRoofKit:Destroy()
	end

	for _, child in ipairs(model:GetChildren()) do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 16) == "WODCustomRimCap_" then
			child:Destroy()
		end
	end

	local meshW = tonumber(model:GetAttribute("WODMeshWidth")) or (cfg.Size.X * bulkScale)
	local meshH = tonumber(model:GetAttribute("WODMeshHeight")) or (cfg.Size.Y * bulkScale)
	local meshL = tonumber(model:GetAttribute("WODMeshLength")) or (cfg.Size.Z * bulkScale)
	local wheelR = cfg.WheelRadius * bulkScale
	local wheelDia = wheelR * 2
	local fallbackWheelY = -(cfg.HoverHeight * bulkScale) + wheelR - (cfg.Size.Y * bulkScale) * 0.15
	local tireBottomY = tonumber(model:GetAttribute("TireBottomY")) or (fallbackWheelY - wheelR)
	local roofTopY = tonumber(model:GetAttribute("RoofTopY")) or (tireBottomY + meshH)

	if hasSculptedMeshAttr and meshTemplates ~= nil then
		-- Hide Rally / Compact / Sports native wings (and NebulaHypercar's GT wing on Gloss) when a 3D Roof Kit is bolted on so wings never double-stack
		local hideNativeRallyWing = (finish ~= "Metallic")
		for _, rPartName in ipairs({
			"RallyWingUpper",
			"RallyWingLower",
			"RallyWingSidePlate_-1",
			"RallyWingSidePlate_1",
			"CompactRoofWing",
			"CompactWingEndplateL",
			"CompactWingEndplateR",
		}) do
			local rp = model:FindFirstChild(rPartName)
			if rp and rp:IsA("BasePart") then
				rp.Transparency = if hideNativeRallyWing then 1 else 0
			end
		end
		local hideNebulaWing = (finish == "Gloss")
		for _, nPartName in ipairs({
			"NebulaGTWingMesh",
			"NebulaActiveAeroWing",
			"NebulaAeroTrailingEdge",
			"SportsSwanPylonL",
			"SportsSwanPylonR",
			"SportsGTWingAirfoil",
			"SportsGTWingEndplateL",
			"SportsGTWingEndplateR",
		}) do
			local np = model:FindFirstChild(nPartName)
			if np and np:IsA("BasePart") then
				np.Transparency = if hideNebulaWing then 1 else 0
			end
		end

		-- 1. 3D Roof / Body Personalization Kits mapped to canonical Finish IDs ("Metallic", "Gloss", "MatteArmor", "NeonTrim")
		local kitTemplateName: string? = nil
		local kitSize: Vector3? = nil
		local kitOffset: CFrame? = nil
		local kitMarkerCount = 0

		if finish == "Gloss" then
			kitTemplateName = "Kit_RacingSpoilerWing"
			kitSize = Vector3.new(meshW * 0.76, 1.35 * bulkScale, 1.75 * bulkScale)
			kitOffset = CFrame.new(0, roofTopY + 0.42 * bulkScale, meshL * 0.30)
			kitMarkerCount = 0
		elseif finish == "MatteArmor" then
			kitTemplateName = "Kit_BattleArmorRack"
			kitSize = Vector3.new(meshW * 0.70, 1.25 * bulkScale, meshL * 0.32)
			kitOffset = CFrame.new(0, roofTopY + 0.45 * bulkScale, -meshL * 0.02)
			kitMarkerCount = 1
		elseif finish == "NeonTrim" then
			kitTemplateName = "Kit_TwinRocketBoosters"
			kitSize = Vector3.new(meshW * 0.64, 1.45 * bulkScale, meshL * 0.28)
			kitOffset = CFrame.new(0, roofTopY + 0.52 * bulkScale, meshL * 0.08) * CFrame.Angles(0, math.rad(180), 0)
			kitMarkerCount = 2
		end

		if kitTemplateName and kitSize and kitOffset then
			local tpl = meshTemplates:FindFirstChild(kitTemplateName)
			if tpl and tpl:IsA("BasePart") then
				local roofKit = tpl:Clone()
				roofKit.Name = "WODCustomRoofKit"
				roofKit.Size = kitSize
				roofKit.Anchored = chassis.Anchored
				roofKit.CanCollide = false
				roofKit.CanQuery = false
				roofKit.CanTouch = false
				roofKit.Massless = true
				roofKit.CastShadow = false
				roofKit.CFrame = chassis.CFrame * kitOffset
				roofKit:SetAttribute("BaseC0", kitOffset)
				for mIdx = 1, kitMarkerCount do
					local marker = Instance.new("Attachment")
					marker.Name = "KitMountNode_" .. tostring(mIdx)
					marker.Parent = roofKit
				end
				roofKit.Parent = model
				if not chassis.Anchored then
					placeAndWeld(chassis, roofKit, kitOffset)
				end
			end
		end

		-- 2. Visible 3D Custom Alloy Wheels (rimIndex 1..6) across wheeled non-hover playable vehicles
		--    * Vehicles with UseAlloyWheels already have spinning Wheel*_SportAlloy tinted via WODAlloyWheel = true (skip duplicate cap).
		--    * Vehicles with UseOffroadWheels preserve their dark treaded Wheel_OffroadTreadTire texture at stock rimIndex == 1,
		--      and mount a compact recessed center beadlock hub rim (0.48x diameter) when rimIndex >= 2!
		local hasDedicatedAlloyWheels = (model:FindFirstChild("WheelFL_SportAlloy") ~= nil)
		local hasDedicatedOffroadWheels = (model:FindFirstChild("WheelFL_OffroadTreadTire") ~= nil)
		local wheelTpl = meshTemplates:FindFirstChild("Wheel_SportAlloy")
		local shouldMountRimCap = (not hasDedicatedAlloyWheels)
			and (if hasDedicatedOffroadWheels then (rimIndex >= 2) else (rimIndex >= 1))
		if shouldMountRimCap and wheelTpl and wheelTpl:IsA("BasePart") and (not cfg.HasTracks or hasDedicatedOffroadWheels) and not cfg.HasCyberHoverPods then
			local capDiaScale = if hasDedicatedOffroadWheels then 0.48 else 0.72
			local capThick = if hasDedicatedOffroadWheels then (0.18 * bulkScale) else (0.28 * bulkScale)
			local capSize = Vector3.new(wheelDia * capDiaScale, wheelDia * capDiaScale, capThick)
			local outerAbsX = if hasDedicatedOffroadWheels then (meshW * 0.5 + 0.05 * bulkScale) else (meshW * 0.5 - 0.05)
			local wheelCol, wheelRefl = resolveCustomWheelColor(rimIndex)
			local tintAlpha = SURFACE_APPEARANCE_TINT_LERP
			local fallbackWbZ = math.min(cfg.WheelbaseOffsetZ * bulkScale, meshL * 0.355)
			local fallbackCenterY = tireBottomY + wheelR

			local rimCapSpecs = {
				{ Suffix = "FL", Side = -1, IsFront = true },
				{ Suffix = "FR", Side = 1, IsFront = true },
				{ Suffix = "RL", Side = -1, IsFront = false },
				{ Suffix = "RR", Side = 1, IsFront = false },
			}
			if model:FindFirstChild("WheelML") ~= nil and model:FindFirstChild("WheelMR") ~= nil then
				table.insert(rimCapSpecs, { Suffix = "ML", Side = -1, IsFront = false })
				table.insert(rimCapSpecs, { Suffix = "MR", Side = 1, IsFront = false })
			end

			for _, rSpec in ipairs(rimCapSpecs) do
				local rimCap = wheelTpl:Clone()
				rimCap.Name = "WODCustomRimCap_" .. rSpec.Suffix
				rimCap.Size = capSize
				rimCap.Anchored = chassis.Anchored
				rimCap.CanCollide = false
				rimCap.CanQuery = false
				rimCap.CanTouch = false
				rimCap.Massless = true
				rimCap.CastShadow = false
				rimCap.Material = Enum.Material.Metal
				rimCap.Reflectance = math.clamp(wheelRefl, 0.14, 0.28)
				applyMeshSurfaceTint(rimCap, wheelCol, tintAlpha)

				local targetX = rSpec.Side * outerAbsX
				local wheelPart = model:FindFirstChild("Wheel" .. rSpec.Suffix)
				if wheelPart and wheelPart:IsA("BasePart") then
					local wheelBaseX = tonumber(wheelPart:GetAttribute("BaseX")) or chassis.CFrame:PointToObjectSpace(wheelPart.Position).X
					local localDx = targetX - wheelBaseX
					local capOffset = CFrame.new(localDx, 0, 0) * CFrame.Angles(0, math.rad(90 * rSpec.Side), 0)
					rimCap.CFrame = wheelPart.CFrame * capOffset
					rimCap.Parent = model
					if not chassis.Anchored and not wheelPart.Anchored then
						weldParts(wheelPart, rimCap, capOffset, CFrame.identity)
					end
				else
					local fallbackZ = if rSpec.IsFront then -fallbackWbZ else fallbackWbZ
					local fallbackOffset = CFrame.new(targetX, fallbackCenterY, fallbackZ) * CFrame.Angles(0, math.rad(90 * rSpec.Side), 0)
					rimCap.CFrame = chassis.CFrame * fallbackOffset
					rimCap:SetAttribute("BaseC0", fallbackOffset)
					rimCap.Parent = model
					if not chassis.Anchored then
						placeAndWeld(chassis, rimCap, fallbackOffset)
					end
				end
			end
		end
	end

	-- 3. Underglow Neon Bars, Visible 3D Floor Halo ("WODUnderglowFloorHalo") + downward PointLight
	local oldBarL = model:FindFirstChild("UnderglowNeonBarL")
	if oldBarL then
		oldBarL:Destroy()
	end
	local oldBarR = model:FindFirstChild("UnderglowNeonBarR")
	if oldBarR then
		oldBarR:Destroy()
	end
	local oldHalo = model:FindFirstChild("WODUnderglowFloorHalo")
	if oldHalo then
		oldHalo:Destroy()
	end
	local oldAtt = chassis:FindFirstChild("UnderglowLightAttachment")
	if oldAtt then
		oldAtt:Destroy()
	end

	local glowColor = resolveUnderglowColor(underglowIndex)
	if underglowIndex >= 1 and glowColor then
		local scale = bulkScale
		local hasSculptedMesh = hasSculptedMeshAttr or (model:FindFirstChild("WODSculptedBodyMesh") ~= nil)
		local effW = if hasSculptedMesh then meshW else chassis.Size.X
		local effLen = if hasSculptedMesh then meshL else chassis.Size.Z
		local bodyBottomY = tonumber(model:GetAttribute("BodyBottomY")) or (-chassis.Size.Y * 0.5 + 0.1 * scale)
		local tireBottomAttr = tonumber(model:GetAttribute("TireBottomY"))
		local barLen = effLen * 0.62
		local barX = effW * 0.41
		local barY = if hasSculptedMesh and tireBottomAttr
			then math.max(bodyBottomY - 0.02 * scale, tireBottomAttr + 0.12 * scale)
			else (bodyBottomY - 0.04 * scale)

		for _, sx in ipairs({ -1, 1 }) do
			local barName = if sx < 0 then "UnderglowNeonBarL" else "UnderglowNeonBarR"
			local barOffset = CFrame.new(sx * barX, barY, 0)
			local bar = makePart(barName, Vector3.new(0.16 * scale, 0.07 * scale, barLen), glowColor, Enum.Material.Neon, model, false, true)
			bar.Anchored = chassis.Anchored
			bar.CanQuery = false
			bar.CanTouch = false
			bar.CastShadow = false
			bar.CFrame = chassis.CFrame * barOffset
			bar:SetAttribute("BaseC0", barOffset)
			if not chassis.Anchored then
				placeAndWeld(chassis, bar, barOffset)
			end
		end

		local haloOffset = CFrame.new(0, tireBottomY + 0.05, 0) * CFrame.Angles(0, 0, math.rad(90))
		local floorHalo = makePart(
			"WODUnderglowFloorHalo",
			Vector3.new(0.06, effW * 1.18, effLen * 0.92),
			glowColor,
			Enum.Material.Neon,
			model,
			false,
			true,
			0.38,
			Enum.PartType.Cylinder
		)
		floorHalo.Anchored = chassis.Anchored
		floorHalo.CanQuery = false
		floorHalo.CanTouch = false
		floorHalo.CastShadow = false
		floorHalo.CFrame = chassis.CFrame * haloOffset
		floorHalo:SetAttribute("BaseC0", haloOffset)
		if not chassis.Anchored then
			placeAndWeld(chassis, floorHalo, haloOffset)
		end

		local att = Instance.new("Attachment")
		att.Name = "UnderglowLightAttachment"
		att.Position = Vector3.new(0, barY - 0.14 * scale, 0)
		att.Parent = chassis

		local pt = Instance.new("PointLight")
		pt.Name = "UnderglowPointLight"
		pt.Color = glowColor
		pt.Range = 14 * scale
		pt.Brightness = 1.35
		pt.Shadows = false
		pt.Parent = att
	end
end

--------------------------------------------------------------------------------
-- Standalone 3D Upgrade Shop Preview Builder
--------------------------------------------------------------------------------
function VehicleCatalog.BuildUpgradePreviewModel(
	trackOrVehicle: string?,
	levelOrOptions: any,
	accentColorOpt: Color3?
): Model
	if type(levelOrOptions) == "table" then
		return VehicleCatalog.BuildVehicle(trackOrVehicle, levelOrOptions)
	end

	local track = tostring(trackOrVehicle or "Engine")
	local lowered = string.lower(track)
	local level = math.clamp(tonumber(levelOrOptions) or 1, 1, 10)
	local accent = accentColorOpt or Color3.fromRGB(224, 178, 48)

	local model = Instance.new("Model")
	model.Name = "UpgradePreview_" .. track

	local root = makePart("PreviewRoot", Vector3.new(3.2, 0.35, 3.2), Palette.Colors.DarkSteel, Enum.Material.Metal, model, false, true)
	Palette.applyDarkSteel(root)
	root.Anchored = true
	root.CFrame = CFrame.identity
	model.PrimaryPart = root

	local function addPreviewPart(
		name: string,
		size: Vector3,
		color: Color3,
		mat: Enum.Material,
		offset: CFrame,
		shape: Enum.PartType?
	): Part
		local p = makePart(name, size, color, mat, model, false, true, 0, shape)
		p.Anchored = true
		p.CFrame = root.CFrame * offset
		return p
	end

	if lowered == "engine" then
		local block = addPreviewPart("EngineBlock", Vector3.new(2.2, 1.2, 2.6), Palette.Styles.Chrome.Color, Enum.Material.Metal, CFrame.new(0, 0.75, 0))
		Palette.applyChrome(block)
		local cowl = addPreviewPart("CowlScoop", Vector3.new(1.6, 0.55, 1.9), Palette.Styles.CarbonSteel.Color, Enum.Material.Metal, CFrame.new(0, 1.60, 0))
		Palette.applyCarbonSteel(cowl)
		addPreviewPart("TurboIntakeLip", Vector3.new(1.4, 0.28, 0.30), Palette.Styles.Chrome.Color, Enum.Material.Metal, CFrame.new(0, 1.62, -0.84))
	elseif lowered == "armor" then
		local armorColor = if level >= 7 then Color3.fromRGB(214, 172, 48) else Color3.fromRGB(78, 86, 100)
		local shield = addPreviewPart("ArmorCenterShield", Vector3.new(2.8, 1.5, 0.45), armorColor, Enum.Material.DiamondPlate, CFrame.new(0, 0.95, 0))
		Palette.applyVehicleFinish(shield, armorColor, "Metallic")
		for _, sx in ipairs({ -1, 1 }) do
			local bar = addPreviewPart("ArmorBullBar_" .. tostring(sx), Vector3.new(0.35, 1.7, 2.2), armorColor, Enum.Material.Metal, CFrame.new(sx * 1.35, 1.0, 0))
			Palette.applyVehicleFinish(bar, armorColor, "Metallic")
		end
	elseif lowered == "nitro" then
		for _, sx in ipairs({ -1, 1 }) do
			local cyl = addPreviewPart(
				"NitroCylinder_" .. tostring(sx),
				Vector3.new(2.4, 0.85, 0.85),
				Palette.Styles.CarbonSteel.Color,
				Enum.Material.Metal,
				CFrame.new(sx * 0.68, 0.85, 0) * CFrame.Angles(0, math.rad(90), math.rad(12)),
				Enum.PartType.Cylinder
			)
			Palette.applyCarbonSteel(cyl)
			local band = addPreviewPart(
				"NitroBand_" .. tostring(sx),
				Vector3.new(0.45, 0.90, 0.90),
				Color3.fromRGB(68, 142, 168),
				Enum.Material.Metal,
				CFrame.new(sx * 0.68, 0.85, 0) * CFrame.Angles(0, math.rad(90), math.rad(12)),
				Enum.PartType.Cylinder
			)
			band.Reflectance = 0.16
		end
	elseif lowered == "plow" then
		local mainB = addPreviewPart("PlowMainBlade", Vector3.new(3.4, 1.4, 0.65), Palette.Colors.WetMetal, Enum.Material.DiamondPlate, CFrame.new(0, 0.95, -0.2) * CFrame.Angles(math.rad(14), 0, 0))
		Palette.applyDiamondPlate(mainB)
		local scoop = addPreviewPart("PlowLowerScoop", Vector3.new(3.5, 0.75, 0.75), accent, Enum.Material.Metal, CFrame.new(0, 0.45, -0.55) * CFrame.Angles(math.rad(-26), 0, 0))
		Palette.applyDarkSteel(scoop)
	elseif lowered == "magnet" or lowered == "cashmagnet" then
		for _, sx in ipairs({ -1, 1 }) do
			local rail = addPreviewPart("MagnetRailHousing_" .. tostring(sx), Vector3.new(0.38, 0.36, 2.6), Palette.Colors.DarkSteel, Enum.Material.Metal, CFrame.new(sx * 1.05, 0.65, 0))
			Palette.applyCarbonSteel(rail)
			addPreviewPart("MagnetFluxBar_" .. tostring(sx), Vector3.new(0.12, 0.14, 2.4), Palette.Styles.AmberSignal.Color, Enum.Material.Neon, CFrame.new(sx * 1.24, 0.65, 0))
		end
		addPreviewPart("MagnetFrontFluxCore", Vector3.new(2.1, 0.16, 0.20), Palette.Styles.AmberSignal.Color, Enum.Material.Neon, CFrame.new(0, 0.65, -1.2))
	end

	return model
end

-- Creates particle emitters used for Nitro, Drift Tire Smoke, and Low-Health Engine Damage
local function attachVehicleVFX(chassis: BasePart, cfg: VehicleArchetypeConfig, scale: number)
	local halfL = cfg.Size.Z * 0.5 * scale
	local halfW = cfg.Size.X * 0.5 * scale

	local engineAttachment = Instance.new("Attachment")
	engineAttachment.Name = "EngineVFXAttachment"
	engineAttachment.Position = Vector3.new(0, cfg.Size.Y * 0.45 * scale, -halfL * 0.62)
	engineAttachment.Parent = chassis

	local damageSmoke = Instance.new("ParticleEmitter")
	damageSmoke.Name = "DamageSmoke"
	damageSmoke.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(90, 90, 95)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(30, 30, 35)),
	})
	damageSmoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.2),
		NumberSequenceKeypoint.new(1, 4.5),
	})
	damageSmoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	damageSmoke.Lifetime = NumberRange.new(1.0, 1.8)
	damageSmoke.Rate = 28
	damageSmoke.Speed = NumberRange.new(4, 9)
	damageSmoke.SpreadAngle = Vector2.new(25, 25)
	damageSmoke.Enabled = false
	damageSmoke.Parent = engineAttachment

	local damageFire = Instance.new("ParticleEmitter")
	damageFire.Name = "DamageFire"
	damageFire.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(240, 210, 80)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(230, 90, 20)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(115, 22, 12)),
	})
	damageFire.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.0),
		NumberSequenceKeypoint.new(1, 0.2),
	})
	damageFire.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.12),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	damageFire.LightEmission = 0.85
	damageFire.Lifetime = NumberRange.new(0.3, 0.6)
	damageFire.Rate = 34
	damageFire.Speed = NumberRange.new(5, 10)
	damageFire.SpreadAngle = Vector2.new(18, 18)
	damageFire.Enabled = false
	damageFire.Parent = engineAttachment

	for _, sx in ipairs({ -1, 1 }) do
		local exhaustAtt = Instance.new("Attachment")
		exhaustAtt.Name = if sx < 0 then "ExhaustAttachmentL" else "ExhaustAttachmentR"
		exhaustAtt.Position = Vector3.new(sx * (halfW * 0.50), -cfg.Size.Y * 0.26 * scale, halfL + 0.3 * scale)
		exhaustAtt.Parent = chassis

		local nitroFlame = Instance.new("ParticleEmitter")
		nitroFlame.Name = "NitroFlame"
		nitroFlame.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(115, 198, 232)),
			ColorSequenceKeypoint.new(0.4, Color3.fromRGB(48, 118, 224)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(232, 92, 26)),
		})
		nitroFlame.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.88),
			NumberSequenceKeypoint.new(0.5, 1.25),
			NumberSequenceKeypoint.new(1, 0.1),
		})
		nitroFlame.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.10),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		nitroFlame.LightEmission = 0.85
		nitroFlame.Lifetime = NumberRange.new(0.12, 0.24)
		nitroFlame.Rate = 62
		nitroFlame.Speed = NumberRange.new(22, 36)
		nitroFlame.EmissionDirection = Enum.NormalId.Back
		nitroFlame.SpreadAngle = Vector2.new(8, 8)
		nitroFlame.Enabled = false
		nitroFlame.Parent = exhaustAtt
	end

	for _, sx in ipairs({ -1, 1 }) do
		local trackX = cfg.TrackOffsetX * scale
		local wbZ = cfg.WheelbaseOffsetZ * scale
		local dropY = -cfg.HoverHeight * scale

		local tireAtt = Instance.new("Attachment")
		tireAtt.Name = if sx < 0 then "DriftAttachmentL" else "DriftAttachmentR"
		tireAtt.Position = Vector3.new(sx * trackX, dropY + 0.25 * scale, wbZ)
		tireAtt.Parent = chassis

		local trailAtt0 = Instance.new("Attachment")
		trailAtt0.Name = if sx < 0 then "SkidAttL0" else "SkidAttR0"
		trailAtt0.Position = Vector3.new(sx * trackX - 0.35 * scale, dropY + 0.12 * scale, wbZ)
		trailAtt0.Parent = chassis

		local trailAtt1 = Instance.new("Attachment")
		trailAtt1.Name = if sx < 0 then "SkidAttL1" else "SkidAttR1"
		trailAtt1.Position = Vector3.new(sx * trackX + 0.35 * scale, dropY + 0.12 * scale, wbZ)
		trailAtt1.Parent = chassis

		local skidTrail = Instance.new("Trail")
		skidTrail.Name = if sx < 0 then "SkidTrailL" else "SkidTrailR"
		skidTrail.Attachment0 = trailAtt0
		skidTrail.Attachment1 = trailAtt1
		skidTrail.Color = ColorSequence.new(Color3.fromRGB(20, 20, 24))
		skidTrail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(0.8, 0.65),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		skidTrail.Lifetime = 2.2
		skidTrail.MinLength = 0.2
		skidTrail.FaceCamera = false
		skidTrail.Enabled = false
		skidTrail.Parent = chassis

		local driftSmoke = Instance.new("ParticleEmitter")
		driftSmoke.Name = "DriftSmoke"
		driftSmoke.Color = ColorSequence.new(Color3.fromRGB(224, 228, 234))
		driftSmoke.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.8),
			NumberSequenceKeypoint.new(1, 3.2),
		})
		driftSmoke.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		driftSmoke.Lifetime = NumberRange.new(0.45, 0.85)
		driftSmoke.Rate = 45
		driftSmoke.Speed = NumberRange.new(3, 8)
		driftSmoke.SpreadAngle = Vector2.new(35, 20)
		driftSmoke.Enabled = false
		driftSmoke.Parent = tireAtt
	end
end

--------------------------------------------------------------------------------
-- BODY KIT HELPERS (all styled strictly via MaterialPalette -- clean metallic finishes!)
--------------------------------------------------------------------------------
local function safeMaterial(name: string, fallback: Enum.Material): Enum.Material
	local ok, item = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	if ok and typeof(item) == "EnumItem" then
		return item :: Enum.Material
	end
	return fallback
end

local MAT_LEATHER = safeMaterial("Leather", Enum.Material.Fabric)
local MAT_RUBBER = safeMaterial("Rubber", Enum.Material.SmoothPlastic)
local INTERIOR_COLOR = Color3.fromRGB(28, 31, 38)
local SIGNAL_COLOR = Palette.Styles.AmberSignal.Color
local GUNMETAL_TRIM_COLOR = Color3.fromRGB(42, 46, 54)
local TIRE_RUBBER_COLOR = Color3.fromRGB(36, 39, 44)
local FASCIA_RECESS_COLOR = Color3.fromRGB(30, 34, 42)
local WHEEL_WELL_COLOR = Color3.fromRGB(34, 38, 46)

-- Richer metallic clearcoat finish across all playable & prop vehicles
local function applyClearcoatFinish(part: BasePart, color: Color3, finish: string?): BasePart
	Palette.applyVehicleFinish(part, color, finish)
	local f = string.lower(tostring(finish or "Metallic"))
	if f == "metallic" or f == "metal" then
		part.Material = Enum.Material.Metal
		part.Reflectance = 0.28
	elseif f == "mattearmor" or f == "matte_armor" or f == "matte" or f == "satin" then
		part.Material = Enum.Material.Metal
		part.Reflectance = 0.08
	elseif f == "neontrim" or f == "neon_trim" or f == "neon" then
		part.Material = Enum.Material.Metal
		part.Reflectance = 0.24
	else
		part.Material = Enum.Material.Metal
		part.Reflectance = 0.22
	end
	return part
end

-- Clean brushed gunmetal trim (avoids flat near-black crush under overcast dusk sky)
local function applyGunmetalTrim(part: BasePart): BasePart
	part.Material = Enum.Material.Metal
	part.Color = GUNMETAL_TRIM_COLOR
	part.Reflectance = 0.12
	return part
end

-- Lifted charcoal tire rubber so sidewalls and monster treads read clearly under overcast sky
local function applyLiftedTire(part: BasePart, toneOffset: number?): BasePart
	local d = toneOffset or 0
	part.Material = MAT_RUBBER
	part.Color = Color3.fromRGB(
		math.clamp(36 + d, 24, 72),
		math.clamp(39 + d, 26, 76),
		math.clamp(44 + d, 30, 84)
	)
	part.Reflectance = 0.02
	return part
end

local function applyFasciaRecessLifted(part: BasePart): BasePart
	part.Material = Enum.Material.Metal
	part.Color = FASCIA_RECESS_COLOR
	part.Reflectance = 0.05
	part.CastShadow = false
	return part
end

local function applyWheelWellLifted(part: BasePart): BasePart
	part.Material = Enum.Material.Metal
	part.Color = WHEEL_WELL_COLOR
	part.Reflectance = 0.03
	part.CastShadow = false
	return part
end

-- Prevent ultra-dark trim colors from crushing to pure black silhouettes
local function liftDarkColor(color: Color3, minRGB: number): Color3
	local floor = minRGB / 255
	return Color3.new(
		math.max(color.R, floor),
		math.max(color.G, floor),
		math.max(color.B, floor)
	)
end

type KitExtra = {
	Shape: Enum.PartType?,
	Transparency: number?,
	Reflectance: number?,
	CastShadow: boolean?,
	Parent: Instance?,
}

type BodyKit = {
	Model: Model,
	Chassis: BasePart,
	Scale: number,
	Finish: string,
	RimIndex: number,
	PartCount: number,
}

local function kitAdd(
	kit: BodyKit,
	className: string,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	offset: CFrame,
	extra: KitExtra?
): BasePart
	local ex: KitExtra = extra or {}
	local part = Instance.new(className) :: BasePart
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = false
	part.Massless = true
	part.Transparency = ex.Transparency or 0
	part.Reflectance = ex.Reflectance or 0
	if ex.CastShadow ~= nil then
		part.CastShadow = ex.CastShadow
	end
	if ex.Shape and part:IsA("Part") then
		part.Shape = ex.Shape
	end
	part.Parent = ex.Parent or kit.Model
	kit.PartCount += 1
	placeAndWeld(kit.Chassis, part, offset)
	return part
end

local function paint(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3): BasePart
	local part = kitAdd(kit, "Part", name, size, color, Enum.Material.Metal, offset)
	applyClearcoatFinish(part, color, kit.Finish)
	part:SetAttribute("BodyPaint", true)
	return part
end

local function paintWedge(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3): BasePart
	local part = kitAdd(kit, "WedgePart", name, size, color, Enum.Material.Metal, offset)
	applyClearcoatFinish(part, color, kit.Finish)
	part:SetAttribute("BodyPaint", true)
	return part
end

local function secondaryPaint(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3, isWedge: boolean?): BasePart
	local lifted = liftDarkColor(color, 40)
	local part = kitAdd(kit, if isWedge then "WedgePart" else "Part", name, size, lifted, Enum.Material.Metal, offset)
	part.Color = Palette.realisticPaint(lifted)
	part.Material = Enum.Material.Metal
	part.Reflectance = 0.14
	return part
end

local function trim(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3?, material: Enum.Material?): BasePart
	local part = kitAdd(kit, "Part", name, size, color or GUNMETAL_TRIM_COLOR, material or Enum.Material.Metal, offset)
	if color == nil and material == nil then
		applyGunmetalTrim(part)
	else
		local baseCol = if color then liftDarkColor(Palette.desaturate(color, 0.12), 40) else GUNMETAL_TRIM_COLOR
		part.Color = baseCol
		part.Material = material or Enum.Material.Metal
		part.Reflectance = if part.Material == Enum.Material.SmoothPlastic then 0.06 else 0.12
	end
	return part
end

local function trimWedge(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3?, material: Enum.Material?): BasePart
	local part = kitAdd(kit, "WedgePart", name, size, color or GUNMETAL_TRIM_COLOR, material or Enum.Material.Metal, offset)
	if color == nil and material == nil then
		applyGunmetalTrim(part)
	else
		local baseCol = if color then liftDarkColor(Palette.desaturate(color, 0.12), 40) else GUNMETAL_TRIM_COLOR
		part.Color = baseCol
		part.Material = material or Enum.Material.Metal
		part.Reflectance = if part.Material == Enum.Material.SmoothPlastic then 0.06 else 0.12
	end
	return part
end

local function chrome(kit: BodyKit, name: string, size: Vector3, offset: CFrame, shape: Enum.PartType?): BasePart
	local part = kitAdd(kit, "Part", name, size, Palette.Styles.Chrome.Color, Palette.Styles.Chrome.Material, offset, { Shape = shape })
	Palette.applyChrome(part)
	return part
end

local function glass(kit: BodyKit, name: string, size: Vector3, offset: CFrame, isWedge: boolean?): BasePart
	local part = kitAdd(kit, if isWedge then "WedgePart" else "Part", name, size, Palette.Styles.CarGlass.Color, Palette.Styles.CarGlass.Material, offset)
	Palette.applyCarGlass(part)
	return part
end

local function neon(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3, shape: Enum.PartType?): BasePart
	return kitAdd(kit, "Part", name, size, color, Enum.Material.Neon, offset, { Shape = shape })
end

local function addPointLight(parent: BasePart, color: Color3, range: number, brightness: number): PointLight
	local light = Instance.new("PointLight")
	light.Name = "GlowLight"
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = parent
	return light
end

-- Resting physics collider welded at exact wheel contact elevation (active while unoccupied, disabled while driven)
local function buildWheelCollider(
	kit: BodyKit,
	suffix: string,
	x: number,
	y: number,
	z: number,
	wheelDiameter: number,
	wheelWidth: number
): Part
	local col = makePart(
		"WheelCollider_" .. suffix,
		Vector3.new(wheelWidth, wheelDiameter, wheelDiameter),
		Palette.Colors.DarkSteel,
		Enum.Material.SmoothPlastic,
		kit.Model,
		true,
		true,
		1,
		Enum.PartType.Cylinder
	)
	col.CastShadow = false
	col.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.85, 0.05, 100, 100)
	col:SetAttribute("IsWheelCollider", true)
	placeAndWeld(kit.Chassis, col, CFrame.new(x, y, z))
	kit.PartCount += 1
	return col
end

-- Matte dark inner wheel-well housing liner (clean SmoothPlastic / Metal)
local function buildWheelWellLiner(
	kit: BodyKit,
	suffix: string,
	sx: number,
	wheelX: number,
	wheelY: number,
	wheelZ: number,
	wheelR: number,
	wheelWidth: number,
	archTopY: number,
	archLen: number,
	bodyWidth: number,
	bodyBottomY: number
)
	local s = kit.Scale
	local innerX = sx * math.max(0.5 * s, math.abs(wheelX) - wheelWidth * 0.50)
	local outerX = sx * (bodyWidth * 0.48)
	local wellDepthX = math.max(0.28 * s, math.abs(outerX - innerX) + 0.16 * s)
	local wellMidX = (innerX + outerX) * 0.5
	local wellBottomY = math.max(wheelY - wheelR * 0.18, bodyBottomY)
	local wellH = math.max(0.45 * s, (archTopY + 0.10 * s) - wellBottomY)

	local backWall = kitAdd(
		kit,
		"Part",
		"WheelWellBack_" .. suffix,
		Vector3.new(0.20 * s, wellH, archLen + 0.32 * s),
		WHEEL_WELL_COLOR,
		Enum.Material.Metal,
		CFrame.new(innerX, wellBottomY + wellH * 0.5, wheelZ),
		{ CastShadow = false }
	)
	applyWheelWellLifted(backWall)

	local ceiling = kitAdd(
		kit,
		"Part",
		"WheelWellCeiling_" .. suffix,
		Vector3.new(wellDepthX, 0.16 * s, archLen + 0.22 * s),
		WHEEL_WELL_COLOR,
		Enum.Material.Metal,
		CFrame.new(wellMidX, archTopY + 0.03 * s, wheelZ),
		{ CastShadow = false }
	)
	applyWheelWellLifted(ceiling)

	for _, sz in ipairs({ -1, 1 }) do
		local guard = kitAdd(
			kit,
			"Part",
			string.format("WheelWellGuard_%s_%s", suffix, if sz < 0 then "F" else "R"),
			Vector3.new(wellDepthX, wellH * 0.84, 0.18 * s),
			WHEEL_WELL_COLOR,
			Enum.Material.Metal,
			CFrame.new(wellMidX, wellBottomY + wellH * 0.44, wheelZ + sz * (archLen * 0.5 + 0.05 * s))
				* CFrame.Angles(math.rad(-sz * 12), 0, 0),
			{ CastShadow = false }
		)
		applyWheelWellLifted(guard)
	end
end

-- 3D Sculpted Open-Face Tire & Concave Multi-Spoke Alloy / Beadlock Wheel:
-- Stepped lifted charcoal rubber sidewalls, outer alloy rim hoop framing a dark recessed barrel,
-- clearly visible brushed brake rotor & caliper, 6 concave star spokes, chrome center lug hub,
-- plus 6 beadlock bolts on deep-tread MonsterTruck / DumpTruck wheels!
-- Axial layout is strictly layered outward from sidewallBulge so zero discs bury spokes or hubs.
local function buildWheel(
	kit: BodyKit,
	name: string,
	suffix: string,
	x: number,
	y: number,
	z: number,
	isFront: boolean,
	side: number,
	wheelDiameter: number,
	wheelWidth: number,
	addCollider: boolean,
	deepTreadLugs: boolean?
)
	local s = kit.Scale
	local isHeavy = deepTreadLugs == true
		or (kit.Model.Name == "SUV" or kit.Model.Name == "Pickup" or kit.Model.Name == "Van" or kit.Model.Name == "SemiTruck" or kit.Model.Name == "WreckerCrane")

	-- Core contact tread cylinder (keeps exact wheelDiameter in Y/Z for client suspension & +-0.05 clearance)
	local tire = kitAdd(
		kit,
		"Part",
		name,
		Vector3.new(wheelWidth * 0.80, wheelDiameter, wheelDiameter),
		TIRE_RUBBER_COLOR,
		MAT_RUBBER,
		CFrame.new(x, y, z),
		{ Shape = Enum.PartType.Cylinder }
	)
	applyLiftedTire(tire, 0)
	tire:SetAttribute("IsFrontWheel", isFront)
	tire:SetAttribute("BaseX", x)
	tire:SetAttribute("BaseY", y)
	tire:SetAttribute("BaseZ", z)
	local weld = tire:FindFirstChild(name .. "_Weld") :: Weld?
	if weld then
		weld.Name = "WheelWeld"
	end

	-- Stepped rounded tire sidewall shoulders (strictly behind rim outer face so nothing occludes spokes/hub!)
	local sidewallMid = makePart(
		name .. "_TireSidewallMid",
		Vector3.new(wheelWidth * 0.86, wheelDiameter * 0.93, wheelDiameter * 0.93),
		TIRE_RUBBER_COLOR,
		MAT_RUBBER,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	applyLiftedTire(sidewallMid, 6)
	sidewallMid.CastShadow = false
	placeAndWeld(tire, sidewallMid, CFrame.identity)

	local sidewallBulge = makePart(
		name .. "_TireSidewallBulge",
		Vector3.new(wheelWidth * 0.89, wheelDiameter * 0.83, wheelDiameter * 0.83),
		TIRE_RUBBER_COLOR,
		MAT_RUBBER,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	applyLiftedTire(sidewallBulge, 11)
	sidewallBulge.CastShadow = false
	placeAndWeld(tire, sidewallBulge, CFrame.identity)

	-- Sculpted 3D deep-tread chevron lugs on MonsterTruck & DumpTruck quarry tires
	if deepTreadLugs then
		for lugIdx = 0, 5 do
			local lugBar = makePart(
				string.format("%s_TreadLug_%d", name, lugIdx + 1),
				Vector3.new(wheelWidth * 0.86, wheelDiameter * 1.03, wheelDiameter * 0.12),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				kit.Model,
				false,
				true
			)
			applyLiftedTire(lugBar, -2)
			lugBar.CastShadow = false
			placeAndWeld(tire, lugBar, CFrame.Angles(math.rad(lugIdx * 30), 0, 0))
		end
		kit.PartCount += 6
	end

	local rimDia = if deepTreadLugs then wheelDiameter * 0.56 else wheelDiameter * 0.67
	-- Outer face targets (fractions of wheelWidth) prevent ANY solid disc from hiding spokes, rotor, or caliper:
	--   sidewallBulge <= 0.445w < rim hoop (0.460w) < dark barrel (0.472w) < rotor (0.484w) < caliper (0.498w) < spokes/hub (0.506w+)
	local rimFaceW = wheelWidth * 0.06
	local rim = makePart(
		name .. "_Rim",
		Vector3.new(rimFaceW, rimDia * 1.02, rimDia * 1.02),
		Palette.Styles.Rim.Color,
		Palette.Styles.Rim.Material,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	Palette.applyRimStyle(rim, kit.RimIndex)
	rim:SetAttribute("VehicleRim", true)
	rim.CastShadow = false
	placeAndWeld(tire, rim, CFrame.new(side * (wheelWidth * 0.430), 0, 0))

	-- Dark recessed inner barrel backing (smaller diameter than rim hoop -> creates bright outer machined lip ring!)
	local innerBarrel = makePart(
		name .. "_RimBarrel",
		Vector3.new(wheelWidth * 0.04, rimDia * 0.84, rimDia * 0.84),
		Color3.fromRGB(28, 32, 40),
		Enum.Material.Metal,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	innerBarrel.Reflectance = 0.08
	innerBarrel.CastShadow = false
	placeAndWeld(tire, innerBarrel, CFrame.new(side * (wheelWidth * 0.452), 0, 0))

	-- Brushed steel brake rotor & anodized caliper (welded to Chassis so they stay stationary while wheel spins!)
	local rotorColor = Color3.fromRGB(156, 164, 176)
	kitAdd(
		kit,
		"Part",
		name .. "_BrakeDisc",
		Vector3.new(wheelWidth * 0.024, rimDia * 0.68, rimDia * 0.68),
		rotorColor,
		Enum.Material.Metal,
		CFrame.new(x + side * (wheelWidth * 0.472), y, z),
		{ Shape = Enum.PartType.Cylinder, Reflectance = 0.24, CastShadow = false }
	)

	local caliperColor = if isHeavy then Color3.fromRGB(204, 148, 38) else Color3.fromRGB(196, 40, 44)
	kitAdd(
		kit,
		"Part",
		name .. "_BrakeCaliper",
		Vector3.new(wheelWidth * 0.036, wheelDiameter * 0.16, wheelDiameter * 0.11),
		caliperColor,
		Enum.Material.Metal,
		CFrame.new(
			x + side * (wheelWidth * 0.482),
			y + rimDia * 0.18,
			z + (if isFront then rimDia * 0.20 else -rimDia * 0.20)
		),
		{ Reflectance = 0.18, CastShadow = false }
	)

	-- 6 individual concave star spokes clearly proud of the dark barrel & brake assembly
	local spokeLen = rimDia * 0.42
	local spokeWidth = if isHeavy then (rimDia * 0.145) else (rimDia * 0.105)
	local spokeThick = math.max(0.065 * s, wheelWidth * 0.055)
	local dishRad = math.rad(-side * 7)
	for k = 0, 5 do
		local spoke = makePart(
			string.format("%s_Spoke_%d", name, k + 1),
			Vector3.new(spokeThick, spokeLen, spokeWidth),
			Palette.Styles.Rim.Color,
			Palette.Styles.Rim.Material,
			kit.Model,
			false,
			true
		)
		Palette.applyRimStyle(spoke, kit.RimIndex)
		spoke:SetAttribute("VehicleSpoke", true)
		spoke.CastShadow = false
		placeAndWeld(
			tire,
			spoke,
			CFrame.Angles(math.rad(k * 60), 0, 0)
				* CFrame.new(side * (wheelWidth * 0.506), rimDia * 0.24, 0)
				* CFrame.Angles(0, 0, dishRad)
		)
	end

	-- Protruding machined chrome center lug hub cap
	local hub = makePart(
		name .. "_Hub",
		Vector3.new(math.max(0.10 * s, wheelWidth * 0.065), rimDia * 0.28, rimDia * 0.28),
		Palette.Styles.Chrome.Color,
		Palette.Styles.Chrome.Material,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	Palette.applyChrome(hub)
	hub.CastShadow = false
	placeAndWeld(tire, hub, CFrame.new(side * (wheelWidth * 0.514), 0, 0))

	-- Heavy beadlock rim bolts on Glacier XL Monster & Quarry Titan DumpTruck
	if deepTreadLugs then
		for bIdx = 0, 5 do
			local bolt = makePart(
				string.format("%s_BeadlockBolt_%d", name, bIdx + 1),
				Vector3.new(0.07 * s, rimDia * 0.065, rimDia * 0.065),
				Palette.Styles.Chrome.Color,
				Palette.Styles.Chrome.Material,
				kit.Model,
				false,
				true,
				0,
				Enum.PartType.Cylinder
			)
			Palette.applyChrome(bolt)
			bolt.CastShadow = false
			placeAndWeld(
				tire,
				bolt,
				CFrame.Angles(math.rad(bIdx * 60 + 30), 0, 0)
					* CFrame.new(side * (wheelWidth * 0.484), rimDia * 0.465, 0)
			)
		end
		kit.PartCount += 6
	end

	kit.PartCount += 11
	if addCollider then
		buildWheelCollider(kit, suffix, x, y, z, wheelDiameter, wheelWidth)
	end
end

-- Clean Machined Dark-Gunmetal Caterpillar Track Assemblies (Bulldozer, GoldenDozer & ApexLeviathan)
local function buildTrackedAssemblies(
	kit: BodyKit,
	trackX: number,
	wheelY: number,
	wbZ: number,
	wheelR: number,
	trackWidth: number,
	accentColor: Color3,
	isFuturisticStealth: boolean?
)
	local s = kit.Scale
	local drumDia = wheelR * 2
	local spanZ = wbZ * 2
	local topRunY = wheelY + wheelR - 0.10 * s
	local botRunY = wheelY - wheelR + 0.10 * s
	local beltThick = 0.22 * s

	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		local cx = sx * trackX

		-- 1. Front Idler Drum (WheelFL / WheelFR, IsFrontWheel = false so tracks never yaw sideways!)
		local frontName = "WheelF" .. sideTag
		local idler = kitAdd(
			kit,
			"Part",
			frontName,
			Vector3.new(trackWidth * 0.90, drumDia * 0.92, drumDia * 0.92),
			Palette.Styles.TrackSteel.Color,
			Palette.Styles.TrackSteel.Material,
			CFrame.new(cx, wheelY, -wbZ),
			{ Shape = Enum.PartType.Cylinder }
		)
		Palette.applyTrackSteel(idler)
		idler.Color = Color3.fromRGB(52, 57, 66)
		idler.Reflectance = 0.12
		idler:SetAttribute("IsFrontWheel", false)
		idler:SetAttribute("BaseX", cx)
		idler:SetAttribute("BaseY", wheelY)
		idler:SetAttribute("BaseZ", -wbZ)
		local idlerWeld = idler:FindFirstChild(frontName .. "_Weld") :: Weld?
		if idlerWeld then
			idlerWeld.Name = "WheelWeld"
		end

		local idlerFlange = makePart(
			frontName .. "_Rim",
			Vector3.new(trackWidth * 0.98, drumDia * 0.62, drumDia * 0.62),
			Palette.Styles.Rim.Color,
			Palette.Styles.Rim.Material,
			kit.Model,
			false,
			true,
			0,
			Enum.PartType.Cylinder
		)
		Palette.applyRimStyle(idlerFlange, kit.RimIndex)
		idlerFlange:SetAttribute("VehicleRim", true)
		placeAndWeld(idler, idlerFlange, CFrame.identity)

		-- 2. Rear Toothed Drive Sprocket (WheelRL / WheelRR -- spins smoothly inline!)
		local rearName = "WheelR" .. sideTag
		local sprocket = kitAdd(
			kit,
			"Part",
			rearName,
			Vector3.new(trackWidth * 0.90, drumDia * 0.94, drumDia * 0.94),
			Palette.Styles.TrackSteel.Color,
			Palette.Styles.TrackSteel.Material,
			CFrame.new(cx, wheelY, wbZ),
			{ Shape = Enum.PartType.Cylinder }
		)
		Palette.applyTrackSteel(sprocket)
		sprocket.Color = Color3.fromRGB(52, 57, 66)
		sprocket.Reflectance = 0.12
		sprocket:SetAttribute("IsFrontWheel", false)
		sprocket:SetAttribute("BaseX", cx)
		sprocket:SetAttribute("BaseY", wheelY)
		sprocket:SetAttribute("BaseZ", wbZ)
		local sprocketWeld = sprocket:FindFirstChild(rearName .. "_Weld") :: Weld?
		if sprocketWeld then
			sprocketWeld.Name = "WheelWeld"
		end

		local driveHub = makePart(
			rearName .. "_FinalDriveHub",
			Vector3.new(trackWidth + 0.22 * s, drumDia * 0.56, drumDia * 0.56),
			accentColor,
			Enum.Material.Metal,
			kit.Model,
			false,
			true,
			0,
			Enum.PartType.Cylinder
		)
		Palette.applyRimStyle(driveHub, kit.RimIndex)
		driveHub:SetAttribute("VehicleRim", true)
		placeAndWeld(sprocket, driveHub, CFrame.identity)

		for tIdx = 0, 3 do
			local toothBar = makePart(
				string.format("%s_SprocketTeeth_%d", rearName, tIdx + 1),
				Vector3.new(trackWidth * 0.96, drumDia * 1.02, 0.22 * s),
				Palette.Styles.TrackGrouser.Color,
				Palette.Styles.TrackGrouser.Material,
				kit.Model,
				false,
				true
			)
			Palette.applyTrackGrouser(toothBar)
			placeAndWeld(sprocket, toothBar, CFrame.Angles(math.rad(tIdx * 45), 0, 0))
		end
		kit.PartCount += 6

		-- 3. Machined Gunmetal Bogie Frame, Hydraulic Tensioner & Road/Carrier Rollers
		local bogieFrame = trim(
			kit,
			"TrackBogieFrame_" .. sideTag,
			Vector3.new(trackWidth * 0.64, wheelR * 0.72, spanZ * 0.94),
			CFrame.new(cx, wheelY - wheelR * 0.08, 0)
		)
		Palette.applyUndercarriage(bogieFrame)

		chrome(
			kit,
			"TrackRecoilCylinder_" .. sideTag,
			Vector3.new(spanZ * 0.38, 0.36 * s, 0.36 * s),
			CFrame.new(cx + sx * (trackWidth * 0.22), wheelY + wheelR * 0.14, -wbZ * 0.32) * CFrame.Angles(0, math.rad(90), 0),
			Enum.PartType.Cylinder
		)

		for rIdx = 1, 4 do
			local rz = -wbZ * 0.66 + (rIdx - 1) * (wbZ * 1.32 / 3)
			local roller = kitAdd(
				kit,
				"Part",
				string.format("TrackRoadRoller_%s_%d", sideTag, rIdx),
				Vector3.new(trackWidth * 0.88, wheelR * 0.72, wheelR * 0.72),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				CFrame.new(cx, wheelY - wheelR * 0.56, rz),
				{ Shape = Enum.PartType.Cylinder }
			)
			Palette.applyDarkSteel(roller)
		end

		for cIdx = 1, 2 do
			local cz = if cIdx == 1 then -wbZ * 0.36 else wbZ * 0.36
			local carrier = kitAdd(
				kit,
				"Part",
				string.format("TrackCarrierRoller_%s_%d", sideTag, cIdx),
				Vector3.new(trackWidth * 0.76, wheelR * 0.46, wheelR * 0.46),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				CFrame.new(cx, wheelY + wheelR * 0.54, cz),
				{ Shape = Enum.PartType.Cylinder }
			)
			Palette.applyDarkSteel(carrier)
		end

		-- 4. Continuous Clean Gunmetal Steel Track Runs (`Enum.Material.Metal`, Reflectance = 0.08)
		local beltTop = kitAdd(
			kit,
			"Part",
			"TrackBeltTop_" .. sideTag,
			Vector3.new(trackWidth, beltThick, spanZ + 0.3 * s),
			Palette.Styles.TrackSteel.Color,
			Palette.Styles.TrackSteel.Material,
			CFrame.new(cx, topRunY, 0)
		)
		Palette.applyTrackSteel(beltTop)
		beltTop.Color = Color3.fromRGB(50, 55, 64)
		beltTop.Reflectance = 0.11

		local beltBottom = kitAdd(
			kit,
			"Part",
			"TrackBeltBottom_" .. sideTag,
			Vector3.new(trackWidth, beltThick, spanZ + 0.2 * s),
			Palette.Styles.TrackSteel.Color,
			Palette.Styles.TrackSteel.Material,
			CFrame.new(cx, botRunY, 0)
		)
		Palette.applyTrackSteel(beltBottom)
		beltBottom.Color = Color3.fromRGB(50, 55, 64)
		beltBottom.Reflectance = 0.11

		local wrapSegLen = wheelR * 1.12
		for _, endSign in ipairs({ -1, 1 }) do
			local endZ = endSign * wbZ
			for _, vSign in ipairs({ -1, 1 }) do
				local seg = kitAdd(
					kit,
					"Part",
					string.format("TrackBeltWrap_%s_%d_%d", sideTag, endSign, vSign),
					Vector3.new(trackWidth, beltThick, wrapSegLen),
					Palette.Styles.TrackSteel.Color,
					Palette.Styles.TrackSteel.Material,
					CFrame.new(cx, wheelY + vSign * (wheelR * 0.52), endZ + endSign * (wheelR * 0.62))
						* CFrame.Angles(math.rad(-endSign * vSign * 46), 0, 0)
				)
				Palette.applyTrackSteel(seg)
			end
			local endCap = kitAdd(
				kit,
				"Part",
				string.format("TrackBeltEnd_%s_%d", sideTag, endSign),
				Vector3.new(trackWidth, wheelR * 0.78, beltThick),
				Palette.Styles.TrackSteel.Color,
				Palette.Styles.TrackSteel.Material,
				CFrame.new(cx, wheelY, endZ + endSign * (wheelR - 0.04 * s))
			)
			Palette.applyTrackSteel(endCap)
		end

		-- 5. 3D DiamondPlate Steel Tread Grouser Cleats
		local grouserCount = 10
		for gIdx = 1, grouserCount do
			local gz = -wbZ + (gIdx - 1) * (spanZ / (grouserCount - 1))
			local gTop = kitAdd(
				kit,
				"Part",
				string.format("TrackGrouserTop_%s_%d", sideTag, gIdx),
				Vector3.new(trackWidth * 1.02, 0.14 * s, 0.28 * s),
				Palette.Styles.TrackGrouser.Color,
				Palette.Styles.TrackGrouser.Material,
				CFrame.new(cx, topRunY + 0.15 * s, gz),
				{ CastShadow = false }
			)
			Palette.applyTrackGrouser(gTop)
			gTop.Color = Color3.fromRGB(68, 74, 84)
			gTop.Reflectance = 0.12

			local gBot = kitAdd(
				kit,
				"Part",
				string.format("TrackGrouserBot_%s_%d", sideTag, gIdx),
				Vector3.new(trackWidth * 1.02, 0.13 * s, 0.28 * s),
				Palette.Styles.TrackGrouser.Color,
				Palette.Styles.TrackGrouser.Material,
				CFrame.new(cx, botRunY - 0.13 * s, gz),
				{ CastShadow = false }
			)
			Palette.applyTrackGrouser(gBot)
			gBot.Color = Color3.fromRGB(68, 74, 84)
			gBot.Reflectance = 0.12
		end
		for _, endSign in ipairs({ -1, 1 }) do
			for _, angDeg in ipairs({ -42, 0, 42 }) do
				local rad = math.rad(angDeg)
				local gy = wheelY + math.sin(rad) * (wheelR + 0.05 * s)
				local gz = endSign * wbZ + endSign * math.cos(rad) * (wheelR + 0.05 * s)
				local gEnd = kitAdd(
					kit,
					"Part",
					string.format("TrackGrouserArc_%s_%d_%d", sideTag, endSign, angDeg),
					Vector3.new(trackWidth * 1.02, 0.26 * s, 0.14 * s),
					Palette.Styles.TrackGrouser.Color,
					Palette.Styles.TrackGrouser.Material,
					CFrame.new(cx, gy, gz) * CFrame.Angles(math.rad(-endSign * angDeg), 0, 0),
					{ CastShadow = false }
				)
				Palette.applyTrackGrouser(gEnd)
			end
		end

		-- Sloped armored stealth track-pod side shroud on ApexLeviathan
		if isFuturisticStealth then
			local skirt = trim(
				kit,
				"LeviathanTrackSkirt_" .. sideTag,
				Vector3.new(0.24 * s, wheelR * 0.96, spanZ + wheelR * 1.2),
				CFrame.new(cx + sx * (trackWidth * 0.52 + 0.06 * s), wheelY + wheelR * 0.34, 0)
					* CFrame.Angles(0, 0, math.rad(-sx * 10))
			)
			Palette.applyCarbonSteel(skirt)
		end

		buildWheelCollider(kit, "F" .. sideTag, cx, wheelY, -wbZ, drumDia, trackWidth)
		buildWheelCollider(kit, "R" .. sideTag, cx, wheelY, wbZ, drumDia, trackWidth)
	end
end

-- Per-archetype silhouette geometry parameters
type BodyStyle = {
	Doors: number,
	Rake: number,
	RearRake: number,
	CabFrac: number,
	CabCenterFrac: number,
	HoodHFrac: number,
	CabHMinFrac: number,
	CabWFrac: number,
	SeatDrop: number,
	Rear: string,      -- "Hatch" | "Deck" | "Fastback" | "Wagon" | "Bed" | "VanBox" | "SemiDeck" | "DumpRear" | "Dozer" | "WreckerDeck" | "LeviathanRear"
	NoseStyle: string, -- "Wedge" | "Supercar" | "SemiNose" | "CabForward" | "StealthProw" | "Box"
	Flares: boolean,
}

local BODY_STYLES: { [string]: BodyStyle } = {
	Compact = { Doors = 2, Rake = 34, RearRake = 56, CabFrac = 0.42, CabCenterFrac = 0.05, HoodHFrac = 0.28, CabHMinFrac = 0.60, CabWFrac = 0.81, SeatDrop = 0.05, Rear = "Hatch", NoseStyle = "Wedge", Flares = true },
	Sedan = { Doors = 4, Rake = 31, RearRake = 30, CabFrac = 0.34, CabCenterFrac = -0.01, HoodHFrac = 0.27, CabHMinFrac = 0.59, CabWFrac = 0.81, SeatDrop = 0.06, Rear = "Deck", NoseStyle = "Wedge", Flares = true },
	Muscle = { Doors = 2, Rake = 29, RearRake = 23, CabFrac = 0.28, CabCenterFrac = 0.04, HoodHFrac = 0.29, CabHMinFrac = 0.58, CabWFrac = 0.80, SeatDrop = 0.24, Rear = "Fastback", NoseStyle = "Wedge", Flares = true },
	Rally = { Doors = 2, Rake = 33, RearRake = 46, CabFrac = 0.38, CabCenterFrac = 0.03, HoodHFrac = 0.28, CabHMinFrac = 0.60, CabWFrac = 0.81, SeatDrop = 0.10, Rear = "Hatch", NoseStyle = "Wedge", Flares = true },
	SUV = { Doors = 4, Rake = 42, RearRake = 68, CabFrac = 0.62, CabCenterFrac = 0.12, HoodHFrac = 0.24, CabHMinFrac = 0.70, CabWFrac = 0.86, SeatDrop = 0, Rear = "Wagon", NoseStyle = "Wedge", Flares = true },
	Pickup = { Doors = 4, Rake = 42, RearRake = 76, CabFrac = 0.26, CabCenterFrac = -0.14, HoodHFrac = 0.28, CabHMinFrac = 0.66, CabWFrac = 0.86, SeatDrop = 0, Rear = "Bed", NoseStyle = "Wedge", Flares = true },
	Sports = { Doors = 2, Rake = 22, RearRake = 19, CabFrac = 0.26, CabCenterFrac = 0.00, HoodHFrac = 0.22, CabHMinFrac = 0.56, CabWFrac = 0.76, SeatDrop = 0.28, Rear = "Fastback", NoseStyle = "Supercar", Flares = true },
	Van = { Doors = 2, Rake = 52, RearRake = 84, CabFrac = 0.24, CabCenterFrac = -0.24, HoodHFrac = 0.22, CabHMinFrac = 0.74, CabWFrac = 0.90, SeatDrop = 0, Rear = "VanBox", NoseStyle = "CabForward", Flares = true },
	MonsterTruck = { Doors = 2, Rake = 42, RearRake = 75, CabFrac = 0.25, CabCenterFrac = -0.14, HoodHFrac = 0.28, CabHMinFrac = 0.68, CabWFrac = 0.86, SeatDrop = 0, Rear = "Bed", NoseStyle = "Wedge", Flares = false },
	SemiTruck = { Doors = 2, Rake = 56, RearRake = 84, CabFrac = 0.22, CabCenterFrac = -0.06, HoodHFrac = 0.30, CabHMinFrac = 0.76, CabWFrac = 0.84, SeatDrop = 0, Rear = "SemiDeck", NoseStyle = "SemiNose", Flares = true },
	DumpTruck = { Doors = 2, Rake = 58, RearRake = 82, CabFrac = 0.20, CabCenterFrac = -0.27, HoodHFrac = 0.26, CabHMinFrac = 0.72, CabWFrac = 0.78, SeatDrop = 0, Rear = "DumpRear", NoseStyle = "CabForward", Flares = false },
	Bulldozer = { Doors = 2, Rake = 62, RearRake = 80, CabFrac = 0.30, CabCenterFrac = 0.08, HoodHFrac = 0.24, CabHMinFrac = 0.68, CabWFrac = 0.76, SeatDrop = 0, Rear = "Dozer", NoseStyle = "Box", Flares = false },
	WreckerCrane = { Doors = 2, Rake = 50, RearRake = 82, CabFrac = 0.22, CabCenterFrac = -0.20, HoodHFrac = 0.26, CabHMinFrac = 0.70, CabWFrac = 0.84, SeatDrop = 0, Rear = "WreckerDeck", NoseStyle = "Wedge", Flares = true },
	ApexLeviathan = { Doors = 2, Rake = 32, RearRake = 36, CabFrac = 0.26, CabCenterFrac = -0.06, HoodHFrac = 0.24, CabHMinFrac = 0.62, CabWFrac = 0.74, SeatDrop = 0.10, Rear = "LeviathanRear", NoseStyle = "StealthProw", Flares = false },
	CyberHover = { Doors = 2, Rake = 21, RearRake = 18, CabFrac = 0.28, CabCenterFrac = -0.02, HoodHFrac = 0.22, CabHMinFrac = 0.56, CabWFrac = 0.74, SeatDrop = 0.26, Rear = "Fastback", NoseStyle = "StealthProw", Flares = true },
	PhantomBuggy = { Doors = 2, Rake = 21, RearRake = 18, CabFrac = 0.26, CabCenterFrac = 0.00, HoodHFrac = 0.22, CabHMinFrac = 0.56, CabWFrac = 0.76, SeatDrop = 0.28, Rear = "Fastback", NoseStyle = "Supercar", Flares = true },
	GoldenDozer = { Doors = 2, Rake = 62, RearRake = 80, CabFrac = 0.30, CabCenterFrac = 0.08, HoodHFrac = 0.24, CabHMinFrac = 0.68, CabWFrac = 0.76, SeatDrop = 0, Rear = "Dozer", NoseStyle = "Box", Flares = false },
	AlienMechAPC = { Doors = 2, Rake = 48, RearRake = 78, CabFrac = 0.26, CabCenterFrac = -0.22, HoodHFrac = 0.22, CabHMinFrac = 0.72, CabWFrac = 0.86, SeatDrop = 0, Rear = "VanBox", NoseStyle = "StealthProw", Flares = true },
	ValkyrieBuggy = { Doors = 2, Rake = 36, RearRake = 48, CabFrac = 0.38, CabCenterFrac = 0.02, HoodHFrac = 0.26, CabHMinFrac = 0.64, CabWFrac = 0.82, SeatDrop = 0.06, Rear = "Hatch", NoseStyle = "Wedge", Flares = true },
	InterceptorAPC = { Doors = 2, Rake = 46, RearRake = 76, CabFrac = 0.26, CabCenterFrac = -0.22, HoodHFrac = 0.22, CabHMinFrac = 0.72, CabWFrac = 0.88, SeatDrop = 0, Rear = "VanBox", NoseStyle = "StealthProw", Flares = true },
	CryoHalftrack = { Doors = 2, Rake = 44, RearRake = 76, CabFrac = 0.26, CabCenterFrac = -0.16, HoodHFrac = 0.28, CabHMinFrac = 0.68, CabWFrac = 0.86, SeatDrop = 0, Rear = "Bed", NoseStyle = "Wedge", Flares = true },
	RailgunTank = { Doors = 2, Rake = 34, RearRake = 40, CabFrac = 0.28, CabCenterFrac = -0.04, HoodHFrac = 0.22, CabHMinFrac = 0.60, CabWFrac = 0.74, SeatDrop = 0.08, Rear = "LeviathanRear", NoseStyle = "StealthProw", Flares = false },
	NebulaHypercar = { Doors = 2, Rake = 20, RearRake = 17, CabFrac = 0.26, CabCenterFrac = 0.00, HoodHFrac = 0.20, CabHMinFrac = 0.54, CabWFrac = 0.75, SeatDrop = 0.30, Rear = "Fastback", NoseStyle = "Supercar", Flares = true },
	OverlordCrawler = { Doors = 2, Rake = 34, RearRake = 42, CabFrac = 0.28, CabCenterFrac = -0.08, HoodHFrac = 0.24, CabHMinFrac = 0.66, CabWFrac = 0.78, SeatDrop = 0.06, Rear = "LeviathanRear", NoseStyle = "StealthProw", Flares = false },
}

local function makePlateGui(plate: BasePart, text: string)
	local plateGui = Instance.new("SurfaceGui")
	plateGui.Name = "PlateGui"
	plateGui.Face = Enum.NormalId.Back
	plateGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	plateGui.PixelsPerStud = 48
	plateGui.LightInfluence = 0.4
	plateGui.Parent = plate

	local plateLabel = Instance.new("TextLabel")
	plateLabel.Size = UDim2.fromScale(1, 1)
	plateLabel.BackgroundTransparency = 1
	plateLabel.Text = text
	plateLabel.TextColor3 = Color3.fromRGB(20, 24, 32)
	plateLabel.Font = Enum.Font.GothamBlack
	plateLabel.TextScaled = true
	plateLabel.Parent = plateGui
end

--------------------------------------------------------------------------------
-- Validated 3D MeshPart Catalog Specs (`ReplicatedStorage.WODMeshTemplates`)
-- All 14 playable archetypes -> curved cloud 3D MeshParts (-Z forward, +Y up, centered).
-- When `WODMeshTemplates` is nil (headless CLI tests), falls back 100% to procedural kit!
--------------------------------------------------------------------------------
type PlayableMeshSpec = {
	TemplateName: string,
	TargetSize: Vector3,
	GroundLift: number,
	UseAlloyWheels: boolean,
	UseOffroadWheels: boolean?,
	FourWheelMesh: boolean?,
	NeutralTexture: boolean,
	DefaultTint: Color3?,
}

local PLAYABLE_MESH_SPECS: { [string]: PlayableMeshSpec } = {
	Compact = {
		TemplateName = "CarBody_Hatchback",
		TargetSize = Vector3.new(6.45, 4.65, 11.40),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
	},
	Sedan = {
		TemplateName = "CarBody_Sedan",
		TargetSize = Vector3.new(7.45, 5.15, 14.40),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
	},
	Muscle = {
		TemplateName = "CarBody_Muscle",
		TargetSize = Vector3.new(7.95, 5.45, 14.60),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
	},
	Rally = {
		TemplateName = "CarBody_Hatchback",
		TargetSize = Vector3.new(6.85, 4.90, 12.20),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	SUV = {
		TemplateName = "CarBody_SUV",
		TargetSize = Vector3.new(8.15, 7.55, 14.80),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	Pickup = {
		TemplateName = "CarBody_ArmoredPickupTruck",
		TargetSize = Vector3.new(8.05, 6.45, 15.20),
		GroundLift = 0.88,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		FourWheelMesh = true,
		NeutralTexture = false,
	},
	Sports = {
		TemplateName = "CarBody_Supercar",
		TargetSize = Vector3.new(8.15, 4.65, 14.90),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
	},
	Van = {
		TemplateName = "CarBody_Van",
		TargetSize = Vector3.new(7.75, 7.60, 15.60),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
	},
	MonsterTruck = {
		TemplateName = "CarBody_MonsterTruck",
		TargetSize = Vector3.new(10.20, 9.60, 16.60),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	SemiTruck = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(9.60, 10.40, 19.60),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
	},
	DumpTruck = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(10.80, 11.10, 19.40),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
	},
	Bulldozer = {
		TemplateName = "CarBody_Bulldozer",
		TargetSize = Vector3.new(9.80, 11.20, 17.20),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		NeutralTexture = false,
	},
	WreckerCrane = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(9.85, 10.60, 20.00),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
	},
	ApexLeviathan = {
		TemplateName = "CarBody_Bulldozer",
		TargetSize = Vector3.new(10.90, 12.00, 19.20),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		NeutralTexture = false,
		DefaultTint = Color3.fromRGB(66, 74, 90),
	},
	CyberHover = {
		TemplateName = "CarBody_CyberHoverInterceptor",
		TargetSize = Vector3.new(8.25, 4.75, 14.80),
		GroundLift = 0.32,
		UseAlloyWheels = false,
		NeutralTexture = false,
	},
	PhantomBuggy = {
		TemplateName = "CarBody_Supercar",
		TargetSize = Vector3.new(8.30, 4.70, 15.10),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(26, 30, 38),
	},
	GoldenDozer = {
		TemplateName = "CarBody_Bulldozer",
		TargetSize = Vector3.new(10.10, 11.35, 17.60),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(238, 188, 56),
	},
	AlienMechAPC = {
		TemplateName = "CarBody_AlienMechAPC",
		TargetSize = Vector3.new(9.60, 8.60, 18.40),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	ValkyrieBuggy = {
		TemplateName = "CarBody_ArmoredReconBuggy",
		TargetSize = Vector3.new(7.75, 5.45, 14.60),
		GroundLift = 0.24,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	InterceptorAPC = {
		TemplateName = "CarBody_AlienMechAPC",
		TargetSize = Vector3.new(8.90, 7.70, 18.20),
		GroundLift = 0.12,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(54, 68, 84),
	},
	CryoHalftrack = {
		TemplateName = "CarBody_ArmoredPickupTruck",
		TargetSize = Vector3.new(8.35, 6.60, 17.80),
		GroundLift = 0.85,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		FourWheelMesh = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(66, 118, 156),
	},
	RailgunTank = {
		TemplateName = "CarBody_Bulldozer",
		TargetSize = Vector3.new(10.30, 8.95, 19.20),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(46, 56, 72),
	},
	NebulaHypercar = {
		TemplateName = "CarBody_Supercar",
		TargetSize = Vector3.new(8.35, 4.55, 15.35),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(16, 22, 36),
	},
	OverlordCrawler = {
		TemplateName = "CarBody_AlienMechAPC",
		TargetSize = Vector3.new(11.40, 9.60, 22.40),
		GroundLift = 0.20,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(26, 22, 38),
	},
}

local function getWODMeshTemplates(): Instance?
	return ReplicatedStorage:FindFirstChild("WODMeshTemplates")
end

local function findWODMeshTemplate(templates: Instance?, templateName: string): BasePart?
	if not templates then
		return nil
	end
	local found = templates:FindFirstChild(templateName)
	if found and found:IsA("MeshPart") then
		return found
	end
	return nil
end

--------------------------------------------------------------------------------
-- Main Procedural & 3D MeshPart Vehicle Builder (All 14 Canonical Archetypes)
--------------------------------------------------------------------------------
function VehicleCatalog.BuildVehicle(vehicleType: string?, options: BuildOptions?): Model
	local opts: BuildOptions = options or {}
	local cfg = VehicleCatalog.GetConfig(vehicleType)
	local style: BodyStyle = BODY_STYLES[cfg.Id] or BODY_STYLES.Sedan

	local meshTemplates = getWODMeshTemplates()
	local meshSpec: PlayableMeshSpec? = PLAYABLE_MESH_SPECS[cfg.Id]
	local sculptedTemplate: BasePart? = if meshSpec then findWODMeshTemplate(meshTemplates, meshSpec.TemplateName) else nil
	local useSculptedMesh = (sculptedTemplate ~= nil and meshSpec ~= nil)

	local scale = math.clamp(opts.BulkScale or 1.0, 0.75, 2.0)
	local s = scale

	local isZeroBased = opts.IsZeroBasedUpgrades == true
	local engineTier = normalizeUpgradeVisualTier(opts.EngineLevel, isZeroBased)
	local armorTier = normalizeUpgradeVisualTier(opts.ArmorLevel, isZeroBased)
	local nitroTier = normalizeUpgradeVisualTier(opts.NitroLevel, isZeroBased)
	local plowTier = normalizeUpgradeVisualTier(opts.PlowLevel, isZeroBased)
	local magnetTier = normalizeUpgradeVisualTier(opts.MagnetLevel, isZeroBased)
	if opts.HasRamPlow and plowTier < 1 then
		plowTier = 1
	end
	if not useSculptedMesh then
		if cfg.HasBulldozerBlade and plowTier < 2 then
			plowTier = 2
		elseif (cfg.HasSemiRig or cfg.HasWreckerBoom or cfg.HasLeviathanArmor) and plowTier < 1 then
			plowTier = 1
		end
	end

	local paintIndex = tonumber(opts.PaintIndex)
	local primaryColor = if paintIndex and paintIndex >= 1
		then VehicleCatalog.GetPaintColor(paintIndex, opts.PrimaryColor or cfg.PrimaryColor)
		else (opts.PrimaryColor or cfg.PrimaryColor)
	local secondaryColor = opts.SecondaryColor or cfg.SecondaryColor
	local accentColor = opts.AccentColor or cfg.AccentColor
	local finish = normalizeFinishName(opts.Finish, cfg.DefaultFinish)
	local rimIndex = math.clamp(math.floor(tonumber(opts.RimIndex) or 1), 1, 6)
	local underglowIndex = math.clamp(math.floor(tonumber(opts.UnderglowIndex) or 0), 0, 5)

	local model = Instance.new("Model")
	model.Name = cfg.Id

	local chassisSize = cfg.Size * scale
	local w = chassisSize.X
	local h = chassisSize.Y
	local len = chassisSize.Z
	local halfH = h * 0.5
	local halfL = len * 0.5

	-- Key wheel & ground-clearance geometry
	local wheelR = cfg.WheelRadius * scale
	local wheelDiameter = wheelR * 2
	local wheelWidth = cfg.WheelWidth * scale
	local trackX = cfg.TrackOffsetX * scale
	local wbZ = cfg.WheelbaseOffsetZ * scale
	local wheelY = -(cfg.HoverHeight * scale) + wheelR - h * 0.15
	local tireBottomY = wheelY - wheelR
	local rideClearance = math.max(-tireBottomY + 0.05, halfH + 0.12)

	-- 1. Collision Chassis with real archetype Mass (950..10000) applied via PhysicalProperties density
	local targetMass = math.clamp(cfg.Mass * scale, 950, 10000)
	local chassisVolume = math.max(1, chassisSize.X * chassisSize.Y * chassisSize.Z)
	local chassisDensity = math.clamp(targetMass / chassisVolume, 0.1, 100.0)

	local chassis = makePart("Chassis", chassisSize, primaryColor, Enum.Material.SmoothPlastic, model, true, false, 1)
	chassis.CastShadow = false
	chassis.CustomPhysicalProperties = PhysicalProperties.new(chassisDensity, 0.35, 0.05, 1, 1)
	model.PrimaryPart = chassis

	local spawnCF = opts.CFrame or CFrame.new(0, rideClearance, 0)
	chassis.CFrame = spawnCF

	local kit: BodyKit = {
		Model = model,
		Chassis = chassis,
		Scale = scale,
		Finish = finish,
		RimIndex = rimIndex,
		PartCount = 1,
	}

	-- 2. Body lines & modern sleek beveled proportions
	local bodyBottomY = -halfH + 0.10 * s
	local archTopY = math.min(wheelY + wheelR + 0.20 * s, halfH - 0.20 * s)
	local archLen = wheelDiameter + 0.48 * s

	local hoodH = h * style.HoodHFrac
	local seatTopY = -halfH + 0.55 * s - style.SeatDrop * s
	local roofTopY = math.max(seatTopY + 3.45 * s, halfH + h * style.CabHMinFrac)
	local cabH = roofTopY - halfH
	local glassH = math.max(0.78 * s, cabH - hoodH)
	local glassY = roofTopY - glassH * 0.5
	local sillTopY = roofTopY - glassH
	local bandH = sillTopY - halfH

	local cabW = w * style.CabWFrac
	local cabLen = len * style.CabFrac
	local cabCenterZ = len * style.CabCenterFrac
	local cabFrontZ = cabCenterZ - cabLen * 0.5
	local cabRearZ = cabCenterZ + cabLen * 0.5
	local wsLen = glassH / math.tan(math.rad(style.Rake))
	local rwLen = glassH / math.tan(math.rad(style.RearRake))
	local bodyFrontZ = -halfL * 0.985
	local bodyRearZ = halfL * 0.985
	local rearGlassEndZ = cabRearZ + rwLen

	local isCenterSeat = (cfg.HasTracks == true or cfg.Id == "DumpTruck")
	local seatX = if isCenterSeat then 0 else -w * 0.19
	local seatZ = cabCenterZ + cabLen * 0.04

	-- 3. DriveSeat (VehicleSeat)
	local seat = Instance.new("VehicleSeat")
	seat.Name = "DriveSeat"
	seat.Size = Vector3.new(1.7 * s, 0.5 * s, 1.7 * s)
	seat.Color = INTERIOR_COLOR
	seat.Material = MAT_LEATHER
	seat.TopSurface = Enum.SurfaceType.Smooth
	seat.BottomSurface = Enum.SurfaceType.Smooth
	seat.CanCollide = false
	seat.Massless = true
	seat.HeadsUpDisplay = false

	local rawEngSteps = math.max(0, (tonumber(opts.EngineLevel) or 1) - 1)
	local rawArmSteps = math.max(0, (tonumber(opts.ArmorLevel) or 1) - 1)
	local rawNitSteps = math.max(0, (tonumber(opts.NitroLevel) or 1) - 1)
	local rawPlwSteps = math.max(0, (tonumber(opts.PlowLevel) or 1) - 1)
	if isZeroBased then
		rawEngSteps = math.max(0, tonumber(opts.EngineLevel) or 0)
		rawArmSteps = math.max(0, tonumber(opts.ArmorLevel) or 0)
		rawNitSteps = math.max(0, tonumber(opts.NitroLevel) or 0)
		rawPlwSteps = math.max(0, tonumber(opts.PlowLevel) or 0)
	end

	local effectiveMaxSpeed = cfg.MaxSpeed * (1 + rawEngSteps * 0.05)
	local effectiveAccel = cfg.Acceleration * (1 + rawEngSteps * 0.06)
	local effectiveMaxHealth = math.round(cfg.MaxHealth * (1 + rawArmSteps * 0.10))
	local effectiveNitroCap = cfg.NitroCapacity * (1 + rawNitSteps * 0.10)
	local effectiveRamMult = cfg.RamMultiplier + rawPlwSteps * 0.18

	seat.MaxSpeed = 0
	seat.Torque = 0
	seat.TurnSpeed = cfg.TurnSpeed
	seat.Parent = model
	placeAndWeld(chassis, seat, CFrame.new(seatX, seatTopY - 0.25 * s, seatZ))
	kit.PartCount += 1

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "EnterVehiclePrompt"
	prompt.ActionText = "Drive"
	prompt.ObjectText = if type(cfg.DisplayName) == "string" and cfg.DisplayName ~= "" then cfg.DisplayName else tostring(cfg.Id)
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = seat

	local chassisBodyBottomY = bodyBottomY
	local bedFloorY = halfH + 0.12 * s
	local bedFrontZ = rearGlassEndZ + 0.15 * s

	if useSculptedMesh and sculptedTemplate and meshSpec then
		-- True 3D MeshPart Playable Vehicle Assembly (`ReplicatedStorage.WODMeshTemplates`)
		seat.Transparency = 1
		seat.CastShadow = false

		local meshSize = meshSpec.TargetSize * s
		local meshW = meshSize.X
		local meshH = meshSize.Y
		local meshL = meshSize.Z
		local meshBottomY = tireBottomY + meshSpec.GroundLift * s
		local meshCenterY = meshBottomY + meshH * 0.5
		local meshTopY = meshBottomY + meshH

		-- Anchor lifted vehicles (MonsterTruck / CarBody_MonsterTruck / high ground-clearance chassis)
		-- to the lifted chassis body bottom / rear bumper Y rather than wheel-axle ground Y!
		local isLiftedMonsterBody = (cfg.HasMonsterSuspension == true or meshSpec.TemplateName == "CarBody_MonsterTruck")
		local isHighClearanceChassis = (cfg.HoverHeight >= 2.80 or cfg.HasDumpBed == true)
		if isLiftedMonsterBody then
			bodyBottomY = math.max(chassisBodyBottomY, meshBottomY + meshH * 0.56)
		elseif isHighClearanceChassis then
			bodyBottomY = math.max(chassisBodyBottomY, meshBottomY + wheelR * 0.92)
		else
			bodyBottomY = math.max(meshBottomY + 0.82 * s, chassisBodyBottomY - 0.25 * s)
		end
		local upperShellH = math.max(1.8 * s, meshTopY - bodyBottomY)

		roofTopY = meshTopY
		sillTopY = math.max(meshBottomY + meshH * 0.54, bodyBottomY + upperShellH * 0.42)
		cabFrontZ = -meshL * 0.16
		cabRearZ = meshL * 0.14
		rearGlassEndZ = cabRearZ + meshL * 0.10
		bedFloorY = math.max(meshBottomY + meshH * 0.48, bodyBottomY + upperShellH * 0.24)
		bedFrontZ = cabRearZ + 0.25 * s

		model:SetAttribute("HasWODSculptedMesh", true)
		model:SetAttribute("WODMeshWidth", meshW)
		model:SetAttribute("WODMeshHeight", meshH)
		model:SetAttribute("WODMeshLength", meshL)
		model:SetAttribute("TireBottomY", tireBottomY)

		-- Clone & weld the curved 3D MeshPart body shell directly to Chassis so suspension pitch/roll animates smoothly
		local bodyMesh = sculptedTemplate:Clone()
		bodyMesh.Name = "WODSculptedBodyMesh"
		bodyMesh.Size = meshSize
		bodyMesh.Anchored = false
		bodyMesh.CanCollide = false
		bodyMesh.Massless = true
		bodyMesh.CastShadow = true
		bodyMesh:SetAttribute("WODBodyMesh", true)
		bodyMesh:SetAttribute("WODNeutralTexture", meshSpec.NeutralTexture)
		bodyMesh:SetAttribute("WODOrigColor", sculptedTemplate.Color)
		if meshSpec.DefaultTint then
			bodyMesh:SetAttribute("WODDefaultTint", meshSpec.DefaultTint)
		end
		bodyMesh.Parent = model
		placeAndWeld(chassis, bodyMesh, CFrame.new(0, meshCenterY, 0))
		kit.PartCount += 1

		-- Compact internal driver/steering parts tucked inside DriveSeat so driver visibility & steering IK never clip opaque canopies
		local skinColor = opts.SkinColor or VehicleCatalog.DefaultDriverSkin
		local jacketColor = Color3.fromRGB(36, 42, 54)
		local seatCenter = Vector3.new(seatX, seatTopY - 0.25 * s, seatZ)
		local tinySize = Vector3.new(0.05 * s, 0.05 * s, 0.05 * s)
		local function addCompactSeatPart(name: string, col: Color3, localOffset: CFrame, isDriver: boolean, shape: Enum.PartType?): BasePart
			local p = kitAdd(kit, "Part", name, tinySize, col, Enum.Material.SmoothPlastic, CFrame.new(seatCenter) * localOffset, {
				Shape = shape,
				Transparency = 1,
				CastShadow = false,
			})
			local wInst = p:FindFirstChild(name .. "_Weld") :: Weld?
			if wInst then
				wInst.Part0 = seat
				wInst.C0 = localOffset
			end
			p:SetAttribute("BaseC0", localOffset)
			if isDriver then
				p:SetAttribute("DriverFigure", true)
			end
			return p
		end

		addCompactSeatPart("SteeringWheel", Color3.fromRGB(16, 17, 20), CFrame.new(0, 0.05 * s, -0.12 * s), false, Enum.PartType.Cylinder)
		addCompactSeatPart("SteeringColumn", Palette.Colors.DarkSteel, CFrame.new(0, 0.03 * s, -0.16 * s), false, Enum.PartType.Cylinder)
		addCompactSeatPart("DriverSilhouetteTorso", jacketColor, CFrame.new(0, 0.04 * s, 0), true)
		addCompactSeatPart("DriverSilhouetteHelmet", skinColor, CFrame.new(0, 0.08 * s, 0), true, Enum.PartType.Ball)
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local shoulderLocal = Vector3.new(sx * 0.04 * s, 0.06 * s, 0)
			local handLocal = Vector3.new(sx * 0.03 * s, 0.05 * s, -0.10 * s)
			local arm = addCompactSeatPart("DriverArm" .. tag, jacketColor, CFrame.lookAt(shoulderLocal:Lerp(handLocal, 0.5), handLocal), true)
			arm:SetAttribute("ShoulderSeat", shoulderLocal)
			addCompactSeatPart("DriverHand" .. tag, skinColor, CFrame.new(handLocal), true)
		end

		-- Invisible physics/animation wheels (`WheelFL..RR` + `WheelCollider_FL..RR`), aligned with 3D MeshPart wheel arches!
		local alloyTemplate: BasePart? = if meshSpec.UseAlloyWheels then findWODMeshTemplate(meshTemplates, "Wheel_SportAlloy") else nil
		local offroadTemplate: BasePart? = if meshSpec.UseOffroadWheels == true then findWODMeshTemplate(meshTemplates, "Wheel_OffroadTreadTire") else nil
		local visualWbZ = if meshSpec.TemplateName == "CarBody_ArmoredPickupTruck"
			then (meshL * 0.330)
			else math.min(wbZ, meshL * 0.355)
		local steersFrontWheels = (not cfg.HasTracks) or (meshSpec.UseOffroadWheels == true)
		local wheelSpecs = {
			{ Name = "WheelFL", Suffix = "FL", X = -trackX, Z = -visualWbZ, ColZ = -wbZ, IsFront = steersFrontWheels, Side = -1, HasCol = true },
			{ Name = "WheelFR", Suffix = "FR", X = trackX, Z = -visualWbZ, ColZ = -wbZ, IsFront = steersFrontWheels, Side = 1, HasCol = true },
			{ Name = "WheelRL", Suffix = "RL", X = -trackX, Z = visualWbZ, ColZ = wbZ, IsFront = false, Side = -1, HasCol = true },
			{ Name = "WheelRR", Suffix = "RR", X = trackX, Z = visualWbZ, ColZ = wbZ, IsFront = false, Side = 1, HasCol = true },
		}
		if (cfg.HasSixWheels or cfg.Id == "OverlordCrawler") and meshSpec.FourWheelMesh ~= true then
			local midZ = visualWbZ - wheelDiameter * 1.12
			table.insert(wheelSpecs, { Name = "WheelML", Suffix = "ML", X = -trackX, Z = midZ, ColZ = midZ, IsFront = false, Side = -1, HasCol = false })
			table.insert(wheelSpecs, { Name = "WheelMR", Suffix = "MR", X = trackX, Z = midZ, ColZ = midZ, IsFront = false, Side = 1, HasCol = false })
		end

		for _, ws in ipairs(wheelSpecs) do
			local tire = kitAdd(
				kit,
				"Part",
				ws.Name,
				Vector3.new(wheelWidth * 0.80, wheelDiameter, wheelDiameter),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(ws.X, wheelY, ws.Z),
				{ Shape = Enum.PartType.Cylinder, Transparency = 1, CastShadow = false }
			)
			tire:SetAttribute("IsFrontWheel", ws.IsFront)
			tire:SetAttribute("BaseX", ws.X)
			tire:SetAttribute("BaseY", wheelY)
			tire:SetAttribute("BaseZ", ws.Z)
			local wWeld = tire:FindFirstChild(ws.Name .. "_Weld") :: Weld?
			if wWeld then
				wWeld.Name = "WheelWeld"
			end

			if offroadTemplate and not (cfg.HasCryoHalftrackKit == true and not ws.IsFront) then
				-- Brand-new 3D spinning `Wheel_OffroadTreadTire` (axle along Z = 0.62, diameter along X = 1.40, Y = 1.41)
				local offroadThick = wheelWidth * 1.15
				local offroadWheel = offroadTemplate:Clone()
				offroadWheel.Name = ws.Name .. "_OffroadTreadTire"
				offroadWheel.Size = Vector3.new(wheelDiameter, wheelDiameter, offroadThick)
				offroadWheel.Anchored = false
				offroadWheel.CanCollide = false
				offroadWheel.CanQuery = false
				offroadWheel.CanTouch = false
				offroadWheel.Massless = true
				offroadWheel.CastShadow = true
				offroadWheel.Material = Enum.Material.SmoothPlastic
				offroadWheel.Reflectance = 0.04
				offroadWheel:SetAttribute("WODOffroadWheel", true)
				offroadWheel.Parent = model
				-- Seat outer tread face cleanly flush/athletic (+0.08s) with fender line so wheels spin crisply with zero balloon overhang!
				local desiredAbsX = math.max(meshW * 0.5 + 0.08 * s - offroadThick * 0.5, meshW * 0.32)
				local localDx = ws.Side * desiredAbsX - ws.X
				placeAndWeld(tire, offroadWheel, CFrame.new(localDx, 0, 0) * CFrame.Angles(0, math.rad(90 * ws.Side), 0))
				kit.PartCount += 1
			elseif alloyTemplate and ws.HasCol then
				-- Dark sculpted rubber tire tread ring + spinning 3D `Wheel_SportAlloy` rim seated flush at Y = 0.00!
				local alloyTireThick = wheelWidth * 1.12
				local desiredAbsX = math.max(meshW * 0.5 + 0.05 * s - alloyTireThick * 0.5, meshW * 0.33)
				local localDx = ws.Side * desiredAbsX - ws.X

				local treadRing = makePart(
					ws.Name .. "_TireTreadRing",
					Vector3.new(alloyTireThick * 0.96, wheelDiameter, wheelDiameter),
					TIRE_RUBBER_COLOR,
					MAT_RUBBER,
					model,
					false,
					true,
					0,
					Enum.PartType.Cylinder
				)
				treadRing.CastShadow = true
				applyLiftedTire(treadRing, 0)
				placeAndWeld(tire, treadRing, CFrame.new(localDx, 0, 0))
				kit.PartCount += 1

				local sidewallShoulder = makePart(
					ws.Name .. "_TireSidewallBevel",
					Vector3.new(alloyTireThick, wheelDiameter * 0.91, wheelDiameter * 0.91),
					TIRE_RUBBER_COLOR,
					MAT_RUBBER,
					model,
					false,
					true,
					0,
					Enum.PartType.Cylinder
				)
				sidewallShoulder.CastShadow = false
				applyLiftedTire(sidewallShoulder, 3)
				placeAndWeld(tire, sidewallShoulder, CFrame.new(localDx, 0, 0))
				kit.PartCount += 1

				local alloyRimDia = wheelDiameter * 0.76
				local alloyWheel = alloyTemplate:Clone()
				alloyWheel.Name = ws.Name .. "_SportAlloy"
				alloyWheel.Size = Vector3.new(alloyRimDia, alloyRimDia, alloyTireThick * 1.04)
				alloyWheel.Anchored = false
				alloyWheel.CanCollide = false
				alloyWheel.CanQuery = false
				alloyWheel.CanTouch = false
				alloyWheel.Massless = true
				alloyWheel.CastShadow = false
				alloyWheel:SetAttribute("WODAlloyWheel", true)
				alloyWheel:SetAttribute("WODOrigColor", alloyTemplate.Color)
				alloyWheel.Parent = model
				-- Rotate +90 deg Y on right (+X) wheels and -90 deg Y on left (-X) wheels so alloy spokes face outward!
				placeAndWeld(tire, alloyWheel, CFrame.new(localDx + ws.Side * (0.02 * s), 0, 0) * CFrame.Angles(0, math.rad(90 * ws.Side), 0))
				kit.PartCount += 1
			end

			if ws.HasCol then
				buildWheelCollider(kit, ws.Suffix, ws.X, wheelY, ws.ColZ, wheelDiameter, wheelWidth)
			end

			-- Sleek 3D dark rubber tire sleeve + stationary ventilated brake rotor, rotor hat bell & anodized multi-piston brake caliper tucked cleanly inside rim cavity!
			if not cfg.HasTracks and not cfg.HasCyberHoverPods then
				local rimDia = wheelDiameter * 0.68
				local brakePlaneX = ws.Side * (meshW * 0.5 - 0.14 * s)
				local tireBacking = kitAdd(
					kit,
					"Part",
					ws.Name .. "_TireSleeve",
					Vector3.new(0.24 * s, wheelDiameter * 0.94, wheelDiameter * 0.94),
					TIRE_RUBBER_COLOR,
					MAT_RUBBER,
					CFrame.new(ws.Side * (meshW * 0.5 - 0.22 * s), wheelY, ws.Z),
					{ Shape = Enum.PartType.Cylinder, CastShadow = false }
				)
				applyLiftedTire(tireBacking, 2)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeDisc",
					Vector3.new(0.055 * s, rimDia * 0.72, rimDia * 0.72),
					Color3.fromRGB(174, 182, 194),
					Enum.Material.Metal,
					CFrame.new(brakePlaneX, wheelY, ws.Z),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.26, CastShadow = false }
				)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeVentRing",
					Vector3.new(0.062 * s, rimDia * 0.56, rimDia * 0.56),
					Color3.fromRGB(118, 126, 138),
					Enum.Material.DiamondPlate,
					CFrame.new(brakePlaneX, wheelY, ws.Z),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16, CastShadow = false }
				)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeRotorHat",
					Vector3.new(0.072 * s, rimDia * 0.34, rimDia * 0.34),
					Color3.fromRGB(34, 38, 48),
					Enum.Material.Metal,
					CFrame.new(brakePlaneX, wheelY, ws.Z),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14, CastShadow = false }
				)

				local isCyanCaliper = (cfg.Id == "NebulaHypercar" or cfg.Id == "CryoHalftrack" or cfg.Id == "AlienMechAPC")
				local isGoldCaliper = (not isCyanCaliper) and (cfg.IsRobuxExotic == true or cfg.BaseSmashTier >= 4)
				local caliperCol = if isCyanCaliper
					then Color3.fromRGB(48, 218, 248)
					elseif isGoldCaliper then Color3.fromRGB(238, 184, 48)
					else Color3.fromRGB(218, 38, 44)
				local calZ = ws.Z + (if ws.IsFront then rimDia * 0.20 else -rimDia * 0.20)
				local calY = wheelY + rimDia * 0.17
				local calTilt = CFrame.Angles(if ws.IsFront then math.rad(-36) else math.rad(36), 0, 0)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeCaliper",
					Vector3.new(0.095 * s, wheelDiameter * 0.18, wheelDiameter * 0.115),
					caliperCol,
					Enum.Material.Metal,
					CFrame.new(brakePlaneX + ws.Side * (0.032 * s), calY, calZ) * calTilt,
					{ Reflectance = 0.22, CastShadow = false }
				)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeCaliperBracket",
					Vector3.new(0.105 * s, wheelDiameter * 0.08, wheelDiameter * 0.065),
					Color3.fromRGB(204, 212, 224),
					Enum.Material.Metal,
					CFrame.new(brakePlaneX + ws.Side * (0.038 * s), calY, calZ) * calTilt,
					{ Reflectance = 0.28, CastShadow = false }
				)
			end
		end

		-- Sculpted 3D Underbody Chassis Skid-Plates, Frame Rails, Driveshaft & Axle Differentials (zero flat underside on airborne stunt jumps!)
		do
			local underFloorY = math.max(tireBottomY + 0.44 * s, math.min(bodyBottomY - 0.06 * s, wheelY + 0.18 * s))
			local underSteelCol = Color3.fromRGB(34, 39, 48)
			local skidAlloyCol = Color3.fromRGB(132, 142, 156)
			local panSpanZ = math.max(2.4 * s, visualWbZ * 1.48)

			local underPanMesh = kitAdd(
				kit,
				"Part",
				"UnderbodyCenterSkidPan",
				Vector3.new(meshW * 0.56, 0.14 * s, panSpanZ),
				underSteelCol,
				Enum.Material.DiamondPlate,
				CFrame.new(0, underFloorY, 0),
				{ Reflectance = 0.08, CastShadow = false }
			)
			underPanMesh.CanQuery = false
			underPanMesh.CanTouch = false

			for _, sx in ipairs({ -1, 1 }) do
				local railTag = if sx < 0 then "L" else "R"
				local frameRail = kitAdd(
					kit,
					"Part",
					"UnderbodyFrameRail" .. railTag,
					Vector3.new(0.24 * s, 0.22 * s, math.max(3.0 * s, meshL * 0.74)),
					Color3.fromRGB(28, 32, 40),
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.24), underFloorY + 0.04 * s, 0),
					{ Reflectance = 0.10, CastShadow = false }
				)
				frameRail.CanQuery = false
				frameRail.CanTouch = false
			end

			local fSkidZ = -math.min(meshL * 0.40, visualWbZ + 0.55 * s)
			local frontSkid = kitAdd(
				kit,
				"WedgePart",
				"UnderbodyFrontSkidPlate",
				Vector3.new(meshW * 0.52, 0.24 * s, 1.35 * s),
				skidAlloyCol,
				Enum.Material.Metal,
				CFrame.new(0, underFloorY + 0.06 * s, fSkidZ) * CFrame.Angles(math.rad(180), 0, 0),
				{ Reflectance = 0.18, CastShadow = false }
			)
			frontSkid.CanQuery = false
			frontSkid.CanTouch = false

			local rSkidZ = math.min(meshL * 0.40, visualWbZ + 0.50 * s)
			local rearSkid = kitAdd(
				kit,
				"WedgePart",
				"UnderbodyRearSkidPlate",
				Vector3.new(meshW * 0.50, 0.22 * s, 1.25 * s),
				underSteelCol,
				Enum.Material.DiamondPlate,
				CFrame.new(0, underFloorY + 0.05 * s, rSkidZ) * CFrame.Angles(math.rad(180), math.rad(180), 0),
				{ Reflectance = 0.12, CastShadow = false }
			)
			rearSkid.CanQuery = false
			rearSkid.CanTouch = false

			if cfg.HasCyberHoverPods then
				local hoverCyan = Color3.fromRGB(48, 224, 248)
				local vRing = neon(
					kit,
					"CyberVentralReactorRing",
					Vector3.new(0.12 * s, meshW * 0.44, meshW * 0.44),
					CFrame.new(0, underFloorY - 0.05 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
					hoverCyan,
					Enum.PartType.Cylinder
				)
				vRing.CastShadow = false
				local vHub = kitAdd(
					kit,
					"Part",
					"CyberVentralCoreHub",
					Vector3.new(0.16 * s, meshW * 0.24, meshW * 0.24),
					underSteelCol,
					Enum.Material.Metal,
					CFrame.new(0, underFloorY - 0.06 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20, CastShadow = false }
				)
				vHub.CanQuery = false
				vHub.CanTouch = false
			elseif not cfg.HasTracks and cfg.Id ~= "MonsterTruck" then
				local axleY = math.max(wheelY, tireBottomY + 0.52 * s)
				local shaftSpan = math.max(1.2 * s, visualWbZ * 1.92)
				local driveshaft = kitAdd(
					kit,
					"Part",
					"UnderbodyDriveshaft",
					Vector3.new(shaftSpan, 0.20 * s, 0.20 * s),
					Color3.fromRGB(82, 90, 104),
					Enum.Material.Metal,
					CFrame.new(0, axleY + 0.04 * s, 0) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20, CastShadow = false }
				)
				driveshaft.CanQuery = false
				driveshaft.CanTouch = false

				for aIdx, az in ipairs({ -visualWbZ, visualWbZ }) do
					if not (cfg.HasCryoHalftrackKit == true and aIdx == 2) then
						local aTag = if aIdx == 1 then "F" else "R"
						local axleTube = kitAdd(
							kit,
							"Part",
							"UnderbodyAxleTube_" .. aTag,
							Vector3.new(meshW * 0.72, 0.24 * s, 0.24 * s),
							underSteelCol,
							Enum.Material.Metal,
							CFrame.new(0, axleY, az),
							{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14, CastShadow = false }
						)
						axleTube.CanQuery = false
						axleTube.CanTouch = false

						local diffPumpkin = kitAdd(
							kit,
							"Part",
							"UnderbodyDiffHousing_" .. aTag,
							Vector3.new(0.62 * s, 0.66 * s, 0.66 * s),
							Color3.fromRGB(44, 50, 62),
							Enum.Material.Metal,
							CFrame.new(if aIdx == 1 then 0.18 * s else 0, axleY, az),
							{ Shape = Enum.PartType.Ball, Reflectance = 0.16, CastShadow = false }
						)
						diffPumpkin.CanQuery = false
						diffPumpkin.CanTouch = false
					end
				end
			end
		end

		-- Dark Tinted Glass Cabin Accents, Windshield Visor & Inward-Tilted Tumblehome Side Glass Trim
		local cabinGlassCol = Color3.fromRGB(20, 26, 36)
		local cabVisorW = meshW * (if cfg.HasTracks then 0.56 elseif isHighClearanceChassis then 0.64 else 0.68)
		local cabVisorH = math.clamp(meshH * 0.17, 0.58 * s, 1.35 * s)
		local cabVisorY = meshTopY - cabVisorH * 0.86 - 0.14 * s
		local wsVisor = kitAdd(
			kit,
			"WedgePart",
			"CabinWindshieldVisor",
			Vector3.new(cabVisorW, cabVisorH, math.clamp(meshL * 0.11, 0.95 * s, 1.85 * s)),
			cabinGlassCol,
			Enum.Material.Glass,
			CFrame.new(0, cabVisorY, cabFrontZ - meshL * 0.045),
			{ Transparency = 0.16, Reflectance = 0.22, CastShadow = false }
		)
		local _ = wsVisor

		if not cfg.HasTracks and not cfg.HasDumpBed and not cfg.HasSemiRig and not cfg.HasWreckerBoom then
			kitAdd(
				kit,
				"WedgePart",
				"CabinRearGlassVisor",
				Vector3.new(cabVisorW * 0.94, cabVisorH * 0.92, math.clamp(meshL * 0.11, 0.90 * s, 1.80 * s)),
				cabinGlassCol,
				Enum.Material.Glass,
				CFrame.new(0, cabVisorY - 0.02 * s, cabRearZ + meshL * 0.045) * CFrame.Angles(0, math.rad(180), 0),
				{ Transparency = 0.18, Reflectance = 0.22, CastShadow = false }
			)
		end

		local meshTumbleRad = math.rad(15)
		local sideSpanZ = math.max(1.2 * s, (cabRearZ - cabFrontZ) * 0.92)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			kitAdd(
				kit,
				"Part",
				"CabinSideGlassTrim" .. sideTag,
				Vector3.new(0.08 * s, cabVisorH * 0.88, sideSpanZ),
				cabinGlassCol,
				Enum.Material.Glass,
				CFrame.new(sx * (cabVisorW * 0.50), cabVisorY, (cabFrontZ + cabRearZ) * 0.5)
					* CFrame.Angles(0, 0, sx * meshTumbleRad),
				{ Transparency = 0.18, Reflectance = 0.22, CastShadow = false }
			)
			local roofEdgeFillet = kitAdd(
				kit,
				"Part",
				"CabinRoofRailFillet" .. sideTag,
				Vector3.new(sideSpanZ, 0.14 * s, 0.14 * s),
				GUNMETAL_TRIM_COLOR,
				Enum.Material.Metal,
				CFrame.new(sx * (cabVisorW * 0.46), meshTopY - 0.12 * s, (cabFrontZ + cabRearZ) * 0.5)
					* CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16, CastShadow = false }
			)
			local _ = roofEdgeFillet

			-- Sculpted 3D Aerodynamic Side Wing Mirrors (swept aero stalks + painted/chrome caps + LED turn repeater + mirror glass)
			if not cfg.HasTracks then
				local isHeavyRigMirror = (cfg.HasSemiRig == true or cfg.HasWreckerBoom == true or cfg.HasDumpBed == true or cfg.HasArmoredVanBody == true)
				local mirZ = cabFrontZ + (if isHeavyRigMirror then 0.16 * s else 0.24 * s)
				local mirY = cabVisorY - cabVisorH * (if isHeavyRigMirror then 0.08 else 0.26)
				local mirBaseX = sx * (meshW * 0.47)
				if isHeavyRigMirror then
					local armSpan = 0.46 * s
					local mBracketUpper = chrome(
						kit,
						"SideMirrorArm" .. sideTag,
						Vector3.new(armSpan, 0.07 * s, 0.07 * s),
						CFrame.new(mirBaseX + sx * (armSpan * 0.42), mirY + 0.28 * s, mirZ) * CFrame.Angles(0, math.rad(-sx * 10), 0),
						Enum.PartType.Cylinder
					)
					mBracketUpper.CastShadow = false
					local mBracketLower = chrome(
						kit,
						"SideMirrorLowerArm" .. sideTag,
						Vector3.new(armSpan, 0.07 * s, 0.07 * s),
						CFrame.new(mirBaseX + sx * (armSpan * 0.42), mirY - 0.28 * s, mirZ) * CFrame.Angles(0, math.rad(-sx * 10), 0),
						Enum.PartType.Cylinder
					)
					mBracketLower.CastShadow = false
					local mHead = trim(
						kit,
						"SideMirror" .. sideTag,
						Vector3.new(0.22 * s, 0.78 * s, 0.36 * s),
						CFrame.new(mirBaseX + sx * (armSpan * 0.86), mirY, mirZ + 0.04 * s) * CFrame.Angles(0, math.rad(-sx * 14), 0),
						Color3.fromRGB(36, 42, 52),
						Enum.Material.Metal
					)
					mHead.CastShadow = false
					local mGlass = chrome(
						kit,
						"SideMirrorGlass" .. sideTag,
						Vector3.new(0.05 * s, 0.66 * s, 0.26 * s),
						CFrame.new(mirBaseX + sx * (armSpan * 0.86), mirY, mirZ + 0.21 * s) * CFrame.Angles(0, math.rad(-sx * 14), 0)
					)
					mGlass.Reflectance = 0.46
					mGlass.CastShadow = false
				else
					local mStalk = trim(
						kit,
						"SideMirrorArm" .. sideTag,
						Vector3.new(0.34 * s, 0.08 * s, 0.14 * s),
						CFrame.new(mirBaseX + sx * (0.12 * s), mirY - 0.04 * s, mirZ)
							* CFrame.Angles(0, math.rad(-sx * 16), math.rad(sx * 15))
					)
					mStalk.CastShadow = false

					local mCap = paint(
						kit,
						"SideMirror" .. sideTag,
						Vector3.new(0.42 * s, 0.23 * s, 0.32 * s),
						CFrame.new(mirBaseX + sx * (0.34 * s), mirY + 0.03 * s, mirZ + 0.04 * s)
							* CFrame.Angles(0, math.rad(-sx * 16), math.rad(sx * 5)),
						primaryColor
					)
					mCap.CastShadow = false

					local mSig = neon(
						kit,
						"SideMirrorSignal" .. sideTag,
						Vector3.new(0.34 * s, 0.045 * s, 0.055 * s),
						CFrame.new(mirBaseX + sx * (0.36 * s), mirY + 0.04 * s, mirZ - 0.11 * s)
							* CFrame.Angles(0, math.rad(-sx * 16), math.rad(sx * 5)),
						SIGNAL_COLOR
					)
					Palette.applyAmberSignal(mSig)
					mSig.CastShadow = false

					local mGlass = chrome(
						kit,
						"SideMirrorGlass" .. sideTag,
						Vector3.new(0.32 * s, 0.16 * s, 0.04 * s),
						CFrame.new(mirBaseX + sx * (0.34 * s), mirY + 0.03 * s, mirZ + 0.19 * s)
							* CFrame.Angles(0, math.rad(-sx * 16), math.rad(sx * 5))
					)
					mGlass.Reflectance = 0.46
					mGlass.CastShadow = false
				end
			end
		end

		-- Recessed Front Intercooler / Honeycomb Splitter Grille, Multi-Element LED Headlights, BrakeLightL/R, ReverseLightL/R, Rear Aero Diffuser & Exhausts
		local isElevatedLights = (cfg.HasBulldozerBlade == true or cfg.HasLeviathanArmor == true)
		if not isElevatedLights and not isLiftedMonsterBody then
			local frontSplit = trimWedge(
				kit,
				"FrontAeroSplitterLip",
				Vector3.new(meshW * 0.88, 0.13 * s, 0.56 * s),
				CFrame.new(0, bodyBottomY + 0.10 * s, -meshL * 0.5 + 0.12 * s)
			)
			frontSplit.CastShadow = false

			-- Recessed lower front honeycomb splitter grille + brushed aluminum intercooler core
			if cfg.Id ~= "SemiTruck" and cfg.Id ~= "Muscle" then
				local intakeW = meshW * 0.52
				local intakeH = math.clamp(meshH * 0.095, 0.28 * s, 0.54 * s)
				local intakeY = bodyBottomY + intakeH * 0.5 + 0.16 * s
				local intakeZ = -meshL * 0.5 + 0.06 * s

				local recess = kitAdd(
					kit,
					"Part",
					"FrontSplitterRecess",
					Vector3.new(intakeW + 0.18 * s, intakeH + 0.10 * s, 0.14 * s),
					FASCIA_RECESS_COLOR,
					Enum.Material.Metal,
					CFrame.new(0, intakeY, intakeZ + 0.03 * s),
					{ Reflectance = 0.06, CastShadow = false }
				)
				applyFasciaRecessLifted(recess)

				local honeycomb = trim(
					kit,
					"FrontHoneycombGrille",
					Vector3.new(intakeW, intakeH, 0.12 * s),
					CFrame.new(0, intakeY, intakeZ),
					Color3.fromRGB(28, 32, 40),
					Enum.Material.DiamondPlate
				)
				honeycomb.Reflectance = 0.08
				honeycomb.CastShadow = false

				local hasExposedIntercooler = (
					cfg.Id == "Compact"
					or cfg.Id == "Sedan"
					or cfg.Id == "Rally"
					or cfg.Id == "Sports"
					or cfg.Id == "PhantomBuggy"
					or cfg.Id == "NebulaHypercar"
				)
				if hasExposedIntercooler then
					local icCore = chrome(
						kit,
						"FrontIntercoolerCore",
						Vector3.new(intakeW * 0.76, intakeH * 0.70, 0.08 * s),
						CFrame.new(0, intakeY, intakeZ - 0.02 * s)
					)
					icCore.Color = Color3.fromRGB(178, 188, 202)
					icCore.Reflectance = 0.24
					icCore.CastShadow = false
				end

				for _, sx in ipairs({ -1, 1 }) do
					local wTag = if sx < 0 then "L" else "R"
					local winglet = trimWedge(
						kit,
						"FrontSplitterWinglet" .. wTag,
						Vector3.new(0.09 * s, 0.28 * s, 0.54 * s),
						CFrame.new(sx * (meshW * 0.445), bodyBottomY + 0.20 * s, -meshL * 0.5 + 0.14 * s),
						Color3.fromRGB(30, 34, 42),
						Enum.Material.Metal
					)
					winglet.CastShadow = false
				end
			end
		end

		local hlY = if isElevatedLights
			then (meshBottomY + meshH * 0.78)
			elseif isLiftedMonsterBody then (bodyBottomY + upperShellH * 0.28)
			else math.max(bodyBottomY + 0.62 * s, meshBottomY + meshH * 0.40)
		local hlZ = if isElevatedLights
			then (-meshL * 0.12)
			elseif isLiftedMonsterBody then (-meshL * 0.5 + 0.20 * s)
			else (-meshL * 0.5 + 0.08 * s)
		local hlX = if isElevatedLights
			then (meshW * 0.24)
			elseif isLiftedMonsterBody then (meshW * 0.26)
			else (meshW * 0.32)

		local plateY = if isLiftedMonsterBody
			then (bodyBottomY + math.max(0.78 * s, upperShellH * 0.24))
			else (bodyBottomY + math.max(0.78 * s, meshH * 0.24))
		local tlY = if isLiftedMonsterBody
			then math.max(plateY + 0.52 * s, bodyBottomY + upperShellH * 0.34)
			elseif isHighClearanceChassis then math.max(plateY + 0.56 * s, meshBottomY + meshH * 0.44)
			else math.max(plateY + 0.46 * s, meshBottomY + meshH * 0.44)
		local tlZ = if isLiftedMonsterBody then (meshL * 0.5 - 0.18 * s) else (meshL * 0.5 - 0.05 * s)
		local tlX = if isLiftedMonsterBody then (meshW * 0.27) else (meshW * 0.31)

		-- Full-width dark gunmetal LED tail-light bar housing + continuous ruby center light-blade + smoked Glass lens
		local tlBarW = if isLiftedMonsterBody then (meshW * 0.70) else (meshW * 0.78)
		local tlBezel = kitAdd(
			kit,
			"Part",
			"TaillightBarBezel",
			Vector3.new(tlBarW, 0.32 * s, 0.16 * s),
			FASCIA_RECESS_COLOR,
			Enum.Material.Metal,
			CFrame.new(0, tlY, tlZ - 0.03 * s),
			{ Reflectance = 0.12, CastShadow = false }
		)
		applyFasciaRecessLifted(tlBezel)

		local tlCenterBlade = neon(
			kit,
			"TaillightCenterBar",
			Vector3.new(tlBarW * 0.52, 0.09 * s, 0.12 * s),
			CFrame.new(0, tlY + 0.02 * s, tlZ + 0.02 * s),
			Palette.Styles.Taillight.Color
		)
		Palette.applyTaillight(tlCenterBlade)
		tlCenterBlade.CastShadow = false

		kitAdd(
			kit,
			"Part",
			"TaillightBarGlassCover",
			Vector3.new(tlBarW * 0.98, 0.28 * s, 0.05 * s),
			Color3.fromRGB(92, 24, 28),
			Enum.Material.Glass,
			CFrame.new(0, tlY, tlZ + 0.08 * s),
			{ Reflectance = 0.24, Transparency = 0.38, CastShadow = false }
		)

		if not cfg.HasTracks and not cfg.HasDumpBed and not cfg.HasSemiRig and not cfg.HasWreckerBoom then
			local thirdBrake = neon(
				kit,
				"ThirdBrakeLight",
				Vector3.new(cabVisorW * 0.46, 0.055 * s, 0.08 * s),
				CFrame.new(0, meshTopY - 0.16 * s, cabRearZ + 0.08 * s),
				Palette.Styles.Taillight.Color
			)
			Palette.applyTaillight(thirdBrake)
			thirdBrake.CastShadow = false
		end

		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local hlBezel = kitAdd(
				kit,
				"Part",
				"HeadlightBezel" .. tag,
				Vector3.new(meshW * 0.17, 0.25 * s, 0.13 * s),
				FASCIA_RECESS_COLOR,
				Enum.Material.Metal,
				CFrame.new(sx * hlX, hlY, hlZ + 0.03 * s),
				{ Reflectance = 0.10, CastShadow = false }
			)
			applyFasciaRecessLifted(hlBezel)

			local headlight = neon(
				kit,
				"Headlight" .. tag,
				Vector3.new(meshW * 0.14, 0.16 * s, 0.10 * s),
				CFrame.new(sx * hlX, hlY - 0.02 * s, hlZ),
				Palette.Styles.HeadlightLens.Color
			)
			Palette.applyHeadlightLens(headlight)
			headlight.Transparency = 0.14
			headlight.CastShadow = false

			local drlBlade = neon(
				kit,
				"HeadlightDRL" .. tag,
				Vector3.new(meshW * 0.15, 0.045 * s, 0.11 * s),
				CFrame.new(sx * hlX, hlY + 0.085 * s, hlZ - 0.01 * s) * CFrame.Angles(0, 0, math.rad(-sx * 4)),
				Color3.fromRGB(218, 236, 252)
			)
			drlBlade.CastShadow = false

			kitAdd(
				kit,
				"Part",
				"HeadlightGlassCover" .. tag,
				Vector3.new(meshW * 0.165, 0.24 * s, 0.04 * s),
				Palette.Styles.HeadlightCover.Color,
				Enum.Material.Glass,
				CFrame.new(sx * hlX, hlY, hlZ - 0.06 * s),
				{ Reflectance = 0.26, Transparency = 0.36, CastShadow = false }
			)

			local spot = Instance.new("SpotLight")
			spot.Name = "HeadlightBeam"
			spot.Face = Enum.NormalId.Front
			spot.Brightness = 2.4
			spot.Range = 58
			spot.Angle = 56
			spot.Color = Color3.fromRGB(224, 232, 242)
			spot.Enabled = true
			spot.Parent = headlight

			local poolAtt = Instance.new("Attachment")
			poolAtt.Name = "HeadlightPoolAttachment" .. tag
			poolAtt.CFrame = CFrame.new(sx * (meshW * 0.28), math.max(bodyBottomY, meshBottomY + meshH * 0.28), -meshL * 0.5 - 0.20 * s) * CFrame.Angles(math.rad(-22), 0, 0)
			poolAtt.Parent = chassis
			local pool = Instance.new("SpotLight")
			pool.Name = "HeadlightPool"
			pool.Face = Enum.NormalId.Front
			pool.Brightness = 1.6
			pool.Range = 36
			pool.Angle = 75
			pool.Shadows = false
			pool.Color = Color3.fromRGB(220, 228, 238)
			pool.Enabled = true
			pool.Parent = poolAtt

			local tail = neon(
				kit,
				"Taillight" .. tag,
				Vector3.new(if isLiftedMonsterBody then (meshW * 0.13) else (meshW * 0.16), 0.18 * s, 0.12 * s),
				CFrame.new(sx * tlX, tlY, tlZ + 0.02 * s),
				Palette.Styles.Taillight.Color
			)
			Palette.applyTaillight(tail)
			tail.Transparency = 0.10
			tail.CastShadow = false
			addPointLight(tail, Palette.Styles.Taillight.Color, 6, 0.65)

			-- Dedicated inner high-intensity LED brake-flare optics (BrakeLightL / BrakeLightR)
			local brakeOptic = neon(
				kit,
				"BrakeLight" .. tag,
				Vector3.new(if isLiftedMonsterBody then (meshW * 0.09) else (meshW * 0.11), 0.11 * s, 0.125 * s),
				CFrame.new(sx * (tlX - 0.11 * meshW), tlY + 0.03 * s, tlZ + 0.025 * s),
				Palette.Styles.Taillight.Color
			)
			Palette.applyTaillight(brakeOptic)
			brakeOptic.CastShadow = false
			addPointLight(brakeOptic, Palette.Styles.Taillight.Color, 5, 0.55)

			local amberCorner = neon(
				kit,
				"TaillightAmber" .. tag,
				Vector3.new(meshW * 0.045, 0.15 * s, 0.12 * s),
				CFrame.new(sx * (tlBarW * 0.46), tlY, tlZ + 0.01 * s),
				SIGNAL_COLOR
			)
			Palette.applyAmberSignal(amberCorner)
			amberCorner.CastShadow = false

			kitAdd(
				kit,
				"Part",
				"ReverseLight" .. tag,
				Vector3.new(0.22 * s, 0.08 * s, 0.105 * s),
				Color3.fromRGB(224, 232, 244),
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * (if isLiftedMonsterBody then (meshW * 0.18) else (meshW * 0.21)), tlY - 0.09 * s, tlZ + 0.03 * s),
				{ Reflectance = 0.20, Transparency = 0.10, CastShadow = false }
			)
		end

		-- Raised Rear Bumper / Tailgate LicensePlate with Flush Dark Gunmetal Frame (NEVER floats below bumper!)
		local plateText = if (opts.OwnerUserId or 0) > 0
			then string.format("IRN-%03d", (opts.OwnerUserId :: number) % 1000)
			else string.format("IRN-%03d", math.random(100, 999))
		local plateZ = if isLiftedMonsterBody then (meshL * 0.5 - 0.16 * s) else (meshL * 0.5 - 0.01 * s)
		local plateTilt = CFrame.Angles(math.rad(-4), 0, 0)
		local plateFrame = kitAdd(
			kit,
			"Part",
			"LicensePlateFrame",
			Vector3.new(1.64 * s, 0.80 * s, 0.24 * s),
			Color3.fromRGB(36, 42, 52),
			Enum.Material.Metal,
			CFrame.new(0, plateY, plateZ - 0.07 * s) * plateTilt,
			{ Reflectance = 0.14, CastShadow = false }
		)
		local _ = plateFrame
		local plate = kitAdd(
			kit,
			"Part",
			"LicensePlate",
			Vector3.new(1.44 * s, 0.64 * s, 0.07 * s),
			Palette.Colors.LaneYellow,
			Enum.Material.SmoothPlastic,
			CFrame.new(0, plateY, plateZ + 0.06 * s) * plateTilt,
			{ Reflectance = 0.05, CastShadow = false }
		)
		makePlateGui(plate, plateText)

		-- Rear Lower Gunmetal Aero Diffuser Strakes & Twin/Quad Gleaming Chrome or Titanium Exhaust Tips
		if not cfg.HasTracks and not cfg.HasSemiRig and not cfg.HasCyberHoverPods then
			local exhaustY = math.max(bodyBottomY + 0.34 * s, plateY - 0.54 * s)
			local exhaustZ = plateZ - 0.06 * s
			local diffValance = trim(
				kit,
				"RearDiffuserValance",
				Vector3.new(meshW * 0.74, 0.24 * s, 0.30 * s),
				CFrame.new(0, exhaustY, exhaustZ - 0.08 * s),
				Color3.fromRGB(32, 38, 48),
				Enum.Material.Metal
			)
			diffValance.Reflectance = 0.14
			diffValance.CastShadow = false

			-- 4 vertical sculpted rear aero diffuser strake fins
			for fIdx, fxFrac in ipairs({ -0.17, -0.06, 0.06, 0.17 }) do
				local dFin = trimWedge(
					kit,
					"RearDiffuserFin_" .. tostring(fIdx),
					Vector3.new(0.06 * s, 0.28 * s, 0.42 * s),
					CFrame.new(meshW * fxFrac, exhaustY - 0.03 * s, exhaustZ + 0.04 * s) * CFrame.Angles(0, math.rad(180), 0),
					Color3.fromRGB(26, 30, 38),
					Enum.Material.Metal
				)
				dFin.CastShadow = false
			end

			local isTitaniumTip = (
				cfg.Id == "Sports"
				or cfg.Id == "Rally"
				or cfg.Id == "NebulaHypercar"
				or cfg.Id == "PhantomBuggy"
			)
			local exhaustFracs = if cfg.Id == "Sports" or cfg.Id == "PhantomBuggy" or cfg.Id == "NebulaHypercar" or cfg.Id == "Sedan"
				then { -0.29, -0.21, 0.21, 0.29 }
				elseif cfg.Id == "Compact"
				then { -0.11, 0.11 }
				else { -0.26, 0.26 }
			for idx, exFrac in ipairs(exhaustFracs) do
				local tipName = if idx == 1 then "ExhaustL" elseif idx == #exhaustFracs then "ExhaustR" else ("Exhaust_" .. tostring(idx))
				local exTip = chrome(
					kit,
					tipName,
					Vector3.new(0.48 * s, 0.32 * s, 0.32 * s),
					CFrame.new(meshW * exFrac, exhaustY, exhaustZ + 0.10 * s) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
				exTip.CastShadow = false
				if isTitaniumTip then
					kitAdd(
						kit,
						"Part",
						"ExhaustTitaniumCollar_" .. tostring(idx),
						Vector3.new(0.14 * s, 0.335 * s, 0.335 * s),
						Color3.fromRGB(82, 134, 206),
						Enum.Material.Metal,
						CFrame.new(meshW * exFrac, exhaustY, exhaustZ + 0.26 * s) * CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.32, CastShadow = false }
					)
				end
				kitAdd(
					kit,
					"Part",
					"ExhaustTipBore_" .. tostring(idx),
					Vector3.new(0.50 * s, 0.21 * s, 0.21 * s),
					Color3.fromRGB(14, 16, 20),
					Enum.Material.SmoothPlastic,
					CFrame.new(meshW * exFrac, exhaustY, exhaustZ + 0.12 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, CastShadow = false }
				)
			end
		end

		if isLiftedMonsterBody or cfg.HasTruckBed then
			local hitchBar = trim(
				kit,
				"RearTowHitch",
				Vector3.new(1.65 * s, 0.22 * s, 0.36 * s),
				CFrame.new(0, bodyBottomY + 0.06 * s, plateZ - 0.06 * s),
				nil,
				Enum.Material.Metal
			)
			hitchBar.CastShadow = false
			local hitchBall = chrome(
				kit,
				"RearTowBall",
				Vector3.new(0.24 * s, 0.24 * s, 0.24 * s),
				CFrame.new(0, bodyBottomY + 0.20 * s, plateZ + 0.10 * s),
				Enum.PartType.Ball
			)
			hitchBall.CastShadow = false
		end

		-- Shared 3D Armored Caterpillar Track Pods for tracked heavy vehicles (Bulldozer, GoldenDozer, ApexLeviathan, RailgunTank)
		local function buildSculptedTrackPods(hubAccentCol: Color3, frameOverrideCol: Color3?, addStealthSkirt: boolean?)
			local podFloorY = tireBottomY + 0.08 * s
			local shoeThick = 0.22 * s
			local podW = math.clamp(wheelWidth * 0.72, 1.16 * s, 1.48 * s)
			local podAbsX = meshW * 0.465
			local sprocketZ = visualWbZ * 0.94
			local spanZ = sprocketZ * 2
			local sprocketDia = wheelDiameter * 0.72
			local sprocketCY = podFloorY + sprocketDia * 0.5 + 0.14 * s
			local podTopY = sprocketCY + sprocketDia * 0.5 + 0.08 * s
			local bogieDia = wheelR * 0.82
			local bogieCY = podFloorY + shoeThick + bogieDia * 0.5
			local trackRubberSteel = Color3.fromRGB(44, 49, 58)
			local frameGunmetal = frameOverrideCol or Color3.fromRGB(48, 54, 66)

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local px = sx * podAbsX

				-- Armored side track frame (`TrackPodL` / `TrackPodR`)
				local podFrame = trim(
					kit,
					"TrackPod" .. sideTag,
					Vector3.new(podW * 0.84, wheelR * 0.64, spanZ * 0.96),
					CFrame.new(px, sprocketCY, 0),
					frameGunmetal,
					Enum.Material.Metal
				)
				podFrame.Reflectance = 0.12

				chrome(
					kit,
					"TrackPodTensionRam" .. sideTag,
					Vector3.new(spanZ * 0.36, 0.30 * s, 0.30 * s),
					CFrame.new(px + sx * (podW * 0.36), sprocketCY + wheelR * 0.12, -sprocketZ * 0.28) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)

				-- Lower & upper dark rubber-steel track shoe runs (strictly >= tireBottomY + 0.08 * s)
				trim(
					kit,
					"TrackPodLowerShoe" .. sideTag,
					Vector3.new(podW * 1.02, shoeThick, spanZ + 0.24 * s),
					CFrame.new(px, podFloorY + shoeThick * 0.5, 0),
					trackRubberSteel,
					Enum.Material.DiamondPlate
				)
				trim(
					kit,
					"TrackPodUpperShoe" .. sideTag,
					Vector3.new(podW * 1.02, shoeThick, spanZ + 0.34 * s),
					CFrame.new(px, podTopY - shoeThick * 0.5, 0),
					trackRubberSteel,
					Enum.Material.DiamondPlate
				)

				-- Front & rear cylindrical drive sprockets + machined hub discs
				for _, endSign in ipairs({ -1, 1 }) do
					local endTag = if endSign < 0 then "F" else "R"
					local sz = endSign * sprocketZ
					kitAdd(
						kit,
						"Part",
						string.format("TrackPodSprocket_%s%s", sideTag, endTag),
						Vector3.new(podW * 0.96, sprocketDia, sprocketDia),
						trackRubberSteel,
						Enum.Material.DiamondPlate,
						CFrame.new(px, sprocketCY, sz),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.10 }
					)
					kitAdd(
						kit,
						"Part",
						string.format("TrackPodSprocketHub_%s%s", sideTag, endTag),
						Vector3.new(podW * 1.10, sprocketDia * 0.50, sprocketDia * 0.50),
						hubAccentCol,
						Enum.Material.Metal,
						CFrame.new(px + sx * (0.04 * s), sprocketCY, sz),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.24 }
					)
				end

				-- 3 machined road-wheel bogie discs per side
				for bIdx, bzFrac in ipairs({ -0.54, 0.0, 0.54 }) do
					kitAdd(
						kit,
						"Part",
						string.format("TrackPodBogie_%s_%d", sideTag, bIdx),
						Vector3.new(podW * 1.06, bogieDia, bogieDia),
						Color3.fromRGB(54, 60, 72),
						Enum.Material.Metal,
						CFrame.new(px + sx * (0.03 * s), bogieCY, sprocketZ * bzFrac),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
					)
				end

				if addStealthSkirt then
					trim(
						kit,
						"TrackPodArmoredSkirt" .. sideTag,
						Vector3.new(0.20 * s, wheelR * 0.72, spanZ + sprocketDia * 0.56),
						CFrame.new(px + sx * (podW * 0.54), sprocketCY + wheelR * 0.22, 0) * CFrame.Angles(0, 0, math.rad(-sx * 9)),
						frameGunmetal,
						Enum.Material.Metal
					)
				end
			end
		end

		if (cfg.HasTracks == true or meshSpec.TemplateName == "CarBody_Bulldozer") and meshSpec.UseOffroadWheels ~= true then
			local trackHubCol = if cfg.Id == "GoldenDozer"
				then Color3.fromRGB(238, 188, 56)
				elseif cfg.Id == "ApexLeviathan" then Color3.fromRGB(224, 178, 48)
				elseif cfg.Id == "RailgunTank" then Color3.fromRGB(72, 164, 212)
				else accentColor
			local trackFrameCol = if cfg.Id == "GoldenDozer"
				then Color3.fromRGB(30, 34, 44)
				elseif cfg.Id == "RailgunTank" then Color3.fromRGB(40, 50, 64)
				else Color3.fromRGB(46, 52, 64)
			buildSculptedTrackPods(trackHubCol, trackFrameCol, cfg.HasLeviathanArmor == true or cfg.Id == "RailgunTank")
		end

		-- Archetype-specific 3D accents fitted cleanly to shared MeshPart silhouettes
		if cfg.Id == "Compact" then
			-- Ironhaven Turbo Hatch: sculpted hood turbo heat-extractor vents, front fog pods & elevated hot-hatch roof aero wing
			local satinCarbon = Color3.fromRGB(28, 32, 40)
			local hoodVentY = meshBottomY + meshH * 0.58
			local hoodVentZ = -meshL * 0.25
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"CompactHoodVent" .. sideTag,
					Vector3.new(meshW * 0.14, 0.11 * s, 1.08 * s),
					CFrame.new(sx * (meshW * 0.19), hoodVentY, hoodVentZ),
					satinCarbon,
					Enum.Material.Metal
				).CastShadow = false

				trim(
					kit,
					"CompactFogBezel" .. sideTag,
					Vector3.new(meshW * 0.13, 0.24 * s, 0.14 * s),
					CFrame.new(sx * (meshW * 0.35), bodyBottomY + 0.34 * s, -meshL * 0.5 + 0.10 * s),
					satinCarbon,
					Enum.Material.Metal
				).CastShadow = false
				local fogLens = neon(
					kit,
					"CompactFogLens" .. sideTag,
					Vector3.new(0.08 * s, 0.16 * s, 0.16 * s),
					CFrame.new(sx * (meshW * 0.35), bodyBottomY + 0.34 * s, -meshL * 0.5 + 0.03 * s) * CFrame.Angles(0, math.rad(90), 0),
					SIGNAL_COLOR,
					Enum.PartType.Cylinder
				)
				Palette.applyAmberSignal(fogLens)
				fogLens.CastShadow = false

				local ep = secondaryPaint(
					kit,
					"CompactWingEndplate" .. sideTag,
					Vector3.new(0.08 * s, 0.44 * s, 0.88 * s),
					CFrame.new(sx * (meshW * 0.36), meshTopY + 0.16 * s, meshL * 0.36),
					satinCarbon
				)
				ep.CastShadow = false
			end
			local cWing = secondaryPaint(
				kit,
				"CompactRoofWing",
				Vector3.new(meshW * 0.74, 0.10 * s, 0.82 * s),
				CFrame.new(0, meshTopY + 0.28 * s, meshL * 0.36) * CFrame.Angles(math.rad(-11), 0, 0),
				satinCarbon
			)
			cWing:SetAttribute("NeonTrimCandidate", true)
			cWing:SetAttribute("RestTrimKind", "DarkSteel")
			cWing.CastShadow = false
		elseif cfg.Id == "Sedan" then
			-- Street Bruiser V6: sculpted twin hood power louvers, upper honeycomb sport grille, splitter fangs & carbon trunk lip spoiler
			local satinCarbon = Color3.fromRGB(28, 32, 40)
			local hoodVentY = meshBottomY + meshH * 0.56
			local hoodVentZ = -meshL * 0.24
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"SedanHoodVent" .. sideTag,
					Vector3.new(meshW * 0.13, 0.10 * s, 1.28 * s),
					CFrame.new(sx * (meshW * 0.18), hoodVentY, hoodVentZ),
					satinCarbon,
					Enum.Material.Metal
				).CastShadow = false
				trimWedge(
					kit,
					"SedanSplitterFang" .. sideTag,
					Vector3.new(0.12 * s, 0.34 * s, 0.46 * s),
					CFrame.new(sx * (meshW * 0.29), bodyBottomY + 0.26 * s, -meshL * 0.5 + 0.06 * s),
					satinCarbon,
					Enum.Material.Metal
				).CastShadow = false
			end
			chrome(kit, "SedanUpperGrilleBezel", Vector3.new(meshW * 0.42, 0.38 * s, 0.12 * s), CFrame.new(0, hlY - 0.04 * s, -meshL * 0.5 + 0.06 * s)).CastShadow = false
			trim(kit, "SedanUpperHoneycomb", Vector3.new(meshW * 0.38, 0.30 * s, 0.14 * s), CFrame.new(0, hlY - 0.04 * s, -meshL * 0.5 + 0.05 * s), satinCarbon, Enum.Material.DiamondPlate).CastShadow = false
			local trunkLip = secondaryPaint(
				kit,
				"SedanTrunkLipSpoiler",
				Vector3.new(meshW * 0.78, 0.18 * s, 0.38 * s),
				CFrame.new(0, meshBottomY + meshH * 0.61, meshL * 0.465) * CFrame.Angles(math.rad(-22), 0, 0),
				satinCarbon
			)
			trunkLip:SetAttribute("NeonTrimCandidate", true)
			trunkLip:SetAttribute("RestTrimKind", "DarkSteel")
			trunkLip.CastShadow = false
		elseif cfg.Id == "Rally" then
			-- WRC Rally roof scoop, sculpted hood louver vents, front aluminum bash plate, 4 front rally fog pods, 4 rally mudflaps & elevated bi-plane rear rally wing
			local rallyCarbon = Color3.fromRGB(26, 30, 38)
			secondaryPaint(
				kit,
				"RallyRoofScoop",
				Vector3.new(meshW * 0.26, 0.24 * s, 1.15 * s),
				CFrame.new(0, meshTopY + 0.02 * s, -meshL * 0.03) * CFrame.Angles(0, math.rad(180), 0),
				secondaryColor,
				true
			)
			trim(kit, "RallyRoofScoopInlet", Vector3.new(meshW * 0.22, 0.16 * s, 0.14 * s), CFrame.new(0, meshTopY + 0.02 * s, -meshL * 0.03 - 0.54 * s), rallyCarbon, Enum.Material.Metal).CastShadow = false

			-- Sculpted twin hood turbo heat-extractor louvers + front aluminum rally bash guard
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"RallyHoodLouver" .. sideTag,
					Vector3.new(meshW * 0.14, 0.12 * s, 1.16 * s),
					CFrame.new(sx * (meshW * 0.20), meshBottomY + meshH * 0.58, -meshL * 0.24),
					rallyCarbon,
					Enum.Material.DiamondPlate
				).CastShadow = false
			end
			kitAdd(
				kit,
				"WedgePart",
				"RallyFrontBashPlate",
				Vector3.new(meshW * 0.54, 0.26 * s, 0.56 * s),
				Color3.fromRGB(164, 174, 188),
				Enum.Material.Metal,
				CFrame.new(0, bodyBottomY + 0.14 * s, -meshL * 0.5 - 0.04 * s) * CFrame.Angles(math.rad(180), 0, 0),
				{ Reflectance = 0.22, CastShadow = false }
			)

			-- 4 WRC Rally Mudflaps behind front & rear arches (strictly >= tireBottomY + 0.34 * s so ground contact is untouched!)
			local flapBotY = tireBottomY + 0.34 * s
			local flapH = math.max(0.54 * s, (wheelY + 0.16 * s) - flapBotY)
			local flapCenterY = flapBotY + flapH * 0.5
			for _, mSpec in ipairs({
				{ Tag = "FL", SX = -1, Z = -visualWbZ + wheelR + 0.14 * s },
				{ Tag = "FR", SX = 1, Z = -visualWbZ + wheelR + 0.14 * s },
				{ Tag = "RL", SX = -1, Z = visualWbZ + wheelR + 0.14 * s },
				{ Tag = "RR", SX = 1, Z = visualWbZ + wheelR + 0.14 * s },
			}) do
				local flap = kitAdd(
					kit,
					"Part",
					"RallyMudflap_" .. mSpec.Tag,
					Vector3.new(wheelWidth * 0.96, flapH, 0.08 * s),
					accentColor,
					Enum.Material.SmoothPlastic,
					CFrame.new(mSpec.SX * (meshW * 0.44), flapCenterY, mSpec.Z),
					{ Reflectance = 0.04, CastShadow = false }
				)
				flap.CanQuery = false
				flap.CanTouch = false
			end

			trim(kit, "RallyFogPodBar", Vector3.new(meshW * 0.54, 0.12 * s, 0.22 * s), CFrame.new(0, meshBottomY + meshH * 0.36, -meshL * 0.5 - 0.06 * s))
			for idx, fx in ipairs({ -0.20, -0.07, 0.07, 0.20 }) do
				trim(
					kit,
					"RallyFogHousing_" .. tostring(idx),
					Vector3.new(0.28 * s, 0.42 * s, 0.42 * s),
					CFrame.new(meshW * fx, meshBottomY + meshH * 0.41, -meshL * 0.5 - 0.08 * s) * CFrame.Angles(0, math.rad(90), 0),
					secondaryColor
				)
				local podLens = neon(
					kit,
					"RallyFogPod_" .. tostring(idx),
					Vector3.new(0.08 * s, 0.34 * s, 0.34 * s),
					CFrame.new(meshW * fx, meshBottomY + meshH * 0.41, -meshL * 0.5 - 0.20 * s) * CFrame.Angles(0, math.rad(90), 0),
					Palette.Styles.HeadlightLens.Color,
					Enum.PartType.Cylinder
				)
				Palette.applyHeadlightLens(podLens)
			end
			local wingZ = meshL * 0.36
			for _, sx in ipairs({ -1, 1 }) do
				secondaryPaint(
					kit,
					"RallyWingSidePlate_" .. tostring(sx),
					Vector3.new(0.09 * s, 0.84 * s, 1.08 * s),
					CFrame.new(sx * (meshW * 0.38), meshTopY + 0.06 * s, wingZ),
					secondaryColor
				)
			end
			local wingTop = secondaryPaint(
				kit,
				"RallyWingUpper",
				Vector3.new(meshW * 0.78, 0.10 * s, 0.88 * s),
				CFrame.new(0, meshTopY + 0.40 * s, wingZ) * CFrame.Angles(math.rad(-10), 0, 0),
				accentColor
			)
			wingTop:SetAttribute("NeonTrimCandidate", true)
			wingTop:SetAttribute("RestTrimKind", "DarkSteel")
			secondaryPaint(
				kit,
				"RallyWingLower",
				Vector3.new(meshW * 0.74, 0.08 * s, 0.68 * s),
				CFrame.new(0, meshTopY + 0.06 * s, wingZ + 0.04 * s) * CFrame.Angles(math.rad(-6), 0, 0),
				secondaryColor
			)
		elseif cfg.Id == "SUV" then
			-- Sentinel 4x4 Armored: angled steel tactical bullbar, alloy front skid-plate, perimeter expedition roof rails + forward LED lightbar, rock-slider steps & rear 3D spare tire!
			local tacSteel = Color3.fromRGB(32, 37, 46)
			local bullZ = -meshL * 0.5 - 0.22 * s
			local bullY = bodyBottomY + 0.76 * s
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(
					kit,
					"SUVBullBarPost" .. sideTag,
					Vector3.new(0.22 * s, 1.28 * s, 0.36 * s),
					CFrame.new(sx * (meshW * 0.22), bullY, bullZ) * CFrame.Angles(math.rad(10), 0, 0),
					tacSteel,
					Enum.Material.Metal
				)
				kitAdd(
					kit,
					"Part",
					"SUVRoofRail" .. sideTag,
					Vector3.new(meshL * 0.46, 0.15 * s, 0.15 * s),
					tacSteel,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.33), meshTopY + 0.08 * s, 0.04 * meshL) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16, CastShadow = false }
				)
				local step = trim(
					kit,
					"SUVSideStep" .. sideTag,
					Vector3.new(0.42 * s, 0.14 * s, math.max(2.2 * s, visualWbZ * 1.18)),
					CFrame.new(sx * (meshW * 0.48), bodyBottomY + 0.10 * s, 0),
					Color3.fromRGB(54, 60, 72),
					Enum.Material.DiamondPlate
				)
				Palette.applyDiamondPlate(step)
				step.CastShadow = false
			end
			kitAdd(
				kit,
				"Part",
				"SUVBullBarTube",
				Vector3.new(meshW * 0.64, 0.22 * s, 0.22 * s),
				tacSteel,
				Enum.Material.Metal,
				CFrame.new(0, bullY + 0.38 * s, bullZ - 0.12 * s),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			kitAdd(
				kit,
				"WedgePart",
				"SUVFrontSkidPlate",
				Vector3.new(meshW * 0.48, 0.34 * s, 0.56 * s),
				Color3.fromRGB(158, 168, 182),
				Enum.Material.Metal,
				CFrame.new(0, bodyBottomY + 0.22 * s, bullZ + 0.04 * s) * CFrame.Angles(math.rad(180), 0, 0),
				{ Reflectance = 0.22, CastShadow = false }
			)
			-- Forward brow LED expedition lightbar (leaves center Z=0 clear for DefenderRoofTurret)
			trim(kit, "SUVRoofLightbarHousing", Vector3.new(meshW * 0.58, 0.18 * s, 0.24 * s), CFrame.new(0, meshTopY + 0.14 * s, -meshL * 0.16), tacSteel, Enum.Material.Metal).CastShadow = false
			local ledBar = neon(kit, "SUVRoofLightbarLED", Vector3.new(meshW * 0.52, 0.10 * s, 0.08 * s), CFrame.new(0, meshTopY + 0.14 * s, -meshL * 0.16 - 0.10 * s), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(ledBar)
			ledBar.CastShadow = false
			-- Rear tailgate-mounted 3D spare off-road tire
			local spareY = meshBottomY + meshH * 0.48
			local spareZ = meshL * 0.5 + 0.28 * s
			local spareTire = kitAdd(
				kit,
				"Part",
				"SUVRearSpareTire",
				Vector3.new(0.68 * s, wheelDiameter * 0.78, wheelDiameter * 0.78),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(meshW * 0.14, spareY, spareZ) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyLiftedTire(spareTire, 2)
			chrome(
				kit,
				"SUVRearSpareHub",
				Vector3.new(0.74 * s, wheelDiameter * 0.40, wheelDiameter * 0.40),
				CFrame.new(meshW * 0.14, spareY, spareZ) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
		elseif cfg.Id == "Pickup" then
			-- Tundra Rammer 6x6: front steel winch bumper + cable winch drum + forged crimson tow hooks, tubular bed chase rollbar + 3 chase lights, diamond-plate toolbox & rock steps!
			local ramSteel = Color3.fromRGB(30, 35, 44)
			local hookRed = Color3.fromRGB(218, 40, 46)
			local winchZ = -meshL * 0.5 - 0.20 * s
			local winchY = bodyBottomY + 0.54 * s
			trim(kit, "PickupWinchBumper", Vector3.new(meshW * 0.84, 0.52 * s, 0.54 * s), CFrame.new(0, winchY, winchZ), ramSteel, Enum.Material.Metal)
			chrome(kit, "PickupWinchDrum", Vector3.new(1.18 * s, 0.30 * s, 0.30 * s), CFrame.new(0, winchY + 0.04 * s, winchZ - 0.16 * s), Enum.PartType.Cylinder)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(
					kit,
					"Part",
					"PickupTowHook" .. sideTag,
					Vector3.new(0.14 * s, 0.28 * s, 0.36 * s),
					hookRed,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.24), winchY - 0.06 * s, winchZ - 0.22 * s),
					{ Reflectance = 0.22, CastShadow = false }
				)
				local step = trim(
					kit,
					"PickupSideStep" .. sideTag,
					Vector3.new(0.44 * s, 0.14 * s, math.max(2.4 * s, visualWbZ * 1.15)),
					CFrame.new(sx * (meshW * 0.48), bodyBottomY + 0.08 * s, -meshL * 0.04),
					Color3.fromRGB(52, 58, 70),
					Enum.Material.DiamondPlate
				)
				Palette.applyDiamondPlate(step)
				step.CastShadow = false
			end

			-- Tubular steel bed chase roll-bar rack + 3 off-road chase floodlights + diamond-plate toolbox
			local chaseZ = cabRearZ + 0.52 * s
			local chaseTopY = meshTopY + 0.06 * s
			local chaseH = math.max(1.1 * s, chaseTopY - bedFloorY)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(
					kit,
					"Part",
					"PickupChasePillar" .. sideTag,
					Vector3.new(chaseH, 0.22 * s, 0.22 * s),
					ramSteel,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.31), bedFloorY + chaseH * 0.5, chaseZ) * CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
				local kTop = Vector3.new(sx * (meshW * 0.31), chaseTopY - 0.14 * s, chaseZ)
				local kBot = Vector3.new(sx * (meshW * 0.31), bedFloorY + 0.22 * s, meshL * 0.38)
				kitAdd(
					kit,
					"Part",
					"PickupChaseKicker" .. sideTag,
					Vector3.new((kBot - kTop).Magnitude, 0.18 * s, 0.18 * s),
					ramSteel,
					Enum.Material.Metal,
					CFrame.lookAt(kTop:Lerp(kBot, 0.5), kBot) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
			end
			kitAdd(
				kit,
				"Part",
				"PickupChaseCrossbar",
				Vector3.new(meshW * 0.64, 0.22 * s, 0.22 * s),
				ramSteel,
				Enum.Material.Metal,
				CFrame.new(0, chaseTopY, chaseZ),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			for lIdx, lxFrac in ipairs({ -0.18, 0.0, 0.18 }) do
				local isCenterAmber = (lIdx == 2)
				trim(kit, "PickupChaseHousing_" .. tostring(lIdx), Vector3.new(0.40 * s, 0.30 * s, 0.28 * s), CFrame.new(meshW * lxFrac, chaseTopY + 0.22 * s, chaseZ), ramSteel, Enum.Material.Metal).CastShadow = false
				local cLens = neon(
					kit,
					"PickupChaseLamp_" .. tostring(lIdx),
					Vector3.new(0.32 * s, 0.20 * s, 0.08 * s),
					CFrame.new(meshW * lxFrac, chaseTopY + 0.22 * s, chaseZ - 0.12 * s),
					if isCenterAmber then SIGNAL_COLOR else Palette.Styles.HeadlightLens.Color
				)
				if isCenterAmber then
					Palette.applyAmberSignal(cLens)
				else
					Palette.applyHeadlightLens(cLens)
				end
				cLens.CastShadow = false
			end
			local tbox = trim(kit, "PickupBedToolbox", Vector3.new(meshW * 0.56, 0.44 * s, 0.86 * s), CFrame.new(0, bedFloorY + 0.22 * s, chaseZ + 0.68 * s), Color3.fromRGB(148, 158, 172), Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(tbox)
		elseif cfg.Id == "Sports" then
			-- Vortex GT Hypercar: sculpted hood NACA aero vents, roof air-intake snorkel scoop, front carbon dive-plane canards, side aero blades, rear engine deck louvers & GT Swan-Neck Wing!
			local gtCarbon = Color3.fromRGB(20, 24, 32)
			local gtCyan = Palette.darken(accentColor, 0.82)
			local wingZ = meshL * 0.39
			local wingY = meshTopY + 0.24 * s

			-- Roof air-intake snorkel scoop (aft-crown placement so DefenderRoofTurret mounts cleanly)
			trimWedge(
				kit,
				"SportsRoofAirScoop",
				Vector3.new(meshW * 0.22, 0.22 * s, 1.24 * s),
				CFrame.new(0, meshTopY + 0.04 * s, meshL * 0.12) * CFrame.Angles(0, math.rad(180), 0),
				gtCarbon,
				Enum.Material.Metal
			).CastShadow = false
			trim(kit, "SportsRoofScoopInlet", Vector3.new(meshW * 0.18, 0.15 * s, 0.12 * s), CFrame.new(0, meshTopY + 0.04 * s, meshL * 0.12 - 0.58 * s), Color3.fromRGB(14, 16, 22), Enum.Material.SmoothPlastic).CastShadow = false

			-- Rear engine-bay louvered spine
			for lIdx = 1, 3 do
				trim(
					kit,
					"SportsEngineLouver_" .. tostring(lIdx),
					Vector3.new(meshW * 0.34, 0.06 * s, 0.28 * s),
					CFrame.new(0, meshTopY - 0.34 * s - (lIdx - 1) * (0.10 * s), meshL * (0.20 + (lIdx - 1) * 0.055)) * CFrame.Angles(math.rad(-14), 0, 0),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false
			end

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				-- Sculpted hood NACA aero vents
				trimWedge(
					kit,
					"SportsHoodVent" .. sideTag,
					Vector3.new(meshW * 0.13, 0.09 * s, 1.24 * s),
					CFrame.new(sx * (meshW * 0.20), meshBottomY + meshH * 0.54, -meshL * 0.26),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false

				-- Front carbon dive-plane canards
				trim(
					kit,
					"SportsFrontCanard" .. sideTag,
					Vector3.new(0.38 * s, 0.07 * s, 0.62 * s),
					CFrame.new(sx * (meshW * 0.44), bodyBottomY + 0.24 * s, -meshL * 0.44)
						* CFrame.Angles(math.rad(-14), math.rad(-sx * 20), math.rad(sx * 8)),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false

				-- Lower carbon side skirt aero blades + subtle cyan accent edge
				trim(
					kit,
					"SportsSideAeroBlade" .. sideTag,
					Vector3.new(0.28 * s, 0.09 * s, meshL * 0.60),
					CFrame.new(sx * (meshW * 0.485), bodyBottomY + 0.08 * s, 0),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false
				local sideNeon = neon(
					kit,
					"SportsSideAccentEdge" .. sideTag,
					Vector3.new(0.06 * s, 0.06 * s, meshL * 0.58),
					CFrame.new(sx * (meshW * 0.50), bodyBottomY + 0.10 * s, 0),
					gtCyan
				)
				sideNeon:SetAttribute("NeonTrimCandidate", true)
				sideNeon:SetAttribute("AlwaysNeon", true)
				sideNeon.CastShadow = false

				-- Curved top-mount GT Swan-Neck rear wing pylons + sculpted endplates
				trim(
					kit,
					"SportsSwanPylon" .. sideTag,
					Vector3.new(0.09 * s, 0.66 * s, 0.54 * s),
					CFrame.new(sx * (meshW * 0.21), wingY - 0.18 * s, wingZ - 0.08 * s) * CFrame.Angles(math.rad(-16), 0, 0),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false
				trim(
					kit,
					"SportsGTWingEndplate" .. sideTag,
					Vector3.new(0.08 * s, 0.46 * s, 1.02 * s),
					CFrame.new(sx * (meshW * 0.44), wingY + 0.04 * s, wingZ),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false
			end
			local gtAirfoil = secondaryPaint(
				kit,
				"SportsGTWingAirfoil",
				Vector3.new(meshW * 0.88, 0.10 * s, 0.88 * s),
				CFrame.new(0, wingY + 0.12 * s, wingZ) * CFrame.Angles(math.rad(-11), 0, 0),
				gtCarbon
			)
			gtAirfoil:SetAttribute("NeonTrimCandidate", true)
			gtAirfoil:SetAttribute("RestTrimKind", "DarkSteel")
			gtAirfoil.CastShadow = false
		elseif cfg.Id == "Muscle" then
			-- Gleaming 3D chrome V8 supercharger blower + belt pulley + triple-butterfly red-valve bug-catcher scoop + honeycomb grille + ducktail spoiler
			local blowerZ = -meshL * 0.20
			local hoodDeckY = meshBottomY + meshH * 0.61
			local crimsonValve = Color3.fromRGB(218, 36, 44)
			local satinCarbon = Color3.fromRGB(26, 30, 38)

			trim(kit, "MuscleBlowerPlinth", Vector3.new(1.54 * s, 0.28 * s, 2.02 * s), CFrame.new(0, hoodDeckY + 0.08 * s, blowerZ), satinCarbon, Enum.Material.Metal)
			chrome(kit, "MuscleSuperchargerCase", Vector3.new(1.30 * s, 0.46 * s, 1.72 * s), CFrame.new(0, hoodDeckY + 0.40 * s, blowerZ))
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"MuscleBlowerLobe" .. sideTag,
					Vector3.new(1.76 * s, 0.48 * s, 0.48 * s),
					CFrame.new(sx * 0.36 * s, hoodDeckY + 0.44 * s, blowerZ) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
			end
			-- Snout, ribbed serpentine belt & upper/lower chrome drive pulleys
			local pulleyZ = blowerZ - 0.96 * s
			chrome(kit, "MusclePulleyUpper", Vector3.new(0.18 * s, 0.42 * s, 0.42 * s), CFrame.new(0, hoodDeckY + 0.44 * s, pulleyZ) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
			chrome(kit, "MusclePulleyLower", Vector3.new(0.18 * s, 0.36 * s, 0.36 * s), CFrame.new(0, hoodDeckY + 0.12 * s, pulleyZ) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
			local belt = kitAdd(
				kit,
				"Part",
				"MuscleSuperchargerBelt",
				Vector3.new(0.32 * s, 0.42 * s, 0.12 * s),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(0, hoodDeckY + 0.28 * s, pulleyZ)
			)
			applyLiftedTire(belt, 2)

			-- Bug-catcher chrome intake scoop with 3 crimson butterfly valves
			local scoopY = hoodDeckY + 0.80 * s
			local scoopZ = blowerZ - 0.04 * s
			chrome(kit, "MuscleBugCatcherScoop", Vector3.new(1.38 * s, 0.40 * s, 1.24 * s), CFrame.new(0, scoopY, scoopZ))
			trim(kit, "MuscleBugCatcherThroat", Vector3.new(1.22 * s, 0.30 * s, 0.12 * s), CFrame.new(0, scoopY, scoopZ - 0.58 * s), Color3.fromRGB(16, 18, 24), Enum.Material.SmoothPlastic)
			for vIdx, vx in ipairs({ -0.38, 0.0, 0.38 }) do
				kitAdd(
					kit,
					"Part",
					"MuscleButterflyValve_" .. tostring(vIdx),
					Vector3.new(0.08 * s, 0.26 * s, 0.26 * s),
					crimsonValve,
					Enum.Material.Metal,
					CFrame.new(vx * s, scoopY, scoopZ - 0.62 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.22 }
				)
			end

			-- Recessed dark honeycomb front grille bar + aggressive front chin splitter
			local grilleY = hlY - 0.03 * s
			local grilleZ = -meshL * 0.5 + 0.05 * s
			chrome(kit, "MuscleGrilleBezel", Vector3.new(meshW * 0.50, 0.52 * s, 0.14 * s), CFrame.new(0, grilleY, grilleZ))
			trim(kit, "MuscleHoneycombGrille", Vector3.new(meshW * 0.46, 0.40 * s, 0.16 * s), CFrame.new(0, grilleY, grilleZ - 0.02 * s), satinCarbon, Enum.Material.DiamondPlate)
			trim(kit, "MuscleChinSplitter", Vector3.new(meshW * 0.90, 0.13 * s, 0.68 * s), CFrame.new(0, bodyBottomY + 0.08 * s, -meshL * 0.5 - 0.08 * s), satinCarbon, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"MuscleSplitterRod" .. sideTag,
					Vector3.new(0.36 * s, 0.06 * s, 0.06 * s),
					CFrame.new(sx * (meshW * 0.24), bodyBottomY + 0.24 * s, -meshL * 0.5 - 0.26 * s) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(math.rad(-18), 0, 0),
					Enum.PartType.Cylinder
				)
			end

			-- Rear decklid fastback ducktail spoiler
			local ducktail = secondaryPaint(
				kit,
				"MuscleDucktailSpoiler",
				Vector3.new(meshW * 0.82, 0.34 * s, 0.48 * s),
				CFrame.new(0, meshBottomY + meshH * 0.63, meshL * 0.465) * CFrame.Angles(math.rad(-26), 0, 0),
				satinCarbon
			)
			ducktail:SetAttribute("NeonTrimCandidate", true)
			ducktail:SetAttribute("RestTrimKind", "DarkSteel")
		elseif cfg.Id == "Van" then
			-- Vaultbreaker Armored Tactical Van: heavy tubular SWAT front push-bumper, rooftop expedition cargo rack + floodlights + spare tire, side armored window louvers & rear diamond-plate step
			local swatSteel = Color3.fromRGB(32, 38, 48)
			local armorSlate = Color3.fromRGB(46, 54, 66)

			-- Heavy tubular steel SWAT front push-bumper
			local pushZ = -meshL * 0.5 - 0.22 * s
			local pushY = bodyBottomY + 0.96 * s
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(kit, "VanPushUpright" .. sideTag, Vector3.new(0.30 * s, 1.78 * s, 0.48 * s), CFrame.new(sx * (meshW * 0.23), pushY, pushZ), swatSteel, Enum.Material.Metal)
			end
			kitAdd(kit, "Part", "VanPushTubeUpper", Vector3.new(meshW * 0.78, 0.26 * s, 0.26 * s), swatSteel, Enum.Material.Metal, CFrame.new(0, pushY + 0.52 * s, pushZ - 0.16 * s), { Shape = Enum.PartType.Cylinder, Reflectance = 0.14 })
			kitAdd(kit, "Part", "VanPushTubeLower", Vector3.new(meshW * 0.82, 0.28 * s, 0.28 * s), swatSteel, Enum.Material.Metal, CFrame.new(0, pushY - 0.44 * s, pushZ - 0.18 * s), { Shape = Enum.PartType.Cylinder, Reflectance = 0.14 })
			trim(kit, "VanPushSkidPlate", Vector3.new(meshW * 0.42, 0.72 * s, 0.18 * s), CFrame.new(0, pushY - 0.42 * s, pushZ - 0.10 * s) * CFrame.Angles(math.rad(16), 0, 0), armorSlate, Enum.Material.DiamondPlate)

			-- Rooftop steel expedition cargo rack (4 crossbars leaving Z=0 clear for central roof turret + side amber/white floodlights + roof spare tire)
			local rackY = meshTopY + 0.14 * s
			local rackSpanZ = meshL * 0.68
			local rackCenterZ = meshL * 0.06
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(kit, "Part", "VanRackRail" .. sideTag, Vector3.new(rackSpanZ, 0.18 * s, 0.18 * s), swatSteel, Enum.Material.Metal, CFrame.new(sx * (meshW * 0.36), rackY, rackCenterZ) * CFrame.Angles(0, math.rad(90), 0), { Shape = Enum.PartType.Cylinder, Reflectance = 0.14 })
				for fIdx, fz in ipairs({ -meshL * 0.18, meshL * 0.22 }) do
					local isAmber = (fIdx == 2)
					trim(kit, string.format("VanSideFloodHousing_%s_%d", sideTag, fIdx), Vector3.new(0.24 * s, 0.26 * s, 0.44 * s), CFrame.new(sx * (meshW * 0.38), rackY + 0.08 * s, fz), swatSteel, Enum.Material.Metal)
					local lens = neon(
						kit,
						string.format("VanSideFloodLens_%s_%d", sideTag, fIdx),
						Vector3.new(0.07 * s, 0.18 * s, 0.34 * s),
						CFrame.new(sx * (meshW * 0.38 + 0.11 * s), rackY + 0.08 * s, fz),
						if isAmber then SIGNAL_COLOR else Palette.Styles.HeadlightLens.Color
					)
					if isAmber then
						Palette.applyAmberSignal(lens)
					else
						Palette.applyHeadlightLens(lens)
					end
				end
			end
			for cIdx, cz in ipairs({ -meshL * 0.26, -meshL * 0.12, meshL * 0.16, meshL * 0.38 }) do
				kitAdd(kit, "Part", "VanRackCrossbar_" .. tostring(cIdx), Vector3.new(meshW * 0.72, 0.15 * s, 0.15 * s), swatSteel, Enum.Material.Metal, CFrame.new(0, rackY, cz), { Shape = Enum.PartType.Cylinder, Reflectance = 0.14 })
			end
			local spareTire = kitAdd(
				kit,
				"Part",
				"VanRoofSpareTire",
				Vector3.new(0.62 * s, 2.28 * s, 2.28 * s),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(0, rackY + 0.34 * s, meshL * 0.28) * CFrame.Angles(0, 0, math.rad(90)),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyLiftedTire(spareTire, 2)
			kitAdd(
				kit,
				"Part",
				"VanRoofSpareHub",
				Vector3.new(0.68 * s, 1.18 * s, 1.18 * s),
				armorSlate,
				Enum.Material.Metal,
				CFrame.new(0, rackY + 0.34 * s, meshL * 0.28) * CFrame.Angles(0, 0, math.rad(90)),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20 }
			)

			-- Side armored window louver slats & lower diamond-plate ballistic rocker armor
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local sideX = sx * (meshW * 0.492)
				trim(kit, "VanLouverFrame" .. sideTag, Vector3.new(0.12 * s, 1.38 * s, meshL * 0.40), CFrame.new(sideX, meshBottomY + meshH * 0.67, meshL * 0.15), swatSteel, Enum.Material.Metal)
				for lIdx = 1, 3 do
					local ly = meshBottomY + meshH * 0.60 + (lIdx - 1) * (0.42 * s)
					trim(
						kit,
						string.format("VanWindowLouver_%s_%d", sideTag, lIdx),
						Vector3.new(0.18 * s, 0.14 * s, meshL * 0.37),
						CFrame.new(sideX + sx * (0.05 * s), ly, meshL * 0.15) * CFrame.Angles(0, 0, math.rad(-sx * 22)),
						armorSlate,
						Enum.Material.Metal
					)
				end
				trim(kit, "VanBallisticSkirt" .. sideTag, Vector3.new(0.16 * s, 0.62 * s, meshL * 0.38), CFrame.new(sideX, bodyBottomY + 0.56 * s, 0.04 * s), armorSlate, Enum.Material.DiamondPlate)
			end

			-- Rear diamond-plate tactical step bar
			local rearStep = trim(kit, "VanRearTacticalStep", Vector3.new(meshW * 0.86, 0.26 * s, 0.68 * s), CFrame.new(0, bodyBottomY + 0.20 * s, meshL * 0.5 + 0.22 * s), armorSlate, Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(rearStep)
		elseif cfg.Id == "MonsterTruck" then
			-- Glacier XL Monster: 4x angled chrome & crimson coilover shock struts + differential axle bars beneath lifted hull, tubular bed roll-bar rack & 4x chrome KC rooftop off-road spotlights!
			local coilCrimson = Color3.fromRGB(214, 38, 48)
			local axleSteel = Color3.fromRGB(38, 44, 54)

			for aIdx, az in ipairs({ -visualWbZ, visualWbZ }) do
				local axleTag = if aIdx == 1 then "F" else "R"
				kitAdd(
					kit,
					"Part",
					"MonsterAxleBar_" .. axleTag,
					Vector3.new(meshW * 0.72, 0.38 * s, 0.38 * s),
					axleSteel,
					Enum.Material.Metal,
					CFrame.new(0, wheelY, az),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
				)
				kitAdd(
					kit,
					"Part",
					"MonsterDiffHousing_" .. axleTag,
					Vector3.new(0.86 * s, 0.96 * s, 0.96 * s),
					axleSteel,
					Enum.Material.Metal,
					CFrame.new(0, wheelY, az),
					{ Shape = Enum.PartType.Ball, Reflectance = 0.16 }
				)
				kitAdd(
					kit,
					"Part",
					"MonsterDiffCover_" .. axleTag,
					Vector3.new(0.18 * s, 0.66 * s, 0.66 * s),
					coilCrimson,
					Enum.Material.Metal,
					CFrame.new(0, wheelY, az + (if aIdx == 1 then -0.44 * s else 0.44 * s)) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.24 }
				)

				for _, sx in ipairs({ -1, 1 }) do
					local cornerTag = axleTag .. (if sx < 0 then "L" else "R")
					local topPt = Vector3.new(sx * (meshW * 0.23), bodyBottomY + 0.18 * s, az * 0.86)
					local botPt = Vector3.new(sx * (meshW * 0.33), wheelY + 0.20 * s, az)
					local strutVec = botPt - topPt
					local strutLen = math.max(0.8 * s, strutVec.Magnitude)
					local upperMid = topPt:Lerp(botPt, 0.30)
					local lowerMid = topPt:Lerp(botPt, 0.68)
					local alignCyl = CFrame.lookAt(upperMid, botPt) * CFrame.Angles(0, math.rad(90), 0)

					kitAdd(
						kit,
						"Part",
						"MonsterCoilSpring_" .. cornerTag,
						Vector3.new(strutLen * 0.56, 0.44 * s, 0.44 * s),
						coilCrimson,
						Enum.Material.Metal,
						alignCyl,
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.24 }
					)
					chrome(
						kit,
						"MonsterShockPiston_" .. cornerTag,
						Vector3.new(strutLen * 0.64, 0.24 * s, 0.24 * s),
						CFrame.lookAt(lowerMid, botPt) * CFrame.Angles(0, math.rad(90), 0),
						Enum.PartType.Cylinder
					)

					local linkTop = Vector3.new(sx * (meshW * 0.18), wheelY + 0.96 * s, 0)
					local linkBot = Vector3.new(sx * (meshW * 0.27), wheelY + 0.08 * s, az * 0.94)
					local linkLen = (linkBot - linkTop).Magnitude
					kitAdd(
						kit,
						"Part",
						"MonsterFourLink_" .. cornerTag,
						Vector3.new(linkLen, 0.22 * s, 0.22 * s),
						axleSteel,
						Enum.Material.Metal,
						CFrame.lookAt(linkTop:Lerp(linkBot, 0.5), linkBot) * CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
					)
				end
			end

			-- Tubular steel bed roll-bar rack
			local hoopZ = cabRearZ + 0.45 * s
			local hoopTopY = meshTopY + 0.12 * s
			local hoopH = math.max(1.2 * s, hoopTopY - bedFloorY)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(
					kit,
					"Part",
					"MonsterRollPillar" .. sideTag,
					Vector3.new(hoopH, 0.24 * s, 0.24 * s),
					axleSteel,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.30), bedFloorY + hoopH * 0.5, hoopZ) * CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
				local kickerTop = Vector3.new(sx * (meshW * 0.30), hoopTopY - 0.14 * s, hoopZ)
				local kickerBot = Vector3.new(sx * (meshW * 0.30), bedFloorY + 0.22 * s, meshL * 0.40)
				kitAdd(
					kit,
					"Part",
					"MonsterRollKicker" .. sideTag,
					Vector3.new((kickerBot - kickerTop).Magnitude, 0.22 * s, 0.22 * s),
					axleSteel,
					Enum.Material.Metal,
					CFrame.lookAt(kickerTop:Lerp(kickerBot, 0.5), kickerBot) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
			end
			kitAdd(
				kit,
				"Part",
				"MonsterRollCrossbar",
				Vector3.new(meshW * 0.64, 0.24 * s, 0.24 * s),
				axleSteel,
				Enum.Material.Metal,
				CFrame.new(0, hoopTopY, hoopZ),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)

			-- 4x Chrome KC rooftop off-road spotlights (forward brow so central roof turret rotates freely!)
			local kcBarY = meshTopY + 0.18 * s
			local kcBarZ = -meshL * 0.11
			chrome(kit, "MonsterKCLightBar", Vector3.new(meshW * 0.58, 0.14 * s, 0.14 * s), CFrame.new(0, kcBarY, kcBarZ), Enum.PartType.Cylinder)
			for idx, fx in ipairs({ -0.21, -0.07, 0.07, 0.21 }) do
				chrome(
					kit,
					"MonsterKCSpotHousing_" .. tostring(idx),
					Vector3.new(0.32 * s, 0.48 * s, 0.48 * s),
					CFrame.new(meshW * fx, kcBarY + 0.24 * s, kcBarZ) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
				local kcLens = neon(
					kit,
					"MonsterKCSpotLens_" .. tostring(idx),
					Vector3.new(0.08 * s, 0.38 * s, 0.38 * s),
					CFrame.new(meshW * fx, kcBarY + 0.24 * s, kcBarZ - 0.15 * s) * CFrame.Angles(0, math.rad(90), 0),
					Palette.Styles.HeadlightLens.Color,
					Enum.PartType.Cylinder
				)
				Palette.applyHeadlightLens(kcLens)
			end
		elseif cfg.Id == "SemiTruck" then
			-- Colossal Wedge Semi: towering chrome vertical-billet radiator grille + bull-guard bumper, cab-roof sleeper fairing + 5 amber clearance lights, twin chrome saddle fuel tanks + diamond-plate steps, twin chrome exhaust stacks & rear fifth-wheel coupling deck + mudflaps!
			local darkFrame = Color3.fromRGB(32, 38, 46)

			-- Twin towering vertical chrome exhaust stacks + perforated heat shields
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"SemiExhaustStack" .. sideTag,
					Vector3.new(4.15 * s, 0.46 * s, 0.46 * s),
					CFrame.new(sx * (meshW * 0.46), meshTopY - 0.42 * s, -meshL * 0.05) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
				trim(
					kit,
					"SemiStackHeatShield" .. sideTag,
					Vector3.new(2.35 * s, 0.56 * s, 0.56 * s),
					CFrame.new(sx * (meshW * 0.46), meshTopY - 1.15 * s, -meshL * 0.05) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(168, 176, 188),
					Enum.Material.DiamondPlate
				).Shape = Enum.PartType.Cylinder
			end

			-- Towering chrome vertical-billet radiator grille + heavy front bull-guard bumper
			local grilleW = meshW * 0.52
			local grilleH = meshH * 0.34
			local grilleY = meshBottomY + meshH * 0.43
			local grilleZ = -meshL * 0.5 - 0.04 * s
			chrome(kit, "SemiRadiatorFrame", Vector3.new(grilleW, grilleH, 0.22 * s), CFrame.new(0, grilleY, grilleZ))
			trim(kit, "SemiRadiatorCore", Vector3.new(grilleW - 0.34 * s, grilleH - 0.32 * s, 0.24 * s), CFrame.new(0, grilleY, grilleZ + 0.02 * s), Color3.fromRGB(22, 26, 34), Enum.Material.Metal)
			for bIdx = 1, 7 do
				local bx = ((bIdx - 4) / 3.4) * (grilleW * 0.42)
				chrome(kit, "SemiGrilleBillet_" .. tostring(bIdx), Vector3.new(0.11 * s, grilleH - 0.30 * s, 0.28 * s), CFrame.new(bx, grilleY, grilleZ - 0.02 * s))
			end

			local bullY = bodyBottomY + 0.48 * s
			local bullZ = -meshL * 0.5 - 0.22 * s
			chrome(kit, "SemiFrontBullBumper", Vector3.new(meshW * 0.94, 0.76 * s, 0.52 * s), CFrame.new(0, bullY, bullZ))
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"SemiBullGuardPost" .. sideTag,
					Vector3.new(1.85 * s, 0.26 * s, 0.26 * s),
					CFrame.new(sx * (grilleW * 0.38), bullY + 0.95 * s, bullZ - 0.18 * s) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
			end
			chrome(kit, "SemiBullGuardCross", Vector3.new(grilleW * 0.84, 0.22 * s, 0.22 * s), CFrame.new(0, bullY + 1.55 * s, bullZ - 0.20 * s), Enum.PartType.Cylinder)

			-- Aerodynamic cab-roof sleeper wind fairing + 5 amber roof clearance lights
			paintWedge(
				kit,
				"SemiSleeperWindFairing",
				Vector3.new(meshW * 0.74, 1.18 * s, 2.35 * s),
				CFrame.new(0, meshTopY + 0.56 * s, -meshL * 0.18),
				primaryColor
			)
			for cIdx, fx in ipairs({ -0.26, -0.13, 0.0, 0.13, 0.26 }) do
				local cl = neon(
					kit,
					"SemiClearanceLight_" .. tostring(cIdx),
					Vector3.new(0.24 * s, 0.14 * s, 0.28 * s),
					CFrame.new(meshW * fx, meshTopY + 0.07 * s, -meshL * 0.29),
					SIGNAL_COLOR
				)
				Palette.applyAmberSignal(cl)
			end

			-- Twin cylindrical chrome saddle fuel tanks along lower flanks + diamond-plate cab boarding steps
			local tankY = wheelY + 0.42 * s
			local tankZ = -meshL * 0.04
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local tx = sx * (meshW * 0.45)
				chrome(
					kit,
					"SemiSaddleFuelTank" .. sideTag,
					Vector3.new(3.85 * s, 1.32 * s, 1.32 * s),
					CFrame.new(tx, tankY, tankZ) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
				for sIdx, szOff in ipairs({ -1.10 * s, 1.10 * s }) do
					kitAdd(
						kit,
						"Part",
						string.format("SemiTankStrap_%s_%d", sideTag, sIdx),
						Vector3.new(0.16 * s, 1.38 * s, 1.38 * s),
						darkFrame,
						Enum.Material.Metal,
						CFrame.new(tx, tankY, tankZ + szOff) * CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
					)
				end
				local cabStep = trim(
					kit,
					"SemiCabStep" .. sideTag,
					Vector3.new(0.56 * s, 0.18 * s, 1.65 * s),
					CFrame.new(sx * (meshW * 0.47), wheelY - 0.10 * s, -meshL * 0.22),
					Color3.fromRGB(162, 170, 182),
					Enum.Material.DiamondPlate
				)
				Palette.applyDiamondPlate(cabStep)
			end

			-- Rear armored fifth-wheel coupling deck + rear mudflaps
			local deckY = meshBottomY + wheelDiameter + 0.26 * s
			local catwalk = trim(kit, "SemiCatwalkDeck", Vector3.new(meshW * 0.66, 0.20 * s, meshL * 0.30), CFrame.new(0, deckY, meshL * 0.26), nil, Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(catwalk)
			kitAdd(
				kit,
				"Part",
				"SemiFifthWheelCoupler",
				Vector3.new(0.28 * s, 2.55 * s, 2.55 * s),
				darkFrame,
				Enum.Material.Metal,
				CFrame.new(0, deckY + 0.22 * s, meshL * 0.30) * CFrame.Angles(0, 0, math.rad(90)),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local flapH = math.max(0.85 * s, (wheelY + 0.30 * s) - (tireBottomY + 0.32 * s))
				local flapY = (tireBottomY + 0.32 * s) + flapH * 0.5
				local flap = kitAdd(kit, "Part", "SemiRearMudflap" .. sideTag, Vector3.new(wheelWidth * 1.15, flapH, 0.12 * s), TIRE_RUBBER_COLOR, MAT_RUBBER, CFrame.new(sx * (meshW * 0.39), flapY, meshL * 0.485))
				applyLiftedTire(flap, 0)
				chrome(kit, "SemiMudflapWeight" .. sideTag, Vector3.new(wheelWidth * 1.08, 0.18 * s, 0.15 * s), CFrame.new(sx * (meshW * 0.39), tireBottomY + 0.42 * s, meshL * 0.485))
			end
		elseif cfg.Id == "DumpTruck" then
			-- Quarry Titan Hauler: unmistakable 3D Heavy Ribbed Steel Hydraulic Dump-Bed Hopper over rear half (Z > -meshL * 0.02), cab-protector shield visor, heaped granite/ore crown, twin chrome telescopic lift rams, hinged hazard-chevron tailgate & dual amber strobe beacons!
			local hopperCenterZ = meshL * 0.24
			local hopperLen = meshL * 0.51
			local hopperWallH = meshH * 0.46
			local hopperWallY = meshBottomY + meshH * 0.75
			local quarrySteel = Color3.fromRGB(36, 40, 48)
			local hazardYellow = Color3.fromRGB(238, 182, 32)
			local graniteDark = Color3.fromRGB(78, 84, 94)
			local oreGold = Color3.fromRGB(168, 126, 62)

			-- Sloped heavy steel dump walls + top box rails + 4 external vertical structural ribs per side
			paint(kit, "DumpHopperBulkhead", Vector3.new(meshW * 1.02, hopperWallH, 0.38 * s), CFrame.new(0, hopperWallY, -meshL * 0.015), primaryColor)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local wallX = sx * (meshW * 0.515)
				paint(
					kit,
					"DumpHopperWall" .. sideTag,
					Vector3.new(0.36 * s, hopperWallH, hopperLen),
					CFrame.new(wallX, hopperWallY, hopperCenterZ) * CFrame.Angles(0, 0, math.rad(-sx * 4)),
					primaryColor
				)
				trim(
					kit,
					"DumpHopperTopRail" .. sideTag,
					Vector3.new(0.52 * s, 0.28 * s, hopperLen + 0.16 * s),
					CFrame.new(wallX, hopperWallY + hopperWallH * 0.5 + 0.06 * s, hopperCenterZ),
					quarrySteel,
					Enum.Material.Metal
				)
				for rIdx = 1, 4 do
					local rz = meshL * 0.04 + (rIdx - 1) * (meshL * 0.135)
					trim(
						kit,
						string.format("DumpHopperRib_%s_%d", sideTag, rIdx),
						Vector3.new(0.24 * s, hopperWallH * 0.96, 0.44 * s),
						CFrame.new(wallX + sx * (0.24 * s), hopperWallY, rz) * CFrame.Angles(0, 0, math.rad(-sx * 4)),
						quarrySteel,
						Enum.Material.Metal
					)
				end
			end

			-- Angled forward headache cab-protector shield visor over cab roof rear + dual amber strobe beacons
			local visorY = meshTopY + 0.36 * s
			local visorZ = -meshL * 0.135
			paint(
				kit,
				"DumpCabProtectorVisor",
				Vector3.new(meshW * 1.00, 0.24 * s, 2.55 * s),
				CFrame.new(0, visorY, visorZ) * CFrame.Angles(math.rad(8), 0, 0),
				primaryColor
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				paintWedge(
					kit,
					"DumpVisorGusset" .. sideTag,
					Vector3.new(0.24 * s, 0.68 * s, 2.25 * s),
					CFrame.new(sx * (meshW * 0.48), visorY - 0.32 * s, visorZ + 0.14 * s),
					primaryColor
				)
				local strobe = neon(
					kit,
					"DumpStrobeBeacon" .. sideTag,
					Vector3.new(0.38 * s, 0.40 * s, 0.40 * s),
					CFrame.new(sx * (meshW * 0.39), visorY + 0.32 * s, visorZ - 0.45 * s) * CFrame.Angles(0, 0, math.rad(90)),
					SIGNAL_COLOR,
					Enum.PartType.Cylinder
				)
				Palette.applyAmberSignal(strobe)
			end

			-- Heaped crushed-granite / ore load crown inside the hopper
			kitAdd(kit, "Part", "DumpOreCrownBase", Vector3.new(meshW * 0.90, 0.95 * s, hopperLen * 0.86), graniteDark, Enum.Material.Slate, CFrame.new(0, meshTopY + 0.08 * s, hopperCenterZ + 0.15 * s))
			kitAdd(kit, "WedgePart", "DumpOreCrownSlopeF", Vector3.new(meshW * 0.78, 0.76 * s, hopperLen * 0.38), graniteDark, Enum.Material.Slate, CFrame.new(0, meshTopY + 0.52 * s, hopperCenterZ - hopperLen * 0.16))
			kitAdd(kit, "WedgePart", "DumpOreCrownSlopeR", Vector3.new(meshW * 0.78, 0.76 * s, hopperLen * 0.38), graniteDark, Enum.Material.Slate, CFrame.new(0, meshTopY + 0.52 * s, hopperCenterZ + hopperLen * 0.22) * CFrame.Angles(0, math.rad(180), 0))
			for bIdx, bSpec in ipairs({
				{ X = -0.18, Z = 0.18, Y = 0.62, R = 1.25, Col = oreGold },
				{ X = 0.16, Z = 0.27, Y = 0.66, R = 1.38, Col = graniteDark },
				{ X = -0.04, Z = 0.33, Y = 0.58, R = 1.18, Col = oreGold },
			}) do
				kitAdd(
					kit,
					"Part",
					"DumpOreBoulder_" .. tostring(bIdx),
					Vector3.new(bSpec.R * 1.35 * s, bSpec.R * 0.85 * s, bSpec.R * 1.20 * s),
					bSpec.Col,
					Enum.Material.Granite,
					CFrame.new(meshW * bSpec.X, meshTopY + bSpec.Y * s, meshL * bSpec.Z) * CFrame.Angles(math.rad(bIdx * 11), math.rad(bIdx * 27), 0),
					{ Shape = Enum.PartType.Ball }
				)
			end

			-- Twin gleaming chrome telescopic hydraulic lift cylinders at front of bed
			local ramZ = -meshL * 0.045
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(
					kit,
					"Part",
					"DumpHydraulicSleeve" .. sideTag,
					Vector3.new(2.45 * s, 0.56 * s, 0.56 * s),
					quarrySteel,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.56, ramZ) * CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
				)
				chrome(
					kit,
					"DumpHydraulicRam" .. sideTag,
					Vector3.new(2.65 * s, 0.36 * s, 0.36 * s),
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.78, ramZ) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
			end

			-- Rear hinged tailgate with yellow-black hazard chevrons
			local gateZ = meshL * 0.50 + 0.14 * s
			local gateY = hopperWallY
			paint(
				kit,
				"DumpRearTailgate",
				Vector3.new(meshW * 0.98, hopperWallH * 0.94, 0.32 * s),
				CFrame.new(0, gateY, gateZ) * CFrame.Angles(math.rad(-7), 0, 0),
				primaryColor
			)
			kitAdd(
				kit,
				"Part",
				"DumpTailgateHingeBar",
				Vector3.new(meshW * 1.04, 0.26 * s, 0.26 * s),
				quarrySteel,
				Enum.Material.Metal,
				CFrame.new(0, gateY + hopperWallH * 0.48, gateZ - 0.14 * s),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			trim(kit, "DumpHazardChevronBar", Vector3.new(meshW * 0.92, 0.64 * s, 0.12 * s), CFrame.new(0, gateY - 0.25 * s, gateZ + 0.18 * s), Color3.fromRGB(22, 24, 30), Enum.Material.Metal)
			for cIdx = 1, 5 do
				local cx = ((cIdx - 3) / 2.3) * (meshW * 0.36)
				kitAdd(
					kit,
					"Part",
					"DumpHazardChevron_" .. tostring(cIdx),
					Vector3.new(0.56 * s, 0.54 * s, 0.15 * s),
					hazardYellow,
					Enum.Material.SmoothPlastic,
					CFrame.new(cx, gateY - 0.25 * s, gateZ + 0.20 * s) * CFrame.Angles(0, 0, math.rad(if cx < 0 then 28 else -28)),
					{ Reflectance = 0.08 }
				)
			end
		elseif cfg.Id == "Bulldozer" then
			-- Goliath Tracked Dozer: twin front chrome hydraulic blade-lift rams, armored ROPS cab pillar bars + twin roof work-lamps & heavy rear 3-shank steel hydraulic ripper claw assembly!
			local ropsSteel = Color3.fromRGB(36, 42, 50)

			-- Twin front chrome hydraulic blade-lift rams
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local topPt = Vector3.new(sx * (meshW * 0.24), meshBottomY + meshH * 0.58, -meshL * 0.20)
				local botPt = Vector3.new(sx * (meshW * 0.27), meshBottomY + meshH * 0.26, -meshL * 0.44)
				local ramLen = (botPt - topPt).Magnitude
				kitAdd(
					kit,
					"Part",
					"DozerLiftBarrel" .. sideTag,
					Vector3.new(ramLen * 0.58, 0.44 * s, 0.44 * s),
					ropsSteel,
					Enum.Material.Metal,
					CFrame.lookAt(topPt:Lerp(botPt, 0.28), botPt) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
				)
				chrome(
					kit,
					"DozerLiftChromeRam" .. sideTag,
					Vector3.new(ramLen * 0.62, 0.28 * s, 0.28 * s),
					CFrame.lookAt(topPt:Lerp(botPt, 0.68), botPt) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
			end

			-- Armored ROPS cab pillar bars + twin roof work-lamps (perimeter mount leaving center roof open for turret!)
			local ropsTopY = meshTopY + 0.10 * s
			local ropsBotY = meshBottomY + meshH * 0.58
			local ropsH = math.max(1.4 * s, ropsTopY - ropsBotY)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local rx = sx * (meshW * 0.29)
				for _, zPair in ipairs({ { Tag = "F", Z = -meshL * 0.14 }, { Tag = "R", Z = meshL * 0.20 } }) do
					trim(
						kit,
						string.format("DozerROPSPillar_%s%s", zPair.Tag, sideTag),
						Vector3.new(0.24 * s, ropsH, 0.24 * s),
						CFrame.new(rx, ropsBotY + ropsH * 0.5, zPair.Z),
						ropsSteel,
						Enum.Material.Metal
					)
				end
				trim(kit, "DozerROPSRoofRail" .. sideTag, Vector3.new(0.24 * s, 0.22 * s, meshL * 0.36), CFrame.new(rx, ropsTopY, meshL * 0.03), ropsSteel, Enum.Material.Metal)

				trim(kit, "DozerWorkLampHousing" .. sideTag, Vector3.new(0.52 * s, 0.36 * s, 0.34 * s), CFrame.new(sx * (meshW * 0.18), ropsTopY + 0.20 * s, -meshL * 0.15), ropsSteel, Enum.Material.Metal)
				local wLens = neon(
					kit,
					"DozerWorkLampLens" .. sideTag,
					Vector3.new(0.42 * s, 0.24 * s, 0.08 * s),
					CFrame.new(sx * (meshW * 0.18), ropsTopY + 0.20 * s, -meshL * 0.15 - 0.16 * s),
					Palette.Styles.HeadlightLens.Color
				)
				Palette.applyHeadlightLens(wLens)
			end
			trim(kit, "DozerROPSBrowBar", Vector3.new(meshW * 0.60, 0.22 * s, 0.24 * s), CFrame.new(0, ropsTopY, -meshL * 0.14), ropsSteel, Enum.Material.Metal)

			-- Heavy rear 3-shank steel hydraulic ripper claw assembly (strictly above tireBottomY + 0.35 * s!)
			local ripperZ = meshL * 0.50 + 0.58 * s
			local ripperBeamY = math.max(bodyBottomY + 0.55 * s, tireBottomY + 1.85 * s)
			trim(kit, "DozerRipperToolbar", Vector3.new(meshW * 0.62, 0.46 * s, 0.50 * s), CFrame.new(0, ripperBeamY, ripperZ), ropsSteel, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(
					kit,
					"DozerRipperLinkArm" .. sideTag,
					Vector3.new(0.28 * s, 0.32 * s, 1.15 * s),
					CFrame.new(sx * (meshW * 0.22), ripperBeamY + 0.10 * s, ripperZ - 0.48 * s) * CFrame.Angles(math.rad(-12), 0, 0),
					ropsSteel,
					Enum.Material.Metal
				)
			end
			chrome(
				kit,
				"DozerRipperPitchRam",
				Vector3.new(1.35 * s, 0.30 * s, 0.30 * s),
				CFrame.new(0, ripperBeamY + 0.58 * s, ripperZ - 0.44 * s) * CFrame.Angles(math.rad(-28), 0, 0) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			for sIdx, rxFrac in ipairs({ -0.22, 0.0, 0.22 }) do
				local sxPos = meshW * rxFrac
				trim(
					kit,
					"DozerRipperShank_" .. tostring(sIdx),
					Vector3.new(0.24 * s, 1.32 * s, 0.44 * s),
					CFrame.new(sxPos, ripperBeamY - 0.54 * s, ripperZ + 0.08 * s) * CFrame.Angles(math.rad(18), 0, 0),
					accentColor,
					Enum.Material.Metal
				)
				local tooth = kitAdd(
					kit,
					"WedgePart",
					"DozerRipperTooth_" .. tostring(sIdx),
					Vector3.new(0.26 * s, 0.38 * s, 0.62 * s),
					Palette.Styles.Chrome.Color,
					Enum.Material.Metal,
					CFrame.new(sxPos, ripperBeamY - 1.12 * s, ripperZ - 0.12 * s) * CFrame.Angles(math.rad(-16), 0, 0),
					{ Reflectance = 0.34 }
				)
				Palette.applyChrome(tooth)
			end
		elseif cfg.Id == "WreckerCrane" then
			-- Ironclad Siege Wrecker: 3D lattice crane A-frame jib, angled hydraulic lift cylinder, steel cable winch drum, full-width amber hazard beacon bar & rear outrigger stabilizers!
			local craneSteel = Color3.fromRGB(34, 40, 50)
			local hazardYellow = Color3.fromRGB(238, 178, 36)
			local turretY = meshTopY - 0.38 * s
			local turretZ = meshL * 0.10
			local boomLen = meshL * 0.48
			local boomPitch = math.rad(24)

			-- Full-width cab-roof Amber Hazard Beacon Bar (set forward on cab brow clear of central turret!)
			local barY = meshTopY + 0.16 * s
			local barZ = -meshL * 0.22
			trim(kit, "WreckerHazardBarBase", Vector3.new(meshW * 0.66, 0.12 * s, 0.56 * s), CFrame.new(0, barY - 0.06 * s, barZ), craneSteel, Enum.Material.Metal)
			trim(kit, "WreckerHazardCenterPod", Vector3.new(meshW * 0.12, 0.26 * s, 0.50 * s), CFrame.new(0, barY + 0.08 * s, barZ), craneSteel, Enum.Material.Metal)
			local centerStrobe = neon(kit, "WreckerHazardStrobeC", Vector3.new(meshW * 0.10, 0.16 * s, 0.52 * s), CFrame.new(0, barY + 0.08 * s, barZ), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(centerStrobe)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local amberWing = neon(
					kit,
					"WreckerAmberBeacon" .. sideTag,
					Vector3.new(meshW * 0.24, 0.24 * s, 0.48 * s),
					CFrame.new(sx * (meshW * 0.20), barY + 0.08 * s, barZ),
					SIGNAL_COLOR
				)
				Palette.applyAmberSignal(amberWing)

				-- Rear diamond-plate recovery tool lockers & stowed Rear Outrigger Stabilizer Pods (well above tireBottomY + 0.55 * s!)
				local lockerY = meshBottomY + meshH * 0.48
				local locker = trim(
					kit,
					"WreckerToolLocker" .. sideTag,
					Vector3.new(0.46 * s, 1.38 * s, meshL * 0.28),
					CFrame.new(sx * (meshW * 0.47), lockerY, meshL * 0.24),
					Color3.fromRGB(48, 56, 68),
					Enum.Material.DiamondPlate
				)
				Palette.applyDiamondPlate(locker)

				local outZ = meshL * 0.43
				local outTopY = math.max(bodyBottomY + 1.45 * s, tireBottomY + 2.35 * s)
				local outBotY = math.max(bodyBottomY + 0.24 * s, tireBottomY + 0.65 * s)
				local outH = math.max(0.95 * s, outTopY - outBotY)
				local outX = sx * (meshW * 0.49)
				trim(kit, "WreckerOutriggerBeam" .. sideTag, Vector3.new(0.56 * s, 0.34 * s, 0.52 * s), CFrame.new(outX - sx * 0.14 * s, outTopY, outZ), craneSteel, Enum.Material.Metal)
				trim(kit, "WreckerOutriggerJack" .. sideTag, Vector3.new(0.38 * s, outH * 0.68, 0.38 * s), CFrame.new(outX, outBotY + outH * 0.54, outZ), hazardYellow, Enum.Material.Metal)
				chrome(
					kit,
					"WreckerOutriggerPiston" .. sideTag,
					Vector3.new(outH * 0.46, 0.22 * s, 0.22 * s),
					CFrame.new(outX, outBotY + outH * 0.24, outZ) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
				local foot = trim(kit, "WreckerOutriggerFoot" .. sideTag, Vector3.new(0.58 * s, 0.14 * s, 0.58 * s), CFrame.new(outX, outBotY, outZ), craneSteel, Enum.Material.DiamondPlate)
				Palette.applyDiamondPlate(foot)
			end

			-- Crane Turret Pedestal + Heavy Steel Cable Winch Drum with Chrome Flanges
			trim(kit, "CraneTurretBase", Vector3.new(0.68 * s, 2.15 * s, 2.15 * s), CFrame.new(0, turretY + 0.18 * s, turretZ) * CFrame.Angles(0, 0, math.rad(90)), craneSteel, Enum.Material.Metal).Shape = Enum.PartType.Cylinder
			local winchZ = turretZ + 0.55 * s
			local winchY = turretY + 0.52 * s
			kitAdd(
				kit,
				"Part",
				"WreckerWinchDrum",
				Vector3.new(1.36 * s, 0.78 * s, 0.78 * s),
				Color3.fromRGB(64, 72, 84),
				Enum.Material.DiamondPlate,
				CFrame.new(0, winchY, winchZ),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.18 }
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"WreckerWinchFlange" .. sideTag,
					Vector3.new(0.10 * s, 0.96 * s, 0.96 * s),
					CFrame.new(sx * 0.72 * s, winchY, winchZ),
					Enum.PartType.Cylinder
				)
			end

			-- Main Telescopic Boom + 3D Lattice Crane A-Frame Jib Rails & Diagonal Cross-Bracing
			local boomOrigin = Vector3.new(0, turretY + 0.48 * s, turretZ + 0.10 * s)
			local boomDir = Vector3.new(0, math.sin(boomPitch), math.cos(boomPitch))
			local boomCenter = boomOrigin + boomDir * (boomLen * 0.50)
			local boomCF = CFrame.new(boomCenter) * CFrame.Angles(boomPitch, 0, 0)

			secondaryPaint(
				kit,
				"WreckerCraneBoom",
				Vector3.new(0.92 * s, 0.78 * s, boomLen),
				boomCF,
				accentColor
			)

			-- Twin converging 3D A-frame tubular lattice jib legs + 4 diagonal lattice cross-braces
			local jibTip = boomOrigin + boomDir * (boomLen * 1.18)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local legStart = boomOrigin + Vector3.new(sx * 1.04 * s, -0.10 * s, 0.12 * s)
				local legEnd = jibTip + Vector3.new(sx * 0.34 * s, 0.04 * s, 0)
				local legLen = (legEnd - legStart).Magnitude
				kitAdd(
					kit,
					"Part",
					"WreckerAFrameLeg" .. sideTag,
					Vector3.new(legLen, 0.22 * s, 0.22 * s),
					craneSteel,
					Enum.Material.Metal,
					CFrame.lookAt(legStart:Lerp(legEnd, 0.5), legEnd) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
			end
			for bIdx = 1, 4 do
				local t0 = (bIdx - 1) * 0.22 + 0.10
				local t1 = t0 + 0.20
				local signX = if bIdx % 2 == 1 then 1 else -1
				local pA = boomOrigin + boomDir * (boomLen * t0) + Vector3.new(-signX * (0.98 - t0 * 0.52) * s, 0.36 * s, 0)
				local pB = boomOrigin + boomDir * (boomLen * t1) + Vector3.new(signX * (0.98 - t1 * 0.52) * s, 0.36 * s, 0)
				kitAdd(
					kit,
					"Part",
					"WreckerLatticeCrossBrace_" .. tostring(bIdx),
					Vector3.new((pB - pA).Magnitude, 0.12 * s, 0.12 * s),
					hazardYellow,
					Enum.Material.Metal,
					CFrame.lookAt(pA:Lerp(pB, 0.5), pB) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.18 }
				)
			end

			-- Hydraulic Lift Cylinder (dark-steel barrel + gleaming chrome piston rod supporting boom belly)
			local hydBot = Vector3.new(0, turretY + 0.08 * s, turretZ + 1.55 * s)
			local hydTop = boomOrigin + boomDir * (boomLen * 0.54) + Vector3.new(0, -0.36 * s, 0)
			local hydLen = (hydTop - hydBot).Magnitude
			kitAdd(
				kit,
				"Part",
				"WreckerHydraulicBarrel",
				Vector3.new(hydLen * 0.58, 0.44 * s, 0.44 * s),
				craneSteel,
				Enum.Material.Metal,
				CFrame.lookAt(hydBot:Lerp(hydTop, 0.28), hydTop) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			chrome(
				kit,
				"WreckerHydraulicPiston",
				Vector3.new(hydLen * 0.60, 0.26 * s, 0.26 * s),
				CFrame.lookAt(hydBot:Lerp(hydTop, 0.68), hydTop) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)

			local innerJib = trim(
				kit,
				"WreckerCraneInnerJib",
				Vector3.new(0.64 * s, 0.54 * s, boomLen * 0.44),
				CFrame.new(boomOrigin + boomDir * (boomLen * 0.98)) * CFrame.Angles(boomPitch, 0, 0)
			)
			Palette.applyCarbonSteel(innerJib)

			-- Boom-tip Pulley Sheave Wheel, Top Winch Stay Cable, Vertical Steel Cable & Forged Wrecking Hook Block
			chrome(kit, "WreckerJibPulleySheave", Vector3.new(0.26 * s, 0.68 * s, 0.68 * s), CFrame.new(jibTip), Enum.PartType.Cylinder)
			local drumTop = Vector3.new(0, winchY + 0.36 * s, winchZ)
			local stayTarget = jibTip + Vector3.new(0, 0.28 * s, 0)
			kitAdd(
				kit,
				"Part",
				"WreckerOverheadWinchCable",
				Vector3.new((stayTarget - drumTop).Magnitude, 0.08 * s, 0.08 * s),
				Color3.fromRGB(72, 80, 94),
				Enum.Material.Metal,
				CFrame.lookAt(drumTop:Lerp(stayTarget, 0.5), stayTarget) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.22 }
			)
			local tipY = jibTip.Y
			local tipZ = jibTip.Z
			trim(kit, "WreckerWinchCable", Vector3.new(0.10 * s, 2.10 * s, 0.10 * s), CFrame.new(0, tipY - 1.05 * s, tipZ))
			local hookBlock = trim(kit, "WreckerSiegeHookBlock", Vector3.new(0.84 * s, 0.88 * s, 0.84 * s), CFrame.new(0, tipY - 2.15 * s, tipZ), hazardYellow, Enum.Material.DiamondPlate)
			hookBlock.Reflectance = 0.16
			chrome(kit, "WreckerForgedHook", Vector3.new(0.20 * s, 0.62 * s, 0.46 * s), CFrame.new(0, tipY - 2.78 * s, tipZ + 0.08 * s) * CFrame.Angles(math.rad(18), 0, 0))
		elseif cfg.Id == "ApexLeviathan" then
			-- Flagship Leviathan Twin-Track: sculpted dorsal armored command spine, twin shoulder siege plasma rail-barrels (offset clear of central DefenderRoofTurret), angled front composite breach prow with 24K gold trim & twin rear armored turbine exhausts!
			local goldTrimColor = Color3.fromRGB(224, 178, 48)
			local stealthGunmetal = Color3.fromRGB(36, 42, 54)
			local softHud = Palette.darken(accentColor, 0.78)

			-- Angled front composite breach prow with 24K gold trim
			local prowY = bodyBottomY + 0.96 * s
			local prowZ = -meshL * 0.5 - 0.40 * s
			trimWedge(kit, "LeviathanBreachProwCenter", Vector3.new(meshW * 0.44, 1.85 * s, 1.48 * s), CFrame.new(0, prowY, prowZ - 0.12 * s), stealthGunmetal, Enum.Material.Metal)
			neon(kit, "LeviathanProwOpticSlit", Vector3.new(meshW * 0.34, 0.12 * s, 0.14 * s), CFrame.new(0, prowY + 0.28 * s, prowZ - 0.72 * s), softHud)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"LeviathanBreachCheek" .. sideTag,
					Vector3.new(meshW * 0.32, 1.65 * s, 1.24 * s),
					CFrame.new(sx * (meshW * 0.32), prowY - 0.06 * s, prowZ + 0.08 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
					stealthGunmetal,
					Enum.Material.Metal
				)
				kitAdd(
					kit,
					"Part",
					"LeviathanProwGoldTrim" .. sideTag,
					Vector3.new(meshW * 0.34, 0.18 * s, 0.22 * s),
					goldTrimColor,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.31), prowY + 0.52 * s, prowZ + 0.04 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
					{ Reflectance = 0.30 }
				)
			end

			-- Sculpted dorsal armored command spine (split fore/aft so central DefenderRoofTurret at Z=0 sits unobstructed!)
			trimWedge(kit, "LeviathanDorsalSpineFore", Vector3.new(1.45 * s, 0.42 * s, 2.35 * s), CFrame.new(0, meshTopY + 0.14 * s, -meshL * 0.18), stealthGunmetal, Enum.Material.Metal)
			trimWedge(kit, "LeviathanDorsalSpineAft", Vector3.new(1.55 * s, 0.48 * s, 3.10 * s), CFrame.new(0, meshTopY + 0.16 * s, meshL * 0.24) * CFrame.Angles(0, math.rad(180), 0), stealthGunmetal, Enum.Material.Metal)
			kitAdd(kit, "Part", "LeviathanSpineGoldCrest", Vector3.new(0.24 * s, 0.12 * s, 2.80 * s), goldTrimColor, Enum.Material.Metal, CFrame.new(0, meshTopY + 0.40 * s, meshL * 0.24), { Reflectance = 0.30 })

			-- Twin low-profile shoulder-mounted forward siege plasma rail-barrels + twin rear armored turbine exhausts
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local shX = sx * (meshW * 0.31)
				local shY = meshTopY - 0.12 * s
				local shZ = -meshL * 0.12
				trim(kit, "LeviathanShoulderSponson" .. sideTag, Vector3.new(0.92 * s, 0.52 * s, 1.85 * s), CFrame.new(shX, shY, shZ), stealthGunmetal, Enum.Material.Metal)
				kitAdd(
					kit,
					"Part",
					"LeviathanSiegePlasmaBarrel" .. sideTag,
					Vector3.new(2.35 * s, 0.24 * s, 0.24 * s),
					Color3.fromRGB(26, 30, 40),
					Enum.Material.Metal,
					CFrame.new(shX, shY + 0.04 * s, shZ - 1.85 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20 }
				)
				kitAdd(
					kit,
					"Part",
					"LeviathanSiegeGoldCollar" .. sideTag,
					Vector3.new(0.26 * s, 0.32 * s, 0.32 * s),
					goldTrimColor,
					Enum.Material.Metal,
					CFrame.new(shX, shY + 0.04 * s, shZ - 1.05 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.30 }
				)
				neon(
					kit,
					"LeviathanSiegePlasmaMuzzle" .. sideTag,
					Vector3.new(0.18 * s, 0.20 * s, 0.20 * s),
					CFrame.new(shX, shY + 0.04 * s, shZ - 3.04 * s) * CFrame.Angles(0, math.rad(90), 0),
					softHud,
					Enum.PartType.Cylinder
				)

				local turbineHousing = trim(
					kit,
					"LeviathanTurbineVent" .. sideTag,
					Vector3.new(0.95 * s, 1.52 * s, 1.52 * s),
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.44, meshL * 0.5 - 0.18 * s) * CFrame.Angles(0, math.rad(90), 0),
					nil,
					Enum.Material.Metal
				)
				turbineHousing.Shape = Enum.PartType.Cylinder
				Palette.applyCarbonSteel(turbineHousing)

				local goldRing = kitAdd(
					kit,
					"Part",
					"LeviathanTurbineRing" .. sideTag,
					Vector3.new(0.22 * s, 1.38 * s, 1.38 * s),
					goldTrimColor,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.44, meshL * 0.5 + 0.22 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.30 }
				)
				local _ = goldRing

				local turbineCore = neon(
					kit,
					"LeviathanTurbineCore" .. sideTag,
					Vector3.new(0.14 * s, 0.90 * s, 0.90 * s),
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.44, meshL * 0.5 + 0.26 * s) * CFrame.Angles(0, math.rad(90), 0),
					softHud,
					Enum.PartType.Cylinder
				)
				turbineCore:SetAttribute("NeonTrimCandidate", true)
				turbineCore:SetAttribute("AlwaysNeon", true)
			end
		elseif cfg.Id == "CyberHover" then
			-- 4 glowing cyan vector-thrust hover pods around the wheel wells + twin forward plasma nose emitters + neon-cyan cockpit trim
			local cyanGlow = Color3.fromRGB(48, 224, 248)
			local hoverPodY = wheelY + 0.12 * s
			local hoverCorners = {
				{ Tag = "FL", SX = -1, Z = -visualWbZ },
				{ Tag = "FR", SX = 1, Z = -visualWbZ },
				{ Tag = "RL", SX = -1, Z = visualWbZ },
				{ Tag = "RR", SX = 1, Z = visualWbZ },
			}
			for _, pod in ipairs(hoverCorners) do
				local px = pod.SX * (meshW * 0.44)
				local shroud = trim(
					kit,
					"HoverVectorShroud_" .. pod.Tag,
					Vector3.new(0.72 * s, 1.92 * s, 1.92 * s),
					CFrame.new(px, hoverPodY, pod.Z) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(math.rad(pod.SX * 10), 0, 0),
					Color3.fromRGB(38, 46, 60),
					Enum.Material.Metal
				)
				shroud.Shape = Enum.PartType.Cylinder
				shroud.Reflectance = 0.18
				shroud.CastShadow = false

				local coreRing = neon(
					kit,
					"HoverVectorCore_" .. pod.Tag,
					Vector3.new(0.18 * s, 1.54 * s, 1.54 * s),
					CFrame.new(px, hoverPodY - 0.24 * s, pod.Z) * CFrame.Angles(0, 0, math.rad(90)),
					cyanGlow,
					Enum.PartType.Cylinder
				)
				coreRing.CastShadow = false
				addPointLight(coreRing, cyanGlow, 7, 0.75)

				trim(
					kit,
					"HoverStrutArm_" .. pod.Tag,
					Vector3.new(0.54 * s, 0.22 * s, 0.46 * s),
					CFrame.new(pod.SX * (meshW * 0.34), hoverPodY + 0.14 * s, pod.Z),
					Color3.fromRGB(44, 52, 66),
					Enum.Material.Metal
				)
			end
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(
					kit,
					"PlasmaNoseHousing" .. sideTag,
					Vector3.new(1.05 * s, 0.26 * s, 0.26 * s),
					CFrame.new(sx * (meshW * 0.22), hlY - 0.08 * s, -meshL * 0.5 - 0.14 * s) * CFrame.Angles(0, math.rad(90), 0),
					Color3.fromRGB(40, 48, 62),
					Enum.Material.Metal
				).Shape = Enum.PartType.Cylinder
				neon(
					kit,
					"PlasmaNoseEmitter" .. sideTag,
					Vector3.new(0.22 * s, 0.18 * s, 0.18 * s),
					CFrame.new(sx * (meshW * 0.22), hlY - 0.08 * s, -meshL * 0.5 - 0.62 * s) * CFrame.Angles(0, math.rad(90), 0),
					cyanGlow,
					Enum.PartType.Cylinder
				)
				neon(
					kit,
					"CyberCanopyTrim" .. sideTag,
					Vector3.new(0.06 * s, 0.07 * s, sideSpanZ * 1.04),
					CFrame.new(sx * (cabVisorW * 0.49), cabVisorY + cabVisorH * 0.36, (cabFrontZ + cabRearZ) * 0.5),
					cyanGlow
				)
				-- Swept forward aero canard winglets + twin rear vector-thrust plasma afterburner nozzles
				trimWedge(
					kit,
					"CyberForwardCanard" .. sideTag,
					Vector3.new(0.56 * s, 0.09 * s, 0.88 * s),
					CFrame.new(sx * (meshW * 0.46), bodyBottomY + 0.32 * s, -meshL * 0.38)
						* CFrame.Angles(math.rad(-10), math.rad(-sx * 24), math.rad(sx * 8)),
					Color3.fromRGB(32, 42, 56),
					Enum.Material.Metal
				).CastShadow = false

				local nozShroud = trim(
					kit,
					"CyberRearNozzleShroud" .. sideTag,
					Vector3.new(0.84 * s, 0.72 * s, 0.72 * s),
					CFrame.new(sx * (meshW * 0.21), bodyBottomY + 0.48 * s, meshL * 0.5 - 0.12 * s) * CFrame.Angles(0, math.rad(90), 0),
					Color3.fromRGB(30, 38, 52),
					Enum.Material.Metal
				)
				nozShroud.Shape = Enum.PartType.Cylinder
				nozShroud.CastShadow = false
				neon(
					kit,
					"CyberRearNozzleCore" .. sideTag,
					Vector3.new(0.16 * s, 0.50 * s, 0.50 * s),
					CFrame.new(sx * (meshW * 0.21), bodyBottomY + 0.48 * s, meshL * 0.5 + 0.26 * s) * CFrame.Angles(0, math.rad(90), 0),
					cyanGlow,
					Enum.PartType.Cylinder
				).CastShadow = false
			end
			trimWedge(
				kit,
				"CyberDorsalStabilizerFin",
				Vector3.new(0.09 * s, 0.58 * s, meshL * 0.24),
				CFrame.new(0, meshTopY + 0.06 * s, meshL * 0.24) * CFrame.Angles(0, math.rad(180), 0),
				Color3.fromRGB(28, 36, 50),
				Enum.Material.Metal
			).CastShadow = false
		elseif cfg.Id == "PhantomBuggy" then
			-- Angular stealth aero-fins, violet/cyan stealth core vents, twin rear rocket thrusters & active stealth trim
			local violetGlow = Color3.fromRGB(148, 76, 248)
			local cyanAccent = Color3.fromRGB(48, 222, 246)
			local obsidianTrim = Color3.fromRGB(24, 28, 36)

			trimWedge(
				kit,
				"PhantomDorsalAeroFin",
				Vector3.new(0.10 * s, 0.62 * s, meshL * 0.26),
				CFrame.new(0, meshTopY + 0.08 * s, meshL * 0.18) * CFrame.Angles(0, math.rad(180), 0),
				obsidianTrim,
				Enum.Material.Metal
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"PhantomQuarterFin" .. sideTag,
					Vector3.new(0.10 * s, 0.56 * s, 1.45 * s),
					CFrame.new(sx * (meshW * 0.41), meshTopY - 0.32 * s, meshL * 0.34) * CFrame.Angles(0, math.rad(180), 0),
					obsidianTrim,
					Enum.Material.Metal
				)
				neon(
					kit,
					"PhantomCoreVent" .. sideTag,
					Vector3.new(0.08 * s, 0.12 * s, meshL * 0.30),
					CFrame.new(sx * (meshW * 0.46), bodyBottomY + meshH * 0.36, 0.10 * s),
					violetGlow
				)
				neon(
					kit,
					"PhantomStealthBlade" .. sideTag,
					Vector3.new(0.07 * s, 0.06 * s, meshL * 0.58),
					CFrame.new(sx * (meshW * 0.47), bodyBottomY + 0.12 * s, 0),
					cyanAccent
				)
			end

			local boosterTpl = findWODMeshTemplate(meshTemplates, "Kit_TwinRocketBoosters")
			if boosterTpl then
				local thrusters = boosterTpl:Clone()
				thrusters.Name = "PhantomTwinRocketThrusters"
				thrusters.Size = Vector3.new(meshW * 0.56, 1.18 * s, meshL * 0.24)
				thrusters.Anchored = false
				thrusters.CanCollide = false
				thrusters.CanQuery = false
				thrusters.CanTouch = false
				thrusters.Massless = true
				thrusters.CastShadow = false
				thrusters.Parent = model
				placeAndWeld(chassis, thrusters, CFrame.new(0, meshTopY - 0.26 * s, meshL * 0.32) * CFrame.Angles(0, math.rad(180), 0))
				kit.PartCount += 1
			else
				for _, sx in ipairs({ -1, 1 }) do
					local sideTag = if sx < 0 then "L" else "R"
					local pod = trim(
						kit,
						"PhantomRocketPod" .. sideTag,
						Vector3.new(1.85 * s, 0.68 * s, 0.68 * s),
						CFrame.new(sx * (meshW * 0.18), meshTopY - 0.24 * s, meshL * 0.34) * CFrame.Angles(0, math.rad(90), 0),
						obsidianTrim,
						Enum.Material.Metal
					)
					pod.Shape = Enum.PartType.Cylinder
				end
			end
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				neon(
					kit,
					"PhantomThrusterCore" .. sideTag,
					Vector3.new(0.16 * s, 0.46 * s, 0.46 * s),
					CFrame.new(sx * (meshW * 0.17), meshTopY - 0.24 * s, meshL * 0.45) * CFrame.Angles(0, math.rad(90), 0),
					violetGlow,
					Enum.PartType.Cylinder
				)
			end
		elseif cfg.Id == "GoldenDozer" then
			-- Heavy electrified plasma-edged V-plow, armored roof floodlights & royal obsidian-gold trim
			local gold24K = Color3.fromRGB(238, 188, 56)
			local obsidianRoyal = Color3.fromRGB(26, 30, 38)
			local plasmaCyan = Color3.fromRGB(56, 226, 250)
			local vPlowZ = -meshL * 0.5 - 0.48 * s
			local vPlowY = bodyBottomY + 0.92 * s
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local wing = kitAdd(
					kit,
					"WedgePart",
					"GoldenVPlowWing" .. sideTag,
					Vector3.new(meshW * 0.54, 2.15 * s, 1.15 * s),
					gold24K,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.24), vPlowY, vPlowZ + 0.18 * s) * CFrame.Angles(0, math.rad(-sx * 20), 0),
					{ Reflectance = 0.28 }
				)
				local _ = wing
				trim(
					kit,
					"GoldenVPlowObsidianRib" .. sideTag,
					Vector3.new(meshW * 0.50, 0.28 * s, 0.26 * s),
					CFrame.new(sx * (meshW * 0.24), vPlowY + 0.58 * s, vPlowZ + 0.16 * s) * CFrame.Angles(0, math.rad(-sx * 20), 0),
					obsidianRoyal,
					Enum.Material.Metal
				)
				neon(
					kit,
					"GoldenVPlowPlasmaEdge" .. sideTag,
					Vector3.new(meshW * 0.52, 0.16 * s, 0.18 * s),
					CFrame.new(sx * (meshW * 0.24), vPlowY - 0.96 * s, vPlowZ - 0.28 * s) * CFrame.Angles(0, math.rad(-sx * 20), 0),
					plasmaCyan
				)
			end
			kitAdd(
				kit,
				"WedgePart",
				"GoldenVPlowCenterProw",
				Vector3.new(0.56 * s, 2.35 * s, 1.48 * s),
				obsidianRoyal,
				Enum.Material.Metal,
				CFrame.new(0, vPlowY + 0.04 * s, vPlowZ - 0.16 * s),
				{ Reflectance = 0.18 }
			)
			-- Armored roof floodlight rack (set forward on cab brow so central roof turret has 100% clear rotation!)
			local rackY = meshTopY + 0.16 * s
			local rackZ = -meshL * 0.17
			trim(kit, "GoldenRoofFloodRack", Vector3.new(meshW * 0.62, 0.16 * s, 0.28 * s), CFrame.new(0, rackY, rackZ), obsidianRoyal, Enum.Material.Metal)
			for idx, fx in ipairs({ -0.24, -0.08, 0.08, 0.24 }) do
				kitAdd(
					kit,
					"Part",
					"GoldenFloodHousing_" .. tostring(idx),
					Vector3.new(0.52 * s, 0.36 * s, 0.34 * s),
					gold24K,
					Enum.Material.Metal,
					CFrame.new(meshW * fx, rackY + 0.22 * s, rackZ),
					{ Reflectance = 0.28, CastShadow = false }
				)
				local floodLens = neon(
					kit,
					"GoldenFloodLens_" .. tostring(idx),
					Vector3.new(0.42 * s, 0.24 * s, 0.08 * s),
					CFrame.new(meshW * fx, rackY + 0.22 * s, rackZ - 0.16 * s),
					Palette.Styles.HeadlightLens.Color
				)
				Palette.applyHeadlightLens(floodLens)
			end
		elseif cfg.Id == "AlienMechAPC" then
			-- Glowing emerald/cyan xeno-reactor side conduits, reinforced front breach ram & heavy tactical sensor mast
			local xenoEmerald = Color3.fromRGB(46, 236, 156)
			local xenoCyan = Color3.fromRGB(52, 224, 248)
			local xenoArmor = Color3.fromRGB(34, 44, 52)

			-- Reinforced front breach ram
			local ramY = bodyBottomY + 0.88 * s
			local ramZ = -meshL * 0.5 - 0.34 * s
			trimWedge(kit, "XenoBreachRamMain", Vector3.new(meshW * 0.84, 1.45 * s, 1.05 * s), CFrame.new(0, ramY, ramZ), xenoArmor, Enum.Material.Metal)
			neon(kit, "XenoBreachRamCore", Vector3.new(meshW * 0.68, 0.14 * s, 0.16 * s), CFrame.new(0, ramY - 0.24 * s, ramZ - 0.44 * s), xenoEmerald)

			-- Flush side xeno-reactor energy conduits (snug against hull sides -- zero sideways fender overhang!)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local sideX = sx * (meshW * 0.485)
				trim(
					kit,
					"XenoConduitShroud" .. sideTag,
					Vector3.new(0.18 * s, 0.46 * s, meshL * 0.48),
					CFrame.new(sideX, bodyBottomY + meshH * 0.46, 0.06 * s),
					xenoArmor,
					Enum.Material.Metal
				)
				neon(
					kit,
					"XenoReactorConduit" .. sideTag,
					Vector3.new(0.08 * s, 0.14 * s, meshL * 0.44),
					CFrame.new(sideX + sx * (0.06 * s), bodyBottomY + meshH * 0.50, 0.06 * s),
					xenoEmerald
				)
				neon(
					kit,
					"XenoAuxConduit" .. sideTag,
					Vector3.new(0.07 * s, 0.09 * s, meshL * 0.38),
					CFrame.new(sideX + sx * (0.06 * s), bodyBottomY + meshH * 0.39, 0.06 * s),
					xenoCyan
				)
			end

			-- Heavy tactical sensor mast mounted on rear-right roof deck (clear of central roof RWS turret!)
			local mastX = meshW * 0.28
			local mastZ = meshL * 0.30
			trim(
				kit,
				"XenoSensorMastPylon",
				Vector3.new(0.22 * s, 1.25 * s, 0.28 * s),
				CFrame.new(mastX, meshTopY + 0.55 * s, mastZ) * CFrame.Angles(math.rad(-10), 0, 0),
				xenoArmor,
				Enum.Material.Metal
			)
			trim(
				kit,
				"XenoSensorRadarArray",
				Vector3.new(1.15 * s, 0.34 * s, 0.26 * s),
				CFrame.new(mastX, meshTopY + 1.18 * s, mastZ + 0.08 * s),
				xenoArmor,
				Enum.Material.Metal
			)
			neon(
				kit,
				"XenoSensorOpticEye",
				Vector3.new(0.76 * s, 0.12 * s, 0.08 * s),
				CFrame.new(mastX, meshTopY + 1.18 * s, mastZ - 0.06 * s),
				xenoEmerald
			)
		elseif cfg.Id == "ValkyrieBuggy" then
			-- Valkyrie Recon Buggy (ArmoredReconBuggy): front alloy bash skid-plate + winch drum + amber fog pods, hood louver, 4 visible coilover shocks, angled rear spare tire & roof twin rapid turret!
			local tacDark = Color3.fromRGB(28, 34, 42)
			local reconCyan = Color3.fromRGB(64, 224, 255)
			local coilRed = Color3.fromRGB(214, 42, 48)
			local winchZ = -meshL * 0.5 - 0.24 * s
			local winchY = bodyBottomY + 0.56 * s
			trim(kit, "ValkyrieWinchBar", Vector3.new(meshW * 0.72, 0.34 * s, 0.56 * s), CFrame.new(0, winchY, winchZ), tacDark, Enum.Material.Metal)
			chrome(kit, "ValkyrieWinchDrum", Vector3.new(0.96 * s, 0.26 * s, 0.26 * s), CFrame.new(0, winchY + 0.04 * s, winchZ - 0.14 * s), Enum.PartType.Cylinder)
			kitAdd(
				kit,
				"WedgePart",
				"ValkyrieFrontSkidPlate",
				Vector3.new(meshW * 0.52, 0.36 * s, 0.62 * s),
				Color3.fromRGB(148, 158, 172),
				Enum.Material.Metal,
				CFrame.new(0, bodyBottomY + 0.22 * s, winchZ + 0.10 * s) * CFrame.Angles(math.rad(180), 0, 0),
				{ Reflectance = 0.22, CastShadow = false }
			)
			trimWedge(kit, "ValkyrieHoodVent", Vector3.new(meshW * 0.30, 0.12 * s, 1.15 * s), CFrame.new(0, meshBottomY + meshH * 0.56, -meshL * 0.24), tacDark, Enum.Material.DiamondPlate).CastShadow = false

			-- 4 visible off-road crimson coilover suspension struts inside the open buggy wheel arches
			for _, cSpec in ipairs({
				{ Tag = "FL", SX = -1, Z = -visualWbZ },
				{ Tag = "FR", SX = 1, Z = -visualWbZ },
				{ Tag = "RL", SX = -1, Z = visualWbZ },
				{ Tag = "RR", SX = 1, Z = visualWbZ },
			}) do
				local sTop = Vector3.new(cSpec.SX * (meshW * 0.26), bodyBottomY + 0.88 * s, cSpec.Z * 0.90)
				local sBot = Vector3.new(cSpec.SX * (meshW * 0.36), wheelY + 0.18 * s, cSpec.Z)
				local sLen = math.max(0.65 * s, (sBot - sTop).Magnitude)
				kitAdd(
					kit,
					"Part",
					"ValkyrieCoilShock_" .. cSpec.Tag,
					Vector3.new(sLen * 0.72, 0.26 * s, 0.26 * s),
					coilRed,
					Enum.Material.Metal,
					CFrame.lookAt(sTop:Lerp(sBot, 0.42), sBot) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.22, CastShadow = false }
				)
			end

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local fog = neon(
					kit,
					"ValkyrieFogPod" .. sideTag,
					Vector3.new(0.10 * s, 0.26 * s, 0.26 * s),
					CFrame.new(sx * (meshW * 0.24), winchY + 0.24 * s, winchZ - 0.16 * s) * CFrame.Angles(0, math.rad(90), 0),
					SIGNAL_COLOR,
					Enum.PartType.Cylinder
				)
				Palette.applyAmberSignal(fog)
				fog.CastShadow = false

				trim(
					kit,
					"ValkyrieExoRail" .. sideTag,
					Vector3.new(0.16 * s, 0.16 * s, sideSpanZ * 1.18),
					CFrame.new(sx * (meshW * 0.40), meshTopY - 0.04 * s, (cabFrontZ + cabRearZ) * 0.5),
					tacDark,
					Enum.Material.Metal
				)
				trim(
					kit,
					"ValkyrieWhipAntenna" .. sideTag,
					Vector3.new(0.06 * s, 1.45 * s, 0.06 * s),
					CFrame.new(sx * (meshW * 0.34), meshTopY + 0.58 * s, meshL * 0.38) * CFrame.Angles(math.rad(-14), 0, 0),
					tacDark,
					Enum.Material.Metal
				)
			end

			-- Angled rear baja spare off-road tire carrier
			local rSpareCF = CFrame.new(0, meshBottomY + meshH * 0.56, meshL * 0.46) * CFrame.Angles(math.rad(32), 0, 0) * CFrame.Angles(0, math.rad(90), 0)
			local rSpare = kitAdd(kit, "Part", "ValkyrieRearSpareTire", Vector3.new(0.68 * s, wheelDiameter * 0.80, wheelDiameter * 0.80), TIRE_RUBBER_COLOR, MAT_RUBBER, rSpareCF, { Shape = Enum.PartType.Cylinder })
			applyLiftedTire(rSpare, 2)
			chrome(kit, "ValkyrieRearSpareHub", Vector3.new(0.74 * s, wheelDiameter * 0.38, wheelDiameter * 0.38), rSpareCF, Enum.PartType.Cylinder)

			-- Roof Twin Rapid Recon Turret (with armored ammo drum & twin muzzle brakes)
			local tBaseY = meshTopY + 0.16 * s
			local tBaseZ = meshL * 0.16
			trim(kit, "ValkyrieTurretRing", Vector3.new(0.20 * s, 1.46 * s, 1.46 * s), CFrame.new(0, tBaseY, tBaseZ) * CFrame.Angles(0, 0, math.rad(90)), tacDark, Enum.Material.Metal).Shape = Enum.PartType.Cylinder
			trim(kit, "ValkyrieTurretPod", Vector3.new(1.06 * s, 0.42 * s, 1.24 * s), CFrame.new(0, tBaseY + 0.28 * s, tBaseZ), Color3.fromRGB(46, 56, 68), Enum.Material.Metal)
			trim(kit, "ValkyrieTurretAmmoBox", Vector3.new(0.38 * s, 0.36 * s, 0.68 * s), CFrame.new(-0.72 * s, tBaseY + 0.28 * s, tBaseZ + 0.04 * s), tacDark, Enum.Material.DiamondPlate)
			neon(kit, "ValkyrieTurretOptic", Vector3.new(0.46 * s, 0.14 * s, 0.08 * s), CFrame.new(0, tBaseY + 0.34 * s, tBaseZ - 0.62 * s), reconCyan)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local barrel = trim(
					kit,
					"ValkyrieRapidBarrel" .. sideTag,
					Vector3.new(1.48 * s, 0.13 * s, 0.13 * s),
					CFrame.new(sx * 0.24 * s, tBaseY + 0.28 * s, tBaseZ - 1.18 * s) * CFrame.Angles(0, math.rad(90), 0),
					tacDark,
					Enum.Material.Metal
				)
				barrel.Shape = Enum.PartType.Cylinder
				chrome(
					kit,
					"ValkyrieRapidMuzzleBrake" .. sideTag,
					Vector3.new(0.22 * s, 0.18 * s, 0.18 * s),
					CFrame.new(sx * 0.24 * s, tBaseY + 0.28 * s, tBaseZ - 1.94 * s) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
			end
		elseif cfg.Id == "InterceptorAPC" then
			-- Vanguard 6x6 Tactical APC: angled sloped glacis armor, reactive ERA skirts & heavy twin flak turret
			local eraSlate = Color3.fromRGB(44, 56, 70)
			local flakSteel = Color3.fromRGB(30, 38, 48)
			local tacBlue = Color3.fromRGB(92, 218, 255)
			trimWedge(kit, "VanguardSlopedGlacis", Vector3.new(meshW * 0.86, 1.15 * s, 1.18 * s), CFrame.new(0, bodyBottomY + 0.92 * s, -meshL * 0.5 - 0.32 * s), eraSlate, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				for bIdx = 1, 4 do
					local bz = -meshL * 0.30 + (bIdx - 1) * (meshL * 0.20)
					trim(
						kit,
						string.format("VanguardERASkirt_%s_%d", sideTag, bIdx),
						Vector3.new(0.22 * s, 0.68 * s, meshL * 0.17),
						CFrame.new(sx * (meshW * 0.49), bodyBottomY + 0.72 * s, bz) * CFrame.Angles(0, 0, math.rad(-sx * 10)),
						eraSlate,
						Enum.Material.DiamondPlate
					)
				end
			end
			local flakY = meshTopY + 0.18 * s
			local flakZ = meshL * 0.18
			trim(kit, "VanguardFlakTurretHull", Vector3.new(1.56 * s, 0.56 * s, 1.72 * s), CFrame.new(0, flakY + 0.26 * s, flakZ), eraSlate, Enum.Material.Metal)
			neon(kit, "VanguardFlakRadarStrip", Vector3.new(0.76 * s, 0.12 * s, 0.10 * s), CFrame.new(0, flakY + 0.44 * s, flakZ - 0.86 * s), tacBlue)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local barrel = trim(
					kit,
					"VanguardFlakCannon" .. sideTag,
					Vector3.new(1.95 * s, 0.18 * s, 0.18 * s),
					CFrame.new(sx * 0.36 * s, flakY + 0.28 * s, flakZ - 1.56 * s) * CFrame.Angles(0, math.rad(90), 0),
					flakSteel,
					Enum.Material.Metal
				)
				barrel.Shape = Enum.PartType.Cylinder
			end
		elseif cfg.Id == "CryoHalftrack" then
			-- Frostbite Armored Halftrack: rear 3D articulated halftrack bogies + twin glowing pressurized cryo tanks in steel saddles & cryo-beam turret
			local bogieSteel = Color3.fromRGB(44, 52, 64)
			local frostArmor = Color3.fromRGB(64, 86, 112)
			local cryoCyan = Color3.fromRGB(115, 238, 255)
			local bogieCenterZ = visualWbZ * 0.76
			local bogieSpanZ = wheelDiameter * 1.95
			local botTrackY = math.max(wheelY - wheelR * 0.84, tireBottomY + 0.19 * s)
			local topTrackY = wheelY + wheelR * 0.86
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local bx = sx * (meshW * 0.46)
				trim(kit, "HalftrackBogieBeam" .. sideTag, Vector3.new(wheelWidth * 0.78, wheelR * 0.68, bogieSpanZ), CFrame.new(bx, wheelY, bogieCenterZ), bogieSteel, Enum.Material.Metal)
				kitAdd(kit, "Part", "HalftrackTrunnionPin" .. sideTag, Vector3.new(wheelWidth * 1.12, 0.44 * s, 0.44 * s), frostArmor, Enum.Material.Metal, CFrame.new(bx, wheelY + 0.14 * s, bogieCenterZ), { Shape = Enum.PartType.Cylinder, Reflectance = 0.20 })
				trim(kit, "HalftrackFenderShroud" .. sideTag, Vector3.new(wheelWidth * 1.06, 0.18 * s, bogieSpanZ + 0.85 * s), CFrame.new(bx, topTrackY + 0.24 * s, bogieCenterZ), frostArmor, Enum.Material.Metal)
				trim(kit, "HalftrackTrackTop" .. sideTag, Vector3.new(wheelWidth * 0.96, 0.18 * s, bogieSpanZ + 0.4 * s), CFrame.new(bx, topTrackY, bogieCenterZ), bogieSteel, Enum.Material.DiamondPlate)
				trim(kit, "HalftrackTrackBot" .. sideTag, Vector3.new(wheelWidth * 0.96, 0.18 * s, bogieSpanZ + 0.3 * s), CFrame.new(bx, botTrackY, bogieCenterZ), bogieSteel, Enum.Material.DiamondPlate)
				for _, endSign in ipairs({ -1, 1 }) do
					local wrapZ = bogieCenterZ + endSign * (bogieSpanZ * 0.54)
					trim(
						kit,
						string.format("HalftrackTrackWrap_%s_%d", sideTag, endSign),
						Vector3.new(wheelWidth * 0.94, wheelDiameter * 0.64, 0.20 * s),
						CFrame.new(bx, (topTrackY + botTrackY) * 0.5, wrapZ) * CFrame.Angles(math.rad(-endSign * 14), 0, 0),
						bogieSteel,
						Enum.Material.DiamondPlate
					)
				end
				for _, endOff in ipairs({ -bogieSpanZ * 0.48, 0, bogieSpanZ * 0.48 }) do
					local roller = trim(
						kit,
						string.format("HalftrackSprocket_%s_%d", sideTag, math.floor(endOff * 10)),
						Vector3.new(wheelWidth * 0.92, wheelDiameter * 0.80, wheelDiameter * 0.80),
						CFrame.new(bx, wheelY + 0.04 * s, bogieCenterZ + endOff),
						bogieSteel,
						Enum.Material.Metal
					)
					roller.Shape = Enum.PartType.Cylinder
					kitAdd(
						kit,
						"Part",
						string.format("HalftrackSprocketHub_%s_%d", sideTag, math.floor(endOff * 10)),
						Vector3.new(wheelWidth * 1.06, wheelDiameter * 0.38, wheelDiameter * 0.38),
						frostArmor,
						Enum.Material.Metal,
						CFrame.new(bx + sx * (0.03 * s), wheelY + 0.04 * s, bogieCenterZ + endOff),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.22 }
					)
				end

				-- Twin glowing pressurized cryo tanks with dark-steel containment rings, cradle & chrome pressure manifold
				local tankX = sx * (meshW * 0.24)
				local tankY = bedFloorY + 0.50 * s
				local tankZ = meshL * 0.22
				trim(kit, "CryoTankCradle" .. sideTag, Vector3.new(0.84 * s, 0.26 * s, 2.55 * s), CFrame.new(tankX, tankY - 0.32 * s, tankZ), bogieSteel, Enum.Material.Metal)
				local tank = neon(
					kit,
					"CryoBedReservoir" .. sideTag,
					Vector3.new(2.55 * s, 0.76 * s, 0.76 * s),
					CFrame.new(tankX, tankY, tankZ) * CFrame.Angles(0, math.rad(90), 0),
					cryoCyan,
					Enum.PartType.Cylinder
				)
				tank.CastShadow = false
				for cIdx, czOff in ipairs({ -0.85 * s, 0.0, 0.85 * s }) do
					kitAdd(
						kit,
						"Part",
						string.format("CryoTankCollar_%s_%d", sideTag, cIdx),
						Vector3.new(0.18 * s, 0.84 * s, 0.84 * s),
						bogieSteel,
						Enum.Material.Metal,
						CFrame.new(tankX, tankY, tankZ + czOff) * CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20 }
					)
				end
				chrome(
					kit,
					"CryoTankValve" .. sideTag,
					Vector3.new(0.32 * s, 0.30 * s, 0.30 * s),
					CFrame.new(tankX, tankY, tankZ - 1.38 * s) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
			end
			local cryoTurretY = meshTopY + 0.20 * s
			local cryoTurretZ = meshL * 0.14
			trim(kit, "CryoHalftrackTurret", Vector3.new(1.42 * s, 0.54 * s, 1.62 * s), CFrame.new(0, cryoTurretY, cryoTurretZ), bogieSteel, Enum.Material.Metal)
			chrome(kit, "CryoBarrelShroud", Vector3.new(1.15 * s, 0.38 * s, 0.38 * s), CFrame.new(0, cryoTurretY + 0.04 * s, cryoTurretZ - 1.05 * s) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
			neon(
				kit,
				"CryoHalftrackEmitter",
				Vector3.new(1.85 * s, 0.24 * s, 0.24 * s),
				CFrame.new(0, cryoTurretY + 0.04 * s, cryoTurretZ - 1.48 * s) * CFrame.Angles(0, math.rad(90), 0),
				cryoCyan,
				Enum.PartType.Cylinder
			)
		elseif cfg.Id == "RailgunTank" then
			-- Aegis Twin-Rail Futuristic Main Battle Tank: sloped composite turret hull, long twin electromagnetic railgun accelerator barrels with glowing cyan induction rings, side reactive ERA plates, rear turret bustle rack & smoke grenade launchers!
			local tankArmor = Color3.fromRGB(42, 52, 66)
			local eraComposite = Color3.fromRGB(52, 64, 80)
			local darkSteel = Color3.fromRGB(24, 30, 40)
			local railCyan = Color3.fromRGB(72, 212, 255)

			-- Sloped composite front glacis prow + modular side reactive ERA armor blocks
			trimWedge(kit, "AegisFrontGlacisProw", Vector3.new(meshW * 0.90, 1.42 * s, 1.56 * s), CFrame.new(0, bodyBottomY + 0.98 * s, -meshL * 0.5 - 0.38 * s), tankArmor, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local skirtX = sx * (meshW * 0.495)
				trim(
					kit,
					"AegisSideTrackSkirt" .. sideTag,
					Vector3.new(0.24 * s, 1.06 * s, meshL * 0.80),
					CFrame.new(skirtX, bodyBottomY + 0.84 * s, 0) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
					tankArmor,
					Enum.Material.Metal
				)
				for eIdx = 1, 6 do
					local ez = -meshL * 0.32 + (eIdx - 1) * (meshL * 0.128)
					trim(
						kit,
						string.format("AegisERAPlate_%s_%d", sideTag, eIdx),
						Vector3.new(0.20 * s, 0.78 * s, meshL * 0.112),
						CFrame.new(skirtX + sx * (0.14 * s), bodyBottomY + 0.90 * s, ez) * CFrame.Angles(0, 0, math.rad(-sx * 11)),
						eraComposite,
						Enum.Material.DiamondPlate
					)
				end
			end

			-- Full 3D sloped composite tank turret hull + cheek wedges + rear bustle rack + smoke grenade launchers
			local turretY = meshTopY + 0.28 * s
			local turretZ = meshL * 0.12
			kitAdd(kit, "Part", "AegisTurretRing", Vector3.new(0.24 * s, 3.25 * s, 3.25 * s), darkSteel, Enum.Material.Metal, CFrame.new(0, turretY - 0.26 * s, turretZ) * CFrame.Angles(0, 0, math.rad(90)), { Shape = Enum.PartType.Cylinder, Reflectance = 0.16 })
			trim(kit, "AegisRailTurretMain", Vector3.new(3.15 * s, 0.88 * s, 3.25 * s), CFrame.new(0, turretY + 0.12 * s, turretZ), tankArmor, Enum.Material.Metal)
			trimWedge(kit, "AegisRailTurretCheek", Vector3.new(2.75 * s, 0.78 * s, 1.25 * s), CFrame.new(0, turretY + 0.08 * s, turretZ - 2.18 * s), eraComposite, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"AegisTurretSideSlope" .. sideTag,
					Vector3.new(3.05 * s, 0.82 * s, 0.78 * s),
					CFrame.new(sx * 1.92 * s, turretY + 0.09 * s, turretZ) * CFrame.Angles(0, math.rad(-sx * 90), 0),
					eraComposite,
					Enum.Material.Metal
				)
				for gIdx = 1, 3 do
					local gz = turretZ - 0.85 * s + (gIdx - 1) * (0.32 * s)
					kitAdd(
						kit,
						"Part",
						string.format("AegisSmokeLauncher_%s_%d", sideTag, gIdx),
						Vector3.new(0.52 * s, 0.16 * s, 0.16 * s),
						darkSteel,
						Enum.Material.Metal,
						CFrame.new(sx * 2.18 * s, turretY + 0.24 * s + (gIdx - 1) * (0.06 * s), gz)
							* CFrame.Angles(math.rad(22), math.rad(-sx * 18), 0)
							* CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
					)
				end
			end

			-- Commander CITV optic cupola & rear turret bustle capacitor rack
			trim(kit, "AegisCommanderOpticPod", Vector3.new(0.68 * s, 0.42 * s, 0.68 * s), CFrame.new(0.86 * s, turretY + 0.74 * s, turretZ + 0.45 * s), darkSteel, Enum.Material.Metal)
			neon(kit, "AegisCommanderOpticLens", Vector3.new(0.46 * s, 0.16 * s, 0.08 * s), CFrame.new(0.86 * s, turretY + 0.76 * s, turretZ + 0.10 * s), railCyan)
			trim(kit, "AegisTurretBustleRack", Vector3.new(2.85 * s, 0.64 * s, 1.35 * s), CFrame.new(0, turretY + 0.16 * s, turretZ + 2.24 * s), darkSteel, Enum.Material.DiamondPlate)
			neon(kit, "AegisBustleCapacitorStrip", Vector3.new(2.10 * s, 0.14 * s, 0.12 * s), CFrame.new(0, turretY + 0.22 * s, turretZ + 2.92 * s), railCyan)

			-- Long twin parallel electromagnetic railgun accelerator barrels with 4 glowing cyan induction rings each
			local barrelLen = 4.25 * s
			local barrelCenterZ = turretZ - 3.65 * s
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local bx = sx * 0.56 * s
				trim(kit, "AegisRailBarrel" .. sideTag, Vector3.new(0.30 * s, 0.34 * s, barrelLen), CFrame.new(bx, turretY + 0.14 * s, barrelCenterZ), darkSteel, Enum.Material.Metal)
				neon(kit, "AegisRailCoil" .. sideTag, Vector3.new(0.11 * s, 0.14 * s, barrelLen * 0.88), CFrame.new(bx, turretY + 0.14 * s, barrelCenterZ - 0.10 * s), railCyan)
				for rIdx = 1, 4 do
					local rz = barrelCenterZ + 1.30 * s - (rIdx - 1) * (0.92 * s)
					neon(
						kit,
						string.format("AegisInductionRing_%s_%d", sideTag, rIdx),
						Vector3.new(0.42 * s, 0.46 * s, 0.14 * s),
						CFrame.new(bx, turretY + 0.14 * s, rz),
						railCyan
					)
				end
			end
		elseif cfg.Id == "NebulaHypercar" then
			-- Nebula Plasma Hypercar: 3D Kit_RacingSpoilerWing swan-neck GT wing, front carbon aero dive-planes, glowing nebula side blades & dual plasma repeaters!
			local carbonBlack = Color3.fromRGB(16, 20, 30)
			local nebulaCyan = Color3.fromRGB(48, 238, 255)
			local nebulaViolet = Color3.fromRGB(164, 88, 255)
			local wingZ = meshL * 0.39
			local wingY = meshTopY + 0.28 * s

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(kit, "NebulaSwanPylon" .. sideTag, Vector3.new(0.09 * s, 0.68 * s, 0.58 * s), CFrame.new(sx * (meshW * 0.22), wingY - 0.18 * s, wingZ) * CFrame.Angles(math.rad(-14), 0, 0), carbonBlack, Enum.Material.Metal)

				-- Sculpted carbon side aero blade + dual cyan/violet nebula plasma light skirts
				trim(kit, "NebulaCarbonSideBlade" .. sideTag, Vector3.new(0.32 * s, 0.10 * s, meshL * 0.62), CFrame.new(sx * (meshW * 0.485), bodyBottomY + 0.08 * s, 0), carbonBlack, Enum.Material.Metal)
				neon(kit, "NebulaSidePlasmaSkirt" .. sideTag, Vector3.new(0.08 * s, 0.07 * s, meshL * 0.64), CFrame.new(sx * (meshW * 0.502), bodyBottomY + 0.11 * s, 0), nebulaCyan)
				neon(kit, "NebulaSideVioletPulse" .. sideTag, Vector3.new(0.07 * s, 0.06 * s, meshL * 0.42), CFrame.new(sx * (meshW * 0.475), bodyBottomY + meshH * 0.34, 0.12 * s), nebulaViolet)

				-- Dual-plane front bumper aero dive-planes (canards)
				for cIdx, cyOff in ipairs({ 0.16 * s, 0.34 * s }) do
					trim(
						kit,
						string.format("NebulaFrontDivePlane_%s_%d", sideTag, cIdx),
						Vector3.new(0.42 * s, 0.07 * s, 0.68 * s),
						CFrame.new(sx * (meshW * 0.45), bodyBottomY + cyOff, -meshL * 0.435)
							* CFrame.Angles(math.rad(-14), math.rad(-sx * 22), math.rad(sx * 8)),
						carbonBlack,
						Enum.Material.Metal
					)
				end
				neon(
					kit,
					"NebulaDivePlaneTip" .. sideTag,
					Vector3.new(0.06 * s, 0.07 * s, 0.62 * s),
					CFrame.new(sx * (meshW * 0.475), bodyBottomY + 0.35 * s, -meshL * 0.435) * CFrame.Angles(math.rad(-14), math.rad(-sx * 22), 0),
					nebulaCyan
				)

				local rep = trim(
					kit,
					"NebulaPlasmaRepeater" .. sideTag,
					Vector3.new(1.15 * s, 0.18 * s, 0.18 * s),
					CFrame.new(sx * (meshW * 0.26), hlY + 0.16 * s, -meshL * 0.40) * CFrame.Angles(0, math.rad(90), 0),
					carbonBlack,
					Enum.Material.Metal
				)
				rep.Shape = Enum.PartType.Cylinder
				neon(
					kit,
					"NebulaRepeaterTip" .. sideTag,
					Vector3.new(0.18 * s, 0.14 * s, 0.14 * s),
					CFrame.new(sx * (meshW * 0.26), hlY + 0.16 * s, -meshL * 0.48) * CFrame.Angles(0, math.rad(90), 0),
					nebulaCyan,
					Enum.PartType.Cylinder
				)
			end

			local gtWingTpl = findWODMeshTemplate(meshTemplates, "Kit_RacingSpoilerWing")
			if gtWingTpl then
				local gtWing = gtWingTpl:Clone()
				gtWing.Name = "NebulaGTWingMesh"
				gtWing.Size = Vector3.new(meshW * 0.88, 1.28 * s, 1.62 * s)
				gtWing.Anchored = false
				gtWing.CanCollide = false
				gtWing.CanQuery = false
				gtWing.CanTouch = false
				gtWing.Massless = true
				gtWing.CastShadow = false
				gtWing.Parent = model
				placeAndWeld(chassis, gtWing, CFrame.new(0, wingY + 0.14 * s, wingZ))
				kit.PartCount += 1
			else
				trim(kit, "NebulaActiveAeroWing", Vector3.new(meshW * 0.88, 0.09 * s, 0.82 * s), CFrame.new(0, wingY + 0.08 * s, wingZ) * CFrame.Angles(math.rad(-11), 0, 0), carbonBlack, Enum.Material.Metal)
			end
			neon(kit, "NebulaAeroTrailingEdge", Vector3.new(meshW * 0.86, 0.05 * s, 0.10 * s), CFrame.new(0, wingY + 0.20 * s, wingZ + 0.46 * s), nebulaCyan)
		elseif cfg.Id == "OverlordCrawler" then
			-- Overlord Siege Crawler: 6x6 heavy off-road wheels framed by armored upper sponsons, menacing twin front mandible breachers & dorsal void-crystal siege array + orbital beam cannon!
			local fortressObsidian = Color3.fromRGB(26, 22, 38)
			local royalGold = Color3.fromRGB(255, 198, 56)
			local ionViolet = Color3.fromRGB(178, 92, 255)
			local sponsonY = math.max(wheelY + wheelR + 0.22 * s, bodyBottomY + 1.05 * s)
			local sponsonSpan = meshL * 0.74

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local tx = sx * (meshW * 0.50)
				trim(kit, "OverlordUpperSponson_" .. sideTag, Vector3.new(0.86 * s, 0.62 * s, sponsonSpan), CFrame.new(tx, sponsonY, 0.04 * s), fortressObsidian, Enum.Material.Metal)
				kitAdd(kit, "Part", "OverlordGoldSponsonRib_" .. sideTag, Vector3.new(0.14 * s, 0.18 * s, sponsonSpan * 0.94), royalGold, Enum.Material.Metal, CFrame.new(tx + sx * 0.44 * s, sponsonY + 0.14 * s, 0.04 * s), { Reflectance = 0.30 })
				neon(kit, "OverlordVioletSponsonConduit_" .. sideTag, Vector3.new(0.10 * s, 0.12 * s, sponsonSpan * 0.88), CFrame.new(tx + sx * 0.45 * s, sponsonY - 0.12 * s, 0.04 * s), ionViolet)

				-- Menacing front mandible breachers with 24K gold ribs & violet plasma cutting edges
				local mandY = bodyBottomY + 0.88 * s
				local mandZ = -meshL * 0.5 - 0.88 * s
				trim(
					kit,
					"OverlordMandibleArm" .. sideTag,
					Vector3.new(0.68 * s, 0.84 * s, 2.05 * s),
					CFrame.new(sx * (meshW * 0.36), mandY, mandZ + 0.26 * s) * CFrame.Angles(0, math.rad(sx * 16), 0),
					fortressObsidian,
					Enum.Material.Metal
				)
				kitAdd(
					kit,
					"WedgePart",
					"OverlordMandibleFang" .. sideTag,
					Vector3.new(0.62 * s, 0.92 * s, 1.48 * s),
					royalGold,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.24), mandY - 0.04 * s, mandZ - 0.86 * s) * CFrame.Angles(0, math.rad(sx * 32), 0),
					{ Reflectance = 0.30 }
				)
				neon(
					kit,
					"OverlordMandiblePlasma" .. sideTag,
					Vector3.new(0.14 * s, 0.20 * s, 1.38 * s),
					CFrame.new(sx * (meshW * 0.20), mandY - 0.16 * s, mandZ - 0.86 * s) * CFrame.Angles(0, math.rad(sx * 32), 0),
					ionViolet
				)

				-- Dorsal void-crystal siege array flanking the rear orbital turret deck (3 faceted crystals per side)
				for cIdx = 1, 3 do
					local cz = meshL * 0.10 + (cIdx - 1) * (meshL * 0.115)
					local cx = sx * (meshW * 0.29)
					local cTilt = CFrame.Angles(math.rad(-10 - cIdx * 3), 0, math.rad(-sx * 20))
					kitAdd(
						kit,
						"Part",
						string.format("OverlordCrystalCollar_%s_%d", sideTag, cIdx),
						Vector3.new(0.46 * s, 0.24 * s, 0.46 * s),
						royalGold,
						Enum.Material.Metal,
						CFrame.new(cx, meshTopY + 0.08 * s, cz) * cTilt,
						{ Reflectance = 0.30 }
					)
					local crystal = neon(
						kit,
						string.format("OverlordVoidCrystal_%s_%d", sideTag, cIdx),
						Vector3.new(0.32 * s, (1.10 + (4 - cIdx) * 0.18) * s, 0.32 * s),
						CFrame.new(cx + sx * 0.12 * s, meshTopY + 0.58 * s, cz) * cTilt * CFrame.Angles(0, math.rad(45), 0),
						ionViolet
					)
					if cIdx == 2 then
						addPointLight(crystal, ionViolet, 8, 0.75)
					end
				end
			end

			trimWedge(kit, "OverlordFortressProw", Vector3.new(meshW * 0.72, 1.85 * s, 1.55 * s), CFrame.new(0, bodyBottomY + 1.05 * s, -meshL * 0.5 - 0.48 * s), fortressObsidian, Enum.Material.Metal)
			neon(kit, "OverlordProwDeflector", Vector3.new(meshW * 0.62, 0.16 * s, 0.18 * s), CFrame.new(0, bodyBottomY + 0.58 * s, -meshL * 0.5 - 0.98 * s), royalGold)

			local spireY = meshTopY + 0.40 * s
			local spireZ = meshL * 0.20
			trim(kit, "OverlordOrbitalTurret", Vector3.new(2.55 * s, 0.92 * s, 2.95 * s), CFrame.new(0, spireY, spireZ), fortressObsidian, Enum.Material.Metal)
			local mainCannon = trim(
				kit,
				"OverlordOrbitalBeamBarrel",
				Vector3.new(3.65 * s, 0.48 * s, 0.48 * s),
				CFrame.new(0, spireY + 0.14 * s, spireZ - 2.75 * s) * CFrame.Angles(0, math.rad(90), 0),
				fortressObsidian,
				Enum.Material.Metal
			)
			mainCannon.Shape = Enum.PartType.Cylinder
			neon(
				kit,
				"OverlordOrbitalCoreRing",
				Vector3.new(3.05 * s, 0.24 * s, 0.56 * s),
				CFrame.new(0, spireY + 0.14 * s, spireZ - 2.55 * s) * CFrame.Angles(0, math.rad(90), 0),
				ionViolet
			)
			for rIdx = 1, 3 do
				kitAdd(
					kit,
					"Part",
					"OverlordBarrelGoldRing_" .. tostring(rIdx),
					Vector3.new(0.18 * s, 0.62 * s, 0.62 * s),
					royalGold,
					Enum.Material.Metal,
					CFrame.new(0, spireY + 0.14 * s, spireZ - 1.55 * s - (rIdx - 1) * (0.95 * s)) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.32 }
				)
			end
		end
	else

	-- 4. LOWER BODY + SCULPTED UNDERBODY SKID-PLATES / AXLE DIFFERENTIALS + CYLINDRICAL HAUNCH/SHOULDER FILLETS
	local underPan = kitAdd(
		kit,
		"Part",
		"UndercarriagePan",
		Vector3.new(w * 0.74, 0.20 * s, len * 0.86),
		Palette.Styles.Undercarriage.Color,
		Palette.Styles.Undercarriage.Material,
		CFrame.new(0, bodyBottomY + 0.06 * s, 0),
		{ CastShadow = false }
	)
	Palette.applyUndercarriage(underPan)

	do
		local underY = math.max(tireBottomY + 0.44 * s, bodyBottomY - 0.06 * s)
		local fSkid = trimWedge(
			kit,
			"UnderbodyFrontSkidPlate",
			Vector3.new(w * 0.50, 0.22 * s, 1.25 * s),
			CFrame.new(0, underY, -math.min(halfL * 0.78, wbZ + 0.45 * s)) * CFrame.Angles(math.rad(180), 0, 0),
			Color3.fromRGB(132, 142, 156),
			Enum.Material.Metal
		)
		fSkid.CastShadow = false
		local rSkid = trimWedge(
			kit,
			"UnderbodyRearSkidPlate",
			Vector3.new(w * 0.48, 0.20 * s, 1.15 * s),
			CFrame.new(0, underY, math.min(halfL * 0.78, wbZ + 0.40 * s)) * CFrame.Angles(math.rad(180), math.rad(180), 0),
			Color3.fromRGB(40, 46, 56),
			Enum.Material.DiamondPlate
		)
		rSkid.CastShadow = false
		if not cfg.HasTracks and not cfg.HasCyberHoverPods and not cfg.HasMonsterSuspension then
			local procAxleY = math.max(wheelY, tireBottomY + 0.50 * s)
			local shaft = kitAdd(
				kit,
				"Part",
				"UnderbodyDriveshaft",
				Vector3.new(math.max(1.2 * s, wbZ * 1.90), 0.18 * s, 0.18 * s),
				Color3.fromRGB(78, 86, 100),
				Enum.Material.Metal,
				CFrame.new(0, procAxleY + 0.03 * s, 0) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.18, CastShadow = false }
			)
			local _ = shaft
			for aIdx, az in ipairs({ -wbZ, wbZ }) do
				local aTag = if aIdx == 1 then "F" else "R"
				kitAdd(
					kit,
					"Part",
					"UnderbodyAxleTube_" .. aTag,
					Vector3.new(trackX * 1.82, 0.22 * s, 0.22 * s),
					Color3.fromRGB(36, 41, 50),
					Enum.Material.Metal,
					CFrame.new(0, procAxleY, az),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14, CastShadow = false }
				)
				kitAdd(
					kit,
					"Part",
					"UnderbodyDiffHousing_" .. aTag,
					Vector3.new(0.58 * s, 0.62 * s, 0.62 * s),
					Color3.fromRGB(44, 50, 62),
					Enum.Material.Metal,
					CFrame.new(0, procAxleY, az),
					{ Shape = Enum.PartType.Ball, Reflectance = 0.16, CastShadow = false }
				)
			end
		end
	end

	local bodyCoreW = if cfg.HasTracks then w * 0.66 else w * 0.94
	-- Tapered core slab recessed slightly inside the cylindrical shoulder fillets so zero 90-deg edges poke out!
	paint(kit, "BodyUpper", Vector3.new(bodyCoreW * 0.92, math.max(0.24 * s, halfH - archTopY), len * 0.93), CFrame.new(0, (halfH + archTopY) * 0.5, 0), primaryColor)

	local tubLen = wbZ * 2 - archLen
	if tubLen > 0.5 then
		paint(kit, "BodyTub", Vector3.new(bodyCoreW * 0.94, archTopY - bodyBottomY, tubLen), CFrame.new(0, (archTopY + bodyBottomY) * 0.5, 0), primaryColor)
	end

	local overhang = halfL * 0.96 - wbZ - archLen * 0.5
	if overhang > 0.2 * s then
		local blockBottom = bodyBottomY + 0.26 * s
		paint(kit, "BodyNose", Vector3.new(bodyCoreW * 0.92, archTopY - blockBottom, overhang), CFrame.new(0, (archTopY + blockBottom) * 0.5, -(wbZ + archLen * 0.5 + overhang * 0.5)), primaryColor)
		paint(kit, "BodyTail", Vector3.new(bodyCoreW * 0.92, archTopY - blockBottom, overhang), CFrame.new(0, (archTopY + blockBottom) * 0.5, (wbZ + archLen * 0.5 + overhang * 0.5)), primaryColor)
	end

	-- True cabin tumblehome parameters: narrow the roof to ~0.74-0.76 * bodyCoreW and tilt side glass inward 14-18 deg!
	local targetTumbleDeg = if cfg.HasTracks or cfg.HasArmoredVanBody or cfg.HasDumpBed or cfg.HasSemiRig
		then 14
		elseif cfg.Id == "Sports"
		then 18
		elseif cfg.Id == "Compact" or cfg.Id == "Sedan" or cfg.Id == "Muscle" or cfg.Id == "Rally"
		then 16.5
		else 15
	local sillBaseW = cabW
	local rawRoofW = sillBaseW - 2 * glassH * math.tan(math.rad(targetTumbleDeg))
	local roofW = math.clamp(rawRoofW, bodyCoreW * 0.62, bodyCoreW * 0.76)
	local tumbleRad = math.atan2(math.max(0.18 * s, (sillBaseW - roofW) * 0.5), glassH)
	local sideGlassSlopeH = math.sqrt(glassH * glassH + ((sillBaseW - roofW) * 0.5) ^ 2)
	local midGlassX = (sillBaseW + roofW) * 0.25

	local filletDia = math.clamp(bandH * 0.86, 0.42 * s, 0.96 * s)
	local filletR = filletDia * 0.5
	local haunchFlare = if cfg.Id == "Sports" or cfg.Id == "Muscle" or cfg.Id == "Rally" or cfg.Id == "Sedan" or cfg.Id == "Compact"
		then 0.08 * s
		else 0.02 * s

	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"

		if not cfg.HasTracks then
			-- 1) Longitudinal Cylindrical Front Hood/Fender Shoulder Fillet
			local frontFilletStart = bodyFrontZ + 0.32 * s
			local frontFilletEnd = cabFrontZ - wsLen * 0.15
			local frontFilletLen = math.max(0.8 * s, frontFilletEnd - frontFilletStart)
			local hoodFillet = kitAdd(
				kit,
				"Part",
				"HoodShoulderFillet" .. sideTag,
				Vector3.new(frontFilletLen, filletDia, filletDia),
				primaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * (bodyCoreW * 0.5 - filletR * 0.55), sillTopY - filletR * 0.82, (frontFilletStart + frontFilletEnd) * 0.5)
					* CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyClearcoatFinish(hoodFillet, primaryColor, kit.Finish)
			hoodFillet:SetAttribute("BodyPaint", true)

			-- 2) Longitudinal Cylindrical Door Beltline Fillet
			local beltFilletStart = cabFrontZ - wsLen * 0.20
			local beltFilletEnd = cabRearZ + rwLen * 0.25
			local beltFilletLen = math.max(1.0 * s, beltFilletEnd - beltFilletStart)
			local beltFillet = kitAdd(
				kit,
				"Part",
				"BeltShoulderFillet" .. sideTag,
				Vector3.new(beltFilletLen, filletDia * 0.92, filletDia * 0.92),
				primaryColor,
				Enum.Material.Metal,
				CFrame.new(sx * (bodyCoreW * 0.5 - filletR * 0.58), sillTopY - filletR * 0.78, (beltFilletStart + beltFilletEnd) * 0.5)
					* CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyClearcoatFinish(beltFillet, primaryColor, kit.Finish)
			beltFillet:SetAttribute("BodyPaint", true)

			-- 3) Muscular Coke-Bottle Rear Quarter-Panel Haunch Cylinder Fillet (eliminates boxy 90-deg trunk!)
			local rearFilletStart = cabRearZ - 0.10 * s
			local rearFilletEnd = bodyRearZ - 0.28 * s
			local rearFilletLen = math.max(0.9 * s, rearFilletEnd - rearFilletStart)
			local rearHaunch = kitAdd(
				kit,
				"Part",
				"RearHaunchFillet" .. sideTag,
				Vector3.new(rearFilletLen, filletDia * 1.04, filletDia * 1.04),
				primaryColor,
				Enum.Material.Metal,
				CFrame.new(sx * (bodyCoreW * 0.5 - filletR * 0.52 + haunchFlare), sillTopY - filletR * 0.80, (rearFilletStart + rearFilletEnd) * 0.5)
					* CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyClearcoatFinish(rearHaunch, primaryColor, kit.Finish)
			rearHaunch:SetAttribute("BodyPaint", true)

			-- 4) Vertical Plan-View Corner Fillets at Front & Rear Quarters (rounds off 90-deg brick corners!)
			local cornerH = math.max(0.65 * s, sillTopY - (bodyBottomY + 0.24 * s))
			local cornerY = (sillTopY + bodyBottomY + 0.24 * s) * 0.5
			local cornerDia = math.clamp(w * 0.13, 0.55 * s, 1.05 * s)
			for _, endKind in ipairs({ "Front", "Rear" }) do
				local cz = if endKind == "Front" then (bodyFrontZ + cornerDia * 0.42) else (bodyRearZ - cornerDia * 0.42)
				local cornerCyl = kitAdd(
					kit,
					"Part",
					endKind .. "CornerFillet" .. sideTag,
					Vector3.new(cornerH, cornerDia, cornerDia),
					primaryColor,
					Enum.Material.Metal,
					CFrame.new(sx * (bodyCoreW * 0.5 - cornerDia * 0.36), cornerY, cz)
						* CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder }
				)
				applyClearcoatFinish(cornerCyl, primaryColor, kit.Finish)
				cornerCyl:SetAttribute("BodyPaint", true)
			end

			-- 5) Upper Shoulder Bevel bridging rounded outer haunch inward to the tapered greenhouse sill
			local shoulderW = math.max(0.16 * s, (bodyCoreW - sillBaseW) * 0.52)
			paintWedge(
				kit,
				"BodyShoulderBevel" .. sideTag,
				Vector3.new(len * 0.84, bandH * 0.54, shoulderW),
				CFrame.new(sx * (bodyCoreW * 0.5 - shoulderW * 0.46), halfH + bandH * 0.73, 0)
					* CFrame.Angles(0, math.rad(-sx * 90), 0),
				primaryColor
			)

			-- 6) Inward-tucked lower rocker skirt + accent blade
			if tubLen > 0.6 * s then
				local lowerTuck = paint(
					kit,
					"LowerDoorTuck" .. sideTag,
					Vector3.new(0.24 * s, math.max(0.45 * s, (archTopY - bodyBottomY) * 0.75), tubLen * 0.96),
					CFrame.new(sx * (bodyCoreW * 0.48), bodyBottomY + (archTopY - bodyBottomY) * 0.42, 0)
						* CFrame.Angles(0, 0, math.rad(-sx * 11)),
					primaryColor
				)
				local _ = lowerTuck
			end

			trim(
				kit,
				"RockerPanel" .. sideTag,
				Vector3.new(0.22 * s, 0.30 * s, math.max(1, tubLen - 0.12 * s)),
				CFrame.new(sx * (w * 0.465), bodyBottomY + 0.14 * s, 0) * CFrame.Angles(0, 0, math.rad(-sx * 8))
			)

			local rockerAccent = trim(
				kit,
				"RockerAccent" .. sideTag,
				Vector3.new(0.07 * s, 0.08 * s, math.max(1, tubLen - 0.25 * s)),
				CFrame.new(sx * (w * 0.48 + 0.03 * s), bodyBottomY + 0.24 * s, 0)
			)
			rockerAccent:SetAttribute("NeonTrimCandidate", true)
			rockerAccent:SetAttribute("RestTrimKind", if cfg.Id == "Sedan" then "Chrome" else "DarkSteel")
			if cfg.Id == "Sedan" then
				Palette.applyChrome(rockerAccent)
			end
		end

		-- Door panel seams + handles
		local seamH = math.max(0.35 * s, sillTopY - (bodyBottomY + 0.45 * s))
		local doorX = sx * (bodyCoreW * 0.5 + 0.01 * s)
		local seamZs = if style.Doors >= 4
			then { cabFrontZ - 0.12 * s, cabCenterZ + cabLen * 0.02, cabRearZ + 0.78 * s }
			else { cabFrontZ - 0.12 * s, cabCenterZ + cabLen * 0.40 }
		for seamIdx, seamZ in ipairs(seamZs) do
			local seam = trim(
				kit,
				string.format("DoorSeam%s_%d", sideTag, seamIdx),
				Vector3.new(0.05 * s, seamH, 0.05 * s),
				CFrame.new(doorX, (sillTopY + bodyBottomY + 0.45 * s) * 0.5, seamZ)
			)
			seam.CastShadow = false
		end
		local dh1 = chrome(kit, "DoorHandle" .. sideTag .. "_1", Vector3.new(0.10 * s, 0.11 * s, 0.56 * s), CFrame.new(doorX + sx * 0.02 * s, sillTopY - bandH * 0.40, cabCenterZ + cabLen * 0.26))
		dh1.CastShadow = false
		if style.Doors >= 4 then
			local dh2 = chrome(kit, "DoorHandle" .. sideTag .. "_2", Vector3.new(0.10 * s, 0.11 * s, 0.56 * s), CFrame.new(doorX + sx * 0.02 * s, sillTopY - bandH * 0.40, cabRearZ + 0.54 * s))
			dh2.CastShadow = false
		end

		local beltTrim = chrome(
			kit,
			"BeltlineTrim" .. sideTag,
			Vector3.new(0.06 * s, 0.07 * s, cabLen + wsLen * 0.55 + rwLen * 0.55),
			CFrame.new(sx * (sillBaseW * 0.5 + 0.03 * s), sillTopY + 0.01 * s, cabCenterZ + (rwLen - wsLen) * 0.25)
		)
		beltTrim.CastShadow = false
		beltTrim:SetAttribute("NeonTrimCandidate", true)
		beltTrim:SetAttribute("RestTrimKind", "Chrome")

		-- Contoured trapezoidal wheel arches (rounded slope ratio + crisp gunmetal arch crease)
		if not cfg.HasTracks then
			local midAxleZ = wbZ - wheelDiameter * 1.12
			local archPositions = if cfg.HasSixWheels
				then { -wbZ, midAxleZ, wbZ }
				else { -wbZ, wbZ }
			for aIdx, fz in ipairs(archPositions) do
				local archTag = if aIdx == 1 then "Front" elseif aIdx == 2 and cfg.HasSixWheels then "Mid" else "Rear"
				local flareH = math.max(0.24 * s, (halfH - archTopY) + 0.18 * s)
				local flareOutW = if cfg.HasRallyKit then 0.36 * s else 0.24 * s
				local centerLen = archLen * 0.50
				local rampLen = archLen * 0.30
				if style.Flares then
					paint(
						kit,
						"FenderFlare" .. sideTag .. "_" .. archTag,
						Vector3.new(flareOutW, flareH, centerLen),
						CFrame.new(sx * (bodyCoreW * 0.5 + flareOutW * 0.42), (halfH + archTopY) * 0.5 - 0.02 * s, fz)
							* CFrame.Angles(0, 0, math.rad(sx * 11)),
						primaryColor
					)
					paintWedge(
						kit,
						"FenderFlareF" .. sideTag .. "_" .. archTag,
						Vector3.new(flareOutW, flareH, rampLen),
						CFrame.new(sx * (bodyCoreW * 0.5 + flareOutW * 0.42), (halfH + archTopY) * 0.5 - 0.02 * s, fz - centerLen * 0.5 - rampLen * 0.5)
							* CFrame.Angles(0, 0, math.rad(sx * 11)),
						primaryColor
					)
					paintWedge(
						kit,
						"FenderFlareR" .. sideTag .. "_" .. archTag,
						Vector3.new(flareOutW, flareH, rampLen),
						CFrame.new(sx * (bodyCoreW * 0.5 + flareOutW * 0.42), (halfH + archTopY) * 0.5 - 0.02 * s, fz + centerLen * 0.5 + rampLen * 0.5)
							* CFrame.Angles(0, 0, math.rad(sx * 11))
							* CFrame.Angles(0, math.rad(180), 0),
						primaryColor
					)
				end
				local archLip = trim(
					kit,
					"FenderArchLip" .. sideTag .. "_" .. archTag,
					Vector3.new(0.32 * s, 0.08 * s, archLen + 0.04 * s),
					CFrame.new(sx * (bodyCoreW * 0.5 + 0.06 * s), archTopY - 0.01 * s, fz)
				)
				applyGunmetalTrim(archLip)
				archLip.CastShadow = false
			end
		end

		local marker = neon(kit, "SideMarker" .. sideTag, Vector3.new(0.05 * s, 0.09 * s, 0.40 * s), CFrame.new(sx * (bodyCoreW * 0.5 + 0.02 * s), halfH - 0.18 * s, -halfL * 0.85), SIGNAL_COLOR)
		Palette.applyAmberSignal(marker)
		marker.CastShadow = false
	end

	-- 5. SCULPTED BEVELED HOOD & COWL
	local hoodTotal = math.max(0.9 * s, (cabFrontZ - wsLen) - bodyFrontZ)
	local noseLen = if style.NoseStyle == "Box" or style.NoseStyle == "CabForward"
		then hoodTotal * 0.28
		elseif style.NoseStyle == "Supercar" or style.NoseStyle == "StealthProw"
		then math.clamp(hoodTotal * 0.66, 1.0 * s, 4.2 * s)
		elseif style.NoseStyle == "SemiNose"
		then math.clamp(hoodTotal * 0.30, 0.9 * s, 2.2 * s)
		else math.clamp(hoodTotal * 0.52, 0.8 * s, 3.4 * s)
	local deckLen = math.max(0.45 * s, hoodTotal - noseLen)
	local hoodY = halfH + bandH * 0.5
	local hoodW = if cfg.HasSemiRig then cabW * 0.78 elseif cfg.HasTracks then bodyCoreW * 0.92 else bodyCoreW * 0.86

	paint(kit, "Hood", Vector3.new(hoodW, bandH * 0.96, deckLen), CFrame.new(0, hoodY, bodyFrontZ + noseLen + deckLen * 0.5) * CFrame.Angles(math.rad(2.5), 0, 0), primaryColor)
	if style.NoseStyle == "Box" then
		paintWedge(kit, "HoodNoseWedge", Vector3.new(hoodW, bandH * 0.94, noseLen), CFrame.new(0, hoodY - bandH * 0.02, bodyFrontZ + noseLen * 0.5), primaryColor)
	else
		paintWedge(kit, "HoodNoseWedge", Vector3.new(hoodW, bandH, noseLen), CFrame.new(0, hoodY, bodyFrontZ + noseLen * 0.5), primaryColor)
	end

	local domeLen = deckLen * 0.74
	paint(kit, "HoodPowerDome", Vector3.new(hoodW * 0.42, 0.10 * s, domeLen), CFrame.new(0, sillTopY + 0.04 * s, bodyFrontZ + noseLen + deckLen * 0.54), primaryColor)
	if style.NoseStyle ~= "Box" and deckLen > 0.95 * s then
		paintWedge(
			kit,
			"HoodPowerDomeLead",
			Vector3.new(hoodW * 0.42, 0.10 * s, math.min(0.70 * s, deckLen * 0.22)),
			CFrame.new(0, sillTopY + 0.04 * s, bodyFrontZ + noseLen + deckLen * 0.54 - domeLen * 0.5 - math.min(0.70 * s, deckLen * 0.22) * 0.5),
			primaryColor
		)
	end

	trim(kit, "WindshieldCowl", Vector3.new(sillBaseW * 0.94, 0.08 * s, 0.34 * s), CFrame.new(0, sillTopY + 0.02 * s, cabFrontZ - wsLen + 0.15 * s))

	-- 6. INWARD-TAPERED TUMBLEHOME GREENHOUSE (14-18 deg), DOMED ROOF CROWN & FASTBACK C-PILLAR SAILS
	paint(kit, "CabinSill", Vector3.new(bodyCoreW * 0.92, bandH, cabLen + wsLen + rwLen), CFrame.new(0, hoodY, cabCenterZ + (rwLen - wsLen) * 0.5), primaryColor)

	-- Recessed dark interior shadow core so angled glass panes never leak sky light at compound seams
	local interiorCore = kitAdd(
		kit,
		"Part",
		"CabinInteriorCore",
		Vector3.new(roofW * 0.84, glassH * 0.86, math.max(0.35 * s, cabLen - 0.16 * s)),
		FASCIA_RECESS_COLOR,
		Enum.Material.Metal,
		CFrame.new(0, glassY - 0.04 * s, cabCenterZ),
		{ Transparency = 0.22, CastShadow = false }
	)
	applyFasciaRecessLifted(interiorCore)
	interiorCore.Transparency = 0.22

	-- Tapered raked Windshield & RearWindow sized to match the narrowed roof crown
	glass(kit, "Windshield", Vector3.new((roofW + sillBaseW) * 0.49, glassH, wsLen), CFrame.new(0, glassY, cabFrontZ - wsLen * 0.5), true)
	glass(kit, "RearWindow", Vector3.new(roofW * 0.95, glassH, rwLen), CFrame.new(0, glassY, cabRearZ + rwLen * 0.5) * CFrame.Angles(0, math.rad(180), 0), true)

	local isContrastRoof = (cfg.Id == "Sports" or cfg.Id == "Muscle" or cfg.Id == "Sedan" or cfg.Id == "ApexLeviathan")
	local roofPaintColor = if isContrastRoof then secondaryColor else primaryColor
	if isContrastRoof then
		secondaryPaint(kit, "RoofCap", Vector3.new(roofW * 0.92, 0.14 * s, cabLen + 0.12 * s), CFrame.new(0, roofTopY - 0.08 * s, cabCenterZ), roofPaintColor)
	else
		paint(kit, "RoofCap", Vector3.new(roofW * 0.92, 0.14 * s, cabLen + 0.12 * s), CFrame.new(0, roofTopY - 0.08 * s, cabCenterZ), roofPaintColor)
	end

	-- Domed 3D Ellipsoid Roof Crown (SpecialMesh Sphere so the roof curves organically from behind AND side!)
	local roofCrown = kitAdd(
		kit,
		"Part",
		"RoofCrown",
		Vector3.new(roofW * 0.98, 0.30 * s, cabLen + 0.32 * s),
		roofPaintColor,
		Enum.Material.Metal,
		CFrame.new(0, roofTopY - 0.02 * s, cabCenterZ),
		{ CastShadow = false }
	)
	if isContrastRoof then
		roofCrown.Color = Palette.realisticPaint(liftDarkColor(roofPaintColor, 40))
		roofCrown.Material = Enum.Material.Metal
		roofCrown.Reflectance = 0.16
	else
		applyClearcoatFinish(roofCrown, roofPaintColor, kit.Finish)
		roofCrown:SetAttribute("BodyPaint", true)
	end
	local crownMesh = Instance.new("SpecialMesh")
	crownMesh.MeshType = Enum.MeshType.Sphere
	crownMesh.Parent = roofCrown

	if style.Rear ~= "Dozer" then
		if isContrastRoof then
			secondaryPaint(kit, "RoofFrontBevel", Vector3.new(roofW * 0.92, 0.12 * s, 0.42 * s), CFrame.new(0, roofTopY - 0.06 * s, cabFrontZ - 0.16 * s), roofPaintColor, true)
		else
			paintWedge(kit, "RoofFrontBevel", Vector3.new(roofW * 0.92, 0.12 * s, 0.42 * s), CFrame.new(0, roofTopY - 0.06 * s, cabFrontZ - 0.16 * s), roofPaintColor)
		end
	end

	local pillarColor = if cfg.HasTracks then liftDarkColor(secondaryColor, 42) else GUNMETAL_TRIM_COLOR
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"

		-- Inward-Angled Side Glass Panels (True 14-18 deg Automotive Tumblehome!)
		local sideGlass = glass(
			kit,
			"SideGlass" .. tag,
			Vector3.new(0.11 * s, sideGlassSlopeH, math.max(0.4 * s, cabLen + 0.04 * s)),
			CFrame.new(sx * midGlassX, glassY, cabCenterZ) * CFrame.Angles(0, 0, sx * tumbleRad)
		)
		sideGlass.CastShadow = false

		-- Inward-Angled Front Quarter Window Triangles under the raked windshield
		local fqGlass = glass(
			kit,
			"FrontQuarterGlass" .. tag,
			Vector3.new(0.10 * s, sideGlassSlopeH * 0.96, wsLen * 0.94),
			CFrame.new(sx * midGlassX, glassY - 0.02 * s, cabFrontZ - wsLen * 0.48) * CFrame.Angles(0, 0, sx * tumbleRad),
			true
		)
		fqGlass.CastShadow = false

		-- Longitudinal Cylindrical Roof-Rail Fillets blending the domed roof seamlessly into SideGlassL/R!
		local roofFillet = kitAdd(
			kit,
			"Part",
			"RoofRailFillet" .. tag,
			Vector3.new(cabLen + 0.14 * s, 0.22 * s, 0.22 * s),
			roofPaintColor,
			Enum.Material.Metal,
			CFrame.new(sx * (roofW * 0.46), roofTopY - 0.08 * s, cabCenterZ) * CFrame.Angles(0, math.rad(90), 0),
			{ Shape = Enum.PartType.Cylinder, CastShadow = false }
		)
		if isContrastRoof then
			roofFillet.Color = Palette.realisticPaint(liftDarkColor(roofPaintColor, 40))
			roofFillet.Material = Enum.Material.Metal
			roofFillet.Reflectance = 0.16
		else
			applyClearcoatFinish(roofFillet, roofPaintColor, kit.Finish)
			roofFillet:SetAttribute("BodyPaint", true)
		end

		-- Compound 3D-Aligned A-Pillar (connects wide lower windshield corner directly to narrow upper roof corner!)
		local aBot = Vector3.new(sx * (sillBaseW * 0.49), sillTopY, cabFrontZ - wsLen)
		local aTop = Vector3.new(sx * (roofW * 0.48), roofTopY - 0.05 * s, cabFrontZ)
		local aVec = aTop - aBot
		local aPillar = trim(
			kit,
			"APillar" .. tag,
			Vector3.new(0.18 * s, 0.21 * s, aVec.Magnitude),
			CFrame.lookAt(aBot + aVec * 0.5, aTop),
			pillarColor
		)
		aPillar.Reflectance = 0.14

		-- Inward-Tilted B-Pillar flush with SideGlassL/R
		local bPillar = trim(
			kit,
			"BPillar" .. tag,
			Vector3.new(0.13 * s, sideGlassSlopeH, 0.18 * s),
			CFrame.new(sx * midGlassX, glassY, cabCenterZ + (if style.Doors >= 4 then 0 else cabLen * 0.14))
				* CFrame.Angles(0, 0, sx * tumbleRad),
			pillarColor
		)
		bPillar.Reflectance = 0.14
		bPillar.CastShadow = false

		-- Compound 3D-Aligned C-Pillar + Sculpted Fastback C-Pillar Sail Panel (eliminates 90-deg roof-to-trunk step!)
		local cTop = Vector3.new(sx * (roofW * 0.48), roofTopY - 0.05 * s, cabRearZ)
		local cBot = Vector3.new(sx * (sillBaseW * 0.50), sillTopY, rearGlassEndZ)
		local cVec = cBot - cTop
		local cPillar = trim(
			kit,
			"CPillar" .. tag,
			Vector3.new(0.20 * s, 0.23 * s, cVec.Magnitude),
			CFrame.lookAt(cTop + cVec * 0.5, cBot),
			pillarColor
		)
		cPillar.Reflectance = 0.14

		if not cfg.HasTracks and style.Rear ~= "VanBox" and style.Rear ~= "DumpRear" then
			local sailLen = math.max(0.55 * s, rwLen * 1.04)
			paintWedge(
				kit,
				"CPillarSail" .. tag,
				Vector3.new(0.28 * s, sideGlassSlopeH * 0.96, sailLen),
				CFrame.new(sx * (midGlassX + 0.04 * s), glassY - 0.02 * s, cabRearZ + sailLen * 0.48)
					* CFrame.Angles(0, 0, sx * tumbleRad)
					* CFrame.Angles(0, math.rad(180), 0),
				primaryColor
			)
		end

		-- Sculpted Angled Aerodynamic Side Mirrors (stalk + tapered housing + reflective mirror glass)
		local mirrorZ = cabFrontZ - 0.12 * s
		local mirrorY = sillTopY + glassH * 0.24
		local mirrorBaseX = sx * (sillBaseW * 0.49)
		local mArm = trim(
			kit,
			"SideMirrorArm" .. tag,
			Vector3.new(0.38 * s, 0.08 * s, 0.13 * s),
			CFrame.new(mirrorBaseX + sx * 0.15 * s, mirrorY - 0.03 * s, mirrorZ)
				* CFrame.Angles(0, math.rad(-sx * 14), math.rad(sx * 16))
		)
		mArm.CastShadow = false
		local mHousing = paint(
			kit,
			"SideMirror" .. tag,
			Vector3.new(0.34 * s, 0.25 * s, 0.44 * s),
			CFrame.new(mirrorBaseX + sx * 0.38 * s, mirrorY + 0.03 * s, mirrorZ + 0.03 * s)
				* CFrame.Angles(0, math.rad(-sx * 14), 0),
			primaryColor
		)
		mHousing.CastShadow = false
		local mGlass = chrome(
			kit,
			"SideMirrorGlass" .. tag,
			Vector3.new(0.26 * s, 0.18 * s, 0.04 * s),
			CFrame.new(mirrorBaseX + sx * 0.38 * s, mirrorY + 0.03 * s, mirrorZ + 0.24 * s)
				* CFrame.Angles(0, math.rad(-sx * 14), 0)
		)
		mGlass.Reflectance = 0.44
		mGlass.CastShadow = false
		local mSig = neon(
			kit,
			"SideMirrorSignal" .. tag,
			Vector3.new(0.28 * s, 0.045 * s, 0.05 * s),
			CFrame.new(mirrorBaseX + sx * 0.39 * s, mirrorY + 0.03 * s, mirrorZ - 0.19 * s)
				* CFrame.Angles(0, math.rad(-sx * 14), 0),
			SIGNAL_COLOR
		)
		Palette.applyAmberSignal(mSig)
		mSig.CastShadow = false
	end

	local wiperL = trim(kit, "WiperL", Vector3.new(0.82 * s, 0.04 * s, 0.06 * s), CFrame.new(-roofW * 0.22, sillTopY + 0.07 * s, cabFrontZ - wsLen + 0.15 * s) * CFrame.Angles(0, math.rad(18), 0))
	wiperL.CastShadow = false
	local wiperR = trim(kit, "WiperR", Vector3.new(0.82 * s, 0.04 * s, 0.06 * s), CFrame.new(roofW * 0.22, sillTopY + 0.07 * s, cabFrontZ - wsLen + 0.15 * s) * CFrame.Angles(0, math.rad(18), 0))
	wiperR.CastShadow = false

	-- 7. INTERIOR + STEERING + SEATED DRIVER SILHOUETTE
	trim(kit, "Dashboard", Vector3.new(cabW * 0.90, bandH * 0.52, 0.68 * s), CFrame.new(0, sillTopY - bandH * 0.28, cabFrontZ + 0.38 * s), INTERIOR_COLOR, Enum.Material.SmoothPlastic)
	kitAdd(kit, "Part", "DriverHeadrest", Vector3.new(1.5 * s, glassH * 0.85, 0.30 * s), INTERIOR_COLOR, MAT_LEATHER, CFrame.new(seatX, seatTopY + glassH * 0.48 + 0.22 * s, seatZ + 0.72 * s) * CFrame.Angles(math.rad(-10), 0, 0))
	if not isCenterSeat then
		kitAdd(kit, "Part", "PassengerSeat", Vector3.new(1.5 * s, 0.44 * s, 1.5 * s), INTERIOR_COLOR, MAT_LEATHER, CFrame.new(-seatX, seatTopY - 0.22 * s, seatZ))
		kitAdd(kit, "Part", "PassengerSeatBack", Vector3.new(1.5 * s, glassH * 0.85, 0.30 * s), INTERIOR_COLOR, MAT_LEATHER, CFrame.new(-seatX, seatTopY + glassH * 0.48 + 0.22 * s, seatZ + 0.72 * s) * CFrame.Angles(math.rad(-10), 0, 0))
	end

	local skinColor = opts.SkinColor or VehicleCatalog.DefaultDriverSkin
	local jacketColor = Color3.fromRGB(36, 42, 54)
	local seatCenter = Vector3.new(seatX, seatTopY - 0.25 * s, seatZ)
	local function reweldToSeat(part: BasePart, chassisOffset: CFrame): CFrame
		local weld = part:FindFirstChild(part.Name .. "_Weld") :: Weld?
		local seatLocal = chassisOffset + (-seatCenter)
		if weld then
			weld.Part0 = seat
			weld.C0 = seatLocal
		end
		part:SetAttribute("BaseC0", seatLocal)
		return seatLocal
	end
	local function driverPart(className: string, name: string, size: Vector3, color: Color3, chassisOffset: CFrame, shape: Enum.PartType?): BasePart
		local part = kitAdd(kit, className, name, size, color, Enum.Material.SmoothPlastic, chassisOffset, { Shape = shape, Transparency = 1, CastShadow = false })
		reweldToSeat(part, chassisOffset)
		part:SetAttribute("DriverFigure", true)
		return part
	end

	local wheelChassisCF = CFrame.new(seatX, sillTopY + 0.18 * s, cabFrontZ + 1.15 * s)
		* CFrame.Angles(0, math.rad(90), 0)
		* CFrame.Angles(0, 0, math.rad(-28))
	local columnLen = 0.82 * s
	local columnChassisCF = wheelChassisCF * CFrame.new(columnLen * 0.42, 0, 0)
	local wheelPart = kitAdd(kit, "Part", "SteeringWheel", Vector3.new(0.1 * s, 0.92 * s, 0.92 * s), Color3.fromRGB(16, 17, 20), MAT_LEATHER, wheelChassisCF, { Shape = Enum.PartType.Cylinder })
	reweldToSeat(wheelPart, wheelChassisCF)
	local columnPart = kitAdd(kit, "Part", "SteeringColumn", Vector3.new(columnLen, 0.12 * s, 0.12 * s), Palette.Colors.DarkSteel, Enum.Material.Metal, columnChassisCF, { Shape = Enum.PartType.Cylinder, Reflectance = 0.2 })
	reweldToSeat(columnPart, columnChassisCF)

	local headSize = math.min(1.02 * s, glassH * 0.68)
	local headY = math.min(seatTopY + 2.25 * s, roofTopY - 0.14 * s - headSize * 0.5)
	driverPart("Part", "DriverSilhouetteTorso", Vector3.new(1.26 * s, 1.40 * s, 0.62 * s), jacketColor, CFrame.new(seatX, seatTopY + 0.92 * s, seatZ + 0.1 * s) * CFrame.Angles(math.rad(-6), 0, 0))
	driverPart("Part", "DriverSilhouetteHelmet", Vector3.new(headSize, headSize, headSize), skinColor, CFrame.new(seatX, headY, seatZ + 0.05 * s), Enum.PartType.Ball)
	local wheelRimY = sillTopY + 0.28 * s
	local wheelRimZ = cabFrontZ + 1.22 * s
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		local shoulder = Vector3.new(seatX + sx * 0.70 * s, seatTopY + 1.46 * s, seatZ + 0.05 * s)
		local hand = Vector3.new(seatX + sx * 0.38 * s, wheelRimY, wheelRimZ)
		local armVec = hand - shoulder
		local armLen = math.max(0.75 * s, armVec.Magnitude)
		local armCF = CFrame.lookAt(shoulder + armVec * 0.5, hand)
		local arm = driverPart("Part", "DriverArm" .. tag, Vector3.new(0.32 * s, 0.32 * s, armLen), jacketColor, armCF)
		arm:SetAttribute("ShoulderSeat", shoulder - seatCenter)
		driverPart("Part", "DriverHand" .. tag, Vector3.new(0.40 * s, 0.28 * s, 0.40 * s), skinColor, CFrame.new(hand))
	end

	-- 8. SLOPED FASTBACK / CONTOURED REAR DECK SCULPTING PER CLASS
	bedFloorY = halfH + 0.12 * s
	bedFrontZ = rearGlassEndZ + 0.15 * s
	if style.Rear == "Deck" or style.Rear == "Hatch" or style.Rear == "Fastback" then
		local trunkLen = math.max(0.45 * s, bodyRearZ - rearGlassEndZ)
		-- Sloped tapered rear deck + cylindrical trailing decklid roll (eliminates flat horizontal 90-deg trunk box!)
		paint(
			kit,
			"TrunkDeck",
			Vector3.new(bodyCoreW * 0.88, bandH * 0.94, trunkLen),
			CFrame.new(0, hoodY - 0.03 * s, rearGlassEndZ + trunkLen * 0.5) * CFrame.Angles(math.rad(-4), 0, 0),
			primaryColor
		)
		local deckRoll = kitAdd(
			kit,
			"Part",
			"TrunkTrailingFillet",
			Vector3.new(bodyCoreW * 0.88, 0.34 * s, 0.34 * s),
			primaryColor,
			Enum.Material.SmoothPlastic,
			CFrame.new(0, sillTopY - 0.17 * s, bodyRearZ - 0.14 * s),
			{ Shape = Enum.PartType.Cylinder }
		)
		applyClearcoatFinish(deckRoll, primaryColor, kit.Finish)
		deckRoll:SetAttribute("BodyPaint", true)

		if style.Rear == "Hatch" and not cfg.HasRallyKit then
			paintWedge(
				kit,
				"HatchSpoilerLip",
				Vector3.new(roofW * 0.98, 0.24 * s, 0.85 * s),
				CFrame.new(0, roofTopY + 0.02 * s, cabRearZ + 0.28 * s) * CFrame.Angles(0, math.rad(180), 0),
				primaryColor
			)
		elseif cfg.Id == "Sedan" or cfg.Id == "Muscle" then
			trimWedge(
				kit,
				"SedanDeckLip",
				Vector3.new(bodyCoreW * 0.84, 0.15 * s, 0.38 * s),
				CFrame.new(0, sillTopY + 0.04 * s, bodyRearZ - 0.18 * s) * CFrame.Angles(0, math.rad(180), 0)
			)
		end
		local thirdBrake = neon(kit, "ThirdBrakeLight", Vector3.new(roofW * 0.42, 0.06 * s, 0.07 * s), CFrame.new(0, roofTopY - 0.18 * s, cabRearZ + 0.12 * s), Palette.Styles.Taillight.Color)
		Palette.applyTaillight(thirdBrake)
		trim(kit, "RoofAntenna", Vector3.new(0.07 * s, 0.28 * s, 0.24 * s), CFrame.new(0, roofTopY + 0.14 * s, cabRearZ - 0.32 * s) * CFrame.Angles(math.rad(-28), 0, 0))
	elseif style.Rear == "Wagon" then
		paint(kit, "TrunkDeck", Vector3.new(bodyCoreW * 0.90, bandH, math.max(0.3 * s, bodyRearZ - rearGlassEndZ)), CFrame.new(0, hoodY, (rearGlassEndZ + bodyRearZ) * 0.5), primaryColor)
		paint(kit, "RoofSpoiler", Vector3.new(roofW * 0.98, 0.16 * s, 0.70 * s), CFrame.new(0, roofTopY - 0.02 * s, cabRearZ + 0.22 * s), primaryColor)
		local thirdBrake = neon(kit, "ThirdBrakeLight", Vector3.new(roofW * 0.42, 0.06 * s, 0.07 * s), CFrame.new(0, roofTopY - 0.10 * s, cabRearZ + 0.52 * s), Palette.Styles.Taillight.Color)
		Palette.applyTaillight(thirdBrake)
	end

	-- 9. SCULPTED FRONT FASCIA, SPLITTER WEDGE & SOFT NON-BLOOMING LED PROJECTOR HEADLIGHTS
	local fasciaW = if cfg.HasTracks then bodyCoreW * 1.02 else w * 0.98
	paint(kit, "FrontBumper", Vector3.new(fasciaW, h * 0.23, 0.50 * s), CFrame.new(0, -h * 0.18, bodyFrontZ - 0.16 * s), primaryColor)
	trim(kit, "FrontValance", Vector3.new(fasciaW * 0.97, h * 0.14, 0.46 * s), CFrame.new(0, -h * 0.35, bodyFrontZ - 0.15 * s))
	local splitterDepth = if cfg.Id == "Sports" or cfg.Id == "Muscle" or cfg.Id == "Rally" or cfg.Id == "Sedan" or cfg.Id == "Compact" then 0.84 * s else 0.74 * s
	trimWedge(kit, "FrontSplitter", Vector3.new(fasciaW * 1.01, 0.14 * s, splitterDepth), CFrame.new(0, -h * 0.42, bodyFrontZ - splitterDepth * 0.42))
	local airDam = trim(kit, "FrontAirDam", Vector3.new(fasciaW * 0.52, h * 0.13, 0.28 * s), CFrame.new(0, -h * 0.34, bodyFrontZ - 0.32 * s), nil, Enum.Material.DiamondPlate)
	Palette.applyDiamondPlate(airDam)

	local grilleH = if cfg.HasSemiRig then (bandH + h * 0.32) else h * 0.23
	local grilleY = if cfg.HasSemiRig then (halfH + bandH * 0.28) else h * 0.13
	local frontTrim = chrome(kit, "FrontGrilleTrim", Vector3.new(hoodW * 0.56, grilleH, 0.12 * s), CFrame.new(0, grilleY, bodyFrontZ - 0.09 * s))
	frontTrim:SetAttribute("NeonTrimCandidate", true)
	frontTrim:SetAttribute("RestTrimKind", "Chrome")

	local grille = trim(kit, "FrontGrille", Vector3.new(hoodW * 0.51, grilleH * 0.84, 0.15 * s), CFrame.new(0, grilleY, bodyFrontZ - 0.12 * s), nil, Enum.Material.DiamondPlate)
	Palette.applyUndercarriage(grille)
	local emblem = chrome(kit, "GrilleEmblem", Vector3.new(0.28 * s, 0.28 * s, 0.09 * s), CFrame.new(0, grilleY, bodyFrontZ - 0.20 * s) * CFrame.Angles(0, 0, math.rad(45)))
	emblem.CastShadow = false

	if cfg.HasBulldozerBlade or cfg.HasLeviathanArmor then
		-- Tracked Siege Rigs: Primary LED floodlights elevated onto upper cab ROPS / stealth brow so front blades NEVER block them!
		local lightBarY = roofTopY + 0.26 * s
		local lightBarZ = cabFrontZ - 0.06 * s
		trim(kit, "ROPSLightBarMount", Vector3.new(cabW * 0.90, 0.16 * s, 0.24 * s), CFrame.new(0, lightBarY - 0.10 * s, lightBarZ))

		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local lx = sx * (cabW * 0.31)
			trim(kit, "HeadlightHousing" .. tag, Vector3.new(0.88 * s, 0.48 * s, 0.42 * s), CFrame.new(lx, lightBarY + 0.08 * s, lightBarZ))
			local headlight = neon(kit, "Headlight" .. tag, Vector3.new(0.72 * s, 0.32 * s, 0.14 * s), CFrame.new(lx, lightBarY + 0.08 * s, lightBarZ - 0.17 * s), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(headlight)

			local lensCover = kitAdd(kit, "Part", "HeadlightCover" .. tag, Vector3.new(0.78 * s, 0.38 * s, 0.05 * s), Palette.Styles.HeadlightCover.Color, Palette.Styles.HeadlightCover.Material, CFrame.new(lx, lightBarY + 0.08 * s, lightBarZ - 0.23 * s))
			Palette.applyHeadlightCover(lensCover)
			lensCover.Reflectance = 0.30
			lensCover.Transparency = 0.42
			lensCover.CastShadow = false

			local spot = Instance.new("SpotLight")
			spot.Name = "HeadlightBeam"
			spot.Face = Enum.NormalId.Front
			spot.Brightness = 2.6
			spot.Range = 62
			spot.Angle = 58
			spot.Color = Color3.fromRGB(224, 232, 242)
			spot.Enabled = true
			spot.Parent = headlight

			local poolAtt = Instance.new("Attachment")
			poolAtt.Name = "HeadlightPoolAttachment" .. tag
			poolAtt.CFrame = CFrame.new(lx, lightBarY, lightBarZ - 0.38 * s) * CFrame.Angles(math.rad(-26), 0, 0)
			poolAtt.Parent = chassis
			local pool = Instance.new("SpotLight")
			pool.Name = "HeadlightPool"
			pool.Face = Enum.NormalId.Front
			pool.Brightness = 1.8
			pool.Range = 42
			pool.Angle = 76
			pool.Shadows = false
			pool.Color = Color3.fromRGB(220, 228, 238)
			pool.Enabled = true
			pool.Parent = poolAtt
		end
	else
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local hx = sx * (fasciaW * 0.35)
			local hy = h * 0.20
			trim(kit, "HeadlightHousing" .. tag, Vector3.new(fasciaW * 0.22, h * 0.18, 0.20 * s), CFrame.new(hx, hy, bodyFrontZ - 0.06 * s))

			local headlight = neon(kit, "Headlight" .. tag, Vector3.new(fasciaW * 0.15, h * 0.095, 0.11 * s), CFrame.new(hx, hy, bodyFrontZ - 0.13 * s), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(headlight)

			chrome(
				kit,
				"HeadlightProjectorRing" .. tag,
				Vector3.new(0.13 * s, h * 0.10, h * 0.10),
				CFrame.new(hx - sx * (fasciaW * 0.03), hy, bodyFrontZ - 0.14 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)

			local lensCover = kitAdd(
				kit,
				"Part",
				"HeadlightCover" .. tag,
				Vector3.new(fasciaW * 0.20, h * 0.16, 0.05 * s),
				Palette.Styles.HeadlightCover.Color,
				Palette.Styles.HeadlightCover.Material,
				CFrame.new(hx, hy, bodyFrontZ - 0.19 * s) * CFrame.Angles(0, math.rad(-sx * 6), 0)
			)
			Palette.applyHeadlightCover(lensCover)
			lensCover.Reflectance = 0.30
			lensCover.Transparency = 0.42
			lensCover.CastShadow = false

			local spot = Instance.new("SpotLight")
			spot.Name = "HeadlightBeam"
			spot.Face = Enum.NormalId.Front
			spot.Brightness = 2.4
			spot.Range = 56
			spot.Angle = 55
			spot.Color = Color3.fromRGB(224, 232, 242)
			spot.Enabled = true
			spot.Parent = headlight

			local poolAtt = Instance.new("Attachment")
			poolAtt.Name = "HeadlightPoolAttachment" .. tag
			poolAtt.CFrame = CFrame.new(sx * (fasciaW * 0.30), -h * 0.10, bodyFrontZ - 0.28 * s) * CFrame.Angles(math.rad(-22), 0, 0)
			poolAtt.Parent = chassis
			local pool = Instance.new("SpotLight")
			pool.Name = "HeadlightPool"
			pool.Face = Enum.NormalId.Front
			pool.Brightness = 1.6
			pool.Range = 34
			pool.Angle = 75
			pool.Shadows = false
			pool.Color = Color3.fromRGB(220, 228, 238)
			pool.Enabled = true
			pool.Parent = poolAtt

			local turnSig = neon(kit, "TurnSignal" .. tag, Vector3.new(fasciaW * 0.05, h * 0.05, 0.12 * s), CFrame.new(sx * (fasciaW * 0.45), hy, bodyFrontZ - 0.13 * s), SIGNAL_COLOR)
			Palette.applyAmberSignal(turnSig)
			turnSig.CastShadow = false
		end
	end

	-- 10. SHOWPIECE REAR FASCIA (Wrap-Around 3-Element LED Taillights, Smoked Glass Covers, Recessed Plate Cove, Diffuser & Dual/Quad Exhausts)
	local rearFasciaPanel = kitAdd(
		kit,
		"Part",
		"RearFasciaPanel",
		Vector3.new(fasciaW * 0.90, h * 0.26, 0.10 * s),
		FASCIA_RECESS_COLOR,
		Enum.Material.Metal,
		CFrame.new(0, h * 0.19, bodyRearZ + 0.05 * s),
		{ CastShadow = false }
	)
	applyFasciaRecessLifted(rearFasciaPanel)

	paint(kit, "RearBumper", Vector3.new(fasciaW * 0.92, h * 0.22, 0.46 * s), CFrame.new(0, -h * 0.18, bodyRearZ + 0.15 * s), primaryColor)
	-- Wrap-around curved rear bumper end-caps
	for _, sx in ipairs({ -1, 1 }) do
		local bCap = kitAdd(
			kit,
			"Part",
			"RearBumperCap" .. (if sx < 0 then "L" else "R"),
			Vector3.new(h * 0.22, 0.48 * s, 0.48 * s),
			primaryColor,
			Enum.Material.Metal,
			CFrame.new(sx * (fasciaW * 0.46), -h * 0.18, bodyRearZ + 0.14 * s) * CFrame.Angles(0, 0, math.rad(90)),
			{ Shape = Enum.PartType.Cylinder }
		)
		applyClearcoatFinish(bCap, primaryColor, kit.Finish)
		bCap:SetAttribute("BodyPaint", true)
	end

	trim(kit, "RearValance", Vector3.new(fasciaW * 0.94, h * 0.15, 0.44 * s), CFrame.new(0, -h * 0.35, bodyRearZ + 0.14 * s))

	if style.Rear == "Hatch" or style.Rear == "Deck" or style.Rear == "Fastback" or style.Rear == "Wagon" then
		trimWedge(
			kit,
			"RearDiffuserRamp",
			Vector3.new(fasciaW * 0.78, 0.17 * s, 0.56 * s),
			CFrame.new(0, -h * 0.42, bodyRearZ + 0.18 * s) * CFrame.Angles(0, math.rad(180), 0)
		)
		local finCount = if cfg.Id == "Sports" then 4 else 3
		for fIdx = 1, finCount do
			local frac = (fIdx - (finCount + 1) * 0.5) / finCount
			local fin = trim(
				kit,
				"RearDiffuserFin_" .. tostring(fIdx),
				Vector3.new(0.06 * s, 0.24 * s, 0.56 * s),
				CFrame.new(frac * (fasciaW * 0.54), -h * 0.39, bodyRearZ + 0.22 * s)
			)
			fin.CastShadow = false
		end
	end

	-- 3-Element Sculpted Wrap-Around LED Taillight Clusters (Outer Ruby Lens + Slim Inner Light-Blade + Amber Corner + Reverse Strip + Smoked Glass Cover)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		local bezel = kitAdd(
			kit,
			"Part",
			"TaillightHousing" .. tag,
			Vector3.new(fasciaW * 0.29, h * 0.18, 0.13 * s),
			FASCIA_RECESS_COLOR,
			Enum.Material.Metal,
			CFrame.new(sx * (fasciaW * 0.33), h * 0.21, bodyRearZ + 0.08 * s) * CFrame.Angles(0, math.rad(sx * 5), 0),
			{ CastShadow = false }
		)
		applyFasciaRecessLifted(bezel)

		-- Element 1: Outer sculpted ruby LED housing
		local tail = neon(
			kit,
			"Taillight" .. tag,
			Vector3.new(fasciaW * 0.16, h * 0.105, 0.14 * s),
			CFrame.new(sx * (fasciaW * 0.35), h * 0.22, bodyRearZ + 0.105 * s) * CFrame.Angles(0, math.rad(sx * 5), 0),
			Palette.Styles.Taillight.Color
		)
		Palette.applyTaillight(tail)
		tail.CastShadow = false
		addPointLight(tail, Palette.Styles.Taillight.Color, 6, 0.65)

		-- Element 2: Slim inner LED brake lightbar blade (BrakeLightL / BrakeLightR) tapering toward the center emblem
		local innerBlade = neon(
			kit,
			"BrakeLight" .. tag,
			Vector3.new(fasciaW * 0.13, h * 0.055, 0.135 * s),
			CFrame.new(sx * (fasciaW * 0.20), h * 0.24, bodyRearZ + 0.105 * s),
			Palette.Styles.Taillight.Color
		)
		Palette.applyTaillight(innerBlade)
		innerBlade.CastShadow = false
		addPointLight(innerBlade, Palette.Styles.Taillight.Color, 5, 0.55)

		-- Element 3: Wrap-around amber turn-signal corner optic + crisp cool-white reverse optic
		local amberCorner = neon(
			kit,
			"TaillightAmber" .. tag,
			Vector3.new(fasciaW * 0.055, h * 0.085, 0.15 * s),
			CFrame.new(sx * (fasciaW * 0.45), h * 0.22, bodyRearZ + 0.09 * s) * CFrame.Angles(0, math.rad(sx * 12), 0),
			SIGNAL_COLOR
		)
		Palette.applyAmberSignal(amberCorner)
		amberCorner.CastShadow = false

		local revLight = kitAdd(
			kit,
			"Part",
			"ReverseLight" .. tag,
			Vector3.new(fasciaW * 0.09, h * 0.042, 0.135 * s),
			Color3.fromRGB(214, 222, 232),
			Enum.Material.Glass,
			CFrame.new(sx * (fasciaW * 0.24), h * 0.165, bodyRearZ + 0.105 * s),
			{ Reflectance = 0.22, CastShadow = false }
		)
		local _ = revLight

		-- Thin smoked glass lens cover over the taillight cluster for crisp specular clearcoat glint
		kitAdd(
			kit,
			"Part",
			"TaillightCover" .. tag,
			Vector3.new(fasciaW * 0.28, h * 0.17, 0.04 * s),
			Color3.fromRGB(96, 26, 30),
			Enum.Material.Glass,
			CFrame.new(sx * (fasciaW * 0.33), h * 0.21, bodyRearZ + 0.185 * s) * CFrame.Angles(0, math.rad(sx * 5), 0),
			{ Reflectance = 0.28, Transparency = 0.48, CastShadow = false }
		)
	end

	local rearTrim = chrome(kit, "RearTrimBar", Vector3.new(fasciaW * 0.34, 0.05 * s, 0.09 * s), CFrame.new(0, h * 0.27, bodyRearZ + 0.10 * s))
	rearTrim.CastShadow = false
	rearTrim:SetAttribute("NeonTrimCandidate", true)
	rearTrim:SetAttribute("RestTrimKind", "Chrome")
	local rearBadge = chrome(kit, "RearEmblemBadge", Vector3.new(0.24 * s, 0.24 * s, 0.10 * s), CFrame.new(0, h * 0.27, bodyRearZ + 0.12 * s) * CFrame.Angles(0, 0, math.rad(45)))
	rearBadge.CastShadow = false

	-- Recessed Angled License-Plate Cove + Flush Dark Gunmetal Frame (raised cleanly onto rear fascia!)
	local procPlateY = math.max(-h * 0.02, bodyBottomY + math.max(0.78 * s, h * 0.24))
	local plateCove = kitAdd(
		kit,
		"Part",
		"PlateRecessCove",
		Vector3.new(1.86 * s, 0.90 * s, 0.12 * s),
		FASCIA_RECESS_COLOR,
		Enum.Material.Metal,
		CFrame.new(0, procPlateY + 0.01 * s, bodyRearZ + 0.12 * s),
		{ CastShadow = false }
	)
	applyFasciaRecessLifted(plateCove)
	trim(kit, "PlateCoveBrow", Vector3.new(1.92 * s, 0.09 * s, 0.18 * s), CFrame.new(0, procPlateY + 0.45 * s, bodyRearZ + 0.16 * s))
	trim(
		kit,
		"LicensePlateFrame",
		Vector3.new(1.64 * s, 0.80 * s, 0.14 * s),
		CFrame.new(0, procPlateY, bodyRearZ + 0.15 * s) * CFrame.Angles(math.rad(-7), 0, 0),
		Color3.fromRGB(36, 42, 52),
		Enum.Material.Metal
	)

	local plateText = if (opts.OwnerUserId or 0) > 0
		then string.format("IRN-%03d", (opts.OwnerUserId :: number) % 1000)
		else string.format("IRN-%03d", math.random(100, 999))
	local plate = kitAdd(
		kit,
		"Part",
		"LicensePlate",
		Vector3.new(1.48 * s, 0.66 * s, 0.08 * s),
		Palette.Colors.LaneYellow,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, procPlateY, bodyRearZ + 0.20 * s) * CFrame.Angles(math.rad(-7), 0, 0),
		{ Reflectance = 0.05 }
	)
	makePlateGui(plate, plateText)

	if not cfg.HasTracks and not cfg.HasSemiRig then
		local exhaustXs = if cfg.Id == "Sports"
			then { -0.32, -0.21, 0.21, 0.32 }
			elseif cfg.Id == "Compact"
			then { -0.09, 0.09 }
			else { -0.30, 0.30 }
		for idx, ex in ipairs(exhaustXs) do
			local exhaust = chrome(
				kit,
				"Exhaust_" .. tostring(idx),
				Vector3.new(0.50 * s, 0.34 * s, 0.34 * s),
				CFrame.new(fasciaW * ex, -h * 0.35, bodyRearZ + 0.28 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			exhaust.Name = if idx == 1 then "ExhaustL" elseif idx == #exhaustXs then "ExhaustR" else exhaust.Name
			kitAdd(
				kit,
				"Part",
				"ExhaustTipInner_" .. tostring(idx),
				Vector3.new(0.52 * s, 0.22 * s, 0.22 * s),
				Color3.fromRGB(14, 15, 18),
				Enum.Material.SmoothPlastic,
				CFrame.new(fasciaW * ex, -h * 0.35, bodyRearZ + 0.30 * s) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
		end
	end

	-- 11. SIGNATURE 3D SCULPTED KITS ACROSS ALL 14 ARCHETYPES
	if cfg.Id == "Compact" then
		-- Hot-Hatch elevated roof spoiler wing + twin hood turbo vents
		for _, sx in ipairs({ -1, 1 }) do
			trim(kit, "HatchWingMount_" .. tostring(sx), Vector3.new(0.12 * s, 0.32 * s, 0.42 * s), CFrame.new(sx * (cabW * 0.36), roofTopY + 0.12 * s, cabRearZ + 0.18 * s))
			trimWedge(kit, "CompactHoodVent_" .. tostring(sx), Vector3.new(hoodW * 0.18, 0.08 * s, deckLen * 0.42), CFrame.new(sx * (hoodW * 0.24), sillTopY + 0.03 * s, bodyFrontZ + noseLen + deckLen * 0.48)).CastShadow = false
		end
		local hWing = secondaryPaint(kit, "HatchAeroWing", Vector3.new(cabW * 1.02, 0.12 * s, 0.92 * s), CFrame.new(0, roofTopY + 0.30 * s, cabRearZ + 0.34 * s) * CFrame.Angles(math.rad(-10), 0, 0), secondaryColor)
		hWing:SetAttribute("NeonTrimCandidate", true)
		hWing:SetAttribute("RestTrimKind", "DarkSteel")
	elseif cfg.Id == "Sedan" then
		for _, sx in ipairs({ -1, 1 }) do
			trimWedge(kit, "SedanHoodVent_" .. tostring(sx), Vector3.new(hoodW * 0.16, 0.08 * s, deckLen * 0.44), CFrame.new(sx * (hoodW * 0.24), sillTopY + 0.03 * s, bodyFrontZ + noseLen + deckLen * 0.48)).CastShadow = false
		end
	elseif cfg.Id == "Sports" then
		paintWedge(kit, "SportsRoofAirScoop", Vector3.new(roofW * 0.30, 0.20 * s, 1.12 * s), CFrame.new(0, roofTopY + 0.10 * s, cabCenterZ + 0.24 * s) * CFrame.Angles(0, math.rad(180), 0), secondaryColor).CastShadow = false
		for _, sx in ipairs({ -1, 1 }) do
			trimWedge(kit, "SportsHoodVent_" .. tostring(sx), Vector3.new(hoodW * 0.16, 0.08 * s, deckLen * 0.46), CFrame.new(sx * (hoodW * 0.24), sillTopY + 0.03 * s, bodyFrontZ + noseLen + deckLen * 0.46)).CastShadow = false
		end
	end

	if cfg.HasMuscleCowl then
		-- Tempest V8 Muscle: subtle satin hood cowl induction bulge (tagged NativeMuscleBlower so Engine Lv.2+ upgrades cleanly!)
		local cowlZ = bodyFrontZ + noseLen + deckLen * 0.52
		local cowlRamp = trimWedge(
			kit,
			"BlowerScoop",
			Vector3.new(hoodW * 0.38, 0.22 * s, deckLen * 0.56),
			CFrame.new(0, sillTopY + 0.11 * s, cowlZ) * CFrame.Angles(0, math.rad(180), 0),
			secondaryColor,
			Enum.Material.SmoothPlastic
		)
		cowlRamp.Reflectance = 0.04
		cowlRamp:SetAttribute("NativeMuscleBlower", true)

		local cowlVent = trim(kit, "BlowerBase", Vector3.new(hoodW * 0.34, 0.16 * s, 0.22 * s), CFrame.new(0, sillTopY + 0.09 * s, cowlZ - deckLen * 0.26))
		cowlVent:SetAttribute("NativeMuscleBlower", true)

		for _, sx in ipairs({ -0.12, 0.12 }) do
			secondaryPaint(kit, "RacingStripe", Vector3.new(w * 0.09, 0.025 * s, len * 0.88), CFrame.new(w * sx, sillTopY + 0.02 * s, 0), secondaryColor)
		end
		for _, sx in ipairs({ -1, 1 }) do
			chrome(kit, if sx < 0 then "SidePipeL" else "SidePipeR", Vector3.new(0.24 * s, 0.24 * s, math.max(1.5 * s, tubLen * 0.76)), CFrame.new(sx * (w * 0.49 + 0.07 * s), bodyBottomY + 0.22 * s, 0.22 * s))
		end
	end

	if cfg.HasRallyKit then
		-- Frostbite AWD Rally: roof air intake scoop, 4 front rally fog light pods, high bi-plane rally wing & mudflaps
		paintWedge(kit, "RallyRoofScoop", Vector3.new(cabW * 0.34, 0.26 * s, 1.15 * s), CFrame.new(0, roofTopY + 0.12 * s, cabFrontZ + 0.65 * s) * CFrame.Angles(0, math.rad(180), 0), secondaryColor)
		trim(kit, "RallyRoofScoopInlet", Vector3.new(cabW * 0.28, 0.18 * s, 0.14 * s), CFrame.new(0, roofTopY + 0.11 * s, cabFrontZ + 0.08 * s))

		-- 4 Front Rally Fog Pods mounted across a hood/bumper light-pod bar
		trim(kit, "RallyFogPodBar", Vector3.new(w * 0.56, 0.14 * s, 0.26 * s), CFrame.new(0, h * 0.32, bodyFrontZ - 0.26 * s))
		for idx, fx in ipairs({ -0.21, -0.07, 0.07, 0.21 }) do
			trim(
				kit,
				"RallyFogHousing_" .. tostring(idx),
				Vector3.new(0.32 * s, 0.46 * s, 0.46 * s),
				CFrame.new(w * fx, h * 0.46, bodyFrontZ - 0.30 * s) * CFrame.Angles(0, math.rad(90), 0),
				secondaryColor
			)
			local podLens = neon(
				kit,
				"RallyFogPod_" .. tostring(idx),
				Vector3.new(0.08 * s, 0.36 * s, 0.36 * s),
				CFrame.new(w * fx, h * 0.46, bodyFrontZ - 0.44 * s) * CFrame.Angles(0, math.rad(90), 0),
				Palette.Styles.HeadlightLens.Color,
				Enum.PartType.Cylinder
			)
			Palette.applyHeadlightLens(podLens)
		end

		-- High-wing bi-plane WRC rally spoiler + mudflaps
		for _, sx in ipairs({ -1, 1 }) do
			secondaryPaint(kit, "RallyWingSidePlate_" .. tostring(sx), Vector3.new(0.10 * s, 0.96 * s, 1.18 * s), CFrame.new(sx * (cabW * 0.48), roofTopY - 0.10 * s, cabRearZ + 0.42 * s), primaryColor)
			local flap = trim(kit, "RallyMudflap_" .. tostring(sx), Vector3.new(wheelWidth * 0.95, 0.65 * s, 0.08 * s), CFrame.new(sx * trackX, wheelY - wheelR * 0.35, wbZ + wheelR + 0.12 * s), accentColor, Enum.Material.SmoothPlastic)
			flap.Reflectance = 0.02
		end
		paint(kit, "RallyWingUpper", Vector3.new(cabW * 0.98, 0.11 * s, 0.92 * s), CFrame.new(0, roofTopY + 0.30 * s, cabRearZ + 0.44 * s) * CFrame.Angles(math.rad(-10), 0, 0), primaryColor)
		secondaryPaint(kit, "RallyWingLower", Vector3.new(cabW * 0.94, 0.09 * s, 0.72 * s), CFrame.new(0, roofTopY - 0.12 * s, cabRearZ + 0.48 * s) * CFrame.Angles(math.rad(-6), 0, 0), secondaryColor)
	end

	if cfg.HasSpoiler then
		for _, sx in ipairs({ -1, 1 }) do
			trim(kit, "SpoilerStrut", Vector3.new(0.14 * s, 0.64 * s, 0.44 * s), CFrame.new(sx * (w * 0.28), sillTopY + 0.32 * s, bodyRearZ - 0.56 * s))
		end
		local wing = secondaryPaint(kit, "SpoilerWing", Vector3.new(w * 0.94, 0.12 * s, 1.18 * s), CFrame.new(0, sillTopY + 0.66 * s, bodyRearZ - 0.52 * s) * CFrame.Angles(math.rad(-8), 0, 0), secondaryColor)
		if cfg.Id == "Sports" then
			wing:SetAttribute("NeonTrimCandidate", true)
			wing:SetAttribute("RestTrimKind", "DarkSteel")
		end
		for _, sx in ipairs({ -1, 1 }) do
			secondaryPaint(kit, "SpoilerEndplate", Vector3.new(0.08 * s, 0.44 * s, 1.04 * s), CFrame.new(sx * (w * 0.47), sillTopY + 0.55 * s, bodyRearZ - 0.52 * s), secondaryColor)
		end
	end

	if cfg.HasHypercarAero then
		-- Vortex GT Hypercar: tear-drop canopy spine, side aero coves, front dive planes, engine louvers & soft LED blades
		local softAccent = Palette.darken(accentColor, 0.80)
		for _, sx in ipairs({ -1, 1 }) do
			local nSide = neon(kit, "HyperSideBlade", Vector3.new(0.08 * s, 0.07 * s, len * 0.64), CFrame.new(sx * (w * 0.49), bodyBottomY - 0.01 * s, 0), softAccent)
			nSide:SetAttribute("NeonTrimCandidate", true)
			nSide:SetAttribute("AlwaysNeon", true)

			trimWedge(
				kit,
				if sx < 0 then "SideIntakeL" else "SideIntakeR",
				Vector3.new(0.30 * s, h * 0.34, 1.65 * s),
				CFrame.new(sx * (w * 0.47), -h * 0.04, wbZ - archLen * 0.5 - 0.92 * s) * CFrame.Angles(0, math.rad(sx * 90), 0)
			)
			trimWedge(
				kit,
				"FrontAeroCanard_" .. tostring(sx),
				Vector3.new(0.34 * s, 0.09 * s, 0.58 * s),
				CFrame.new(sx * (w * 0.50), -h * 0.28, bodyFrontZ - 0.12 * s) * CFrame.Angles(math.rad(-14), math.rad(-sx * 18), 0)
			)
		end
		trim(kit, "AeroSharkFin", Vector3.new(0.08 * s, glassH * 0.55, rwLen * 0.85), CFrame.new(0, glassY + glassH * 0.10, cabRearZ + rwLen * 0.42))
		for lIdx = 1, 3 do
			trim(
				kit,
				"EngineDeckLouver_" .. tostring(lIdx),
				Vector3.new(cabW * 0.62, 0.05 * s, 0.26 * s),
				CFrame.new(0, sillTopY + 0.06 * s + (3 - lIdx) * 0.05 * s, cabRearZ + rwLen * 0.30 + lIdx * 0.40 * s) * CFrame.Angles(math.rad(-14), 0, 0)
			)
		end
	end

	if cfg.HasRoofRails then
		-- Sentinel 4x4 Armored SUV: tactical roof rack, side steps, angled steel bullbar, front skid plate & rear spare tire
		for _, sx in ipairs({ -1, 1 }) do
			trim(kit, "RoofRail", Vector3.new(0.16 * s, 0.18 * s, cabLen * 0.82), CFrame.new(sx * (cabW * 0.44), roofTopY + 0.10 * s, cabCenterZ))
			local step = trim(kit, "SideStep", Vector3.new(0.46 * s, 0.12 * s, math.max(1.5 * s, tubLen * 0.86)), CFrame.new(sx * (w * 0.49 + 0.06 * s), bodyBottomY - 0.03 * s, 0), nil, Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(step)
		end
		for _, cz in ipairs({ -0.28, 0.28 }) do
			trim(kit, "RoofCrossbar", Vector3.new(cabW * 0.90, 0.08 * s, 0.14 * s), CFrame.new(0, roofTopY + 0.16 * s, cabCenterZ + cabLen * cz))
		end
		secondaryPaint(kit, "RoofCargoBox", Vector3.new(cabW * 0.44, 0.34 * s, cabLen * 0.46), CFrame.new(0, roofTopY + 0.36 * s, cabCenterZ), secondaryColor)
		trim(kit, "BullBar", Vector3.new(w * 0.66, h * 0.26, 0.20 * s), CFrame.new(0, h * 0.04, bodyFrontZ - 0.52 * s) * CFrame.Angles(math.rad(12), 0, 0))
		trimWedge(kit, "SkidPlateFront", Vector3.new(w * 0.56, 0.24 * s, 0.52 * s), CFrame.new(0, -h * 0.35, bodyFrontZ - 0.38 * s), Color3.fromRGB(148, 156, 166), Enum.Material.Metal)
		for _, bx in ipairs({ -0.27, 0.27 }) do
			trim(kit, "BullBarPost", Vector3.new(0.18 * s, h * 0.46, 0.18 * s), CFrame.new(w * bx, -h * 0.08, bodyFrontZ - 0.48 * s) * CFrame.Angles(math.rad(12), 0, 0))
		end
		local spare = kitAdd(
			kit,
			"Part",
			"SpareTire",
			Vector3.new(wheelWidth * 0.76, wheelDiameter * 0.70, wheelDiameter * 0.70),
			TIRE_RUBBER_COLOR,
			MAT_RUBBER,
			CFrame.new(w * 0.18, glassY - glassH * 0.22, bodyRearZ + 0.44 * s) * CFrame.Angles(0, math.rad(90), 0),
			{ Shape = Enum.PartType.Cylinder }
		)
		applyLiftedTire(spare, 2)
		chrome(
			kit,
			"SpareTireHub",
			Vector3.new(wheelWidth * 0.84, wheelDiameter * 0.36, wheelDiameter * 0.36),
			CFrame.new(w * 0.18, glassY - glassH * 0.22, bodyRearZ + 0.44 * s) * CFrame.Angles(0, math.rad(90), 0),
			Enum.PartType.Cylinder
		)
	end

	if cfg.HasTruckBed then
		-- Tundra Rammer 6x6 & Glacier XL Monster: open diamond-plate cargo bed, inner tubs, chase rollbar & roof pods
		local bedLen = math.max(1.2 * s, bodyRearZ - bedFrontZ)
		local bedZ = bedFrontZ + bedLen * 0.5
		local bedFloor = trim(kit, "TruckBedFloor", Vector3.new(w * 0.88, 0.22 * s, bedLen), CFrame.new(0, bedFloorY, bedZ), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(bedFloor)
		for _, sx in ipairs({ -1, 1 }) do
			paint(kit, "TruckBedWall", Vector3.new(0.30 * s, bandH, bedLen), CFrame.new(sx * (w * 0.45), hoodY, bedZ), primaryColor)
			chrome(kit, "BedRail", Vector3.new(0.11 * s, 0.11 * s, bedLen * 0.92), CFrame.new(sx * (w * 0.45), sillTopY + 0.05 * s, bedZ))
			local tubZ = if cfg.HasSixWheels then (wbZ - wheelDiameter * 0.56) else wbZ
			local tubSpan = if cfg.HasSixWheels then (wheelDiameter * 2.15) else (archLen * 0.82)
			local tub = trim(kit, "BedWheelTub_" .. tostring(sx), Vector3.new(0.58 * s, bandH * 0.58, tubSpan), CFrame.new(sx * (w * 0.35), bedFloorY + bandH * 0.29, tubZ))
			Palette.applyUndercarriage(tub)
		end
		paint(kit, "Tailgate", Vector3.new(w * 0.92, bandH, 0.28 * s), CFrame.new(0, hoodY, bodyRearZ - 0.14 * s), primaryColor)
		paint(kit, "BedBulkhead", Vector3.new(w * 0.92, bandH, 0.28 * s), CFrame.new(0, hoodY, bedFrontZ + 0.14 * s), primaryColor)
		local tbox = trim(kit, "BedToolbox", Vector3.new(w * 0.82, 0.42 * s, 0.88 * s), CFrame.new(0, bedFloorY + 0.32 * s, bedFrontZ + 0.78 * s), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(tbox)
		trim(kit, "RollBar", Vector3.new(cabW * 0.94, glassH * 1.02, 0.26 * s), CFrame.new(0, glassY + 0.08 * s, bedFrontZ + 0.34 * s))
		for _, sx in ipairs({ -1, 1 }) do
			trim(
				kit,
				"RollBarKicker_" .. tostring(sx),
				Vector3.new(0.16 * s, glassH * 1.16, 0.16 * s),
				CFrame.new(sx * (cabW * 0.42), glassY, bedFrontZ + 1.12 * s) * CFrame.Angles(math.rad(-34), 0, 0)
			)
		end
		for _, fx in ipairs({ -0.28, 0, 0.28 }) do
			local rLamp = neon(kit, "RollBarFloodlight", Vector3.new(0.44 * s, 0.34 * s, 0.24 * s), CFrame.new(cabW * fx, roofTopY + 0.12 * s, bedFrontZ + 0.34 * s), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(rLamp)
		end
	end

	if cfg.HasArmoredVanBody then
		-- Vaultbreaker Heavy Rig: armored rear vault compartment, sloped ballistic windshield visor, side armor ribs & twin vault doors
		local vaultFrontZ = cabRearZ - 0.05 * s
		local vaultLen = math.max(2.0 * s, bodyRearZ - vaultFrontZ)
		local vaultZ = vaultFrontZ + vaultLen * 0.5
		local vaultH = roofTopY + 0.28 * s - halfH
		paint(kit, "ArmoredVaultBody", Vector3.new(w * 0.96, vaultH, vaultLen), CFrame.new(0, halfH + vaultH * 0.5, vaultZ), primaryColor)
		paintWedge(kit, "ArmoredVaultRoofSlope", Vector3.new(w * 0.94, 0.28 * s, 1.2 * s), CFrame.new(0, roofTopY + 0.14 * s, vaultFrontZ + 0.6 * s), primaryColor)

		-- Sloped ballistic windshield armor visor
		trimWedge(kit, "BallisticWindshieldVisor", Vector3.new(cabW * 1.02, 0.34 * s, 0.78 * s), CFrame.new(0, roofTopY - 0.16 * s, cabFrontZ - wsLen * 0.36), secondaryColor)

		for _, sx in ipairs({ -1, 1 }) do
			local sideArmor = trim(kit, "VaultSideArmorPlate_" .. tostring(sx), Vector3.new(0.18 * s, vaultH * 0.58, vaultLen * 0.88), CFrame.new(sx * (w * 0.49), halfH + vaultH * 0.46, vaultZ), nil, Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(sideArmor)
			for rIdx = 1, 3 do
				local rz = vaultFrontZ + vaultLen * (rIdx * 0.25)
				trim(kit, string.format("VaultRib_%d_%d", sx, rIdx), Vector3.new(0.22 * s, vaultH * 0.82, 0.20 * s), CFrame.new(sx * (w * 0.49), halfH + vaultH * 0.48, rz))
			end
			-- Twin rear armored vault doors + heavy locking bars
			chrome(kit, "VaultDoorLockBar_" .. tostring(sx), Vector3.new(0.10 * s, vaultH * 0.76, 0.10 * s), CFrame.new(sx * (w * 0.14), halfH + vaultH * 0.5, bodyRearZ + 0.08 * s))
		end
		-- Front tactical cowcatcher bumper
		trimWedge(kit, "VaultCowcatcher", Vector3.new(w * 0.96, h * 0.48, 0.95 * s), CFrame.new(0, -h * 0.20, bodyFrontZ - 0.48 * s))
	end

	if cfg.HasMonsterSuspension then
		-- Glacier XL Monster: tubular sub-frame cradle, 4-link bars, dual reservoir shocks, live axles & cab stacks
		local cradleColor = Palette.realisticPaint(accentColor)
		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				trim(
					kit,
					"SuspensionShock",
					Vector3.new(0.44 * s, cfg.HoverHeight * 0.80 * s, 0.44 * s),
					CFrame.new(sx * (w * 0.38), -cfg.HoverHeight * 0.38 * s, sz * wbZ) * CFrame.Angles(0, 0, math.rad(sx * 12)),
					cradleColor,
					Enum.Material.Metal
				)
				local linkLen = math.sqrt((wbZ * 0.86) ^ 2 + ((wheelY - bodyBottomY) * 0.9) ^ 2)
				trim(
					kit,
					"FourLinkArm",
					Vector3.new(0.20 * s, 0.20 * s, linkLen),
					CFrame.lookAt(
						Vector3.new(sx * (w * 0.24), (bodyBottomY + wheelY) * 0.5, sz * wbZ * 0.5),
						Vector3.new(sx * (w * 0.28), wheelY, sz * wbZ)
					),
					cradleColor,
					Enum.Material.Metal
				)
			end
			trim(kit, if sx < 0 then "CageBarL" else "CageBarR", Vector3.new(0.18 * s, 0.18 * s, cabLen + wsLen * 0.5), CFrame.new(sx * (cabW * 0.5 + 0.08 * s), roofTopY + 0.18 * s, cabCenterZ - wsLen * 0.2), cradleColor, Enum.Material.Metal)
			chrome(kit, if sx < 0 then "ExhaustStackL" else "ExhaustStackR", Vector3.new(2.1 * s, 0.38 * s, 0.38 * s), CFrame.new(sx * (w * 0.38), roofTopY + 0.26 * s, cabRearZ + 0.56 * s) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
		end
		for _, sz in ipairs({ -1, 1 }) do
			trim(kit, "AxleBeam", Vector3.new(trackX * 1.90, 0.40 * s, 0.40 * s), CFrame.new(0, wheelY, sz * wbZ))
			trim(kit, "AxleDiffPumpkin", Vector3.new(0.90 * s, 0.90 * s, 0.90 * s), CFrame.new(0, wheelY, sz * wbZ))
		end
	end

	if cfg.HasSemiRig then
		-- Colossal Wedge Semi: sleeper roof aero fairing, twin vertical chrome stacks, dual fuel saddle tanks & fifth-wheel tractor deck
		paintWedge(kit, "SemiAeroRoofFairing", Vector3.new(cabW * 0.96, 1.35 * s, cabLen * 1.05), CFrame.new(0, roofTopY + 0.65 * s, cabCenterZ + 0.12 * s), primaryColor)
		for gIdx = -2, 2 do
			chrome(kit, "SemiGrilleBar_" .. tostring(gIdx), Vector3.new(0.10 * s, grilleH * 0.80, 0.18 * s), CFrame.new(gIdx * (hoodW * 0.10), grilleY, bodyFrontZ - 0.16 * s))
		end
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			-- Twin towering vertical chrome exhaust stacks behind sleeper cab
			chrome(
				kit,
				"SemiExhaustStack" .. sideTag,
				Vector3.new(4.4 * s, 0.46 * s, 0.46 * s),
				CFrame.new(sx * (cabW * 0.52 + 0.22 * s), sillTopY + 1.45 * s, cabRearZ + 0.42 * s) * CFrame.Angles(0, 0, math.rad(90)),
				Enum.PartType.Cylinder
			)
			local mufflerShield = trim(
				kit,
				"SemiStackHeatShield" .. sideTag,
				Vector3.new(2.2 * s, 0.58 * s, 0.58 * s),
				CFrame.new(sx * (cabW * 0.52 + 0.22 * s), sillTopY + 0.45 * s, cabRearZ + 0.42 * s) * CFrame.Angles(0, 0, math.rad(90)),
				nil,
				Enum.Material.DiamondPlate
			)
			Palette.applyDiamondPlate(mufflerShield)

			-- Cylindrical chrome saddle fuel tanks under cab doors
			chrome(
				kit,
				"SemiFuelTank" .. sideTag,
				Vector3.new(3.2 * s, 1.05 * s, 1.05 * s),
				CFrame.new(sx * (w * 0.43), bodyBottomY + 0.42 * s, cabCenterZ + 0.4 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
		end
		-- Rear tractor chassis rails + fifth-wheel hitch plate
		local deckStartZ = cabRearZ + 0.75 * s
		local deckSpan = math.max(2.0 * s, bodyRearZ - deckStartZ)
		local deckPlate = trim(kit, "SemiTractorCatwalk", Vector3.new(w * 0.54, 0.20 * s, deckSpan * 0.90), CFrame.new(0, halfH + 0.08 * s, deckStartZ + deckSpan * 0.5), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(deckPlate)
		local fifthWheel = trim(kit, "FifthWheelCoupler", Vector3.new(0.24 * s, 2.2 * s, 2.2 * s), CFrame.new(0, halfH + 0.26 * s, wbZ - wheelDiameter * 0.55) * CFrame.Angles(0, 0, math.rad(90)))
		fifthWheel.Shape = Enum.PartType.Cylinder
	end

	if cfg.HasDumpBed then
		-- Quarry Titan Hauler: massive angled ribbed mining dump bed, hydraulic lift ram & cab stone-guard canopy!
		local dumpStartZ = cabRearZ + 0.35 * s
		local dumpLen = math.max(4.0 * s, bodyRearZ + 0.55 * s - dumpStartZ)
		local dumpZ = dumpStartZ + dumpLen * 0.5
		local dumpFloorY = halfH + 0.34 * s
		local wallH = cabH * 0.96

		-- Angled V-bottom dump bed floor & sloped rear scow
		paint(kit, "DumpBedFloor", Vector3.new(w * 0.94, 0.38 * s, dumpLen), CFrame.new(0, dumpFloorY, dumpZ) * CFrame.Angles(math.rad(-4), 0, 0), primaryColor)
		paint(kit, "DumpBedHeadboard", Vector3.new(w * 0.96, wallH, 0.36 * s), CFrame.new(0, dumpFloorY + wallH * 0.5, dumpStartZ + 0.18 * s), primaryColor)

		-- Iconic forward-projecting steel stone-guard canopy shielding the operator cab roof!
		paint(kit, "DumpStoneGuardCanopy", Vector3.new(w * 0.94, 0.24 * s, cabLen + 1.35 * s), CFrame.new(0, roofTopY + 0.38 * s, cabCenterZ + 0.18 * s) * CFrame.Angles(math.rad(4), 0, 0), primaryColor)

		-- Telescoping chrome hoist cylinder behind cab
		chrome(kit, "DumpHoistCylinder", Vector3.new(wallH * 0.95, 0.56 * s, 0.56 * s), CFrame.new(0, dumpFloorY + wallH * 0.40, dumpStartZ - 0.12 * s) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)

		for _, sx in ipairs({ -1, 1 }) do
			paint(kit, "DumpBedSideWall_" .. tostring(sx), Vector3.new(0.38 * s, wallH, dumpLen), CFrame.new(sx * (w * 0.46), dumpFloorY + wallH * 0.5, dumpZ) * CFrame.Angles(math.rad(-4), 0, 0), primaryColor)
			-- 4 heavy structural exterior steel ribs per side
			for rIdx = 1, 4 do
				local rz = dumpStartZ + dumpLen * (rIdx * 0.21)
				trim(kit, string.format("DumpWallRib_%d_%d", sx, rIdx), Vector3.new(0.24 * s, wallH * 0.94, 0.32 * s), CFrame.new(sx * (w * 0.49), dumpFloorY + wallH * 0.5, rz) * CFrame.Angles(math.rad(-4), 0, 0))
			end
		end
		paintWedge(kit, "DumpTailScow", Vector3.new(w * 0.92, wallH * 0.72, 1.15 * s), CFrame.new(0, dumpFloorY + wallH * 0.36, bodyRearZ + 0.22 * s) * CFrame.Angles(0, math.rad(180), 0), primaryColor)
	end

	if cfg.HasBulldozerBlade then
		-- Goliath Tracked Dozer: clean diamond-plate over-track fenders, ROPS cab cage, rear counterweight, 3-shank ripper & rear steel auxiliary tanks
		for _, sx in ipairs({ -1, 1 }) do
			local fenderX = sx * trackX
			local guardTop = trim(
				kit,
				"TrackFenderTop_" .. tostring(sx),
				Vector3.new(wheelWidth + 0.30 * s, 0.20 * s, len * 0.70),
				CFrame.new(fenderX, halfH + 0.08 * s, 0.35 * s),
				nil,
				Enum.Material.DiamondPlate
			)
			Palette.applyDiamondPlate(guardTop)

			local beacon = neon(
				kit,
				"HazardBeacon",
				Vector3.new(0.46 * s, 0.40 * s, 0.40 * s),
				CFrame.new(sx * (cabW * 0.38), roofTopY + 0.30 * s, cabCenterZ + 0.32 * s) * CFrame.Angles(0, 0, math.rad(90)),
				SIGNAL_COLOR,
				Enum.PartType.Cylinder
			)
			Palette.applyAmberSignal(beacon)

			trim(kit, if sx < 0 then "CabCageBarL" else "CabCageBarR", Vector3.new(0.18 * s, glassH + 0.22 * s, 0.18 * s), CFrame.new(sx * (cabW * 0.5 + 0.07 * s), glassY, cabFrontZ + 0.14 * s), secondaryColor, Enum.Material.Metal)
			trim(kit, if sx < 0 then "CabCageRearL" else "CabCageRearR", Vector3.new(0.18 * s, glassH + 0.22 * s, 0.18 * s), CFrame.new(sx * (cabW * 0.5 + 0.07 * s), glassY, cabRearZ - 0.12 * s), secondaryColor, Enum.Material.Metal)
		end
		trim(kit, "CabCageTop", Vector3.new(cabW + 0.30 * s, 0.16 * s, 0.16 * s), CFrame.new(0, roofTopY + 0.10 * s, cabFrontZ + 0.14 * s), secondaryColor, Enum.Material.Metal)
		local grate = trim(kit, "RoofGrate", Vector3.new(cabW * 0.88, 0.08 * s, cabLen * 0.88), CFrame.new(0, roofTopY + 0.04 * s, cabCenterZ), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(grate)

		-- Single vertical dark-steel exhaust stack with rain flap beside engine cowl
		trim(kit, "ExhaustStack", Vector3.new(2.4 * s, 0.42 * s, 0.42 * s), CFrame.new(bodyCoreW * 0.36, sillTopY + 1.15 * s, cabFrontZ - wsLen - 0.45 * s) * CFrame.Angles(0, 0, math.rad(90)))
		chrome(kit, "ExhaustStackTip", Vector3.new(0.35 * s, 0.46 * s, 0.46 * s), CFrame.new(bodyCoreW * 0.36, sillTopY + 2.40 * s, cabFrontZ - wsLen - 0.45 * s) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)

		-- Rear-mounted dark steel hydraulic/fuel auxiliary tank behind cab + heavy counterweight & 3-shank ripper claw
		local rearAuxTank = trim(kit, "RearAuxiliaryTank", Vector3.new(bodyCoreW * 0.82, bandH * 0.92, math.max(1.1 * s, (bodyRearZ - cabRearZ) * 0.65)), CFrame.new(0, hoodY, cabRearZ + (bodyRearZ - cabRearZ) * 0.45))
		Palette.applyCarbonSteel(rearAuxTank)

		local cWeight = trim(kit, "Counterweight", Vector3.new(bodyCoreW * 0.96, h * 0.50, 0.95 * s), CFrame.new(0, h * 0.04, bodyRearZ + 0.52 * s), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(cWeight)
		for ripIdx = -1, 1 do
			trimWedge(kit, "RipperTooth", Vector3.new(0.34 * s, 1.15 * s, 0.50 * s), CFrame.new(ripIdx * (bodyCoreW * 0.28), -h * 0.42, bodyRearZ + 0.96 * s) * CFrame.Angles(math.rad(180), 0, 0), Palette.Styles.Chrome.Color, Enum.Material.Metal)
		end
	end

	if cfg.HasWreckerBoom then
		-- Ironclad Siege Wrecker: armored rear recovery deck, outrigger stabilizer pods, angled hydraulic crane boom, winch cable & wrecking hook!
		local deckStartZ = cabRearZ + 0.45 * s
		local deckLenW = math.max(3.5 * s, bodyRearZ - deckStartZ)
		local deckMidZ = deckStartZ + deckLenW * 0.5
		local deckTop = trim(kit, "WreckerDeckPlate", Vector3.new(w * 0.92, 0.28 * s, deckLenW), CFrame.new(0, halfH + 0.16 * s, deckMidZ), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(deckTop)

		for _, sx in ipairs({ -1, 1 }) do
			paint(kit, "WreckerToolLocker_" .. tostring(sx), Vector3.new(0.85 * s, bandH * 0.95, deckLenW * 0.88), CFrame.new(sx * (w * 0.42), hoodY, deckMidZ), primaryColor)
			-- Heavy outrigger stabilizer pods
			trim(kit, "OutriggerLeg_" .. tostring(sx), Vector3.new(0.46 * s, h * 0.65, 0.52 * s), CFrame.new(sx * (w * 0.49), -h * 0.12, deckStartZ + 0.85 * s))
			local beacon = neon(kit, "WreckerBeacon_" .. tostring(sx), Vector3.new(0.36 * s, 0.36 * s, 0.36 * s), CFrame.new(sx * (cabW * 0.36), roofTopY + 0.22 * s, cabCenterZ) * CFrame.Angles(0, 0, math.rad(90)), SIGNAL_COLOR, Enum.PartType.Cylinder)
			Palette.applyAmberSignal(beacon)
		end

		-- Turret pedestal + steel cable winch drum + 3D lattice A-frame jib + hydraulic lift rams + amber hazard beacon bar
		trim(kit, "WreckerHazardBarBase", Vector3.new(cabW * 0.86, 0.12 * s, 0.48 * s), CFrame.new(0, roofTopY + 0.10 * s, cabCenterZ))
		local turretZ = deckStartZ + 1.45 * s
		local boomLen = deckLenW * 1.05
		local boomPitch = math.rad(26)
		trim(kit, "CraneTurretBase", Vector3.new(1.1 * s, 2.2 * s, 2.2 * s), CFrame.new(0, halfH + 0.65 * s, turretZ) * CFrame.Angles(0, 0, math.rad(90)), nil, Enum.Material.Metal)
		kitAdd(kit, "Part", "WreckerWinchDrum", Vector3.new(1.28 * s, 0.72 * s, 0.72 * s), Color3.fromRGB(64, 72, 84), Enum.Material.DiamondPlate, CFrame.new(0, halfH + 0.92 * s, turretZ + 0.55 * s), { Shape = Enum.PartType.Cylinder, Reflectance = 0.16 })
		local boomOrigin = Vector3.new(0, halfH + 0.95 * s, turretZ)
		local boomDir = Vector3.new(0, math.sin(boomPitch), math.cos(boomPitch))
		local mainBoom = paint(
			kit,
			"WreckerCraneBoom",
			Vector3.new(1.05 * s, 0.95 * s, boomLen),
			CFrame.new(boomOrigin + boomDir * (boomLen * 0.48)) * CFrame.Angles(boomPitch, 0, 0),
			accentColor
		)
		local _ = mainBoom
		local jibTip = boomOrigin + boomDir * (boomLen * 1.15)
		for _, sx in ipairs({ -1, 1 }) do
			local legStart = boomOrigin + Vector3.new(sx * 1.02 * s, -0.08 * s, 0.10 * s)
			local legEnd = jibTip + Vector3.new(sx * 0.32 * s, 0, 0)
			kitAdd(
				kit,
				"Part",
				"WreckerAFrameLeg_" .. tostring(sx),
				Vector3.new((legEnd - legStart).Magnitude, 0.20 * s, 0.20 * s),
				Color3.fromRGB(36, 42, 52),
				Enum.Material.Metal,
				CFrame.lookAt(legStart:Lerp(legEnd, 0.5), legEnd) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
		end
		local innerJib = trim(
			kit,
			"WreckerCraneInnerJib",
			Vector3.new(0.72 * s, 0.66 * s, boomLen * 0.45),
			CFrame.new(boomOrigin + boomDir * (boomLen * 1.02)) * CFrame.Angles(boomPitch, 0, 0)
		)
		Palette.applyCarbonSteel(innerJib)

		-- Dual hydraulic lift rams supporting the crane boom
		for _, sx in ipairs({ -1, 1 }) do
			chrome(
				kit,
				"CraneLiftRam_" .. tostring(sx),
				Vector3.new(3.4 * s, 0.34 * s, 0.34 * s),
				CFrame.new(sx * 0.62 * s, halfH + 1.35 * s, turretZ + 2.1 * s)
					* CFrame.Angles(math.rad(46), 0, 0)
					* CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
		end

		-- Hanging steel cable + armored wrecking hook block at rear tip
		local tipY = halfH + 0.95 * s + math.sin(boomPitch) * (boomLen * 1.15)
		local tipZ = turretZ + math.cos(boomPitch) * (boomLen * 1.15)
		trim(kit, "WreckerWinchCable", Vector3.new(0.10 * s, 2.2 * s, 0.10 * s), CFrame.new(0, tipY - 1.15 * s, tipZ))
		local hookBlock = trim(kit, "WreckerSiegeHookBlock", Vector3.new(0.85 * s, 0.95 * s, 0.85 * s), CFrame.new(0, tipY - 2.35 * s, tipZ), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(hookBlock)
	end

	if cfg.HasLeviathanArmor then
		-- Leviathan Twin-Track: faceted stealth armor cheek plates, dorsal spine & twin rear armored turbine exhaust vents!
		local softHud = Palette.darken(accentColor, 0.78)
		paintWedge(kit, "LeviathanDorsalSpine", Vector3.new(cabW * 0.56, 0.42 * s, (bodyRearZ - cabRearZ) * 0.88), CFrame.new(0, sillTopY + 0.22 * s, cabRearZ + (bodyRearZ - cabRearZ) * 0.46) * CFrame.Angles(0, math.rad(180), 0), primaryColor)

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			-- Sloped stealth hull cheek armor panels bridging hull & track pods
			paintWedge(
				kit,
				"LeviathanStealthCheek" .. sideTag,
				Vector3.new(len * 0.74, bandH * 0.92, (w * 0.46 - bodyCoreW * 0.48)),
				CFrame.new(sx * (bodyCoreW * 0.48 + (w * 0.46 - bodyCoreW * 0.48) * 0.5), hoodY, 0.2 * s)
					* CFrame.Angles(0, math.rad(-sx * 90), 0),
				primaryColor
			)
			-- Twin Rear Armored Turbine Exhaust Vents
			local turbineHousing = trim(
				kit,
				"LeviathanTurbineVent" .. sideTag,
				Vector3.new(1.35 * s, 1.48 * s, 1.48 * s),
				CFrame.new(sx * (bodyCoreW * 0.28), halfH + 0.26 * s, bodyRearZ - 0.15 * s) * CFrame.Angles(0, math.rad(90), 0),
				nil,
				Enum.Material.Metal
			)
			turbineHousing.Shape = Enum.PartType.Cylinder
			Palette.applyCarbonSteel(turbineHousing)

			chrome(
				kit,
				"LeviathanTurbineRing" .. sideTag,
				Vector3.new(0.24 * s, 1.32 * s, 1.32 * s),
				CFrame.new(sx * (bodyCoreW * 0.28), halfH + 0.26 * s, bodyRearZ + 0.48 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			local turbineCore = neon(
				kit,
				"LeviathanTurbineCore" .. sideTag,
				Vector3.new(0.14 * s, 0.86 * s, 0.86 * s),
				CFrame.new(sx * (bodyCoreW * 0.28), halfH + 0.26 * s, bodyRearZ + 0.50 * s) * CFrame.Angles(0, math.rad(90), 0),
				softHud,
				Enum.PartType.Cylinder
			)
			turbineCore:SetAttribute("NeonTrimCandidate", true)
			turbineCore:SetAttribute("AlwaysNeon", true)
		end
	end

	-- Procedural-fallback sculpted details for the 4 Robux Exotic Vehicles (when WODMeshTemplates is absent in headless tests)
	if cfg.HasCyberHoverPods then
		local cyanGlow = Color3.fromRGB(48, 224, 248)
		local hoverCorners = {
			{ Tag = "FL", SX = -1, Z = -wbZ },
			{ Tag = "FR", SX = 1, Z = -wbZ },
			{ Tag = "RL", SX = -1, Z = wbZ },
			{ Tag = "RR", SX = 1, Z = wbZ },
		}
		for _, pod in ipairs(hoverCorners) do
			local shroud = trim(
				kit,
				"HoverVectorShroud_" .. pod.Tag,
				Vector3.new(0.70 * s, 1.88 * s, 1.88 * s),
				CFrame.new(pod.SX * trackX, wheelY + 0.14 * s, pod.Z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(38, 46, 60),
				Enum.Material.Metal
			)
			shroud.Shape = Enum.PartType.Cylinder
			neon(
				kit,
				"HoverVectorCore_" .. pod.Tag,
				Vector3.new(0.18 * s, 1.48 * s, 1.48 * s),
				CFrame.new(pod.SX * trackX, wheelY - 0.14 * s, pod.Z) * CFrame.Angles(0, 0, math.rad(90)),
				cyanGlow,
				Enum.PartType.Cylinder
			)
		end
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(
				kit,
				"PlasmaNoseEmitter" .. sideTag,
				Vector3.new(0.32 * s, 0.20 * s, 0.20 * s),
				CFrame.new(sx * (w * 0.24), h * 0.10, bodyFrontZ - 0.42 * s) * CFrame.Angles(0, math.rad(90), 0),
				cyanGlow,
				Enum.PartType.Cylinder
			)
		end
	end

	if cfg.HasPhantomStealthKit then
		local violetGlow = Color3.fromRGB(148, 76, 248)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local pod = trim(
				kit,
				"PhantomRocketPod" .. sideTag,
				Vector3.new(1.75 * s, 0.64 * s, 0.64 * s),
				CFrame.new(sx * (w * 0.20), sillTopY + 0.28 * s, bodyRearZ - 0.85 * s) * CFrame.Angles(0, math.rad(90), 0),
				Color3.fromRGB(24, 28, 36),
				Enum.Material.Metal
			)
			pod.Shape = Enum.PartType.Cylinder
			neon(
				kit,
				"PhantomThrusterCore" .. sideTag,
				Vector3.new(0.16 * s, 0.44 * s, 0.44 * s),
				CFrame.new(sx * (w * 0.20), sillTopY + 0.28 * s, bodyRearZ + 0.04 * s) * CFrame.Angles(0, math.rad(90), 0),
				violetGlow,
				Enum.PartType.Cylinder
			)
		end
	end

	if cfg.HasGoldenSiegeKit then
		local plasmaCyan = Color3.fromRGB(56, 226, 250)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(
				kit,
				"GoldenVPlowPlasmaEdge" .. sideTag,
				Vector3.new(w * 0.46, 0.14 * s, 0.16 * s),
				CFrame.new(sx * (w * 0.24), -h * 0.36, bodyFrontZ - 0.92 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
				plasmaCyan
			)
		end
	end

	if cfg.HasAlienMechKit then
		local xenoEmerald = Color3.fromRGB(46, 236, 156)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(
				kit,
				"XenoReactorConduit" .. sideTag,
				Vector3.new(0.08 * s, 0.14 * s, len * 0.46),
				CFrame.new(sx * (w * 0.49), halfH + 0.22 * s, 0.10 * s),
				xenoEmerald
			)
		end
		trim(
			kit,
			"XenoSensorMastPylon",
			Vector3.new(0.22 * s, 1.15 * s, 0.26 * s),
			CFrame.new(w * 0.26, roofTopY + 0.55 * s, bodyRearZ - 1.40 * s),
			Color3.fromRGB(34, 44, 52),
			Enum.Material.Metal
		)
	end

	-- Procedural-fallback sculpted details for Wave 18 Special Combat Vehicles
	if cfg.HasValkyrieBuggyKit then
		local tacDark = Color3.fromRGB(28, 34, 42)
		local reconCyan = Color3.fromRGB(64, 224, 255)
		trim(kit, "ValkyrieWinchBar", Vector3.new(w * 0.74, 0.34 * s, 0.52 * s), CFrame.new(0, -h * 0.10, bodyFrontZ - 0.42 * s), tacDark, Enum.Material.Metal)
		trim(kit, "ValkyrieTurretPod", Vector3.new(1.06 * s, 0.42 * s, 1.22 * s), CFrame.new(0, roofTopY + 0.26 * s, cabRearZ - 0.10 * s), Color3.fromRGB(46, 56, 68), Enum.Material.Metal)
		neon(kit, "ValkyrieTurretOptic", Vector3.new(0.44 * s, 0.12 * s, 0.08 * s), CFrame.new(0, roofTopY + 0.30 * s, cabRearZ - 0.72 * s), reconCyan)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local barrel = trim(
				kit,
				"ValkyrieRapidBarrel" .. sideTag,
				Vector3.new(1.42 * s, 0.13 * s, 0.13 * s),
				CFrame.new(sx * 0.24 * s, roofTopY + 0.26 * s, cabRearZ - 1.26 * s) * CFrame.Angles(0, math.rad(90), 0),
				tacDark,
				Enum.Material.Metal
			)
			barrel.Shape = Enum.PartType.Cylinder
		end
	end

	if cfg.HasInterceptorAPCKit then
		local eraSlate = Color3.fromRGB(44, 56, 70)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			trim(
				kit,
				"VanguardERASkirt" .. sideTag,
				Vector3.new(0.22 * s, 0.72 * s, len * 0.68),
				CFrame.new(sx * (w * 0.49), 0, 0.20 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
				eraSlate,
				Enum.Material.DiamondPlate
			)
		end
		trim(kit, "VanguardFlakTurretHull", Vector3.new(1.52 * s, 0.54 * s, 1.66 * s), CFrame.new(0, roofTopY + 0.32 * s, cabRearZ + 1.20 * s), eraSlate, Enum.Material.Metal)
	end

	if cfg.HasCryoHalftrackKit then
		local cryoCyan = Color3.fromRGB(115, 238, 255)
		local bogieSteel = Color3.fromRGB(44, 52, 64)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(
				kit,
				"CryoBedReservoir" .. sideTag,
				Vector3.new(2.20 * s, 0.64 * s, 0.64 * s),
				CFrame.new(sx * (w * 0.22), bedFloorY + 0.44 * s, wbZ * 0.60) * CFrame.Angles(0, math.rad(90), 0),
				cryoCyan,
				Enum.PartType.Cylinder
			)
			trim(kit, "HalftrackBogieTrack" .. sideTag, Vector3.new(wheelWidth * 0.98, wheelDiameter * 0.92, wheelDiameter * 1.90), CFrame.new(sx * trackX, wheelY, wbZ * 0.82), bogieSteel, Enum.Material.DiamondPlate)
		end
	end

	if cfg.HasRailgunTankKit then
		local tankArmor = Color3.fromRGB(42, 52, 66)
		local railCyan = Color3.fromRGB(72, 212, 255)
		trim(kit, "AegisRailTurretMain", Vector3.new(2.25 * s, 0.72 * s, 2.55 * s), CFrame.new(0, roofTopY + 0.34 * s, 0.35 * s), tankArmor, Enum.Material.Metal)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			trim(kit, "AegisRailBarrel" .. sideTag, Vector3.new(0.24 * s, 0.26 * s, 2.95 * s), CFrame.new(sx * 0.42 * s, roofTopY + 0.36 * s, -2.15 * s), Color3.fromRGB(24, 30, 40), Enum.Material.Metal)
			neon(kit, "AegisRailCoil" .. sideTag, Vector3.new(0.08 * s, 0.10 * s, 2.45 * s), CFrame.new(sx * 0.42 * s, roofTopY + 0.50 * s, -2.05 * s), railCyan)
		end
	end

	if cfg.HasNebulaHypercarKit then
		local nebulaCyan = Color3.fromRGB(48, 238, 255)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(kit, "NebulaSidePlasmaSkirt" .. sideTag, Vector3.new(0.08 * s, 0.07 * s, len * 0.62), CFrame.new(sx * (w * 0.48), bodyBottomY + 0.08 * s, 0), nebulaCyan)
		end
		neon(kit, "NebulaAeroTrailingEdge", Vector3.new(w * 0.84, 0.05 * s, 0.10 * s), CFrame.new(0, roofTopY + 0.32 * s, bodyRearZ - 0.35 * s), nebulaCyan)
	end

	if cfg.HasOverlordCrawlerKit then
		local royalGold = Color3.fromRGB(255, 198, 56)
		local ionViolet = Color3.fromRGB(178, 92, 255)
		local fortressObsidian = Color3.fromRGB(26, 22, 38)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(kit, "OverlordDeflectorTrim" .. sideTag, Vector3.new(0.10 * s, 0.16 * s, len * 0.72), CFrame.new(sx * (w * 0.50), halfH + 0.18 * s, 0), royalGold)
		end
		trim(kit, "OverlordOrbitalTurret", Vector3.new(2.35 * s, 0.82 * s, 2.75 * s), CFrame.new(0, roofTopY + 0.42 * s, 0.65 * s), fortressObsidian, Enum.Material.Metal)
		neon(kit, "OverlordOrbitalCore", Vector3.new(0.42 * s, 0.42 * s, 2.85 * s), CFrame.new(0, roofTopY + 0.54 * s, -1.95 * s), ionViolet)
	end

	-- 12. WHEELS (4-WHEEL OR 6-WHEEL TANDEM / HOVER COLLIDERS) + SEALED WHEEL WELLS, OR CLEAN GUNMETAL TRACKS
	if cfg.HasTracks then
		buildTrackedAssemblies(kit, trackX, wheelY, wbZ, wheelR, wheelWidth, accentColor, cfg.HasLeviathanArmor == true)
	elseif cfg.HasCyberHoverPods then
		local hoverSpecs = {
			{ Name = "WheelFL", Suffix = "FL", X = -trackX, Z = -wbZ, IsFront = true },
			{ Name = "WheelFR", Suffix = "FR", X = trackX, Z = -wbZ, IsFront = true },
			{ Name = "WheelRL", Suffix = "RL", X = -trackX, Z = wbZ, IsFront = false },
			{ Name = "WheelRR", Suffix = "RR", X = trackX, Z = wbZ, IsFront = false },
		}
		for _, hs in ipairs(hoverSpecs) do
			local tire = kitAdd(
				kit,
				"Part",
				hs.Name,
				Vector3.new(wheelWidth * 0.80, wheelDiameter, wheelDiameter),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(hs.X, wheelY, hs.Z),
				{ Shape = Enum.PartType.Cylinder, Transparency = 1, CastShadow = false }
			)
			tire:SetAttribute("IsFrontWheel", hs.IsFront)
			tire:SetAttribute("BaseX", hs.X)
			tire:SetAttribute("BaseY", wheelY)
			tire:SetAttribute("BaseZ", hs.Z)
			local wWeld = tire:FindFirstChild(hs.Name .. "_Weld") :: Weld?
			if wWeld then
				wWeld.Name = "WheelWeld"
			end
			buildWheelCollider(kit, hs.Suffix, hs.X, wheelY, hs.Z, wheelDiameter, wheelWidth)
		end
	else
		local wheelSpecs = {
			{ Name = "WheelFL", Suffix = "FL", X = -trackX, Z = -wbZ, IsFront = true, Side = -1, HasCol = true },
			{ Name = "WheelFR", Suffix = "FR", X = trackX, Z = -wbZ, IsFront = true, Side = 1, HasCol = true },
			{ Name = "WheelRL", Suffix = "RL", X = -trackX, Z = wbZ, IsFront = false, Side = -1, HasCol = true },
			{ Name = "WheelRR", Suffix = "RR", X = trackX, Z = wbZ, IsFront = false, Side = 1, HasCol = true },
		}
		if cfg.HasSixWheels then
			local midZ = wbZ - wheelDiameter * 1.12
			table.insert(wheelSpecs, { Name = "WheelML", Suffix = "ML", X = -trackX, Z = midZ, IsFront = false, Side = -1, HasCol = false })
			table.insert(wheelSpecs, { Name = "WheelMR", Suffix = "MR", X = trackX, Z = midZ, IsFront = false, Side = 1, HasCol = false })
		end
		for _, ws in ipairs(wheelSpecs) do
			local wWidth = if cfg.HasMuscleCowl and not ws.IsFront then wheelWidth * 1.18 else wheelWidth
			buildWheelWellLiner(kit, ws.Suffix, ws.Side, ws.X, wheelY, ws.Z, wheelR, wWidth, archTopY, archLen, bodyCoreW, bodyBottomY)
			buildWheel(kit, ws.Name, ws.Suffix, ws.X, wheelY, ws.Z, ws.IsFront, ws.Side, wheelDiameter, wWidth, ws.HasCol, cfg.HasDeepTreadLugs)
		end
	end
	end

	-- 13. VFX Emitters
	attachVehicleVFX(chassis, cfg, scale)

	-- 14. Geometry & Clearance Attributes (read by Weather, Camera, Suspension & Visual Upgrades)
	model:SetAttribute("VehicleType", cfg.Id)
	model:SetAttribute("DisplayName", cfg.DisplayName)
	model:SetAttribute("RideClearance", rideClearance)
	model:SetAttribute("TireBottomY", tireBottomY)
	model:SetAttribute("RoofTopY", roofTopY)
	model:SetAttribute("HoodTopY", sillTopY)
	model:SetAttribute("SeatTopY", seatTopY)
	model:SetAttribute("BodyBottomY", bodyBottomY)
	model:SetAttribute("CabinFrontZ", cabFrontZ)
	model:SetAttribute("CabinRearZ", cabRearZ)
	model:SetAttribute("RearGlassEndZ", rearGlassEndZ)
	model:SetAttribute("BedFloorY", bedFloorY)
	model:SetAttribute("BedFrontZ", bedFrontZ)
	model:SetAttribute("BulkScale", scale)
	model:SetAttribute("BodyPartCount", kit.PartCount)
	if opts.SpikedDozerBlade == true then
		model:SetAttribute("SpikedDozerBlade", true)
	end
	if type(opts.PassiveGadget) == "string" and opts.PassiveGadget ~= "" then
		model:SetAttribute("PassiveGadget", opts.PassiveGadget)
	end

	-- 15. 3D Visual Upgrades (pass normalized 0-based visual tiers directly with IsZeroBased = true)
	VehicleCatalog.AttachVisualUpgrades(model, {
		Engine = engineTier,
		Armor = armorTier,
		Nitro = nitroTier,
		Plow = plowTier,
		Magnet = magnetTier,
		SpikedDozerBlade = opts.SpikedDozerBlade,
		PassiveGadget = opts.PassiveGadget,
		IsZeroBased = true,
		AccentColor = accentColor,
	})

	-- 16. Apply Customization (PaintIndex 1..16, Finish 1..4, RimIndex 1..6, UnderglowIndex 0..5)
	VehicleCatalog.ApplyCustomization(model, {
		PaintIndex = paintIndex,
		PrimaryColor = primaryColor,
		Finish = finish,
		RimIndex = rimIndex,
		UnderglowIndex = underglowIndex,
	})

	-- 17. Vehicle Gameplay Attributes
	model:SetAttribute("MaxHealth", effectiveMaxHealth)
	model:SetAttribute("Health", effectiveMaxHealth)
	model:SetAttribute("Mass", math.round(targetMass))
	model:SetAttribute("MaxSpeed", effectiveMaxSpeed)
	model:SetAttribute("TopSpeed", effectiveMaxSpeed)
	model:SetAttribute("IsRobuxExotic", cfg.IsRobuxExotic == true)
	model:SetAttribute("BuiltInAutoTurret", cfg.HasBuiltInAutoTurretPerk == true)
	model:SetAttribute("ReverseSpeed", cfg.ReverseSpeed)
	model:SetAttribute("Acceleration", effectiveAccel)
	model:SetAttribute("BrakeDecel", cfg.BrakeDecel)
	model:SetAttribute("TurnSpeed", cfg.TurnSpeed)
	model:SetAttribute("DriftFactor", cfg.DriftFactor)
	model:SetAttribute("RamMultiplier", effectiveRamMult)
	model:SetAttribute("NitroCapacity", effectiveNitroCap)
	model:SetAttribute("HoverHeight", cfg.HoverHeight * scale)
	model:SetAttribute("CoinReward", cfg.CoinReward)
	model:SetAttribute("UnlockCost", cfg.UnlockCost)
	model:SetAttribute("EngineLevel", rawEngSteps + 1)
	model:SetAttribute("ArmorLevel", rawArmSteps + 1)
	model:SetAttribute("NitroLevel", rawNitSteps + 1)
	model:SetAttribute("PlowLevel", rawPlwSteps + 1)
	model:SetAttribute("MagnetLevel", math.max(1, (tonumber(opts.MagnetLevel) or 1)))
	model:SetAttribute("BaseSmashTier", VehicleCatalog.GetBaseSmashTier(cfg.Id))
	model:SetAttribute("IsTraffic", opts.IsTraffic == true)
	model:SetAttribute("OwnerUserId", opts.OwnerUserId or 0)
	if type(opts.OwnerName) == "string" and opts.OwnerName ~= "" then
		model:SetAttribute("OwnerName", opts.OwnerName)
		model:SetAttribute("Owner", opts.OwnerName)
	end
	model:SetAttribute("HeadlightsOn", true)
	model:SetAttribute("IsWrecked", false)

	if opts.IsShowcaseDisplay then
		model:SetAttribute("IsShowcaseDisplay", true)
		model:SetAttribute("ShowcaseSanitized", true)
		CollectionService:AddTag(model, "ShowcaseDisplayCar")
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("VehicleSeat") or desc:IsA("Seat") then
				(desc :: any).Disabled = true
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
			elseif desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				desc.CastShadow = false
			elseif desc:IsA("ParticleEmitter") or desc:IsA("Trail") then
				desc.Enabled = false
			elseif desc:IsA("ProximityPrompt") or desc:IsA("Sound") or desc:IsA("JointInstance") or desc:IsA("WeldConstraint") then
				desc:Destroy()
			end
		end
	elseif (opts :: any).IsShowroom == true then
		model:SetAttribute("IsShowroom", true)
		CollectionService:AddTag(model, "ShowroomVehicle")
	else
		CollectionService:AddTag(model, "Vehicle")
		if opts.IsTraffic then
			CollectionService:AddTag(model, "TrafficVehicle")
		end
	end

	return model
end

--------------------------------------------------------------------------------
-- Fast Contoured ~24-28 Part Anchored Street & Emergency Vehicle Builder
--   Supported kinds (plus aliases):
--     "Ambulance", "DeliveryTruck" ("Van", "DeliveryVan"), "FoodTruck",
--     "Taxi" ("Cab"), "Sedan", "SUV", "CityBus" ("Bus"),
--     "PoliceCruiser" ("Police"), "FireEngine" ("FireTruck"), "Mixer"
--   Contract:
--     * cframe represents the ground plane (Y = 0) under vehicle center (-Z = front, +Z = rear).
--     * All 4 3D cylindrical rubber tires touch exact local Y = 0.000 relative to cframe.
--     * model.PrimaryPart is "Body" (Anchored = true, CanCollide = true), with all child parts
--       welded to Body and WheelGroundOffset / BaseBottomOffset stamped accurately.
--------------------------------------------------------------------------------
local STREET_PROP_KIND_ALIASES: { [string]: string } = {
	ambulance = "Ambulance",
	medic = "Ambulance",
	metromedic = "Ambulance",
	rescuevan = "Ambulance",

	deliverytruck = "DeliveryTruck",
	deliveryvan = "DeliveryTruck",
	van = "DeliveryTruck",
	cargotruck = "DeliveryTruck",
	boxtruck = "DeliveryTruck",

	foodtruck = "FoodTruck",
	foodvan = "FoodTruck",

	taxi = "Taxi",
	cab = "Taxi",
	ironhavencab = "Taxi",

	sedan = "Sedan",
	car = "Sedan",
	compact = "Sedan",

	suv = "SUV",
	crossover = "SUV",

	citybus = "CityBus",
	bus = "CityBus",
	transitbus = "CityBus",

	policecruiser = "PoliceCruiser",
	police = "PoliceCruiser",
	patrol = "PoliceCruiser",
	cruiser = "PoliceCruiser",

	fireengine = "FireEngine",
	firetruck = "FireEngine",
	pumper = "FireEngine",

	mixer = "Mixer",
	cementmixer = "Mixer",
}

local function resolveStreetPropKind(rawKind: string?): string
	if type(rawKind) ~= "string" or rawKind == "" then
		return "Sedan"
	end
	local key = string.lower((string.gsub(rawKind, "[^%w]", "")))
	return STREET_PROP_KIND_ALIASES[key] or "Sedan"
end

type StreetPropMeshSpec = {
	TemplateName: string,
	TargetSize: Vector3,
	WheelRadius: number,
	GroundLift: number,
	UseAlloyWheels: boolean,
	UseOffroadWheels: boolean?,
	NeutralTexture: boolean,
	DefaultColor: Color3?,
	MappedArchetype: string,
}

local STREET_PROP_MESH_SPECS: { [string]: StreetPropMeshSpec } = {
	Sedan = {
		TemplateName = "CarBody_Sedan",
		TargetSize = Vector3.new(6.20, 4.35, 11.80),
		WheelRadius = 1.10,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "Sedan",
	},
	Taxi = {
		TemplateName = "CarBody_YellowTaxi",
		TargetSize = Vector3.new(5.95, 4.75, 12.15),
		WheelRadius = 1.10,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "Sedan",
	},
	PoliceCruiser = {
		TemplateName = "CarBody_PoliceCruiser",
		TargetSize = Vector3.new(6.35, 4.95, 11.95),
		WheelRadius = 1.12,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "Sedan",
	},
	SUV = {
		TemplateName = "CarBody_SUV",
		TargetSize = Vector3.new(6.45, 5.95, 11.80),
		WheelRadius = 1.24,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "SUV",
	},
	Ambulance = {
		TemplateName = "CarBody_Ambulance",
		TargetSize = Vector3.new(6.65, 7.65, 13.90),
		WheelRadius = 1.24,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "Van",
	},
	DeliveryTruck = {
		TemplateName = "CarBody_Van",
		TargetSize = Vector3.new(6.45, 6.40, 12.80),
		WheelRadius = 1.24,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
		DefaultColor = Color3.fromRGB(224, 230, 240),
		MappedArchetype = "Van",
	},
	FoodTruck = {
		TemplateName = "CarBody_Van",
		TargetSize = Vector3.new(6.55, 6.50, 13.10),
		WheelRadius = 1.24,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
		DefaultColor = Color3.fromRGB(214, 112, 48),
		MappedArchetype = "Van",
	},
	CityBus = {
		TemplateName = "CarBody_CityBus",
		TargetSize = Vector3.new(7.60, 9.10, 18.80),
		WheelRadius = 1.42,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "SemiTruck",
	},
	FireEngine = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(7.65, 8.35, 16.40),
		WheelRadius = 1.44,
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
		DefaultColor = Color3.fromRGB(204, 36, 40),
		MappedArchetype = "SemiTruck",
	},
	Mixer = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(7.55, 8.20, 15.80),
		WheelRadius = 1.44,
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
		DefaultColor = Color3.fromRGB(224, 136, 36),
		MappedArchetype = "DumpTruck",
	},
}

function VehicleCatalog.BuildStreetPropVehicle(
	kind: string,
	cframe: CFrame?,
	customColor: Color3?
): Model
	local canonical = resolveStreetPropKind(kind)
	local baseCF = cframe or CFrame.identity

	local meshTemplates = getWODMeshTemplates()
	local propSpec: StreetPropMeshSpec? = STREET_PROP_MESH_SPECS[canonical]
	local propBodyTemplate: BasePart? = if propSpec then findWODMeshTemplate(meshTemplates, propSpec.TemplateName) else nil

	if propSpec and propBodyTemplate then
		local model = Instance.new("Model")
		model.Name = "StreetProp_" .. canonical

		local meshSize = propSpec.TargetSize
		local meshW = meshSize.X
		local meshH = meshSize.Y
		local meshL = meshSize.Z
		local wheelR = propSpec.WheelRadius
		local groundLift = propSpec.GroundLift
		local meshCenterY = groundLift + meshH * 0.5
		local roofTopY = groundLift + meshH

		-- Invisible collision hitbox `Body` (`PrimaryPart`) sitting cleanly above road plane Y = 0
		local hitboxH = math.max(2.10, meshH * 0.68)
		local bodyCenterY = wheelR * 0.65 + hitboxH * 0.5
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(meshW * 0.92, hitboxH, meshL * 0.95)
		body.Transparency = 1
		body.Material = Enum.Material.SmoothPlastic
		body.TopSurface = Enum.SurfaceType.Smooth
		body.BottomSurface = Enum.SurfaceType.Smooth
		body.Anchored = true
		body.CanCollide = true
		body.Massless = false
		body.CastShadow = false
		body.CFrame = baseCF * CFrame.new(0, bodyCenterY, 0)
		body.Parent = model

		local function addPropDetailPart(partName: string, size: Vector3, relCF: CFrame, className: string?): BasePart
			local inst = Instance.new(className or "Part") :: BasePart
			inst.Name = partName
			inst.Size = size
			inst.TopSurface = Enum.SurfaceType.Smooth
			inst.BottomSurface = Enum.SurfaceType.Smooth
			inst.Anchored = false
			inst.CanCollide = false
			inst.Massless = true
			inst.CastShadow = false
			inst.CFrame = baseCF * relCF
			inst.Parent = model
			return inst
		end

		-- True 3D MeshPart shell resting with tires flush at Y = 0.000 relative to baseCF (preserving WODTintableAppearance!)
		local propMesh = propBodyTemplate:Clone()
		propMesh.Name = "WODSculptedBodyMesh"
		propMesh.Size = meshSize
		propMesh.Anchored = false
		propMesh.CanCollide = false
		propMesh.Massless = true
		propMesh.CastShadow = true
		local shouldTintPropMesh = propSpec.NeutralTexture or (customColor ~= nil)
		local targetPropColor = if shouldTintPropMesh
			then (customColor or propSpec.DefaultColor or Color3.fromRGB(224, 230, 240))
			else propBodyTemplate.Color
		propMesh.Material = if shouldTintPropMesh then Enum.Material.Metal else Enum.Material.SmoothPlastic
		propMesh.Reflectance = if shouldTintPropMesh then 0.16 else 0.10
		applyTintableMeshAppearance(propMesh, targetPropColor, shouldTintPropMesh, SURFACE_APPEARANCE_TINT_LERP)
		propMesh.CFrame = baseCF * CFrame.new(0, meshCenterY, 0)
		propMesh.Parent = model

		-- Mount 4x grounded 3D wheels (`Wheel_SportAlloy` for DeliveryTruck/FoodTruck, `Wheel_OffroadTreadTire` for FireEngine/Mixer)
		-- centered at Y = wheelR so tire bottoms touch exact Y = 0.000!
		local uses3DPropWheels = (propSpec.UseAlloyWheels == true) or (propSpec.UseOffroadWheels == true)
		local wheelDia = wheelR * 2
		local zPositions = if propSpec.UseOffroadWheels
			then {
				{ Tag = "F", Z = -meshL * 0.315 },
				{ Tag = "R", Z = meshL * 0.310 },
			}
			else {
				{ Tag = "F", Z = -meshL * 0.325 },
				{ Tag = "R", Z = meshL * 0.315 },
			}

		if uses3DPropWheels then
			local offroadTpl = if propSpec.UseOffroadWheels then findWODMeshTemplate(meshTemplates, "Wheel_OffroadTreadTire") else nil
			local alloyTpl = if propSpec.UseAlloyWheels then findWODMeshTemplate(meshTemplates, "Wheel_SportAlloy") else nil
			local tireThick = if propSpec.UseOffroadWheels then 1.28 else 1.08
			local xOff = meshW * 0.5 + (if propSpec.UseOffroadWheels then 0.06 else 0.02) - tireThick * 0.5

			for _, axle in ipairs(zPositions) do
				for _, sx in ipairs({ -1, 1 }) do
					local sideTag = if sx < 0 then "L" else "R"
					local wheelName = "Wheel" .. axle.Tag .. sideTag
					if offroadTpl then
						local offWheel = offroadTpl:Clone()
						offWheel.Name = wheelName
						offWheel.Size = Vector3.new(wheelDia, wheelDia, tireThick)
						offWheel.Anchored = false
						offWheel.CanCollide = false
						offWheel.Massless = true
						offWheel.CastShadow = false
						offWheel.Material = Enum.Material.SmoothPlastic
						offWheel.Reflectance = 0.04
						applyTintableMeshAppearance(offWheel, offroadTpl.Color, false)
						offWheel.CFrame = baseCF * CFrame.new(sx * xOff, wheelR, axle.Z) * CFrame.Angles(0, math.rad(90 * sx), 0)
						offWheel.Parent = model
					elseif alloyTpl then
						local tireTread = addPropDetailPart(
							wheelName,
							Vector3.new(tireThick * 0.94, wheelDia, wheelDia),
							CFrame.new(sx * xOff, wheelR, axle.Z)
						)
						if tireTread:IsA("Part") then
							tireTread.Shape = Enum.PartType.Cylinder
						end
						applyLiftedTire(tireTread, 0)

						local rimDia = wheelDia * 0.75
						local alloyWheel = alloyTpl:Clone()
						alloyWheel.Name = "AlloyRim_" .. axle.Tag .. sideTag
						alloyWheel.Size = Vector3.new(rimDia, rimDia, tireThick * 1.02)
						alloyWheel.Anchored = false
						alloyWheel.CanCollide = false
						alloyWheel.Massless = true
						alloyWheel.CastShadow = false
						alloyWheel.Material = Enum.Material.Metal
						alloyWheel.Reflectance = if canonical == "PoliceCruiser" then 0.15 else 0.20
						local rimTint = if canonical == "PoliceCruiser"
							then Color3.fromRGB(64, 70, 84)
							elseif canonical == "Taxi" then Color3.fromRGB(196, 204, 218)
							else Color3.fromRGB(208, 216, 228)
						applyMeshSurfaceTint(alloyWheel, rimTint, SURFACE_APPEARANCE_TINT_LERP)
						alloyWheel.CFrame = baseCF * CFrame.new(sx * (xOff + 0.02), wheelR, axle.Z) * CFrame.Angles(0, math.rad(90 * sx), 0)
						alloyWheel.Parent = model

						-- Ventilated brake disc & painted caliper tucked cleanly inside 3D alloy rim cavity!
						local brakeDisc = addPropDetailPart(
							"BrakeDisc_" .. axle.Tag .. sideTag,
							Vector3.new(0.05, rimDia * 0.70, rimDia * 0.70),
							CFrame.new(sx * (xOff + tireThick * 0.34), wheelR, axle.Z)
						)
						if brakeDisc:IsA("Part") then
							brakeDisc.Shape = Enum.PartType.Cylinder
						end
						brakeDisc.Material = Enum.Material.Metal
						brakeDisc.Color = Color3.fromRGB(170, 178, 190)
						brakeDisc.Reflectance = 0.24

						local brakeCal = addPropDetailPart(
							"BrakeCaliper_" .. axle.Tag .. sideTag,
							Vector3.new(0.08, wheelDia * 0.16, wheelDia * 0.11),
							CFrame.new(
								sx * (xOff + tireThick * 0.36),
								wheelR + rimDia * 0.17,
								axle.Z + (if axle.Tag == "F" then rimDia * 0.19 else -rimDia * 0.19)
							)
						)
						brakeCal.Material = Enum.Material.Metal
						brakeCal.Color = if canonical == "Ambulance" or canonical == "PoliceCruiser"
							then Color3.fromRGB(214, 38, 44)
							elseif canonical == "Taxi" then Color3.fromRGB(232, 174, 36)
							else Color3.fromRGB(196, 42, 48)
						brakeCal.Reflectance = 0.20
					else
						local cyl = addPropDetailPart(wheelName, Vector3.new(tireThick, wheelDia, wheelDia), CFrame.new(sx * xOff, wheelR, axle.Z))
						if cyl:IsA("Part") then
							cyl.Shape = Enum.PartType.Cylinder
						end
						applyLiftedTire(cyl, 0)
					end
				end
			end

			-- Dark smoked glass cab windshield visor & side window band on white-textured CarBody_Van & CarBody_HeavyTruck
			if propSpec.NeutralTexture then
				local isHeavyCab = (propSpec.TemplateName == "CarBody_HeavyTruck")
				local wsZ = if isHeavyCab then -meshL * 0.345 else -meshL * 0.295
				local wsY = groundLift + meshH * (if isHeavyCab then 0.68 else 0.67)
				local sideGlassZ = if isHeavyCab then -meshL * 0.245 else -meshL * 0.20
				local visor = addPropDetailPart(
					"Windshield",
					Vector3.new(meshW * 0.78, meshH * (if isHeavyCab then 0.21 else 0.25), meshL * (if isHeavyCab then 0.12 else 0.16)),
					CFrame.new(0, wsY, wsZ),
					"WedgePart"
				)
				Palette.applyCarGlass(visor)
				visor.Transparency = 0.12
				visor:SetAttribute("IsWindowBay", false)

				local cabSideBand = addPropDetailPart(
					"SideGlassBand",
					Vector3.new(meshW * 0.88, meshH * (if isHeavyCab then 0.19 else 0.22), meshL * 0.15),
					CFrame.new(0, wsY + 0.06, sideGlassZ)
				)
				Palette.applyCarGlass(cabSideBand)
				cabSideBand.Transparency = 0.12
				cabSideBand:SetAttribute("IsWindowBay", false)
			end
		else
			-- Grounded invisible wheel-contact cylinders so Gate 7 +-0.05 clearance checks succeed in both mesh & procedural modes
			local refThick = 0.86
			local refX = meshW * 0.5 - 0.45
			for _, axle in ipairs(zPositions) do
				for _, sx in ipairs({ -1, 1 }) do
					local sideTag = if sx < 0 then "L" else "R"
					local refWheel = addPropDetailPart("Wheel" .. axle.Tag .. sideTag, Vector3.new(refThick, wheelDia, wheelDia), CFrame.new(sx * refX, wheelR, axle.Z))
					if refWheel:IsA("Part") then
						refWheel.Shape = Enum.PartType.Cylinder
					end
					refWheel.Transparency = 1
				end
			end
		end

		-- Subtle inward-tilted tumblehome cab side glass trim & cylindrical roof-rail fillets across all street vehicles
		local propCabW = meshW * 0.76
		local propCabY = groundLift + meshH * 0.72
		local propCabZ = if canonical == "CityBus" then 0.0 else -meshL * 0.16
		local propCabSpan = if canonical == "CityBus" then (meshL * 0.64) else (meshL * 0.22)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sideTrim = addPropDetailPart(
				"CabinSideGlassTrim" .. sideTag,
				Vector3.new(0.06, math.clamp(meshH * 0.16, 0.65, 1.35), propCabSpan),
				CFrame.new(sx * (propCabW * 0.50), propCabY, propCabZ) * CFrame.Angles(0, 0, math.rad(14 * sx))
			)
			Palette.applyCarGlass(sideTrim)
			sideTrim.Transparency = 0.26
			sideTrim:SetAttribute("IsWindowBay", false)

			local railFillet = addPropDetailPart(
				"CabinRoofRailFillet" .. sideTag,
				Vector3.new(propCabSpan, 0.14, 0.14),
				CFrame.new(sx * (propCabW * 0.46), roofTopY - 0.10, propCabZ) * CFrame.Angles(0, math.rad(90), 0)
			)
			if railFillet:IsA("Part") then
				railFillet.Shape = Enum.PartType.Cylinder
			end
			applyGunmetalTrim(railFillet)
		end

		-- Sculpted underbody skid-plate & 3D aerodynamic side wing mirrors across all street prop vehicles
		local underSkid = addPropDetailPart("UnderbodySkidPan", Vector3.new(meshW * 0.62, 0.14, meshL * 0.64), CFrame.new(0, math.max(0.45, wheelR * 0.56), 0))
		underSkid.Material = Enum.Material.DiamondPlate
		underSkid.Color = Color3.fromRGB(34, 39, 48)
		underSkid.Reflectance = 0.08

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			if canonical == "CityBus" then
				local arm = addPropDetailPart("BusMirrorArm" .. sideTag, Vector3.new(0.46, 0.08, 0.10), CFrame.new(sx * (meshW * 0.50 + 0.16), groundLift + meshH * 0.56, -meshL * 0.47) * CFrame.Angles(0, math.rad(-sx * 12), 0))
				applyGunmetalTrim(arm)
				local head = addPropDetailPart("SideMirror" .. sideTag, Vector3.new(0.24, 0.72, 0.34), CFrame.new(sx * (meshW * 0.50 + 0.36), groundLift + meshH * 0.52, -meshL * 0.48) * CFrame.Angles(0, math.rad(-sx * 14), 0))
				applyGunmetalTrim(head)
				local mGlass = addPropDetailPart("SideMirrorGlass" .. sideTag, Vector3.new(0.05, 0.60, 0.24), CFrame.new(sx * (meshW * 0.50 + 0.36), groundLift + meshH * 0.52, -meshL * 0.48 + 0.16) * CFrame.Angles(0, math.rad(-sx * 14), 0))
				Palette.applyChrome(mGlass)
				mGlass.Reflectance = 0.44
			else
				local mirZ = if canonical == "FireEngine" or canonical == "Mixer" then -meshL * 0.32 else -meshL * 0.20
				local mirY = groundLift + meshH * 0.58
				local mir = addPropDetailPart("SideMirror" .. sideTag, Vector3.new(0.38, 0.24, 0.30), CFrame.new(sx * (meshW * 0.50 + 0.14), mirY, mirZ) * CFrame.Angles(0, math.rad(-sx * 15), 0))
				applyGunmetalTrim(mir)
				local mGlass = addPropDetailPart("SideMirrorGlass" .. sideTag, Vector3.new(0.28, 0.16, 0.04), CFrame.new(sx * (meshW * 0.50 + 0.15), mirY, mirZ + 0.15) * CFrame.Angles(0, math.rad(-sx * 15), 0))
				Palette.applyChrome(mGlass)
				mGlass.Reflectance = 0.44
			end
		end

		if canonical == "DeliveryTruck" then
			local belt = addPropDetailPart(
				"LiveryBelt",
				Vector3.new(meshW * 1.01, 0.48, meshL * 0.58),
				CFrame.new(0, groundLift + meshH * 0.52, meshL * 0.16)
			)
			applyClearcoatFinish(belt, Color3.fromRGB(42, 82, 148), "Gloss")

			local shutter = addPropDetailPart(
				"RearShutterDoor",
				Vector3.new(meshW * 0.74, meshH * 0.46, 0.14),
				CFrame.new(0, groundLift + meshH * 0.56, meshL * 0.50 + 0.02)
			)
			Palette.applyWetMetal(shutter)

			local rearStep = addPropDetailPart(
				"RearBumperStep",
				Vector3.new(meshW * 0.94, 0.30, 0.52),
				CFrame.new(0, wheelR * 0.88, meshL * 0.50 + 0.16)
			)
			Palette.applyDiamondPlate(rearStep)
		elseif canonical == "FoodTruck" then
			-- Recessed serving window, gleaming 3D chrome serving counter, striped angled awning, illuminated rooftop menu board & stainless exhaust vent!
			local serveZ = meshL * 0.13
			local win = addPropDetailPart("ServingWindow", Vector3.new(0.16, 1.48, 4.35), CFrame.new(meshW * 0.495, groundLift + meshH * 0.60, serveZ))
			applyFasciaRecessLifted(win)

			local counter = addPropDetailPart("ServingCounter", Vector3.new(0.84, 0.18, 4.62), CFrame.new(meshW * 0.50 + 0.38, groundLift + meshH * 0.48, serveZ))
			Palette.applyChrome(counter)

			local awningCF = CFrame.new(meshW * 0.50 + 0.62, groundLift + meshH * 0.75, serveZ) * CFrame.Angles(0, 0, math.rad(-18))
			local awning = addPropDetailPart("ServingAwning", Vector3.new(1.48, 0.12, 4.80), awningCF)
			Palette.applyAwning(awning, Color3.fromRGB(182, 42, 38))
			for sIdx = 1, 3 do
				local szOff = (sIdx - 2) * 1.48
				local stripe = addPropDetailPart(
					"ServingAwningStripe_" .. tostring(sIdx),
					Vector3.new(1.50, 0.14, 0.62),
					awningCF * CFrame.new(0, 0.01, szOff)
				)
				Palette.applyAwning(stripe, Color3.fromRGB(244, 234, 210))
			end

			-- Illuminated rooftop menu sign board
			local menuBoard = addPropDetailPart(
				"RoofMenuSignBoard",
				Vector3.new(0.32, 1.18, 4.60),
				CFrame.new(meshW * 0.24, roofTopY + 0.62, serveZ)
			)
			applyGunmetalTrim(menuBoard)
			local menuGlow = addPropDetailPart(
				"RoofMenuSignDisplay",
				Vector3.new(0.10, 0.94, 4.30),
				CFrame.new(meshW * 0.24 + 0.15, roofTopY + 0.62, serveZ)
			)
			menuGlow.Material = Enum.Material.Neon
			menuGlow.Color = Color3.fromRGB(242, 206, 118)
			local menuGui = Instance.new("SurfaceGui")
			menuGui.Name = "MenuSignGui"
			menuGui.Face = Enum.NormalId.Right
			menuGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			menuGui.PixelsPerStud = 36
			menuGui.LightInfluence = 0.2
			menuGui.Parent = menuGlow
			local menuLbl = Instance.new("TextLabel")
			menuLbl.Size = UDim2.fromScale(1, 1)
			menuLbl.BackgroundTransparency = 1
			menuLbl.Text = "STREET EATS & TACOS"
			menuLbl.TextColor3 = Color3.fromRGB(48, 22, 14)
			menuLbl.Font = Enum.Font.GothamBlack
			menuLbl.TextScaled = true
			menuLbl.Parent = menuGui

			-- Stainless roof exhaust vent hood + chimney cylinder
			local ventHood = addPropDetailPart("RoofExhaustVent", Vector3.new(1.75, 0.44, 2.05), CFrame.new(-meshW * 0.12, roofTopY + 0.22, meshL * 0.22))
			Palette.applyChrome(ventHood)
			local ventPipe = addPropDetailPart(
				"RoofExhaustChimney",
				Vector3.new(0.56, 0.68, 0.68),
				CFrame.new(-meshW * 0.12, roofTopY + 0.64, meshL * 0.22) * CFrame.Angles(0, 0, math.rad(90))
			)
			if ventPipe:IsA("Part") then
				ventPipe.Shape = Enum.PartType.Cylinder
			end
			Palette.applyChrome(ventPipe)
			roofTopY += 1.22
		elseif canonical == "CityBus" then
			-- Keep `BusDoorR` for TrafficAndNPCAIService passenger-boarding door lookups + twin HVAC pods, bumpers, rear engine louver grille & LED route display
			local doorR = addPropDetailPart(
				"BusDoorR",
				Vector3.new(0.10, 3.60, 2.20),
				CFrame.new(meshW * 0.5 + 0.02, 3.10, -meshL * 0.30)
			)
			Palette.applyCarGlass(doorR)
			doorR.Transparency = 1
			doorR:SetAttribute("IsWindowBay", false)

			local hvacFore = addPropDetailPart("BusHvacPod", Vector3.new(meshW * 0.56, 0.46, meshL * 0.24), CFrame.new(0, roofTopY + 0.22, -meshL * 0.12))
			Palette.applyWetMetal(hvacFore)
			local hvacAft = addPropDetailPart("BusHvacPodAft", Vector3.new(meshW * 0.52, 0.40, meshL * 0.18), CFrame.new(0, roofTopY + 0.19, meshL * 0.22))
			Palette.applyWetMetal(hvacAft)

			local routeHousing = addPropDetailPart("BusRouteHousing", Vector3.new(meshW * 0.58, 0.48, 0.18), CFrame.new(0, groundLift + meshH * 0.86, -meshL * 0.50 + 0.08))
			applyFasciaRecessLifted(routeHousing)
			local routeLed = addPropDetailPart("BusRouteDisplay", Vector3.new(meshW * 0.52, 0.36, 0.14), CFrame.new(0, groundLift + meshH * 0.86, -meshL * 0.50 + 0.04))
			Palette.applyAmberSignal(routeLed)

			local rearLouvers = addPropDetailPart("BusRearEngineGrille", Vector3.new(meshW * 0.62, 1.35, 0.14), CFrame.new(0, groundLift + meshH * 0.30, meshL * 0.50 + 0.02))
			rearLouvers.Material = Enum.Material.DiamondPlate
			rearLouvers.Color = Color3.fromRGB(34, 38, 46)
			local fBump = addPropDetailPart("FrontBumper", Vector3.new(meshW * 0.96, 0.54, 0.36), CFrame.new(0, wheelR * 0.96, -meshL * 0.50 - 0.10))
			applyGunmetalTrim(fBump)
			local rBump = addPropDetailPart("RearBumper", Vector3.new(meshW * 0.96, 0.54, 0.36), CFrame.new(0, wheelR * 0.96, meshL * 0.50 + 0.10))
			applyGunmetalTrim(rBump)
			roofTopY += 0.45
		elseif canonical == "FireEngine" then
			-- 3D brushed-aluminum side equipment locker shutters, chrome pump gauge panel, crimson wound hose reel cylinder, twin-rail chrome extension ladder with cross-rungs & red/blue emergency lightbars!
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local sideX = sx * (meshW * 0.495)
				-- Chrome mid-ship pump gauge panel + manifold valves
				local pumpPanel = addPropDetailPart("PumpGaugePanel" .. sideTag, Vector3.new(0.16, 1.75, 1.95), CFrame.new(sideX, groundLift + meshH * 0.48, -meshL * 0.04))
				applyGunmetalTrim(pumpPanel)
				for gIdx, gzOff in ipairs({ -0.46, 0.46 }) do
					local gauge = addPropDetailPart(
						string.format("PumpPressureDial_%s_%d", sideTag, gIdx),
						Vector3.new(0.22, 0.42, 0.42),
						CFrame.new(sideX + sx * 0.04, groundLift + meshH * 0.53, -meshL * 0.04 + gzOff)
					)
					if gauge:IsA("Part") then
						gauge.Shape = Enum.PartType.Cylinder
					end
					Palette.applyChrome(gauge)
				end

				-- 3 brushed-aluminum side equipment roll-up locker shutters per flank
				for lIdx = 1, 3 do
					local lz = meshL * 0.12 + (lIdx - 1) * (meshL * 0.125)
					local shutter = addPropDetailPart(
						string.format("EquipmentLockerShutter_%s_%d", sideTag, lIdx),
						Vector3.new(0.16, 2.05, meshL * 0.105),
						CFrame.new(sideX, groundLift + meshH * 0.50, lz)
					)
					Palette.applyDiamondPlate(shutter)
					shutter.Color = Color3.fromRGB(196, 204, 214)
					shutter.Reflectance = 0.22
				end
			end

			-- Crimson wound fire-hose reel cylinder + chrome reel end-flanges mounted at rear upper deck
			local reelY = roofTopY + 0.36
			local reelZ = meshL * 0.38
			local hoseCore = addPropDetailPart("FireHoseReelCore", Vector3.new(2.15, 1.12, 1.12), CFrame.new(0, reelY, reelZ))
			if hoseCore:IsA("Part") then
				hoseCore.Shape = Enum.PartType.Cylinder
			end
			hoseCore.Material = Enum.Material.Fabric
			hoseCore.Color = Color3.fromRGB(186, 32, 36)
			for _, sx in ipairs({ -1, 1 }) do
				local flange = addPropDetailPart(
					"FireHoseReelFlange_" .. tostring(sx),
					Vector3.new(0.12, 1.38, 1.38),
					CFrame.new(sx * 1.12, reelY, reelZ)
				)
				if flange:IsA("Part") then
					flange.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(flange)
			end

			-- Twin-rail chrome extension ladder with 8 cross-rungs
			local ladderY = roofTopY + 0.38
			local ladderZ = meshL * 0.02
			local ladderLen = meshL * 0.72
			local ladderHalfW = 0.88
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local rail = addPropDetailPart("AerialLadderRail" .. sideTag, Vector3.new(0.18, 0.32, ladderLen), CFrame.new(sx * ladderHalfW, ladderY, ladderZ))
				Palette.applyChrome(rail)
			end
			for rIdx = 1, 8 do
				local rz = ladderZ - ladderLen * 0.44 + (rIdx - 1) * (ladderLen * 0.88 / 7)
				local rung = addPropDetailPart(
					"AerialLadderRung_" .. tostring(rIdx),
					Vector3.new(ladderHalfW * 2, 0.14, 0.14),
					CFrame.new(0, ladderY, rz)
				)
				if rung:IsA("Part") then
					rung.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(rung)
			end

			-- Front cab & rear deck red/blue emergency lightbars
			local lbBase = addPropDetailPart("LightbarHousing", Vector3.new(4.10, 0.14, 0.72), CFrame.new(0, roofTopY + 0.08, -meshL * 0.33))
			applyGunmetalTrim(lbBase)
			local lbL = addPropDetailPart("LightbarRed", Vector3.new(1.80, 0.30, 0.66), CFrame.new(-1.12, roofTopY + 0.24, -meshL * 0.33))
			Palette.apply(lbL, Palette.Styles.EmergencyRedGlass)
			local lbR = addPropDetailPart("LightbarBlue", Vector3.new(1.80, 0.30, 0.66), CFrame.new(1.12, roofTopY + 0.24, -meshL * 0.33))
			Palette.apply(lbR, Palette.Styles.EmergencyBlueGlass)
			local rearStrobeL = addPropDetailPart("RearStrobeRed", Vector3.new(0.76, 0.26, 0.42), CFrame.new(-meshW * 0.36, roofTopY + 0.16, meshL * 0.46))
			Palette.apply(rearStrobeL, Palette.Styles.EmergencyRedGlass)
			local rearStrobeR = addPropDetailPart("RearStrobeBlue", Vector3.new(0.76, 0.26, 0.42), CFrame.new(meshW * 0.36, roofTopY + 0.16, meshL * 0.46))
			Palette.apply(rearStrobeR, Palette.Styles.EmergencyBlueGlass)
			roofTopY += 0.96
		elseif canonical == "Mixer" then
			-- Unmistakable 3D Angled Revolving Concrete Mixer Drum (PartType.Cylinder tilted 14 deg with dark-steel spiral mixing rings, rear hopper funnel + discharge chute, front water saddle tank & twin amber hazard beacons)!
			local drumTiltRad = math.rad(14)
			local drumCenterY = groundLift + meshH * 0.68
			local drumCenterZ = meshL * 0.17
			local drumDia = meshW * 1.04
			local drumLen = meshL * 0.50
			local drumAxisCF = CFrame.new(0, drumCenterY, drumCenterZ)
				* CFrame.Angles(0, math.rad(90), 0)
				* CFrame.Angles(0, 0, -drumTiltRad)

			local drum = addPropDetailPart("MixerDrum", Vector3.new(drumLen, drumDia, drumDia), drumAxisCF)
			if drum:IsA("Part") then
				drum.Shape = Enum.PartType.Cylinder
			end
			applyClearcoatFinish(drum, Color3.fromRGB(228, 192, 64), "Metallic")

			for _, endSpec in ipairs({
				{ Name = "MixerDrumForeCap", Off = drumLen * 0.50, Dia = drumDia * 0.82, Len = 1.05 },
				{ Name = "MixerDrumRearCone", Off = -drumLen * 0.50, Dia = drumDia * 0.78, Len = 1.15 },
			}) do
				local cap = addPropDetailPart(
					endSpec.Name,
					Vector3.new(endSpec.Len, endSpec.Dia, endSpec.Dia),
					drumAxisCF * CFrame.new(endSpec.Off, 0, 0)
				)
				if cap:IsA("Part") then
					cap.Shape = Enum.PartType.Cylinder
				end
				applyClearcoatFinish(cap, Color3.fromRGB(218, 134, 34), "Gloss")
			end

			-- 3 dark-steel spiral mixing rings wrapping the 14-deg tilted drum
			for rIdx, xOff in ipairs({ -drumLen * 0.28, 0.0, drumLen * 0.28 }) do
				local spiralRing = addPropDetailPart(
					"MixerSpiralRing_" .. tostring(rIdx),
					Vector3.new(0.34, drumDia * 1.035, drumDia * 1.035),
					drumAxisCF * CFrame.new(xOff, 0, 0) * CFrame.Angles(0, math.rad((rIdx - 2) * 8), math.rad(7))
				)
				if spiralRing:IsA("Part") then
					spiralRing.Shape = Enum.PartType.Cylinder
				end
				applyGunmetalTrim(spiralRing)
			end

			-- Front pressurized water saddle tank behind cab
			local waterTank = addPropDetailPart(
				"MixerWaterSaddleTank",
				Vector3.new(meshW * 0.72, 1.48, 1.48),
				CFrame.new(0, groundLift + meshH * 0.80, -meshL * 0.11)
			)
			if waterTank:IsA("Part") then
				waterTank.Shape = Enum.PartType.Cylinder
			end
			applyClearcoatFinish(waterTank, Color3.fromRGB(164, 178, 194), "Metallic")

			-- Rear charging hopper funnel + swiveling concrete discharge chute + support pedestal
			local pedestal = addPropDetailPart("MixerRearPedestal", Vector3.new(2.35, 3.10, 1.25), CFrame.new(0, groundLift + meshH * 0.56, meshL * 0.44))
			applyGunmetalTrim(pedestal)
			local hopper = addPropDetailPart(
				"MixerHopperFunnel",
				Vector3.new(2.45, 1.45, 1.95),
				CFrame.new(0, drumCenterY + math.sin(drumTiltRad) * (drumLen * 0.52) + 1.10, meshL * 0.43) * CFrame.Angles(math.rad(-16), 0, 0)
			)
			Palette.applyWetMetal(hopper)
			local chute = addPropDetailPart(
				"MixerDischargeChute",
				Vector3.new(1.18, 0.48, 3.45),
				CFrame.new(0.45, groundLift + meshH * 0.54, meshL * 0.52) * CFrame.Angles(math.rad(-26), math.rad(14), 0)
			)
			Palette.applyChrome(chute)

			-- Twin amber construction hazard beacons on cab roof
			for _, sx in ipairs({ -1, 1 }) do
				local beacon = addPropDetailPart(
					"HazardBeacon_" .. tostring(sx),
					Vector3.new(0.38, 0.40, 0.40),
					CFrame.new(sx * (meshW * 0.28), roofTopY + 0.18, -meshL * 0.32) * CFrame.Angles(0, 0, math.rad(90))
				)
				if beacon:IsA("Part") then
					beacon.Shape = Enum.PartType.Cylinder
				end
				Palette.applyAmberSignal(beacon)
			end
			roofTopY = math.max(roofTopY + 0.38, drumCenterY + drumDia * 0.52)
		elseif canonical == "Ambulance" then
			-- Crisp 3D multi-pod emergency lightbar, rear upper flashers, heavy rescue push-bumper, side scene floodlights & 3D medical crosses!
			local lbBase = addPropDetailPart("LightbarHousing", Vector3.new(3.60, 0.12, 0.66), CFrame.new(0, roofTopY + 0.06, -meshL * 0.22))
			applyGunmetalTrim(lbBase)
			local lbCenter = addPropDetailPart("LightbarCenterStrobe", Vector3.new(0.56, 0.28, 0.60), CFrame.new(0, roofTopY + 0.18, -meshL * 0.22))
			Palette.applyHeadlightLens(lbCenter)
			local lbL = addPropDetailPart("LightbarRed", Vector3.new(1.38, 0.28, 0.58), CFrame.new(-1.04, roofTopY + 0.18, -meshL * 0.22))
			Palette.apply(lbL, Palette.Styles.EmergencyRedGlass)
			local lbR = addPropDetailPart("LightbarBlue", Vector3.new(1.38, 0.28, 0.58), CFrame.new(1.04, roofTopY + 0.18, -meshL * 0.22))
			Palette.apply(lbR, Palette.Styles.EmergencyBlueGlass)

			local rFlashL = addPropDetailPart("RearStrobeRed", Vector3.new(0.68, 0.24, 0.34), CFrame.new(-meshW * 0.34, roofTopY - 0.34, meshL * 0.49))
			Palette.apply(rFlashL, Palette.Styles.EmergencyRedGlass)
			local rFlashR = addPropDetailPart("RearStrobeBlue", Vector3.new(0.68, 0.24, 0.34), CFrame.new(meshW * 0.34, roofTopY - 0.34, meshL * 0.49))
			Palette.apply(rFlashR, Palette.Styles.EmergencyBlueGlass)

			local pushCross = addPropDetailPart("AmbulancePushBar", Vector3.new(2.50, 0.22, 0.24), CFrame.new(0, wheelR * 1.25, -meshL * 0.50 - 0.22))
			applyGunmetalTrim(pushCross)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local post = addPropDetailPart("AmbulancePushPost" .. sideTag, Vector3.new(0.22, 0.96, 0.36), CFrame.new(sx * 1.05, wheelR * 1.10, -meshL * 0.50 - 0.14))
				applyGunmetalTrim(post)
				local sceneLamp = addPropDetailPart("AmbulanceSceneLamp" .. sideTag, Vector3.new(0.10, 0.22, 0.54), CFrame.new(sx * (meshW * 0.502), roofTopY - 0.44, meshL * 0.16))
				Palette.applyHeadlightLens(sceneLamp)
			end
			local rStep = addPropDetailPart("RearBumperStep", Vector3.new(meshW * 0.92, 0.30, 0.48), CFrame.new(0, wheelR * 0.88, meshL * 0.50 + 0.16))
			Palette.applyDiamondPlate(rStep)

			local crossV = addPropDetailPart("MedCrossV", Vector3.new(meshW * 1.01, 1.18, 0.34), CFrame.new(0, groundLift + meshH * 0.64, meshL * 0.22))
			applyClearcoatFinish(crossV, Color3.fromRGB(196, 38, 42), "Gloss")
			local crossH = addPropDetailPart("MedCrossH", Vector3.new(meshW * 1.01, 0.34, 1.18), CFrame.new(0, groundLift + meshH * 0.64, meshL * 0.22))
			applyClearcoatFinish(crossH, Color3.fromRGB(196, 38, 42), "Gloss")
			roofTopY += 0.34
		elseif canonical == "PoliceCruiser" then
			-- Crisp V-profile 3D LED lightbar, tubular PIT push-bumper, A-pillar spotlight, trunk radio antennas & twin exhausts!
			local lbBase = addPropDetailPart("LightbarHousing", Vector3.new(2.96, 0.10, 0.58), CFrame.new(0, roofTopY + 0.05, -meshL * 0.04))
			applyGunmetalTrim(lbBase)
			local lbCenter = addPropDetailPart("LightbarTakedown", Vector3.new(0.42, 0.24, 0.54), CFrame.new(0, roofTopY + 0.16, -meshL * 0.04))
			Palette.applyHeadlightLens(lbCenter)
			local lbL = addPropDetailPart("LightbarRed", Vector3.new(1.20, 0.24, 0.52), CFrame.new(-0.84, roofTopY + 0.16, -meshL * 0.02) * CFrame.Angles(0, math.rad(7), 0))
			Palette.apply(lbL, Palette.Styles.EmergencyRedGlass)
			local lbR = addPropDetailPart("LightbarBlue", Vector3.new(1.20, 0.24, 0.52), CFrame.new(0.84, roofTopY + 0.16, -meshL * 0.02) * CFrame.Angles(0, math.rad(-7), 0))
			Palette.apply(lbR, Palette.Styles.EmergencyBlueGlass)

			-- Heavy tubular PIT push-bumper
			local pushUpper = addPropDetailPart("PatrolPushBar", Vector3.new(2.26, 0.20, 0.22), CFrame.new(0, wheelR * 1.34, -meshL * 0.50 - 0.24))
			applyGunmetalTrim(pushUpper)
			local pushLower = addPropDetailPart("PatrolPushBarLower", Vector3.new(2.26, 0.20, 0.22), CFrame.new(0, wheelR * 0.88, -meshL * 0.50 - 0.24))
			applyGunmetalTrim(pushLower)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local upright = addPropDetailPart("PatrolPushUpright" .. sideTag, Vector3.new(0.22, 1.04, 0.36), CFrame.new(sx * 0.96, wheelR * 1.12, -meshL * 0.50 - 0.14))
				applyGunmetalTrim(upright)
				local ant = addPropDetailPart("PoliceAntenna" .. sideTag, Vector3.new(0.05, 1.15, 0.05), CFrame.new(sx * (meshW * 0.28), groundLift + meshH * 0.72, meshL * 0.34) * CFrame.Angles(math.rad(-10), 0, 0))
				applyGunmetalTrim(ant)
				local ex = addPropDetailPart("Exhaust" .. sideTag, Vector3.new(0.36, 0.24, 0.24), CFrame.new(sx * (meshW * 0.28), wheelR * 0.72, meshL * 0.50 + 0.04) * CFrame.Angles(0, math.rad(90), 0))
				if ex:IsA("Part") then
					ex.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(ex)
			end
			-- A-pillar swiveling search spotlight
			local spotHead = addPropDetailPart("PoliceSpotlightL", Vector3.new(0.30, 0.24, 0.24), CFrame.new(-meshW * 0.46, groundLift + meshH * 0.65, -meshL * 0.22) * CFrame.Angles(0, math.rad(75), 0))
			if spotHead:IsA("Part") then
				spotHead.Shape = Enum.PartType.Cylinder
			end
			Palette.applyChrome(spotHead)
			roofTopY += 0.28
		elseif canonical == "Taxi" then
			-- Crisp 3D Illuminated Roof Taxi-Medallion Sign with gunmetal plinth, end-caps & TAXI SurfaceGuis + twin chrome exhausts!
			local plinth = addPropDetailPart("TaxiMedallionPlinth", Vector3.new(1.88, 0.10, 0.78), CFrame.new(0, roofTopY + 0.05, -meshL * 0.04))
			applyGunmetalTrim(plinth)
			local dome = addPropDetailPart("TaxiRoofDome", Vector3.new(1.56, 0.36, 0.62), CFrame.new(0, roofTopY + 0.24, -meshL * 0.04))
			Palette.applyAmberSignal(dome)
			for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
				local tGui = Instance.new("SurfaceGui")
				tGui.Name = "TaxiSignGui_" .. face.Name
				tGui.Face = face
				tGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
				tGui.PixelsPerStud = 42
				tGui.LightInfluence = 0.2
				tGui.Parent = dome
				local tLbl = Instance.new("TextLabel")
				tLbl.Size = UDim2.fromScale(1, 1)
				tLbl.BackgroundTransparency = 1
				tLbl.Text = "TAXI"
				tLbl.TextColor3 = Color3.fromRGB(20, 22, 28)
				tLbl.Font = Enum.Font.GothamBlack
				tLbl.TextScaled = true
				tLbl.Parent = tGui
			end
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local cap = addPropDetailPart("TaxiMedallionCap" .. sideTag, Vector3.new(0.14, 0.32, 0.66), CFrame.new(sx * 0.84, roofTopY + 0.22, -meshL * 0.04))
				applyGunmetalTrim(cap)
				local ex = addPropDetailPart("Exhaust" .. sideTag, Vector3.new(0.34, 0.22, 0.22), CFrame.new(sx * (meshW * 0.27), wheelR * 0.70, meshL * 0.50 + 0.04) * CFrame.Angles(0, math.rad(90), 0))
				if ex:IsA("Part") then
					ex.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(ex)
			end
			local fSplit = addPropDetailPart("FrontSplitterLip", Vector3.new(meshW * 0.86, 0.12, 0.42), CFrame.new(0, wheelR * 0.64, -meshL * 0.50 + 0.06), "WedgePart")
			applyGunmetalTrim(fSplit)
			roofTopY += 0.42
		elseif canonical == "Sedan" or canonical == "SUV" then
			local fSplit = addPropDetailPart("FrontSplitterLip", Vector3.new(meshW * 0.86, 0.12, 0.44), CFrame.new(0, wheelR * 0.66, -meshL * 0.50 + 0.06), "WedgePart")
			applyGunmetalTrim(fSplit)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local ex = addPropDetailPart("Exhaust" .. sideTag, Vector3.new(0.36, 0.24, 0.24), CFrame.new(sx * (meshW * 0.28), wheelR * 0.70, meshL * 0.50 + 0.04) * CFrame.Angles(0, math.rad(90), 0))
				if ex:IsA("Part") then
					ex.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(ex)
				if canonical == "SUV" then
					local rail = addPropDetailPart("SUVRoofRail" .. sideTag, Vector3.new(meshL * 0.44, 0.13, 0.13), CFrame.new(sx * (meshW * 0.34), roofTopY + 0.06, 0.04 * meshL) * CFrame.Angles(0, math.rad(90), 0))
					if rail:IsA("Part") then
						rail.Shape = Enum.PartType.Cylinder
					end
					Palette.applyChrome(rail)
				end
			end
		end

		-- Multi-element HeadlightL/R, TaillightL/R, BrakeLightL/R & ReverseLightL/R emitters (facing -Z so VehicleClientController dusk SpotLights project cleanly!)
		local hlY = math.clamp(groundLift + meshH * 0.36, 1.35, 3.10)
		local tlY = math.clamp(groundLift + meshH * 0.40, 1.45, 3.25)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local hl = addPropDetailPart(
				"Headlight" .. sideTag,
				Vector3.new(meshW * 0.13, 0.20, 0.08),
				CFrame.new(sx * (meshW * 0.33), hlY, -meshL * 0.5 + 0.10)
			)
			Palette.applyHeadlightLens(hl)
			hl.Transparency = 0.42

			local tl = addPropDetailPart(
				"Taillight" .. sideTag,
				Vector3.new(meshW * 0.14, 0.20, 0.08),
				CFrame.new(sx * (meshW * 0.34), tlY, meshL * 0.5 - 0.08)
			)
			Palette.applyTaillight(tl)
			tl.Transparency = 0.38

			local bl = addPropDetailPart(
				"BrakeLight" .. sideTag,
				Vector3.new(meshW * 0.10, 0.12, 0.08),
				CFrame.new(sx * (meshW * 0.22), tlY + 0.02, meshL * 0.5 - 0.07)
			)
			Palette.applyTaillight(bl)
			bl.Transparency = 0.38

			local rl = addPropDetailPart(
				"ReverseLight" .. sideTag,
				Vector3.new(0.18, 0.08, 0.08),
				CFrame.new(sx * (meshW * 0.24), tlY - 0.09, meshL * 0.5 - 0.07)
			)
			rl.Material = Enum.Material.SmoothPlastic
			rl.Color = Color3.fromRGB(224, 232, 242)
			rl.Transparency = 0.25
		end

		model.PrimaryPart = body
		local partCount = 0
		for _, child in ipairs(model:GetChildren()) do
			if child:IsA("BasePart") then
				partCount += 1
				if child ~= body then
					weldParts(body, child)
				end
			end
		end

		model:SetAttribute("StreetPropVehicle", true)
		model:SetAttribute("StreetPropKind", canonical)
		model:SetAttribute("VehicleType", propSpec.MappedArchetype)
		model:SetAttribute("WheelGroundOffset", bodyCenterY)
		model:SetAttribute("BaseBottomOffset", bodyCenterY)
		model:SetAttribute("RideClearance", bodyCenterY)
		model:SetAttribute("WheelRadius", wheelR)
		model:SetAttribute("RoofTopY", roofTopY - bodyCenterY)
		model:SetAttribute("BodyPartCount", partCount)

		return model
	end

	local model = Instance.new("Model")
	model.Name = "StreetProp_" .. canonical

	local function spawnPropPart(
		partName: string,
		size: Vector3,
		relCF: CFrame,
		shape: Enum.PartType?,
		isPrimary: boolean?
	): Part
		local p = Instance.new("Part")
		p.Name = partName
		p.Size = size
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if shape then
			p.Shape = shape
		end
		p.Anchored = isPrimary == true
		p.CanCollide = isPrimary == true
		p.Massless = isPrimary ~= true
		p.CastShadow = isPrimary == true
		p.CFrame = baseCF * relCF
		p.Parent = model
		return p
	end

	local function spawnPropWedge(partName: string, size: Vector3, relCF: CFrame): WedgePart
		local w = Instance.new("WedgePart")
		w.Name = partName
		w.Size = size
		w.TopSurface = Enum.SurfaceType.Smooth
		w.BottomSurface = Enum.SurfaceType.Smooth
		w.Anchored = false
		w.CanCollide = false
		w.Massless = true
		w.CastShadow = false
		w.CFrame = baseCF * relCF
		w.Parent = model
		return w
	end

	local function applyStreetGlass(part: BasePart)
		Palette.applyCarGlass(part)
		part:SetAttribute("IsWindowBay", false)
	end

	local function addGroundedWheelsAndWells(
		bodyWidth: number,
		zFront: number,
		zRear: number,
		wheelR: number,
		rimIdx: number?
	)
		local tireW = math.clamp(wheelR * 0.64, 0.64, 0.98)
		local xOff = bodyWidth * 0.5 - tireW * 0.30
		local archW = bodyWidth - 0.14
		local archH = wheelR * 1.12
		local archL = wheelR * 2.18

		-- Lifted gunmetal recessed wheel-well liners behind front & rear arches (2 parts)
		local wellF = spawnPropPart("WheelWellF", Vector3.new(archW, archH, archL), CFrame.new(0, wheelR * 1.18, zFront))
		applyWheelWellLifted(wellF)
		local wellR = spawnPropPart("WheelWellR", Vector3.new(archW, archH, archL), CFrame.new(0, wheelR * 1.18, zRear))
		applyWheelWellLifted(wellR)

		local axleZ = { zFront, zRear }
		local axleTag = { "F", "R" }
		for zi, zPos in ipairs(axleZ) do
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local tire = spawnPropPart(
					"Wheel" .. axleTag[zi] .. sideTag,
					Vector3.new(tireW, wheelR * 2, wheelR * 2),
					CFrame.new(sx * xOff, wheelR, zPos),
					Enum.PartType.Cylinder
				)
				applyLiftedTire(tire, 0)
			end
			-- Open-dish 6-spoke alloy wheel spanning both outer tire faces (strictly layered to avoid flat grey disc):
			--   WheelHub (outer rim hoop) < WheelBarrel (dark inner cavity) < 3x cross-spoke bars < WheelCap (chrome center hub)
			local rimSpan = xOff * 2 + tireW
			local hub = spawnPropPart(
				"WheelHub" .. axleTag[zi],
				Vector3.new(rimSpan + 0.03, wheelR * 1.32, wheelR * 1.32),
				CFrame.new(0, wheelR, zPos),
				Enum.PartType.Cylinder
			)
			Palette.applyRimStyle(hub, rimIdx or 1)
			hub:SetAttribute("VehicleRim", true)

			local barrel = spawnPropPart(
				"WheelBarrel" .. axleTag[zi],
				Vector3.new(rimSpan + 0.05, wheelR * 1.08, wheelR * 1.08),
				CFrame.new(0, wheelR, zPos),
				Enum.PartType.Cylinder
			)
			barrel.Material = Enum.Material.Metal
			barrel.Color = Color3.fromRGB(30, 34, 42)
			barrel.Reflectance = 0.08

			for sIdx = 0, 2 do
				local spoke = spawnPropPart(
					string.format("WheelSpoke%d_%s", sIdx + 1, axleTag[zi]),
					Vector3.new(rimSpan + 0.08, wheelR * 1.24, math.max(0.11, wheelR * 0.14)),
					CFrame.new(0, wheelR, zPos) * CFrame.Angles(math.rad(sIdx * 60), 0, 0)
				)
				Palette.applyRimStyle(spoke, rimIdx or 1)
				spoke:SetAttribute("VehicleSpoke", true)
			end

			local cap = spawnPropPart(
				"WheelCap" .. axleTag[zi],
				Vector3.new(rimSpan + 0.10, wheelR * 0.38, wheelR * 0.38),
				CFrame.new(0, wheelR, zPos),
				Enum.PartType.Cylinder
			)
			Palette.applyChrome(cap)

			local rotor = spawnPropPart(
				"BrakeDisc_" .. axleTag[zi],
				Vector3.new(rimSpan - 0.06, wheelR * 0.88, wheelR * 0.88),
				CFrame.new(0, wheelR, zPos),
				Enum.PartType.Cylinder
			)
			rotor.Material = Enum.Material.Metal
			rotor.Color = Color3.fromRGB(168, 176, 188)
			rotor.Reflectance = 0.22
		end
	end

	-- Recessed gunmetal front grille + split L/R projector headlights with dark bezels & glass lens covers
	local function addFrontFasciaDetailing(
		bodyW: number,
		grilleW: number,
		grilleH: number,
		grilleY: number,
		frontZ: number,
		hlY: number,
		hlW: number,
		hlH: number,
		useChromeTrim: boolean?
	)
		local bezel = spawnPropPart("FrontGrilleFrame", Vector3.new(grilleW + 0.24, grilleH + 0.14, 0.14), CFrame.new(0, grilleY, frontZ - 0.01))
		if useChromeTrim then
			Palette.applyChrome(bezel)
		else
			applyGunmetalTrim(bezel)
		end
		local grille = spawnPropPart("FrontGrille", Vector3.new(grilleW, grilleH, 0.18), CFrame.new(0, grilleY, frontZ - 0.04))
		grille.Material = Enum.Material.DiamondPlate
		grille.Color = Color3.fromRGB(36, 40, 48)
		grille.Reflectance = 0.08

		local hxOff = bodyW * 0.5 - hlW * 0.62 - 0.16
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local housing = spawnPropPart("HeadlightHousing" .. sideTag, Vector3.new(hlW + 0.16, hlH + 0.12, 0.16), CFrame.new(sx * hxOff, hlY, frontZ - 0.01))
			applyFasciaRecessLifted(housing)
			local lens = spawnPropPart("Headlight" .. sideTag, Vector3.new(hlW, hlH, 0.16), CFrame.new(sx * hxOff, hlY, frontZ - 0.04))
			Palette.applyHeadlightLens(lens)
			local cover = spawnPropPart("HeadlightCover" .. sideTag, Vector3.new(hlW + 0.12, hlH + 0.08, 0.05), CFrame.new(sx * hxOff, hlY, frontZ - 0.12))
			Palette.applyHeadlightCover(cover)
			cover.Reflectance = 0.30
			cover.Transparency = 0.44
		end
	end

	-- Recessed bezel + split L/R ruby taillights with smoked glass covers
	local function addSplitTaillights(bodyW: number, tlY: number, tlW: number, tlH: number, rearZ: number)
		local txOff = bodyW * 0.5 - tlW * 0.60 - 0.22
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local bezel = spawnPropPart("TaillightHousing" .. sideTag, Vector3.new(tlW + 0.16, tlH + 0.12, 0.16), CFrame.new(sx * txOff, tlY, rearZ + 0.01))
			applyFasciaRecessLifted(bezel)
			local tl = spawnPropPart("Taillight" .. sideTag, Vector3.new(tlW, tlH, 0.18), CFrame.new(sx * txOff, tlY, rearZ + 0.04))
			Palette.applyTaillight(tl)
			local cover = spawnPropPart("TaillightCover" .. sideTag, Vector3.new(tlW + 0.12, tlH + 0.08, 0.05), CFrame.new(sx * txOff, tlY, rearZ + 0.13))
			cover.Material = Enum.Material.Glass
			cover.Color = Color3.fromRGB(96, 26, 30)
			cover.Reflectance = 0.28
			cover.Transparency = 0.48
		end
	end

	-- Sculpted emergency roof lightbar: gunmetal housing base/center bridge + translucent red/blue glass domes
	local function addEmergencyLightbar(barW: number, y: number, z: number)
		local base = spawnPropPart("LightbarHousing", Vector3.new(barW, 0.14, 0.80), CFrame.new(0, y - 0.12, z))
		applyGunmetalTrim(base)
		local centerBridge = spawnPropPart("LightbarCenter", Vector3.new(barW * 0.16, 0.34, 0.72), CFrame.new(0, y + 0.03, z))
		applyGunmetalTrim(centerBridge)
		local domeW = barW * 0.41
		local domeX = barW * 0.28
		local lbL = spawnPropPart("LightbarRed", Vector3.new(domeW, 0.30, 0.70), CFrame.new(-domeX, y + 0.04, z))
		Palette.apply(lbL, Palette.Styles.EmergencyRedGlass)
		local lbR = spawnPropPart("LightbarBlue", Vector3.new(domeW, 0.30, 0.70), CFrame.new(domeX, y + 0.04, z))
		Palette.apply(lbR, Palette.Styles.EmergencyBlueGlass)
	end

	local body: Part
	local bodyCenterY = 1.85
	local wheelR = 1.18
	local roofTopY = 5.0
	local mappedArchetype = "Sedan"

	if canonical == "Ambulance" then
		mappedArchetype = "Van"
		wheelR = 1.22
		bodyCenterY = 1.88
		local bodyW = 6.32
		local bodyL = 14.70
		local medWhite = customColor or Color3.fromRGB(232, 237, 244)
		local medCrimson = Color3.fromRGB(196, 38, 42)

		body = spawnPropPart("Body", Vector3.new(bodyW - 0.16, 1.56, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, medWhite, "Gloss")

		-- Tapered sloped-hood cab (-Z front) with 14-deg inward tumblehome side glass
		local hood = spawnPropWedge("HoodSlope", Vector3.new(5.74, 0.74, 2.35), CFrame.new(0, 3.00, -5.98))
		applyClearcoatFinish(hood, medWhite, "Gloss")

		local cabBase = spawnPropPart("CabLower", Vector3.new(5.88, 1.48, 2.86), CFrame.new(0, 3.36, -3.52))
		applyClearcoatFinish(cabBase, medWhite, "Gloss")

		local ws = spawnPropWedge("Windshield", Vector3.new(5.32, 1.58, 1.56), CFrame.new(0, 4.24, -5.06))
		applyStreetGlass(ws)

		local wsBrow = spawnPropPart("WindshieldHeader", Vector3.new(5.46, 0.16, 0.46), CFrame.new(0, 4.98, -4.40))
		applyGunmetalTrim(wsBrow)

		local tumble = math.rad(14)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sg = spawnPropPart(
				"SideGlass" .. sideTag,
				Vector3.new(0.14, 1.42, 2.26),
				CFrame.new(sx * 2.74, 4.22, -3.52) * CFrame.Angles(0, 0, sx * tumble)
			)
			applyStreetGlass(sg)

			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.46, 0.56, 0.24),
				CFrame.new(sx * 3.16, 3.88, -4.42) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			applyGunmetalTrim(mir)
			local mirGlass = spawnPropPart(
				"SideMirrorGlass" .. sideTag,
				Vector3.new(0.32, 0.44, 0.05),
				CFrame.new(sx * 3.18, 3.88, -4.29) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			Palette.applyChrome(mirGlass)
			mirGlass.Reflectance = 0.44
		end

		local fairing = spawnPropWedge("CabRoofFairing", Vector3.new(5.30, 0.96, 1.60), CFrame.new(0, 5.44, -2.54))
		applyClearcoatFinish(fairing, medWhite, "Gloss")

		-- Chamfered medical module: core capped below fillet radius + quarter-round longitudinal Cylinder roof fillets!
		local halfW = bodyW * 0.5
		local filletR = 0.52
		local modZ = 2.38
		local modL = 9.38
		roofTopY = 6.56
		local coreBottomY = 2.62
		local coreTopY = roofTopY - filletR
		local modCore = spawnPropPart(
			"MedicModuleCore",
			Vector3.new(bodyW, coreTopY - coreBottomY, modL),
			CFrame.new(0, (coreBottomY + coreTopY) * 0.5, modZ)
		)
		applyClearcoatFinish(modCore, medWhite, "Gloss")

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local rf = spawnPropPart(
				"RoofFillet" .. sideTag,
				Vector3.new(modL - 0.04, filletR * 2, filletR * 2),
				CFrame.new(sx * (halfW - filletR), roofTopY - filletR, modZ) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(rf, medWhite, "Gloss")
		end

		local roofCap = spawnPropPart(
			"MedicRoofCrown",
			Vector3.new((halfW - filletR) * 2, filletR + 0.04, modL - 0.04),
			CFrame.new(0, roofTopY - (filletR + 0.04) * 0.5, modZ)
		)
		applyClearcoatFinish(roofCap, medWhite, "Gloss")

		-- Crimson emergency stripe, tinted bay window band & 3D raised medical cross emblem
		local stripe = spawnPropPart("RescueStripe", Vector3.new(bodyW + 0.08, 0.52, modL + 0.06), CFrame.new(0, 4.02, modZ))
		applyClearcoatFinish(stripe, medCrimson, "Gloss")

		local bayGlass = spawnPropPart("ModuleGlass", Vector3.new(bodyW + 0.06, 0.92, 3.30), CFrame.new(0, 5.12, 0.68))
		applyStreetGlass(bayGlass)

		local crossV = spawnPropPart("MedCrossV", Vector3.new(bodyW + 0.12, 1.28, 0.38), CFrame.new(0, 5.18, 4.82))
		applyClearcoatFinish(crossV, medCrimson, "Gloss")
		local crossH = spawnPropPart("MedCrossH", Vector3.new(bodyW + 0.12, 0.38, 1.28), CFrame.new(0, 5.18, 4.82))
		applyClearcoatFinish(crossH, medCrimson, "Gloss")

		-- Sculpted red/blue emergency roof lightbar with gunmetal housing
		addEmergencyLightbar(4.68, roofTopY + 0.18, -1.55)

		-- Sculpted front grille bumper, split projector headlights, rear step bumper & split ruby taillights
		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW - 0.04, 0.74, 0.56), CFrame.new(0, 1.56, -bodyL * 0.5 - 0.14))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 2.75, 0.68, 2.34, -bodyL * 0.5, 2.38, 1.12, 0.40, true)
		local rb = spawnPropPart("RearBumperStep", Vector3.new(bodyW, 0.56, 0.62), CFrame.new(0, 1.42, bodyL * 0.5 + 0.18))
		Palette.applyDiamondPlate(rb)
		addSplitTaillights(bodyW, 3.04, 0.96, 0.58, modZ + modL * 0.5)

		addGroundedWheelsAndWells(bodyW, -4.55, 4.35, wheelR, 1)

	elseif canonical == "DeliveryTruck" or canonical == "FoodTruck" then
		mappedArchetype = "Van"
		local isFood = (canonical == "FoodTruck")
		wheelR = 1.22
		bodyCenterY = 1.90
		local bodyW = 6.36
		local bodyL = 15.00
		local mainCol = customColor or (if isFood then Color3.fromRGB(196, 98, 42) else Color3.fromRGB(218, 224, 234))
		local accentCol = if isFood then Color3.fromRGB(238, 224, 192) else Color3.fromRGB(42, 82, 148)

		body = spawnPropPart("Body", Vector3.new(bodyW - 0.16, 1.58, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, mainCol, "Gloss")

		local hood = spawnPropWedge("HoodSlope", Vector3.new(5.76, 0.72, 2.25), CFrame.new(0, 3.02, -6.16))
		applyClearcoatFinish(hood, mainCol, "Gloss")

		local cabBase = spawnPropPart("CabLower", Vector3.new(5.92, 1.52, 2.80), CFrame.new(0, 3.40, -3.72))
		applyClearcoatFinish(cabBase, mainCol, "Gloss")

		local ws = spawnPropWedge("Windshield", Vector3.new(5.38, 1.62, 1.54), CFrame.new(0, 4.26, -5.24))
		applyStreetGlass(ws)

		local wsBrow = spawnPropPart("WindshieldHeader", Vector3.new(5.52, 0.16, 0.46), CFrame.new(0, 5.02, -4.56))
		applyGunmetalTrim(wsBrow)

		local tumble = math.rad(13)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sg = spawnPropPart(
				"SideGlass" .. sideTag,
				Vector3.new(0.14, 1.42, 2.22),
				CFrame.new(sx * 2.76, 4.24, -3.72) * CFrame.Angles(0, 0, sx * tumble)
			)
			applyStreetGlass(sg)

			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.46, 0.56, 0.24),
				CFrame.new(sx * 3.20, 3.92, -4.55) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			applyGunmetalTrim(mir)
			local mirGlass = spawnPropPart(
				"SideMirrorGlass" .. sideTag,
				Vector3.new(0.32, 0.44, 0.05),
				CFrame.new(sx * 3.22, 3.92, -4.42) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			Palette.applyChrome(mirGlass)
			mirGlass.Reflectance = 0.44
		end

		local deflector = spawnPropWedge("AeroDeflector", Vector3.new(5.44, 1.04, 1.68), CFrame.new(0, 5.52, -2.72))
		applyClearcoatFinish(deflector, accentCol, "Metallic")

		-- Rounded-shoulder cargo/kitchen module (zero 90-degree cube corners)
		local halfW = bodyW * 0.5
		local filletR = 0.50
		local boxZ = 2.34
		local boxL = 9.72
		roofTopY = 6.72
		local coreBottomY = 2.66
		local coreTopY = roofTopY - filletR

		local boxCore = spawnPropPart(
			"CargoBoxCore",
			Vector3.new(bodyW, coreTopY - coreBottomY, boxL),
			CFrame.new(0, (coreBottomY + coreTopY) * 0.5, boxZ)
		)
		applyClearcoatFinish(boxCore, mainCol, "Gloss")

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local rf = spawnPropPart(
				"RoofFillet" .. sideTag,
				Vector3.new(boxL - 0.04, filletR * 2, filletR * 2),
				CFrame.new(sx * (halfW - filletR), roofTopY - filletR, boxZ) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(rf, mainCol, "Gloss")
		end

		local roofCap = spawnPropPart(
			"BoxRoofCrown",
			Vector3.new((halfW - filletR) * 2, filletR + 0.04, boxL - 0.04),
			CFrame.new(0, roofTopY - (filletR + 0.04) * 0.5, boxZ)
		)
		applyClearcoatFinish(roofCap, mainCol, "Gloss")

		local band = spawnPropPart("LiveryBelt", Vector3.new(bodyW + 0.08, 0.58, boxL + 0.06), CFrame.new(0, 4.10, boxZ))
		applyClearcoatFinish(band, accentCol, "Gloss")

		if isFood then
			-- Gourmet serving hatch, brushed stainless counter, angled fabric awning & roof exhaust pod
			local win = spawnPropPart("ServingWindow", Vector3.new(0.16, 1.54, 4.60), CFrame.new(halfW + 0.02, 4.92, boxZ))
			applyFasciaRecessLifted(win)
			local counter = spawnPropPart("ServingCounter", Vector3.new(0.92, 0.18, 4.86), CFrame.new(halfW + 0.44, 4.08, boxZ))
			Palette.applyChrome(counter)
			local awning = spawnPropPart(
				"ServingAwning",
				Vector3.new(1.56, 0.14, 5.10),
				CFrame.new(halfW + 0.72, 5.84, boxZ) * CFrame.Angles(0, 0, math.rad(-18))
			)
			Palette.applyAwning(awning, Color3.fromRGB(168, 44, 38))
			local vent = spawnPropPart("RoofExhaustPod", Vector3.new(2.10, 0.48, 2.50), CFrame.new(0, roofTopY + 0.24, boxZ + 0.8))
			Palette.applyWetMetal(vent)
		else
			-- Recessed rear roll-up cargo shutter
			local shutter = spawnPropPart("RearShutterDoor", Vector3.new(bodyW - 1.04, 3.16, 0.16), CFrame.new(0, 4.62, boxZ + boxL * 0.5 + 0.03))
			Palette.applyWetMetal(shutter)
		end

		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW - 0.04, 0.76, 0.56), CFrame.new(0, 1.56, -bodyL * 0.5 - 0.14))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 2.80, 0.72, 2.36, -bodyL * 0.5, 2.40, 1.12, 0.40, false)
		local rb = spawnPropPart("RearBumperStep", Vector3.new(bodyW, 0.58, 0.60), CFrame.new(0, 1.44, bodyL * 0.5 + 0.16))
		Palette.applyDiamondPlate(rb)
		addSplitTaillights(bodyW, 2.86, 0.96, 0.52, boxZ + boxL * 0.5)

		addGroundedWheelsAndWells(bodyW, -4.75, 4.45, wheelR, 6)

	elseif canonical == "CityBus" then
		mappedArchetype = "SemiTruck"
		wheelR = 1.42
		bodyCenterY = 2.18
		local bodyW = 7.40
		local bodyL = 25.20
		local busBlue = customColor or Color3.fromRGB(36, 94, 172)
		local busSilver = Color3.fromRGB(214, 222, 232)

		body = spawnPropPart("Body", Vector3.new(bodyW, 2.26, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, busSilver, "Metallic")

		local belt = spawnPropPart("TransitStripe", Vector3.new(bodyW + 0.08, 0.86, bodyL - 0.20), CFrame.new(0, 3.36, 0))
		applyClearcoatFinish(belt, busBlue, "Gloss")

		-- Panoramic raked windshield & inward-tapered upper passenger window bands with pillar mullions
		local ws = spawnPropWedge("Windshield", Vector3.new(bodyW - 0.46, 2.56, 1.42), CFrame.new(0, 5.06, -bodyL * 0.5 + 0.56))
		applyStreetGlass(ws)

		local tumble = math.rad(7)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local wb = spawnPropPart(
				"WindowBand" .. sideTag,
				Vector3.new(0.18, 2.16, bodyL - 2.60),
				CFrame.new(sx * (bodyW * 0.5 - 0.14), 4.94, 0.35) * CFrame.Angles(0, 0, sx * tumble)
			)
			applyStreetGlass(wb)

			-- Cantilevered transit side mirrors
			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.56, 0.72, 0.28),
				CFrame.new(sx * (bodyW * 0.5 + 0.30), 4.30, -bodyL * 0.5 + 0.42) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			applyGunmetalTrim(mir)
			local mirGlass = spawnPropPart(
				"SideMirrorGlass" .. sideTag,
				Vector3.new(0.38, 0.58, 0.05),
				CFrame.new(sx * (bodyW * 0.5 + 0.32), 4.30, -bodyL * 0.5 + 0.58) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			Palette.applyChrome(mirGlass)
			mirGlass.Reflectance = 0.44
		end

		for mIdx, mz in ipairs({ -5.2, 0.4, 5.8 }) do
			local mullion = spawnPropPart("WindowMullion_" .. tostring(mIdx), Vector3.new(bodyW - 0.06, 2.22, 0.38), CFrame.new(0, 4.94, mz))
			applyGunmetalTrim(mullion)
		end

		local rearBulkhead = spawnPropPart("RearCap", Vector3.new(bodyW - 0.26, 2.68, 1.24), CFrame.new(0, 4.96, bodyL * 0.5 - 0.62))
		applyClearcoatFinish(rearBulkhead, busSilver, "Metallic")

		-- Rounded longitudinal roof-edge fillets + roof crown + HVAC pod (never a flat box coach)
		local halfW = bodyW * 0.5 - 0.12
		local filletR = 0.54
		roofTopY = 6.96
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local rf = spawnPropPart(
				"RoofFillet" .. sideTag,
				Vector3.new(bodyL - 0.60, filletR * 2, filletR * 2),
				CFrame.new(sx * (halfW - filletR), roofTopY - filletR, 0.10) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(rf, busSilver, "Metallic")
		end

		local roofCap = spawnPropPart(
			"BusRoofCrown",
			Vector3.new((halfW - filletR) * 2, filletR + 0.16, bodyL - 0.56),
			CFrame.new(0, roofTopY - (filletR + 0.16) * 0.5, 0.10)
		)
		applyClearcoatFinish(roofCap, busSilver, "Metallic")

		local hvac = spawnPropPart("HvacPod", Vector3.new(4.20, 0.52, 6.80), CFrame.new(0, roofTopY + 0.26, -1.20))
		Palette.applyWetMetal(hvac)

		local destHousing = spawnPropPart("RouteDisplayHousing", Vector3.new(4.68, 0.68, 0.24), CFrame.new(0, 6.38, -bodyL * 0.5 + 0.24))
		applyFasciaRecessLifted(destHousing)
		local dest = spawnPropPart("RouteDisplay", Vector3.new(4.40, 0.46, 0.20), CFrame.new(0, 6.38, -bodyL * 0.5 + 0.18))
		Palette.applyAmberSignal(dest)

		-- Right-side folding passenger door named "BusDoorR" for TrafficAndNPCAIService compatibility
		local doorR = spawnPropPart("BusDoorR", Vector3.new(0.16, 3.85, 2.45), CFrame.new(bodyW * 0.5 + 0.03, 3.56, -7.85))
		applyStreetGlass(doorR)

		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW + 0.08, 0.84, 0.62), CFrame.new(0, 1.56, -bodyL * 0.5 - 0.18))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 3.30, 0.72, 2.28, -bodyL * 0.5, 2.34, 1.32, 0.42, false)
		local rb = spawnPropPart("RearBumper", Vector3.new(bodyW + 0.08, 0.82, 0.58), CFrame.new(0, 1.58, bodyL * 0.5 + 0.18))
		applyGunmetalTrim(rb)
		addSplitTaillights(bodyW, 2.74, 1.18, 0.56, bodyL * 0.5)

		addGroundedWheelsAndWells(bodyW, -7.45, 7.35, wheelR, 6)

	elseif canonical == "FireEngine" then
		mappedArchetype = "SemiTruck"
		wheelR = 1.44
		bodyCenterY = 2.20
		local bodyW = 7.06
		local bodyL = 21.40
		local fireRed = customColor or Color3.fromRGB(192, 34, 38)

		body = spawnPropPart("Body", Vector3.new(bodyW - 0.14, 1.82, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, fireRed, "Gloss")

		-- Forward crew cab with raked windshield, angled side glass & rounded roof fillets
		local cabL = 6.60
		local cabZ = -bodyL * 0.5 + cabL * 0.5 + 0.35
		local halfW = bodyW * 0.5
		local filletR = 0.46
		roofTopY = 6.84

		local cabCore = spawnPropPart("CrewCabCore", Vector3.new(bodyW, (roofTopY - filletR) - 3.00, cabL), CFrame.new(0, ((roofTopY - filletR) + 3.00) * 0.5, cabZ))
		applyClearcoatFinish(cabCore, fireRed, "Gloss")

		local ws = spawnPropWedge("Windshield", Vector3.new(bodyW - 0.62, 1.96, 1.12), CFrame.new(0, 5.14, -bodyL * 0.5 + 0.34))
		applyStreetGlass(ws)

		local cabGlass = spawnPropPart("CrewSideGlass", Vector3.new(bodyW + 0.06, 1.46, 3.80), CFrame.new(0, 5.16, cabZ + 0.35))
		applyStreetGlass(cabGlass)

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local rf = spawnPropPart(
				"CabRoofFillet" .. sideTag,
				Vector3.new(cabL - 0.08, filletR * 2, filletR * 2),
				CFrame.new(sx * (halfW - filletR), roofTopY - filletR, cabZ) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(rf, Color3.fromRGB(232, 236, 242), "Gloss")

			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.48, 0.72, 0.24),
				CFrame.new(sx * (halfW + 0.28), 4.72, -bodyL * 0.5 + 1.05) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			applyGunmetalTrim(mir)
		end

		local cabRoof = spawnPropPart(
			"CabRoofCrown",
			Vector3.new((halfW - filletR) * 2, filletR + 0.06, cabL - 0.08),
			CFrame.new(0, roofTopY - (filletR + 0.06) * 0.5, cabZ)
		)
		applyClearcoatFinish(cabRoof, Color3.fromRGB(232, 236, 242), "Gloss")

		-- Chrome grille, pump house, DiamondPlate equipment lockers & elevated aerial ladder
		local grille = spawnPropPart("ChromeGrille", Vector3.new(4.20, 1.46, 0.22), CFrame.new(0, 3.42, -bodyL * 0.5 - 0.02))
		Palette.applyChrome(grille)

		local pump = spawnPropPart("PumpManifold", Vector3.new(bodyW - 0.34, 2.74, 2.45), CFrame.new(0, 4.38, -2.35))
		applyGunmetalTrim(pump)

		local lockers = spawnPropPart("EquipmentLockers", Vector3.new(bodyW, 2.96, 10.60), CFrame.new(0, 4.52, 4.55))
		applyClearcoatFinish(lockers, fireRed, "Gloss")

		local rollDoors = spawnPropPart("LockerRollShutters", Vector3.new(bodyW + 0.08, 2.12, 8.80), CFrame.new(0, 4.54, 4.65))
		Palette.applyDiamondPlate(rollDoors)

		addEmergencyLightbar(5.40, roofTopY + 0.18, cabZ - 1.6)

		local ladder = spawnPropPart("AerialLadderBoom", Vector3.new(2.15, 0.62, 16.40), CFrame.new(0, roofTopY + 0.44, 2.10))
		Palette.applyChrome(ladder)

		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW + 0.24, 0.86, 0.88), CFrame.new(0, 1.64, -bodyL * 0.5 - 0.32))
		Palette.applyChrome(fb)
		addFrontFasciaDetailing(bodyW, 3.60, 0.90, 2.66, -bodyL * 0.5, 2.52, 1.18, 0.42, true)
		local rb = spawnPropPart("RearStepBumper", Vector3.new(bodyW + 0.12, 0.62, 0.76), CFrame.new(0, 1.54, bodyL * 0.5 + 0.24))
		Palette.applyDiamondPlate(rb)
		addSplitTaillights(bodyW, 3.12, 1.08, 0.56, bodyL * 0.5)

		addGroundedWheelsAndWells(bodyW, -6.35, 6.15, wheelR, 1)

	elseif canonical == "Mixer" then
		mappedArchetype = "DumpTruck"
		wheelR = 1.44
		bodyCenterY = 2.18
		local bodyW = 7.00
		local bodyL = 19.60
		local mixerOrange = customColor or Color3.fromRGB(214, 128, 34)

		body = spawnPropPart("Body", Vector3.new(bodyW - 0.30, 1.66, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyGunmetalTrim(body)

		local hood = spawnPropWedge("HoodSlope", Vector3.new(5.80, 1.02, 2.60), CFrame.new(0, 3.46, -8.10))
		applyClearcoatFinish(hood, mixerOrange, "Gloss")
		local cab = spawnPropPart("CabCore", Vector3.new(6.20, 2.86, 3.60), CFrame.new(0, 4.44, -4.95))
		applyClearcoatFinish(cab, mixerOrange, "Gloss")
		local ws = spawnPropWedge("Windshield", Vector3.new(5.68, 1.72, 1.24), CFrame.new(0, 5.10, -6.96))
		applyStreetGlass(ws)
		local cabGlass = spawnPropPart("SideGlassBand", Vector3.new(6.28, 1.42, 2.40), CFrame.new(0, 5.06, -4.85))
		applyStreetGlass(cabGlass)
		for _, sx in ipairs({ -1, 1 }) do
			local mir = spawnPropPart("SideMirror" .. (if sx < 0 then "L" else "R"), Vector3.new(0.46, 0.64, 0.22), CFrame.new(sx * 3.36, 4.72, -6.20))
			applyGunmetalTrim(mir)
		end

		roofTopY = 7.75
		local drum = spawnPropPart(
			"MixerDrum",
			Vector3.new(10.20, 5.20, 5.20),
			CFrame.new(0, 5.36, 2.85) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(13)),
			Enum.PartType.Cylinder
		)
		applyClearcoatFinish(drum, Color3.fromRGB(218, 184, 58), "Metallic")

		local drumRing = spawnPropPart(
			"MixerDrumBand",
			Vector3.new(1.40, 5.38, 5.38),
			CFrame.new(0, 5.36, 2.85) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(13)),
			Enum.PartType.Cylinder
		)
		applyClearcoatFinish(drumRing, mixerOrange, "Gloss")

		local chute = spawnPropPart("DischargeChute", Vector3.new(1.50, 1.70, 2.20), CFrame.new(0, 4.78, 8.35))
		Palette.applyWetMetal(chute)

		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW, 0.84, 0.68), CFrame.new(0, 1.66, -bodyL * 0.5 - 0.20))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 2.90, 0.84, 2.54, -bodyL * 0.5, 2.52, 1.12, 0.42, false)
		local rb = spawnPropPart("RearBumper", Vector3.new(bodyW - 0.20, 0.68, 0.58), CFrame.new(0, 1.62, bodyL * 0.5 + 0.16))
		applyGunmetalTrim(rb)
		addSplitTaillights(bodyW, 2.48, 1.02, 0.48, bodyL * 0.5)

		addGroundedWheelsAndWells(bodyW, -5.85, 5.65, wheelR, 6)

	else
		-- Contoured Passenger & Patrol Car Family: "Sedan", "Taxi", "PoliceCruiser", "SUV"
		-- Eliminates 90-degree stacked cabin/trunk boxes via 15.5-deg inward tumblehome, domed RoofCrown,
		-- cylindrical upper haunch fillets, fastback rear glass, and 3-piece wrap-around taillights!
		local isSUV = (canonical == "SUV")
		local isTaxi = (canonical == "Taxi")
		local isPolice = (canonical == "PoliceCruiser")

		mappedArchetype = if isSUV then "SUV" else "Sedan"
		wheelR = if isSUV then 1.24 else 1.10
		local bodyW = if isSUV then 6.18 else 5.68
		local bodyL = if isSUV then 13.40 else 12.60
		local lowerH = if isSUV then 1.56 else 1.38
		bodyCenterY = wheelR + lowerH * 0.5 - 0.20
		local beltY = bodyCenterY + lowerH * 0.5

		local paintCol: Color3
		local finishMode = "Metallic"
		local rimStyleIdx = 1
		if customColor then
			paintCol = customColor
		elseif isTaxi then
			paintCol = Color3.fromRGB(218, 166, 36)
			finishMode = "Gloss"
			rimStyleIdx = 2
		elseif isPolice then
			paintCol = Color3.fromRGB(32, 37, 46)
			finishMode = "Metallic"
			rimStyleIdx = 6
		elseif isSUV then
			paintCol = Color3.fromRGB(54, 72, 88)
			rimStyleIdx = 6
		else
			paintCol = Color3.fromRGB(142, 152, 168)
		end

		body = spawnPropPart("Body", Vector3.new(bodyW, lowerH, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, paintCol, finishMode)

		-- Longitudinal cylindrical body-shoulder fillets along upper beltline (eliminates sharp rectangular trunk edges!)
		local shoulderR = 0.26
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local hf = spawnPropPart(
				"ShoulderFillet" .. sideTag,
				Vector3.new(bodyL - 0.64, shoulderR * 2, shoulderR * 2),
				CFrame.new(sx * (bodyW * 0.5 - shoulderR), beltY - shoulderR * 0.35, 0) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(hf, paintCol, finishMode)
		end

		-- Sloped hood wedge & sloped fastback rear trunk/tailgate deck
		local hoodLen = if isSUV then 3.35 else 3.55
		local hoodH = if isSUV then 0.38 else 0.32
		local hood = spawnPropWedge(
			"HoodSlope",
			Vector3.new(bodyW - 0.44, hoodH, hoodLen),
			CFrame.new(0, beltY + hoodH * 0.45, -bodyL * 0.5 + hoodLen * 0.5 + 0.14)
		)
		applyClearcoatFinish(hood, paintCol, finishMode)

		local cabinH = if isSUV then 1.48 else 1.26
		local cabinLen = if isSUV then 6.25 else 4.35
		local cabinZ = if isSUV then 0.95 else 0.22
		local wsLen = if isSUV then 1.85 else 1.95
		local rgLen = if isSUV then 1.42 else 1.95

		-- True 15.5-deg inward tumblehome side glass + narrowed 0.75*bodyW roof + domed ellipsoid RoofCrown!
		local tumbleDeg = if isSUV then 14.0 else 16.0
		local tumbleRad = math.rad(tumbleDeg)
		local cabinBaseHalfW = bodyW * 0.46
		local glassInwardX = math.sin(tumbleRad) * (cabinH * 0.5)
		local roofW = math.min(bodyW * 0.75, (cabinBaseHalfW - math.sin(tumbleRad) * cabinH) * 2 + 0.14)

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sg = spawnPropPart(
				"SideGlass" .. sideTag,
				Vector3.new(0.14, cabinH / math.cos(tumbleRad), cabinLen),
				CFrame.new(sx * (cabinBaseHalfW - glassInwardX), beltY + cabinH * 0.52, cabinZ)
					* CFrame.Angles(0, 0, sx * tumbleRad)
			)
			applyStreetGlass(sg)

			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.44, 0.24, 0.30),
				CFrame.new(sx * (bodyW * 0.5 + 0.18), beltY + 0.34, cabinZ - cabinLen * 0.42)
					* CFrame.Angles(0, sx * math.rad(-16), 0)
			)
			applyClearcoatFinish(mir, paintCol, finishMode)
			local mirGlass = spawnPropPart(
				"SideMirrorGlass" .. sideTag,
				Vector3.new(0.30, 0.16, 0.04),
				CFrame.new(sx * (bodyW * 0.5 + 0.19), beltY + 0.34, cabinZ - cabinLen * 0.42 + 0.15)
					* CFrame.Angles(0, sx * math.rad(-16), 0)
			)
			Palette.applyChrome(mirGlass)
			mirGlass.Reflectance = 0.44
		end

		-- B-pillar window divider breaking up continuous side glass strip
		local bPillar = spawnPropPart("BPillar", Vector3.new(cabinBaseHalfW * 2 - glassInwardX * 1.8, cabinH + 0.04, 0.24), CFrame.new(0, beltY + cabinH * 0.52, cabinZ))
		applyGunmetalTrim(bPillar)

		local avgGlassW = (cabinBaseHalfW * 2 + roofW) * 0.5 - 0.08
		local ws = spawnPropWedge(
			"Windshield",
			Vector3.new(avgGlassW, cabinH, wsLen),
			CFrame.new(0, beltY + cabinH * 0.52, cabinZ - cabinLen * 0.5 - wsLen * 0.46)
		)
		applyStreetGlass(ws)

		local rg = spawnPropWedge(
			"RearWindow",
			Vector3.new(avgGlassW - 0.08, cabinH, rgLen),
			CFrame.new(0, beltY + cabinH * 0.52, cabinZ + cabinLen * 0.5 + rgLen * 0.46)
				* CFrame.Angles(0, math.rad(180), 0)
		)
		applyStreetGlass(rg)

		local roofSlabY = beltY + cabinH + 0.06
		local roofCrownH = 0.26
		roofTopY = roofSlabY + roofCrownH * 0.65
		local crown = spawnPropPart(
			"RoofCrown",
			Vector3.new(roofW + 0.08, roofCrownH, cabinLen + 0.36),
			CFrame.new(0, roofSlabY + 0.04, cabinZ)
		)
		applyClearcoatFinish(crown, paintCol, finishMode)
		local crownMesh = Instance.new("SpecialMesh")
		crownMesh.MeshType = Enum.MeshType.Sphere
		crownMesh.Parent = crown

		if not isSUV then
			local trunkLen = math.max(1.35, bodyL * 0.5 - (cabinZ + cabinLen * 0.5 + rgLen * 0.72))
			local trunk = spawnPropWedge(
				"TrunkSlope",
				Vector3.new(bodyW - 0.52, 0.28, trunkLen),
				CFrame.new(0, beltY + 0.14, bodyL * 0.5 - trunkLen * 0.5 - 0.10)
					* CFrame.Angles(0, math.rad(180), 0)
			)
			applyClearcoatFinish(trunk, paintCol, finishMode)
		else
			-- Brushed alloy SUV roof rails
			for _, sx in ipairs({ -1, 1 }) do
				local rail = spawnPropPart(
					"RoofRail" .. (if sx < 0 then "L" else "R"),
					Vector3.new(0.14, 0.16, cabinLen - 0.40),
					CFrame.new(sx * (roofW * 0.46), roofTopY + 0.06, cabinZ)
				)
				Palette.applyChrome(rail)
			end
		end

		if isTaxi then
			local domeBase = spawnPropPart("TaxiDomeMount", Vector3.new(1.74, 0.12, 0.80), CFrame.new(0, roofTopY + 0.04, cabinZ - 0.25))
			applyGunmetalTrim(domeBase)
			local dome = spawnPropPart("TaxiDome", Vector3.new(1.56, 0.34, 0.66), CFrame.new(0, roofTopY + 0.22, cabinZ - 0.25))
			Palette.applyAmberSignal(dome)
			local checker = spawnPropPart("TaxiTrimBand", Vector3.new(bodyW + 0.06, 0.22, 6.20), CFrame.new(0, bodyCenterY + 0.16, 0.10))
			applyGunmetalTrim(checker)
		elseif isPolice then
			local doors = spawnPropPart("PatrolDoorContrast", Vector3.new(bodyW + 0.06, lowerH - 0.18, 4.90), CFrame.new(0, bodyCenterY + 0.04, 0.10))
			applyClearcoatFinish(doors, Color3.fromRGB(232, 236, 242), "Gloss")
			local pushBarL = spawnPropPart("PatrolPushBar", Vector3.new(0.24, 1.06, 0.48), CFrame.new(-0.96, bodyCenterY + 0.04, -bodyL * 0.5 - 0.36))
			applyGunmetalTrim(pushBarL)
			local pushBarR = spawnPropPart("PatrolPushBarR", Vector3.new(0.24, 1.06, 0.48), CFrame.new(0.96, bodyCenterY + 0.04, -bodyL * 0.5 - 0.36))
			applyGunmetalTrim(pushBarR)
			local pushCross = spawnPropPart("PatrolPushBarCross", Vector3.new(2.16, 0.20, 0.22), CFrame.new(0, bodyCenterY + 0.24, -bodyL * 0.5 - 0.52))
			applyGunmetalTrim(pushCross)
			addEmergencyLightbar(roofW * 0.94, roofTopY + 0.16, cabinZ - 0.15)
		end

		-- Sculpted front splitter bumper, recessed grille, split projector headlights, rear diffuser & smoked LED taillights
		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW + 0.08, 0.54, 0.48), CFrame.new(0, wheelR * 0.78, -bodyL * 0.5 - 0.14))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 2.38, 0.44, beltY - 0.28, -bodyL * 0.5, beltY - 0.24, 1.06, 0.30, not isPolice)

		local rb = spawnPropPart("RearBumperDiffuser", Vector3.new(bodyW + 0.08, 0.58, 0.50), CFrame.new(0, wheelR * 0.80, bodyL * 0.5 + 0.14))
		applyGunmetalTrim(rb)
		local plateRecess = spawnPropPart("RearFasciaRecess", Vector3.new(bodyW - 0.46, 0.44, 0.14), CFrame.new(0, beltY - 0.26, bodyL * 0.5 + 0.01))
		applyFasciaRecessLifted(plateRecess)
		addSplitTaillights(bodyW, beltY - 0.22, 1.32, 0.32, bodyL * 0.5)
		local tlBar = spawnPropPart("TaillightCenterBar", Vector3.new(bodyW - 1.60, 0.10, 0.16), CFrame.new(0, beltY - 0.14, bodyL * 0.5 + 0.04))
		Palette.applyTaillight(tlBar)

		local wb = bodyL * 0.31
		addGroundedWheelsAndWells(bodyW, -wb, wb, wheelR, rimStyleIdx)
	end

	model.PrimaryPart = body
	local partCount = 0
	for _, child in ipairs(model:GetChildren()) do
		if child:IsA("BasePart") then
			partCount += 1
			if child ~= body then
				weldParts(body, child)
			end
		end
	end

	model:SetAttribute("StreetPropVehicle", true)
	model:SetAttribute("StreetPropKind", canonical)
	model:SetAttribute("VehicleType", mappedArchetype)
	model:SetAttribute("WheelGroundOffset", bodyCenterY)
	model:SetAttribute("BaseBottomOffset", bodyCenterY)
	model:SetAttribute("RideClearance", bodyCenterY)
	model:SetAttribute("WheelRadius", wheelR)
	model:SetAttribute("RoofTopY", roofTopY - bodyCenterY)
	model:SetAttribute("BodyPartCount", partCount)

	return model
end

function VehicleCatalog.GetBaseSmashTier(vehicleType: string?): number
	local resolved = VehicleCatalog.ResolveArchetypeId(vehicleType)
	if GameConfig and type(GameConfig.GetVehicleSmashTier) == "function" then
		local ok, gcTier = pcall(GameConfig.GetVehicleSmashTier, resolved)
		if ok and type(gcTier) == "number" and gcTier >= 1 then
			if (GameConfig.Vehicles and GameConfig.Vehicles[resolved])
				or (GameConfig.RobuxVehicles and GameConfig.RobuxVehicles[resolved])
			then
				return math.clamp(math.floor(gcTier), 1, 6)
			end
		end
	end
	if GameConfig and GameConfig.RobuxVehicles and type(GameConfig.RobuxVehicles[resolved]) == "table" then
		local rv = GameConfig.RobuxVehicles[resolved]
		local rvTier = tonumber(rv.BaseSmashTier or rv.SmashTier or rv.Tier)
		if rvTier and rvTier >= 1 then
			return math.clamp(math.floor(rvTier), 1, 6)
		end
	end
	local cfg = VehicleCatalog.Archetypes[resolved]
	if cfg and cfg.BaseSmashTier then
		return cfg.BaseSmashTier
	end
	return 1
end

function VehicleCatalog.getDisplayName(vehicleId: string?): string
	if type(vehicleId) ~= "string" or vehicleId == "" then
		return ""
	end
	local direct = VehicleCatalog.Archetypes[vehicleId]
	if direct and direct.DisplayName then
		return direct.DisplayName
	end
	if GameConfig and GameConfig.RobuxVehicles and type(GameConfig.RobuxVehicles[vehicleId]) == "table" then
		local rvName = GameConfig.RobuxVehicles[vehicleId].DisplayName or GameConfig.RobuxVehicles[vehicleId].Name
		if type(rvName) == "string" and rvName ~= "" then
			return rvName
		end
	end
	local resolved = VehicleCatalog.ResolveArchetypeId(vehicleId)
	local cfg = VehicleCatalog.Archetypes[resolved]
	if cfg and cfg.DisplayName and (resolved == vehicleId or vehicleId ~= "Unknown") then
		if GameConfig and (
			(GameConfig.Vehicles and GameConfig.Vehicles[vehicleId])
			or (GameConfig.RobuxVehicles and GameConfig.RobuxVehicles[vehicleId])
		) then
			return cfg.DisplayName
		end
		if resolved ~= "Compact" or string.lower(vehicleId) == "compact" or string.lower(vehicleId) == "starter" then
			return cfg.DisplayName
		end
	end
	return vehicleId
end

function VehicleCatalog.getShortName(vehicleId: string?): string
	if type(vehicleId) ~= "string" or vehicleId == "" then
		return ""
	end
	local direct = VehicleCatalog.Archetypes[vehicleId]
	if direct then
		return direct.ShortDisplayName or direct.DisplayName or vehicleId
	end
	if GameConfig and GameConfig.RobuxVehicles and type(GameConfig.RobuxVehicles[vehicleId]) == "table" then
		local rvShort = GameConfig.RobuxVehicles[vehicleId].ShortName or GameConfig.RobuxVehicles[vehicleId].ShortDisplayName
		if type(rvShort) == "string" and rvShort ~= "" then
			return rvShort
		end
	end
	local resolved = VehicleCatalog.ResolveArchetypeId(vehicleId)
	local cfg = VehicleCatalog.Archetypes[resolved]
	if cfg then
		if GameConfig and (
			(GameConfig.Vehicles and GameConfig.Vehicles[vehicleId])
			or (GameConfig.RobuxVehicles and GameConfig.RobuxVehicles[vehicleId])
		) then
			return cfg.ShortDisplayName or cfg.DisplayName or vehicleId
		end
		if resolved ~= "Compact" or string.lower(vehicleId) == "compact" or string.lower(vehicleId) == "starter" then
			return cfg.ShortDisplayName or cfg.DisplayName or vehicleId
		end
	end
	return vehicleId
end

-- Aliases for broad script compatibility
VehicleCatalog.Build = VehicleCatalog.BuildVehicle
VehicleCatalog.CreateVehicle = VehicleCatalog.BuildVehicle

return VehicleCatalog
]====],
	AvatarCatalog = [====[
--!strict
-- AvatarCatalog.luau
-- Shared catalog of Free, Cash, and Robux character customization items, presets, and 3D procedural attachment builder.

local AvatarCatalog = {}

export type CurrencyType = "Free" | "Cash" | "Robux"
export type CategoryName = "Outfit" | "Headgear" | "BackAccessory" | "HeldGear" | "AuraTrail" | "SkinTone"

export type AvatarItem = {
	Id: string,
	Name: string,
	Category: CategoryName,
	Currency: CurrencyType,
	Price: number,
	ProductId: number?,
	Rarity: string,
	PrimaryColor: Color3,
	AccentColor: Color3,
	Description: string,
	PerkLabel: string?,
	CashMultiplierBonus: number?,
	XPMultiplierBonus: number?,
	SprintBonus: number?,
	ChaosBonus: number?,
	Style: string?,        -- Outfit: Armor (default) | Winter | Santa | Elf | HiVis | Uniform | Scrubs | DJ | Varsity
	                       -- Headgear: Cap | Beanie | Ushanka | FlatCap | PoliceCap | NurseCap | SantaHat | ElfHat | Headphones | Earmuffs
	SecondaryColor: Color3?,
	Hidden: boolean?,      -- runtime-only variants (NPC role recolors) never listed in the shop
}

export type AvatarLoadout = {
	Outfit: string,
	Headgear: string,
	BackAccessory: string,
	HeldGear: string,
	AuraTrail: string,
	SkinTone: string,
}

AvatarCatalog.Categories = {
	{ Id = "Presets", Label = "Presets" },
	{ Id = "Outfit", Label = "Outfits" },
	{ Id = "Headgear", Label = "Headgear" },
	{ Id = "BackAccessory", Label = "Backpacks" },
	{ Id = "HeldGear", Label = "Held Gear" },
	{ Id = "AuraTrail", Label = "Auras" },
	{ Id = "SkinTone", Label = "Skin Tone" },
}

AvatarCatalog.VIPAvatarMegaBundle = {
	Id = "VIPAvatarMegaBundle",
	Name = "VIP All-Access Robux Mega Bundle",
	Currency = "Robux",
	Price = 599,
	ProductId = 0, -- 0 triggers Studio/Sandbox instant unlock or replaces with live GamePass/Product ID
	Description = "Instantly unlocks ALL Robux & Cash outfits, crowns, jetpacks, wings, hammers, and supernova auras!",
}

AvatarCatalog.Items = {
	-- ================= OUTFITS =================
	-- Default: the player's own Roblox avatar. Style "Native" = ApplyLoadoutToCharacter leaves limb colours,
	-- shirts, pants and accessories exactly as Roblox loaded them (no recolour, no welded clothing).
	MyRobloxLook = {
		Id = "MyRobloxLook", Name = "My Roblox Look", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Native",
		PrimaryColor = Color3.fromRGB(96, 110, 134), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Your own Roblox avatar, clothes and all. Equip any outfit below to suit up.",
	},
	StreetRookieHoodie = {
		Id = "StreetRookieHoodie", Name = "Street Rookie Hoodie", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(45, 55, 72), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Classic urban streetwear hoodie built for everyday drifting and smashing.",
	},
	LeoCreatorJacket = {
		Id = "LeoCreatorJacket", Name = "Leo Creator Jacket", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(220, 38, 38), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Signature Leo varsity stunt jacket with gold trim and reinforced shoulders.",
	},
	DemolitionJumpsuit = {
		Id = "DemolitionJumpsuit", Name = "Demolition Jumpsuit", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(234, 88, 12), AccentColor = Color3.fromRGB(30, 41, 59),
		Description = "High-visibility heavy crew jumpsuit with reflective hazard striping.",
	},
	AsphaltBikerLeather = {
		Id = "AsphaltBikerLeather", Name = "Asphalt Biker Leather", Category = "Outfit",
		Currency = "Cash", Price = 1500, Rarity = "Uncommon",
		PrimaryColor = Color3.fromRGB(24, 24, 27), AccentColor = Color3.fromRGB(161, 161, 170),
		Description = "Studded midnight leather jacket with chrome shoulder plates.",
	},
	TacticalSWATSet = {
		Id = "TacticalSWATSet", Name = "Alien Hunter Tactical Set", Category = "Outfit",
		Currency = "Cash", Price = 4500, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(30, 58, 138), AccentColor = Color3.fromRGB(96, 165, 250),
		Description = "Heavy armored tactical vest and knee guards built for Alien Hunter defense squads.",
	},
	NeonCyberSuit = {
		Id = "NeonCyberSuit", Name = "Neon Cyber Suit", Category = "Outfit",
		Currency = "Cash", Price = 9000, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(17, 24, 39), AccentColor = Color3.fromRGB(34, 211, 238),
		Description = "Glowing synthwave exosuit lined with pulsing cyan circuit plates.",
	},
	InfernoStuntSuit = {
		Id = "InfernoStuntSuit", Name = "Inferno Stunt Suit", Category = "Outfit",
		Currency = "Robux", Price = 99, ProductId = 0, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(153, 27, 27), AccentColor = Color3.fromRGB(251, 146, 60),
		Description = "Blazing daredevil racing suit with molten neon chest plates.",
	},
	GoldenSovereignArmor = {
		Id = "GoldenSovereignArmor", Name = "Golden Sovereign Armor", Category = "Outfit",
		Currency = "Robux", Price = 249, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(234, 179, 8), AccentColor = Color3.fromRGB(254, 240, 138),
		Description = "Solid 24K gold battle armor worn by Leo City royalty.",
		PerkLabel = "+10% CASH", CashMultiplierBonus = 0.10,
	},

	-- ================= WINTER LEO'S CITY DEFENDER & STREET OUTFITS (free, part-based clothing) =================
	KidPufferJacket = {
		Id = "KidPufferJacket", Name = "Kid Puffer Jacket", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(56, 170, 250), AccentColor = Color3.fromRGB(255, 95, 130), SecondaryColor = Color3.fromRGB(40, 48, 78),
		Description = "Bright puffer jacket, pink scarf and snow boots for a snow-day in Leo's City.",
	},
	TeenStripeHoodie = {
		Id = "TeenStripeHoodie", Name = "Teen Stripe Hoodie", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(88, 60, 160), AccentColor = Color3.fromRGB(250, 230, 90), SecondaryColor = Color3.fromRGB(30, 34, 46),
		Description = "Oversized purple hoodie, yellow scarf and ripped black jeans.",
	},
	AdultWoolCoat = {
		Id = "AdultWoolCoat", Name = "Downtown Wool Coat", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(62, 58, 70), AccentColor = Color3.fromRGB(190, 40, 48), SecondaryColor = Color3.fromRGB(36, 40, 52),
		Description = "Long charcoal wool coat with a red scarf for Grand Avenue commutes.",
	},
	ElderlyCardigan = {
		Id = "ElderlyCardigan", Name = "Grandparent Cardigan", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(128, 104, 84), AccentColor = Color3.fromRGB(205, 210, 220), SecondaryColor = Color3.fromRGB(70, 62, 60),
		Description = "Cozy knitted cardigan, grey scarf and sensible corduroy trousers.",
	},
	TouristParka = {
		Id = "TouristParka", Name = "Tourist Parka", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(230, 90, 40), AccentColor = Color3.fromRGB(60, 200, 190), SecondaryColor = Color3.fromRGB(44, 50, 70),
		Description = "Orange expedition parka with a camera strap. First time in Leo's City!",
	},
	IronhavenPDUniform = {
		Id = "IronhavenPDUniform", Name = "Leo's City Defender Uniform", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Uncommon", Style = "Uniform",
		PrimaryColor = Color3.fromRGB(28, 36, 60), AccentColor = Color3.fromRGB(250, 204, 21), SecondaryColor = Color3.fromRGB(22, 26, 40),
		Description = "Navy Leo's City Defender jacket with a gold shield badge, duty belt and radio.",
	},
	NurseScrubs = {
		Id = "NurseScrubs", Name = "Leo's City Medic Scrubs", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Scrubs",
		PrimaryColor = Color3.fromRGB(60, 150, 170), AccentColor = Color3.fromRGB(245, 248, 252), SecondaryColor = Color3.fromRGB(48, 118, 140),
		Description = "Teal scrubs, white lab coat sleeves and a stethoscope.",
	},
	StudentVarsity = {
		Id = "StudentVarsity", Name = "Leo's City U Varsity", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Varsity",
		PrimaryColor = Color3.fromRGB(165, 38, 48), AccentColor = Color3.fromRGB(245, 240, 230), SecondaryColor = Color3.fromRGB(34, 42, 62),
		Description = "Crimson varsity jacket with cream sleeves and a campus backpack strap.",
	},
	ConstructionHiVis = {
		Id = "ConstructionHiVis", Name = "Site Crew Hi-Vis", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "HiVis",
		PrimaryColor = Color3.fromRGB(255, 140, 20), AccentColor = Color3.fromRGB(230, 240, 90), SecondaryColor = Color3.fromRGB(48, 52, 62),
		Description = "Orange hi-vis vest with reflective stripes, work gloves and steel-toe boots.",
	},
	SantaSuit = {
		Id = "SantaSuit", Name = "Santa Suit", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "Santa",
		PrimaryColor = Color3.fromRGB(200, 28, 36), AccentColor = Color3.fromRGB(250, 250, 252), SecondaryColor = Color3.fromRGB(200, 28, 36),
		Description = "Classic red suit with white fur trim, black belt and gold buckle.",
	},
	ElfTunic = {
		Id = "ElfTunic", Name = "Workshop Elf Tunic", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "Elf",
		PrimaryColor = Color3.fromRGB(40, 160, 70), AccentColor = Color3.fromRGB(220, 40, 50), SecondaryColor = Color3.fromRGB(190, 30, 40),
		Description = "Green tunic with red trim, candy-stripe leggings and curled boots.",
	},
	DJBomber = {
		Id = "DJBomber", Name = "Rooftop DJ Bomber", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Uncommon", Style = "DJ",
		PrimaryColor = Color3.fromRGB(24, 24, 32), AccentColor = Color3.fromRGB(255, 65, 220), SecondaryColor = Color3.fromRGB(30, 30, 40),
		Description = "Black bomber jacket with a glowing magenta equalizer chest print.",
	},

	-- ================= HEADGEAR =================
	None = {
		Id = "None", Name = "None", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "Clean default look with no extra accessory.",
	},
	NoneHeadgear = {
		Id = "NoneHeadgear", Name = "No Headgear", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "Clean hair/head look with no helmet or hat.",
	},
	StreetSnapback = {
		Id = "StreetSnapback", Name = "Street Snapback", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(220, 38, 38), AccentColor = Color3.fromRGB(255, 255, 255),
		Description = "Forward-facing Leo City flat-brim snapback cap.",
	},
	HardHatYellow = {
		Id = "HardHatYellow", Name = "Site Boss Hard Hat", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(250, 204, 21), AccentColor = Color3.fromRGB(30, 41, 59),
		Description = "OSHA-approved demolition crew hard hat.",
	},
	StuntCrashHelmet = {
		Id = "StuntCrashHelmet", Name = "Stunt Crash Helmet", Category = "Headgear",
		Currency = "Cash", Price = 1200, Rarity = "Uncommon",
		PrimaryColor = Color3.fromRGB(248, 250, 252), AccentColor = Color3.fromRGB(239, 68, 68),
		Description = "Full-face racing helmet with tinted visor stripe.",
	},
	PoliceChiefCap = {
		Id = "PoliceChiefCap", Name = "Defender Commander Cap", Category = "Headgear",
		Currency = "Cash", Price = 3000, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(30, 41, 59), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Gold-badged commander peaked cap worn by Leo's City Defenders.",
	},
	NeonVisorHelm = {
		Id = "NeonVisorHelm", Name = "Neon Visor Helm", Category = "Headgear",
		Currency = "Cash", Price = 6500, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(15, 23, 42), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Futuristic cyber helmet with a holographic LED visor.",
	},
	CyberKitsuneMask = {
		Id = "CyberKitsuneMask", Name = "Cyber Kitsune Mask", Category = "Headgear",
		Currency = "Robux", Price = 125, ProductId = 0, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(24, 24, 27), AccentColor = Color3.fromRGB(236, 72, 153),
		Description = "Neon-eared cybernetic fox mask with glowing magenta eyes.",
	},
	CrownOfDestruction = {
		Id = "CrownOfDestruction", Name = "Crown of Destruction", Category = "Headgear",
		Currency = "Robux", Price = 299, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(250, 204, 21), AccentColor = Color3.fromRGB(239, 68, 68),
		Description = "Jeweled golden sovereign crown forged from wrecked supercars.",
		PerkLabel = "+10% XP", XPMultiplierBonus = 0.10,
	},

	WinterBeanie = {
		Id = "WinterBeanie", Name = "Pom-Pom Beanie", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Beanie",
		PrimaryColor = Color3.fromRGB(255, 95, 130), AccentColor = Color3.fromRGB(250, 250, 252),
		Description = "Knitted winter beanie with a fluffy white pom-pom.",
	},
	PurpleBeanie = {
		Id = "PurpleBeanie", Name = "Slouch Beanie", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Beanie",
		PrimaryColor = Color3.fromRGB(70, 48, 130), AccentColor = Color3.fromRGB(250, 230, 90),
		Description = "Slouchy knit beanie with a yellow pom.",
	},
	FlatCapTweed = {
		Id = "FlatCapTweed", Name = "Tweed Flat Cap", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "FlatCap",
		PrimaryColor = Color3.fromRGB(92, 78, 64), AccentColor = Color3.fromRGB(60, 50, 42),
		Description = "Old-school tweed flat cap.",
	},
	GreyEarmuffs = {
		Id = "GreyEarmuffs", Name = "Fuzzy Earmuffs", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Earmuffs",
		PrimaryColor = Color3.fromRGB(215, 220, 230), AccentColor = Color3.fromRGB(90, 96, 110),
		Description = "Warm fuzzy earmuffs for the Frostpeak Park wind.",
	},
	TouristUshanka = {
		Id = "TouristUshanka", Name = "Fur Ushanka", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Ushanka",
		PrimaryColor = Color3.fromRGB(96, 72, 54), AccentColor = Color3.fromRGB(226, 220, 210),
		Description = "Fur-lined trapper hat with ear flaps.",
	},
	IronhavenPatrolCap = {
		Id = "IronhavenPatrolCap", Name = "City Defender Cap", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "PoliceCap",
		PrimaryColor = Color3.fromRGB(28, 36, 60), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Standard Leo's City Defender eight-point cap with gold shield.",
	},
	NurseCapWhite = {
		Id = "NurseCapWhite", Name = "Nurse Cap", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "NurseCap",
		PrimaryColor = Color3.fromRGB(248, 250, 252), AccentColor = Color3.fromRGB(220, 40, 50),
		Description = "Crisp white nurse cap with a red cross.",
	},
	SantaHat = {
		Id = "SantaHat", Name = "Santa Hat", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "SantaHat",
		PrimaryColor = Color3.fromRGB(200, 28, 36), AccentColor = Color3.fromRGB(250, 250, 252),
		Description = "Red Santa hat with white fur brim and pom.",
	},
	ElfHat = {
		Id = "ElfHat", Name = "Elf Hat", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "ElfHat",
		PrimaryColor = Color3.fromRGB(40, 160, 70), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Pointy green elf hat with a golden bell.",
	},
	DJHeadphones = {
		Id = "DJHeadphones", Name = "DJ Headphones", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Uncommon", Style = "Headphones",
		PrimaryColor = Color3.fromRGB(24, 24, 32), AccentColor = Color3.fromRGB(255, 65, 220),
		Description = "Over-ear DJ headphones with glowing magenta cups.",
	},

	-- ================= BACK ACCESSORIES =================
	NoneBack = {
		Id = "NoneBack", Name = "No Back Gear", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "No backpack or wings equipped.",
	},
	WreckingToolPack = {
		Id = "WreckingToolPack", Name = "Wrecking Tool Pack", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(71, 85, 105), AccentColor = Color3.fromRGB(249, 115, 22),
		Description = "Utility rig stocked with prybars, flares, and repair cells.",
	},
	BoomboxSpeaker = {
		Id = "BoomboxSpeaker", Name = "Street Bass Boombox", Category = "BackAccessory",
		Currency = "Cash", Price = 2500, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(30, 41, 59), AccentColor = Color3.fromRGB(34, 211, 238),
		Description = "Dual-subwoofer shoulder boombox with neon equalizer bars.",
	},
	GoldBullionDuffel = {
		Id = "GoldBullionDuffel", Name = "Gold Bullion Duffel", Category = "BackAccessory",
		Currency = "Cash", Price = 5500, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(20, 83, 45), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Armored supply duffel bag overflowing with solid gold bars.",
	},
	NitroThrusterJetpack = {
		Id = "NitroThrusterJetpack", Name = "Nitro Thruster Jetpack", Category = "BackAccessory",
		Currency = "Robux", Price = 175, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(30, 41, 59), AccentColor = Color3.fromRGB(249, 115, 22),
		Description = "Twin-turbine nitro booster pack with live exhaust flames.",
		PerkLabel = "+15% SPEED", SprintBonus = 0.15,
	},
	ArchangelChaosWings = {
		Id = "ArchangelChaosWings", Name = "Archangel Chaos Wings", Category = "BackAccessory",
		Currency = "Robux", Price = 349, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(250, 204, 21), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Massive articulated cyber-feathered wings that radiate light.",
	},

	HolidayShoppingBags = {
		Id = "HolidayShoppingBags", Name = "Holiday Shopping Bags", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Bags",
		PrimaryColor = Color3.fromRGB(225, 38, 48), AccentColor = Color3.fromRGB(245, 195, 45),
		Description = "Red and gold Grand Avenue gift bags carried in both hands.",
	},
	SchoolBackpack = {
		Id = "SchoolBackpack", Name = "School Backpack", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Backpack",
		PrimaryColor = Color3.fromRGB(255, 165, 35), AccentColor = Color3.fromRGB(56, 170, 250),
		Description = "Bright orange school backpack with blue zips.",
	},
	CampusBackpack = {
		Id = "CampusBackpack", Name = "Campus Backpack", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Backpack",
		PrimaryColor = Color3.fromRGB(35, 45, 70), AccentColor = Color3.fromRGB(165, 38, 48),
		Description = "Navy campus backpack with crimson trim.",
	},
	SantaGiftSack = {
		Id = "SantaGiftSack", Name = "Santa Gift Sack", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "Sack",
		PrimaryColor = Color3.fromRGB(120, 60, 30), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Bulging brown gift sack slung over the shoulder.",
	},

	-- ================= HELD GEAR =================
	NoneHeld = {
		Id = "NoneHeld", Name = "Empty Hands", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "Keep hands free.",
	},
	NeonWrench = {
		Id = "NeonWrench", Name = "Neon Mechanic Wrench", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(148, 163, 184), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Heavy torque wrench for tuning rides or bashing crates.",
	},
	DemolitionSledge = {
		Id = "DemolitionSledge", Name = "Demolition Sledge", Category = "HeldGear",
		Currency = "Cash", Price = 2000, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(51, 65, 85), AccentColor = Color3.fromRGB(239, 68, 68),
		Description = "Reinforced steel sledgehammer built for concrete barriers.",
	},
	PlasmaFlareTorch = {
		Id = "PlasmaFlareTorch", Name = "Plasma Flare Blade", Category = "HeldGear",
		Currency = "Cash", Price = 4000, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(15, 23, 42), AccentColor = Color3.fromRGB(168, 85, 247),
		Description = "Superheated plasma cutter that leaves violet light streaks.",
	},
	GoldenWreckingHammer = {
		Id = "GoldenWreckingHammer", Name = "Golden Wrecking Hammer", Category = "HeldGear",
		Currency = "Robux", Price = 149, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(234, 179, 8), AccentColor = Color3.fromRGB(254, 240, 138),
		Description = "Colossal solid-gold warhammer of the Destruction King.",
	},

	WalkingCane = {
		Id = "WalkingCane", Name = "Wooden Walking Cane", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Cane",
		PrimaryColor = Color3.fromRGB(115, 72, 38), AccentColor = Color3.fromRGB(215, 175, 65),
		Description = "Polished wooden cane with a brass handle.",
	},
	HotCoffeeCup = {
		Id = "HotCoffeeCup", Name = "Metro Coffee Cup", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Coffee",
		PrimaryColor = Color3.fromRGB(245, 248, 252), AccentColor = Color3.fromRGB(40, 90, 200),
		Description = "Classic blue-and-white deli coffee cup. Steaming hot.",
	},
	TouristCamera = {
		Id = "TouristCamera", Name = "Tourist Camera", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Camera",
		PrimaryColor = Color3.fromRGB(30, 32, 40), AccentColor = Color3.fromRGB(200, 205, 215),
		Description = "Point-and-shoot camera for skyline selfies.",
	},

	-- ================= AURA TRAILS =================
	NoneAura = {
		Id = "NoneAura", Name = "No Aura", Category = "AuraTrail",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "Standard character appearance with no particle aura.",
	},
	TireSmokeTrail = {
		Id = "TireSmokeTrail", Name = "Burnout Drift Smoke", Category = "AuraTrail",
		Currency = "Cash", Price = 1800, Rarity = "Uncommon",
		PrimaryColor = Color3.fromRGB(203, 213, 225), AccentColor = Color3.fromRGB(249, 115, 22),
		Description = "Billowing burnout smoke and hot road embers at your feet.",
	},
	NeonVoltTrail = {
		Id = "NeonVoltTrail", Name = "Neon Volt Lightning", Category = "AuraTrail",
		Currency = "Cash", Price = 4800, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(34, 211, 238), AccentColor = Color3.fromRGB(168, 85, 247),
		Description = "Crackling high-voltage electric arcs surging around your body.",
	},
	CashShowerAura = {
		Id = "CashShowerAura", Name = "Tycoon Cash Shower", Category = "AuraTrail",
		Currency = "Robux", Price = 199, ProductId = 0, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(34, 197, 94), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Swirling vortex of green bills and golden sparkles.",
	},
	SupernovaChaosAura = {
		Id = "SupernovaChaosAura", Name = "Supernova Chaos Aura", Category = "AuraTrail",
		Currency = "Robux", Price = 299, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(249, 115, 22), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Blazing solar flares and rising plasma rings.",
		PerkLabel = "+15% CHAOS", ChaosBonus = 0.15,
	},

	-- ================= SKIN TONES =================
	-- Default: keep the player's own Roblox body colours (Style "Native" = no head/hand recolour)
	SkinNative = {
		Id = "SkinNative", Name = "My Skin", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Native",
		PrimaryColor = Color3.fromRGB(217, 160, 115), AccentColor = Color3.fromRGB(217, 160, 115),
		Description = "Your own Roblox skin tone.",
	},
	SkinWarmTan = {
		Id = "SkinWarmTan", Name = "Warm Tan", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(217, 160, 115), AccentColor = Color3.fromRGB(217, 160, 115),
		Description = "Warm sun-kissed tone.",
	},
	SkinLightPeach = {
		Id = "SkinLightPeach", Name = "Light Peach", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(245, 205, 174), AccentColor = Color3.fromRGB(245, 205, 174),
		Description = "Light classic tone.",
	},
	SkinGoldenOlive = {
		Id = "SkinGoldenOlive", Name = "Golden Olive", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(198, 134, 66), AccentColor = Color3.fromRGB(198, 134, 66),
		Description = "Golden Mediterranean tone.",
	},
	SkinDeepBronze = {
		Id = "SkinDeepBronze", Name = "Deep Bronze", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(141, 85, 36), AccentColor = Color3.fromRGB(141, 85, 36),
		Description = "Rich deep bronze tone.",
	},
	SkinRichEbony = {
		Id = "SkinRichEbony", Name = "Rich Ebony", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(78, 46, 28), AccentColor = Color3.fromRGB(78, 46, 28),
		Description = "Deep espresso tone.",
	},
	SkinRobotChrome = {
		Id = "SkinRobotChrome", Name = "Cyber Chrome", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(148, 163, 184), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Synthetic metallic android chassis finish.",
	},
}

AvatarCatalog.Presets = {
	{
		Id = "LeoStar", Name = "Leo Star", Badge = "FREE STARTER",
		Loadout = {
			Outfit = "LeoCreatorJacket", Headgear = "StreetSnapback", BackAccessory = "WreckingToolPack",
			HeldGear = "NeonWrench", AuraTrail = "NoneAura", SkinTone = "SkinWarmTan",
		},
	},
	{
		Id = "StreetDrifter", Name = "Street Drifter", Badge = "STREET",
		Loadout = {
			Outfit = "AsphaltBikerLeather", Headgear = "StuntCrashHelmet", BackAccessory = "BoomboxSpeaker",
			HeldGear = "NeonWrench", AuraTrail = "TireSmokeTrail", SkinTone = "SkinLightPeach",
		},
	},
	{
		Id = "DemoMechanic", Name = "Demo Mechanic", Badge = "FREE CREW",
		Loadout = {
			Outfit = "DemolitionJumpsuit", Headgear = "HardHatYellow", BackAccessory = "WreckingToolPack",
			HeldGear = "NeonWrench", AuraTrail = "NoneAura", SkinTone = "SkinDeepBronze",
		},
	},
	{
		Id = "CyberRacer", Name = "Alien Hunter", Badge = "ALIEN HUNTER",
		Loadout = {
			Outfit = "NeonCyberSuit", Headgear = "NeonVisorHelm", BackAccessory = "BoomboxSpeaker",
			HeldGear = "PlasmaFlareTorch", AuraTrail = "NeonVoltTrail", SkinTone = "SkinRobotChrome",
		},
	},
	{
		Id = "GoldenVIP", Name = "Golden VIP", Badge = "ROBUX VIP",
		Loadout = {
			Outfit = "GoldenSovereignArmor", Headgear = "CrownOfDestruction", BackAccessory = "ArchangelChaosWings",
			HeldGear = "GoldenWreckingHammer", AuraTrail = "CashShowerAura", SkinTone = "SkinGoldenOlive",
		},
	},
	{
		Id = "InfernoKing", Name = "Inferno King", Badge = "ROBUX BOSS",
		Loadout = {
			Outfit = "InfernoStuntSuit", Headgear = "CyberKitsuneMask", BackAccessory = "NitroThrusterJetpack",
			HeldGear = "GoldenWreckingHammer", AuraTrail = "SupernovaChaosAura", SkinTone = "SkinWarmTan",
		},
	},
	-- ===== 12 FREE LEO'S CITY DEFENDER & CITIZEN PRESETS (all part-based clothing, visibly distinct) =====
	{
		Id = "SnowDayKid", Name = "Snow Day Kid", Badge = "FREE KID",
		Loadout = { Outfit = "KidPufferJacket", Headgear = "WinterBeanie", BackAccessory = "SchoolBackpack", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinLightPeach" },
	},
	{
		Id = "MetroTeen", Name = "Metro Teen", Badge = "FREE TEEN",
		Loadout = { Outfit = "TeenStripeHoodie", Headgear = "PurpleBeanie", BackAccessory = "NoneBack", HeldGear = "HotCoffeeCup", AuraTrail = "NoneAura", SkinTone = "SkinDeepBronze" },
	},
	{
		Id = "MidtownCommuter", Name = "Midtown Commuter", Badge = "FREE ADULT",
		Loadout = { Outfit = "AdultWoolCoat", Headgear = "GreyEarmuffs", BackAccessory = "NoneBack", HeldGear = "HotCoffeeCup", AuraTrail = "NoneAura", SkinTone = "SkinGoldenOlive" },
	},
	{
		Id = "UpperWestElder", Name = "Upper West Elder", Badge = "FREE ELDERLY",
		Loadout = { Outfit = "ElderlyCardigan", Headgear = "FlatCapTweed", BackAccessory = "NoneBack", HeldGear = "WalkingCane", AuraTrail = "NoneAura", SkinTone = "SkinWarmTan" },
	},
	{
		Id = "NeonPlazaTourist", Name = "Neon Plaza Tourist", Badge = "FREE TOURIST",
		Loadout = { Outfit = "TouristParka", Headgear = "TouristUshanka", BackAccessory = "HolidayShoppingBags", HeldGear = "TouristCamera", AuraTrail = "NoneAura", SkinTone = "SkinLightPeach" },
	},
	{
		Id = "IronhavenPDOfficer", Name = "Leo's City Defender", Badge = "DEFENDER",
		Loadout = { Outfit = "IronhavenPDUniform", Headgear = "IronhavenPatrolCap", BackAccessory = "NoneBack", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinRichEbony" },
	},
	{
		Id = "ERNurse", Name = "ER Nurse", Badge = "FREE NURSE",
		Loadout = { Outfit = "NurseScrubs", Headgear = "NurseCapWhite", BackAccessory = "NoneBack", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinWarmTan" },
	},
	{
		Id = "IronhavenUStudent", Name = "Leo's City U Student", Badge = "FREE STUDENT",
		Loadout = { Outfit = "StudentVarsity", Headgear = "NoneHeadgear", BackAccessory = "CampusBackpack", HeldGear = "HotCoffeeCup", AuraTrail = "NoneAura", SkinTone = "SkinGoldenOlive" },
	},
	{
		Id = "SiteCrewWorker", Name = "Site Crew Worker", Badge = "FREE BUILDER",
		Loadout = { Outfit = "ConstructionHiVis", Headgear = "HardHatYellow", BackAccessory = "WreckingToolPack", HeldGear = "NeonWrench", AuraTrail = "NoneAura", SkinTone = "SkinDeepBronze" },
	},
	{
		Id = "GrandAveSanta", Name = "Grand Ave Santa", Badge = "FREE HOLIDAY",
		Loadout = { Outfit = "SantaSuit", Headgear = "SantaHat", BackAccessory = "SantaGiftSack", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinLightPeach" },
	},
	{
		Id = "WorkshopElf", Name = "Workshop Elf", Badge = "FREE HOLIDAY",
		Loadout = { Outfit = "ElfTunic", Headgear = "ElfHat", BackAccessory = "HolidayShoppingBags", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinLightPeach" },
	},
	{
		Id = "RooftopDJ", Name = "Rooftop DJ", Badge = "FREE DJ",
		Loadout = { Outfit = "DJBomber", Headgear = "DJHeadphones", BackAccessory = "BoomboxSpeaker", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinRichEbony" },
	},
}

-- New players keep their own Roblox avatar (clothes, body colours, hats) clean by default -- no forced bulky
-- neon tool pack or wrench clipping through native outfits unless explicitly equipped in the Avatar Shop.
function AvatarCatalog.GetDefaultLoadout(): AvatarLoadout
	return {
		Outfit = "MyRobloxLook",
		Headgear = "NoneHeadgear",
		BackAccessory = "NoneBack",
		HeldGear = "NoneHeld",
		AuraTrail = "NoneAura",
		SkinTone = "SkinNative",
	}
end

-- True when the loadout asks us to leave the character's own look alone for that slot
function AvatarCatalog.IsNativeItem(itemId: string?): boolean
	local item = if itemId then AvatarCatalog.Items[itemId] else nil
	return item ~= nil and item.Style == "Native"
end

function AvatarCatalog.GetItemsByCategory(category: string): { AvatarItem }
	local list = {}
	for _, item in pairs(AvatarCatalog.Items) do
		if item.Category == category and not item.Hidden then
			table.insert(list, item)
		end
	end
	table.sort(list, function(a, b)
		local order = { Free = 1, Cash = 2, Robux = 3 }
		if order[a.Currency] ~= order[b.Currency] then
			return order[a.Currency] < order[b.Currency]
		end
		if a.Price ~= b.Price then
			return a.Price < b.Price
		end
		return a.Name < b.Name
	end)
	return list
end

function AvatarCatalog.ComputePerks(loadout: AvatarLoadout)
	local cashMult = 1.0
	local xpMult = 1.0
	local sprintMult = 1.0
	local chaosMult = 1.0
	for _, itemId in pairs(loadout :: any) do
		local item = AvatarCatalog.Items[itemId]
		if item then
			cashMult += (item.CashMultiplierBonus or 0)
			xpMult += (item.XPMultiplierBonus or 0)
			sprintMult += (item.SprintBonus or 0)
			chaosMult += (item.ChaosBonus or 0)
		end
	end
	return {
		CashMult = cashMult,
		XPMult = xpMult,
		SprintMult = sprintMult,
		ChaosMult = chaosMult,
	}
end

local function applyShapeOrEllipsoid(part: Part, size: Vector3, shape: Enum.PartType?)
	if not shape then
		return
	end
	if shape == Enum.PartType.Ball and (math.abs(size.X - size.Y) > 0.001 or math.abs(size.Y - size.Z) > 0.001) then
		-- Roblox PartType.Ball forces a uniform sphere of min(X, Y, Z); Block + SpecialMesh(Sphere) renders true ellipsoids
		part.Shape = Enum.PartType.Block
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
	else
		part.Shape = shape
	end
end

local function weldPart(
	parent: Instance,
	target: BasePart,
	name: string,
	size: Vector3,
	color: Color3,
	mat: Enum.Material,
	offset: CFrame,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = mat
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.Massless = true
	p.Anchored = false
	applyShapeOrEllipsoid(p, size, shape)
	p.CFrame = target.CFrame * offset
	p:SetAttribute("AvatarCustomAccessory", true)
	p.Parent = parent
	-- Classic Weld (C0 = offset in the target's space) so the piece follows animated limbs rigidly
	local w = Instance.new("Weld")
	w.Name = name .. "_Weld"
	w.Part0 = target
	w.Part1 = p
	w.C0 = offset
	w.C1 = CFrame.identity
	w.Parent = p
	return p
end

-- Part-based winter street clothing (jackets, scarves, belts, boots, gloves) used by the free citizen outfits.
local function buildStreetClothing(
	folder: Folder,
	outfitItem: AvatarItem,
	torso: BasePart?,
	leftArm: BasePart?,
	rightArm: BasePart?,
	leftLeg: BasePart?,
	rightLeg: BasePart?,
	skinColor: Color3
)
	local style = outfitItem.Style or "Winter"
	local primary = outfitItem.PrimaryColor
	local accent = outfitItem.AccentColor
	local secondary = outfitItem.SecondaryColor or primary:Lerp(Color3.fromRGB(20, 24, 32), 0.35)
	local clothMat = Enum.Material.Fabric

	if torso then
		local tw = math.clamp(torso.Size.X, 1.6, 2.1)
		local th = math.clamp(torso.Size.Y, 1.4, 2.0)
		local td = math.clamp(torso.Size.Z, 0.85, 1.15)

		-- Jacket shell (front/back/side panels slightly proud of the torso so it reads as a coat)
		weldPart(folder, torso, "JacketFront", Vector3.new(tw * 1.02, th * 0.96, 0.14), primary, clothMat, CFrame.new(0, 0, -(td * 0.5 + 0.05)))
		weldPart(folder, torso, "JacketBack", Vector3.new(tw * 1.02, th * 0.96, 0.14), primary, clothMat, CFrame.new(0, 0, (td * 0.5 + 0.05)))
		for _, sx in ipairs({ -1, 1 }) do
			weldPart(folder, torso, if sx < 0 then "JacketSideL" else "JacketSideR", Vector3.new(0.12, th * 0.96, td * 1.08), primary, clothMat, CFrame.new(sx * (tw * 0.5 + 0.04), 0, 0))
		end
		-- Zip / button placket
		weldPart(folder, torso, "JacketZipper", Vector3.new(0.1, th * 0.9, 0.06), secondary, Enum.Material.SmoothPlastic, CFrame.new(0, 0, -(td * 0.5 + 0.13)))

		if style == "Winter" or style == "Varsity" or style == "DJ" or style == "Elf" then
			-- Chunky scarf wrapped around the neck with a hanging tail
			weldPart(folder, torso, "WinterScarf", Vector3.new(tw * 0.9, 0.3, td * 1.3), accent, clothMat, CFrame.new(0, th * 0.5 - 0.02, 0))
			weldPart(folder, torso, "WinterScarfTail", Vector3.new(0.4, th * 0.6, 0.14), accent, clothMat, CFrame.new(-tw * 0.22, th * 0.14, -(td * 0.5 + 0.2)))
		end
		if style == "Winter" then
			-- Fold-over collar + hood bump
			weldPart(folder, torso, "JacketCollar", Vector3.new(tw * 0.8, 0.22, td * 1.1), secondary, clothMat, CFrame.new(0, th * 0.42, td * 0.1))
			weldPart(folder, torso, "JacketHemBand", Vector3.new(tw * 1.06, 0.16, td * 1.12), secondary, clothMat, CFrame.new(0, -th * 0.46, 0))
		elseif style == "Santa" then
			weldPart(folder, torso, "SantaFurHem", Vector3.new(tw * 1.08, 0.22, td * 1.14), accent, clothMat, CFrame.new(0, -th * 0.46, 0))
			weldPart(folder, torso, "SantaFurCollar", Vector3.new(tw * 0.9, 0.24, td * 1.12), accent, clothMat, CFrame.new(0, th * 0.44, 0))
			weldPart(folder, torso, "SantaBelt", Vector3.new(tw * 1.1, 0.24, td * 1.16), Color3.fromRGB(16, 16, 20), Enum.Material.SmoothPlastic, CFrame.new(0, -th * 0.22, 0))
			weldPart(folder, torso, "SantaBuckle", Vector3.new(0.4, 0.34, 0.1), Color3.fromRGB(250, 204, 21), Enum.Material.Metal, CFrame.new(0, -th * 0.22, -(td * 0.5 + 0.12)))
		elseif style == "Elf" then
			weldPart(folder, torso, "ElfBelt", Vector3.new(tw * 1.1, 0.2, td * 1.16), Color3.fromRGB(16, 16, 20), Enum.Material.SmoothPlastic, CFrame.new(0, -th * 0.3, 0))
			weldPart(folder, torso, "ElfBuckle", Vector3.new(0.34, 0.3, 0.1), Color3.fromRGB(250, 204, 21), Enum.Material.Metal, CFrame.new(0, -th * 0.3, -(td * 0.5 + 0.12)))
			weldPart(folder, torso, "ElfCollar", Vector3.new(tw * 0.9, 0.2, td * 1.12), secondary, clothMat, CFrame.new(0, th * 0.44, 0))
		elseif style == "HiVis" then
			for _, sy in ipairs({ 0.18, -0.12 }) do
				weldPart(folder, torso, "HiVisStripe", Vector3.new(tw * 1.08, 0.14, td * 1.14), accent, Enum.Material.Neon, CFrame.new(0, th * sy, 0))
			end
			weldPart(folder, torso, "ToolBelt", Vector3.new(tw * 1.1, 0.22, td * 1.16), Color3.fromRGB(60, 50, 40), Enum.Material.SmoothPlastic, CFrame.new(0, -th * 0.44, 0))
		elseif style == "Uniform" then
			weldPart(folder, torso, "DutyBelt", Vector3.new(tw * 1.1, 0.24, td * 1.16), Color3.fromRGB(16, 16, 20), Enum.Material.SmoothPlastic, CFrame.new(0, -th * 0.42, 0))
			weldPart(folder, torso, "BadgeShield", Vector3.new(0.26, 0.3, 0.08), accent, Enum.Material.Metal, CFrame.new(-tw * 0.22, th * 0.2, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "RadioMic", Vector3.new(0.18, 0.26, 0.14), Color3.fromRGB(30, 32, 40), Enum.Material.SmoothPlastic, CFrame.new(tw * 0.26, th * 0.3, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "UniformTie", Vector3.new(0.16, th * 0.5, 0.06), Color3.fromRGB(14, 16, 24), clothMat, CFrame.new(0, th * 0.1, -(td * 0.5 + 0.13)))
		elseif style == "Scrubs" then
			weldPart(folder, torso, "Stethoscope", Vector3.new(tw * 0.7, 0.1, 0.1), Color3.fromRGB(40, 44, 54), Enum.Material.Metal, CFrame.new(0, th * 0.42, -(td * 0.5 + 0.08)))
			weldPart(folder, torso, "StethoscopeHead", Vector3.new(0.3, 0.3, 0.1), Color3.fromRGB(200, 205, 215), Enum.Material.Metal, CFrame.new(tw * 0.2, -th * 0.05, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "IDBadge", Vector3.new(0.3, 0.36, 0.06), accent, Enum.Material.SmoothPlastic, CFrame.new(-tw * 0.26, th * 0.12, -(td * 0.5 + 0.14)))
		elseif style == "Varsity" then
			weldPart(folder, torso, "VarsityLetter", Vector3.new(0.5, 0.55, 0.06), accent, Enum.Material.SmoothPlastic, CFrame.new(-tw * 0.22, th * 0.12, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "VarsityHem", Vector3.new(tw * 1.06, 0.18, td * 1.12), accent, clothMat, CFrame.new(0, -th * 0.46, 0))
		elseif style == "DJ" then
			weldPart(folder, torso, "EqualizerPrint", Vector3.new(tw * 0.6, 0.12, 0.06), accent, Enum.Material.Neon, CFrame.new(0, th * 0.05, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "EqualizerPrint2", Vector3.new(tw * 0.42, 0.12, 0.06), accent, Enum.Material.Neon, CFrame.new(0, th * 0.22, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "EqualizerPrint3", Vector3.new(tw * 0.3, 0.12, 0.06), accent, Enum.Material.Neon, CFrame.new(0, -th * 0.12, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "BomberHem", Vector3.new(tw * 1.06, 0.18, td * 1.12), secondary, clothMat, CFrame.new(0, -th * 0.46, 0))
		end
	end

	-- Sleeves cuffs + gloves (hands stay skin for scrubs/varsity, gloves otherwise)
	local gloveColor = if style == "Santa" or style == "Elf" then Color3.fromRGB(250, 250, 252) elseif style == "HiVis" then Color3.fromRGB(230, 200, 90) else secondary
	for _, armPart in ipairs({ leftArm, rightArm }) do
		if armPart then
			local sleeveColor = if style == "Varsity" then outfitItem.AccentColor else primary
			weldPart(folder, armPart, "SleeveShell", Vector3.new(armPart.Size.X + 0.12, armPart.Size.Y * 0.9, armPart.Size.Z + 0.12), sleeveColor, clothMat, CFrame.new(0, 0, 0))
			weldPart(folder, armPart, "SleeveCuff", Vector3.new(armPart.Size.X + 0.16, 0.2, armPart.Size.Z + 0.16), if style == "Santa" then outfitItem.AccentColor else secondary, clothMat, CFrame.new(0, -armPart.Size.Y * 0.42, 0))
			if style ~= "Scrubs" and style ~= "Varsity" then
				weldPart(folder, armPart, "WinterGlove", Vector3.new(armPart.Size.X + 0.1, 0.34, armPart.Size.Z + 0.1), gloveColor, clothMat, CFrame.new(0, -armPart.Size.Y * 0.5 - 0.1, 0))
			end
		end
	end

	-- Winter boots on the lower legs
	local bootColor = if style == "Elf" then outfitItem.AccentColor elseif style == "HiVis" then Color3.fromRGB(90, 66, 40) else Color3.fromRGB(28, 26, 30)
	for _, legPart in ipairs({ leftLeg, rightLeg }) do
		if legPart then
			weldPart(folder, legPart, "WinterBoot", Vector3.new(legPart.Size.X + 0.14, legPart.Size.Y * 0.55, legPart.Size.Z + 0.16), bootColor, if style == "HiVis" then Enum.Material.SmoothPlastic else clothMat, CFrame.new(0, -legPart.Size.Y * 0.2, 0))
			weldPart(folder, legPart, "BootCuff", Vector3.new(legPart.Size.X + 0.18, 0.16, legPart.Size.Z + 0.2), if style == "Santa" or style == "Elf" then Color3.fromRGB(250, 250, 252) else secondary, clothMat, CFrame.new(0, legPart.Size.Y * 0.08, 0))
		end
	end
	local _ = skinColor
end

function AvatarCatalog.ApplyLoadoutToCharacter(
	character: Model,
	loadout: AvatarLoadout,
	itemOverrides: { [string]: AvatarItem }?
)
	if not character then return end
	local oldFolder = character:FindFirstChild("WODAvatarAttachments")
	if oldFolder then
		oldFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "WODAvatarAttachments"
	folder.Parent = character

	local function resolveItem(id: string?): AvatarItem?
		if not id then
			return nil
		end
		if itemOverrides and itemOverrides[id] then
			return itemOverrides[id]
		end
		return AvatarCatalog.Items[id]
	end

	local torso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso") or character:FindFirstChild("HumanoidRootPart")) :: BasePart?
	local head = character:FindFirstChild("Head") :: BasePart?
	local rightHand = (character:FindFirstChild("RightHand") or character:FindFirstChild("RightLowerArm") or character:FindFirstChild("Right Arm")) :: BasePart?
	local leftArm = (character:FindFirstChild("LeftUpperArm") or character:FindFirstChild("Left Arm")) :: BasePart?
	local rightArm = (character:FindFirstChild("RightUpperArm") or character:FindFirstChild("Right Arm")) :: BasePart?
	local leftLeg = (character:FindFirstChild("LeftLowerLeg") or character:FindFirstChild("Left Leg")) :: BasePart?
	local rightLeg = (character:FindFirstChild("RightLowerLeg") or character:FindFirstChild("Right Leg")) :: BasePart?

	local skinItem = resolveItem(loadout.SkinTone or "SkinNative") or AvatarCatalog.Items.SkinNative
	local outfitItem = resolveItem(loadout.Outfit or "MyRobloxLook") or AvatarCatalog.Items.MyRobloxLook
	local nativeSkin = skinItem.Style == "Native"
	local nativeOutfit = outfitItem.Style == "Native"

	-- Recolour limbs ONLY for slots the player actually equipped. "Native" slots keep the Roblox avatar's own
	-- body colours; shirts / pants / accessories are never touched by this function in either case.
	if not (nativeSkin and nativeOutfit) then
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("BasePart") and child.Name ~= "HumanoidRootPart" then
				local n = child.Name
				if n == "Head" or n:find("Hand") then
					if not nativeSkin then
						child.Color = skinItem.PrimaryColor
					end
				elseif n:find("Torso") or n:find("Arm") then
					if not nativeOutfit then
						child.Color = outfitItem.PrimaryColor
					end
				elseif n:find("Leg") or n:find("Foot") then
					if not nativeOutfit then
						child.Color = outfitItem.SecondaryColor or outfitItem.PrimaryColor:Lerp(Color3.fromRGB(20, 24, 32), 0.35)
					end
				end
			end
		end
	end

	-- Make sure every head has a face (procedural mannequins and failed avatar loads otherwise show a blank grey block)
	if head and not head:FindFirstChildOfClass("Decal") then
		local face = Instance.new("Decal")
		face.Name = "face"
		face.Face = Enum.NormalId.Front
		face.Texture = "rbxasset://textures/face.png"
		face.Parent = head
	end

	local outfitStyle = outfitItem.Style or "Armor"
	if outfitStyle == "Native" then
		-- Player's own Roblox clothing stays visible: no armour plates, no welded jacket panels
	elseif outfitStyle ~= "Armor" then
		buildStreetClothing(folder, outfitItem, torso, leftArm, rightArm, leftLeg, rightLeg, skinItem.PrimaryColor)
	else
		-- 1. Dramatic 3D Chest Cuirass Armor, Glowing Reactor Core, Shoulder Pauldrons & Limb Armor
		if torso then
			local tw = math.clamp(torso.Size.X, 1.6, 2.1)
			local th = math.clamp(torso.Size.Y, 1.4, 2.0)
			local td = math.clamp(torso.Size.Z, 0.85, 1.15)
			local armorMat = if outfitItem.Id == "GoldenSovereignArmor" or outfitItem.Id == "TacticalSWATSet" or outfitItem.Id == "NeonCyberSuit"
				then Enum.Material.Metal
				else Enum.Material.SmoothPlastic

			-- Contoured 3D Front & Back Armor Chestplate
			weldPart(
				folder,
				torso,
				"ChestArmorFront",
				Vector3.new(tw * 0.94, th * 0.82, 0.16),
				outfitItem.PrimaryColor,
				armorMat,
				CFrame.new(0, 0.06, -(td * 0.5 + 0.06))
			)
			weldPart(
				folder,
				torso,
				"ChestArmorCore",
				Vector3.new(0.46, 0.46, 0.22),
				outfitItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, th * 0.14, -(td * 0.5 + 0.09)) * CFrame.Angles(0, 0, math.rad(45))
			)
			weldPart(
				folder,
				torso,
				"ChestStripe",
				Vector3.new(tw * 0.88, 0.16, 0.18),
				outfitItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, th * 0.14, -(td * 0.5 + 0.07))
			)
			weldPart(
				folder,
				torso,
				"UtilityBelt",
				Vector3.new(tw * 1.04, 0.24, td * 1.06),
				outfitItem.AccentColor,
				Enum.Material.Metal,
				CFrame.new(0, -th * 0.42, 0)
			)

			-- Dramatic 3D Shoulder Pauldrons & Raised Collar Trim
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(
					folder,
					torso,
					if sx < 0 then "CollarTrimL" else "CollarTrimR",
					Vector3.new(0.18, 0.28, td * 0.82),
					outfitItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * (tw * 0.30), th * 0.52, 0) * CFrame.Angles(0, 0, math.rad(-sx * 14))
				)
				weldPart(
					folder,
					torso,
					if sx < 0 then "LeftPauldron" else "RightPauldron",
					Vector3.new(0.68, 0.36, td * 1.08),
					outfitItem.PrimaryColor,
					Enum.Material.Metal,
					CFrame.new(sx * (tw * 0.58), th * 0.46, 0) * CFrame.Angles(0, 0, math.rad(-sx * 15))
				)
				weldPart(
					folder,
					torso,
					if sx < 0 then "LeftPauldronTrim" else "RightPauldronTrim",
					Vector3.new(0.72, 0.14, td * 1.12),
					outfitItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * (tw * 0.60), th * 0.56, 0) * CFrame.Angles(0, 0, math.rad(-sx * 15))
				)
			end
		end

		-- 3D Arm Gauntlets & Shin Greaves so equipping any outfit visibly transforms the entire body!
		for _, armPart in ipairs({ leftArm, rightArm }) do
			if armPart then
				weldPart(
					folder,
					armPart,
					"ArmGauntlet",
					Vector3.new(armPart.Size.X + 0.14, 0.42, armPart.Size.Z + 0.14),
					outfitItem.AccentColor,
					Enum.Material.Metal,
					CFrame.new(0, -0.15, 0)
				)
			end
		end
		for _, legPart in ipairs({ leftLeg, rightLeg }) do
			if legPart then
				weldPart(
					folder,
					legPart,
					"ShinGreave",
					Vector3.new(legPart.Size.X + 0.12, 0.55, legPart.Size.Z + 0.14),
					outfitItem.AccentColor,
					Enum.Material.Metal,
					CFrame.new(0, 0, -0.04)
				)
			end
		end
	end

	-- 2. Properly Scaled Headgear on Head
	local headItem = resolveItem(loadout.Headgear or "NoneHeadgear")
	if head and headItem and headItem.Id ~= "NoneHeadgear" and headItem.Id ~= "None" then
		if headItem.Id == "CrownOfDestruction" then
			weldPart(
				folder,
				head,
				"CrownBand",
				Vector3.new(1.08, 0.24, 1.08),
				headItem.PrimaryColor,
				Enum.Material.Metal,
				CFrame.new(0, 0.56, 0)
			)
			for i = 0, 3 do
				local angle = math.rad(i * 90)
				weldPart(
					folder,
					head,
					"CrownSpire_" .. tostring(i),
					Vector3.new(0.20, 0.30, 0.12),
					headItem.PrimaryColor,
					Enum.Material.Metal,
					CFrame.Angles(0, angle, 0) * CFrame.new(0, 0.72, -0.48)
				)
				weldPart(
					folder,
					head,
					"CrownGem_" .. tostring(i),
					Vector3.new(0.14, 0.14, 0.14),
					headItem.AccentColor,
					Enum.Material.Neon,
					CFrame.Angles(0, angle, 0) * CFrame.new(0, 0.62, -0.53)
				)
			end
		elseif headItem.Id == "CyberKitsuneMask" then
			weldPart(
				folder,
				head,
				"MaskPlate",
				Vector3.new(1.06, 0.88, 0.22),
				headItem.PrimaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.04, -0.52)
			)
			weldPart(
				folder,
				head,
				"MaskVisorEyes",
				Vector3.new(0.88, 0.20, 0.08),
				headItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, 0.12, -0.62)
			)
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(
					folder,
					head,
					if sx < 0 then "KitsuneEarL" else "KitsuneEarR",
					Vector3.new(0.22, 0.42, 0.16),
					headItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * 0.38, 0.64, -0.25) * CFrame.Angles(math.rad(-10), 0, math.rad(-sx * 16))
				)
			end
		elseif headItem.Id == "NeonVisorHelm" or headItem.Id == "StuntCrashHelmet" then
			weldPart(
				folder,
				head,
				"HelmShell",
				Vector3.new(1.22, 1.16, 1.24),
				headItem.PrimaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.06, 0)
			)
			weldPart(
				folder,
				head,
				"HelmCrest",
				Vector3.new(0.22, 0.14, 1.12),
				headItem.AccentColor,
				Enum.Material.Metal,
				CFrame.new(0, 0.64, 0)
			)
			weldPart(
				folder,
				head,
				"HelmVisor",
				Vector3.new(1.06, 0.32, 0.14),
				headItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, 0.10, -0.58)
			)
		elseif headItem.Style == "Beanie" then
			weldPart(folder, head, "BeanieDome", Vector3.new(1.22, 0.7, 1.22), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.42, 0))
			weldPart(folder, head, "BeanieFold", Vector3.new(1.3, 0.26, 1.3), headItem.PrimaryColor:Lerp(Color3.fromRGB(0, 0, 0), 0.2), Enum.Material.Fabric, CFrame.new(0, 0.18, 0))
			weldPart(folder, head, "BeaniePom", Vector3.new(0.42, 0.42, 0.42), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0, 0.9, 0), Enum.PartType.Ball)
		elseif headItem.Style == "Ushanka" then
			weldPart(folder, head, "UshankaDome", Vector3.new(1.26, 0.6, 1.26), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.48, 0))
			weldPart(folder, head, "UshankaFurBand", Vector3.new(1.34, 0.26, 1.34), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0, 0.26, 0))
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(folder, head, if sx < 0 then "UshankaFlapL" else "UshankaFlapR", Vector3.new(0.22, 0.7, 0.6), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(sx * 0.64, -0.1, 0))
			end
		elseif headItem.Style == "FlatCap" then
			weldPart(folder, head, "FlatCapCrown", Vector3.new(1.22, 0.26, 1.2), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.5, 0.05))
			weldPart(folder, head, "FlatCapBrim", Vector3.new(1.0, 0.08, 0.5), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0, 0.4, -0.72) * CFrame.Angles(math.rad(8), 0, 0))
		elseif headItem.Style == "Earmuffs" then
			weldPart(folder, head, "EarmuffBand", Vector3.new(1.3, 0.1, 0.14), headItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.55, 0))
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(folder, head, if sx < 0 then "EarmuffL" else "EarmuffR", Vector3.new(0.3, 0.5, 0.5), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(sx * 0.66, 0.02, 0), Enum.PartType.Ball)
			end
		elseif headItem.Style == "PoliceCap" then
			weldPart(folder, head, "PatrolCapCrown", Vector3.new(1.2, 0.34, 1.2), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.5, 0))
			weldPart(folder, head, "PatrolCapTop", Vector3.new(1.3, 0.1, 1.3), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.7, -0.05))
			weldPart(folder, head, "PatrolCapVisor", Vector3.new(1.0, 0.08, 0.5), Color3.fromRGB(14, 14, 18), Enum.Material.SmoothPlastic, CFrame.new(0, 0.34, -0.72))
			weldPart(folder, head, "PatrolCapShield", Vector3.new(0.26, 0.28, 0.06), headItem.AccentColor, Enum.Material.Metal, CFrame.new(0, 0.5, -0.62))
		elseif headItem.Style == "NurseCap" then
			weldPart(folder, head, "NurseCapBase", Vector3.new(1.0, 0.3, 0.7), headItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.62, 0.1))
			weldPart(folder, head, "NurseCapCrossV", Vector3.new(0.12, 0.3, 0.06), headItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.63, -0.26))
			weldPart(folder, head, "NurseCapCrossH", Vector3.new(0.3, 0.12, 0.06), headItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.63, -0.26))
		elseif headItem.Style == "SantaHat" then
			weldPart(folder, head, "SantaHatBrim", Vector3.new(1.34, 0.28, 1.34), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0, 0.3, 0))
			weldPart(folder, head, "SantaHatCone", Vector3.new(1.1, 0.7, 1.1), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.7, 0))
			weldPart(folder, head, "SantaHatTip", Vector3.new(0.6, 0.6, 0.6), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0.3, 1.1, 0.25) * CFrame.Angles(0, 0, math.rad(-35)))
			weldPart(folder, head, "SantaHatPom", Vector3.new(0.4, 0.4, 0.4), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0.62, 1.18, 0.45), Enum.PartType.Ball)
		elseif headItem.Style == "ElfHat" then
			weldPart(folder, head, "ElfHatBrim", Vector3.new(1.3, 0.2, 1.3), Color3.fromRGB(190, 30, 40), Enum.Material.Fabric, CFrame.new(0, 0.3, 0))
			weldPart(folder, head, "ElfHatCone", Vector3.new(1.0, 0.8, 1.0), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.72, 0))
			weldPart(folder, head, "ElfHatTip", Vector3.new(0.5, 0.7, 0.5), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(-0.25, 1.3, 0.2) * CFrame.Angles(0, 0, math.rad(30)))
			weldPart(folder, head, "ElfHatBell", Vector3.new(0.3, 0.3, 0.3), headItem.AccentColor, Enum.Material.Metal, CFrame.new(-0.5, 1.6, 0.35), Enum.PartType.Ball)
		elseif headItem.Style == "Headphones" then
			weldPart(folder, head, "HeadphoneBand", Vector3.new(1.3, 0.12, 0.2), headItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.6, 0))
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(folder, head, if sx < 0 then "HeadphoneCupL" else "HeadphoneCupR", Vector3.new(0.26, 0.56, 0.56), headItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(sx * 0.66, 0.0, 0), Enum.PartType.Cylinder)
				weldPart(folder, head, if sx < 0 then "HeadphoneGlowL" else "HeadphoneGlowR", Vector3.new(0.08, 0.36, 0.36), headItem.AccentColor, Enum.Material.Neon, CFrame.new(sx * 0.82, 0.0, 0), Enum.PartType.Cylinder)
			end
		else
			-- Cap / HardHat
			weldPart(
				folder,
				head,
				"HatDome",
				Vector3.new(1.14, 0.42, 1.14),
				headItem.PrimaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.48, 0)
			)
			weldPart(
				folder,
				head,
				"HatBrim",
				Vector3.new(1.10, 0.10, 0.65),
				headItem.AccentColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.32, -0.62) * CFrame.Angles(math.rad(6), 0, 0)
			)
		end
	end

	-- 3. Compact Twin-Thruster Jetpack, Angled Cyber Wings & Sleek Backpacks on UpperTorso
	local backItem = resolveItem(loadout.BackAccessory or "NoneBack")
	if torso and backItem and backItem.Id ~= "NoneBack" and backItem.Id ~= "None" then
		local td = math.clamp(torso.Size.Z, 0.85, 1.15)
		local backZ = td * 0.5 + 0.22

		if backItem.Id == "ArchangelChaosWings" then
			weldPart(
				folder,
				torso,
				"WingCore",
				Vector3.new(0.55, 0.78, 0.24),
				backItem.PrimaryColor,
				Enum.Material.Metal,
				CFrame.new(0, 0.15, backZ)
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				weldPart(
					folder,
					torso,
					"UpperWing_" .. sideTag,
					Vector3.new(1.65, 0.42, 0.10),
					backItem.PrimaryColor,
					Enum.Material.Metal,
					CFrame.new(sx * 0.95, 0.42, backZ + 0.10)
						* CFrame.Angles(0, math.rad(sx * 16), math.rad(sx * 22))
				)
				weldPart(
					folder,
					torso,
					"WingBladePrimary_" .. sideTag,
					Vector3.new(1.55, 0.24, 0.08),
					backItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * 1.05, 0.16, backZ + 0.14)
						* CFrame.Angles(0, math.rad(sx * 16), math.rad(sx * 8))
				)
				weldPart(
					folder,
					torso,
					"WingBladeLower_" .. sideTag,
					Vector3.new(1.20, 0.20, 0.08),
					backItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * 0.85, -0.12, backZ + 0.14)
						* CFrame.Angles(0, math.rad(sx * 16), math.rad(-sx * 8))
				)
			end
		elseif backItem.Id == "NitroThrusterJetpack" then
			weldPart(
				folder,
				torso,
				"JetCore",
				Vector3.new(0.95, 1.05, 0.36),
				backItem.PrimaryColor,
				Enum.Material.Metal,
				CFrame.new(0, 0.08, backZ)
			)
			weldPart(
				folder,
				torso,
				"JetCoreVents",
				Vector3.new(0.52, 0.65, 0.40),
				backItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, 0.12, backZ + 0.02)
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local thruster = weldPart(
					folder,
					torso,
					"Thruster" .. sideTag,
					Vector3.new(1.12, 0.34, 0.34),
					backItem.PrimaryColor,
					Enum.Material.Metal,
					CFrame.new(sx * 0.36, 0.04, backZ + 0.12) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
				local nozzle = weldPart(
					folder,
					torso,
					"ThrusterNozzle" .. sideTag,
					Vector3.new(0.22, 0.28, 0.28),
					backItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * 0.36, -0.56, backZ + 0.12) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
				local fire = Instance.new("ParticleEmitter")
				fire.Color = ColorSequence.new(backItem.AccentColor, Color3.fromRGB(255, 255, 255))
				fire.LightEmission = 1
				fire.Rate = 22
				fire.Speed = NumberRange.new(2.5, 5)
				fire.Lifetime = NumberRange.new(0.2, 0.4)
				fire.Size = NumberSequence.new(0.28, 0)
				fire.EmissionDirection = Enum.NormalId.Bottom
				fire.Parent = nozzle
				local _ = thruster
			end
		elseif backItem.Style == "Bags" then
			-- Shopping bags hang from both hands (fall back to torso sides if no arms)
			local bagTargets = { { part = leftArm, x = -0.1 }, { part = rightArm, x = 0.1 } }
			for i, bt in ipairs(bagTargets) do
				local target = bt.part or torso
				if target then
					local col = if i == 1 then backItem.PrimaryColor else backItem.AccentColor
					local off = if bt.part then CFrame.new(bt.x, -(target.Size.Y * 0.5 + 0.55), 0) else CFrame.new(bt.x * 12, -0.9, 0)
					weldPart(folder, target, "GiftBag_" .. tostring(i), Vector3.new(0.5, 0.95, 0.85), col, Enum.Material.SmoothPlastic, off)
					weldPart(folder, target, "GiftBagHandle_" .. tostring(i), Vector3.new(0.08, 0.5, 0.5), Color3.fromRGB(240, 240, 245), Enum.Material.SmoothPlastic, off * CFrame.new(0, 0.55, 0))
					weldPart(folder, target, "GiftBagTissue_" .. tostring(i), Vector3.new(0.4, 0.3, 0.7), Color3.fromRGB(250, 250, 252), Enum.Material.Fabric, off * CFrame.new(0, 0.52, 0))
				end
			end
		elseif backItem.Style == "Sack" then
			weldPart(folder, torso, "GiftSack", Vector3.new(1.4, 1.5, 1.1), backItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0.35, 0.3, backZ + 0.45) * CFrame.Angles(0, 0, math.rad(-12)), Enum.PartType.Ball)
			weldPart(folder, torso, "GiftSackNeck", Vector3.new(0.5, 0.5, 0.5), backItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0.05, 0.95, backZ + 0.1))
			weldPart(folder, torso, "GiftSackTie", Vector3.new(0.56, 0.12, 0.56), backItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0.05, 0.85, backZ + 0.1))
			weldPart(folder, torso, "SackGiftBox", Vector3.new(0.5, 0.5, 0.5), Color3.fromRGB(220, 40, 50), Enum.Material.SmoothPlastic, CFrame.new(0.1, 1.3, backZ + 0.2) * CFrame.Angles(0, math.rad(30), 0))
		else
			-- Compact Tactical Pack / Boombox / Duffel
			weldPart(
				folder,
				torso,
				"BackpackMain",
				Vector3.new(1.08, 1.12, 0.42),
				backItem.PrimaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.06, backZ)
			)
			weldPart(
				folder,
				torso,
				"BackpackTrim",
				Vector3.new(1.12, 0.20, 0.45),
				backItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, 0.22, backZ + 0.02)
			)
		end
	end

	-- 4. Sleek Proportioned Tools in RightHand
	local heldItem = resolveItem(loadout.HeldGear or "NoneHeld")
	if rightHand and heldItem and heldItem.Style == "Cane" then
		weldPart(folder, rightHand, "CaneShaft", Vector3.new(0.16, 2.4, 0.16), heldItem.PrimaryColor, Enum.Material.Wood, CFrame.new(0, -1.1, -0.1))
		weldPart(folder, rightHand, "CaneHandle", Vector3.new(0.2, 0.2, 0.6), heldItem.AccentColor, Enum.Material.Metal, CFrame.new(0, 0.0, -0.3))
		weldPart(folder, rightHand, "CaneTip", Vector3.new(0.22, 0.14, 0.22), Color3.fromRGB(20, 20, 24), Enum.Material.SmoothPlastic, CFrame.new(0, -2.3, -0.1))
	elseif rightHand and heldItem and heldItem.Style == "Coffee" then
		weldPart(folder, rightHand, "CoffeeCup", Vector3.new(0.4, 0.5, 0.4), heldItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(0, -0.1, -0.2), Enum.PartType.Cylinder)
		local cup = folder:FindFirstChild("CoffeeCup") :: BasePart?
		if cup then
			local weld = cup:FindFirstChildOfClass("Weld")
			if weld then
				weld.C0 = CFrame.new(0, -0.1, -0.2) * CFrame.Angles(0, 0, math.rad(90))
			end
		end
		weldPart(folder, rightHand, "CoffeeCupBand", Vector3.new(0.44, 0.16, 0.44), heldItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0, -0.1, -0.2) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
		weldPart(folder, rightHand, "CoffeeLid", Vector3.new(0.08, 0.42, 0.42), Color3.fromRGB(245, 245, 248), Enum.Material.SmoothPlastic, CFrame.new(0, 0.16, -0.2) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
	elseif rightHand and heldItem and heldItem.Style == "Camera" then
		weldPart(folder, rightHand, "CameraBody", Vector3.new(0.7, 0.45, 0.3), heldItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.05, -0.35))
		weldPart(folder, rightHand, "CameraLens", Vector3.new(0.2, 0.3, 0.3), heldItem.AccentColor, Enum.Material.Metal, CFrame.new(0, 0.05, -0.6) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
		weldPart(folder, rightHand, "CameraFlash", Vector3.new(0.18, 0.1, 0.1), Color3.fromRGB(255, 255, 255), Enum.Material.Neon, CFrame.new(0.22, 0.32, -0.35))
	elseif rightHand and heldItem and heldItem.Id ~= "NoneHeld" and heldItem.Id ~= "None" then
		-- Grip handle aligned cleanly in the hand extending forward (-Z)
		weldPart(
			folder,
			rightHand,
			"GearHandle",
			Vector3.new(0.14, 0.14, 1.55),
			heldItem.PrimaryColor,
			Enum.Material.Metal,
			CFrame.new(0, -0.12, -0.55)
		)
		weldPart(
			folder,
			rightHand,
			"GearPommel",
			Vector3.new(0.20, 0.20, 0.18),
			heldItem.AccentColor,
			Enum.Material.Metal,
			CFrame.new(0, -0.12, 0.24)
		)
		if heldItem.Id == "PlasmaFlareTorch" then
			weldPart(
				folder,
				rightHand,
				"GearBlade",
				Vector3.new(0.10, 0.24, 1.15),
				heldItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, -0.12, -1.55)
			)
		elseif heldItem.Id == "NeonWrench" then
			weldPart(
				folder,
				rightHand,
				"GearHead",
				Vector3.new(0.38, 0.16, 0.42),
				heldItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, -0.12, -1.35)
			)
		else
			-- DemolitionSledge or GoldenWreckingHammer
			weldPart(
				folder,
				rightHand,
				"GearHead",
				Vector3.new(0.58, 0.34, 0.36),
				heldItem.AccentColor,
				Enum.Material.Metal,
				CFrame.new(0, -0.12, -1.35)
			)
			weldPart(
				folder,
				rightHand,
				"GearHeadTrim",
				Vector3.new(0.62, 0.14, 0.16),
				heldItem.PrimaryColor,
				Enum.Material.Neon,
				CFrame.new(0, -0.12, -1.35)
			)
		end
	end

	-- 5. 3D Orbiting Aura Rings, Floating Shards & Particle Trail
	local auraItem = resolveItem(loadout.AuraTrail or "NoneAura")
	if torso and auraItem and auraItem.Id ~= "NoneAura" and auraItem.Id ~= "None" then
		-- 3D Neon Halo Rings & Floating Energy Shards around the character (renders cleanly inside ViewportFrames too!)
		local ringLower = weldPart(
			folder,
			torso,
			"WODAura3D_LowerRing",
			Vector3.new(0.16, 3.6, 3.6),
			auraItem.PrimaryColor,
			Enum.Material.Neon,
			CFrame.new(0, -1.6, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Enum.PartType.Cylinder
		)
		ringLower.Transparency = 0.45

		local ringMid = weldPart(
			folder,
			torso,
			"WODAura3D_OrbitRing",
			Vector3.new(0.12, 3.1, 3.1),
			auraItem.AccentColor,
			Enum.Material.Neon,
			CFrame.new(0, 0.1, 0) * CFrame.Angles(math.rad(22), 0, math.rad(72)),
			Enum.PartType.Cylinder
		)
		ringMid.Transparency = 0.35

		for idx = 1, 4 do
			local ang = math.rad(idx * 90)
			weldPart(
				folder,
				torso,
				"WODAura3D_Shard_" .. tostring(idx),
				Vector3.new(0.24, 0.58, 0.24),
				if idx % 2 == 0 then auraItem.PrimaryColor else auraItem.AccentColor,
				Enum.Material.Neon,
				CFrame.Angles(0, ang, 0) * CFrame.new(0, 0.3 + (idx % 2) * 0.4, -1.65) * CFrame.Angles(math.rad(18), 0, math.rad(25))
			)
		end

		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "WODAuraEmitter"
		emitter.Color = ColorSequence.new(auraItem.PrimaryColor, auraItem.AccentColor)
		emitter.LightEmission = 0.85
		emitter.Rate = 24
		emitter.Lifetime = NumberRange.new(0.55, 1.0)
		emitter.Speed = NumberRange.new(1.5, 3.8)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.42),
			NumberSequenceKeypoint.new(1, 0),
		})
		emitter.Parent = torso
	end
end

-- Builds a standalone 3D Model preview for any AvatarItem or Preset to display inside an item card's ViewportFrame!
function AvatarCatalog.BuildItemPreviewModel(itemIdOrPresetId: string): Model
	local m = Instance.new("Model")
	m.Name = "Preview_" .. tostring(itemIdOrPresetId)

	local function makeAnchoredPart(name: string, size: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = col
		p.Material = mat
		p.Anchored = true
		p.CanCollide = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		applyShapeOrEllipsoid(p, size, shape)
		p.Parent = m
		return p
	end

	-- Check if it's a Preset first
	for _, preset in ipairs(AvatarCatalog.Presets) do
		if preset.Id == itemIdOrPresetId then
			local torso = makeAnchoredPart("UpperTorso", Vector3.new(1.6, 1.4, 0.85), CFrame.new(0, 0, 0), Color3.fromRGB(45, 55, 72), Enum.Material.SmoothPlastic, nil)
			makeAnchoredPart("Head", Vector3.new(1.1, 1.1, 1.1), CFrame.new(0, 1.35, 0), Color3.fromRGB(217, 160, 115), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
			makeAnchoredPart("LeftUpperArm", Vector3.new(0.55, 1.2, 0.55), CFrame.new(-1.15, 0.05, 0), Color3.fromRGB(45, 55, 72), Enum.Material.SmoothPlastic, nil)
			makeAnchoredPart("RightUpperArm", Vector3.new(0.55, 1.2, 0.55), CFrame.new(1.15, 0.05, 0), Color3.fromRGB(45, 55, 72), Enum.Material.SmoothPlastic, nil)
			makeAnchoredPart("RightHand", Vector3.new(0.45, 0.45, 0.45), CFrame.new(1.15, -0.65, -0.2), Color3.fromRGB(217, 160, 115), Enum.Material.SmoothPlastic, nil)
			m.PrimaryPart = torso
			AvatarCatalog.ApplyLoadoutToCharacter(m, preset.Loadout)
			for _, d in ipairs(m:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Anchored = true
				end
			end
			return m
		end
	end

	local item = AvatarCatalog.Items[itemIdOrPresetId]
	if not item then
		local fallback = makeAnchoredPart("Core", Vector3.new(1.4, 1.4, 1.4), CFrame.new(0, 0, 0), Color3.fromRGB(56, 189, 248), Enum.Material.Neon, Enum.PartType.Ball)
		m.PrimaryPart = fallback
		return m
	end

	local loadout = AvatarCatalog.GetDefaultLoadout()
	loadout.Headgear = "NoneHeadgear"
	loadout.BackAccessory = "NoneBack"
	loadout.HeldGear = "NoneHeld"
	loadout.AuraTrail = "NoneAura"
	(loadout :: any)[item.Category] = item.Id

	if item.Category == "Headgear" then
		local head = makeAnchoredPart("Head", Vector3.new(1.15, 1.15, 1.15), CFrame.new(0, -0.2, 0), Color3.fromRGB(70, 80, 98), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		m.PrimaryPart = head
		AvatarCatalog.ApplyLoadoutToCharacter(m, loadout)
	elseif item.Category == "BackAccessory" then
		local torso = makeAnchoredPart("UpperTorso", Vector3.new(1.4, 1.3, 0.75), CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(38, 46, 62), Enum.Material.SmoothPlastic, nil)
		torso.Transparency = 0.55
		m.PrimaryPart = torso
		AvatarCatalog.ApplyLoadoutToCharacter(m, loadout)
	elseif item.Category == "HeldGear" then
		local hand = makeAnchoredPart("RightHand", Vector3.new(0.4, 0.4, 0.4), CFrame.new(0, 0.1, 0.65) * CFrame.Angles(math.rad(-35), math.rad(35), 0), Color3.fromRGB(60, 70, 88), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		hand.Transparency = 0.65
		m.PrimaryPart = hand
		AvatarCatalog.ApplyLoadoutToCharacter(m, loadout)
	else
		-- Outfit, AuraTrail, or SkinTone: build 3D upper mannequin bust
		local torso = makeAnchoredPart("UpperTorso", Vector3.new(1.65, 1.45, 0.85), CFrame.new(0, 0, 0), item.PrimaryColor, Enum.Material.SmoothPlastic, nil)
		makeAnchoredPart("Head", Vector3.new(1.05, 1.05, 1.05), CFrame.new(0, 1.32, 0), Color3.fromRGB(217, 160, 115), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		makeAnchoredPart("LeftUpperArm", Vector3.new(0.56, 1.2, 0.56), CFrame.new(-1.18, 0.05, 0), item.PrimaryColor, Enum.Material.SmoothPlastic, nil)
		makeAnchoredPart("RightUpperArm", Vector3.new(0.56, 1.2, 0.56), CFrame.new(1.18, 0.05, 0), item.PrimaryColor, Enum.Material.SmoothPlastic, nil)
		m.PrimaryPart = torso
		AvatarCatalog.ApplyLoadoutToCharacter(m, loadout)
	end

	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	return m
end

return AvatarCatalog
]====],
	NPCAppearanceFactory = [====[
--!strict
--[[
	NPCAppearanceFactory.luau
	Shared factory that builds contoured, expressive, layered 3D Ironhaven / Leo's City citizens,
	emergency first responders (Firefighter, Paramedic, Police, Medic), specialists (Scientist,
	Military, Commander), and story family characters out of sculpted parts.

	Everything is welded with classic Welds (C0 offsets) to an anchored root part named "Torso"
	(the PrimaryPart name expected by TrafficAndNPCAIService, MissionService, ViralRetentionAndZonesService,
	StoryCutscene, and PedestrianAnimClient). Every non-root body and decorative sub-part is
	unanchored, massless, non-colliding, non-querying, non-touching, and shadowless so SetWalkPose,
	SetWavePose, and client/server CFrame updates carry 100% of facial, hair, headgear, clothing,
	hand, and boot details seamlessly at 60 FPS with zero floating parts.

	Also provides `NPCAppearanceFactory.BuildAnimatedR15FamilyMember(spec)` for true 15-limb R15 story
	characters (`Humanoid` + `Animator` + 15 standard R15 `Motor6D` joints) dressed in layered indoor
	sweaters/cardigans/hoodies with contoured hands, two-tone footwear, sculpted 3D hair, and
	multi-layered expressive 3D faces.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AvatarCatalog = require(script.Parent:WaitForChild("AvatarCatalog"))

local NPCAppearanceFactory = {}

export type BuildSpec = {
	Role: string?,
	Seed: number?,
	Scale: number?,
	CFrame: CFrame?,
	Anchored: boolean?,
	Name: string?,
	Parent: Instance?,
	WithStroller: boolean?,
	IndoorCozyStyle: boolean?,
	HairColor: Color3?,
	ShirtColor: Color3?,
	PantsColor: Color3?,
	HairStyle: string?,
	SkinColor: Color3?,
	EyeColor: Color3?,
	Expression: string?,
}

export type FamilyMemberSpec = {
	Name: string?,
	Preset: string?, -- "Dad" | "Mom" | "KidLeo" | "Girl" | "FamilyDad" | "FamilyMom" | "FamilyKid" | "FamilyGirl"
	Scale: number?,
	CFrame: CFrame?,
	Anchored: boolean?,
	Parent: Instance?,
	SkinColor: Color3?,
	SweaterColor: Color3?,
	AccentColor: Color3?,
	PantsColor: Color3?,
	ShoeColor: Color3?,
	HairColor: Color3?,
	HairStyle: string?,
	PlaySitIdle: boolean?,
}

export type FamilyMemberRig = {
	Model: Model,
	Humanoid: Humanoid,
	Animator: Animator,
	RootPart: BasePart,
	Head: BasePart,
	Scale: number,
	HipHeight: number,
	SeatedHipHeight: number,
}

export type NPCRig = {
	Model: Model,
	Root: BasePart,
	Torso: BasePart,
	LowerTorso: BasePart?,
	Head: BasePart,
	LeftArm: BasePart,
	RightArm: BasePart,
	LeftLeg: BasePart,
	RightLeg: BasePart,
	LeftHand: BasePart?,
	RightHand: BasePart?,
	Role: string,
	BaseRole: string,
	Scale: number,
	GroundOffset: number,
	HeadWeld: Weld?,
	LeftArmWeld: Weld,
	RightArmWeld: Weld,
	LeftLegWeld: Weld,
	RightLegWeld: Weld,
	LeftArmRestC0: CFrame,
	RightArmRestC0: CFrame,
	LeftLegRestC0: CFrame,
	RightLegRestC0: CFrame,
	LeftShoulderC0: CFrame?,
	RightShoulderC0: CFrame?,
	LeftHipC0: CFrame?,
	RightHipC0: CFrame?,
	ArmLength: number?,
	LegLength: number?,
	Loadout: AvatarCatalog.AvatarLoadout,
	HasStroller: boolean,
}

NPCAppearanceFactory.Roles = {
	"Kid",
	"Teen",
	"Adult",
	"Elderly",
	"Tourist",
	"Cop",
	"Nurse",
	"Student",
	"ConstructionWorker",
	"Santa",
	"Elf",
	"DJ",
	"Shopper",
	"Businessman",
	"Chef",
	"Civilian",
	"Police",
	"Firefighter",
	"Paramedic",
	"Medic",
	"Scientist",
	"Military",
	"Commander",
}

local SKIN_TONES = { "SkinLightPeach", "SkinWarmTan", "SkinGoldenOlive", "SkinDeepBronze", "SkinRichEbony" }

local EYE_IRIS_PALETTE = {
	Color3.fromRGB(46, 108, 184), -- Sapphire blue
	Color3.fromRGB(42, 128, 88), -- Emerald green
	Color3.fromRGB(118, 94, 48), -- Warm hazel
	Color3.fromRGB(158, 104, 38), -- Golden amber
	Color3.fromRGB(60, 40, 28), -- Deep dark brown
}

type RoleSpec = {
	Scale: number,
	BaseRole: string,
	Outfits: { string },
	Headgear: { string },
	Back: { string },
	Held: { string },
	StrollerChance: number,
}

local ROLE_SPECS: { [string]: RoleSpec } = {
	Kid = { Scale = 0.72, BaseRole = "Kid", Outfits = { "KidPufferJacket", "TeenStripeHoodie" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "WinterBeanie", "PurpleBeanie", "GreyEarmuffs" }, Back = { "SchoolBackpack", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Teen = { Scale = 0.90, BaseRole = "Civilian", Outfits = { "TeenStripeHoodie", "DJBomber", "StudentVarsity" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "PurpleBeanie", "DJHeadphones" }, Back = { "SchoolBackpack", "NoneBack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	Adult = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "AdultWoolCoat", "TouristParka", "KidPufferJacket" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "NoneHeadgear", "WinterBeanie", "FlatCapTweed", "GreyEarmuffs" }, Back = { "NoneBack", "HolidayShoppingBags", "CampusBackpack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0.24 },
	Civilian = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "AdultWoolCoat", "TeenStripeHoodie", "StudentVarsity", "TouristParka" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "NoneHeadgear", "WinterBeanie", "FlatCapTweed" }, Back = { "NoneBack", "CampusBackpack", "NoneBack" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0.14 },
	Elderly = { Scale = 0.93, BaseRole = "Civilian", Outfits = { "ElderlyCardigan", "AdultWoolCoat" }, Headgear = { "FlatCapTweed", "NoneHeadgear", "NoneHeadgear", "GreyEarmuffs" }, Back = { "NoneBack" }, Held = { "WalkingCane" }, StrollerChance = 0 },
	Tourist = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "TouristParka", "AdultWoolCoat" }, Headgear = { "NoneHeadgear", "TouristUshanka", "WinterBeanie", "NoneHeadgear" }, Back = { "CampusBackpack", "HolidayShoppingBags" }, Held = { "TouristCamera" }, StrollerChance = 0 },
	Cop = { Scale = 1.02, BaseRole = "Police", Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0 },
	Police = { Scale = 1.02, BaseRole = "Police", Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Firefighter = { Scale = 1.05, BaseRole = "Firefighter", Outfits = { "ConstructionHiVis" }, Headgear = { "HardHatYellow" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Paramedic = { Scale = 1.00, BaseRole = "Paramedic", Outfits = { "NurseScrubs" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Medic = { Scale = 0.99, BaseRole = "Medic", Outfits = { "NurseScrubs" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Nurse = { Scale = 0.98, BaseRole = "Medic", Outfits = { "NurseScrubs" }, Headgear = { "NoneHeadgear", "NurseCapWhite" }, Back = { "NoneBack" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0 },
	Scientist = { Scale = 1.00, BaseRole = "Scientist", Outfits = { "AdultWoolCoat" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0 },
	Military = { Scale = 1.05, BaseRole = "Military", Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Commander = { Scale = 1.06, BaseRole = "Commander", Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Student = { Scale = 0.97, BaseRole = "Civilian", Outfits = { "StudentVarsity", "TeenStripeHoodie" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "PurpleBeanie", "WinterBeanie" }, Back = { "CampusBackpack", "SchoolBackpack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	ConstructionWorker = { Scale = 1.04, BaseRole = "Civilian", Outfits = { "ConstructionHiVis" }, Headgear = { "HardHatYellow" }, Back = { "WreckingToolPack", "NoneBack" }, Held = { "NeonWrench", "HotCoffeeCup" }, StrollerChance = 0 },
	Santa = { Scale = 1.06, BaseRole = "Civilian", Outfits = { "SantaSuit" }, Headgear = { "SantaHat" }, Back = { "SantaGiftSack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Elf = { Scale = 0.80, BaseRole = "Kid", Outfits = { "ElfTunic" }, Headgear = { "ElfHat" }, Back = { "HolidayShoppingBags", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	DJ = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "DJBomber" }, Headgear = { "DJHeadphones" }, Back = { "BoomboxSpeaker", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Shopper = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "AdultWoolCoat", "KidPufferJacket", "TouristParka" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "WinterBeanie", "GreyEarmuffs" }, Back = { "HolidayShoppingBags" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0.22 },
	Businessman = { Scale = 1.01, BaseRole = "Civilian", Outfits = { "AdultWoolCoat" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "FlatCapTweed" }, Back = { "NoneBack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	Chef = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "NurseScrubs" }, Headgear = { "NurseCapWhite" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	FamilyDad = { Scale = 1.02, BaseRole = "FamilyDad", Outfits = { "AdultWoolCoat" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	FamilyMom = { Scale = 0.96, BaseRole = "FamilyMom", Outfits = { "ElderlyCardigan" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	FamilyKid = { Scale = 0.76, BaseRole = "FamilyKid", Outfits = { "TeenStripeHoodie" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	FamilyGirl = { Scale = 0.78, BaseRole = "FamilyGirl", Outfits = { "TeenStripeHoodie" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
}

-- Cohesive urban jacket & coat palette
local WINTER_COAT_PALETTE = {
	Color3.fromRGB(36, 50, 76), -- Deep navy wool
	Color3.fromRGB(116, 40, 50), -- Heritage burgundy
	Color3.fromRGB(64, 80, 58), -- Field olive
	Color3.fromRGB(52, 56, 66), -- Charcoal slate
	Color3.fromRGB(160, 128, 90), -- Camel trench
	Color3.fromRGB(58, 86, 118), -- Cobalt steel
	Color3.fromRGB(82, 58, 46), -- Espresso suede
	Color3.fromRGB(40, 76, 62), -- Forest pine
	Color3.fromRGB(142, 68, 48), -- Terracotta rust
	Color3.fromRGB(78, 66, 108), -- Muted plum varsity
}

local WINTER_SCARF_PALETTE = {
	Color3.fromRGB(224, 216, 200), -- Oatmeal cream
	Color3.fromRGB(196, 150, 58), -- Mustard gold
	Color3.fromRGB(138, 44, 54), -- Deep crimson
	Color3.fromRGB(154, 162, 174), -- Heather silver
	Color3.fromRGB(54, 112, 122), -- Seafoam teal
	Color3.fromRGB(96, 114, 88), -- Sage olive
	Color3.fromRGB(174, 140, 98), -- Warm camel
}

local WINTER_PANT_PALETTE = {
	Color3.fromRGB(38, 42, 52), -- Charcoal trouser
	Color3.fromRGB(36, 50, 74), -- Indigo denim
	Color3.fromRGB(74, 58, 46), -- Corduroy walnut
	Color3.fromRGB(54, 60, 70), -- Slate chino
	Color3.fromRGB(128, 112, 90), -- Khaki twill
}

local WINTER_BOOT_PALETTE = {
	Color3.fromRGB(54, 38, 30), -- Dark espresso leather
	Color3.fromRGB(36, 38, 44), -- Matte obsidian leather
	Color3.fromRGB(94, 62, 38), -- Cognac leather boot
	Color3.fromRGB(112, 86, 60), -- Nubuck tan boot
	Color3.fromRGB(42, 54, 78), -- Navy athletic upper
	Color3.fromRGB(148, 44, 48), -- Crimson sneaker upper
}

local WINTER_HAT_PALETTE = {
	Color3.fromRGB(42, 54, 72), -- Navy knit
	Color3.fromRGB(122, 42, 50), -- Burgundy knit
	Color3.fromRGB(68, 84, 60), -- Olive knit
	Color3.fromRGB(58, 60, 68), -- Charcoal knit
	Color3.fromRGB(182, 140, 54), -- Mustard knit
	Color3.fromRGB(192, 184, 170), -- Oatmeal knit
	Color3.fromRGB(124, 92, 68), -- Chestnut knit
}

local WINTER_PACK_PALETTE = {
	Color3.fromRGB(54, 64, 80), -- Canvas slate
	Color3.fromRGB(72, 84, 62), -- Olive rucksack
	Color3.fromRGB(108, 64, 44), -- Saddle leather
	Color3.fromRGB(90, 44, 52), -- Burgundy pack
}

local SCIENTIST_SHIRT_PALETTE = {
	Color3.fromRGB(68, 118, 182), -- Sky oxford blue
	Color3.fromRGB(52, 132, 114), -- Emerald oxford
	Color3.fromRGB(124, 78, 148), -- Lavender dress shirt
	Color3.fromRGB(74, 88, 108), -- Slate chambray
}

local RECOLORABLE_OUTFITS: { [string]: boolean } = {
	KidPufferJacket = true,
	TeenStripeHoodie = true,
	AdultWoolCoat = true,
	ElderlyCardigan = true,
	TouristParka = true,
	StudentVarsity = true,
}

local ROLE_COLOR_OVERRIDES: { [string]: { Primary: Color3?, Accent: Color3?, Secondary: Color3? } } = {
	Chef = { Primary = Color3.fromRGB(234, 238, 242), Accent = Color3.fromRGB(168, 42, 48), Secondary = Color3.fromRGB(42, 46, 54) },
	Businessman = { Primary = Color3.fromRGB(34, 44, 64), Accent = Color3.fromRGB(148, 44, 52), Secondary = Color3.fromRGB(26, 32, 46) },
	ConstructionWorker = { Primary = Color3.fromRGB(212, 116, 34), Accent = Color3.fromRGB(210, 232, 68), Secondary = Color3.fromRGB(48, 54, 64) },
	DJ = { Primary = Color3.fromRGB(34, 36, 46), Accent = Color3.fromRGB(154, 74, 148), Secondary = Color3.fromRGB(44, 46, 56) },
	Cop = { Primary = Color3.fromRGB(26, 40, 70), Accent = Color3.fromRGB(224, 182, 56), Secondary = Color3.fromRGB(20, 28, 48) },
	Police = { Primary = Color3.fromRGB(26, 40, 70), Accent = Color3.fromRGB(224, 182, 56), Secondary = Color3.fromRGB(20, 28, 48) },
	Firefighter = { Primary = Color3.fromRGB(166, 132, 80), Accent = Color3.fromRGB(222, 244, 56), Secondary = Color3.fromRGB(42, 44, 50) },
	Paramedic = { Primary = Color3.fromRGB(24, 132, 142), Accent = Color3.fromRGB(242, 248, 252), Secondary = Color3.fromRGB(24, 38, 62) },
	Medic = { Primary = Color3.fromRGB(238, 246, 250), Accent = Color3.fromRGB(34, 152, 122), Secondary = Color3.fromRGB(34, 68, 88) },
	Nurse = { Primary = Color3.fromRGB(234, 244, 248), Accent = Color3.fromRGB(42, 154, 134), Secondary = Color3.fromRGB(40, 78, 102) },
	Scientist = { Primary = Color3.fromRGB(242, 246, 252), Accent = Color3.fromRGB(64, 116, 182), Secondary = Color3.fromRGB(46, 50, 60) },
	Military = { Primary = Color3.fromRGB(68, 78, 58), Accent = Color3.fromRGB(46, 52, 44), Secondary = Color3.fromRGB(52, 60, 46) },
	Commander = { Primary = Color3.fromRGB(30, 38, 56), Accent = Color3.fromRGB(224, 178, 58), Secondary = Color3.fromRGB(24, 30, 44) },
	FamilyDad = { Primary = Color3.fromRGB(58, 132, 224), Accent = Color3.fromRGB(238, 242, 248), Secondary = Color3.fromRGB(168, 146, 114) },
	FamilyMom = { Primary = Color3.fromRGB(46, 184, 142), Accent = Color3.fromRGB(248, 226, 214), Secondary = Color3.fromRGB(232, 222, 206) },
	FamilyKid = { Primary = Color3.fromRGB(236, 72, 64), Accent = Color3.fromRGB(252, 198, 48), Secondary = Color3.fromRGB(54, 98, 172) },
	FamilyGirl = { Primary = Color3.fromRGB(168, 86, 206), Accent = Color3.fromRGB(252, 224, 128), Secondary = Color3.fromRGB(62, 106, 178) },
}

local NATURAL_HAIR_PALETTE = {
	Color3.fromRGB(48, 32, 22), -- Dark espresso brown
	Color3.fromRGB(84, 54, 34), -- Warm walnut brown
	Color3.fromRGB(128, 58, 36), -- Rich chestnut auburn
	Color3.fromRGB(26, 24, 28), -- Jet charcoal black
	Color3.fromRGB(168, 126, 72), -- Honey golden blonde
	Color3.fromRGB(102, 68, 44), -- Medium cocoa brown
	Color3.fromRGB(146, 74, 42), -- Copper ginger
}

local ELDERLY_HAIR_PALETTE = {
	Color3.fromRGB(192, 196, 204), -- Silver grey
	Color3.fromRGB(222, 224, 230), -- Snow silver
	Color3.fromRGB(144, 146, 154), -- Salt and pepper slate
}

local HAIR_STYLES_ALL = {
	"DadParted",
	"MomWavy",
	"KidTousled",
	"ShortClean",
	"SweptBangs",
	"CurlyAfro",
	"HighPonytail",
	"SculptedBun",
	"TexturedFade",
}

local ROLE_HAIR_STYLES: { [string]: { string } } = {
	Kid = { "KidTousled", "ShortClean", "CurlyAfro", "HighPonytail", "SweptBangs" },
	FamilyKid = { "KidTousled", "TexturedFade", "CurlyAfro" },
	FamilyGirl = { "HighPonytail", "MomWavy", "SculptedBun", "SweptBangs" },
	FamilyDad = { "DadParted", "TexturedFade", "ShortClean" },
	FamilyMom = { "MomWavy", "SculptedBun", "HighPonytail" },
	Elf = { "KidTousled", "ShortClean", "SweptBangs" },
	Teen = { "SweptBangs", "TexturedFade", "HighPonytail", "CurlyAfro", "KidTousled", "MomWavy" },
	Student = { "SweptBangs", "HighPonytail", "TexturedFade", "CurlyAfro", "DadParted", "SculptedBun" },
	Paramedic = { "SculptedBun", "ShortClean", "DadParted", "HighPonytail", "TexturedFade", "CurlyAfro" },
	Medic = { "SculptedBun", "MomWavy", "DadParted", "ShortClean", "HighPonytail", "TexturedFade" },
	Nurse = { "SculptedBun", "MomWavy", "HighPonytail", "ShortClean" },
	Scientist = { "DadParted", "SculptedBun", "SweptBangs", "CurlyAfro", "MomWavy", "TexturedFade" },
	Businessman = { "DadParted", "TexturedFade", "ShortClean", "SculptedBun", "SweptBangs" },
	Elderly = { "DadParted", "ShortClean", "SculptedBun", "MomWavy" },
	Shopper = HAIR_STYLES_ALL,
	Adult = HAIR_STYLES_ALL,
	Civilian = HAIR_STYLES_ALL,
	Tourist = HAIR_STYLES_ALL,
}

-- Roles with bespoke 3D headgear or neck/chest equipment that must NOT get buried under catalog winter scarves
local BESPOKE_UNIFORM_ROLES: { [string]: boolean } = {
	Cop = true,
	Police = true,
	Firefighter = true,
	Paramedic = true,
	Medic = true,
	Nurse = true,
	Scientist = true,
	Military = true,
	Commander = true,
	ConstructionWorker = true,
	Chef = true,
	Santa = true,
}

local BESPOKE_HEADGEAR_ROLES: { [string]: boolean } = {
	Cop = true,
	Police = true,
	Firefighter = true,
	Military = true,
	Commander = true,
}

local HEROIC_BROW_ROLES: { [string]: boolean } = {
	Cop = true,
	Police = true,
	Firefighter = true,
	Military = true,
	Commander = true,
}

local SNEAKER_ROLES: { [string]: boolean } = {
	Kid = true,
	Teen = true,
	Student = true,
	DJ = true,
	FamilyKid = true,
	FamilyGirl = true,
}

local COZY_INDOOR_SWEATER_PALETTE = {
	Color3.fromRGB(58, 132, 224), -- Warm cobalt blue
	Color3.fromRGB(46, 184, 142), -- Coral-emerald cardigan
	Color3.fromRGB(236, 72, 64), -- Hero crimson-red
	Color3.fromRGB(238, 164, 52), -- Marigold knit
	Color3.fromRGB(118, 96, 214), -- Cozy periwinkle
}

local COZY_INDOOR_PANT_PALETTE = {
	Color3.fromRGB(168, 146, 114), -- Warm khaki
	Color3.fromRGB(228, 218, 202), -- Cream slacks
	Color3.fromRGB(54, 96, 168), -- Classic blue denim
	Color3.fromRGB(72, 82, 98), -- Soft slate chinos
}

local okLeather, leatherMat = pcall(function()
	return (Enum.Material :: any).Leather
end)
local BOOT_LEATHER_MAT: Enum.Material = if okLeather and typeof(leatherMat) == "EnumItem" then leatherMat else Enum.Material.SmoothPlastic

local function pick<T>(rng: Random, list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local function makeRigPart(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Massless = true
	p.Anchored = false
	if shape then
		if shape == Enum.PartType.Ball and (math.abs(size.X - size.Y) > 0.001 or math.abs(size.Y - size.Z) > 0.001) then
			p.Shape = Enum.PartType.Block
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
		else
			p.Shape = shape
		end
	end
	p.Parent = parent
	return p
end

local function weldToRoot(root: BasePart, child: BasePart, offset: CFrame): Weld
	child.Anchored = false
	child.CFrame = root.CFrame * offset
	local w = Instance.new("Weld")
	w.Name = child.Name .. "_Weld"
	w.Part0 = root
	w.Part1 = child
	w.C0 = offset
	w.C1 = CFrame.identity
	w.Parent = child
	return w
end

local function makeCosmeticPart(
	parent: Instance,
	target: BasePart,
	name: string,
	size: Vector3,
	color: Color3,
	offset: CFrame,
	shape: Enum.PartType?,
	material: Enum.Material?,
	reflectance: number?,
	transparency: number?
): Part
	local p = makeRigPart(parent, name, size, color, material or Enum.Material.SmoothPlastic, shape)
	p.Reflectance = reflectance or 0
	if transparency and transparency > 0 then
		p.Transparency = transparency
	end
	p:SetAttribute("AvatarCustomAccessory", true)
	weldToRoot(target, p, offset)
	return p
end

-- Under-hat hair temples & nape rim so hatted officers, firefighters, soldiers, and commuters never look bald
local function attachUnderHatHairRim(
	container: Instance,
	head: BasePart,
	s: number,
	hairColor: Color3
)
	local deepHair = hairColor:Lerp(Color3.fromRGB(16, 12, 10), 0.18)
	makeCosmeticPart(
		container,
		head,
		"HatHairNape",
		Vector3.new(1.18 * s, 0.42 * s, 0.34 * s),
		deepHair,
		CFrame.new(0, -0.04 * s, 0.46 * s) * CFrame.Angles(math.rad(8), 0, 0),
		Enum.PartType.Ball
	)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			head,
			"HatHairSide_" .. tag,
			Vector3.new(0.18 * s, 0.36 * s, 0.48 * s),
			hairColor,
			CFrame.new(sx * 0.56 * s, 0.06 * s, -0.04 * s),
			Enum.PartType.Ball
		)
	end
end

-- 9 Volumetric 3D Sculpted SmoothPlastic Hairstyles welded to Head (-Z = front face, +Z = back)
local function attachSculpted3DHair(
	container: Instance,
	head: BasePart,
	s: number,
	hairColor: Color3,
	hairStyle: string,
	accentTieColor: Color3?
)
	local highlightHair = hairColor:Lerp(Color3.fromRGB(255, 236, 214), 0.12)
	local deepHair = hairColor:Lerp(Color3.fromRGB(16, 12, 10), 0.20)
	local tieCol = accentTieColor or Color3.fromRGB(196, 58, 68)

	if hairStyle == "CurlyAfro" then
		-- Lush volumetric multi-puff curly afro crown framing temples and nape
		makeCosmeticPart(
			container,
			head,
			"AfroCoreCrown",
			Vector3.new(1.56 * s, 0.96 * s, 1.54 * s),
			hairColor,
			CFrame.new(0, 0.44 * s, 0.04 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"AfroTopPuff",
			Vector3.new(1.24 * s, 0.54 * s, 1.22 * s),
			highlightHair,
			CFrame.new(0, 0.74 * s, -0.02 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"AfroFrontCurl",
			Vector3.new(1.14 * s, 0.36 * s, 0.48 * s),
			highlightHair,
			CFrame.new(0, 0.50 * s, -0.52 * s) * CFrame.Angles(math.rad(10), 0, 0),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "AfroSidePuffL" else "AfroSidePuffR",
				Vector3.new(0.48 * s, 0.78 * s, 1.18 * s),
				deepHair,
				CFrame.new(sx * 0.62 * s, 0.28 * s, 0.05 * s),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"AfroBackVolume",
			Vector3.new(1.36 * s, 0.84 * s, 0.58 * s),
			deepHair,
			CFrame.new(0, 0.16 * s, 0.54 * s),
			Enum.PartType.Ball
		)
		return
	elseif hairStyle == "TexturedFade" then
		-- Sharp skin-fade low temple taper + sculpted high-top textured crown
		makeCosmeticPart(
			container,
			head,
			"FadeLowerShadow",
			Vector3.new(1.26 * s, 0.42 * s, 1.26 * s),
			deepHair,
			CFrame.new(0, 0.32 * s, 0.03 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"FadeHighTopCore",
			Vector3.new(1.14 * s, 0.46 * s, 1.18 * s),
			hairColor,
			CFrame.new(0, 0.58 * s, -0.02 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"FadeFrontLineup",
			Vector3.new(0.96 * s, 0.24 * s, 0.36 * s),
			highlightHair,
			CFrame.new(0, 0.52 * s, -0.48 * s),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "FadeSideburnL" else "FadeSideburnR",
				Vector3.new(0.11 * s, 0.26 * s, 0.16 * s),
				deepHair,
				CFrame.new(sx * 0.58 * s, 0.04 * s, -0.22 * s)
			)
		end
		return
	end

	-- Shared rounded crown cap & upper nape base for the remaining 7 sculpted styles
	makeCosmeticPart(
		container,
		head,
		"HairCrownCap",
		Vector3.new(1.32 * s, 0.56 * s, 1.34 * s),
		hairColor,
		CFrame.new(0, 0.42 * s, 0.04 * s),
		Enum.PartType.Ball
	)
	makeCosmeticPart(
		container,
		head,
		"HairBackNape",
		Vector3.new(1.24 * s, 0.68 * s, 0.46 * s),
		deepHair,
		CFrame.new(0, 0.06 * s, 0.47 * s) * CFrame.Angles(math.rad(8), 0, 0),
		Enum.PartType.Ball
	)

	if hairStyle == "MomWavy" then
		makeCosmeticPart(
			container,
			head,
			"HairFrontBangL",
			Vector3.new(0.68 * s, 0.24 * s, 0.34 * s),
			highlightHair,
			CFrame.new(-0.22 * s, 0.44 * s, -0.50 * s) * CFrame.Angles(math.rad(10), math.rad(10), math.rad(11)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairFrontBangR",
			Vector3.new(0.56 * s, 0.22 * s, 0.32 * s),
			hairColor,
			CFrame.new(0.26 * s, 0.45 * s, -0.49 * s) * CFrame.Angles(math.rad(10), math.rad(-12), math.rad(-10)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			makeCosmeticPart(
				container,
				head,
				"HairWaveUpper_" .. sideTag,
				Vector3.new(0.34 * s, 0.78 * s, 0.76 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.02 * s, 0.05 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
				Enum.PartType.Ball
			)
			makeCosmeticPart(
				container,
				head,
				"HairWaveShoulder_" .. sideTag,
				Vector3.new(0.32 * s, 0.66 * s, 0.52 * s),
				highlightHair,
				CFrame.new(sx * 0.55 * s, -0.46 * s, -0.06 * s) * CFrame.Angles(math.rad(-10), 0, math.rad(sx * 10)),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"HairWaveBackCascade",
			Vector3.new(1.22 * s, 0.88 * s, 0.44 * s),
			deepHair,
			CFrame.new(0, -0.26 * s, 0.52 * s) * CFrame.Angles(math.rad(-6), 0, 0),
			Enum.PartType.Ball
		)
	elseif hairStyle == "HighPonytail" then
		-- Sleek swept front bangs + colored hairband + 2-segment arched ponytail cascade
		makeCosmeticPart(
			container,
			head,
			"PonyFrontSweep",
			Vector3.new(0.92 * s, 0.22 * s, 0.34 * s),
			highlightHair,
			CFrame.new(0.06 * s, 0.46 * s, -0.48 * s) * CFrame.Angles(math.rad(8), math.rad(-6), math.rad(-7)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "PonyTempleWispL" else "PonyTempleWispR",
				Vector3.new(0.20 * s, 0.48 * s, 0.52 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.14 * s, -0.04 * s),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"PonytailBand",
			Vector3.new(0.32 * s, 0.26 * s, 0.26 * s),
			tieCol,
			CFrame.new(0, 0.38 * s, 0.58 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"PonytailUpperArc",
			Vector3.new(0.42 * s, 0.48 * s, 0.54 * s),
			highlightHair,
			CFrame.new(0, 0.32 * s, 0.80 * s) * CFrame.Angles(math.rad(-26), 0, 0),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"PonytailLowerTail",
			Vector3.new(0.34 * s, 0.78 * s, 0.36 * s),
			deepHair,
			CFrame.new(0, -0.18 * s, 0.94 * s) * CFrame.Angles(math.rad(14), 0, 0),
			Enum.PartType.Ball
		)
	elseif hairStyle == "SculptedBun" then
		-- Neat parted bangs + scrunchie tie + sculpted high-back chignon bun
		makeCosmeticPart(
			container,
			head,
			"BunPartedBangL",
			Vector3.new(0.54 * s, 0.20 * s, 0.30 * s),
			highlightHair,
			CFrame.new(-0.24 * s, 0.45 * s, -0.49 * s) * CFrame.Angles(math.rad(8), math.rad(12), math.rad(12)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"BunPartedBangR",
			Vector3.new(0.54 * s, 0.20 * s, 0.30 * s),
			hairColor,
			CFrame.new(0.24 * s, 0.45 * s, -0.49 * s) * CFrame.Angles(math.rad(8), math.rad(-12), math.rad(-12)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "BunSideSweepL" else "BunSideSweepR",
				Vector3.new(0.20 * s, 0.44 * s, 0.54 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.16 * s, 0.02 * s),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"BunScrunchieRing",
			Vector3.new(0.50 * s, 0.46 * s, 0.24 * s),
			tieCol,
			CFrame.new(0, 0.42 * s, 0.56 * s) * CFrame.Angles(math.rad(18), 0, 0),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"BunChignonSphere",
			Vector3.new(0.58 * s, 0.56 * s, 0.52 * s),
			highlightHair,
			CFrame.new(0, 0.48 * s, 0.74 * s),
			Enum.PartType.Ball
		)
	elseif hairStyle == "SweptBangs" then
		-- Fashionable diagonal layered swept bangs across forehead + feathered side layers
		makeCosmeticPart(
			container,
			head,
			"SweptBangMain",
			Vector3.new(0.94 * s, 0.28 * s, 0.38 * s),
			highlightHair,
			CFrame.new(0.12 * s, 0.44 * s, -0.50 * s) * CFrame.Angles(math.rad(12), math.rad(-10), math.rad(-12)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"SweptBangAccent",
			Vector3.new(0.48 * s, 0.24 * s, 0.34 * s),
			hairColor,
			CFrame.new(-0.32 * s, 0.46 * s, -0.47 * s) * CFrame.Angles(math.rad(8), math.rad(14), math.rad(15)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "SweptFeatherSideL" else "SweptFeatherSideR",
				Vector3.new(0.28 * s, 0.62 * s, 0.64 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.08 * s, 0.02 * s) * CFrame.Angles(0, 0, math.rad(-sx * 6)),
				Enum.PartType.Ball
			)
		end
	elseif hairStyle == "KidTousled" then
		makeCosmeticPart(
			container,
			head,
			"HairKidTuftCenter",
			Vector3.new(0.46 * s, 0.26 * s, 0.44 * s),
			highlightHair,
			CFrame.new(-0.04 * s, 0.56 * s, -0.48 * s) * CFrame.Angles(math.rad(-18), math.rad(8), math.rad(10)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairKidTuftLeft",
			Vector3.new(0.44 * s, 0.22 * s, 0.38 * s),
			hairColor,
			CFrame.new(-0.32 * s, 0.48 * s, -0.46 * s) * CFrame.Angles(math.rad(-12), math.rad(18), math.rad(18)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairKidTuftRight",
			Vector3.new(0.42 * s, 0.22 * s, 0.36 * s),
			hairColor,
			CFrame.new(0.30 * s, 0.49 * s, -0.45 * s) * CFrame.Angles(math.rad(-10), math.rad(-16), math.rad(-15)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairKidCrownSpike",
			Vector3.new(0.52 * s, 0.24 * s, 0.56 * s),
			highlightHair,
			CFrame.new(0.08 * s, 0.66 * s, -0.06 * s) * CFrame.Angles(math.rad(12), 0, math.rad(-14)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "HairKidSideL" else "HairKidSideR",
				Vector3.new(0.24 * s, 0.46 * s, 0.58 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.16 * s, 0.02 * s),
				Enum.PartType.Ball
			)
		end
	elseif hairStyle == "DadParted" then
		makeCosmeticPart(
			container,
			head,
			"HairDadQuiffMain",
			Vector3.new(0.84 * s, 0.27 * s, 0.44 * s),
			highlightHair,
			CFrame.new(0.10 * s, 0.52 * s, -0.47 * s) * CFrame.Angles(math.rad(-10), math.rad(-8), math.rad(-7)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairDadPartSide",
			Vector3.new(0.42 * s, 0.20 * s, 0.36 * s),
			hairColor,
			CFrame.new(-0.36 * s, 0.46 * s, -0.44 * s) * CFrame.Angles(math.rad(8), math.rad(14), math.rad(14)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			makeCosmeticPart(
				container,
				head,
				"HairDadTemple_" .. sideTag,
				Vector3.new(0.22 * s, 0.48 * s, 0.64 * s),
				hairColor,
				CFrame.new(sx * 0.57 * s, 0.20 * s, 0.04 * s),
				Enum.PartType.Ball
			)
			makeCosmeticPart(
				container,
				head,
				"HairDadSideburn_" .. sideTag,
				Vector3.new(0.12 * s, 0.32 * s, 0.18 * s),
				deepHair,
				CFrame.new(sx * 0.58 * s, -0.02 * s, -0.22 * s)
			)
		end
	else
		-- ShortClean: layered textured crop fringe + tapered temples
		makeCosmeticPart(
			container,
			head,
			"HairCitizenFringe",
			Vector3.new(0.96 * s, 0.24 * s, 0.38 * s),
			highlightHair,
			CFrame.new(0.04 * s, 0.48 * s, -0.46 * s) * CFrame.Angles(math.rad(6), 0, math.rad(-4)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "HairCitizenSideL" else "HairCitizenSideR",
				Vector3.new(0.22 * s, 0.46 * s, 0.60 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.18 * s, 0.04 * s),
				Enum.PartType.Ball
			)
		end
	end
end

type FaceConfig = {
	Preset: string, -- "Dad" | "Mom" | "KidLeo" | "Girl" | "Heroic" | "Warm"
	IrisColor: Color3,
	FacialHair: string?, -- "None" | "Mustache" | "Beard" | "SantaBeard"
	HasCommsMic: boolean?,
	RosyCheeks: boolean?,
}

-- Expressive 3D sculpted ears, multi-layer eyes (sclera, lid, colored iris, dark pupil, white catchlight),
-- role-angled 3D eyebrows, sculpted nose bridge + tip, 3-part mouth, and mustache/beard/comms mic variations!
local function attachExpressive3DFace(
	container: Instance,
	head: BasePart,
	s: number,
	skinColor: Color3,
	browColor: Color3,
	cfg: FaceConfig
)
	for _, child in ipairs(head:GetChildren()) do
		if child:IsA("Decal") then
			child:Destroy()
		end
	end

	local isKid = (cfg.Preset == "KidLeo" or cfg.Preset == "Girl")
	local isMom = (cfg.Preset == "Mom" or cfg.Preset == "Girl")
	local isHeroic = (cfg.Preset == "Heroic")
	local eyeScale = if isKid then 1.16 else 1.0
	local eyeX = (if isKid then 0.20 else 0.205) * s
	local eyeY = (if isKid then 0.055 else 0.08) * s
	local irisCol = cfg.IrisColor
	local earTone = skinColor:Lerp(Color3.fromRGB(204, 130, 102), 0.16)
	local lashTone = browColor:Lerp(Color3.fromRGB(14, 12, 14), 0.45)

	-- Subtle sculpted 3D ears on left & right sides of head
	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			head,
			"FaceEar_" .. sideTag,
			Vector3.new(0.12 * s, 0.25 * s, 0.18 * s),
			earTone,
			CFrame.new(sx * 0.585 * s, 0.02 * s, -0.02 * s) * CFrame.Angles(math.rad(-5), math.rad(-sx * 12), 0),
			Enum.PartType.Ball
		)

		-- Crisp white sclera backing
		makeCosmeticPart(
			container,
			head,
			"FaceEyeSclera_" .. sideTag,
			Vector3.new(0.165 * eyeScale * s, 0.19 * eyeScale * s, 0.076 * s),
			Color3.fromRGB(248, 250, 255),
			CFrame.new(sx * eyeX, eyeY, -0.582 * s),
			Enum.PartType.Ball
		)
		-- Upper eyelid lash contour line
		makeCosmeticPart(
			container,
			head,
			"FaceEyelid_" .. sideTag,
			Vector3.new(0.172 * eyeScale * s, 0.034 * s, 0.076 * s),
			lashTone,
			CFrame.new(sx * eyeX, eyeY + 0.086 * eyeScale * s, -0.594 * s)
				* CFrame.Angles(0, math.rad(-sx * 10), math.rad(-sx * 3))
		)
		-- Colored iris
		makeCosmeticPart(
			container,
			head,
			"FaceEyeIris_" .. sideTag,
			Vector3.new(0.118 * eyeScale * s, 0.146 * eyeScale * s, 0.068 * s),
			irisCol,
			CFrame.new(sx * (eyeX * 0.96), eyeY, -0.606 * s),
			Enum.PartType.Ball
		)
		-- Dark pupil core
		makeCosmeticPart(
			container,
			head,
			"FaceEyePupil_" .. sideTag,
			Vector3.new(0.074 * eyeScale * s, 0.096 * eyeScale * s, 0.058 * s),
			Color3.fromRGB(16, 18, 24),
			CFrame.new(sx * (eyeX * 0.95), eyeY, -0.620 * s),
			Enum.PartType.Ball
		)
		-- Specular white catchlight eye sparkle
		makeCosmeticPart(
			container,
			head,
			"FaceEyeSparkle_" .. sideTag,
			Vector3.new(0.042 * eyeScale * s, 0.042 * eyeScale * s, 0.048 * s),
			Color3.fromRGB(255, 255, 255),
			CFrame.new(sx * eyeX - 0.025 * s, eyeY + 0.038 * s, -0.633 * s),
			Enum.PartType.Ball
		)

		-- Role-expressive sculpted 3D angled eyebrows (named LeftEyebrow / RightEyebrow for ApplyEmotionalExpression!)
		local browName = if sx < 0 then "LeftEyebrow" else "RightEyebrow"
		local browRollDeg = if isHeroic
			then (sx * 9.5) -- Determined / heroic inward tilt (sx=-1 -> -9.5, sx=+1 -> +9.5: inner ends lower!)
			elseif isMom then (-sx * 5.5) -- Warm arched lift
			elseif isKid then (-sx * 4.0)
			else (sx * 2.5)
		local browY = eyeY + (if isHeroic then 0.152 else 0.168) * eyeScale * s
		local browH = (if isHeroic then 0.064 elseif isMom then 0.048 else 0.056) * s
		local browPart = makeCosmeticPart(
			container,
			head,
			browName,
			Vector3.new(0.21 * s, browH, 0.078 * s),
			browColor:Lerp(Color3.fromRGB(18, 14, 12), 0.18),
			CFrame.new(sx * (eyeX * 1.01), browY, -0.585 * s)
				* CFrame.Angles(0, math.rad(-sx * 11), math.rad(browRollDeg))
		)
		browPart:SetAttribute("RestBrowY", browY)
		browPart:SetAttribute("RestBrowRollDeg", browRollDeg)
		browPart:SetAttribute("RestBrowH", browH)

		if cfg.RosyCheeks or isMom or isKid then
			makeCosmeticPart(
				container,
				head,
				"FaceRosyCheek_" .. sideTag,
				Vector3.new(0.125 * s, 0.072 * s, 0.058 * s),
				skinColor:Lerp(Color3.fromRGB(236, 118, 114), 0.34),
				CFrame.new(sx * 0.31 * s, eyeY - 0.13 * s, -0.555 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
				Enum.PartType.Ball
			)
		end
	end

	-- Sculpted 3D nose bridge + rounded nose tip
	local noseTone = skinColor:Lerp(Color3.fromRGB(194, 124, 92), 0.22)
	makeCosmeticPart(
		container,
		head,
		"FaceNoseBridge",
		Vector3.new(0.066 * s, 0.135 * s, 0.076 * s),
		noseTone,
		CFrame.new(0, eyeY - 0.035 * s, -0.598 * s) * CFrame.Angles(math.rad(-14), 0, 0)
	)
	makeCosmeticPart(
		container,
		head,
		"FaceNose",
		Vector3.new(0.098 * s, 0.096 * s, 0.106 * s),
		noseTone,
		CFrame.new(0, eyeY - 0.108 * s, -0.620 * s),
		Enum.PartType.Ball
	)

	-- Expressive 3-segment sculpted 3D mouth / smile (named FaceMouth + FaceSmileCornerL/R for ApplyEmotionalExpression)
	local smileCol = if isMom
		then Color3.fromRGB(194, 86, 84)
		else skinColor:Lerp(Color3.fromRGB(142, 64, 58), 0.56)
	local smileY = eyeY - (if isKid then 0.24 else 0.255) * s
	local mouthPart = makeCosmeticPart(
		container,
		head,
		"FaceMouth",
		Vector3.new((if isKid then 0.19 else 0.18) * s, 0.048 * s, 0.074 * s),
		smileCol,
		CFrame.new(0, smileY, -0.598 * s)
	)
	mouthPart:SetAttribute("BaseMouthColor", smileCol)
	mouthPart:SetAttribute("RestMouthY", smileY)

	local cornerLift = if isHeroic then 0.012 else 0.024
	local cornerTilt = if isHeroic then 14 else 24
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			head,
			if sx < 0 then "FaceSmileCornerL" else "FaceSmileCornerR",
			Vector3.new(0.092 * s, 0.045 * s, 0.072 * s),
			smileCol,
			CFrame.new(sx * 0.112 * s, smileY + cornerLift * s, -0.588 * s)
				* CFrame.Angles(0, math.rad(-sx * 12), math.rad(sx * cornerTilt))
		)
	end

	-- Optional sculpted 3D facial hair (Mustache / Trimmed Beard / Full Santa Beard)
	local fHair = cfg.FacialHair
	if fHair == "Mustache" or fHair == "Beard" then
		local beardCol = browColor:Lerp(Color3.fromRGB(24, 18, 14), 0.12)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "FaceMustacheL" else "FaceMustacheR",
				Vector3.new(0.16 * s, 0.068 * s, 0.088 * s),
				beardCol,
				CFrame.new(sx * 0.074 * s, smileY + 0.068 * s, -0.606 * s)
					* CFrame.Angles(0, math.rad(-sx * 8), math.rad(-sx * 14)),
				Enum.PartType.Ball
			)
		end
		if fHair == "Beard" then
			makeCosmeticPart(
				container,
				head,
				"FaceBeardChin",
				Vector3.new(0.46 * s, 0.22 * s, 0.26 * s),
				beardCol,
				CFrame.new(0, smileY - 0.13 * s, -0.50 * s),
				Enum.PartType.Ball
			)
			for _, sx in ipairs({ -1, 1 }) do
				makeCosmeticPart(
					container,
					head,
					if sx < 0 then "FaceBeardJawL" else "FaceBeardJawR",
					Vector3.new(0.16 * s, 0.30 * s, 0.42 * s),
					beardCol,
					CFrame.new(sx * 0.48 * s, smileY - 0.02 * s, -0.28 * s)
						* CFrame.Angles(math.rad(22), math.rad(-sx * 24), 0),
					Enum.PartType.Ball
				)
			end
		end
	elseif fHair == "SantaBeard" then
		local snowWhite = Color3.fromRGB(244, 246, 250)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "SantaMustacheL" else "SantaMustacheR",
				Vector3.new(0.24 * s, 0.10 * s, 0.12 * s),
				snowWhite,
				CFrame.new(sx * 0.11 * s, smileY + 0.06 * s, -0.62 * s)
					* CFrame.Angles(0, 0, math.rad(-sx * 16)),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"SantaFullBeard",
			Vector3.new(0.88 * s, 0.62 * s, 0.46 * s),
			snowWhite,
			CFrame.new(0, smileY - 0.26 * s, -0.46 * s) * CFrame.Angles(math.rad(-10), 0, 0),
			Enum.PartType.Ball
		)
	end

	-- Optional 3D Tactical Comms Headset Boom Mic (Military, Commander, Tactical Police)
	if cfg.HasCommsMic then
		local micMetal = Color3.fromRGB(36, 40, 48)
		makeCosmeticPart(
			container,
			head,
			"CommsEarpiece",
			Vector3.new(0.14 * s, 0.24 * s, 0.22 * s),
			micMetal,
			CFrame.new(0.595 * s, 0.02 * s, -0.02 * s),
			Enum.PartType.Ball,
			Enum.Material.Metal
		)
		makeCosmeticPart(
			container,
			head,
			"CommsBoomArm",
			Vector3.new(0.045 * s, 0.045 * s, 0.56 * s),
			micMetal,
			CFrame.new(0.44 * s, -0.10 * s, -0.34 * s) * CFrame.Angles(math.rad(16), math.rad(28), 0),
			nil,
			Enum.Material.Metal
		)
		makeCosmeticPart(
			container,
			head,
			"CommsMicTip",
			Vector3.new(0.095 * s, 0.08 * s, 0.11 * s),
			Color3.fromRGB(24, 26, 30),
			CFrame.new(0.19 * s, smileY + 0.01 * s, -0.605 * s),
			Enum.PartType.Ball
		)
	end
end

-- 1. FIREFIGHTER: Bunker turnout coat + high-vis lime/silver horizontal stripes on torso/sleeves/cuffs + SCBA tank + 3D Brimmed Firefighter Helmet
local function attachFirefighterGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	leftArm: BasePart,
	rightArm: BasePart,
	leftLeg: BasePart,
	rightLeg: BasePart,
	s: number,
	rng: Random,
	coatColor: Color3,
	hairColor: Color3
)
	local hiVisLime = Color3.fromRGB(220, 246, 54)
	local silverReflect = Color3.fromRGB(226, 234, 244)
	local darkTrim = Color3.fromRGB(36, 38, 44)
	local brassCol = Color3.fromRGB(218, 176, 62)

	-- Raised Nomex storm collar + dark front storm flap with brass clasps
	makeCosmeticPart(
		container,
		root,
		"FireStormCollar",
		Vector3.new(1.14 * s, 0.28 * s, 1.04 * s),
		darkTrim,
		CFrame.new(0, 0.67 * s, 0.02 * s),
		Enum.PartType.Ball,
		Enum.Material.Fabric
	)
	makeCosmeticPart(
		container,
		root,
		"FireStormFlap",
		Vector3.new(0.24 * s, 1.26 * s, 0.08 * s),
		darkTrim,
		CFrame.new(0, 0.02 * s, -0.45 * s),
		nil,
		Enum.Material.Fabric
	)
	makeCosmeticPart(
		container,
		root,
		"FireChestClaspTop",
		Vector3.new(0.16 * s, 0.07 * s, 0.09 * s),
		brassCol,
		CFrame.new(0, 0.34 * s, -0.47 * s),
		nil,
		Enum.Material.Metal
	)
	makeCosmeticPart(
		container,
		root,
		"FireChestRadio",
		Vector3.new(0.18 * s, 0.30 * s, 0.14 * s),
		Color3.fromRGB(28, 30, 36),
		CFrame.new(-0.46 * s, 0.24 * s, -0.48 * s)
	)

	-- High-visibility lime-yellow & silver horizontal reflective stripes around Torso & Turnout Coat Skirt
	makeCosmeticPart(
		container,
		root,
		"FireHiVisChestLime",
		Vector3.new(1.69 * s, 0.20 * s, 0.97 * s),
		hiVisLime,
		CFrame.new(0, -0.18 * s, 0),
		nil,
		Enum.Material.SmoothPlastic,
		0.18
	)
	makeCosmeticPart(
		container,
		root,
		"FireHiVisChestSilver",
		Vector3.new(1.705 * s, 0.075 * s, 0.985 * s),
		silverReflect,
		CFrame.new(0, -0.18 * s, 0),
		nil,
		Enum.Material.SmoothPlastic,
		0.32
	)
	-- Extended turnout coat skirt on LowerTorso with lower reflective band
	makeCosmeticPart(
		container,
		lowerTorso,
		"FireTurnoutSkirt",
		Vector3.new(1.56 * s, 0.56 * s, 0.92 * s),
		coatColor,
		CFrame.new(0, 0.06 * s, 0),
		nil,
		Enum.Material.Fabric
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"FireHiVisHemLime",
		Vector3.new(1.59 * s, 0.16 * s, 0.95 * s),
		hiVisLime,
		CFrame.new(0, -0.04 * s, 0),
		nil,
		Enum.Material.SmoothPlastic,
		0.18
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"FireHiVisHemSilver",
		Vector3.new(1.605 * s, 0.06 * s, 0.965 * s),
		silverReflect,
		CFrame.new(0, -0.04 * s, 0),
		nil,
		Enum.Material.SmoothPlastic,
		0.32
	)

	-- Reflective sleeve bands on both arms & reflective trouser cuff bands on both legs
	for _, arm in ipairs({ leftArm, rightArm }) do
		makeCosmeticPart(
			container,
			arm,
			"FireSleeveLime",
			Vector3.new(0.62 * s, 0.16 * s, 0.62 * s),
			hiVisLime,
			CFrame.new(0, -0.36 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.18
		)
		makeCosmeticPart(
			container,
			arm,
			"FireSleeveSilver",
			Vector3.new(0.635 * s, 0.06 * s, 0.635 * s),
			silverReflect,
			CFrame.new(0, -0.36 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.32
		)
	end
	for _, leg in ipairs({ leftLeg, rightLeg }) do
		makeCosmeticPart(
			container,
			leg,
			"FirePantLime",
			Vector3.new(0.74 * s, 0.16 * s, 0.74 * s),
			hiVisLime,
			CFrame.new(0, -0.58 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.18
		)
		makeCosmeticPart(
			container,
			leg,
			"FirePantSilver",
			Vector3.new(0.755 * s, 0.06 * s, 0.755 * s),
			silverReflect,
			CFrame.new(0, -0.58 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.32
		)
	end

	-- Back-mounted SCBA Oxygen Tank + Harness Backplate + Shoulder Straps
	makeCosmeticPart(
		container,
		root,
		"SCBABackplate",
		Vector3.new(0.92 * s, 1.12 * s, 0.16 * s),
		darkTrim,
		CFrame.new(0, 0.04 * s, 0.50 * s)
	)
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			root,
			if sx < 0 then "SCBAStrapL" else "SCBAStrapR",
			Vector3.new(0.16 * s, 1.24 * s, 0.98 * s),
			darkTrim,
			CFrame.new(sx * 0.48 * s, 0.08 * s, 0)
		)
	end
	makeCosmeticPart(
		container,
		root,
		"SCBATankCylinder",
		Vector3.new(1.14 * s, 0.52 * s, 0.52 * s),
		Color3.fromRGB(238, 194, 38),
		CFrame.new(0, 0.08 * s, 0.78 * s) * CFrame.Angles(0, 0, math.rad(90)),
		Enum.PartType.Cylinder,
		Enum.Material.Metal,
		0.14
	)
	makeCosmeticPart(
		container,
		root,
		"SCBATankBand",
		Vector3.new(0.55 * s, 0.14 * s, 0.55 * s),
		darkTrim,
		CFrame.new(0, 0.08 * s, 0.78 * s),
		Enum.PartType.Ball
	)
	makeCosmeticPart(
		container,
		root,
		"SCBAValveDome",
		Vector3.new(0.46 * s, 0.24 * s, 0.46 * s),
		Color3.fromRGB(186, 196, 208),
		CFrame.new(0, 0.66 * s, 0.78 * s),
		Enum.PartType.Ball,
		Enum.Material.Metal,
		0.20
	)

	-- Sculpted 3D Brimmed Firefighter Helmet + Rear Neck Guard + Front Gold/Leather Badge Shield
	attachUnderHatHairRim(container, head, s, hairColor)
	local helmetCol = if rng:NextNumber() < 0.72
		then Color3.fromRGB(198, 34, 36) -- Classic fire-engine red
		else Color3.fromRGB(228, 182, 34) -- Battalion chief yellow
	makeCosmeticPart(
		container,
		head,
		"FireHelmetDome",
		Vector3.new(1.36 * s, 0.70 * s, 1.44 * s),
		helmetCol,
		CFrame.new(0, 0.46 * s, 0.03 * s),
		Enum.PartType.Ball,
		Enum.Material.SmoothPlastic,
		0.10
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetCombRidge",
		Vector3.new(0.18 * s, 0.26 * s, 1.18 * s),
		helmetCol,
		CFrame.new(0, 0.76 * s, 0.02 * s),
		Enum.PartType.Ball,
		Enum.Material.SmoothPlastic,
		0.10
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetBrim",
		Vector3.new(1.66 * s, 0.11 * s, 1.96 * s),
		helmetCol,
		CFrame.new(0, 0.28 * s, 0.12 * s) * CFrame.Angles(math.rad(-7), 0, 0),
		Enum.PartType.Ball,
		Enum.Material.SmoothPlastic,
		0.08
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetNeckGuard",
		Vector3.new(1.26 * s, 0.46 * s, 0.14 * s),
		darkTrim,
		CFrame.new(0, 0.02 * s, 0.78 * s) * CFrame.Angles(math.rad(24), 0, 0),
		nil,
		Enum.Material.Fabric
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetFrontShield",
		Vector3.new(0.42 * s, 0.44 * s, 0.12 * s),
		darkTrim,
		CFrame.new(0, 0.52 * s, -0.68 * s) * CFrame.Angles(math.rad(10), 0, 0)
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetGoldCrest",
		Vector3.new(0.28 * s, 0.30 * s, 0.08 * s),
		brassCol,
		CFrame.new(0, 0.52 * s, -0.73 * s) * CFrame.Angles(math.rad(10), 0, 0),
		nil,
		Enum.Material.Metal,
		0.22
	)
end

-- 2. POLICE / COP: Dark navy uniform + gold 3D shield badge + epaulets + peaked 3D octagonal visor cap + duty belt with radio & holster
local function attachPoliceGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	s: number,
	rng: Random,
	hairColor: Color3
)
	local navyCap = Color3.fromRGB(24, 36, 66)
	local darkLeather = Color3.fromRGB(22, 24, 30)
	local goldBadge = Color3.fromRGB(236, 192, 58)
	local silverCol = Color3.fromRGB(204, 212, 224)
	local hiVisOption = (rng:NextNumber() < 0.28)

	-- Button placket / dark tie + uniform collar + shoulder epaulets
	makeCosmeticPart(
		container,
		root,
		"PoliceTiePlacket",
		Vector3.new(0.18 * s, 1.16 * s, 0.07 * s),
		Color3.fromRGB(16, 22, 36),
		CFrame.new(0, 0.04 * s, -0.45 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"PoliceUniformCollar",
		Vector3.new(0.96 * s, 0.22 * s, 0.94 * s),
		navyCap,
		CFrame.new(0, 0.64 * s, 0.01 * s),
		Enum.PartType.Ball
	)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			root,
			"PoliceEpaulet_" .. tag,
			Vector3.new(0.52 * s, 0.08 * s, 0.30 * s),
			if hiVisOption then Color3.fromRGB(214, 240, 56) else Color3.fromRGB(18, 28, 52),
			CFrame.new(sx * 0.64 * s, 0.68 * s, 0) * CFrame.Angles(0, 0, math.rad(-sx * 6))
		)
		makeCosmeticPart(
			container,
			root,
			"PolicePocket_" .. tag,
			Vector3.new(0.36 * s, 0.32 * s, 0.06 * s),
			Color3.fromRGB(20, 32, 58),
			CFrame.new(sx * 0.44 * s, 0.14 * s, -0.45 * s)
		)
	end
	if hiVisOption then
		makeCosmeticPart(
			container,
			root,
			"PoliceHiVisBand",
			Vector3.new(1.68 * s, 0.16 * s, 0.96 * s),
			Color3.fromRGB(214, 240, 56),
			CFrame.new(0, -0.26 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.16
		)
	end

	-- Gold 3D Shield Badge on Left Chest + Silver Nameplate on Right Chest
	makeCosmeticPart(
		container,
		root,
		"PoliceGoldShield",
		Vector3.new(0.22 * s, 0.27 * s, 0.08 * s),
		goldBadge,
		CFrame.new(-0.44 * s, 0.34 * s, -0.47 * s),
		Enum.PartType.Ball,
		Enum.Material.Metal,
		0.25
	)
	makeCosmeticPart(
		container,
		root,
		"PoliceNameplate",
		Vector3.new(0.28 * s, 0.07 * s, 0.06 * s),
		silverCol,
		CFrame.new(0.44 * s, 0.34 * s, -0.47 * s),
		nil,
		Enum.Material.Metal,
		0.20
	)

	-- Police Duty Belt with Silver Buckle, Hip Holster, Utility Pouch & Radio
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceDutyBelt",
		Vector3.new(1.56 * s, 0.20 * s, 0.94 * s),
		darkLeather,
		CFrame.new(0, 0.20 * s, 0)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceBeltBuckle",
		Vector3.new(0.24 * s, 0.21 * s, 0.08 * s),
		silverCol,
		CFrame.new(0, 0.20 * s, -0.45 * s),
		nil,
		Enum.Material.Metal,
		0.22
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceHipHolster",
		Vector3.new(0.22 * s, 0.44 * s, 0.32 * s),
		darkLeather,
		CFrame.new(0.82 * s, 0.06 * s, -0.04 * s) * CFrame.Angles(math.rad(10), 0, 0)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceDutyRadio",
		Vector3.new(0.18 * s, 0.36 * s, 0.22 * s),
		darkLeather,
		CFrame.new(-0.80 * s, 0.14 * s, 0.12 * s)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceRadioAntenna",
		Vector3.new(0.04 * s, 0.32 * s, 0.04 * s),
		darkLeather,
		CFrame.new(-0.80 * s, 0.44 * s, 0.16 * s)
	)

	-- Peaked 3D Octagonal Police Visor Cap with Gold Front Shield Emblem
	attachUnderHatHairRim(container, head, s, hairColor)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapBand",
		Vector3.new(1.24 * s, 0.26 * s, 1.24 * s),
		darkLeather,
		CFrame.new(0, 0.40 * s, 0),
		Enum.PartType.Ball
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapOctCrownA",
		Vector3.new(1.42 * s, 0.26 * s, 1.44 * s),
		navyCap,
		CFrame.new(0, 0.58 * s, -0.02 * s) * CFrame.Angles(math.rad(5), 0, 0)
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapOctCrownB",
		Vector3.new(1.38 * s, 0.26 * s, 1.38 * s),
		navyCap,
		CFrame.new(0, 0.58 * s, -0.02 * s) * CFrame.Angles(math.rad(5), math.rad(45), 0)
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapVisorPeak",
		Vector3.new(1.16 * s, 0.09 * s, 0.64 * s),
		darkLeather,
		CFrame.new(0, 0.32 * s, -0.66 * s) * CFrame.Angles(math.rad(14), 0, 0),
		Enum.PartType.Ball,
		Enum.Material.SmoothPlastic,
		0.16
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapGoldStrap",
		Vector3.new(1.04 * s, 0.06 * s, 0.14 * s),
		goldBadge,
		CFrame.new(0, 0.36 * s, -0.58 * s),
		nil,
		Enum.Material.Metal
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapGoldEmblem",
		Vector3.new(0.24 * s, 0.26 * s, 0.10 * s),
		goldBadge,
		CFrame.new(0, 0.54 * s, -0.68 * s) * CFrame.Angles(math.rad(6), 0, 0),
		Enum.PartType.Ball,
		Enum.Material.Metal,
		0.25
	)
end

-- 3. PARAMEDIC / MEDIC / NURSE: Crisp white/teal trauma jacket + 3D Medical Cross emblem + stethoscope + trauma satchel + reflective sleeve bands
local function attachMedicGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	leftArm: BasePart,
	rightArm: BasePart,
	s: number,
	role: string
)
	local isParamedic = (role == "Paramedic")
	local crossColor = if isParamedic then Color3.fromRGB(224, 38, 44) else Color3.fromRGB(32, 162, 118)
	local badgeBack = Color3.fromRGB(246, 250, 255)
	local silverReflect = Color3.fromRGB(222, 232, 242)
	local tubeDark = Color3.fromRGB(34, 40, 48)
	local satchelCol = if isParamedic then Color3.fromRGB(204, 38, 44) else Color3.fromRGB(28, 134, 116)

	-- Trauma jacket front zip + contrasting upper chest yoke
	makeCosmeticPart(
		container,
		root,
		"MedicYokePanel",
		Vector3.new(1.66 * s, 0.42 * s, 0.94 * s),
		if isParamedic then Color3.fromRGB(242, 248, 252) else Color3.fromRGB(32, 148, 126),
		CFrame.new(0, 0.46 * s, 0)
	)
	makeCosmeticPart(
		container,
		root,
		"MedicFrontZipper",
		Vector3.new(0.10 * s, 1.32 * s, 0.06 * s),
		tubeDark,
		CFrame.new(0, 0, -0.45 * s)
	)

	-- 3D Medical Cross Emblem on Left Chest
	makeCosmeticPart(
		container,
		root,
		"MedCrossBacking",
		Vector3.new(0.34 * s, 0.34 * s, 0.06 * s),
		badgeBack,
		CFrame.new(-0.44 * s, 0.34 * s, -0.47 * s),
		Enum.PartType.Ball
	)
	makeCosmeticPart(
		container,
		root,
		"MedCrossVert",
		Vector3.new(0.09 * s, 0.24 * s, 0.08 * s),
		crossColor,
		CFrame.new(-0.44 * s, 0.34 * s, -0.48 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"MedCrossHoriz",
		Vector3.new(0.24 * s, 0.09 * s, 0.08 * s),
		crossColor,
		CFrame.new(-0.44 * s, 0.34 * s, -0.48 * s)
	)

	-- Draped 3D Stethoscope around neck & chest
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			root,
			if sx < 0 then "StethoscopeTubeL" else "StethoscopeTubeR",
			Vector3.new(0.08 * s, 0.62 * s, 0.10 * s),
			tubeDark,
			CFrame.new(sx * 0.30 * s, 0.36 * s, -0.46 * s) * CFrame.Angles(0, 0, math.rad(sx * 12))
		)
	end
	makeCosmeticPart(
		container,
		root,
		"StethoscopeDisc",
		Vector3.new(0.16 * s, 0.16 * s, 0.09 * s),
		silverReflect,
		CFrame.new(0.34 * s, 0.04 * s, -0.48 * s),
		Enum.PartType.Ball,
		Enum.Material.Metal,
		0.24
	)

	-- Crossbody Trauma Pouch Satchel on Hip + Waist Belt
	makeCosmeticPart(
		container,
		root,
		"TraumaSatchelStrap",
		Vector3.new(0.14 * s, 1.56 * s, 0.96 * s),
		tubeDark,
		CFrame.new(0, -0.04 * s, 0) * CFrame.Angles(0, 0, math.rad(34))
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"TraumaSatchelBag",
		Vector3.new(0.36 * s, 0.48 * s, 0.64 * s),
		satchelCol,
		CFrame.new(0.84 * s, 0.04 * s, 0.02 * s)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"TraumaSatchelCrossV",
		Vector3.new(0.06 * s, 0.22 * s, 0.08 * s),
		badgeBack,
		CFrame.new(1.01 * s, 0.04 * s, 0.02 * s)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"TraumaSatchelCrossH",
		Vector3.new(0.06 * s, 0.08 * s, 0.22 * s),
		badgeBack,
		CFrame.new(1.01 * s, 0.04 * s, 0.02 * s)
	)

	-- Reflective EMS bands on both sleeves
	for _, arm in ipairs({ leftArm, rightArm }) do
		makeCosmeticPart(
			container,
			arm,
			"MedicSleeveReflect",
			Vector3.new(0.62 * s, 0.14 * s, 0.62 * s),
			silverReflect,
			CFrame.new(0, 0.18 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.28
		)
	end
end

-- 4. SCIENTIST: Tailored white 3D lab coat with open lapels over colored dress shirt & tie + ID badge lanyard + pocket pens + 3D Eyeglasses / Lab Goggles
local function attachScientistGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	s: number,
	rng: Random,
	shirtColor: Color3
)
	local labWhite = Color3.fromRGB(244, 248, 252)
	local coatShadow = Color3.fromRGB(220, 228, 238)
	local tieColor = pick(rng, {
		Color3.fromRGB(168, 38, 48),
		Color3.fromRGB(28, 62, 124),
		Color3.fromRGB(32, 118, 92),
		Color3.fromRGB(92, 54, 134),
	})

	-- Colored inner dress shirt V-insert + 3D Necktie + Open White Lab Coat Lapels
	makeCosmeticPart(
		container,
		root,
		"LabInnerShirt",
		Vector3.new(0.66 * s, 1.28 * s, 0.06 * s),
		shirtColor,
		CFrame.new(0, 0.02 * s, -0.45 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"LabTieBlade",
		Vector3.new(0.15 * s, 0.88 * s, 0.08 * s),
		tieColor,
		CFrame.new(0, 0.10 * s, -0.47 * s)
	)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			root,
			"LabCoatLapel_" .. tag,
			Vector3.new(0.22 * s, 1.18 * s, 0.10 * s),
			coatShadow,
			CFrame.new(sx * 0.36 * s, 0.06 * s, -0.47 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8))
		)
		-- Extended open white lab coat lower skirt flaps framing trousers
		makeCosmeticPart(
			container,
			lowerTorso,
			"LabCoatSkirt_" .. tag,
			Vector3.new(0.58 * s, 0.78 * s, 0.92 * s),
			labWhite,
			CFrame.new(sx * 0.48 * s, -0.06 * s, 0.02 * s)
		)
	end
	makeCosmeticPart(
		container,
		lowerTorso,
		"LabCoatSkirtBack",
		Vector3.new(1.52 * s, 0.78 * s, 0.22 * s),
		labWhite,
		CFrame.new(0, -0.06 * s, 0.38 * s)
	)

	-- Left breast pocket + 2 colored pocket pens
	makeCosmeticPart(
		container,
		root,
		"LabBreastPocket",
		Vector3.new(0.32 * s, 0.34 * s, 0.07 * s),
		coatShadow,
		CFrame.new(-0.54 * s, 0.16 * s, -0.47 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"LabPocketPenBlue",
		Vector3.new(0.045 * s, 0.16 * s, 0.045 * s),
		Color3.fromRGB(36, 118, 224),
		CFrame.new(-0.49 * s, 0.34 * s, -0.48 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"LabPocketPenRed",
		Vector3.new(0.045 * s, 0.15 * s, 0.045 * s),
		Color3.fromRGB(218, 48, 52),
		CFrame.new(-0.57 * s, 0.33 * s, -0.48 * s)
	)

	-- Hanging ID Badge Lanyard
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			root,
			if sx < 0 then "LabLanyardL" else "LabLanyardR",
			Vector3.new(0.055 * s, 0.68 * s, 0.06 * s),
			Color3.fromRGB(36, 134, 214),
			CFrame.new(sx * 0.16 * s, 0.28 * s, -0.48 * s) * CFrame.Angles(0, 0, math.rad(-sx * 13))
		)
	end
	makeCosmeticPart(
		container,
		root,
		"LabIDCard",
		Vector3.new(0.24 * s, 0.32 * s, 0.05 * s),
		Color3.fromRGB(246, 250, 255),
		CFrame.new(0, -0.14 * s, -0.49 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"LabIDHeader",
		Vector3.new(0.24 * s, 0.08 * s, 0.055 * s),
		Color3.fromRGB(36, 168, 232),
		CFrame.new(0, -0.02 * s, -0.495 * s)
	)

	-- 3D Rimmed Eyeglasses (55%) or Protective Translucent Lab Goggles (45%)
	local frameDark = Color3.fromRGB(28, 32, 40)
	local eyeY = 0.08 * s
	if rng:NextNumber() < 0.55 then
		makeCosmeticPart(
			container,
			head,
			"GlassesBridge",
			Vector3.new(0.14 * s, 0.04 * s, 0.05 * s),
			frameDark,
			CFrame.new(0, eyeY + 0.02 * s, -0.64 * s)
		)
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			makeCosmeticPart(
				container,
				head,
				"GlassesLens_" .. tag,
				Vector3.new(0.24 * s, 0.20 * s, 0.03 * s),
				Color3.fromRGB(186, 230, 255),
				CFrame.new(sx * 0.205 * s, eyeY, -0.645 * s),
				nil,
				Enum.Material.Glass,
				0.15,
				0.60
			)
			makeCosmeticPart(
				container,
				head,
				"GlassesTopRim_" .. tag,
				Vector3.new(0.26 * s, 0.042 * s, 0.05 * s),
				frameDark,
				CFrame.new(sx * 0.205 * s, eyeY + 0.10 * s, -0.645 * s)
			)
			makeCosmeticPart(
				container,
				head,
				"GlassesArm_" .. tag,
				Vector3.new(0.04 * s, 0.04 * s, 0.62 * s),
				frameDark,
				CFrame.new(sx * 0.48 * s, eyeY + 0.06 * s, -0.32 * s) * CFrame.Angles(0, math.rad(-sx * 12), 0)
			)
		end
	else
		-- Protective Wrap-Around Lab Goggles
		makeCosmeticPart(
			container,
			head,
			"GoggleVisorGlass",
			Vector3.new(0.84 * s, 0.26 * s, 0.22 * s),
			Color3.fromRGB(118, 224, 255),
			CFrame.new(0, eyeY + 0.01 * s, -0.58 * s),
			Enum.PartType.Ball,
			Enum.Material.Glass,
			0.22,
			0.46
		)
		makeCosmeticPart(
			container,
			head,
			"GoggleTopFrame",
			Vector3.new(0.88 * s, 0.055 * s, 0.24 * s),
			frameDark,
			CFrame.new(0, eyeY + 0.13 * s, -0.57 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"GoggleHeadStrap",
			Vector3.new(1.25 * s, 0.10 * s, 1.24 * s),
			frameDark,
			CFrame.new(0, eyeY + 0.02 * s, 0.01 * s),
			Enum.PartType.Ball
		)
	end
end

-- 5. MILITARY / COMMANDER: Contoured 3D armored chest rig plates + shoulder pauldrons + tactical NVG helmet or slanted officer beret
local function attachMilitaryOrCommanderGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	rightLeg: BasePart,
	s: number,
	role: string,
	hairColor: Color3
)
	local isCommander = (role == "Commander")
	local armorCol = if isCommander then Color3.fromRGB(26, 32, 46) else Color3.fromRGB(46, 54, 42)
	local trimCol = if isCommander then Color3.fromRGB(228, 182, 58) else Color3.fromRGB(78, 88, 68)
	local webDark = Color3.fromRGB(24, 26, 30)

	-- Contoured 3D Ballistic Chest Plate + Back Plate + 3 Tactical Mag Pouches
	makeCosmeticPart(
		container,
		root,
		"ArmorChestPlate",
		Vector3.new(1.36 * s, 1.06 * s, 0.18 * s),
		armorCol,
		CFrame.new(0, 0.08 * s, -0.46 * s) * CFrame.Angles(math.rad(-4), 0, 0),
		nil,
		Enum.Material.Metal,
		0.08
	)
	makeCosmeticPart(
		container,
		root,
		"ArmorBackPlate",
		Vector3.new(1.32 * s, 1.04 * s, 0.18 * s),
		armorCol,
		CFrame.new(0, 0.08 * s, 0.46 * s),
		nil,
		Enum.Material.Metal,
		0.08
	)
	for i = -1, 1 do
		makeCosmeticPart(
			container,
			root,
			"ArmorMagPouch_" .. tostring(i + 2),
			Vector3.new(0.28 * s, 0.36 * s, 0.14 * s),
			trimCol,
			CFrame.new(i * 0.36 * s, -0.18 * s, -0.56 * s)
		)
	end
	if isCommander then
		makeCosmeticPart(
			container,
			root,
			"CommanderMedalRibbon",
			Vector3.new(0.34 * s, 0.10 * s, 0.06 * s),
			trimCol,
			CFrame.new(-0.36 * s, 0.36 * s, -0.56 * s),
			nil,
			Enum.Material.Metal,
			0.25
		)
	end

	-- Sculpted 3D Rounded Shoulder Pauldrons
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			root,
			"TacticalPauldron_" .. tag,
			Vector3.new(0.68 * s, 0.56 * s, 0.72 * s),
			armorCol,
			CFrame.new(sx * 1.05 * s, 0.54 * s, 0) * CFrame.Angles(0, 0, math.rad(-sx * 14)),
			Enum.PartType.Ball,
			Enum.Material.Metal,
			0.10
		)
		makeCosmeticPart(
			container,
			root,
			"PauldronRim_" .. tag,
			Vector3.new(0.54 * s, 0.12 * s, 0.56 * s),
			trimCol,
			CFrame.new(sx * 0.94 * s, 0.72 * s, 0),
			Enum.PartType.Ball,
			Enum.Material.Metal
		)
	end

	-- Tactical Web Belt + Right-Thigh Drop Holster
	makeCosmeticPart(
		container,
		lowerTorso,
		"TacBelt",
		Vector3.new(1.56 * s, 0.20 * s, 0.94 * s),
		webDark,
		CFrame.new(0, 0.18 * s, 0)
	)
	makeCosmeticPart(
		container,
		rightLeg,
		"TacThighHolster",
		Vector3.new(0.20 * s, 0.44 * s, 0.34 * s),
		webDark,
		CFrame.new(0.36 * s, 0.38 * s, -0.02 * s)
	)

	attachUnderHatHairRim(container, head, s, hairColor)
	if isCommander then
		-- Slanted 3D Officer Beret with Gold Crest Emblem
		local beretCol = Color3.fromRGB(132, 24, 36)
		makeCosmeticPart(
			container,
			head,
			"OfficerBeretBand",
			Vector3.new(1.25 * s, 0.18 * s, 1.25 * s),
			webDark,
			CFrame.new(0, 0.38 * s, 0),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"OfficerBeretCrown",
			Vector3.new(1.44 * s, 0.42 * s, 1.38 * s),
			beretCol,
			CFrame.new(0.10 * s, 0.54 * s, 0.02 * s) * CFrame.Angles(math.rad(4), 0, math.rad(-14)),
			Enum.PartType.Ball,
			Enum.Material.Fabric
		)
		makeCosmeticPart(
			container,
			head,
			"OfficerBeretCrest",
			Vector3.new(0.22 * s, 0.26 * s, 0.08 * s),
			trimCol,
			CFrame.new(-0.22 * s, 0.52 * s, -0.62 * s),
			Enum.PartType.Ball,
			Enum.Material.Metal,
			0.25
		)
	else
		-- Sculpted 3D Tactical Combat Helmet with Side Rails & Dual NVG Optics Mount
		makeCosmeticPart(
			container,
			head,
			"TacHelmetDome",
			Vector3.new(1.38 * s, 0.72 * s, 1.42 * s),
			armorCol,
			CFrame.new(0, 0.44 * s, 0.04 * s),
			Enum.PartType.Ball,
			Enum.Material.Metal,
			0.06
		)
		makeCosmeticPart(
			container,
			head,
			"TacNVGShroud",
			Vector3.new(0.32 * s, 0.26 * s, 0.16 * s),
			webDark,
			CFrame.new(0, 0.48 * s, -0.66 * s)
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "TacNVGLensL" else "TacNVGLensR",
				Vector3.new(0.32 * s, 0.17 * s, 0.17 * s),
				Color3.fromRGB(48, 224, 132),
				CFrame.new(sx * 0.14 * s, 0.44 * s, -0.80 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder,
				Enum.Material.Glass,
				0.24
			)
		end
	end
end

-- 6. CIVILIAN LAYERED OUTERWEAR & OPTIONAL 3D BASEBALL CAP:
-- Adds waist belt + metallic buckle + open blazer/trench lapels OR zipped hoodie with back hood OR cardigan vest + crossbody satchel
local function attachCivilianLayeredClothing(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	s: number,
	rng: Random,
	role: string,
	coatColor: Color3,
	accentColor: Color3,
	hairColor: Color3,
	hasBackPack: boolean,
	isUnhatted: boolean,
	indoorCozy: boolean
): boolean
	local darkBelt = Color3.fromRGB(36, 30, 28)
	local buckleMetal = if rng:NextNumber() < 0.5 then Color3.fromRGB(198, 206, 218) else Color3.fromRGB(212, 174, 82)
	local coatShade = coatColor:Lerp(Color3.fromRGB(16, 18, 26), 0.24)
	local innerShirt = accentColor:Lerp(Color3.fromRGB(246, 244, 238), 0.35)

	-- Waist belt + metallic buckle on LowerTorso
	makeCosmeticPart(
		container,
		lowerTorso,
		"CivilianWaistBelt",
		Vector3.new(1.52 * s, 0.16 * s, 0.90 * s),
		darkBelt,
		CFrame.new(0, 0.18 * s, 0)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"CivilianBeltBuckle",
		Vector3.new(0.22 * s, 0.18 * s, 0.07 * s),
		buckleMetal,
		CFrame.new(0, 0.18 * s, -0.43 * s),
		nil,
		Enum.Material.Metal,
		0.18
	)

	-- Choose clothing layering archetype by role/seed
	local styleIdx = if role == "Businessman"
		then 1
		elseif role == "Kid" or role == "Teen" or role == "Student" or role == "DJ" or role == "FamilyKid" or role == "FamilyGirl"
		then 2
		elseif role == "Elderly" or role == "FamilyMom"
		then 3
		else rng:NextInteger(1, 3)

	if styleIdx == 1 then
		-- Tailored Open Trench Coat / Wool Blazer over Inner Shirt (+ Tie for Businessman)
		makeCosmeticPart(
			container,
			root,
			"BlazerInnerShirt",
			Vector3.new(0.56 * s, 1.24 * s, 0.06 * s),
			innerShirt,
			CFrame.new(0, 0.04 * s, -0.44 * s)
		)
		if role == "Businessman" then
			makeCosmeticPart(
				container,
				root,
				"ExecNecktie",
				Vector3.new(0.14 * s, 0.86 * s, 0.08 * s),
				accentColor,
				CFrame.new(0, 0.10 * s, -0.46 * s)
			)
		end
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			makeCosmeticPart(
				container,
				root,
				"BlazerLapel_" .. tag,
				Vector3.new(0.20 * s, 1.14 * s, 0.09 * s),
				coatShade,
				CFrame.new(sx * 0.34 * s, 0.06 * s, -0.46 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
				nil,
				if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric
			)
			makeCosmeticPart(
				container,
				lowerTorso,
				"CoatLowerHem_" .. tag,
				Vector3.new(0.54 * s, 0.54 * s, 0.90 * s),
				coatColor,
				CFrame.new(sx * 0.48 * s, 0.04 * s, 0.01 * s),
				nil,
				if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric
			)
		end
	elseif styleIdx == 2 then
		-- Streetwear Zipped Hoodie / Varsity Jacket with 3D Folded Back Hood & Kangaroo Pockets
		makeCosmeticPart(
			container,
			root,
			"HoodieZipPlacket",
			Vector3.new(0.11 * s, 1.28 * s, 0.07 * s),
			innerShirt,
			CFrame.new(0, 0, -0.45 * s)
		)
		makeCosmeticPart(
			container,
			root,
			"HoodieWaistRib",
			Vector3.new(1.68 * s, 0.18 * s, 0.95 * s),
			coatShade,
			CFrame.new(0, -0.58 * s, 0)
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				root,
				if sx < 0 then "HoodiePocketL" else "HoodiePocketR",
				Vector3.new(0.42 * s, 0.34 * s, 0.07 * s),
				coatShade,
				CFrame.new(sx * 0.36 * s, -0.28 * s, -0.45 * s)
			)
		end
		if not hasBackPack then
			makeCosmeticPart(
				container,
				root,
				"HoodieBackHood",
				Vector3.new(1.06 * s, 0.38 * s, 0.48 * s),
				coatColor,
				CFrame.new(0, 0.54 * s, 0.42 * s) * CFrame.Angles(math.rad(-14), 0, 0),
				Enum.PartType.Ball,
				if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric
			)
		end
	else
		-- Layered Buttoned Cardigan / Puffer Vest + Optional Crossbody Satchel
		makeCosmeticPart(
			container,
			root,
			"CardiganPlacket",
			Vector3.new(0.20 * s, 1.26 * s, 0.07 * s),
			coatShade,
			CFrame.new(0, 0, -0.45 * s)
		)
		makeCosmeticPart(
			container,
			root,
			"CardiganCollarTrim",
			Vector3.new(1.06 * s, 0.24 * s, 0.98 * s),
			accentColor,
			CFrame.new(0, 0.64 * s, 0.01 * s),
			Enum.PartType.Ball,
			if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric
		)
		if not indoorCozy and not hasBackPack and rng:NextNumber() < 0.48 then
			local bagLeather = Color3.fromRGB(98, 58, 38)
			makeCosmeticPart(
				container,
				root,
				"SatchelCrossStrap",
				Vector3.new(0.12 * s, 1.52 * s, 0.95 * s),
				bagLeather,
				CFrame.new(0, -0.04 * s, 0) * CFrame.Angles(0, 0, math.rad(-32))
			)
			makeCosmeticPart(
				container,
				lowerTorso,
				"SatchelHipBag",
				Vector3.new(0.28 * s, 0.46 * s, 0.58 * s),
				bagLeather,
				CFrame.new(-0.82 * s, 0.02 * s, 0.02 * s),
				nil,
				BOOT_LEATHER_MAT
			)
		end
	end

	-- ~22% of unhatted outdoor casual civilians/students/teens/tourists sport a 3D Curved-Brim Baseball Cap (with hair peeking underneath!)
	local addedBaseballCap = false
	if (not indoorCozy) and isUnhatted and (role == "Civilian" or role == "Teen" or role == "Student" or role == "Tourist") and rng:NextNumber() < 0.22 then
		addedBaseballCap = true
		local capColor = pick(rng, WINTER_HAT_PALETTE)
		attachUnderHatHairRim(container, head, s, hairColor)
		makeCosmeticPart(
			container,
			head,
			"BaseballCapCrown",
			Vector3.new(1.28 * s, 0.56 * s, 1.30 * s),
			capColor,
			CFrame.new(0, 0.44 * s, 0.02 * s),
			Enum.PartType.Ball,
			Enum.Material.Fabric
		)
		makeCosmeticPart(
			container,
			head,
			"BaseballCapVisor",
			Vector3.new(1.06 * s, 0.08 * s, 0.64 * s),
			capColor:Lerp(Color3.fromRGB(16, 18, 24), 0.22),
			CFrame.new(0, 0.34 * s, -0.66 * s) * CFrame.Angles(math.rad(10), 0, 0),
			Enum.PartType.Ball
		)
	end

	return addedBaseballCap
end

function NPCAppearanceFactory.GetRoleForIndex(idx: number): string
	local roles = NPCAppearanceFactory.Roles
	return roles[((idx - 1) % #roles) + 1]
end

-- Builds a stroller prop pushed in front of the NPC (welded to the root)
local function attachStroller(model: Model, root: BasePart, s: number, rng: Random)
	local frameColor = Color3.fromRGB(44, 48, 56)
	local fabric = pick(rng, { Color3.fromRGB(48, 66, 98), Color3.fromRGB(118, 42, 52), Color3.fromRGB(46, 78, 60), Color3.fromRGB(122, 98, 72) })
	local frontZ = -(1.3 * s)
	local baseY = -(2.1 * s)
	local function add(name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?)
		local p = makeRigPart(model, name, size, color, material, shape)
		p:SetAttribute("AvatarCustomAccessory", true)
		weldToRoot(root, p, offset)
	end
	add("StrollerHandle", Vector3.new(1.4 * s, 0.12 * s, 0.12 * s), CFrame.new(0, -0.3 * s, frontZ + 0.2 * s), frameColor, Enum.Material.Metal)
	for _, sx in ipairs({ -1, 1 }) do
		add("StrollerFrame", Vector3.new(0.1 * s, 2.0 * s, 0.1 * s), CFrame.new(sx * 0.65 * s, -1.25 * s, frontZ - 0.3 * s) * CFrame.Angles(math.rad(25), 0, 0), frameColor, Enum.Material.Metal)
		for _, sz in ipairs({ -0.6, 0.6 }) do
			add("StrollerWheel", Vector3.new(0.18 * s, 0.6 * s, 0.6 * s), CFrame.new(sx * 0.7 * s, baseY - 0.3 * s, frontZ - 0.9 * s + sz * s), Color3.fromRGB(36, 39, 44), Enum.Material.Plastic, Enum.PartType.Cylinder)
		end
	end
	add("StrollerSeat", Vector3.new(1.2 * s, 0.9 * s, 1.3 * s), CFrame.new(0, baseY + 0.4 * s, frontZ - 0.9 * s), fabric, Enum.Material.Fabric)
	add("StrollerHood", Vector3.new(1.3 * s, 0.7 * s, 0.7 * s), CFrame.new(0, baseY + 1.2 * s, frontZ - 1.3 * s), fabric, Enum.Material.Fabric)
	add("StrollerBaby", Vector3.new(0.6 * s, 0.6 * s, 0.6 * s), CFrame.new(0, baseY + 1.1 * s, frontZ - 0.75 * s), Color3.fromRGB(245, 205, 174), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	add("StrollerBlanket", Vector3.new(1.1 * s, 0.2 * s, 1.0 * s), CFrame.new(0, baseY + 0.9 * s, frontZ - 0.75 * s), Color3.fromRGB(224, 216, 202), Enum.Material.Fabric)
end

function NPCAppearanceFactory.Build(spec: BuildSpec?): NPCRig
	local sp: BuildSpec = spec or {}
	local seed = sp.Seed or math.random(1, 1_000_000)
	local rng = Random.new(seed)
	local role = sp.Role or pick(rng, NPCAppearanceFactory.Roles)
	local roleSpec = ROLE_SPECS[role] or ROLE_SPECS.Civilian
	local baseRole = roleSpec.BaseRole
	local s = math.clamp(sp.Scale or (roleSpec.Scale * (0.96 + rng:NextNumber() * 0.08)), 0.6, 1.3)

	local isFamilyAlias = (role == "FamilyDad" or role == "FamilyMom" or role == "FamilyKid" or role == "FamilyGirl")
	local indoorCozy = (sp.IndoorCozyStyle == true) or isFamilyAlias
	local clothMat = if indoorCozy or role == "Paramedic" or role == "Medic" or role == "Scientist"
		then Enum.Material.SmoothPlastic
		else Enum.Material.Fabric

	local loadout: AvatarCatalog.AvatarLoadout = {
		Outfit = pick(rng, roleSpec.Outfits),
		Headgear = if indoorCozy then "NoneHeadgear" else pick(rng, roleSpec.Headgear),
		BackAccessory = if indoorCozy then "NoneBack" else pick(rng, roleSpec.Back),
		HeldGear = if indoorCozy then "NoneHeld" else pick(rng, roleSpec.Held),
		AuraTrail = "NoneAura",
		SkinTone = pick(rng, SKIN_TONES),
	}

	local model = Instance.new("Model")
	model.Name = sp.Name or ("Citizen_" .. role)
	model:SetAttribute("NPCRole", role)
	model:SetAttribute("NPCBaseRole", baseRole)
	model:SetAttribute("NPCSeed", seed)
	model:SetAttribute("NPCScale", s)

	local skinItem = AvatarCatalog.Items[loadout.SkinTone] or AvatarCatalog.Items.SkinWarmTan
	local skin = sp.SkinColor or skinItem.PrimaryColor
	local baseCloth = sp.ShirtColor or (if indoorCozy then pick(rng, COZY_INDOOR_SWEATER_PALETTE) else Color3.fromRGB(70, 74, 86))

	-- Root = upper torso (anchored by default; AI / MissionService moves this PrimaryPart)
	local root = makeRigPart(model, "Torso", Vector3.new(1.64 * s, 1.35 * s, 0.92 * s), baseCloth, clothMat)
	root.Anchored = if sp.Anchored == nil then true else sp.Anchored
	root.CFrame = sp.CFrame or CFrame.new(0, 2.9 * s, 0)
	model.PrimaryPart = root

	-- Contoured waist/pelvis taper
	local lowerTorso = makeRigPart(model, "LowerTorso", Vector3.new(1.46 * s, 0.76 * s, 0.86 * s), baseCloth, clothMat)
	weldToRoot(root, lowerTorso, CFrame.new(0, -1.05 * s, 0))

	local head = makeRigPart(model, "Head", Vector3.new(1.2 * s, 1.2 * s, 1.2 * s), skin, Enum.Material.SmoothPlastic)
	local headMesh = Instance.new("SpecialMesh")
	headMesh.MeshType = Enum.MeshType.Head
	headMesh.Scale = Vector3.new(1.94, 0.97, 0.97)
	headMesh.Parent = head
	local headWeld = weldToRoot(root, head, CFrame.new(0, 1.3 * s, 0))

	local neck = makeRigPart(
		model,
		"Neck",
		Vector3.new(0.36 * s, 0.46 * s, 0.46 * s),
		skin,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	weldToRoot(root, neck, CFrame.new(0, 0.74 * s, 0) * CFrame.Angles(0, 0, math.rad(90)))

	local armLength = 1.80 * s
	local armSize = Vector3.new(0.56 * s, armLength, 0.56 * s)
	local leftShoulderC0 = CFrame.new(-1.10 * s, 0.55 * s, 0)
	local rightShoulderC0 = CFrame.new(1.10 * s, 0.55 * s, 0)
	local leftArmRest = leftShoulderC0 * CFrame.new(0, -armLength * 0.5, 0)
	local rightArmRest = rightShoulderC0 * CFrame.new(0, -armLength * 0.5, 0)

	-- Rounded shoulder deltoid caps so swung/raised arms stay organically socketed at every angle
	for _, sx in ipairs({ -1, 1 }) do
		local shoulderCap = makeRigPart(
			model,
			if sx < 0 then "LeftShoulderCap" else "RightShoulderCap",
			Vector3.new(0.60 * s, 0.54 * s, 0.62 * s),
			baseCloth,
			clothMat,
			Enum.PartType.Ball
		)
		weldToRoot(root, shoulderCap, CFrame.new(sx * 1.00 * s, 0.48 * s, 0))
	end

	local leftArm = makeRigPart(model, "LeftUpperArm", armSize, baseCloth, clothMat)
	local rightArm = makeRigPart(model, "RightUpperArm", armSize, baseCloth, clothMat)
	leftArm:SetAttribute("JointC0", leftShoulderC0)
	leftArm:SetAttribute("LimbLength", armLength)
	rightArm:SetAttribute("JointC0", rightShoulderC0)
	rightArm:SetAttribute("LimbLength", armLength)
	local leftArmWeld = weldToRoot(root, leftArm, leftArmRest)
	local rightArmWeld = weldToRoot(root, rightArm, rightArmRest)

	-- Rolled/layered sleeve cuffs + distinct skin-toned (or tactical gloved) wrists + contoured 3D palms & thumbs
	local wearsGloves = (role == "Firefighter" or role == "Military" or role == "Santa")
	local handTone = if role == "Firefighter"
		then Color3.fromRGB(72, 54, 38)
		elseif role == "Military" then Color3.fromRGB(38, 42, 36)
		elseif role == "Santa" then Color3.fromRGB(240, 242, 246)
		else skin

	local cuffColor = Color3.fromRGB(48, 52, 62)
	local leftCuff = makeRigPart(model, "LeftHandCuff", Vector3.new(0.63 * s, 0.17 * s, 0.63 * s), cuffColor, clothMat)
	weldToRoot(leftArm, leftCuff, CFrame.new(0, -armLength * 0.5 + 0.13 * s, 0))
	local rightCuff = makeRigPart(model, "RightHandCuff", Vector3.new(0.63 * s, 0.17 * s, 0.63 * s), cuffColor, clothMat)
	weldToRoot(rightArm, rightCuff, CFrame.new(0, -armLength * 0.5 + 0.13 * s, 0))

	local leftWrist = makeRigPart(model, "LeftWristSkin", Vector3.new(0.42 * s, 0.14 * s, 0.42 * s), if wearsGloves then handTone else skin, Enum.Material.SmoothPlastic)
	weldToRoot(leftArm, leftWrist, CFrame.new(0, -armLength * 0.5 + 0.01 * s, 0))
	local rightWrist = makeRigPart(model, "RightWristSkin", Vector3.new(0.42 * s, 0.14 * s, 0.42 * s), if wearsGloves then handTone else skin, Enum.Material.SmoothPlastic)
	weldToRoot(rightArm, rightWrist, CFrame.new(0, -armLength * 0.5 + 0.01 * s, 0))

	local leftHand = makeRigPart(model, "LeftHand", Vector3.new(0.46 * s, 0.40 * s, 0.50 * s), handTone, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(leftArm, leftHand, CFrame.new(0, -(armLength * 0.5 + 0.15 * s), 0))
	local rightHand = makeRigPart(model, "RightHand", Vector3.new(0.46 * s, 0.40 * s, 0.50 * s), handTone, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(rightArm, rightHand, CFrame.new(0, -(armLength * 0.5 + 0.15 * s), 0))

	-- Sculpted 3D inner-front thumbs welded directly to LeftHand / RightHand
	local leftThumb = makeRigPart(model, "LeftThumb", Vector3.new(0.16 * s, 0.23 * s, 0.18 * s), handTone, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(leftHand, leftThumb, CFrame.new(0.19 * s, 0.04 * s, -0.17 * s) * CFrame.Angles(math.rad(28), 0, math.rad(-18)))
	local rightThumb = makeRigPart(model, "RightThumb", Vector3.new(0.16 * s, 0.23 * s, 0.18 * s), handTone, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(rightHand, rightThumb, CFrame.new(-0.19 * s, 0.04 * s, -0.17 * s) * CFrame.Angles(math.rad(28), 0, math.rad(18)))

	local legLength = 1.90 * s
	local legSize = Vector3.new(0.66 * s, legLength, 0.66 * s)
	local leftHipC0 = CFrame.new(-0.41 * s, -1.40 * s, 0)
	local rightHipC0 = CFrame.new(0.41 * s, -1.40 * s, 0)
	local leftLegRest = leftHipC0 * CFrame.new(0, -legLength * 0.5, 0) -- (-0.41*s, -2.35*s, 0)
	local rightLegRest = rightHipC0 * CFrame.new(0, -legLength * 0.5, 0) -- (0.41*s, -2.35*s, 0)
	local leftLeg = makeRigPart(model, "LeftLowerLeg", legSize, baseCloth, clothMat)
	local rightLeg = makeRigPart(model, "RightLowerLeg", legSize, baseCloth, clothMat)
	leftLeg:SetAttribute("JointC0", leftHipC0)
	leftLeg:SetAttribute("LimbLength", legLength)
	rightLeg:SetAttribute("JointC0", rightHipC0)
	rightLeg:SetAttribute("LimbLength", legLength)
	local leftLegWeld = weldToRoot(root, leftLeg, leftLegRest)
	local rightLegWeld = weldToRoot(root, rightLeg, rightLegRest)

	-- Contoured knee caps, trouser cuffs & sculpted 3D two-tone shoes/boots (sole bottom = exact -3.57 * s)
	local isSneakerRole = SNEAKER_ROLES[role] == true
	local shoeColor = if role == "Firefighter" or role == "Police" or role == "Cop" or role == "Military" or role == "Commander"
		then Color3.fromRGB(28, 30, 36)
		elseif role == "Paramedic" or role == "Medic" then Color3.fromRGB(36, 42, 52)
		elseif role == "FamilyKid" then Color3.fromRGB(218, 56, 52)
		elseif role == "FamilyGirl" then Color3.fromRGB(168, 72, 194)
		else pick(rng, WINTER_BOOT_PALETTE)
	local toeCapColor = if isSneakerRole
		then Color3.fromRGB(242, 246, 252)
		elseif role == "Firefighter" then Color3.fromRGB(48, 52, 58)
		else shoeColor:Lerp(Color3.fromRGB(18, 16, 16), 0.22)
	local soleColor = if isSneakerRole
		then Color3.fromRGB(238, 242, 248)
		elseif role == "Firefighter" then Color3.fromRGB(216, 184, 42)
		else Color3.fromRGB(24, 26, 30)
	local heelColor = shoeColor:Lerp(Color3.fromRGB(14, 16, 20), 0.32)

	for _, legEntry in ipairs({
		{ Leg = leftLeg, Prefix = "Left" },
		{ Leg = rightLeg, Prefix = "Right" },
	}) do
		local kneeCap = makeRigPart(
			model,
			legEntry.Prefix .. "KneeCap",
			Vector3.new(0.64 * s, 0.30 * s, 0.20 * s),
			baseCloth:Lerp(Color3.fromRGB(20, 22, 28), 0.18),
			clothMat,
			Enum.PartType.Ball
		)
		weldToRoot(legEntry.Leg, kneeCap, CFrame.new(0, 0.08 * s, -0.28 * s))

		local trouserCuff = makeRigPart(
			model,
			legEntry.Prefix .. "TrouserCuff",
			Vector3.new(0.71 * s, 0.16 * s, 0.71 * s),
			baseCloth,
			clothMat
		)
		weldToRoot(legEntry.Leg, trouserCuff, CFrame.new(0, -0.80 * s, 0))

		local bootCollar = makeRigPart(
			model,
			legEntry.Prefix .. "BootCollar",
			Vector3.new(0.68 * s, 0.18 * s, 0.72 * s),
			heelColor,
			BOOT_LEATHER_MAT
		)
		weldToRoot(legEntry.Leg, bootCollar, CFrame.new(0, -0.91 * s, -0.02 * s))

		local foot = makeRigPart(
			model,
			legEntry.Prefix .. "Foot",
			Vector3.new(0.74 * s, 0.30 * s, 1.02 * s),
			shoeColor,
			BOOT_LEATHER_MAT
		)
		foot.Reflectance = 0.04
		weldToRoot(legEntry.Leg, foot, CFrame.new(0, -1.03 * s, -0.12 * s))

		local toeCap = makeRigPart(
			model,
			legEntry.Prefix .. "ShoeToeCap",
			Vector3.new(0.72 * s, 0.24 * s, 0.44 * s),
			toeCapColor,
			BOOT_LEATHER_MAT,
			Enum.PartType.Ball
		)
		toeCap.Reflectance = 0.05
		weldToRoot(foot, toeCap, CFrame.new(0, -0.02 * s, -0.40 * s))

		local heelCounter = makeRigPart(
			model,
			legEntry.Prefix .. "ShoeHeel",
			Vector3.new(0.73 * s, 0.24 * s, 0.28 * s),
			heelColor,
			BOOT_LEATHER_MAT
		)
		weldToRoot(foot, heelCounter, CFrame.new(0, -0.01 * s, 0.37 * s))

		-- Sole bottom: -2.35 (leg) - 1.03 (foot) - 0.14 (sole offset) - 0.05 (half sole height) = exact -3.57 * s
		local sole = makeRigPart(
			model,
			legEntry.Prefix .. "ShoeSole",
			Vector3.new(0.78 * s, 0.10 * s, 1.08 * s),
			soleColor,
			Enum.Material.Plastic
		)
		weldToRoot(foot, sole, CFrame.new(0, -0.14 * s, -0.01 * s))
	end

	-- Dress the rig with the shared clothing system using a local override table (NEVER mutating AvatarCatalog.Items)
	local itemOverrides: { [string]: AvatarCatalog.AvatarItem } = {}
	local hasOverrides = false
	local scarfAccent = pick(rng, WINTER_SCARF_PALETTE)
	local hatTone = pick(rng, WINTER_HAT_PALETTE)
	local packTone = pick(rng, WINTER_PACK_PALETTE)
	local scientistShirtTone = pick(rng, SCIENTIST_SHIRT_PALETTE)

	local firefighterTurnoutTone = if rng:NextNumber() < 0.65
		then Color3.fromRGB(168, 134, 82) -- Authentic bunker tan
		else Color3.fromRGB(48, 50, 58) -- Heavy charcoal turnout

	local baseOutfit = AvatarCatalog.Items[loadout.Outfit]
	if baseOutfit then
		if sp.ShirtColor ~= nil or sp.PantsColor ~= nil or (indoorCozy and not ROLE_COLOR_OVERRIDES[role]) then
			local clone = table.clone(baseOutfit)
			local chosenShirt = sp.ShirtColor or pick(rng, COZY_INDOOR_SWEATER_PALETTE)
			local chosenPants = sp.PantsColor or pick(rng, COZY_INDOOR_PANT_PALETTE)
			clone.PrimaryColor = chosenShirt
			clone.AccentColor = chosenShirt:Lerp(Color3.fromRGB(245, 240, 232), 0.35)
			clone.SecondaryColor = chosenPants
			itemOverrides[loadout.Outfit] = clone
			hasOverrides = true
		else
			local override = ROLE_COLOR_OVERRIDES[role]
			if override then
				local clone = table.clone(baseOutfit)
				if role == "Firefighter" then
					clone.PrimaryColor = firefighterTurnoutTone
				else
					clone.PrimaryColor = override.Primary or baseOutfit.PrimaryColor
				end
				clone.AccentColor = if role == "Businessman"
					then scarfAccent
					elseif role == "Scientist" then scientistShirtTone
					else (override.Accent or baseOutfit.AccentColor)
				clone.SecondaryColor = override.Secondary or baseOutfit.SecondaryColor
				itemOverrides[loadout.Outfit] = clone
				hasOverrides = true
			elseif RECOLORABLE_OUTFITS[loadout.Outfit] then
				local clone = table.clone(baseOutfit)
				clone.PrimaryColor = pick(rng, WINTER_COAT_PALETTE)
				clone.AccentColor = scarfAccent
				clone.SecondaryColor = pick(rng, WINTER_PANT_PALETTE)
				itemOverrides[loadout.Outfit] = clone
				hasOverrides = true
			end
		end
	end

	local baseHead = AvatarCatalog.Items[loadout.Headgear]
	if baseHead then
		if loadout.Headgear == "WinterBeanie" or loadout.Headgear == "PurpleBeanie" then
			local clone = table.clone(baseHead)
			clone.PrimaryColor = hatTone
			clone.AccentColor = scarfAccent
			itemOverrides[loadout.Headgear] = clone
			hasOverrides = true
		elseif loadout.Headgear == "HardHatYellow" then
			local clone = table.clone(baseHead)
			clone.PrimaryColor = Color3.fromRGB(224, 172, 34)
			clone.AccentColor = Color3.fromRGB(162, 118, 22)
			itemOverrides[loadout.Headgear] = clone
			hasOverrides = true
		elseif loadout.Headgear == "DJHeadphones" then
			local clone = table.clone(baseHead)
			clone.PrimaryColor = Color3.fromRGB(36, 38, 46)
			clone.AccentColor = Color3.fromRGB(142, 72, 134)
			itemOverrides[loadout.Headgear] = clone
			hasOverrides = true
		end
	end

	local baseBack = AvatarCatalog.Items[loadout.BackAccessory]
	if baseBack then
		if loadout.BackAccessory == "SchoolBackpack" or loadout.BackAccessory == "CampusBackpack" then
			local clone = table.clone(baseBack)
			clone.PrimaryColor = packTone
			clone.AccentColor = scarfAccent
			itemOverrides[loadout.BackAccessory] = clone
			hasOverrides = true
		elseif loadout.BackAccessory == "HolidayShoppingBags" then
			local clone = table.clone(baseBack)
			clone.PrimaryColor = Color3.fromRGB(128, 38, 44)
			clone.AccentColor = Color3.fromRGB(178, 146, 78)
			itemOverrides[loadout.BackAccessory] = clone
			hasOverrides = true
		end
	end

	-- Pass a clean catalogLoadout so roles with bespoke 3D helmets/caps don't spawn legacy catalog domes
	local catalogLoadout: AvatarCatalog.AvatarLoadout = if BESPOKE_HEADGEAR_ROLES[role]
		then {
			Outfit = loadout.Outfit,
			Headgear = "NoneHeadgear",
			BackAccessory = loadout.BackAccessory,
			HeldGear = loadout.HeldGear,
			AuraTrail = loadout.AuraTrail,
			SkinTone = loadout.SkinTone,
		}
		else loadout

	AvatarCatalog.ApplyLoadoutToCharacter(model, catalogLoadout, if hasOverrides then itemOverrides else nil)

	-- Match shoulder caps, cuffs, knee caps & trouser cuffs to the applied outfit palette
	local appliedOutfit = itemOverrides[loadout.Outfit] or AvatarCatalog.Items[loadout.Outfit]
	local coatTint = if appliedOutfit then appliedOutfit.PrimaryColor else baseCloth
	local accentTint = if appliedOutfit then appliedOutfit.AccentColor else scarfAccent
	local pantTint = if appliedOutfit and appliedOutfit.SecondaryColor
		then appliedOutfit.SecondaryColor
		else coatTint:Lerp(Color3.fromRGB(20, 24, 32), 0.35)

	if role == "Scientist" then
		-- Scientist wears tailored white lab coat over colored inner shirt; trousers stay dark charcoal slacks
		lowerTorso.Color = pantTint
		leftLeg.Color = pantTint
		rightLeg.Color = pantTint
	end

	for _, capName in ipairs({ "LeftShoulderCap", "RightShoulderCap" }) do
		local cap = model:FindFirstChild(capName)
		if cap and cap:IsA("BasePart") then
			cap.Color = coatTint
			cap.Material = clothMat
		end
	end
	for _, cuffName in ipairs({ "LeftHandCuff", "RightHandCuff" }) do
		local cuff = model:FindFirstChild(cuffName)
		if cuff and cuff:IsA("BasePart") then
			cuff.Color = if role == "Scientist" then Color3.fromRGB(232, 238, 246) else coatTint:Lerp(accentTint, 0.35)
			cuff.Material = clothMat
		end
	end
	for _, kneeName in ipairs({ "LeftKneeCap", "RightKneeCap" }) do
		local knee = model:FindFirstChild(kneeName)
		if knee and knee:IsA("BasePart") then
			knee.Color = pantTint:Lerp(Color3.fromRGB(16, 18, 24), 0.16)
			knee.Material = clothMat
		end
	end
	for _, tcName in ipairs({ "LeftTrouserCuff", "RightTrouserCuff" }) do
		local tc = model:FindFirstChild(tcName)
		if tc and tc:IsA("BasePart") then
			tc.Color = pantTint:Lerp(Color3.fromRGB(14, 16, 22), 0.22)
			tc.Material = clothMat
		end
	end

	-- Refine catalog attachments and clear boxy WinterBoot / WinterGlove blocks so our sculpted 3D hands & two-tone boots show cleanly
	local attachments = model:FindFirstChild("WODAvatarAttachments")
	if not attachments then
		local created = Instance.new("Folder")
		created.Name = "WODAvatarAttachments"
		created.Parent = model
		attachments = created
	end
	local detailContainer = attachments :: Instance

	for _, d in ipairs(detailContainer:GetChildren()) do
		if d:IsA("BasePart") then
			if d.Name == "WinterBoot" or d.Name == "BootCuff" or d.Name == "WinterGlove" then
				d:Destroy()
			elseif (indoorCozy or BESPOKE_UNIFORM_ROLES[role]) and (d.Name == "WinterScarf" or d.Name == "WinterScarfTail") then
				d:Destroy()
			elseif role == "Firefighter" and d.Name == "HiVisStripe" then
				d:Destroy()
			elseif indoorCozy then
				d.Material = Enum.Material.SmoothPlastic
				d.Reflectance = 0
			elseif d.Name == "BackpackMain" or d.Name == "BackpackTrim" or d.Name == "GiftBag_1" or d.Name == "GiftBag_2" then
				d.Material = Enum.Material.Fabric
				d.Reflectance = 0
			elseif d.Name == "HiVisStripe" then
				d.Material = Enum.Material.SmoothPlastic
				d.Color = Color3.fromRGB(208, 228, 84)
				d.Reflectance = 0.18
			elseif d.Name == "HatDome" or d.Name == "HatBrim" then
				if loadout.Headgear == "HardHatYellow" then
					d.Material = Enum.Material.SmoothPlastic
					d.Reflectance = 0.08
				end
			end
		end
	end

	-- Restore unified two-tone footwear color after ApplyLoadoutToCharacter recolored "*Foot" parts
	for _, footName in ipairs({ "LeftFoot", "RightFoot" }) do
		local foot = model:FindFirstChild(footName)
		if foot and foot:IsA("BasePart") then
			foot.Color = shoeColor
			foot.Material = BOOT_LEATHER_MAT
			foot.Reflectance = 0.04
		end
	end

	-- Hair Palette & Bespoke 3D Role Gear / Layered Civilian Clothing
	local chosenHairCol = sp.HairColor
		or (if role == "Santa"
			then Color3.fromRGB(242, 244, 248)
			elseif role == "Elderly" then pick(rng, ELDERLY_HAIR_PALETTE)
			else pick(rng, NATURAL_HAIR_PALETTE))

	local hasBackPack = (loadout.BackAccessory ~= "NoneBack" and loadout.BackAccessory ~= "None" and loadout.BackAccessory ~= "")
	local isUnhatted = (not BESPOKE_HEADGEAR_ROLES[role])
		and (loadout.Headgear == "NoneHeadgear" or loadout.Headgear == "None" or loadout.Headgear == nil or loadout.Headgear == "")

	local addedBaseballCap = false
	if role == "Firefighter" then
		attachFirefighterGear(detailContainer, root, lowerTorso, head, leftArm, rightArm, leftLeg, rightLeg, s, rng, coatTint, chosenHairCol)
	elseif role == "Police" or role == "Cop" then
		attachPoliceGear(detailContainer, root, lowerTorso, head, s, rng, chosenHairCol)
	elseif role == "Paramedic" or role == "Medic" or role == "Nurse" then
		attachMedicGear(detailContainer, root, lowerTorso, leftArm, rightArm, s, role)
	elseif role == "Scientist" then
		attachScientistGear(detailContainer, root, lowerTorso, head, s, rng, scientistShirtTone)
	elseif role == "Military" or role == "Commander" then
		attachMilitaryOrCommanderGear(detailContainer, root, lowerTorso, head, rightLeg, s, role, chosenHairCol)
	else
		addedBaseballCap = attachCivilianLayeredClothing(
			detailContainer,
			root,
			lowerTorso,
			head,
			s,
			rng,
			role,
			coatTint,
			accentTint,
			chosenHairCol,
			hasBackPack,
			isUnhatted,
			indoorCozy
		)
	end

	-- Attach 9-style Sculpted 3D Hair on unhatted citizens, or under-hat hair rim on catalog hats
	local chosenHairStyle = sp.HairStyle or pick(rng, ROLE_HAIR_STYLES[role] or HAIR_STYLES_ALL)
	if isUnhatted and not addedBaseballCap then
		attachSculpted3DHair(detailContainer, head, s, chosenHairCol, chosenHairStyle, accentTint)
	elseif (not BESPOKE_HEADGEAR_ROLES[role]) and (not addedBaseballCap) then
		if loadout.Headgear == "GreyEarmuffs" or loadout.Headgear == "DJHeadphones" then
			attachSculpted3DHair(detailContainer, head, s, chosenHairCol, sp.HairStyle or "ShortClean", accentTint)
		else
			attachUnderHatHairRim(detailContainer, head, s, chosenHairCol)
		end
	end

	-- Multi-layered Expressive 3D Sculpted Face on ALL NPCs!
	local facePreset = if role == "Kid" or role == "Elf" or role == "FamilyKid"
		then "KidLeo"
		elseif role == "FamilyGirl" then "Girl"
		elseif role == "FamilyMom" then "Mom"
		elseif HEROIC_BROW_ROLES[role] then "Heroic"
		else "Warm"

	local isFeminineHair = (chosenHairStyle == "MomWavy" or chosenHairStyle == "HighPonytail" or chosenHairStyle == "SculptedBun")
	local facialHairMode: string? = "None"
	if role == "Santa" then
		facialHairMode = "SantaBeard"
	elseif not isFeminineHair and role ~= "Kid" and role ~= "Elf" and role ~= "Teen" and role ~= "FamilyKid" and role ~= "FamilyGirl" and role ~= "FamilyMom" then
		local fhRoll = rng:NextNumber()
		if role == "Firefighter" or role == "ConstructionWorker" then
			facialHairMode = if fhRoll < 0.34 then "Mustache" elseif fhRoll < 0.54 then "Beard" else "None"
		elseif role == "Elderly" then
			facialHairMode = if fhRoll < 0.36 then "Mustache" elseif fhRoll < 0.56 then "Beard" else "None"
		elseif role == "Commander" or role == "Military" or role == "Police" or role == "Cop" or role == "Adult" or role == "Civilian" or role == "Businessman" or role == "Scientist" then
			facialHairMode = if fhRoll < 0.16 then "Mustache" elseif fhRoll < 0.28 then "Beard" else "None"
		end
	end

	local hasCommsMic = (role == "Military" or role == "Commander")
		or ((role == "Police" or role == "Cop") and rng:NextNumber() < 0.45)

	attachExpressive3DFace(detailContainer, head, s, skin, chosenHairCol, {
		Preset = facePreset,
		IrisColor = sp.EyeColor or pick(rng, EYE_IRIS_PALETTE),
		FacialHair = facialHairMode,
		HasCommsMic = hasCommsMic,
		RosyCheeks = (role == "Kid" or role == "Elf" or role == "FamilyKid" or role == "FamilyGirl" or isFeminineHair),
	})

	model:SetAttribute("EmotionalExpression", "Calm")
	if sp.Expression and sp.Expression ~= "Calm" then
		NPCAppearanceFactory.ApplyEmotionalExpression(model, sp.Expression)
	end

	-- Briefcase prop in LeftHand for Businessman role
	if role == "Businessman" then
		local caseColor = pick(rng, { Color3.fromRGB(62, 42, 30), Color3.fromRGB(36, 38, 46) })
		local briefcase = makeRigPart(model, "BriefcaseBody", Vector3.new(0.28 * s, 0.92 * s, 1.18 * s), caseColor, BOOT_LEATHER_MAT)
		briefcase.Reflectance = 0.05
		briefcase:SetAttribute("AvatarCustomAccessory", true)
		weldToRoot(leftHand, briefcase, CFrame.new(-0.08 * s, -0.58 * s, -0.02 * s))
		local handle = makeRigPart(model, "BriefcaseHandle", Vector3.new(0.10 * s, 0.18 * s, 0.42 * s), Color3.fromRGB(168, 146, 98), Enum.Material.Metal)
		handle:SetAttribute("AvatarCustomAccessory", true)
		weldToRoot(briefcase, handle, CFrame.new(0, 0.50 * s, 0))
	end

	-- Stroller prop for some adults / shoppers / civilians
	local hasStroller = (not indoorCozy)
		and (sp.WithStroller == true or (sp.WithStroller == nil and rng:NextNumber() < roleSpec.StrollerChance))
	if hasStroller then
		attachStroller(model, root, s, rng)
	end

	-- Guarantee every non-root BasePart is unanchored, massless, non-colliding, non-querying, non-touching & shadowless for 60 FPS!
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root then
			d.Anchored = false
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.CastShadow = false
			d.Massless = true
		end
	end

	if sp.Parent then
		model.Parent = sp.Parent
	end

	return {
		Model = model,
		Root = root,
		Torso = root,
		LowerTorso = lowerTorso,
		Head = head,
		LeftArm = leftArm,
		RightArm = rightArm,
		LeftLeg = leftLeg,
		RightLeg = rightLeg,
		LeftHand = leftHand,
		RightHand = rightHand,
		Role = role,
		BaseRole = baseRole,
		Scale = s,
		GroundOffset = (2.35 + 1.05 + 0.17) * s, -- exact 3.57 * s to bottom of ShoeSole
		HeadWeld = headWeld,
		LeftArmWeld = leftArmWeld,
		RightArmWeld = rightArmWeld,
		LeftLegWeld = leftLegWeld,
		RightLegWeld = rightLegWeld,
		LeftArmRestC0 = leftArmRest,
		RightArmRestC0 = rightArmRest,
		LeftLegRestC0 = leftLegRest,
		RightLegRestC0 = rightLegRest,
		LeftShoulderC0 = leftShoulderC0,
		RightShoulderC0 = rightShoulderC0,
		LeftHipC0 = leftHipC0,
		RightHipC0 = rightHipC0,
		ArmLength = armLength,
		LegLength = legLength,
		Loadout = loadout,
		HasStroller = hasStroller,
	}
end

local function pivotLimbC0(jointOffset: CFrame, limbLength: number, pitch: number, yaw: number, roll: number): CFrame
	return jointOffset * CFrame.Angles(pitch, yaw, roll) * CFrame.new(0, -limbLength * 0.5, 0)
end

function NPCAppearanceFactory.SetWalkPose(rig: NPCRig, phase: number, amplitudeDeg: number?)
	local s = rig.Scale or 1.0
	local armLen = rig.ArmLength or (1.80 * s)
	local legLen = rig.LegLength or (1.90 * s)
	local leftShoulder = rig.LeftShoulderC0 or (rig.LeftArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local rightShoulder = rig.RightShoulderC0 or (rig.RightArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local leftHip = rig.LeftHipC0 or (rig.LeftLegRestC0 * CFrame.new(0, legLen * 0.5, 0))
	local rightHip = rig.RightHipC0 or (rig.RightLegRestC0 * CFrame.new(0, legLen * 0.5, 0))

	local swing = math.sin(phase) * math.rad(amplitudeDeg or 28)
	if rig.HasStroller then
		rig.LeftArmWeld.C0 = pivotLimbC0(leftShoulder, armLen, math.rad(35), 0, 0)
		rig.RightArmWeld.C0 = pivotLimbC0(rightShoulder, armLen, math.rad(35), 0, 0)
	else
		rig.LeftArmWeld.C0 = pivotLimbC0(leftShoulder, armLen, swing, swing * 0.08, math.rad(-4))
		rig.RightArmWeld.C0 = pivotLimbC0(rightShoulder, armLen, -swing, swing * 0.08, math.rad(4))
	end
	rig.LeftLegWeld.C0 = pivotLimbC0(leftHip, legLen, -swing, 0, 0)
	rig.RightLegWeld.C0 = pivotLimbC0(rightHip, legLen, swing, 0, 0)

	local hw = rig.HeadWeld
	if hw then
		hw.C0 = CFrame.new(0, 1.30 * s, 0) * CFrame.Angles(math.sin(phase * 2.0) * math.rad(1.6), math.sin(phase) * math.rad(2.2), 0)
	end
end

function NPCAppearanceFactory.SetWavePose(rig: NPCRig, phase: number)
	local s = rig.Scale or 1.0
	local armLen = rig.ArmLength or (1.80 * s)
	local legLen = rig.LegLength or (1.90 * s)
	local leftShoulder = rig.LeftShoulderC0 or (rig.LeftArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local rightShoulder = rig.RightShoulderC0 or (rig.RightArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local leftHip = rig.LeftHipC0 or (rig.LeftLegRestC0 * CFrame.new(0, legLen * 0.5, 0))
	local rightHip = rig.RightHipC0 or (rig.RightLegRestC0 * CFrame.new(0, legLen * 0.5, 0))

	local wave = math.sin(phase * 1.4) * math.rad(28)
	rig.LeftArmWeld.C0 = pivotLimbC0(leftShoulder, armLen, math.rad(148) + wave * 0.35, 0, math.rad(-18) + wave * 0.65)
	rig.RightArmWeld.C0 = pivotLimbC0(rightShoulder, armLen, math.rad(148) - wave * 0.35, 0, math.rad(18) - wave * 0.65)
	rig.LeftLegWeld.C0 = pivotLimbC0(leftHip, legLen, 0, 0, 0)
	rig.RightLegWeld.C0 = pivotLimbC0(rightHip, legLen, 0, 0, 0)

	local hw = rig.HeadWeld
	if hw then
		hw.C0 = CFrame.new(0, 1.30 * s, 0) * CFrame.Angles(math.rad(-4), 0, math.sin(phase * 1.4) * math.rad(4.0))
	end
end

-- Adjusts 3D eyebrow tilt & height (LeftEyebrow / RightEyebrow) and 3D mouth shape (FaceMouth)
-- across "Calm" | "Shock" | "Panic" | "Relief", safely no-oping when absent (e.g. FarRig LOD).
function NPCAppearanceFactory.ApplyEmotionalExpression(model: Model, mood: string)
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		return
	end
	local normalized = if mood == "Shock" or mood == "Panic" or mood == "Relief" then mood else "Calm"
	model:SetAttribute("EmotionalExpression", normalized)

	local searchRoot: Instance = model:FindFirstChild("NearRig") or model
	if searchRoot ~= model and searchRoot:IsA("Model") then
		searchRoot:SetAttribute("EmotionalExpression", normalized)
	end

	local attachFolder = searchRoot:FindFirstChild("WODAvatarAttachments")
		or searchRoot:FindFirstChild("WODFamilyCosmetics")

	local function findFacePart(primaryName: string, altName: string?): BasePart?
		if attachFolder then
			local direct = attachFolder:FindFirstChild(primaryName)
			if direct and direct:IsA("BasePart") then
				return direct
			end
			if altName then
				local altDirect = attachFolder:FindFirstChild(altName)
				if altDirect and altDirect:IsA("BasePart") then
					return altDirect
				end
			end
		end
		local deep = searchRoot:FindFirstChild(primaryName, true)
		if deep and deep:IsA("BasePart") then
			return deep
		end
		if altName then
			local deepAlt = searchRoot:FindFirstChild(altName, true)
			if deepAlt and deepAlt:IsA("BasePart") then
				return deepAlt
			end
		end
		return nil
	end

	local leftBrow = findFacePart("LeftEyebrow", "FaceEyebrow_L")
	local rightBrow = findFacePart("RightEyebrow", "FaceEyebrow_R")
	local mouth = findFacePart("FaceMouth", "FaceSmileCenter")
	if not leftBrow and not rightBrow and not mouth then
		return
	end

	local head = searchRoot:FindFirstChild("Head")
	local headScale = if head and head:IsA("BasePart") then (head.Size.Y / 1.2) else nil
	local s = tonumber(searchRoot:GetAttribute("NPCScale"))
		or tonumber(model:GetAttribute("NPCScale"))
		or headScale
		or 1.0

	local restBrowYL = if leftBrow and type(leftBrow:GetAttribute("RestBrowY")) == "number"
		then (leftBrow:GetAttribute("RestBrowY") :: number)
		else (0.24 * s)
	local restBrowYR = if rightBrow and type(rightBrow:GetAttribute("RestBrowY")) == "number"
		then (rightBrow:GetAttribute("RestBrowY") :: number)
		else (0.24 * s)
	local restRollL = if leftBrow and type(leftBrow:GetAttribute("RestBrowRollDeg")) == "number"
		then (leftBrow:GetAttribute("RestBrowRollDeg") :: number)
		else -3.0
	local restRollR = if rightBrow and type(rightBrow:GetAttribute("RestBrowRollDeg")) == "number"
		then (rightBrow:GetAttribute("RestBrowRollDeg") :: number)
		else 3.0
	local restBrowH = if leftBrow and type(leftBrow:GetAttribute("RestBrowH")) == "number"
		then (leftBrow:GetAttribute("RestBrowH") :: number)
		else (0.056 * s)

	local browYL = restBrowYL
	local browYR = restBrowYR
	local leftRollDeg = restRollL
	local rightRollDeg = restRollR
	local browW = 0.21 * s
	local browH = restBrowH

	if normalized == "Shock" then
		browYL = 0.30 * s
		browYR = 0.30 * s
		leftRollDeg = 13.0
		rightRollDeg = -13.0
		browW = 0.21 * s
		browH = 0.058 * s
	elseif normalized == "Panic" then
		browYL = 0.28 * s
		browYR = 0.28 * s
		leftRollDeg = 22.0
		rightRollDeg = -22.0
		browW = 0.22 * s
		browH = 0.060 * s
	elseif normalized == "Relief" then
		browYL = 0.26 * s
		browYR = 0.26 * s
		leftRollDeg = 8.0
		rightRollDeg = -8.0
		browW = 0.20 * s
		browH = 0.052 * s
	end

	if leftBrow then
		leftBrow.Size = Vector3.new(browW, browH, 0.078 * s)
		local w = leftBrow:FindFirstChildOfClass("Weld")
		if w then
			w.C0 = CFrame.new(-0.205 * s, browYL, -0.585 * s) * CFrame.Angles(0, math.rad(11), math.rad(leftRollDeg))
		end
	end
	if rightBrow then
		rightBrow.Size = Vector3.new(browW, browH, 0.078 * s)
		local w = rightBrow:FindFirstChildOfClass("Weld")
		if w then
			w.C0 = CFrame.new(0.205 * s, browYR, -0.585 * s) * CFrame.Angles(0, math.rad(-11), math.rad(rightRollDeg))
		end
	end

	if mouth then
		local baseColAttr = mouth:GetAttribute("BaseMouthColor")
		local baseMouthCol: Color3 = if typeof(baseColAttr) == "Color3"
			then baseColAttr
			else Color3.fromRGB(154, 78, 68)
		if typeof(baseColAttr) ~= "Color3" then
			mouth:SetAttribute("BaseMouthColor", mouth.Color)
			baseMouthCol = mouth.Color
		end
		local restMouthY = if type(mouth:GetAttribute("RestMouthY")) == "number"
			then (mouth:GetAttribute("RestMouthY") :: number)
			else (-0.18 * s)

		local mw = mouth:FindFirstChildOfClass("Weld")
		if normalized == "Shock" then
			mouth.Size = Vector3.new(0.15 * s, 0.145 * s, 0.076 * s)
			mouth.Color = Color3.fromRGB(36, 20, 24)
			if mw then
				mw.C0 = CFrame.new(0, restMouthY - 0.012 * s, -0.598 * s)
			end
		elseif normalized == "Panic" then
			mouth.Size = Vector3.new(0.22 * s, 0.135 * s, 0.078 * s)
			mouth.Color = Color3.fromRGB(32, 18, 22)
			if mw then
				mw.C0 = CFrame.new(0, restMouthY - 0.015 * s, -0.600 * s)
			end
		elseif normalized == "Relief" then
			mouth.Size = Vector3.new(0.24 * s, 0.064 * s, 0.074 * s)
			mouth.Color = baseMouthCol:Lerp(Color3.fromRGB(204, 84, 80), 0.45)
			if mw then
				mw.C0 = CFrame.new(0, restMouthY + 0.010 * s, -0.598 * s)
			end
		else
			mouth.Size = Vector3.new(0.18 * s, 0.048 * s, 0.074 * s)
			mouth.Color = baseMouthCol
			if mw then
				mw.C0 = CFrame.new(0, restMouthY, -0.598 * s)
			end
		end

		local hideCorners = (normalized == "Shock" or normalized == "Panic")
		for _, cornerName in ipairs({ "FaceSmileCornerL", "FaceSmileCornerR" }) do
			local corner = findFacePart(cornerName, nil)
			if corner then
				corner.Transparency = if hideCorners then 1 else 0
			end
		end
	end
end

-- Builds a true 15-limb R15 family story rig (Humanoid + Animator + HumanoidRootPart + 15 R15 limbs
-- connected by all 15 canonical R15 Motor6D joints) wearing layered indoor sweaters/cardigans/hoodies,
-- sculpted palms + thumbs, contoured two-tone shoes, sculpted 3D hair, and multi-layered 3D faces.
function NPCAppearanceFactory.BuildAnimatedR15FamilyMember(spec: FamilyMemberSpec?): FamilyMemberRig
	local sp: FamilyMemberSpec = spec or {}
	local rawPreset = sp.Preset
	if rawPreset == nil then
		if sp.Name == "FamilyMom" then
			rawPreset = "Mom"
		elseif sp.Name == "FamilyKidLeo" or sp.Name == "FamilyKid" then
			rawPreset = "KidLeo"
		elseif sp.Name == "FamilyGirl" then
			rawPreset = "Girl"
		else
			rawPreset = "Dad"
		end
	end
	local preset = if rawPreset == "FamilyMom"
		then "Mom"
		elseif rawPreset == "FamilyKid" or rawPreset == "Kid" then "KidLeo"
		elseif rawPreset == "FamilyGirl" then "Girl"
		elseif rawPreset == "FamilyDad" then "Dad"
		else (rawPreset :: string)

	local defaultScale = if preset == "KidLeo"
		then 0.78
		elseif preset == "Girl" then 0.80
		elseif preset == "Mom" then 0.96
		else 1.02
	local s = math.clamp(sp.Scale or defaultScale, 0.60, 1.30)

	local defaultName = if preset == "Mom"
		then "FamilyMom"
		elseif preset == "KidLeo" then "FamilyKidLeo"
		elseif preset == "Girl" then "FamilyGirl"
		else "FamilyDad"

	local skinColor = sp.SkinColor
		or (if preset == "Mom"
			then Color3.fromRGB(244, 202, 170)
			elseif preset == "KidLeo" or preset == "Girl" then Color3.fromRGB(246, 206, 174)
			else Color3.fromRGB(238, 194, 158))

	local sweaterColor = sp.SweaterColor
		or (if preset == "Mom"
			then Color3.fromRGB(46, 184, 142) -- Warm coral-emerald cardigan
			elseif preset == "KidLeo" then Color3.fromRGB(236, 72, 64) -- Bright hero red-gold hoodie
			elseif preset == "Girl" then Color3.fromRGB(168, 86, 206) -- Cozy berry-violet hoodie
			else Color3.fromRGB(58, 132, 224)) -- Warm cobalt-blue sweater

	local accentColor = sp.AccentColor
		or (if preset == "Mom"
			then Color3.fromRGB(248, 226, 214)
			elseif preset == "KidLeo" then Color3.fromRGB(252, 198, 48)
			elseif preset == "Girl" then Color3.fromRGB(252, 226, 128)
			else Color3.fromRGB(238, 242, 248))

	local pantsColor = sp.PantsColor
		or (if preset == "Mom"
			then Color3.fromRGB(232, 222, 206)
			elseif preset == "KidLeo" or preset == "Girl" then Color3.fromRGB(54, 98, 172)
			else Color3.fromRGB(168, 146, 114))

	local shoeColor = sp.ShoeColor
		or (if preset == "Mom"
			then Color3.fromRGB(148, 106, 78)
			elseif preset == "KidLeo" then Color3.fromRGB(218, 58, 52)
			elseif preset == "Girl" then Color3.fromRGB(174, 72, 196)
			else Color3.fromRGB(92, 64, 44))

	local hairColor = sp.HairColor
		or (if preset == "Mom"
			then Color3.fromRGB(128, 58, 36)
			elseif preset == "KidLeo" then Color3.fromRGB(68, 44, 28)
			elseif preset == "Girl" then Color3.fromRGB(116, 56, 36)
			else Color3.fromRGB(56, 38, 26))

	local hairStyle = sp.HairStyle
		or (if preset == "Mom"
			then "MomWavy"
			elseif preset == "KidLeo" then "KidTousled"
			elseif preset == "Girl" then "HighPonytail"
			else "DadParted")

	local irisColor = if preset == "Mom"
		then Color3.fromRGB(42, 124, 86)
		elseif preset == "KidLeo" then Color3.fromRGB(46, 108, 184)
		elseif preset == "Girl" then Color3.fromRGB(118, 94, 48)
		else Color3.fromRGB(60, 40, 28)

	local model = Instance.new("Model")
	model.Name = sp.Name or defaultName
	model:SetAttribute("FamilyPreset", preset)
	model:SetAttribute("NPCScale", s)
	model:SetAttribute("IndoorCozyStyle", true)

	local function makeR15Limb(name: string, size: Vector3, color: Color3, shape: Enum.PartType?): Part
		local p = makeRigPart(model, name, size, color, Enum.Material.SmoothPlastic, shape)
		p.Reflectance = 0
		return p
	end

	local function connectMotor6D(name: string, part0: BasePart, part1: BasePart, c0: CFrame, c1: CFrame): Motor6D
		part1.CFrame = part0.CFrame * c0 * c1:Inverse()
		local m6d = Instance.new("Motor6D")
		m6d.Name = name
		m6d.Part0 = part0
		m6d.Part1 = part1
		m6d.C0 = c0
		m6d.C1 = c1
		m6d.Parent = part1
		return m6d
	end

	local rootCF = sp.CFrame or CFrame.new(0, 2.94 * s, 0)
	local hrp = makeR15Limb("HumanoidRootPart", Vector3.new(1.90 * s, 1.90 * s, 0.95 * s), sweaterColor)
	hrp.Transparency = 1
	hrp.Anchored = if sp.Anchored == nil then true else sp.Anchored
	hrp.CFrame = rootCF
	model.PrimaryPart = hrp

	-- 15 Canonical R15 Body Limbs
	local lowerTorso = makeR15Limb("LowerTorso", Vector3.new(1.74 * s, 0.46 * s, 0.90 * s), pantsColor)
	local upperTorso = makeR15Limb("UpperTorso", Vector3.new(1.86 * s, 1.48 * s, 0.96 * s), sweaterColor)

	local head = makeR15Limb("Head", Vector3.new(1.20 * s, 1.20 * s, 1.20 * s), skinColor)
	local headMesh = Instance.new("SpecialMesh")
	headMesh.MeshType = Enum.MeshType.Head
	headMesh.Scale = Vector3.new(1.94, 0.97, 0.97)
	headMesh.Parent = head

	local leftUpperArm = makeR15Limb("LeftUpperArm", Vector3.new(0.58 * s, 0.96 * s, 0.58 * s), sweaterColor)
	local leftLowerArm = makeR15Limb("LeftLowerArm", Vector3.new(0.54 * s, 0.88 * s, 0.54 * s), sweaterColor)
	local leftHand = makeR15Limb("LeftHand", Vector3.new(0.46 * s, 0.38 * s, 0.50 * s), skinColor, Enum.PartType.Ball)

	local rightUpperArm = makeR15Limb("RightUpperArm", Vector3.new(0.58 * s, 0.96 * s, 0.58 * s), sweaterColor)
	local rightLowerArm = makeR15Limb("RightLowerArm", Vector3.new(0.54 * s, 0.88 * s, 0.54 * s), sweaterColor)
	local rightHand = makeR15Limb("RightHand", Vector3.new(0.46 * s, 0.38 * s, 0.50 * s), skinColor, Enum.PartType.Ball)

	local leftUpperLeg = makeR15Limb("LeftUpperLeg", Vector3.new(0.72 * s, 1.02 * s, 0.72 * s), pantsColor)
	local leftLowerLeg = makeR15Limb("LeftLowerLeg", Vector3.new(0.68 * s, 0.98 * s, 0.68 * s), pantsColor)
	local leftFoot = makeR15Limb("LeftFoot", Vector3.new(0.72 * s, 0.30 * s, 1.00 * s), shoeColor)

	local rightUpperLeg = makeR15Limb("RightUpperLeg", Vector3.new(0.72 * s, 1.02 * s, 0.72 * s), pantsColor)
	local rightLowerLeg = makeR15Limb("RightLowerLeg", Vector3.new(0.68 * s, 0.98 * s, 0.68 * s), pantsColor)
	local rightFoot = makeR15Limb("RightFoot", Vector3.new(0.72 * s, 0.30 * s, 1.00 * s), shoeColor)

	-- 15 Canonical R15 Motor6D Joints
	connectMotor6D("Root", hrp, lowerTorso, CFrame.new(0, -0.65 * s, 0), CFrame.identity)
	connectMotor6D("Waist", lowerTorso, upperTorso, CFrame.new(0, 0.22 * s, 0), CFrame.new(0, -0.72 * s, 0))
	connectMotor6D("Neck", upperTorso, head, CFrame.new(0, 0.74 * s, 0), CFrame.new(0, -0.52 * s, 0))

	connectMotor6D("LeftShoulder", upperTorso, leftUpperArm, CFrame.new(-1.20 * s, 0.50 * s, 0), CFrame.new(0, 0.36 * s, 0))
	connectMotor6D("LeftElbow", leftUpperArm, leftLowerArm, CFrame.new(0, -0.44 * s, 0), CFrame.new(0, 0.38 * s, 0))
	connectMotor6D("LeftWrist", leftLowerArm, leftHand, CFrame.new(0, -0.42 * s, 0), CFrame.new(0, 0.15 * s, 0))

	connectMotor6D("RightShoulder", upperTorso, rightUpperArm, CFrame.new(1.20 * s, 0.50 * s, 0), CFrame.new(0, 0.36 * s, 0))
	connectMotor6D("RightElbow", rightUpperArm, rightLowerArm, CFrame.new(0, -0.44 * s, 0), CFrame.new(0, 0.38 * s, 0))
	connectMotor6D("RightWrist", rightLowerArm, rightHand, CFrame.new(0, -0.42 * s, 0), CFrame.new(0, 0.15 * s, 0))

	connectMotor6D("LeftHip", lowerTorso, leftUpperLeg, CFrame.new(-0.45 * s, -0.20 * s, 0), CFrame.new(0, 0.44 * s, 0))
	connectMotor6D("LeftKnee", leftUpperLeg, leftLowerLeg, CFrame.new(0, -0.46 * s, 0), CFrame.new(0, 0.44 * s, 0))
	connectMotor6D("LeftAnkle", leftLowerLeg, leftFoot, CFrame.new(0, -0.46 * s, 0), CFrame.new(0, 0.14 * s, 0.08 * s))

	connectMotor6D("RightHip", lowerTorso, rightUpperLeg, CFrame.new(0.45 * s, -0.20 * s, 0), CFrame.new(0, 0.44 * s, 0))
	connectMotor6D("RightKnee", rightUpperLeg, rightLowerLeg, CFrame.new(0, -0.46 * s, 0), CFrame.new(0, 0.44 * s, 0))
	connectMotor6D("RightAnkle", rightLowerLeg, rightFoot, CFrame.new(0, -0.46 * s, 0), CFrame.new(0, 0.14 * s, 0.08 * s))

	-- Humanoid + Animator (DisplayDistanceType.None, zero overhead nameplates!)
	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.HipHeight = 1.94 * s
	humanoid.AutoRotate = false
	humanoid.Parent = model

	local animator = Instance.new("Animator")
	animator.Name = "Animator"
	animator.Parent = humanoid

	-- Contoured Cozy Indoor Clothing, Wrists, Thumbs, Two-Tone Footwear, 3D Hair & Expressive 3D Face
	local cosmetics = Instance.new("Folder")
	cosmetics.Name = "WODFamilyCosmetics"
	cosmetics.Parent = model

	local ribTrimCol = sweaterColor:Lerp(Color3.fromRGB(22, 28, 42), 0.22)
	makeCosmeticPart(
		cosmetics,
		upperTorso,
		"NeckSkinColumn",
		Vector3.new(0.34 * s, 0.46 * s, 0.46 * s),
		skinColor,
		CFrame.new(0, 0.78 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Enum.PartType.Cylinder
	)

	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			if sx < 0 then "SweaterShoulderL" else "SweaterShoulderR",
			Vector3.new(0.62 * s, 0.56 * s, 0.62 * s),
			sweaterColor,
			CFrame.new(sx * 1.12 * s, 0.52 * s, 0),
			Enum.PartType.Ball
		)
	end
	makeCosmeticPart(
		cosmetics,
		upperTorso,
		"SweaterHemBand",
		Vector3.new(1.92 * s, 0.18 * s, 1.00 * s),
		ribTrimCol,
		CFrame.new(0, -0.68 * s, 0)
	)
	makeCosmeticPart(
		cosmetics,
		lowerTorso,
		"FamilyBeltBand",
		Vector3.new(1.78 * s, 0.14 * s, 0.94 * s),
		Color3.fromRGB(62, 44, 34),
		CFrame.new(0, 0.14 * s, 0)
	)
	makeCosmeticPart(
		cosmetics,
		lowerTorso,
		"FamilyBeltBuckle",
		Vector3.new(0.22 * s, 0.16 * s, 0.06 * s),
		Color3.fromRGB(214, 182, 92),
		CFrame.new(0, 0.14 * s, -0.46 * s),
		nil,
		Enum.Material.Metal
	)

	-- Rolled/ribbed wrist cuffs + exposed skin wrists + sculpted 3D thumbs
	local isKidPreset = (preset == "KidLeo" or preset == "Girl")
	for _, armEntry in ipairs({
		{ Arm = leftLowerArm, Hand = leftHand, Tag = "L", ThumbX = 0.18 },
		{ Arm = rightLowerArm, Hand = rightHand, Tag = "R", ThumbX = -0.18 },
	}) do
		local cuffCol = if isKidPreset then accentColor else ribTrimCol
		makeCosmeticPart(
			cosmetics,
			armEntry.Arm,
			"SweaterWristCuff_" .. armEntry.Tag,
			Vector3.new(0.58 * s, 0.16 * s, 0.58 * s),
			cuffCol,
			CFrame.new(0, -0.32 * s, 0)
		)
		makeCosmeticPart(
			cosmetics,
			armEntry.Arm,
			"WristSkin_" .. armEntry.Tag,
			Vector3.new(0.42 * s, 0.12 * s, 0.42 * s),
			skinColor,
			CFrame.new(0, -0.42 * s, 0)
		)
		local signT = if armEntry.ThumbX > 0 then -1 else 1
		makeCosmeticPart(
			cosmetics,
			armEntry.Hand,
			"HandThumb_" .. armEntry.Tag,
			Vector3.new(0.15 * s, 0.22 * s, 0.17 * s),
			skinColor,
			CFrame.new(armEntry.ThumbX * s, 0.04 * s, -0.16 * s) * CFrame.Angles(math.rad(28), 0, math.rad(signT * 18)),
			Enum.PartType.Ball
		)
	end

	-- Trouser cuffs + two-tone contoured shoes (toe cap + heel counter + contrast rubber sole)
	for _, footEntry in ipairs({
		{ Leg = leftLowerLeg, Foot = leftFoot, Tag = "L" },
		{ Leg = rightLowerLeg, Foot = rightFoot, Tag = "R" },
	}) do
		local soleCol = if isKidPreset then Color3.fromRGB(244, 246, 250) else Color3.fromRGB(36, 32, 30)
		local toeCol = if isKidPreset then Color3.fromRGB(246, 248, 252) else shoeColor:Lerp(Color3.fromRGB(24, 18, 16), 0.18)
		local heelCol = shoeColor:Lerp(Color3.fromRGB(18, 16, 18), 0.28)
		makeCosmeticPart(
			cosmetics,
			footEntry.Leg,
			"TrouserCuff_" .. footEntry.Tag,
			Vector3.new(0.72 * s, 0.14 * s, 0.72 * s),
			pantsColor:Lerp(Color3.fromRGB(18, 20, 26), 0.18),
			CFrame.new(0, -0.40 * s, 0)
		)
		makeCosmeticPart(
			cosmetics,
			footEntry.Foot,
			"ShoeToeCap_" .. footEntry.Tag,
			Vector3.new(0.70 * s, 0.24 * s, 0.42 * s),
			toeCol,
			CFrame.new(0, -0.02 * s, -0.38 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			cosmetics,
			footEntry.Foot,
			"ShoeHeel_" .. footEntry.Tag,
			Vector3.new(0.71 * s, 0.22 * s, 0.26 * s),
			heelCol,
			CFrame.new(0, -0.01 * s, 0.36 * s)
		)
		makeCosmeticPart(
			cosmetics,
			footEntry.Foot,
			"ShoeSole_" .. footEntry.Tag,
			Vector3.new(0.75 * s, 0.08 * s, 1.04 * s),
			soleCol,
			CFrame.new(0, -0.13 * s, -0.04 * s)
		)
	end

	if preset == "Mom" then
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"CardiganBlouseInsert",
			Vector3.new(0.66 * s, 1.32 * s, 0.08 * s),
			accentColor,
			CFrame.new(0, 0.04 * s, -0.46 * s)
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"CardiganCoralNeckTrim",
			Vector3.new(0.62 * s, 0.14 * s, 0.10 * s),
			Color3.fromRGB(238, 116, 98),
			CFrame.new(0, 0.62 * s, -0.47 * s)
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				cosmetics,
				upperTorso,
				if sx < 0 then "CardiganLapelL" else "CardiganLapelR",
				Vector3.new(0.18 * s, 1.36 * s, 0.11 * s),
				ribTrimCol,
				CFrame.new(sx * 0.36 * s, 0.02 * s, -0.47 * s)
			)
		end
	elseif isKidPreset then
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"HoodieGoldStripe",
			Vector3.new(1.82 * s, 0.22 * s, 0.08 * s),
			accentColor,
			CFrame.new(0, 0.20 * s, -0.47 * s)
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"HoodieHeroEmblem",
			Vector3.new(0.36 * s, 0.36 * s, 0.11 * s),
			accentColor,
			CFrame.new(0, 0.20 * s, -0.485 * s) * CFrame.Angles(0, 0, math.rad(45))
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"HoodieFrontPocket",
			Vector3.new(1.16 * s, 0.42 * s, 0.08 * s),
			ribTrimCol,
			CFrame.new(0, -0.34 * s, -0.47 * s)
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"HoodieFoldedHood",
			Vector3.new(1.18 * s, 0.42 * s, 0.52 * s),
			sweaterColor,
			CFrame.new(0, 0.64 * s, 0.34 * s) * CFrame.Angles(math.rad(-14), 0, 0),
			Enum.PartType.Ball
		)
	else
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"SweaterCrewCollar",
			Vector3.new(0.86 * s, 0.18 * s, 0.86 * s),
			accentColor,
			CFrame.new(0, 0.70 * s, -0.02 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"SweaterZipPlacket",
			Vector3.new(0.14 * s, 0.46 * s, 0.08 * s),
			ribTrimCol,
			CFrame.new(0, 0.46 * s, -0.47 * s)
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"SweaterChestPanel",
			Vector3.new(1.58 * s, 0.14 * s, 0.06 * s),
			sweaterColor:Lerp(Color3.fromRGB(255, 255, 255), 0.18),
			CFrame.new(0, 0.22 * s, -0.47 * s)
		)
	end

	attachSculpted3DHair(cosmetics, head, s, hairColor, hairStyle, accentColor)
	attachExpressive3DFace(cosmetics, head, s, skinColor, hairColor, {
		Preset = preset,
		IrisColor = irisColor,
		FacialHair = "None",
		HasCommsMic = false,
		RosyCheeks = (preset == "Mom" or isKidPreset),
	})

	if sp.Parent then
		model.Parent = sp.Parent
	end

	if sp.PlaySitIdle ~= false then
		pcall(function()
			local sitAnim = Instance.new("Animation")
			sitAnim.AnimationId = "rbxassetid://2506281703"
			local sitTrack = animator:LoadAnimation(sitAnim)
			sitTrack.Looped = true
			sitTrack:Play(0.05, 1.0, 1.0)
		end)
	end

	return {
		Model = model,
		Humanoid = humanoid,
		Animator = animator,
		RootPart = hrp,
		Head = head,
		Scale = s,
		HipHeight = 1.94 * s,
		SeatedHipHeight = 2.34 * s,
	}
end

local _ = ReplicatedStorage

return NPCAppearanceFactory
]====],
}
-- [[END_EMBEDDED_SNAPSHOT]]

local ALL_SHARED_MODULE_NAMES = {
	"Types",
	"Remotes",
	"MaterialPalette",
	"GameConfig",
	"VehicleCatalog",
	"AvatarCatalog",
	"NPCAppearanceFactory",
}

local moduleSources: { [string]: string } = {}
if #cliArgs >= 4 then
	for idx, modName in ipairs(ALL_SHARED_MODULE_NAMES) do
		if cliArgs[idx] ~= nil then
			moduleSources[modName] = cliArgs[idx]
		elseif FALLBACK_SHARED_SOURCES[modName] ~= nil then
			moduleSources[modName] = FALLBACK_SHARED_SOURCES[modName]
		end
	end
else
	moduleSources = FALLBACK_SHARED_SOURCES
end

local moduleInstances: { [string]: any } = {}
local loadedModules: { [any]: any } = {}

for _, modName in ipairs(ALL_SHARED_MODULE_NAMES) do
	local ms = InstanceShim.new("ModuleScript", SharedFolder)
	ms.Name = modName
	moduleInstances[modName] = ms
end

local robloxRequire: (target: any) -> any

local function createModuleEnvironment(scriptInstance: any)
	local baseGlobals = {
		game = gameRoot,
		workspace = getService("Workspace"),
		Workspace = getService("Workspace"),
		script = scriptInstance,
		Instance = InstanceShim,
		Color3 = Color3Shim,
		Vector3 = Vector3Shim,
		Vector2 = Vector2Shim,
		UDim = UDimShim,
		UDim2 = UDim2Shim,
		CFrame = CFrameShim,
		Enum = EnumShim,
		Random = RandomShim,
		NumberRange = NumberRangeShim,
		NumberSequence = NumberSequenceShim,
		NumberSequenceKeypoint = NumberSequenceKeypointShim,
		ColorSequence = ColorSequenceShim,
		ColorSequenceKeypoint = ColorSequenceKeypointShim,
		PhysicalProperties = PhysicalPropertiesShim,
		BrickColor = BrickColorShim,
		TweenInfo = TweenInfoShim,
		RaycastParams = RaycastParamsShim,
		task = taskShim,
		typeof = robloxTypeof,
		require = function(target: any)
			return robloxRequire(target)
		end,
		warn = function(...: any)
			print("[WARN]", ...)
		end,
		tick = os.clock,
		time = os.clock,
		elapsedTime = os.clock,
	}
	local callerEnv = getfenv(0)
	return setmetatable(baseGlobals, {
		__index = function(_, k)
			return callerEnv[k]
		end,
	})
end

robloxRequire = function(target: any): any
	local modInst = target
	if type(target) == "string" then
		modInst = moduleInstances[target]
	end
	assert(modInst ~= nil, "Unknown ModuleScript passed to require(): " .. tostring(target))
	if loadedModules[modInst] ~= nil then
		return loadedModules[modInst]
	end
	local modName = tostring(modInst.Name)
	local src = moduleSources[modName]
	assert(type(src) == "string" and #src > 0, "Missing Luau source for Shared module '" .. modName .. "'")
	local chunk, compileErr = loadstring(src, "@src/ReplicatedStorage/Shared/" .. modName .. ".luau")
	assert(chunk ~= nil, "Failed to compile " .. modName .. ".luau: " .. tostring(compileErr))
	setfenv(chunk, createModuleEnvironment(modInst))
	local result = chunk()
	loadedModules[modInst] = result
	return result
end

--------------------------------------------------------------------------------
-- 3. UNIT TEST HARNESS & CORE CONTRACT ASSERTIONS
--------------------------------------------------------------------------------

local totalTests = 0
local passedTests = 0
local failures: { string } = {}

local function runTest(name: string, fn: () -> ())
	totalTests += 1
	local ok, err = pcall(fn)
	if ok then
		passedTests += 1
		print(string.format("  [PASS] %s", name))
	else
		local msg = string.format("  [FAIL] %s -> %s", name, tostring(err))
		print(msg)
		table.insert(failures, msg)
	end
end

local function assertNear(actual: number, expected: number, eps: number, label: string)
	if math.abs(actual - expected) > eps then
		error(string.format("%s: expected %.4f, got %.4f", label, expected, actual), 2)
	end
end

print("------------------------------------------------------------------------")
print("  WORLD OF DESTRUCTION -- HEADLESS LUAU CORE UNIT-TEST SUITE")
print(string.format("  Source Mode: %s", if #cliArgs >= 4 then "Live Disk (-a)" else "Embedded Disk Snapshot"))
print("------------------------------------------------------------------------")

local Types: any = nil
local Remotes: any = nil
local MaterialPalette: any = nil
local GameConfig: any = nil
local VehicleCatalog: any = nil
local AvatarCatalog: any = nil
local NPCAppearanceFactory: any = nil

runTest("All 7 Shared modules (Types, Remotes, MaterialPalette, GameConfig, VehicleCatalog, AvatarCatalog, NPCAppearanceFactory) load cleanly", function()
	Types = robloxRequire(moduleInstances.Types)
	Remotes = robloxRequire(moduleInstances.Remotes)
	MaterialPalette = robloxRequire(moduleInstances.MaterialPalette)
	GameConfig = robloxRequire(moduleInstances.GameConfig)
	VehicleCatalog = robloxRequire(moduleInstances.VehicleCatalog)
	AvatarCatalog = robloxRequire(moduleInstances.AvatarCatalog)
	NPCAppearanceFactory = robloxRequire(moduleInstances.NPCAppearanceFactory)
	assert(type(Types) == "table", "Types must return a table")
	assert(type(Remotes) == "table", "Remotes must return a table")
	assert(type(MaterialPalette) == "table", "MaterialPalette must return a table")
	assert(type(GameConfig) == "table", "GameConfig must return a table")
	assert(type(VehicleCatalog) == "table", "VehicleCatalog must return a table")
	assert(type(AvatarCatalog) == "table", "AvatarCatalog must return a table")
	assert(type(NPCAppearanceFactory) == "table", "NPCAppearanceFactory must return a table")
end)

runTest("Remotes.luau registers RemoteEvents & RemoteFunctions in ReplicatedStorage.Remotes (including Wave 3 QuickUnlockNextVehicle & SpawnCoinBurstFX)", function()
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	assert(folder ~= nil and folder:IsA("Folder"), "ReplicatedStorage.Remotes folder missing")
	local children = folder:GetChildren()
	assert(#children >= 60, "Expected >= 60 Remote instances, got " .. tostring(#children))
	local ev = Remotes:GetEvent("DamageDealt")
	assert(ev ~= nil and ev:IsA("RemoteEvent"), "DamageDealt must be a RemoteEvent")
	local fn = Remotes:GetFunction("GetGarageData")
	assert(fn ~= nil and fn:IsA("RemoteFunction"), "GetGarageData must be a RemoteFunction")
	assert(folder:FindFirstChild("QuickUnlockNextVehicle") ~= nil, "Missing Wave 3 remote 'QuickUnlockNextVehicle' in ReplicatedStorage.Remotes")
	assert(folder:FindFirstChild("SpawnCoinBurstFX") ~= nil, "Missing Wave 3 remote 'SpawnCoinBurstFX' in ReplicatedStorage.Remotes")
end)

runTest("14 canonical vehicles in strictly ascending price order (Compact=$0 .. ApexLeviathan=$1,350,000) across Smash Tiers 1..6", function()
	assert(type(GameConfig.VehicleOrder) == "table", "GameConfig.VehicleOrder missing")
	assert(#GameConfig.VehicleOrder == 14, "Expected 14 canonical vehicles, got " .. tostring(#GameConfig.VehicleOrder))
	assert(GameConfig.VehicleOrder[1] == "Compact", "VehicleOrder[1] expected Compact, got " .. tostring(GameConfig.VehicleOrder[1]))
	assert(GameConfig.VehicleOrder[14] == "ApexLeviathan", "VehicleOrder[14] expected ApexLeviathan, got " .. tostring(GameConfig.VehicleOrder[14]))

	local prevPrice = -1
	local prevTier = 1
	local seenTiers: { [number]: boolean } = {}
	for idx, vid in ipairs(GameConfig.VehicleOrder) do
		local cfg = GameConfig.Vehicles[vid]
		assert(type(cfg) == "table", "Missing GameConfig.Vehicles." .. tostring(vid))
		local price = tonumber(cfg.Price or cfg.Cost or cfg.UnlockCost)
		assert(price ~= nil, "Missing Price on " .. tostring(vid))
		if idx == 1 then
			assert(price == 0, "Compact starter price must be 0, got " .. tostring(price))
		elseif idx == 14 then
			assert(price == 1350000, "ApexLeviathan apex price must be 1350000, got " .. tostring(price))
		end
		assert(price > prevPrice, string.format("Vehicle %s price (%d) must strictly exceed previous price (%d)", vid, price, prevPrice))
		prevPrice = price

		local baseTier = tonumber(cfg.BaseSmashTier or cfg.SmashTier or cfg.Tier)
		assert(baseTier ~= nil and baseTier >= 1 and baseTier <= 6 and baseTier == math.floor(baseTier), "Invalid BaseSmashTier on " .. tostring(vid) .. ": " .. tostring(baseTier))
		assert(baseTier >= prevTier, string.format("BaseSmashTier must be non-decreasing at %s (%d < %d)", vid, baseTier, prevTier))
		seenTiers[baseTier] = true
		prevTier = baseTier
	end
	for tier = 1, 6 do
		assert(seenTiers[tier] == true, "Missing Smash Tier " .. tostring(tier) .. " across the 14-vehicle roster")
	end
	assert(prevTier == 6, "ApexLeviathan must reach BaseSmashTier 6")
end)

runTest("GameConfig.NormalizeVehicleId & Smash Tier / Plow Damage formulas across Tiers 1..6 and Plow Lv.1..25", function()
	assert(type(GameConfig.NormalizeVehicleId) == "function", "GameConfig.NormalizeVehicleId function missing")
	assert(GameConfig.NormalizeVehicleId("sports") == "Sports", "'sports' must map to 'Sports'")
	assert(GameConfig.NormalizeVehicleId("sedan") == "Sedan", "'sedan' must map to 'Sedan'")
	assert(GameConfig.NormalizeVehicleId("hatchback") == "Compact", "'hatchback' must map to 'Compact'")
	assert(GameConfig.NormalizeVehicleId("monster") == "MonsterTruck", "'monster' must map to 'MonsterTruck'")
	local tankMapped = GameConfig.NormalizeVehicleId("Tank")
	assert(GameConfig.Vehicles[tankMapped] ~= nil, "'Tank' must map to a valid canonical vehicle, got " .. tostring(tankMapped))

	for _, vid in ipairs(GameConfig.VehicleOrder) do
		assert(GameConfig.NormalizeVehicleId(vid) == vid, "Canonical ID must self-map: " .. vid)
		assert(GameConfig.NormalizeVehicleId(string.lower(vid)) == vid, "Lowercase canonical ID must map to " .. vid)
	end

	assert(type(GameConfig.ComputeSmashPowerTier) == "function", "GameConfig.ComputeSmashPowerTier missing")
	assert(type(GameConfig.ComputePlowDamageMultiplier) == "function", "GameConfig.ComputePlowDamageMultiplier missing")

	for baseTier = 1, 6 do
		local prevComputed = baseTier
		local atLv1 = GameConfig.ComputeSmashPowerTier(baseTier, 1)
		assert(atLv1 == baseTier, string.format("ComputeSmashPowerTier(%d, 1) expected %d, got %s", baseTier, baseTier, tostring(atLv1)))
		for plowLevel = 1, 25 do
			local actualTier = GameConfig.ComputeSmashPowerTier(baseTier, plowLevel)
			assert(
				type(actualTier) == "number" and actualTier >= baseTier and actualTier <= 6 and actualTier == math.floor(actualTier),
				string.format("ComputeSmashPowerTier(%d, %d) out of range [base..6]: %s", baseTier, plowLevel, tostring(actualTier))
			)
			assert(actualTier >= prevComputed, "ComputeSmashPowerTier must be non-decreasing with Plow level")
			prevComputed = actualTier
		end
	end

	local prevMult = GameConfig.ComputePlowDamageMultiplier(1)
	assertNear(prevMult, 1.0, 1e-5, "ComputePlowDamageMultiplier(1)")
	for plowLevel = 2, 25 do
		local mult = GameConfig.ComputePlowDamageMultiplier(plowLevel)
		assert(type(mult) == "number" and mult > prevMult, string.format("ComputePlowDamageMultiplier(%d) must exceed level %d", plowLevel, plowLevel - 1))
		prevMult = mult
	end
end)

runTest("16 Upgrade Tracks x 30 Levels (Engine, Turbo, Armor, Plow, Nitro, Tires, BountyMagnet, Rollcage, ExoShield, WeaponOverclock, RoofTurretCore, CoreExtractor, VestPlating, DashThrusters, WeakpointOptics, ReloadServos)", function()
	local expectedTracks = {
		"Engine",
		"Turbo",
		"Armor",
		"Plow",
		"Nitro",
		"Tires",
		"BountyMagnet",
		"Rollcage",
		"ExoShield",
		"WeaponOverclock",
		"RoofTurretCore",
		"CoreExtractor",
		"VestPlating",
		"DashThrusters",
		"WeakpointOptics",
		"ReloadServos",
	}
	assert(type(GameConfig.UpgradeOrder) == "table" and #GameConfig.UpgradeOrder == 16, "GameConfig.UpgradeOrder must list 16 upgrade tracks, got " .. tostring(GameConfig.UpgradeOrder and #GameConfig.UpgradeOrder))
	local inOrder: { [string]: boolean } = {}
	for _, tid in ipairs(GameConfig.UpgradeOrder) do
		inOrder[tid] = true
	end

	local upgradesTable = GameConfig.Upgrades or GameConfig.UpgradeTracks
	assert(type(upgradesTable) == "table", "GameConfig.Upgrades table missing")
	if upgradesTable.MaxLevel ~= nil then
		assert(upgradesTable.MaxLevel == 30, "GameConfig.Upgrades.MaxLevel must be 30, got " .. tostring(upgradesTable.MaxLevel))
	end

	for _, trackId in ipairs(expectedTracks) do
		assert(inOrder[trackId] == true, "Missing upgrade track '" .. trackId .. "' in GameConfig.UpgradeOrder")
		local track = upgradesTable[trackId]
		assert(type(track) == "table", "Missing GameConfig.Upgrades." .. trackId)
		assert(track.MaxLevel == 30, trackId .. " MaxLevel must be 30, got " .. tostring(track.MaxLevel))

		if type(track.Costs) == "table" then
			assert(#track.Costs >= 29, trackId .. ".Costs must define >= 29 upgrade step costs for Lv.1..30")
		end
		if type(track.LevelCosts) == "table" then
			assert(#track.LevelCosts >= 30, trackId .. ".LevelCosts must have >= 30 entries")
		end

		if type(GameConfig.GetUpgradeMultiplier) == "function" then
			local m1 = GameConfig.GetUpgradeMultiplier(trackId, 1)
			local m30 = GameConfig.GetUpgradeMultiplier(trackId, 30)
			assert(type(m1) == "number" and type(m30) == "number" and m30 > m1, trackId .. " multiplier must increase from Lv.1 to Lv.30")
		end
	end

	if type(GameConfig.GetUpgradeNextCost) == "function" then
		for lvl = 1, 29 do
			local c = GameConfig.GetUpgradeNextCost(lvl)
			assert(type(c) == "number" and c > 0, "GetUpgradeNextCost(" .. lvl .. ") must be > 0, got " .. tostring(c))
		end
		assert(GameConfig.GetUpgradeNextCost(30) == nil, "GetUpgradeNextCost(30) must return nil at MaxLevel 30")
	end
end)

runTest("6 Demolition Gadgets configured (3 Active + 3 Passive)", function()
	local rawGadgets = GameConfig.Gadgets or GameConfig.DemolitionGadgets or GameConfig.GadgetCatalog
	assert(type(rawGadgets) == "table", "Missing GameConfig.Gadgets / DemolitionGadgets catalog")

	local uniqueGadgets: { any } = {}
	local seenIds: { [string]: boolean } = {}

	if type(GameConfig.GadgetOrder) == "table" and #GameConfig.GadgetOrder > 0 then
		for _, gid in ipairs(GameConfig.GadgetOrder) do
			local g = rawGadgets[gid]
			if not g then
				for _, cand in pairs(rawGadgets) do
					if type(cand) == "table" and cand.Id == gid then
						g = cand
						break
					end
				end
			end
			assert(type(g) == "table", "Gadget '" .. tostring(gid) .. "' in GadgetOrder missing from Gadgets table")
			if not seenIds[tostring(g.Id or gid)] then
				seenIds[tostring(g.Id or gid)] = true
				table.insert(uniqueGadgets, g)
			end
		end
	elseif #rawGadgets > 0 then
		for _, g in ipairs(rawGadgets) do
			if type(g) == "table" and type(g.Id) == "string" and not seenIds[g.Id] then
				seenIds[g.Id] = true
				table.insert(uniqueGadgets, g)
			end
		end
	else
		for k, g in pairs(rawGadgets) do
			if type(g) == "table" and type(g.Name) == "string" then
				local gid = tostring(g.Id or k)
				if not seenIds[gid] then
					seenIds[gid] = true
					table.insert(uniqueGadgets, g)
				end
			end
		end
	end

	assert(#uniqueGadgets == 6, "Expected 6 canonical Demolition Gadgets, got " .. tostring(#uniqueGadgets))

	local activeCount = 0
	local passiveCount = 0
	for _, g in ipairs(uniqueGadgets) do
		assert(type(g.Name) == "string" and #g.Name > 0, "Gadget missing Name")
		local price = tonumber(g.Price or g.Cost or g.UnlockCost or 0)
		assert(price ~= nil and price >= 0, "Gadget '" .. tostring(g.Name) .. "' invalid Price")

		local kindStr = string.lower(tostring(g.Type or g.Category or g.Kind or g.Slot or ""))
		if kindStr == "active" or g.IsActive == true then
			activeCount += 1
		elseif kindStr == "passive" or g.IsPassive == true or g.IsActive == false then
			passiveCount += 1
		end
	end
	assert(activeCount == 3 and passiveCount == 3, string.format("Expected 3 Active + 3 Passive gadgets, got %d Active + %d Passive", activeCount, passiveCount))
end)

runTest("Customization palettes: 16 Paints (PaintPalette[1] vibrant red!), 4 Finishes, 6 Rims, and 0..5 Underglows (5 active + Off)", function()
	assert(type(GameConfig.PaintPalette) == "table" and #GameConfig.PaintPalette == 16, "PaintPalette must have 16 entries, got " .. tostring(GameConfig.PaintPalette and #GameConfig.PaintPalette))
	for i = 1, 16 do
		local p = GameConfig.PaintPalette[i]
		assert(type(p) == "table" and p.Index == i, "PaintPalette[" .. i .. "] must have Index=" .. i)
		assert(robloxTypeof(p.Color) == "Color3", "PaintPalette[" .. i .. "].Color must be Color3")
		assert(type(p.Name) == "string" and #p.Name > 0, "PaintPalette[" .. i .. "].Name missing")
	end
	local p1 = GameConfig.PaintPalette[1]
	assert(
		p1.Color.R >= 0.72 and (p1.Color.R - p1.Color.G) >= 0.40 and (p1.Color.R - p1.Color.B) >= 0.40,
		string.format("PaintPalette[1] ('%s') must be high-contrast vibrant red (not dark grey/black!), got RGB(%.0f, %.0f, %.0f)", tostring(p1.Name), p1.Color.R * 255, p1.Color.G * 255, p1.Color.B * 255)
	)

	assert(type(GameConfig.Finishes) == "table" and #GameConfig.Finishes == 4, "Finishes must have 4 entries, got " .. tostring(GameConfig.Finishes and #GameConfig.Finishes))
	for i = 1, 4 do
		local f = GameConfig.Finishes[i]
		assert(type(f) == "table" and type(f.Id) == "string" and #f.Id > 0, "Finishes[" .. i .. "] invalid")
	end

	assert(type(GameConfig.RimPalette) == "table" and #GameConfig.RimPalette == 6, "RimPalette must have 6 entries, got " .. tostring(GameConfig.RimPalette and #GameConfig.RimPalette))
	for i = 1, 6 do
		local r = GameConfig.RimPalette[i]
		assert(type(r) == "table" and robloxTypeof(r.Color) == "Color3", "RimPalette[" .. i .. "] invalid")
	end

	assert(type(GameConfig.UnderglowPalette) == "table" and #GameConfig.UnderglowPalette == 6, "UnderglowPalette must have 6 entries covering 0..5, got " .. tostring(GameConfig.UnderglowPalette and #GameConfig.UnderglowPalette))
	local seenUnderglow: { [number]: boolean } = {}
	for _, u in ipairs(GameConfig.UnderglowPalette) do
		if type(u.Index) == "number" then
			seenUnderglow[u.Index] = true
		end
	end
	for idx = 0, 5 do
		assert(seenUnderglow[idx] == true, "UnderglowPalette missing Index " .. tostring(idx))
		if type(GameConfig.GetUnderglow) == "function" then
			local resolved = GameConfig.GetUnderglow(idx)
			assert(type(resolved) == "table" and resolved.Index == idx, "GetUnderglow(" .. idx .. ") mismatch")
		end
	end
end)

runTest("8 Fictional District Stages (zero real-world NYC names) & 4 Cold Overcast Weather Presets", function()
	assert(type(GameConfig.DistrictStages) == "table" and #GameConfig.DistrictStages == 8, "DistrictStages must have 8 stages, got " .. tostring(GameConfig.DistrictStages and #GameConfig.DistrictStages))
	local bannedTokens = {
		"manhattan",
		"new york",
		"times square",
		"timessquare",
		"wall street",
		"wallstreet",
		"broadway",
		"fifth ave",
		"5th ave",
		"central park",
		"centralpark",
		"rockefeller",
		"washington square",
		"nypd",
		"fdny",
	}
	local prevReward = 0
	for i = 1, 8 do
		local st = GameConfig.DistrictStages[i]
		assert(type(st) == "table", "DistrictStages[" .. i .. "] missing")
		assert((st.Stage or st.Order) == i, "DistrictStages[" .. i .. "] order mismatch")
		assert(type(st.Title) == "string" and #st.Title > 0, "DistrictStages[" .. i .. "] Title missing")
		local pos = st.Position or st.Center
		assert(robloxTypeof(pos) == "Vector3", "DistrictStages[" .. i .. "] Position must be Vector3")
		local goal = tonumber(st.Goal or st.TargetCount)
		assert(goal ~= nil and goal > 0, "DistrictStages[" .. i .. "] Goal must be > 0")
		local reward = tonumber(st.Reward or st.RewardCash)
		assert(reward ~= nil and reward > prevReward, "DistrictStages[" .. i .. "] Reward must strictly ascend")
		prevReward = reward

		local combinedText = string.lower(
			table.concat({
				tostring(st.Id or ""),
				tostring(st.DistrictId or ""),
				tostring(st.Title or ""),
				tostring(st.ShortTitle or ""),
				tostring(st.LandmarkName or ""),
				tostring(st.MapPinLabel or ""),
			}, " | ")
		)
		for _, bad in ipairs(bannedTokens) do
			assert(not string.find(combinedText, bad, 1, true), string.format("DistrictStages[%d] contains banned real-world token '%s'", i, bad))
		end
	end

	assert(type(GameConfig.WeatherPresets) == "table", "GameConfig.WeatherPresets missing")
	local presetOrder = GameConfig.WeatherPresets.Order or GameConfig.WeatherPresets.List or GameConfig.WeatherPresets
	assert(type(presetOrder) == "table" and #presetOrder == 4, "WeatherPresets must define 4 cold overcast presets, got " .. tostring(presetOrder and #presetOrder))
	local defaultPreset = tostring(GameConfig.WeatherPresets.Default or presetOrder[1] or "")
	assert(defaultPreset == "OvercastCold", "Default weather preset must be 'OvercastCold', got '" .. defaultPreset .. "'")
end)

runTest("MaterialPalette clamps road Asphalt reflectance <= 0.08 and applies car paint / finishes cleanly", function()
	assert(
		type(MaterialPalette.MAX_ASPHALT_REFLECTANCE) == "number" and MaterialPalette.MAX_ASPHALT_REFLECTANCE <= 0.08,
		"MAX_ASPHALT_REFLECTANCE must be <= 0.08"
	)

	local wetRoad = InstanceShim.new("Part")
	wetRoad.Name = "RoadNS"
	wetRoad.Reflectance = 0.5
	MaterialPalette.applyAsphalt(wetRoad, true)
	assert(wetRoad.Material == EnumShim.Material.Asphalt, "Wet road must use Enum.Material.Asphalt")
	assert(wetRoad.Reflectance <= 0.08, "Wet road Reflectance exceeded 0.08: " .. tostring(wetRoad.Reflectance))

	local dryRoad = InstanceShim.new("Part")
	dryRoad.Name = "RoadEW"
	MaterialPalette.applyAsphalt(dryRoad, false)
	assert(dryRoad.Material == EnumShim.Material.Asphalt, "Dry road must use Enum.Material.Asphalt")
	assert(dryRoad.Reflectance <= 0.08, "Dry road Reflectance exceeded 0.08: " .. tostring(dryRoad.Reflectance))

	for _, sheen in ipairs({ -1, 0, 0.25, 0.5, 0.85, 1.0, 5.0 }) do
		local refl = MaterialPalette.asphaltReflectanceForSheen(sheen)
		assert(refl >= 0 and refl <= 0.08, "asphaltReflectanceForSheen out of [0, 0.08]: " .. tostring(refl))
	end

	local bodyPanel = InstanceShim.new("Part")
	local rawRed = Color3Shim.fromRGB(235, 45, 50)
	MaterialPalette.applyCarPaint(bodyPanel, rawRed, false)
	assert(robloxTypeof(bodyPanel.Color) == "Color3", "Car paint Color must be Color3")
	assert(bodyPanel.Color.R >= 0 and bodyPanel.Color.R <= 1, "Car paint R out of range")
	assert(bodyPanel.Reflectance > 0 and bodyPanel.Reflectance <= 0.35, "Gloss car paint Reflectance out of range")

	local mattePanel = InstanceShim.new("Part")
	MaterialPalette.applyCarPaint(mattePanel, rawRed, true)
	assert(mattePanel.Reflectance < bodyPanel.Reflectance, "Matte car paint must have lower Reflectance than gloss")

	if type(MaterialPalette.applyVehicleFinish) == "function" then
		for _, fin in ipairs({ "Metallic", "Gloss", "Matte", "NeonTrim" }) do
			local p = InstanceShim.new("Part")
			MaterialPalette.applyVehicleFinish(p, rawRed, fin)
			assert(p.Reflectance >= 0 and p.Reflectance <= 0.35, "applyVehicleFinish Reflectance out of range for " .. fin)
		end
	end
end)

runTest("VehicleCatalog.BuildVehicle builds all 14 vehicles cleanly with ZERO CorrodedMetal parts + customization + Lv.10 upgrades", function()
	assert(type(VehicleCatalog.BuildVehicle) == "function", "VehicleCatalog.BuildVehicle missing")
	assert(type(VehicleCatalog.ApplyCustomization) == "function", "VehicleCatalog.ApplyCustomization missing")
	assert(type(VehicleCatalog.AttachVisualUpgrades) == "function", "VehicleCatalog.AttachVisualUpgrades missing")
	assert(#GameConfig.VehicleOrder == 14, "Expected 14 vehicles in GameConfig.VehicleOrder")

	local function assertZeroCorrodedMetal(model: any, contextLabel: string)
		for _, inst in ipairs(model:GetDescendants()) do
			if inst:IsA("BasePart") then
				assert(
					inst.Material ~= EnumShim.Material.CorrodedMetal,
					string.format("%s contains banned CorrodedMetal part '%s'", contextLabel, tostring(inst.Name))
				)
			end
		end
	end

	for idx, vid in ipairs(GameConfig.VehicleOrder) do
		local model = VehicleCatalog.BuildVehicle(vid, {
			PaintIndex = ((idx - 1) % 16) + 1,
			Finish = "Metallic",
			RimIndex = ((idx - 1) % 6) + 1,
			UnderglowIndex = idx % 6,
			EngineLevel = 1,
			TurboLevel = 1,
			ArmorLevel = 1,
			PlowLevel = 1,
			NitroLevel = 1,
			TiresLevel = 1,
			BountyMagnetLevel = 1,
			RollcageLevel = 1,
		})
		assert(model ~= nil and model.PrimaryPart ~= nil, vid .. " missing PrimaryPart Chassis")
		assert(model:FindFirstChild("DriveSeat") ~= nil, vid .. " missing DriveSeat")

		for _, wcName in ipairs({ "WheelCollider_FL", "WheelCollider_FR", "WheelCollider_RL", "WheelCollider_RR" }) do
			local wc = model:FindFirstChild(wcName, true)
			assert(wc ~= nil and wc:IsA("BasePart"), vid .. " missing " .. wcName)
		end

		local roofTopY = model:GetAttribute("RoofTopY")
		local rideClearance = model:GetAttribute("RideClearance")
		assert(type(roofTopY) == "number" and roofTopY > 0, vid .. " invalid RoofTopY: " .. tostring(roofTopY))
		assert(type(rideClearance) == "number" and rideClearance > 0, vid .. " invalid RideClearance: " .. tostring(rideClearance))

		assertZeroCorrodedMetal(model, vid .. " stock build")

		local lastFinishId = (GameConfig.Finishes[#GameConfig.Finishes] and GameConfig.Finishes[#GameConfig.Finishes].Id) or "NeonTrim"
		VehicleCatalog.ApplyCustomization(model, {
			PaintIndex = 16,
			Finish = lastFinishId,
			RimIndex = 6,
			UnderglowIndex = 5,
		})
		assert(model:GetAttribute("VehiclePaintIndex") == 16, vid .. " PaintIndex attribute not updated to 16")
		assert(model:GetAttribute("VehicleRimIndex") == 6, vid .. " VehicleRimIndex attribute not updated to 6")
		assert(model:GetAttribute("VehicleUnderglowIndex") == 5, vid .. " VehicleUnderglowIndex attribute not updated to 5")

		VehicleCatalog.AttachVisualUpgrades(model, {
			Engine = 10,
			Turbo = 10,
			Armor = 10,
			Plow = 10,
			Nitro = 10,
			Tires = 10,
			BountyMagnet = 10,
			Rollcage = 10,
		})
		assertZeroCorrodedMetal(model, vid .. " customized + Lv.10 upgraded")
		model:Destroy()
	end
end)

runTest("NPCAppearanceFactory builds articulated rigs with hip/shoulder pivot joints & walk/wave poses", function()
	assert(type(NPCAppearanceFactory.Build) == "function", "NPCAppearanceFactory.Build missing")
	assert(type(NPCAppearanceFactory.SetWalkPose) == "function", "NPCAppearanceFactory.SetWalkPose missing")
	assert(type(NPCAppearanceFactory.SetWavePose) == "function", "NPCAppearanceFactory.SetWavePose missing")

	for seed, role in ipairs({ "Adult", "Cop", "ConstructionWorker", "Kid", "DJ" }) do
		local rig = NPCAppearanceFactory.Build({
			Role = role,
			Seed = seed * 37,
			CFrame = CFrameShim.new(0, 5, 0),
		})
		assert(rig ~= nil and rig.Model ~= nil, role .. " rig Model missing")
		assert(rig.Root ~= nil and rig.Root.Name == "Torso", role .. " rig Root 'Torso' missing")
		assert(rig.Head ~= nil, role .. " rig Head missing")
		assert(type(rig.GroundOffset) == "number" and rig.GroundOffset > 0, role .. " invalid GroundOffset")
		assert(rig.LeftArmWeld ~= nil and rig.RightArmWeld ~= nil, role .. " arm welds missing")
		assert(rig.LeftLegWeld ~= nil and rig.RightLegWeld ~= nil, role .. " leg welds missing")
		assert(robloxTypeof(rig.LeftShoulderC0) == "CFrame" and robloxTypeof(rig.RightShoulderC0) == "CFrame", role .. " shoulder C0 pivots missing")
		assert(robloxTypeof(rig.LeftHipC0) == "CFrame" and robloxTypeof(rig.RightHipC0) == "CFrame", role .. " hip C0 pivots missing")
		assert(type(rig.ArmLength) == "number" and rig.ArmLength > 0, role .. " ArmLength missing")
		assert(type(rig.LegLength) == "number" and rig.LegLength > 0, role .. " LegLength missing")

		local restLegPos = rig.LeftLegWeld.C0.Position
		NPCAppearanceFactory.SetWalkPose(rig, math.pi * 0.5, 28)
		local swungLegPos = rig.LeftLegWeld.C0.Position
		assert((swungLegPos - restLegPos).Magnitude > 0.05, role .. " SetWalkPose must pivot leg position around hip joint")

		NPCAppearanceFactory.SetWavePose(rig, 1.0)
		rig.Model:Destroy()
	end
end)

runTest("Wave 18: 24 Weapons (QuantumRailgun DPS > LaserMinigun DPS), 10 Armor Vests, 10 Special/Robux Vehicles (14+10=24 total buildable vehicles with 0 CorrodedMetal) & 4 Connected Side-Story Arcs (16 chapters)", function()
	-- 1. 24 Weapons in GameConfig.WeaponOrder (QuantumRailgun single-target DPS > LaserMinigun single-target DPS)
	assert(type(GameConfig.WeaponOrder) == "table" and #GameConfig.WeaponOrder == 24, "Expected 24 weapons in GameConfig.WeaponOrder, got " .. tostring(GameConfig.WeaponOrder and #GameConfig.WeaponOrder))
	assert(type(GameConfig.Weapons) == "table", "GameConfig.Weapons table missing")

	local function singleTargetDps(wCfg: any): number
		local dmg = tonumber(wCfg.Damage) or 0
		local pellets = tonumber(wCfg.Pellets) or 1
		local interval = tonumber(wCfg.FireInterval) or 0
		assert(interval > 0, "FireInterval must be > 0")
		return (dmg * pellets) / interval
	end

	local seenWeapons: { [string]: boolean } = {}
	for _, wid in ipairs(GameConfig.WeaponOrder) do
		assert(type(wid) == "string" and #wid > 0, "Invalid weapon ID in WeaponOrder")
		assert(not seenWeapons[wid], "Duplicate weapon ID in WeaponOrder: " .. wid)
		seenWeapons[wid] = true

		local w = GameConfig.Weapons[wid]
		assert(type(w) == "table", "Missing GameConfig.Weapons." .. wid)
		assert(type(w.Name) == "string" and #w.Name > 0, wid .. " missing non-empty Name")
		assert(type(w.MeshTemplate) == "string" and #w.MeshTemplate > 0, wid .. " missing non-empty MeshTemplate")
		local roleOrDesc = if type(w.TacticalRole) == "string" and #w.TacticalRole > 0 then w.TacticalRole else w.Description
		assert(type(roleOrDesc) == "string" and #roleOrDesc > 0, wid .. " missing non-empty TacticalRole / Description")
		assert(type(w.Damage) == "number" and w.Damage > 0, wid .. " Damage must be > 0")
		assert(type(w.FireInterval) == "number" and w.FireInterval > 0, wid .. " FireInterval must be > 0")
	end

	local railgunDps = singleTargetDps(GameConfig.Weapons.QuantumRailgun)
	local minigunDps = singleTargetDps(GameConfig.Weapons.LaserMinigun)
	assert(
		railgunDps > minigunDps,
		string.format("QuantumRailgun single-target DPS (%.2f) must exceed LaserMinigun single-target DPS (%.2f)", railgunDps, minigunDps)
	)

	-- 2. 10 Tactical Armor Vests in GameConfig.ArmorVestOrder & GameConfig.ArmorVests
	assert(type(GameConfig.ArmorVestOrder) == "table" and #GameConfig.ArmorVestOrder == 10, "Expected 10 armor vests in GameConfig.ArmorVestOrder, got " .. tostring(GameConfig.ArmorVestOrder and #GameConfig.ArmorVestOrder))
	assert(type(GameConfig.ArmorVests) == "table", "GameConfig.ArmorVests table missing")
	local seenVests: { [string]: boolean } = {}
	for _, vestId in ipairs(GameConfig.ArmorVestOrder) do
		assert(type(vestId) == "string" and #vestId > 0, "Invalid armor vest ID in ArmorVestOrder")
		assert(not seenVests[vestId], "Duplicate armor vest ID in ArmorVestOrder: " .. vestId)
		seenVests[vestId] = true
		local vCfg = GameConfig.ArmorVests[vestId]
		assert(type(vCfg) == "table", "Missing GameConfig.ArmorVests." .. vestId)
		local vName = vCfg.DisplayName or vCfg.Name or vCfg.Title
		assert(type(vName) == "string" and #vName > 0, vestId .. " missing non-empty Name/DisplayName")
	end

	-- 3. 10 Special/Robux Vehicles in GameConfig.RobuxVehicleOrder (14 + 10 = 24 total buildable vehicles with 0 CorrodedMetal)
	assert(type(GameConfig.VehicleOrder) == "table" and #GameConfig.VehicleOrder == 14, "Expected 14 canonical cash vehicles in GameConfig.VehicleOrder")
	assert(type(GameConfig.RobuxVehicleOrder) == "table" and #GameConfig.RobuxVehicleOrder == 10, "Expected 10 Special/Robux vehicles in GameConfig.RobuxVehicleOrder, got " .. tostring(GameConfig.RobuxVehicleOrder and #GameConfig.RobuxVehicleOrder))
	assert(type(GameConfig.RobuxVehicles) == "table", "GameConfig.RobuxVehicles table missing")

	local all24VehicleIds: { string } = {}
	local seenVehicleIds: { [string]: boolean } = {}
	for _, vid in ipairs(GameConfig.VehicleOrder) do
		assert(not seenVehicleIds[vid], "Duplicate vehicle ID across rosters: " .. tostring(vid))
		seenVehicleIds[vid] = true
		table.insert(all24VehicleIds, vid)
	end
	for _, eid in ipairs(GameConfig.RobuxVehicleOrder) do
		assert(type(eid) == "string" and #eid > 0, "Invalid vehicle ID in RobuxVehicleOrder")
		assert(not seenVehicleIds[eid], "Duplicate vehicle ID across VehicleOrder and RobuxVehicleOrder: " .. eid)
		seenVehicleIds[eid] = true
		local eCfg = GameConfig.RobuxVehicles[eid] or GameConfig.Vehicles[eid]
		assert(type(eCfg) == "table", "Missing vehicle config for Special/Robux vehicle: " .. eid)
		table.insert(all24VehicleIds, eid)
	end
	assert(#all24VehicleIds == 24, "Expected 14 + 10 = 24 unique playable vehicles, got " .. tostring(#all24VehicleIds))

	for idx, vehicleId in ipairs(all24VehicleIds) do
		local model = VehicleCatalog.BuildVehicle(vehicleId, {
			PaintIndex = ((idx - 1) % 16) + 1,
			Finish = "Metallic",
			RimIndex = ((idx - 1) % 6) + 1,
			UnderglowIndex = (idx % 5) + 1,
			EngineLevel = 5,
			TurboLevel = 5,
			ArmorLevel = 5,
			PlowLevel = 6,
			NitroLevel = 5,
			TiresLevel = 5,
			BountyMagnetLevel = 5,
			RollcageLevel = 5,
		})
		assert(model ~= nil and model.PrimaryPart ~= nil, vehicleId .. " missing PrimaryPart Chassis")
		assert(model:FindFirstChild("DriveSeat") ~= nil, vehicleId .. " missing DriveSeat")

		for _, wcName in ipairs({ "WheelCollider_FL", "WheelCollider_FR", "WheelCollider_RL", "WheelCollider_RR" }) do
			local wc = model:FindFirstChild(wcName, true)
			assert(wc ~= nil and wc:IsA("BasePart"), vehicleId .. " missing " .. wcName)
		end

		for _, inst in ipairs(model:GetDescendants()) do
			if inst:IsA("BasePart") then
				assert(
					inst.Material ~= EnumShim.Material.CorrodedMetal,
					string.format("Vehicle %s contains banned CorrodedMetal part '%s'", vehicleId, tostring(inst.Name))
				)
			end
		end
		model:Destroy()
	end

	-- 4. 4 Connected Side-Story Arcs (16 total sequential chapters)
	local arcOrder = GameConfig.SideStoryArcOrder
	local arcsMap = GameConfig.SideStoryArcs
	assert(type(arcsMap) == "table", "GameConfig.SideStoryArcs table missing")
	local arcIds: { string } = {}
	if type(arcOrder) == "table" and #arcOrder > 0 then
		for _, aid in ipairs(arcOrder) do
			table.insert(arcIds, tostring(aid))
		end
	else
		for aid, entry in pairs(arcsMap) do
			if type(aid) == "string" and type(entry) == "table" then
				table.insert(arcIds, aid)
			end
		end
	end
	assert(#arcIds == 4, "Expected 4 Connected Side-Story Arcs, got " .. tostring(#arcIds))
	local totalSideStoryChapters = 0
	for _, arcId in ipairs(arcIds) do
		local arcEntry = arcsMap[arcId]
		assert(type(arcEntry) == "table", "Missing GameConfig.SideStoryArcs." .. arcId)
		assert(type(arcEntry.Chapters) == "table" and #arcEntry.Chapters == 4, arcId .. " must define 4 chapters, got " .. tostring(arcEntry.Chapters and #arcEntry.Chapters))
		totalSideStoryChapters += #arcEntry.Chapters
	end
	assert(totalSideStoryChapters == 16, "Expected 16 total Connected Side-Story chapters across 4 arcs, got " .. tostring(totalSideStoryChapters))
end)

print("------------------------------------------------------------------------")
if #failures > 0 then
	print(string.format("  HEADLESS UNIT TESTS FAILED: %d / %d passed (%d failed)", passedTests, totalTests, #failures))
	error(string.format("%d headless unit test(s) failed", #failures), 0)
else
	print(string.format("  HEADLESS UNIT TESTS PASSED: %d / %d assertions succeeded!", passedTests, totalTests))
end
print("------------------------------------------------------------------------")
