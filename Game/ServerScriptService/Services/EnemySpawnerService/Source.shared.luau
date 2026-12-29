--!strict

---> Constructor.Service for zone enemy spawning & replenishment built on SpatialCaster, RegionSpawnerService, and Spawner scopes.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Services = Library.Module.Services;
local Registry = Library.Module.Registry;
local Settings = Library.Module.Settings;
local UniverseIndex = Library.Module('UniverseIndex') or Library.Module('Universe');
local RegionSpawnerService = Library.Module.RegionSpawnerService;
local SpatialCaster = Library.Module.SpatialCaster;
local Spawner = Library.Module.Spawner;
local Stocker = Library.Module.Stocker;
local TweenManager = Library.Module.TweenManager;
local Pulse = Library.Module.Pulse;
local DebrisGobbler = Library.Module.DebrisGobbler;
local Mathematics = Library.Module.Mathematics;
local Typewriter = Library.Module.Typewriter;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local EnemySpawnerService: any;



type ZoneRuntimeState = {
	RealmIndex:      number,
	WorldIndex:      number,
	ZoneIndex:       number,
	ZoneKey:         string,
	ZoneFolder:      Instance,
	EnemiesFolder:   Folder,
	BuildingsFolder: Instance?,
	RegionPart:      BasePart,
	TerrainFolder:   Instance?,
	Template:        Instance,
	Dangerousness:   number,
	Pool:            any,
	Janitor:         any,
	Scope:           any,
	SpawnSequence:   number,
};

type PartStyleSnapshot = {
	Part:         BasePart,
	Transparency: number,
};

type AssemblyChildOffset = {
	Part:           BasePart,
	RelativeCFrame: CFrame,
	BaseSize:       Vector3,
};

local PhysicsService = Services.PhysicsService;
local Players = Services.Players;
local ServerStorage = Services.ServerStorage;
local TweenService = Services.TweenService;
local Workspace = Services.Workspace;

local EnemyConfiguration = Settings.EnemySettings;

local MinimumWalkableNormalY: number = 0.75;
local MaximumFootprintSlopeDelta: number = 1.25;
local GroundSearchExtraDepth: number = 64.0;
local MaximumProgressionStep: number = 14; ---> Keeps 8^step exact within IEEE-754 53-bit integer precision.
local MaximumDangerousHighlights: number = 20; ---> Reserves headroom under Roblox's 31-Highlight engine limit.

local SpawnerEngine: any = nil;
local ZoneStates: { ZoneRuntimeState } = { };
local LastAttackerByEnemy: { [Instance]: Player } = { };
local ActiveDangerousHighlights: number = 0;
local TemplateArchiveFolder: Folder? = nil;
local IsRunning: boolean = false;



local function EnsureEnemyCollisionGroup(): ()
	Blunderer.Try(function(): ()
		if not PhysicsService:IsCollisionGroupRegistered('Enemies') then
			PhysicsService:RegisterCollisionGroup('Enemies');
		end
	end);
end

local function EnsureTemplateArchive(): (Folder)
	if TemplateArchiveFolder and TemplateArchiveFolder.Parent then
		return TemplateArchiveFolder;
	end

	local Existing = ServerStorage:FindFirstChild('EnemyTemplates');

	if Existing and Existing:IsA('Folder') then
		TemplateArchiveFolder = Existing;

		return Existing;
	end

	local Created = Stocker.Build(Stocker('Folder', { Name = 'EnemyTemplates' }), ServerStorage) :: Folder;
	TemplateArchiveFolder = Created;

	return Created;
end

local function CollectEnemyParts(Enemy: Instance): ({ BasePart })
	local Parts: { BasePart } = { };

	if Enemy:IsA('BasePart') then
		table.insert(Parts, Enemy);
	end

	for _: number, Descendant in Enemy:GetDescendants() do
		if Descendant:IsA('BasePart') then
			table.insert(Parts, Descendant);
		end
	end

	return Parts;
end

local function BuildGroundRaycastParameters(ZoneState: ZoneRuntimeState): (RaycastParams)
	local ExcludeList: { Instance } = {
		ZoneState.EnemiesFolder,
		ZoneState.RegionPart,
	};

	if ZoneState.BuildingsFolder then
		table.insert(ExcludeList, ZoneState.BuildingsFolder);
	end

	for _: number, SkipName: string in { 'Region', 'Teleport Reference', 'SpawnLocation' } do
		local Child = ZoneState.ZoneFolder:FindFirstChild(SkipName);

		if Child then
			table.insert(ExcludeList, Child);
		end
	end

	for _: number, RootSkipName: string in { 'Currency', 'Items' } do
		local RootFolder = Workspace:FindFirstChild(RootSkipName);

		if RootFolder then
			table.insert(ExcludeList, RootFolder);
		end
	end

	for _: number, Player in Players:GetPlayers() do
		if Player.Character then
			table.insert(ExcludeList, Player.Character);
		end
	end

	local RaycastParameters = RaycastParams.new();
	RaycastParameters.FilterType = Enum.RaycastFilterType.Exclude;
	RaycastParameters.FilterDescendantsInstances = ExcludeList;
	RaycastParameters.RespectCanCollide = true;
	RaycastParameters.IgnoreWater = true;

	return RaycastParameters;
end

local function LookupZoneMetadata(RealmIndex: number, WorldIndex: number, ZoneIndex: number): (any?)
	if not UniverseIndex or (typeof(UniverseIndex.Zones) ~= 'table') then
		return nil;
	end

	local ZonesTable = UniverseIndex.Zones;
	local CompositeKey: string = `{RealmIndex}.{WorldIndex}.{ZoneIndex}`;

	if ZonesTable[CompositeKey] then
		return ZonesTable[CompositeKey];
	end

	local DirectEntry = ZonesTable[ZoneIndex];

	if (typeof(DirectEntry) == 'table') and ((DirectEntry.Index == nil) or (DirectEntry.Index == ZoneIndex)) then
		return DirectEntry;
	end

	for _: any, Candidate in ZonesTable do
		if (typeof(Candidate) == 'table') and (Candidate.Index == ZoneIndex) then
			return Candidate;
		end
	end

	return nil;
