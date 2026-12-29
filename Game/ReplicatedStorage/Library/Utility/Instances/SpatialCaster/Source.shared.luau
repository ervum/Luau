--!strict

---> Unified spatial query, raycast, cursor/screen-point cast, AoE character detection, and Pulse-driven melee swept-hitbox engine.

local SpatialCaster = { };

local SweepHitboxClass = { };
SweepHitboxClass.__index = SweepHitboxClass;



export type SpatialFilterOptions = {
	FilterInstances:   { Instance }?,
	FilterType:        Enum.RaycastFilterType?,
	IgnoreWater:       boolean?,
	RespectCanCollide: boolean?,
	CollisionGroup:    string?,
	MaximumParts:      number?,
};

export type SweepHitboxConfiguration = {
	Radius:         number?,
	BoxSize:        Vector3?,
	FilterOptions:  SpatialFilterOptions?,
	SignalType:     string?,
	CharactersOnly: boolean?,
	MaximumPierces: number?,
	StopOnObstacle: boolean?,
};

export type SweepHitboxObject = {
	Hit:     any,
	Start:   ((self: SweepHitboxObject) -> ()),
	Stop:    ((self: SweepHitboxObject) -> ()),
	Destroy: ((self: SweepHitboxObject) -> ()),
};

export type GroundedFloorOptions = {
	MinimumWalkableNormalY:     number?,
	MaximumFootprintSlopeDelta: number?,
	CornerInsetRatio:           number?,
	ObstacleContainers:         { Instance }?,
	ObstacleVerticalClearance:  number?,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Signal = Library.Module.Signal;
local Janitor = Library.Module.Janitor;
local Pulse = Library.Module.Pulse;
local Ensurer = Library.Module.Ensurer;

local Players = Services.Players;
local UserInputService = Services.UserInputService;
local Workspace = Services.Workspace;

local DefaultDistance: number = 1000.0;
local DefaultMaximumPierces: number = 12;
local IncludeStepEpsilon: number = 0.05;



local function BuildRaycastParameters(Options: SpatialFilterOptions?, ExcludeLocalCharacter: boolean?): (RaycastParams)
	local Parameters = RaycastParams.new();

	if Options then
		if Options.FilterInstances then
			Parameters.FilterDescendantsInstances = Options.FilterInstances;
		end

		if Options.FilterType then
			Parameters.FilterType = Options.FilterType;
		end

		if (Options.IgnoreWater ~= nil) then
			Parameters.IgnoreWater = Options.IgnoreWater;
		end

		if (Options.RespectCanCollide ~= nil) then
			Parameters.RespectCanCollide = Options.RespectCanCollide;
		end

		if Options.CollisionGroup then
			Parameters.CollisionGroup = Options.CollisionGroup;
		end
	end

	if ExcludeLocalCharacter and (not Options or not Options.FilterInstances) then
		local LocalPlayer = Players.LocalPlayer;

		if LocalPlayer and LocalPlayer.Character then
			Parameters.FilterDescendantsInstances = { LocalPlayer.Character };
			Parameters.FilterType = Enum.RaycastFilterType.Exclude;
		end
	end

	return Parameters;
end

local function BuildOverlapParameters(Options: SpatialFilterOptions?): (OverlapParams)
	local Parameters = OverlapParams.new();

	if not Options then
		return Parameters;
	end

	if Options.FilterInstances then
		Parameters.FilterDescendantsInstances = Options.FilterInstances;
	end

	if Options.FilterType then
		Parameters.FilterType = Options.FilterType;
	end

	if (Options.RespectCanCollide ~= nil) then
		Parameters.RespectCanCollide = Options.RespectCanCollide;
	end

	if Options.CollisionGroup then
		Parameters.CollisionGroup = Options.CollisionGroup;
	end

	if Options.MaximumParts then
		Parameters.MaxParts = Options.MaximumParts;
	end

	return Parameters;
end

local function ResolveAnchorCFrame(Anchor: Instance): (CFrame)
	if Anchor:IsA('Attachment') then
		return Anchor.WorldCFrame;
	end

	return (Anchor :: BasePart).CFrame;
end

local function FindAliveCharacter(TargetPart: BasePart): (Model?)
	local CandidateModel = TargetPart:FindFirstAncestorOfClass('Model');

	if CandidateModel then
		local Humanoid = CandidateModel:FindFirstChildOfClass('Humanoid');

		if Humanoid and (Humanoid.Health > 0.0) then
			return CandidateModel;
		end
	end

	return nil;
end



function SweepHitboxClass:Start(): ()
	if self._Destroyed or self._Running then return end

	self._Running = true;
	table.clear(self._AlreadyHit);

	local PreviousFrame: CFrame = ResolveAnchorCFrame(self._Anchor);
	local Configuration: SweepHitboxConfiguration = self._Configuration;
	local BoxSize: Vector3? = Configuration.BoxSize;
	local CastRadius: number = Configuration.Radius or 1.5;
	local CharactersOnly: boolean = (Configuration.CharactersOnly == true);
	local StopOnObstacle: boolean = (Configuration.StopOnObstacle == true);
	local MaximumPierces: number = math.max(1, math.floor(Configuration.MaximumPierces or DefaultMaximumPierces));

	local RaycastParameters = BuildRaycastParameters(Configuration.FilterOptions, false);
	local OverlapParameters = BuildOverlapParameters(Configuration.FilterOptions);
	local IsExcludeMode: boolean = (RaycastParameters.FilterType == Enum.RaycastFilterType.Exclude);
	local IncludeList: { Instance }? = if not IsExcludeMode
		then table.clone(RaycastParameters.FilterDescendantsInstances)
		else nil;

	local function ExcludeFromSwing(TargetInstance: Instance): (boolean)
		if IsExcludeMode then
			RaycastParameters:AddToFilter(TargetInstance);
			OverlapParameters:AddToFilter(TargetInstance);

			return true;
		elseif IncludeList then
			local DirectIndex: number? = table.find(IncludeList, TargetInstance);

			if DirectIndex then
				table.remove(IncludeList, DirectIndex);
				RaycastParameters.FilterDescendantsInstances = IncludeList;
				OverlapParameters.FilterDescendantsInstances = IncludeList;

				return true;
			end
		end

		return false;
	end

	local function ProcessPart(HitPart: BasePart, HitPosition: Vector3): (Instance?, boolean)
		if CharactersOnly then
			local Character = FindAliveCharacter(HitPart);

			if not Character then
				return nil, false;
			end

			local FilteredOut: boolean = ExcludeFromSwing(Character);

			if not self._AlreadyHit[Character] then
				self._AlreadyHit[Character] = true;
				self.Hit:Fire(Character, HitPart, HitPosition);
			end

			return Character, FilteredOut;
		end

		local FilteredOut: boolean = ExcludeFromSwing(HitPart);

		if not self._AlreadyHit[HitPart] then
			self._AlreadyHit[HitPart] = true;
			self.Hit:Fire(HitPart, HitPart, HitPosition);
		end

		return HitPart, FilteredOut;
	end

	local function ScanOverlap(TargetFrame: CFrame): ()
		local OverlappingParts: { BasePart };

		if BoxSize then
			OverlappingParts = Workspace:GetPartBoundsInBox(TargetFrame, BoxSize, OverlapParameters);
		else
			OverlappingParts = Workspace:GetPartBoundsInRadius(TargetFrame.Position, CastRadius, OverlapParameters);
		end

		for _: number, Part in OverlappingParts do
			if self._Destroyed or not self._Running then return end

			ProcessPart(Part, TargetFrame.Position);
		end
	end

	---> Catch any targets already intersecting the hitbox at the moment Start() is called.
	ScanOverlap(PreviousFrame);

	if self._Destroyed or not self._Running then return end

	local Handle = Pulse.Raw.Start({
		Method = function(): ()
			if not self._Anchor.Parent then
				self:Stop();

				return;
			end

			local CurrentFrame: CFrame = ResolveAnchorCFrame(self._Anchor);
			local Displacement: Vector3 = (CurrentFrame.Position - PreviousFrame.Position);
			local TotalDistance: number = Displacement.Magnitude;

			if (TotalDistance > 0.001) then
				local DirectionUnit: Vector3 = (Displacement / TotalDistance);
				local TraveledDistance: number = 0.0;
				local BlockedByObstacle: boolean = false;

				for _: number = 1, MaximumPierces do
					if self._Destroyed or not self._Running then break end
					if IncludeList and (#IncludeList == 0) then break end

					local CastResult: RaycastResult?;

					if IsExcludeMode then
						if BoxSize then
							CastResult = Workspace:Blockcast(PreviousFrame, BoxSize, Displacement, RaycastParameters);
						else
							CastResult = Workspace:Spherecast(PreviousFrame.Position, CastRadius, Displacement, RaycastParameters);
						end
					else
						local RemainingDistance: number = (TotalDistance - TraveledDistance);

						if (RemainingDistance <= 0.001) then break end

						local StepOffset: Vector3 = (DirectionUnit * TraveledDistance);
						local StepDisplacement: Vector3 = (DirectionUnit * RemainingDistance);

						if BoxSize then
							CastResult = Workspace:Blockcast((PreviousFrame + StepOffset), BoxSize, StepDisplacement, RaycastParameters);
						else
							CastResult = Workspace:Spherecast((PreviousFrame.Position + StepOffset), CastRadius, StepDisplacement, RaycastParameters);
						end
					end

					if not CastResult then break end

					local HitInstance: Instance = CastResult.Instance;
					local ResolvedTarget: Instance? = nil;
					local FilteredOut: boolean = false;

					if HitInstance:IsA('BasePart') then
						ResolvedTarget, FilteredOut = ProcessPart(HitInstance, CastResult.Position);

						if not ResolvedTarget then
							if StopOnObstacle then
								BlockedByObstacle = true;

								break;
							end

							if IsExcludeMode then
								RaycastParameters:AddToFilter(HitInstance);
							end
						end
					elseif IsExcludeMode then
						RaycastParameters:AddToFilter(HitInstance);
					end

					if not IsExcludeMode and not FilteredOut then
						TraveledDistance += (math.max(CastResult.Distance, 0.0) + IncludeStepEpsilon);

						if (TraveledDistance >= TotalDistance) then break end
					end
				end

				---> Also check endpoint overlap so rotated sweeps and clustered endpoint targets are all registered.
				if not BlockedByObstacle and self._Running and not self._Destroyed then
					ScanOverlap(CurrentFrame);
				end
			else
				ScanOverlap(CurrentFrame);
			end

			PreviousFrame = CurrentFrame;
		end,
		Await      = 0.0,
		SignalType = Configuration.SignalType or 'Heartbeat',
	});

	self._Janitor:Add(Handle, 'Stop', 'SweepPulse');
end

function SweepHitboxClass:Stop(): ()
	if not self._Running then return end

	self._Running = false;
	self._Janitor:Remove('SweepPulse');
	table.clear(self._AlreadyHit);
end

function SweepHitboxClass:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:Stop();
	self._Janitor:Destroy();
end

function SpatialCaster.CastRay(
	Origin:    Vector3,
	Direction: Vector3,
	Options:   SpatialFilterOptions?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ Origin, 'Vector3' },
		{ Direction, 'Vector3' },
		{ Options, 'table?' },
	});

	local Result = Workspace:Raycast(Origin, Direction, BuildRaycastParameters(Options, false));

	return (Result ~= nil), Result;
