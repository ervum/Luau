--!strict

---> Adapted from ViewportModel by EgoMoose.
---> Modified by Ervum: added direct BasePart support alongside Model bounding boxes in SetModel/GetModelPointCloud and strict Luau typing.

local BlockIndices: { [number?]: number } = { 0, 1, 2, 3, 4, 5, 6, 7 };
local WedgeIndices: { [number?]: number } = { 0, 1, 3, 4, 5, 7 };
local CornerIndices: { [number?]: number } = { 0, 1, 4, 5, 6 };

type ViewportMetrics = {
	Aspect:    number,
	Y_Fov2:    number,
	TanY_Fov2: number,
	X_Fov2:    number,
	TanX_Fov2: number,
	C_Fov2:    number,
	SinC_Fov2: number,
};

export type ViewportModelObject = {
	Model:              Instance?,
	ViewportFrame:      ViewportFrame,
	Camera:             Camera,
	SetModel:           ((self: ViewportModelObject, Target: Instance) -> (ViewportModelObject)),
	Calibrate:          ((self: ViewportModelObject) -> ()),
	GetFitDistance:     ((self: ViewportModelObject, Focus: Vector3?) -> (number)),
	GetMinimumFitCFrame: ((self: ViewportModelObject, Orientation: CFrame) -> (CFrame)),
};

local ViewportModel: { [string?]: any } = { };
ViewportModel.__index = ViewportModel;



local function GetIndices(Part: BasePart): ({ [number?]: number })
	if Part:IsA('WedgePart') then
		return WedgeIndices;
	elseif Part:IsA('CornerWedgePart') then
		return CornerIndices;
	end

	return BlockIndices;
end

