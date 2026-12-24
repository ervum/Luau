--!strict

---> Adapted from ViewportModel by EgoMoose.
---> Modified by Ervum: added direct BasePart support alongside Model bounding boxes in SetModel/GetModelPointCloud and strict Luau typing.

---> Exact-fit ViewportFrame camera solver supporting Models and BaseParts with automatic layout/FOV recalibration.

local ViewportModel = { };
ViewportModel.__index = ViewportModel;



type ViewportMetrics = {
	Aspect:      number,
	YFovHalf:    number,
	TanYFovHalf: number,
	XFovHalf:    number,
	TanXFovHalf: number,
	CFovHalf:    number,
	SinCFovHalf: number,
};

export type ViewportModelObject = {
	Model:               Instance?,
	ViewportFrame:       ViewportFrame,
	Camera:              Camera,
	SetModel:            ((self: ViewportModelObject, Target: Instance) -> (ViewportModelObject)),
	Calibrate:           ((self: ViewportModelObject) -> ()),
	GetFitDistance:      ((self: ViewportModelObject, Focus: Vector3?) -> (number)),
	GetMinimumFitCFrame: ((self: ViewportModelObject, Orientation: CFrame) -> (CFrame)),
	Destroy:             ((self: ViewportModelObject) -> ()),
};



local RS = game:GetService('ReplicatedStorage');
local Library = require(RS.Library);

local Ensurer = Library.Module.Ensurer;
local Janitor = Library.Module.Janitor;

local BlockIndices: { number } = { 0, 1, 2, 3, 4, 5, 6, 7 };
local WedgeIndices: { number } = { 0, 1, 3, 4, 5, 7 };
local CornerIndices: { number } = { 0, 1, 4, 5, 6 };



local function GetIndices(Part: BasePart): ({ number })
	if Part:IsA('WedgePart') then
		return WedgeIndices;
	elseif Part:IsA('CornerWedgePart') then
		return CornerIndices;
	end

	return BlockIndices;
end