end

function SpatialCaster.FromScreenPoint(
	ScreenX:        number,
	ScreenY:        number,
	Distance:       number?,
	Options:        SpatialFilterOptions?,
	CameraOverride: Camera?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ ScreenX, 'number' },
		{ ScreenY, 'number' },
		{ Distance, 'number?' },
		{ Options, 'table?' },
		{ CameraOverride, 'Camera?', 'IsA' },
	});

	local ActiveCamera = CameraOverride or Workspace.CurrentCamera;

	if not ActiveCamera then
		return false, nil;
	end

	local CastDistance: number = Distance or DefaultDistance;
	local ScreenRay: Ray = ActiveCamera:ViewportPointToRay(ScreenX, ScreenY);
	local Result = Workspace:Raycast(ScreenRay.Origin, (ScreenRay.Direction * CastDistance), BuildRaycastParameters(Options, true));

	return (Result ~= nil), Result;
end

function SpatialCaster.CastMouse(
	Distance:       number?,
	Options:        SpatialFilterOptions?,
	CameraOverride: Camera?
): (boolean, RaycastResult?)
	local MouseLocation: Vector2 = UserInputService:GetMouseLocation();

	return SpatialCaster.FromScreenPoint(MouseLocation.X, MouseLocation.Y, Distance, Options, CameraOverride);
