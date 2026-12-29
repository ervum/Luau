--!strict

---> Generic region-based spawner combining grounded 5-point floor placement, Box/Cylinder/Ball containment, spacing avoidance, leak-free managed replenish pools, and optional rising/floating item tweens.

local RegionSpawnerService = { };
RegionSpawnerService.__index = RegionSpawnerService;

local ManagedPoolClass = { };
ManagedPoolClass.__index = ManagedPoolClass;



export type SpawnerConfiguration = {
	MinimumModels:  number?,
	MaximumModels:  number?,
	MinimumSize:    Vector3?,
	MaximumSize:    Vector3?,
	FloatHeight:    number?,
	RiseHeight:     number?,
	RotateDuration: number?,
};

export type GroundedPlacementOptions = {
	RaycastParameters:          RaycastParams?,
	ExcludeInstances:           { Instance }?,
	ObstacleContainers:         { Instance }?,
	OccupiedPositions:          { [any]: Vector3 }?,
	MinimumSpacing:             number?,
	MaximumAttempts:            number?,
	GroundSearchExtraDepth:     number?,
	MinimumWalkableNormalY:     number?,
	MaximumFootprintSlopeDelta: number?,
};

export type ManagedPoolConfiguration = {
	MinimumCount:          number,
	MaximumCount:          number,
	ReplenishDelayMinimum: number?,
	ReplenishDelayMaximum: number?,
	ShouldContinue:        (() -> (boolean))?,
	SpawnCallback:         (() -> (Instance?)),
};

export type ManagedPoolObject = {
	ActiveEntries:     { [Instance]: Vector3 },
	ActiveCount:       number,
	PendingSpawns:     number,
	TargetCount:       number,
	RegisterEntry:     ((self: ManagedPoolObject, EntryInstance: Instance, Position: Vector3) -> ()),
	UnregisterEntry:   ((self: ManagedPoolObject, EntryInstance: Instance) -> (boolean)),
	ScheduleReplenish: ((self: ManagedPoolObject, MinimumOverride: number?, MaximumOverride: number?) -> ()),
	Destroy:           ((self: ManagedPoolObject) -> ()),
};