end

local function GetZoneStats(ZoneState: ZoneRuntimeState): (string, number, number, number)
	local Configured = EnemyConfiguration.ZoneStats[ZoneState.ZoneKey];
	local Template = ZoneState.Template;

	local DefaultName: string;
	local DefaultMinimum: number;
	local DefaultMaximum: number;
	local DefaultReward: number;

	if Configured then
		DefaultName = Configured.Name;
		DefaultMinimum = Configured.MinimumHealth;
		DefaultMaximum = Configured.MaximumHealth;
		DefaultReward = Configured.BaseReward;
	else
		local ProgressionStep: number = math.clamp(
			((ZoneState.RealmIndex * 30) + (ZoneState.WorldIndex * 6) + ZoneState.ZoneIndex),
			0,
			MaximumProgressionStep
		);
		local Scale: number = (8.0 ^ ProgressionStep);

		DefaultName = 'Enemy';
		DefaultMinimum = math.round(100.0 * Scale);
		DefaultMaximum = math.round(1500.0 * Scale);
		DefaultReward = math.round(25.0 * (6.0 ^ ProgressionStep));
	end

	local NameAttribute = Template:GetAttribute('DisplayName');
	local ResolvedName: string = (typeof(NameAttribute) == 'string' and NameAttribute ~= '') and NameAttribute or DefaultName;
	local MinimumHealth: number = tonumber(Template:GetAttribute('MinHealth')) or DefaultMinimum;
	local MaximumHealth: number = math.max(MinimumHealth, tonumber(Template:GetAttribute('MaxHealth')) or DefaultMaximum);
	local BaseReward: number = tonumber(Template:GetAttribute('BaseReward')) or DefaultReward;

	return ResolvedName, MinimumHealth, MaximumHealth, BaseReward;
end

local function GetZoneDangerousness(RealmIndex: number, WorldIndex: number, ZoneIndex: number): (number)
	local ZoneEntry = LookupZoneMetadata(RealmIndex, WorldIndex, ZoneIndex);

	if (typeof(ZoneEntry) == 'table') and (typeof(ZoneEntry.Dangerousness) == 'number') then
		return math.max(0.0, ZoneEntry.Dangerousness);
	end

	return 0.0;
end

local function ApplySkinVariation(Parts: { BasePart }, IsDangerous: boolean): (Color3)
	local HueDelta: number = Mathematics.Raw.RandomFloat(-EnemyConfiguration.ColorHueShift, EnemyConfiguration.ColorHueShift);
	local SaturationDelta: number = Mathematics.Raw.RandomFloat(-EnemyConfiguration.ColorSaturationShift, EnemyConfiguration.ColorSaturationShift);
	local ValueDelta: number = Mathematics.Raw.RandomFloat(-EnemyConfiguration.ColorValueShift, EnemyConfiguration.ColorValueShift);

	local AccentColor: Color3 = IsDangerous and EnemyConfiguration.DangerousHighlightFill or Color3.fromRGB(255, 255, 255);

	for Index: number, Part in Parts do
		local Hue, Saturation, Value = Color3.toHSV(Part.Color);
		local NextColor: Color3;

		if IsDangerous then
			local Shifted = Color3.fromHSV(
				(Hue + HueDelta) % 1.0,
				math.clamp((Saturation + 0.18), 0.0, 1.0),
				math.clamp((Value * 0.85), 0.15, 1.0)
			);
			NextColor = Shifted:Lerp(EnemyConfiguration.DangerousHighlightFill, 0.35);
		else
			NextColor = Color3.fromHSV(
				(Hue + HueDelta) % 1.0,
				math.clamp((Saturation + SaturationDelta), 0.0, 1.0),
				math.clamp((Value + ValueDelta), 0.05, 1.0)
			);
		end

		Part.Color = NextColor;

		if (Index == 1) and not IsDangerous then
			AccentColor = NextColor;
		end
	end

	return AccentColor;
end

local function SpawnLandingRing(LandingPosition: Vector3, Radius: number, RingColor: Color3, IsDangerous: boolean): ()
	local StartDiameter: number = math.max(Radius * 1.2, 2.5);
	local EndDiameter: number = (StartDiameter * (IsDangerous and 2.6 or 2.0));
	local RingHeight: number = IsDangerous and 0.3 or 0.18;

	local RingPart = Stocker.Raw.Build(Stocker('Part', {
		Name         = 'EnemyLandingRing',
		Shape        = Enum.PartType.Cylinder,
		Anchored     = true,
		CanCollide   = false,
		CanQuery     = false,
		CanTouch     = false,
		CastShadow   = false,
		Material     = Enum.Material.Neon,
		Color        = RingColor,
		Transparency = IsDangerous and 0.25 or 0.45,
		Size         = Vector3.new(RingHeight, StartDiameter, StartDiameter),
		CFrame       = (CFrame.new(LandingPosition + Vector3.new(0.0, (RingHeight * 0.5), 0.0)) * CFrame.Angles(0.0, 0.0, math.rad(90.0))),
	}), Workspace) :: Part;

	TweenManager.Raw.Play(
		RingPart,
		{
			Size         = Vector3.new(0.05, EndDiameter, EndDiameter),
			Transparency = 1.0,
		},
		IsDangerous and 0.45 or 0.32,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.Out
	);

	DebrisGobbler:AddItem(RingPart, 0.5);
end