end

function SpatialCaster.Blockcast(
	OriginCFrame: CFrame,
	Size:         Vector3,
	Direction:    Vector3,
	Options:      SpatialFilterOptions?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ OriginCFrame, 'CFrame' },
		{ Size, 'Vector3' },
		{ Direction, 'Vector3' },
		{ Options, 'table?' },
	});

	local Result = Workspace:Blockcast(OriginCFrame, Size, Direction, BuildRaycastParameters(Options, false));

	return (Result ~= nil), Result;
end

function SpatialCaster.Spherecast(
	Origin:    Vector3,
	Radius:    number,
	Direction: Vector3,
	Options:   SpatialFilterOptions?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ Origin, 'Vector3' },
		{ Radius, 'number' },
		{ Direction, 'Vector3' },
		{ Options, 'table?' },
	});

	local Result = Workspace:Spherecast(Origin, Radius, Direction, BuildRaycastParameters(Options, false));

	return (Result ~= nil), Result;
end

function SpatialCaster.Shapecast(
	ShapePart: BasePart,
	Direction: Vector3,
	Options:   SpatialFilterOptions?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ ShapePart, 'BasePart', 'IsA' },
		{ Direction, 'Vector3' },
		{ Options, 'table?' },
	});

	local Result = Workspace:Shapecast(ShapePart, Direction, BuildRaycastParameters(Options, false));

	return (Result ~= nil), Result;
