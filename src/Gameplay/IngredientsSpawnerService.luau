--!strict

---> Region-based item/entity spawner fixing PointToWorldSpace double-Y offset and infinite recursive rotation tweens via Janitor lifecycle cleanup.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local MathFolder: Instance = UtilityFolder:FindFirstChild('Math') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Randomizer = require(MathFolder:FindFirstChild('Randomizer') :: ModuleScript);



local TS: TweenService = (Services.TS);

export type SpawnerConfig = {
	MinModels:   number?,
	MaxModels:   number?,
	MinSize:     Vector3?,
	MaxSize:     Vector3?,
	FloatHeight: number?,
	RiseHeight:  number?,
	RotateSpeed: number?,
};

export type IngredientsSpawnerObject = {
	ComputeSpawnCFrame: ((self: IngredientsSpawnerObject, RegionPart: BasePart, SpawnPart: BasePart) -> (CFrame)),
	AnimateSpawnedPart: ((self: IngredientsSpawnerObject, TargetPart: BasePart) -> ()),
	PopulateRegion:     ((self: IngredientsSpawnerObject, RegionPart: BasePart, Templates: { [number?]: BasePart }, ZoneIndex: number) -> ({ [number?]: BasePart })),
	Destroy:            ((self: IngredientsSpawnerObject) -> ()),
};

local RiseTweenInfo: TweenInfo = TweenInfo.new(
	1.0,
	(Enum.EasingStyle.Back),
	(Enum.EasingDirection.Out)
);
local FloatTweenInfo: TweenInfo = TweenInfo.new(
	2.0,
	(Enum.EasingStyle.Sine),
	(Enum.EasingDirection.InOut),
	-1,
	true
);
local RotateTweenInfo: TweenInfo = TweenInfo.new(
	3.5,
	(Enum.EasingStyle.Linear),
	(Enum.EasingDirection.InOut),
	-1,
	false
);

local IngredientsSpawnerService: { [string?]: any } = { };
IngredientsSpawnerService.__index = IngredientsSpawnerService;



local function SampleRandomSize(MinimumSize: Vector3, MaximumSize: Vector3): (Vector3)
	return Vector3.new(
		Randomizer.randomf((MinimumSize.X), (MaximumSize.X)),
		Randomizer.randomf((MinimumSize.Y), (MaximumSize.Y)),
		Randomizer.randomf((MinimumSize.Z), (MaximumSize.Z))
	);
end



function IngredientsSpawnerService.new(Config: SpawnerConfig?): (IngredientsSpawnerObject)
	local ResolvedConfig: SpawnerConfig = Config or { };

	local InstanceObject: { [string?]: any } = {
		_Config    = ResolvedConfig,
		_Janitor   = Janitor.new(),
		_Destroyed = false,
	};

	setmetatable(InstanceObject, IngredientsSpawnerService);

	return (InstanceObject :: any) :: IngredientsSpawnerObject;
end

function IngredientsSpawnerService:ComputeSpawnCFrame(RegionPart: BasePart, SpawnPart: BasePart): (CFrame)
	local HalfSize: Vector3 = ((RegionPart.Size) * 0.5);
	local OffsetX: number = Randomizer.randomf(-(HalfSize.X), (HalfSize.X));
	local OffsetZ: number = Randomizer.randomf(-(HalfSize.Z), (HalfSize.Z));
	local SurfaceLocalY: number = ((HalfSize.Y) + ((SpawnPart.Size.Y) * 0.5));

	local WorldPosition: Vector3 = (RegionPart.CFrame):PointToWorldSpace(Vector3.new(OffsetX, SurfaceLocalY, OffsetZ));
	local YawRadians: number = math.rad(Randomizer.randomf(-180.0, 180.0));

	return (CFrame.new(WorldPosition) * CFrame.Angles(0.0, YawRadians, 0.0));
end

function IngredientsSpawnerService:AnimateSpawnedPart(TargetPart: BasePart): ()
	local RiseHeight: number = (self._Config.RiseHeight) or 5.0;
	local FloatHeight: number = (self._Config.FloatHeight) or 2.0;

	TargetPart.Anchored = true;

	local PartJanitor: Janitor.JanitorObject = Janitor.new();
	PartJanitor:LinkToInstance(TargetPart, true);
	(self._Janitor :: Janitor.JanitorObject):Add(PartJanitor, 'Destroy');

	local RiseTween: Tween = TS:Create(
		TargetPart,
		RiseTweenInfo,
		{ Position = ((TargetPart.Position) + Vector3.new(0.0, RiseHeight, 0.0)) }
	);

	PartJanitor:Add(RiseTween, 'Cancel');
	RiseTween:Play();

	PartJanitor:Add(RiseTween.Completed:Connect(function(): ()
		if not (TargetPart.Parent) then return end

		local FloatTween: Tween = TS:Create(
			TargetPart,
			FloatTweenInfo,
			{ Position = ((TargetPart.Position) + Vector3.new(0.0, FloatHeight, 0.0)) }
		);
		local RotationTween: Tween = TS:Create(
			TargetPart,
			RotateTweenInfo,
			{ Orientation = ((TargetPart.Orientation) + Vector3.new(0.0, 360.0, 0.0)) }
		);

		PartJanitor:Add(FloatTween, 'Cancel');
		PartJanitor:Add(RotationTween, 'Cancel');

		FloatTween:Play();
		RotationTween:Play();
	end), 'Disconnect');
end

function IngredientsSpawnerService:PopulateRegion(RegionPart: BasePart, Templates: { [number?]: BasePart }, ZoneIndex: number): ({ [number?]: BasePart })
	local Spawned: { [number?]: BasePart } = { };

	if (#Templates == 0) then
		return Spawned;
	end

	local MinCount: number = (self._Config.MinModels) or 10;
	local MaxCount: number = (self._Config.MaxModels) or 25;
	local MinSize: Vector3 = (self._Config.MinSize) or Vector3.new(2.0, 0.5, 4.5);
	local MaxSize: Vector3 = (self._Config.MaxSize) or Vector3.new(3.5, 1.25, 7.0);
	local TargetCount: number = math.random(MinCount, MaxCount);

	for i: number = 1, TargetCount do
		local ChosenTemplate: BasePart = (Templates[math.random(1, #Templates)] :: BasePart);
		local ClonePart: BasePart = ChosenTemplate:Clone();

		ClonePart.Size = SampleRandomSize(MinSize, MaxSize);
		ClonePart.CFrame = self:ComputeSpawnCFrame(RegionPart, ClonePart);
		ClonePart:SetAttribute('ID', `{ZoneIndex} - {string.format('%03d', i)}`);
		ClonePart.Parent = RegionPart;

		self:AnimateSpawnedPart(ClonePart);
		table.insert(Spawned, ClonePart);
	end

	return Spawned;
end

function IngredientsSpawnerService:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	(self._Janitor :: Janitor.JanitorObject):Destroy();
end



return IngredientsSpawnerService :: {
	new: ((Config: SpawnerConfig?) -> (IngredientsSpawnerObject)),
};