local function PlaySinglePartDropAnimation(
	EnemyPart:      BasePart,
	GroundPosition: Vector3,
	TargetRotation: CFrame,
	FinalSize:      Vector3,
	Snapshots:      { PartStyleSnapshot },
	AccentColor:    Color3,
	IsDangerous:    boolean,
	EnemyJanitor:   any,
	EnemyScope:     any,
	OnLanded:       (() -> ())
): ()
	local DropDuration: number = Mathematics.Raw.RandomFloat(EnemyConfiguration.DropDurationMinimumSeconds, EnemyConfiguration.DropDurationMaximumSeconds);
	local _, FinalHalfY, _ = SpatialCaster.GetPartWorldHalfExtents(TargetRotation, FinalSize);

	local StartSize: Vector3 = (FinalSize * 0.25);
	local LandingCenter: Vector3 = Vector3.new(GroundPosition.X, (GroundPosition.Y + FinalHalfY), GroundPosition.Z);
	local SkyCenter: Vector3 = (LandingCenter + Vector3.new(0.0, EnemyConfiguration.DropHeight, 0.0));

	local TargetCFrame: CFrame = (CFrame.new(LandingCenter) * TargetRotation);
	local StartCFrame: CFrame = (CFrame.new(SkyCenter) * CFrame.Angles(0.0, math.rad(-140.0), 0.0) * TargetRotation);

	EnemyPart.Anchored = true;
	EnemyPart.Size = StartSize;
	EnemyPart.CFrame = StartCFrame;

	for _: number, Snapshot in Snapshots do
		Snapshot.Part.Transparency = 1.0;

		local FadeHandle = TweenManager.Create(
			Snapshot.Part,
			{ Transparency = Snapshot.Transparency },
			(DropDuration * 0.45),
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.Out
		):Play();
		EnemyJanitor:Add(FadeHandle, 'Destroy');
	end

	local FallHandle = TweenManager.Create(
		EnemyPart,
		{
			CFrame = TargetCFrame,
			Size   = FinalSize,
		},
		DropDuration,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.In
	);
	EnemyJanitor:Add(FallHandle, 'Destroy');

	EnemyScope:Track(FallHandle:PlayAsynchronously())
		:Then(function(PlaybackState: Enum.PlaybackState): (any)
			if (PlaybackState ~= Enum.PlaybackState.Completed) or not EnemyPart.Parent then
				return false;
			end

			local HalfExtentX, _, HalfExtentZ = SpatialCaster.GetPartWorldHalfExtents(TargetRotation, FinalSize);
			SpawnLandingRing(GroundPosition, math.max(HalfExtentX, HalfExtentZ), AccentColor, IsDangerous);

			local SquashedSize: Vector3 = Vector3.new(
				(FinalSize.X * EnemyConfiguration.LandingSquashXZ),
				(FinalSize.Y * EnemyConfiguration.LandingSquashY),
				(FinalSize.Z * EnemyConfiguration.LandingSquashXZ)
			);
			local _, SquashedHalfY, _ = SpatialCaster.GetPartWorldHalfExtents(TargetRotation, SquashedSize);
			local SquashedCFrame: CFrame = (CFrame.new(GroundPosition.X, (GroundPosition.Y + SquashedHalfY), GroundPosition.Z) * TargetRotation);

			local SquashHandle = TweenManager.Create(
				EnemyPart,
				{
					Size   = SquashedSize,
					CFrame = SquashedCFrame,
				},
				0.09,
				Enum.EasingStyle.Quad,
				Enum.EasingDirection.Out
			);
			EnemyJanitor:Add(SquashHandle, 'Destroy');

			return EnemyScope:Track(SquashHandle:PlayAsynchronously());
		end)
		:Then(function(SquashResult: any): (any)
			if (SquashResult == false) or not EnemyPart.Parent then
				return false;
			end

			local ReboundHandle = TweenManager.Create(
				EnemyPart,
				{
					Size   = FinalSize,
					CFrame = TargetCFrame,
				},
				0.30,
				Enum.EasingStyle.Back,
				Enum.EasingDirection.Out
			);
			EnemyJanitor:Add(ReboundHandle, 'Destroy');

			return EnemyScope:Track(ReboundHandle:PlayAsynchronously());
		end)
		:Then(function(ReboundResult: any): ()
			if (ReboundResult == false) or not EnemyPart.Parent then return end

			EnemyPart.Size = FinalSize;
			EnemyPart.CFrame = TargetCFrame;
			OnLanded();
		end);
end