end

function SpatialCaster.GetPartsInBox(
	BoxCFrame: CFrame,
	Size:      Vector3,
	Options:   SpatialFilterOptions?
): ({ BasePart })
	Ensurer.Rules({
		{ BoxCFrame, 'CFrame' },
		{ Size, 'Vector3' },
		{ Options, 'table?' },
	});

	return Workspace:GetPartBoundsInBox(BoxCFrame, Size, BuildOverlapParameters(Options));
end

function SpatialCaster.GetPartsInRadius(
	Center:  Vector3,
	Radius:  number,
	Options: SpatialFilterOptions?
): ({ BasePart })
	Ensurer.Rules({
		{ Center, 'Vector3' },
		{ Radius, 'number' },
		{ Options, 'table?' },
	});

	return Workspace:GetPartBoundsInRadius(Center, Radius, BuildOverlapParameters(Options));
end

function SpatialCaster.GetCharactersInRadius(
	Center:  Vector3,
	Radius:  number,
	Options: SpatialFilterOptions?
): ({ Model })
	local Parts = SpatialCaster.GetPartsInRadius(Center, Radius, Options);
	local Seen: { [Model]: boolean } = { };
	local Characters: { Model } = { };

	for _: number, Part in Parts do
		local Character = FindAliveCharacter(Part);

		if Character and not Seen[Character] then
			Seen[Character] = true;
			table.insert(Characters, Character);
		end
	end

	return Characters;
end

function SpatialCaster.GetPartWorldHalfExtents(PartCFrame: CFrame, PartSize: Vector3): (number, number, number)
	local Half: Vector3 = (PartSize * 0.5);
	local _, _, _, RightX, UpX, LookX, RightY, UpY, LookY, RightZ, UpZ, LookZ = PartCFrame:GetComponents();

	local ExtX: number = ((math.abs(RightX) * Half.X) + (math.abs(UpX) * Half.Y) + (math.abs(LookX) * Half.Z));
	local ExtY: number = ((math.abs(RightY) * Half.X) + (math.abs(UpY) * Half.Y) + (math.abs(LookY) * Half.Z));
	local ExtZ: number = ((math.abs(RightZ) * Half.X) + (math.abs(UpZ) * Half.Y) + (math.abs(LookZ) * Half.Z));

	return ExtX, ExtY, ExtZ;
end