local function GetCorners(Frame: CFrame, HalfSize: Vector3, Indices: { number }): ({ Vector3 })
	local Corners: { Vector3 } = table.create(#Indices);

	for Key: number, Index: number in Indices do
		Corners[Key] = (Frame * (HalfSize * Vector3.new(
			((2.0 * (math.floor(Index * 0.25) % 2)) - 1.0),
			((2.0 * (math.floor(Index * 0.5) % 2)) - 1.0),
			((2.0 * (Index % 2)) - 1.0)
			)));
	end

	return Corners;
end

local function AppendPartCorners(TargetList: { Vector3 }, Part: BasePart): ()
	local Indices = GetIndices(Part);
	local Corners = GetCorners(Part.CFrame, (Part.Size * 0.5), Indices);

	table.move(Corners, 1, #Corners, (#TargetList + 1), TargetList);
end

local function GetModelPointCloud(Target: Instance): ({ Vector3 })
	if Target:IsA('BasePart') then
		local SinglePoints: { Vector3 } = { };
		AppendPartCorners(SinglePoints, Target);

		return SinglePoints;
	end

	local Descendants = Target:GetDescendants();
	local Points: { Vector3 } = table.create(8 * math.max(1, #Descendants));

	for _: number, Child in Descendants do
		if Child:IsA('BasePart') then
			AppendPartCorners(Points, Child);
		end
	end

	return Points;
end

local function ViewProjectionEdgeHits(
	Cloud:   { Vector3 },
	Axis:    ('X' | 'Y'),
	Depth:   number,
	TanFov2: number
): (number, number)
	local MaxVal: number = -math.huge;
	local MinVal: number = math.huge;

	for _: number, LocalPoint in Cloud do
		local Distance: number = (Depth - LocalPoint.Z);
		local HalfSpan: number = (TanFov2 * Distance);
		local Coord: number = (Axis == 'X') and LocalPoint.X or LocalPoint.Y;

		MaxVal = math.max(MaxVal, (Coord + HalfSpan), (Coord - HalfSpan));
		MinVal = math.min(MinVal, (Coord + HalfSpan), (Coord - HalfSpan));
	end

	return MaxVal, MinVal;
end



function ViewportModel.New(ViewportFrame: ViewportFrame, Camera: Camera): (ViewportModelObject)
	Ensurer.Rules({
		{ ViewportFrame, 'ViewportFrame', 'IsA' },
		{ Camera, 'Camera', 'IsA' },
	});

	local LifecycleJanitor = Janitor.New();

	local InstanceObject = {
		Model         = nil,
		ViewportFrame = ViewportFrame,
		Camera        = Camera,
		_Points       = { },
		_ModelCFrame  = CFrame.identity,
		_ModelSize    = Vector3.zero,
		_ModelRadius  = 0.0,
		_Viewport     = nil,
		_Janitor      = LifecycleJanitor,
		_Destroyed    = false,
	};

	setmetatable(InstanceObject, ViewportModel);
	InstanceObject:Calibrate();

	LifecycleJanitor:Add(ViewportFrame:GetPropertyChangedSignal('AbsoluteSize'):Connect(function(): ()
		InstanceObject:Calibrate();
	end), 'Disconnect');

	LifecycleJanitor:Add(Camera:GetPropertyChangedSignal('FieldOfView'):Connect(function(): ()
		InstanceObject:Calibrate();
	end), 'Disconnect');

	LifecycleJanitor:LinkToInstance(ViewportFrame, true);

	return (InstanceObject :: any) :: ViewportModelObject;
end

function ViewportModel:SetModel(Target: Instance): (ViewportModelObject)
	Ensurer.Assert(
		(typeof(Target) == 'Instance') and (Target:IsA('Model') or Target:IsA('BasePart')),
		`Expected Model or BasePart, got <{typeof(Target)}>.`
	);

	local Frame: CFrame;
	local Size: Vector3;

	if Target:IsA('Model') then
		Frame, Size = Target:GetBoundingBox();
	else
		local Part = Target :: BasePart;
		Frame, Size = Part.CFrame, Part.Size;
	end

	self.Model = Target;
	self._Points = GetModelPointCloud(Target);
	self._ModelCFrame = Frame;
	self._ModelSize = Size;
	self._ModelRadius = (Size.Magnitude * 0.5);

	return self;
end

function ViewportModel:Calibrate(): ()
	local FrameSize = self.ViewportFrame.AbsoluteSize;
	local SafeX: number = math.max(FrameSize.X, 1.0);
	local SafeY: number = math.max(FrameSize.Y, 1.0);
	local Aspect: number = (SafeX / SafeY);

	local YFovHalf: number = math.rad(self.Camera.FieldOfView * 0.5);
	local TanYFovHalf: number = math.max(math.tan(YFovHalf), 0.0001);

	local XFovHalf: number = math.atan(TanYFovHalf * Aspect);
	local TanXFovHalf: number = math.max(math.tan(XFovHalf), 0.0001);

	local CFovHalf: number = (math.atan(TanYFovHalf) * math.min(1.0, Aspect));
	local SinCFovHalf: number = math.max(math.sin(CFovHalf), 0.0001);

	self._Viewport = {
		Aspect      = Aspect,
		YFovHalf    = YFovHalf,
		TanYFovHalf = TanYFovHalf,
		XFovHalf    = XFovHalf,
		TanXFovHalf = TanXFovHalf,
		CFovHalf    = CFovHalf,
		SinCFovHalf = SinCFovHalf,
	} :: ViewportMetrics;
end

function ViewportModel:GetFitDistance(Focus: Vector3?): (number)
	local Displacement: number = Focus and (Focus - self._ModelCFrame.Position).Magnitude or 0.0;
	local Radius: number = (self._ModelRadius + Displacement);

	return (Radius / self._Viewport.SinCFovHalf);
end

function ViewportModel:GetMinimumFitCFrame(Orientation: CFrame): (CFrame)
	if not self.Model or (#self._Points == 0) then
		return Orientation;
	end

	local Rotation: CFrame = (Orientation - Orientation.Position);
	local InverseRotation: CFrame = Rotation:Inverse();

	local Points = self._Points;
	local Cloud: { Vector3 } = table.create(#Points);
	local Furthest: number = 0.0;

	for Index: number, Point in Points do
		local LocalPoint: Vector3 = (InverseRotation * Point);
		Furthest = math.min(Furthest, LocalPoint.Z);
		Cloud[Index] = LocalPoint;
	end

	local ViewportData: ViewportMetrics = self._Viewport;
	local HorizontalMax: number, HorizontalMin: number = ViewProjectionEdgeHits(Cloud, 'X', Furthest, ViewportData.TanXFovHalf);
	local VerticalMax: number, VerticalMin: number = ViewProjectionEdgeHits(Cloud, 'Y', Furthest, ViewportData.TanYFovHalf);

	local Distance: number = math.max(
		(((HorizontalMax - HorizontalMin) * 0.5) / ViewportData.TanXFovHalf),
		(((VerticalMax - VerticalMin) * 0.5) / ViewportData.TanYFovHalf)
	);

	return (Orientation * CFrame.new(
		((HorizontalMax + HorizontalMin) * 0.5),
		((VerticalMax + VerticalMin) * 0.5),
		(Furthest + Distance)
		));
end

function ViewportModel:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self._Janitor:Destroy();
end



return ViewportModel;