local function PlayModelDropAnimation(
	EnemyModel:     Model,
	Parts:          { BasePart },
	GroundPosition: Vector3,
	TargetPivot:    CFrame,
	FinalScale:     number,
	Snapshots:      { PartStyleSnapshot },
	AccentColor:    Color3,
	IsDangerous:    boolean,
	EnemyJanitor:   any,
	OnLanded:       (() -> ())
): ()
	local DropDuration: number = Mathematics.Raw.RandomFloat(EnemyConfiguration.DropDurationMinimumSeconds, EnemyConfiguration.DropDurationMaximumSeconds);
	local StartScale: number = math.max(0.05, (FinalScale * 0.25));
	local SkyPivot: CFrame = (CFrame.new(TargetPivot.Position + Vector3.new(0.0, EnemyConfiguration.DropHeight, 0.0)) * CFrame.Angles(0.0, math.rad(-140.0), 0.0) * TargetPivot.Rotation);

	EnemyModel:ScaleTo(StartScale);
	EnemyModel:PivotTo(SkyPivot);

	for _: number, Snapshot in Snapshots do
		Snapshot.Part.Transparency = 1.0;

		local FadeHandle = TweenManager.Create(
			Snapshot.Part,
			{ Transparency = Snapshot.Transparency },
			(DropDuration * 0.45),
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.Out
		):Play();
		EnemyJanitor:Add(FadeHandle, 'Destroy');
	end

	local StartClock: number = os.clock();
	local FallHandle: any;

	FallHandle = Pulse.Raw.Start({
		Method = function(): ()
			if not EnemyModel.Parent then
				FallHandle:Stop();

				return;
			end

			local RawAlpha: number = math.clamp(((os.clock() - StartClock) / DropDuration), 0.0, 1.0);
			local EaseAlpha: number = TweenService:GetValue(RawAlpha, Enum.EasingStyle.Quad, Enum.EasingDirection.In);
			local CurrentScale: number = (StartScale + ((FinalScale - StartScale) * RawAlpha));

			EnemyModel:ScaleTo(math.max(0.05, CurrentScale));
			EnemyModel:PivotTo(SkyPivot:Lerp(TargetPivot, EaseAlpha));

			if (RawAlpha >= 1.0) then
				FallHandle:Stop();
				EnemyModel:ScaleTo(FinalScale);
				EnemyModel:PivotTo(TargetPivot);

				local BoundsMinimum, BoundsMaximum = SpatialCaster.GetAssemblyWorldBounds(Parts);
				local Radius: number = (math.max((BoundsMaximum.X - BoundsMinimum.X), (BoundsMaximum.Z - BoundsMinimum.Z)) * 0.5);
				SpawnLandingRing(GroundPosition, Radius, AccentColor, IsDangerous);

				local BounceStart: number = os.clock();
				local BounceDuration: number = 0.26;
				local BounceHandle: any;

				BounceHandle = Pulse.Raw.Start({
					Method = function(): ()
						if not EnemyModel.Parent then
							BounceHandle:Stop();

							return;
						end

						local BounceAlpha: number = math.clamp(((os.clock() - BounceStart) / BounceDuration), 0.0, 1.0);
						local PulseFactor: number = (1.0 + (math.sin(BounceAlpha * math.pi) * 0.12));

						EnemyModel:ScaleTo(math.max(0.05, (FinalScale * PulseFactor)));
						EnemyModel:PivotTo(TargetPivot);

						local CurrentMinimum, _ = SpatialCaster.GetAssemblyWorldBounds(Parts);
						local FloorCorrectionY: number = (GroundPosition.Y - CurrentMinimum.Y);

						if (math.abs(FloorCorrectionY) > 0.0005) then
							EnemyModel:PivotTo(TargetPivot + Vector3.new(0.0, FloorCorrectionY, 0.0));
						end

						if (BounceAlpha >= 1.0) then
							BounceHandle:Stop();
							EnemyModel:ScaleTo(FinalScale);
							EnemyModel:PivotTo(TargetPivot);
							OnLanded();
						end
					end,
					Await      = 0.0,
					SignalType = 'Heartbeat',
				});

				EnemyJanitor:Add(BounceHandle, 'Stop', 'DropBounce');
			end
		end,
		Await      = 0.0,
		SignalType = 'Heartbeat',
	});

	EnemyJanitor:Add(FallHandle, 'Stop', 'DropFall');
end

local function PlayMultiPartRootDropAnimation(
	RootPart:                  BasePart,
	Parts:                     { BasePart },
	GroundPosition:            Vector3,
	TargetRootCoordinateFrame: CFrame,
	FinalRootSize:             Vector3,
	ChildOffsets:              { AssemblyChildOffset },
	Snapshots:                 { PartStyleSnapshot },
	AccentColor:               Color3,
	IsDangerous:               boolean,
	EnemyJanitor:              any,
	OnLanded:                  (() -> ())
): ()
	local DropDuration: number = Mathematics.Raw.RandomFloat(EnemyConfiguration.DropDurationMinimumSeconds, EnemyConfiguration.DropDurationMaximumSeconds);
	local SkyRootCoordinateFrame: CFrame = (CFrame.new(TargetRootCoordinateFrame.Position + Vector3.new(0.0, EnemyConfiguration.DropHeight, 0.0)) * CFrame.Angles(0.0, math.rad(-140.0), 0.0) * TargetRootCoordinateFrame.Rotation);

	local function ApplyAssemblyTransform(RootCoordinateFrame: CFrame, UniformRatio: number): ()
		RootPart.Size = (FinalRootSize * UniformRatio);
		RootPart.CFrame = RootCoordinateFrame;

		for _: number, Child in ChildOffsets do
			local ScaledLocal: CFrame = (CFrame.new(Child.RelativeCFrame.Position * UniformRatio) * Child.RelativeCFrame.Rotation);
			Child.Part.Size = (Child.BaseSize * UniformRatio);
			Child.Part.CFrame = (RootCoordinateFrame * ScaledLocal);
		end
	end

	ApplyAssemblyTransform(SkyRootCoordinateFrame, 0.25);

	for _: number, Snapshot in Snapshots do
		Snapshot.Part.Transparency = 1.0;

		local FadeHandle = TweenManager.Create(
			Snapshot.Part,
			{ Transparency = Snapshot.Transparency },
			(DropDuration * 0.45),
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.Out
		):Play();
		EnemyJanitor:Add(FadeHandle, 'Destroy');
	end

	local StartClock: number = os.clock();
	local FallHandle: any;

	FallHandle = Pulse.Raw.Start({
		Method = function(): ()
			if not RootPart.Parent then
				FallHandle:Stop();

				return;
			end

			local RawAlpha: number = math.clamp(((os.clock() - StartClock) / DropDuration), 0.0, 1.0);
			local EaseAlpha: number = TweenService:GetValue(RawAlpha, Enum.EasingStyle.Quad, Enum.EasingDirection.In);
			local Ratio: number = (0.25 + (0.75 * RawAlpha));

			ApplyAssemblyTransform(SkyRootCoordinateFrame:Lerp(TargetRootCoordinateFrame, EaseAlpha), Ratio);

			if (RawAlpha >= 1.0) then
				FallHandle:Stop();
				ApplyAssemblyTransform(TargetRootCoordinateFrame, 1.0);

				local BoundsMinimum, BoundsMaximum = SpatialCaster.GetAssemblyWorldBounds(Parts);
				local Radius: number = (math.max((BoundsMaximum.X - BoundsMinimum.X), (BoundsMaximum.Z - BoundsMinimum.Z)) * 0.5);
				SpawnLandingRing(GroundPosition, Radius, AccentColor, IsDangerous);

				local BounceStart: number = os.clock();
				local BounceDuration: number = 0.26;
				local BounceHandle: any;

				BounceHandle = Pulse.Raw.Start({
					Method = function(): ()
						if not RootPart.Parent then
							BounceHandle:Stop();

							return;
						end

						local BounceAlpha: number = math.clamp(((os.clock() - BounceStart) / BounceDuration), 0.0, 1.0);
						local PulseFactor: number = (1.0 + (math.sin(BounceAlpha * math.pi) * 0.12));

						ApplyAssemblyTransform(TargetRootCoordinateFrame, PulseFactor);

						local CurrentMinimum, _ = SpatialCaster.GetAssemblyWorldBounds(Parts);
						local FloorCorrectionY: number = (GroundPosition.Y - CurrentMinimum.Y);

						if (math.abs(FloorCorrectionY) > 0.0005) then
							ApplyAssemblyTransform((TargetRootCoordinateFrame + Vector3.new(0.0, FloorCorrectionY, 0.0)), PulseFactor);
						end

						if (BounceAlpha >= 1.0) then
							BounceHandle:Stop();
							ApplyAssemblyTransform(TargetRootCoordinateFrame, 1.0);
							OnLanded();
						end
					end,
					Await      = 0.0,
					SignalType = 'Heartbeat',
				});

				EnemyJanitor:Add(BounceHandle, 'Stop', 'DropBounce');
			end
		end,
		Await      = 0.0,
		SignalType = 'Heartbeat',
	});

	EnemyJanitor:Add(FallHandle, 'Stop', 'DropFall');