function SpatialCaster.GetAssemblyWorldBounds(Parts: { BasePart }): (Vector3, Vector3)
	if (#Parts == 0) then
		return Vector3.zero, Vector3.zero;
	end

	local MinimumX, MinimumY, MinimumZ = math.huge, math.huge, math.huge;
	local MaximumX, MaximumY, MaximumZ = -math.huge, -math.huge, -math.huge;

	for _: number, Part in Parts do
		local HalfExtentX, HalfExtentY, HalfExtentZ = SpatialCaster.GetPartWorldHalfExtents(Part.CFrame, Part.Size);
		local Position: Vector3 = Part.Position;

		MinimumX = math.min(MinimumX, (Position.X - HalfExtentX));
		MinimumY = math.min(MinimumY, (Position.Y - HalfExtentY));
		MinimumZ = math.min(MinimumZ, (Position.Z - HalfExtentZ));
		MaximumX = math.max(MaximumX, (Position.X + HalfExtentX));
		MaximumY = math.max(MaximumY, (Position.Y + HalfExtentY));
		MaximumZ = math.max(MaximumZ, (Position.Z + HalfExtentZ));
	end

	return Vector3.new(MinimumX, MinimumY, MinimumZ), Vector3.new(MaximumX, MaximumY, MaximumZ);
end

function SpatialCaster.IsHorizontalPointInsidePart(RegionPart: BasePart, WorldX: number, WorldZ: number): (boolean)
	---> Project onto the horizontal cross-section passing through RegionPart's vertical center.
	local ProbeWorld: Vector3 = Vector3.new(WorldX, RegionPart.Position.Y, WorldZ);
	local LocalPosition: Vector3 = RegionPart.CFrame:PointToObjectSpace(ProbeWorld);
	local Half: Vector3 = (RegionPart.Size * 0.5);

	if RegionPart:IsA('Part') then
		if (RegionPart.Shape == Enum.PartType.Cylinder) then
			---> Cylinder height is along local X; circular base lies in local Y-Z.
			if (math.abs(LocalPosition.X) > (Half.X + 0.001)) then
				return false;
			end

			local RadiusY: number = math.max(Half.Y, 0.001);
			local RadiusZ: number = math.max(Half.Z, 0.001);

			return ((((LocalPosition.Y / RadiusY) ^ 2) + ((LocalPosition.Z / RadiusZ) ^ 2)) <= 1.0);
		elseif (RegionPart.Shape == Enum.PartType.Ball) then
			local RadiusX: number = math.max(Half.X, 0.001);
			local RadiusY: number = math.max(Half.Y, 0.001);
			local RadiusZ: number = math.max(Half.Z, 0.001);

			return ((((LocalPosition.X / RadiusX) ^ 2) + ((LocalPosition.Y / RadiusY) ^ 2) + ((LocalPosition.Z / RadiusZ) ^ 2)) <= 1.0);
		end
	end

	return (math.abs(LocalPosition.X) <= Half.X)
		and (math.abs(LocalPosition.Y) <= (Half.Y + 0.001))
		and (math.abs(LocalPosition.Z) <= Half.Z);
end

function SpatialCaster.IsFootprintInsidePart(
	RegionPart: BasePart,
	CenterX:    number,
	CenterZ:    number,
	HalfX:      number,
	HalfZ:      number
): (boolean)
	if not SpatialCaster.IsHorizontalPointInsidePart(RegionPart, CenterX, CenterZ) then
		return false;
	end

	return SpatialCaster.IsHorizontalPointInsidePart(RegionPart, (CenterX - HalfX), (CenterZ - HalfZ))
		and SpatialCaster.IsHorizontalPointInsidePart(RegionPart, (CenterX + HalfX), (CenterZ - HalfZ))
		and SpatialCaster.IsHorizontalPointInsidePart(RegionPart, (CenterX - HalfX), (CenterZ + HalfZ))
		and SpatialCaster.IsHorizontalPointInsidePart(RegionPart, (CenterX + HalfX), (CenterZ + HalfZ));
end

function SpatialCaster.SampleGroundedFloor(
	WorldX:            number,
	WorldZ:            number,
	FootprintHalfX:    number,
	FootprintHalfZ:    number,
	ObjectHeight:      number,
	RayStartY:         number,
	RayLength:         number,
	RaycastParameters: RaycastParams,
	Options:           GroundedFloorOptions?
): (Vector3?)
	local ResolvedOptions: GroundedFloorOptions = Options or { };
	local MinimumNormalY: number = ResolvedOptions.MinimumWalkableNormalY or 0.75;
	local MaximumSlopeDelta: number = ResolvedOptions.MaximumFootprintSlopeDelta or 1.25;
	local CornerInsetRatio: number = ResolvedOptions.CornerInsetRatio or 0.8;

	local CenterHit = Workspace:Raycast(
		Vector3.new(WorldX, RayStartY, WorldZ),
		Vector3.new(0.0, -RayLength, 0.0),
		RaycastParameters
	);

	if not CenterHit or (CenterHit.Normal.Y < MinimumNormalY) then
		return nil;
	end

	local CenterY: number = CenterHit.Position.Y;
	local LowestFloorY: number = CenterY;

	---> Probe all 4 footprint corners so spawned assemblies never overhang a ledge or float on a steep slope.
	local CornerInsetX: number = (FootprintHalfX * CornerInsetRatio);
	local CornerInsetZ: number = (FootprintHalfZ * CornerInsetRatio);
	local CornerOffsets: { { number } } = {
		{ -CornerInsetX, -CornerInsetZ },
		{  CornerInsetX, -CornerInsetZ },
		{ -CornerInsetX,  CornerInsetZ },
		{  CornerInsetX,  CornerInsetZ },
	};

	for _: number, Offset in CornerOffsets do
		local CornerHit = Workspace:Raycast(
			Vector3.new((WorldX + Offset[1]), RayStartY, (WorldZ + Offset[2])),
			Vector3.new(0.0, -RayLength, 0.0),
			RaycastParameters
		);

		if not CornerHit or (CornerHit.Normal.Y < (MinimumNormalY - 0.05)) then
			return nil;
		end

		if (math.abs(CornerHit.Position.Y - CenterY) > MaximumSlopeDelta) then
			return nil;
		end

		LowestFloorY = math.min(LowestFloorY, CornerHit.Position.Y);
	end

	local CandidatePosition: Vector3 = Vector3.new(WorldX, LowestFloorY, WorldZ);
	local ObstacleContainers = ResolvedOptions.ObstacleContainers;

	if ObstacleContainers and (#ObstacleContainers > 0) then
		local Clearance: number = ResolvedOptions.ObstacleVerticalClearance or 0.35;
		local Overlap = OverlapParams.new();
		Overlap.FilterType = Enum.RaycastFilterType.Include;
		Overlap.FilterDescendantsInstances = ObstacleContainers;
		Overlap.RespectCanCollide = true;

		local CheckBoxCenter: Vector3 = (CandidatePosition + Vector3.new(0.0, ((ObjectHeight * 0.5) + Clearance), 0.0));
		local CheckSize: Vector3 = Vector3.new((FootprintHalfX * 2.0), math.max(0.5, (ObjectHeight - Clearance)), (FootprintHalfZ * 2.0));

		if (#Workspace:GetPartBoundsInBox(CFrame.new(CheckBoxCenter), CheckSize, Overlap) > 0) then
			return nil;
		end
	end

	return CandidatePosition;
end

function SpatialCaster.CreateSweepHitbox(
	Anchor:        (BasePart | Attachment),
	Configuration: SweepHitboxConfiguration?
): (SweepHitboxObject)
	Ensurer.Assert(
		(typeof(Anchor) == 'Instance') and (Anchor:IsA('BasePart') or Anchor:IsA('Attachment')),
		'CreateSweepHitbox expects a BasePart or Attachment anchor.'
	);

	local LifecycleJanitor = Janitor.New();
	local HitSignal = Signal.New();

	LifecycleJanitor:Add(HitSignal, 'Destroy');
	LifecycleJanitor:LinkToInstance(Anchor, true);

	local InstanceObject = {
		Hit            = HitSignal,
		_Anchor        = Anchor,
		_Configuration = Configuration or { },
		_AlreadyHit    = { },
		_Janitor       = LifecycleJanitor,
		_Running       = false,
		_Destroyed     = false,
	};

	setmetatable(InstanceObject, SweepHitboxClass);

	return (InstanceObject :: any) :: SweepHitboxObject;
end



return SpatialCaster;