local function GetCorners(CF: CFrame, HalfSize: Vector3, Indices: { [number?]: number }): ({ [number?]: Vector3 })
	local Corners: { [number?]: Vector3 } = table.create(#Indices);

	for Key: number, Index: number? in Indices do
		if (Index == nil) then continue end

		Corners[Key] = (CF * (HalfSize * Vector3.new(
			((2.0 * (math.floor(Index * 0.25) % 2)) - 1.0),
			((2.0 * (math.floor(Index * 0.5) % 2)) - 1.0),
			((2.0 * (Index % 2)) - 1.0)
		)));
	end

	return Corners;
end

local function AppendPartCorners(TargetList: { [number?]: Vector3 }, Part: BasePart): ()
	local Indices: { [number?]: number } = GetIndices(Part);
	local Corners: { [number?]: Vector3 } = GetCorners((Part.CFrame), ((Part.Size) * 0.5), Indices);

	table.move(Corners, 1, #Corners, (#TargetList + 1), TargetList);
end

local function GetModelPointCloud(Target: Instance): ({ [number?]: Vector3 })
	if Target:IsA('BasePart') then
		local SinglePoints: { [number?]: Vector3 } = { };
		AppendPartCorners(SinglePoints, Target);

		return SinglePoints;
	end

	local Descendants: { [number?]: Instance } = Target:GetDescendants();
	local Points: { [number?]: Vector3 } = table.create(8 * math.max(1, #Descendants));

	for _: number, Child: Instance? in Descendants do
		if (Child and Child:IsA('BasePart')) then
			AppendPartCorners(Points, Child);
		end
	end

	return Points;
end

local function ViewProjectionEdgeHits(
	Cloud:   { [number?]: Vector3 },
	Axis:    ('X' | 'Y'),
	Depth:   number,
	TanFov2: number
): (number, number)
	local MaxVal: number = -(math.huge);
	local MinVal: number = (math.huge);

	for _: number, LocalPoint: Vector3? in Cloud do
		if not LocalPoint then continue end

		local Distance: number = (Depth - (LocalPoint.Z));
		local HalfSpan: number = (TanFov2 * Distance);
		local Coord: number = (LocalPoint :: any)[Axis];

		MaxVal = math.max(MaxVal, (Coord + HalfSpan), (Coord - HalfSpan));
		MinVal = math.min(MinVal, (Coord + HalfSpan), (Coord - HalfSpan));
	end

	return MaxVal, MinVal;
end



function ViewportModel.new(ViewportFrame: ViewportFrame, Camera: Camera): (ViewportModelObject)
	local InstanceObject: { [string?]: any } = {
		Model         = nil,
		ViewportFrame = ViewportFrame,
		Camera        = Camera,
		_Points       = { },
		_ModelCFrame  = (CFrame.identity),
		_ModelSize    = (Vector3.zero),
		_ModelRadius  = 0.0,
		_Viewport     = nil,
	};

	setmetatable(InstanceObject, ViewportModel);
	InstanceObject:Calibrate();

	return (InstanceObject :: any) :: ViewportModelObject;
end

function ViewportModel:SetModel(Target: Instance): (ViewportModelObject)
	local CF: CFrame;
	local Size: Vector3;

	if Target:IsA('Model') then
		CF, Size = Target:GetBoundingBox();
	elseif Target:IsA('BasePart') then
		CF, Size = (Target.CFrame), (Target.Size);
	else
		error(`[Luau-Systems ViewportFitter] Expected Model or BasePart, got <{Target.ClassName}>.`);
	end

	self.Model = Target;
	self._Points = GetModelPointCloud(Target);
	self._ModelCFrame = CF;
	self._ModelSize = Size;
	self._ModelRadius = ((Size.Magnitude) * 0.5);

	return self;
end

function ViewportModel:Calibrate(): ()
	local FrameSize: Vector2 = (self.ViewportFrame.AbsoluteSize);
	local SafeY: number = math.max((FrameSize.Y), 1.0);
	local Aspect: number = ((FrameSize.X) / SafeY);

	local Y_Fov2: number = math.rad(((self.Camera.FieldOfView) * 0.5));
	local TanY_Fov2: number = math.tan(Y_Fov2);

	local X_Fov2: number = math.atan(TanY_Fov2 * Aspect);
	local TanX_Fov2: number = math.tan(X_Fov2);

	local C_Fov2: number = (math.atan(TanY_Fov2) * math.min(1.0, Aspect));
	local SinC_Fov2: number = math.sin(C_Fov2);

	self._Viewport = {
		Aspect    = Aspect,
		Y_Fov2    = Y_Fov2,
		TanY_Fov2 = TanY_Fov2,
		X_Fov2    = X_Fov2,
		TanX_Fov2 = TanX_Fov2,
		C_Fov2    = C_Fov2,
		SinC_Fov2 = SinC_Fov2,
	} :: ViewportMetrics;
end

function ViewportModel:GetFitDistance(Focus: Vector3?): (number)
	local Displacement: number = Focus and ((Focus - (self._ModelCFrame.Position)).Magnitude) or 0.0;
	local Radius: number = ((self._ModelRadius) + Displacement);

	return (Radius / math.max((self._Viewport.SinC_Fov2), 0.0001));
end

function ViewportModel:GetMinimumFitCFrame(Orientation: CFrame): (CFrame)
	if not (self.Model) then
		return (CFrame.identity);
	end

	local Rotation: CFrame = (Orientation - (Orientation.Position));
	local InverseRotation: CFrame = Rotation:Inverse();

	local Points: { [number?]: Vector3 } = (self._Points);
	local Cloud: { [number?]: Vector3 } = table.create(#Points);
	local Furthest: number = 0.0;

	for Index: number, Point: Vector3? in Points do
		if not Point then continue end

		local LocalPoint: Vector3 = (InverseRotation * Point);
		Furthest = math.min(Furthest, LocalPoint.Z);
		Cloud[Index] = LocalPoint;
	end

	local ViewportData: ViewportMetrics = (self._Viewport);
	local H_Max: number, H_Min: number = ViewProjectionEdgeHits(Cloud, 'X', Furthest, ViewportData.TanX_Fov2);
	local V_Max: number, V_Min: number = ViewProjectionEdgeHits(Cloud, 'Y', Furthest, ViewportData.TanY_Fov2);

	local Distance: number = math.max(
		(((H_Max - H_Min) * 0.5) / (ViewportData.TanX_Fov2)),
		(((V_Max - V_Min) * 0.5) / (ViewportData.TanY_Fov2))
	);

	return (Orientation * CFrame.new(
		((H_Max + H_Min) * 0.5),
		((V_Max + V_Min) * 0.5),
		(Furthest + Distance)
	));
end



return ViewportModel :: {
	new: ((ViewportFrame: ViewportFrame, Camera: Camera) -> (ViewportModelObject)),
};