end

local function PlayDefeatEffect(Enemy: Instance, Parts: { BasePart }): ()
	if not Enemy.Parent then return end

	local DefeatDuration: number = 0.22;

	if Enemy:IsA('BasePart') and (#Parts == 1) then
		TweenManager.Create(
			Enemy,
			{
				Size         = Vector3.new(0.1, 0.1, 0.1),
				Transparency = 1.0,
			},
			DefeatDuration,
			Enum.EasingStyle.Back,
			Enum.EasingDirection.In
		):PlayAsynchronously():Then(function(): ()
			if Enemy.Parent then
				Enemy:Destroy();
			end
		end);

		return;
	end

	for _: number, Part in Parts do
		if not Part.Parent then continue end

		Part.CanCollide = false;
		Part.CanQuery = false;
		TweenManager.Raw.Play(
			Part,
			{
				Size         = (Part.Size * 0.15),
				Transparency = 1.0,
			},
			DefeatDuration,
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.In
		);
	end

	DebrisGobbler:AddItem(Enemy, (DefeatDuration + 0.05));
end



local SpawnEnemyInZone: ((ZoneState: ZoneRuntimeState) -> (Instance?));

SpawnEnemyInZone = function(ZoneState: ZoneRuntimeState): (Instance?)
	if not IsRunning or not ZoneState.ZoneFolder.Parent or not SpawnerEngine then
		return nil;
	end

	local ClonedEnemy = ZoneState.Template:Clone();
	local Parts = CollectEnemyParts(ClonedEnemy);

	if (#Parts == 0) then
		ClonedEnemy:Destroy();
		Logger.Warn(`Zone '{ZoneState.ZoneKey}' enemy Template contains no BaseParts.`, 'EnemySpawnerService');

		return nil;
	end

	local BaseName, MinimumHealth, MaximumHealth, BaseReward = GetZoneStats(ZoneState);
	local DangerousChance: number = math.clamp(
		(EnemyConfiguration.DangerousBaseChance + (ZoneState.Dangerousness * EnemyConfiguration.DangerousZoneChanceScale)),
		0.0,
		0.75
	);
	local IsDangerous: boolean = Mathematics.Chance(DangerousChance);

	local RolledHealth: number = Mathematics.RandomInteger(MinimumHealth, MaximumHealth);
	local FinalMaximumHealth: number = IsDangerous
		and math.round(RolledHealth * EnemyConfiguration.DangerousHealthMultiplier)
		or RolledHealth;

	local HealthRatio: number = (MaximumHealth > MinimumHealth)
		and ((RolledHealth - MinimumHealth) / (MaximumHealth - MinimumHealth))
		or 0.5;
	local FinalReward: number = math.max(1, math.round(
		BaseReward * (0.75 + (HealthRatio * 0.75)) * (IsDangerous and EnemyConfiguration.DangerousRewardMultiplier or 1.0)
	));

	local ScaleMultiplier: number = Mathematics.RandomFloat(EnemyConfiguration.ScaleVariationMinimum, EnemyConfiguration.ScaleVariationMaximum);

	if IsDangerous then
		ScaleMultiplier *= EnemyConfiguration.DangerousScaleMultiplier;
	end

	local YawRadians: number = math.rad(Mathematics.RandomFloat(-180.0, 180.0));
	local YawCFrame: CFrame = CFrame.Angles(0.0, YawRadians, 0.0);

	local FinalModelScale: number = 1.0;
	local FinalRootSize: Vector3 = Vector3.zero;
	local TargetSingleRotation: CFrame = CFrame.identity;
	local MultiPartChildOffsets: { AssemblyChildOffset } = { };

	if ClonedEnemy:IsA('Model') then
		FinalModelScale = math.max(0.05, (ClonedEnemy:GetScale() * ScaleMultiplier));
		ClonedEnemy:ScaleTo(FinalModelScale);

		local OriginalPivot: CFrame = ClonedEnemy:GetPivot();
		ClonedEnemy:PivotTo(CFrame.new(OriginalPivot.Position) * YawCFrame * OriginalPivot.Rotation);
	elseif ClonedEnemy:IsA('BasePart') then
		FinalRootSize = (ClonedEnemy.Size * ScaleMultiplier);
		TargetSingleRotation = (YawCFrame * ClonedEnemy.CFrame.Rotation);

		if (#Parts > 1) then
			local OriginalRootCoordinateFrame: CFrame = ClonedEnemy.CFrame;

			for _: number, Part in Parts do
				if (Part == ClonedEnemy) then continue end

				local LocalCoordinateFrame: CFrame = OriginalRootCoordinateFrame:ToObjectSpace(Part.CFrame);
				local ScaledLocal: CFrame = (CFrame.new(LocalCoordinateFrame.Position * ScaleMultiplier) * LocalCoordinateFrame.Rotation);

				table.insert(MultiPartChildOffsets, {
					Part           = Part,
					RelativeCFrame = ScaledLocal,
					BaseSize       = (Part.Size * ScaleMultiplier),
				});
			end
		end

		ClonedEnemy.Size = FinalRootSize;
		ClonedEnemy.CFrame = (CFrame.new(ClonedEnemy.Position) * TargetSingleRotation);

		for _: number, Child in MultiPartChildOffsets do
			Child.Part.Size = Child.BaseSize;
			Child.Part.CFrame = (ClonedEnemy.CFrame * Child.RelativeCFrame);
		end
	end

	local MeasuredMinimum, MeasuredMaximum = SpatialCaster.GetAssemblyWorldBounds(Parts);
	local EnemyHeight: number = math.max(0.1, (MeasuredMaximum.Y - MeasuredMinimum.Y));
	local SquashMargin: number = (#Parts == 1 and ClonedEnemy:IsA('BasePart')) and EnemyConfiguration.LandingSquashXZ or 1.12;
	local FootprintHalfX: number = (((MeasuredMaximum.X - MeasuredMinimum.X) * 0.5) * SquashMargin);
	local FootprintHalfZ: number = (((MeasuredMaximum.Z - MeasuredMinimum.Z) * 0.5) * SquashMargin);

	local ObstacleContainers: { Instance }? = ZoneState.BuildingsFolder and { ZoneState.BuildingsFolder } or nil;
	local GroundPosition: Vector3? = SpawnerEngine:PickGroundedPosition(
		ZoneState.RegionPart,
		FootprintHalfX,
		FootprintHalfZ,
		EnemyHeight,
		{
			RaycastParameters          = BuildGroundRaycastParameters(ZoneState),
			ObstacleContainers         = ObstacleContainers,
			OccupiedPositions          = ZoneState.Pool.ActiveEntries,
			MinimumSpacing             = EnemyConfiguration.MinimumSpacing,
			MaximumAttempts            = math.max(EnemyConfiguration.MaximumSpawnAttempts, 24),
			GroundSearchExtraDepth     = GroundSearchExtraDepth,
			MinimumWalkableNormalY     = MinimumWalkableNormalY,
			MaximumFootprintSlopeDelta = MaximumFootprintSlopeDelta,
		}
	);

	if not GroundPosition then
		ClonedEnemy:Destroy();
		Logger.Warn(
			`Could not find a valid grounded floor spot inside Enemies Region for zone '{ZoneState.ZoneKey}'; skipping spawn.`,
			'EnemySpawnerService'
		);

		return nil;
	end

	local ResolvedGround: Vector3 = GroundPosition :: Vector3;
	local MeasuredCenterX: number = ((MeasuredMinimum.X + MeasuredMaximum.X) * 0.5);
	local MeasuredCenterZ: number = ((MeasuredMinimum.Z + MeasuredMaximum.Z) * 0.5);
	local GroundShift: Vector3 = Vector3.new(
		(ResolvedGround.X - MeasuredCenterX),
		(ResolvedGround.Y - MeasuredMinimum.Y),
		(ResolvedGround.Z - MeasuredCenterZ)
	);

	local DisplayName: string = IsDangerous
		and `{EnemyConfiguration.DangerousTitle} {BaseName}`
		or BaseName;

	local AccentColor: Color3 = ApplySkinVariation(Parts, IsDangerous);
	local Snapshots: { PartStyleSnapshot } = table.create(#Parts);

	for Index: number, Part in Parts do
		Part.Anchored = true;
		Part.CollisionGroup = 'Enemies';
		Snapshots[Index] = {
			Part         = Part,
			Transparency = Part.Transparency,
		};
	end

	local AttachedHighlight: boolean = false;

	if IsDangerous then
		if (ActiveDangerousHighlights < MaximumDangerousHighlights) then
			ActiveDangerousHighlights += 1;
			AttachedHighlight = true;

			Stocker.Raw.Build(Stocker('Highlight', {
				Name                = 'DangerousHighlight',
				FillColor           = EnemyConfiguration.DangerousHighlightFill,
				FillTransparency    = 0.78,
				OutlineColor        = EnemyConfiguration.DangerousHighlightOutline,
				OutlineTransparency = 0.05,
				DepthMode           = Enum.HighlightDepthMode.Occluded,
			}), ClonedEnemy);
		end

		Stocker.Raw.Build(Stocker('PointLight', {
			Name       = 'DangerousGlow',
			Color      = EnemyConfiguration.DangerousHighlightFill,
			Brightness = 1.6,
			Range      = 12.0,
		}), Parts[1]);
	end

	ZoneState.SpawnSequence += 1;

	local EnemyIdentifier: string = `{ZoneState.ZoneKey} - {Typewriter.Pad(ZoneState.SpawnSequence, 3)}`;

	ClonedEnemy.Name = `{DisplayName} [{EnemyIdentifier}]`;
	ClonedEnemy:SetAttribute('EnemyID', EnemyIdentifier);
	ClonedEnemy:SetAttribute('RealmIndex', ZoneState.RealmIndex);
	ClonedEnemy:SetAttribute('WorldIndex', ZoneState.WorldIndex);
	ClonedEnemy:SetAttribute('ZoneIndex', ZoneState.ZoneIndex);
	ClonedEnemy:SetAttribute('ZoneKey', ZoneState.ZoneKey);
	ClonedEnemy:SetAttribute('DisplayName', DisplayName);
	ClonedEnemy:SetAttribute('Tier', IsDangerous and EnemyConfiguration.DangerousTitle or 'Normal');
	ClonedEnemy:SetAttribute('IsDangerous', IsDangerous);
	ClonedEnemy:SetAttribute('MaxHealth', FinalMaximumHealth);
	ClonedEnemy:SetAttribute('Health', FinalMaximumHealth);
	ClonedEnemy:SetAttribute('Reward', FinalReward);
	ClonedEnemy:SetAttribute('Spawning', true);

	local Humanoid = ClonedEnemy:FindFirstChildOfClass('Humanoid');

	if Humanoid then
		Humanoid.MaxHealth = FinalMaximumHealth;
		Humanoid.Health = FinalMaximumHealth;
	end

	ZoneState.Pool:RegisterEntry(ClonedEnemy, ResolvedGround);

	local EnemyJanitor = ZoneState.Janitor:CreateChild();
	local EnemyScope = ZoneState.Scope:CreateChild();
	local CleanedUp: boolean = false;

	local function HandleEnemyRemoved(WasDefeated: boolean, ExplicitKiller: Player?): ()
		if CleanedUp then return end

		CleanedUp = true;

		local ResolvedKiller: Player? = ExplicitKiller or LastAttackerByEnemy[ClonedEnemy];
		LastAttackerByEnemy[ClonedEnemy] = nil;

		if AttachedHighlight then
			AttachedHighlight = false;
			ActiveDangerousHighlights = math.max(0, (ActiveDangerousHighlights - 1));
		end

		EnemyScope:Destroy();
		EnemyJanitor:Destroy();
		ZoneState.Pool:UnregisterEntry(ClonedEnemy);
		ClonedEnemy:RemoveTag('Enemy');

		if WasDefeated then
			EnemySpawnerService.EnemyDefeated:Fire(ClonedEnemy, ZoneState.ZoneIndex, FinalReward, IsDangerous, ResolvedKiller);
			PlayDefeatEffect(ClonedEnemy, Parts);
		end

		local MinimumCount: number = math.max(1, tonumber(ZoneState.RegionPart:GetAttribute('MinimumEnemies')) or EnemyConfiguration.MinimumPerZone);
		local MaximumCount: number = math.max(MinimumCount, tonumber(ZoneState.RegionPart:GetAttribute('MaximumEnemies')) or EnemyConfiguration.MaximumPerZone);
		ZoneState.Pool:ScheduleReplenish(MinimumCount, MaximumCount);
	end

	EnemyJanitor:Add(ClonedEnemy:GetAttributeChangedSignal('Health'):Connect(function(): ()
		local CurrentHealth: number = tonumber(ClonedEnemy:GetAttribute('Health')) or 0.0;

		if (CurrentHealth <= 0.0) then
			HandleEnemyRemoved(true, nil);
		end
	end), 'Disconnect');

	if Humanoid then
		EnemyJanitor:Add(Humanoid.Died:Connect(function(): ()
			HandleEnemyRemoved(true, nil);
		end), 'Disconnect');
	end

	EnemyJanitor:Add(ClonedEnemy.Destroying:Once(function(): ()
		HandleEnemyRemoved(false, nil);
	end), 'Disconnect');

	ClonedEnemy.Parent = ZoneState.EnemiesFolder;

	local function OnLanded(): ()
		if CleanedUp or not ClonedEnemy.Parent then return end

		ClonedEnemy:SetAttribute('Spawning', false);
		ClonedEnemy:AddTag('Enemy');
		EnemySpawnerService.EnemySpawned:Fire(ClonedEnemy, ZoneState.ZoneIndex, IsDangerous);
	end

	if ClonedEnemy:IsA('Model') then
		local TargetPivot: CFrame = (ClonedEnemy:GetPivot() + GroundShift);
		PlayModelDropAnimation(ClonedEnemy, Parts, ResolvedGround, TargetPivot, FinalModelScale, Snapshots, AccentColor, IsDangerous, EnemyJanitor, OnLanded);
	elseif ClonedEnemy:IsA('BasePart') then
		if (#Parts == 1) then
			PlaySinglePartDropAnimation(ClonedEnemy, ResolvedGround, TargetSingleRotation, FinalRootSize, Snapshots, AccentColor, IsDangerous, EnemyJanitor, EnemyScope, OnLanded);
		else
			local TargetRootCoordinateFrame: CFrame = (ClonedEnemy.CFrame + GroundShift);
			PlayMultiPartRootDropAnimation(ClonedEnemy, Parts, ResolvedGround, TargetRootCoordinateFrame, FinalRootSize, MultiPartChildOffsets, Snapshots, AccentColor, IsDangerous, EnemyJanitor, OnLanded);
		end
	else
		OnLanded();
	end

	return ClonedEnemy;
end

local function DiscoverZones(ServiceJanitor: any, ServiceScope: any): ()
	local MapFolder = Workspace:FindFirstChild('Map');

	if not MapFolder then
		Logger.Warn('Workspace.Map was not found; skipping enemy zone discovery.', 'EnemySpawnerService');

		return;
	end

	local Archive = EnsureTemplateArchive();

	for _: number, Descendant in MapFolder:GetDescendants() do
		if (Descendant.Name ~= 'Enemies Region') or not Descendant:IsA('BasePart') then continue end

		local ZoneFolder = Descendant.Parent;

		if not ZoneFolder then continue end

		local EnemiesFolder = ZoneFolder:FindFirstChild('Enemies');

		if not EnemiesFolder or not EnemiesFolder:IsA('Folder') then continue end

		local TemplateInstance = EnemiesFolder:FindFirstChild('Template');

		if not TemplateInstance or (not TemplateInstance:IsA('BasePart') and not TemplateInstance:IsA('Model')) then
			Logger.Warn(`Zone '{ZoneFolder.Name}' is missing an Enemies.Template BasePart/Model.`, 'EnemySpawnerService');

			continue;
		end

		local WorldFolder = ZoneFolder.Parent;
		local RealmFolder = WorldFolder and WorldFolder.Parent or nil;

		local ZoneIndex: number = tonumber(ZoneFolder.Name) or 0;
		local WorldIndex: number = (WorldFolder and tonumber(WorldFolder.Name)) or 0;
		local RealmIndex: number = (RealmFolder and tonumber(RealmFolder.Name)) or 0;
		local ZoneKey: string = `{RealmIndex}.{WorldIndex}.{ZoneIndex}`;

		TemplateInstance.Name = `Zone_{RealmIndex}_{WorldIndex}_{ZoneIndex}_Template`;
		TemplateInstance.Parent = Archive;

		local MinimumCount: number = math.max(1, tonumber(Descendant:GetAttribute('MinimumEnemies')) or EnemyConfiguration.MinimumPerZone);
		local MaximumCount: number = math.max(MinimumCount, tonumber(Descendant:GetAttribute('MaximumEnemies')) or EnemyConfiguration.MaximumPerZone);

		local ZoneState: ZoneRuntimeState;

		ZoneState = {
			RealmIndex      = RealmIndex,
			WorldIndex      = WorldIndex,
			ZoneIndex       = ZoneIndex,
			ZoneKey         = ZoneKey,
			ZoneFolder      = ZoneFolder,
			EnemiesFolder   = EnemiesFolder,
			BuildingsFolder = ZoneFolder:FindFirstChild('Buildings'),
			RegionPart      = Descendant,
			TerrainFolder   = ZoneFolder:FindFirstChild('Terrain'),
			Template        = TemplateInstance,
			Dangerousness   = GetZoneDangerousness(RealmIndex, WorldIndex, ZoneIndex),
			Pool            = nil,
			Janitor         = ServiceJanitor:CreateChild(),
			Scope           = ServiceScope:CreateChild(),
			SpawnSequence   = 0,
		};

		ZoneState.Pool = SpawnerEngine:CreateManagedPool({
			MinimumCount          = MinimumCount,
			MaximumCount          = MaximumCount,
			ReplenishDelayMinimum = EnemyConfiguration.ReplenishDelayMinimumSeconds,
			ReplenishDelayMaximum = EnemyConfiguration.ReplenishDelayMaximumSeconds,
			ShouldContinue        = function(): (boolean)
				return IsRunning and (ZoneState.ZoneFolder.Parent ~= nil);
			end,
			SpawnCallback         = function(): (Instance?)
				return SpawnEnemyInZone(ZoneState);
			end,
		});

		table.insert(ZoneStates, ZoneState);
	end
end



local function CountActiveEnemies(): (number)
	local Total: number = 0;

	for _: number, ZoneState in ZoneStates do
		if ZoneState.Pool then
			Total += ZoneState.Pool.ActiveCount;
		end
	end

	return Total;
end

EnemySpawnerService = Constructor.Service({
	Name        = 'EnemySpawnerService',
	Priority    = 15,
	AutoSignals = { 'EnemySpawned', 'EnemyDefeated', 'EnemyDamaged' },

	ComputedProperties = {
		ZoneCount = function(_self: any): (number)
			return #ZoneStates;
		end,
		TotalActiveEnemies = function(_self: any): (number)
			return CountActiveEnemies();
		end,
		ActiveDangerousHighlights = function(_self: any): (number)
			return ActiveDangerousHighlights;
		end,
		Running = function(_self: any): (boolean)
			return IsRunning;
		end,
	},

	Initialize = function(self: any): ()
		SpawnerEngine = RegionSpawnerService.New(nil);
		self._Janitor:Add(SpawnerEngine, 'Destroy');

		EnsureEnemyCollisionGroup();
		DiscoverZones(self._Janitor, self._Scope);
	end,

	Start = function(_self: any): ()
		if IsRunning then return end

		IsRunning = true;

		for _: number, ZoneState in ZoneStates do
			local InitialBatch: { number } = table.create(ZoneState.Pool.TargetCount);

			for Index: number = 1, ZoneState.Pool.TargetCount do
				InitialBatch[Index] = Index;
			end

			ZoneState.Scope:Track(Spawner.Batch(
				InitialBatch,
				function(): ()
					if not IsRunning then return end

					SpawnEnemyInZone(ZoneState);
				end,
				{
					StaggerSeconds = EnemyConfiguration.InitialSpawnStaggerSeconds,
				}
			));
		end

		Logger.Print(`Spawned enemies across {#ZoneStates} zone(s).`, 'EnemySpawnerService');
	end,

	Shutdown = function(_self: any): ()
		IsRunning = false;
		table.clear(LastAttackerByEnemy);
		table.clear(ZoneStates);
		ActiveDangerousHighlights = 0;
		SpawnerEngine = nil;
	end,

	DamageEnemy = function(Enemy: Instance, Amount: number, Attacker: Player?): (boolean, number)
		Ensurer.Rules({
			{ Enemy, 'Instance' },
			{ Amount, 'number' },
			{ Attacker, 'Player?', 'IsA' },
		});

		if (Amount <= 0.0) or not Enemy.Parent then
			return false, 0.0;
		end

		local CurrentHealth: number = tonumber(Enemy:GetAttribute('Health')) or 0.0;

		if (CurrentHealth <= 0.0) then
			return false, 0.0;
		end

		if Attacker then
			LastAttackerByEnemy[Enemy] = Attacker;
		end

		local RemainingHealth: number = math.max(0.0, (CurrentHealth - Amount));
		Enemy:SetAttribute('Health', RemainingHealth);

		local Humanoid = Enemy:FindFirstChildOfClass('Humanoid');

		if Humanoid then
			Humanoid.Health = RemainingHealth;
		end

		EnemySpawnerService.EnemyDamaged:Fire(Enemy, Amount, RemainingHealth, Attacker);

		return (RemainingHealth <= 0.0), RemainingHealth;
	end,

	KillEnemy = function(Enemy: Instance, Attacker: Player?): ()
		local CurrentHealth: number = tonumber(Enemy:GetAttribute('Health')) or 1.0;
		EnemySpawnerService.DamageEnemy(Enemy, math.max(CurrentHealth, 1.0), Attacker);
	end,
});

Registry.Register('EnemySpawnerService', {
	Query = function(): ({ ZoneCount: number, TotalActiveEnemies: number, ActiveDangerousHighlights: number, Running: boolean })
		return {
			ZoneCount                 = #ZoneStates,
			TotalActiveEnemies        = CountActiveEnemies(),
			ActiveDangerousHighlights = ActiveDangerousHighlights,
			Running                   = IsRunning,
		};
	end,
	Properties = {
		Count = CountActiveEnemies,
		ZoneCount = function(): (number)
			return #ZoneStates;
		end,
	},
});



return EnemySpawnerService;
