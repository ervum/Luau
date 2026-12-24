--!strict

---> Region-based item spawner with leak-free per-part Janitor cleanup, configurable rise/float/rotation tweens, Mathematics sampling, and Typewriter.Padded IDs.

local RegionSpawnerService = { };
RegionSpawnerService.__index = RegionSpawnerService;



export type SpawnerConfiguration = {
	MinimumModels:  number?,
	MaximumModels:  number?,
	MinimumSize:    Vector3?,
	MaximumSize:    Vector3?,
	FloatHeight:    number?,
	RiseHeight:     number?,
	RotateDuration: number?,
};

export type IngredientsSpawnerObject = {
	ComputeSpawnCFrame: ((self: IngredientsSpawnerObject, RegionPart: BasePart, SpawnPart: BasePart) -> (CFrame)),
	AnimateSpawnedPart: ((self: IngredientsSpawnerObject, TargetPart: BasePart) -> ()),
	PopulateRegion:     ((self: IngredientsSpawnerObject, RegionPart: BasePart, Templates: { BasePart }, ZoneIndex: number) -> ({ BasePart })),
	Destroy:            ((self: IngredientsSpawnerObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Janitor = Library.Module.Janitor;
local Mathematics = Library.Module.Mathematics;
local Typewriter = Library.Module.Typewriter;
local Ensurer = Library.Module.Ensurer;

local TweenService = Services.TS;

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



function RegionSpawnerService.New(Configuration: SpawnerConfiguration?): (IngredientsSpawnerObject)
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

	return (InstanceObject :: any) :: IngredientsSpawnerObject;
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