export type RegionSpawnerObject = {
	PickGroundedPosition: ((
		self:           RegionSpawnerObject,
		RegionPart:     BasePart,
		FootprintHalfX: number,
		FootprintHalfZ: number,
		ObjectHeight:   number,
		Options:        GroundedPlacementOptions?
	) -> (Vector3?)),
	CreateManagedPool:  ((self: RegionSpawnerObject, Configuration: ManagedPoolConfiguration) -> (ManagedPoolObject)),
	ComputeSpawnCFrame: ((self: RegionSpawnerObject, RegionPart: BasePart, SpawnPart: BasePart) -> (CFrame)),
	AnimateSpawnedPart: ((self: RegionSpawnerObject, TargetPart: BasePart) -> ()),
	PopulateRegion:     ((self: RegionSpawnerObject, RegionPart: BasePart, Templates: { BasePart }, ZoneIndex: number) -> ({ BasePart })),
	Destroy:            ((self: RegionSpawnerObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Janitor = Library.Module.Janitor;
local SpatialCaster = Library.Module.SpatialCaster;
local Mathematics = Library.Module.Mathematics;
local Typewriter = Library.Module.Typewriter;
local Ensurer = Library.Module.Ensurer;

local TweenService = Services.TweenService;

local DefaultGroundSearchExtraDepth: number = 64.0;
local DefaultMinimumSpacing: number = 6.0;
local DefaultMaximumAttempts: number = 24;

local RiseTweenInformation: TweenInfo = TweenInfo.new(
	1.0,
	Enum.EasingStyle.Back,
	Enum.EasingDirection.Out
);
local FloatTweenInformation: TweenInfo = TweenInfo.new(
	2.0,
	Enum.EasingStyle.Sine,
	Enum.EasingDirection.InOut,
	-1,
	true
);



local function SampleRandomSize(MinimumSize: Vector3, MaximumSize: Vector3): (Vector3)
	return Vector3.new(
		Mathematics.RandomFloat(MinimumSize.X, MaximumSize.X),
		Mathematics.RandomFloat(MinimumSize.Y, MaximumSize.Y),
		Mathematics.RandomFloat(MinimumSize.Z, MaximumSize.Z)
	);
end

local function BuildDefaultGroundRaycastParameters(RegionPart: BasePart, ExcludeInstances: { Instance }?): (RaycastParams)
	local FilterList: { Instance } = { RegionPart };

	if ExcludeInstances then
		for _: number, Excluded in ExcludeInstances do
			table.insert(FilterList, Excluded);
		end
	end

	local RaycastParameters = RaycastParams.new();
	RaycastParameters.FilterType = Enum.RaycastFilterType.Exclude;
	RaycastParameters.FilterDescendantsInstances = FilterList;
	RaycastParameters.RespectCanCollide = true;
	RaycastParameters.IgnoreWater = true;

	return RaycastParameters;
end



function ManagedPoolClass:RegisterEntry(EntryInstance: Instance, Position: Vector3): ()
	if self._Destroyed then return end

	if (self.ActiveEntries[EntryInstance] == nil) then
		self.ActiveCount += 1;
	end

	self.ActiveEntries[EntryInstance] = Position;
end

function ManagedPoolClass:UnregisterEntry(EntryInstance: Instance): (boolean)
	if (self.ActiveEntries[EntryInstance] == nil) then
		return false;
	end

	self.ActiveEntries[EntryInstance] = nil;
	self.ActiveCount = math.max(0, (self.ActiveCount - 1));

	return true;
end

function ManagedPoolClass:ScheduleReplenish(MinimumOverride: number?, MaximumOverride: number?): ()
	if self._Destroyed then return end

	local Configuration: ManagedPoolConfiguration = self._Configuration;

	if Configuration.ShouldContinue and not Configuration.ShouldContinue() then
		return;
	end

	local MinimumCount: number = math.max(1, MinimumOverride or Configuration.MinimumCount);
	local MaximumCount: number = math.max(MinimumCount, MaximumOverride or Configuration.MaximumCount);

	if (self.ActiveCount <= MinimumCount) then
		self.TargetCount = Mathematics.RandomInteger(MinimumCount, MaximumCount);
	end

	local DesiredTotal: number = math.clamp(self.TargetCount, MinimumCount, MaximumCount);

	if ((self.ActiveCount + self.PendingSpawns) >= DesiredTotal) then
		return;
	end

	self.PendingSpawns += 1;
	self._TimerSequence += 1;

	local TimerKey: string = `Replenish_{self._TimerSequence}`;
	local DelaySeconds: number = Mathematics.RandomFloat(
		Configuration.ReplenishDelayMinimum or 1.25,
		Configuration.ReplenishDelayMaximum or 2.75
	);

	local DelayThread: thread = task.delay(DelaySeconds, function(): ()
		---> Immediately purge completed timer key so long-running servers never leak janitor entries.
		self._Janitor:RemoveNoClean(TimerKey);
		self.PendingSpawns = math.max(0, (self.PendingSpawns - 1));

		if self._Destroyed then return end
		if Configuration.ShouldContinue and not Configuration.ShouldContinue() then return end

		if (self.ActiveCount < self.TargetCount) then
			Configuration.SpawnCallback();
		end
	end);

	self._Janitor:Add(DelayThread, true, TimerKey);
end

function ManagedPoolClass:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self._Janitor:Destroy();
	table.clear(self.ActiveEntries);
	self.ActiveCount = 0;
	self.PendingSpawns = 0;
end



function RegionSpawnerService.New(Configuration: SpawnerConfiguration?): (RegionSpawnerObject)
	local ResolvedConfiguration: SpawnerConfiguration = Configuration or { };
	local RotateDuration: number = math.max((ResolvedConfiguration.RotateDuration or 3.5), 0.1);

	local RotateTweenInformation: TweenInfo = TweenInfo.new(
		RotateDuration,
		Enum.EasingStyle.Linear,
		Enum.EasingDirection.InOut,
		-1,
		false
	);

	local InstanceObject = {
		_Configuration          = ResolvedConfiguration,
		_RotateTweenInformation = RotateTweenInformation,
		_Janitor                = Janitor.New(),
		_Destroyed              = false,
	};

	setmetatable(InstanceObject, RegionSpawnerService);

	return (InstanceObject :: any) :: RegionSpawnerObject;
end

function RegionSpawnerService:PickGroundedPosition(
	RegionPart:     BasePart,
	FootprintHalfX: number,
	FootprintHalfZ: number,
	ObjectHeight:   number,
	Options:        GroundedPlacementOptions?
): (Vector3?)
	if self._Destroyed then
		return nil;
	end

	Ensurer.Rules({
		{ RegionPart, 'BasePart', 'IsA' },
		{ FootprintHalfX, 'number' },
		{ FootprintHalfZ, 'number' },
		{ ObjectHeight, 'number' },
		{ Options, 'table?' },
	});

	local ResolvedOptions: GroundedPlacementOptions = Options or { };
	local RegionMinimum, RegionMaximum = SpatialCaster.GetAssemblyWorldBounds({ RegionPart });

	local MinimumSampleX: number = (RegionMinimum.X + FootprintHalfX);
	local MaximumSampleX: number = (RegionMaximum.X - FootprintHalfX);
	local MinimumSampleZ: number = (RegionMinimum.Z + FootprintHalfZ);
	local MaximumSampleZ: number = (RegionMaximum.Z - FootprintHalfZ);

	if (MinimumSampleX > MaximumSampleX) or (MinimumSampleZ > MaximumSampleZ) then
		return nil;
	end

	local ExtraDepth: number = ResolvedOptions.GroundSearchExtraDepth or DefaultGroundSearchExtraDepth;
	local RayStartY: number = RegionMaximum.Y;
	local RayLength: number = ((RegionMaximum.Y - RegionMinimum.Y) + ExtraDepth);
	local RaycastParameters: RaycastParams = ResolvedOptions.RaycastParameters
		or BuildDefaultGroundRaycastParameters(RegionPart, ResolvedOptions.ExcludeInstances);

	local MinimumSpacing: number = ResolvedOptions.MinimumSpacing or DefaultMinimumSpacing;
	local MinimumSpacingSquared: number = (MinimumSpacing * MinimumSpacing);
	local OccupiedPositions = ResolvedOptions.OccupiedPositions;
	local TotalAttempts: number = math.max((ResolvedOptions.MaximumAttempts or DefaultMaximumAttempts), 1);

	local FloorOptions = {
		MinimumWalkableNormalY     = ResolvedOptions.MinimumWalkableNormalY,
		MaximumFootprintSlopeDelta = ResolvedOptions.MaximumFootprintSlopeDelta,
		ObstacleContainers         = ResolvedOptions.ObstacleContainers,
	};

	local GroundedUnspacedFallback: Vector3? = nil;

	for _: number = 1, TotalAttempts do
		local SampleX: number = Mathematics.RandomFloat(MinimumSampleX, MaximumSampleX);
		local SampleZ: number = Mathematics.RandomFloat(MinimumSampleZ, MaximumSampleZ);

		if not SpatialCaster.IsFootprintInsidePart(RegionPart, SampleX, SampleZ, FootprintHalfX, FootprintHalfZ) then
			continue;
		end

		local GroundPosition: Vector3? = SpatialCaster.SampleGroundedFloor(
			SampleX,
			SampleZ,
			FootprintHalfX,
			FootprintHalfZ,
			ObjectHeight,
			RayStartY,
			RayLength,
			RaycastParameters,
			FloorOptions
		);

		if not GroundPosition then continue end

		GroundedUnspacedFallback = GroundPosition;

		if not OccupiedPositions or (MinimumSpacingSquared <= 0.0) then
			return GroundPosition;
		end

		local TooClose: boolean = false;

		for _: any, OccupiedPosition: Vector3 in OccupiedPositions do
			local DeltaX: number = (GroundPosition.X - OccupiedPosition.X);
			local DeltaZ: number = (GroundPosition.Z - OccupiedPosition.Z);

			if (((DeltaX * DeltaX) + (DeltaZ * DeltaZ)) < MinimumSpacingSquared) then
				TooClose = true;

				break;
			end
		end

		if not TooClose then
			return GroundPosition;
		end
	end

	---> Never return an ungrounded or out-of-region coordinate.
	return GroundedUnspacedFallback;
end

function RegionSpawnerService:CreateManagedPool(Configuration: ManagedPoolConfiguration): (ManagedPoolObject)
	Ensurer.Rules({
		{ Configuration, 'table' },
		{ Configuration.MinimumCount, 'number' },
		{ Configuration.MaximumCount, 'number' },
		{ Configuration.SpawnCallback, 'function' },
	});

	local MinimumCount: number = math.max(1, Configuration.MinimumCount);
	local MaximumCount: number = math.max(MinimumCount, Configuration.MaximumCount);
	local PoolJanitor = Janitor.New();

	local PoolObject = {
		ActiveEntries  = { } :: { [Instance]: Vector3 },
		ActiveCount    = 0,
		PendingSpawns  = 0,
		TargetCount    = Mathematics.RandomInteger(MinimumCount, MaximumCount),
		_Configuration = Configuration,
		_Janitor       = PoolJanitor,
		_TimerSequence = 0,
		_Destroyed     = false,
	};

	setmetatable(PoolObject, ManagedPoolClass);
	self._Janitor:Add(PoolObject, 'Destroy');

	return (PoolObject :: any) :: ManagedPoolObject;
end

function RegionSpawnerService:ComputeSpawnCFrame(RegionPart: BasePart, SpawnPart: BasePart): (CFrame)
	Ensurer.Rules({
		{ RegionPart, 'BasePart', 'IsA' },
		{ SpawnPart, 'BasePart', 'IsA' },
	});

	local HalfSize: Vector3 = (RegionPart.Size * 0.5);
	local OffsetX: number = Mathematics.RandomFloat(-HalfSize.X, HalfSize.X);
	local OffsetZ: number = Mathematics.RandomFloat(-HalfSize.Z, HalfSize.Z);
	local SurfaceLocalY: number = (HalfSize.Y + (SpawnPart.Size.Y * 0.5));

	local WorldPosition: Vector3 = RegionPart.CFrame:PointToWorldSpace(Vector3.new(OffsetX, SurfaceLocalY, OffsetZ));
	local YawRadians: number = math.rad(Mathematics.RandomFloat(-180.0, 180.0));

	return (CFrame.new(WorldPosition) * CFrame.Angles(0.0, YawRadians, 0.0));
end

function RegionSpawnerService:AnimateSpawnedPart(TargetPart: BasePart): ()
	if self._Destroyed then return end

	local RiseHeight: number = self._Configuration.RiseHeight or 5.0;
	local FloatHeight: number = self._Configuration.FloatHeight or 2.0;

	TargetPart.Anchored = true;

	local PartJanitor = Janitor.New();
	local ServiceJanitor = self._Janitor;

	PartJanitor:LinkToInstance(TargetPart, true);
	ServiceJanitor:Add(PartJanitor, 'Destroy', TargetPart);

	PartJanitor:Add(TargetPart.Destroying:Once(function(): ()
		ServiceJanitor:RemoveNoClean(TargetPart);
	end), 'Disconnect');

	local RiseTween = TweenService:Create(
		TargetPart,
		RiseTweenInformation,
		{ Position = (TargetPart.Position + Vector3.new(0.0, RiseHeight, 0.0)) }
	);

	PartJanitor:Add(RiseTween, 'Cancel');
	RiseTween:Play();

	PartJanitor:Add(RiseTween.Completed:Once(function(): ()
		if not TargetPart.Parent or self._Destroyed then return end

		local FloatTween = TweenService:Create(
			TargetPart,
			FloatTweenInformation,
			{ Position = (TargetPart.Position + Vector3.new(0.0, FloatHeight, 0.0)) }
		);
		local RotationTween = TweenService:Create(
			TargetPart,
			self._RotateTweenInformation,
			{ Orientation = (TargetPart.Orientation + Vector3.new(0.0, 360.0, 0.0)) }
		);

		PartJanitor:Add(FloatTween, 'Cancel');
		PartJanitor:Add(RotationTween, 'Cancel');

		FloatTween:Play();
		RotationTween:Play();
	end), 'Disconnect');
end

function RegionSpawnerService:PopulateRegion(RegionPart: BasePart, Templates: { BasePart }, ZoneIndex: number): ({ BasePart })
	Ensurer.Rules({
		{ RegionPart, 'BasePart', 'IsA' },
		{ Templates, 'table' },
		{ ZoneIndex, 'number' },
	});

	local Spawned: { BasePart } = { };

	if self._Destroyed or (#Templates == 0) then
		return Spawned;
	end

	local MinimumCount: number = self._Configuration.MinimumModels or 10;
	local MaximumCount: number = math.max(MinimumCount, (self._Configuration.MaximumModels or 25));
	local MinimumSize: Vector3 = self._Configuration.MinimumSize or Vector3.new(2.0, 0.5, 4.5);
	local MaximumSize: Vector3 = self._Configuration.MaximumSize or Vector3.new(3.5, 1.25, 7.0);
	local TargetCount: number = Mathematics.RandomInteger(MinimumCount, MaximumCount);

	for Index: number = 1, TargetCount do
		local ChosenTemplate = Templates[Mathematics.RandomInteger(1, #Templates)];
		local ClonedPart = ChosenTemplate:Clone();

		ClonedPart.Size = SampleRandomSize(MinimumSize, MaximumSize);
		ClonedPart.CFrame = self:ComputeSpawnCFrame(RegionPart, ClonedPart);
		ClonedPart:SetAttribute('ID', `{ZoneIndex} - {Typewriter.Pad(Index, 3)}`);
		ClonedPart.Parent = RegionPart;

		self:AnimateSpawnedPart(ClonedPart);
		table.insert(Spawned, ClonedPart);
	end

	return Spawned;
end

function RegionSpawnerService:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self._Janitor:Destroy();
end



return RegionSpawnerService;
