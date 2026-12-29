--!strict

---> Zone enemy spawner & replenisher built on SpatialCaster and RegionSpawnerService with strict region containment, floor grounding, sky-drop animations, HSV skin variations, Dangerous 10x variants, and attacker-attributed defeat signals.

local EnemySpawnerService = {
	Name          = 'EnemySpawnerService',
	Priority      = 15,
	EnemySpawned  = nil :: any,
	EnemyDefeated = nil :: any,
	EnemyDamaged  = nil :: any,
};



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



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Settings = Library.Module.Settings;
local UniverseIndex = Library.Module('UniverseIndex') or Library.Module('Universe');
local RegionSpawnerService = Library.Module.RegionSpawnerService;
local SpatialCaster = Library.Module.SpatialCaster;
local Janitor = Library.Module.Janitor;
local Signal = Library.Module.Signal;
local Pulse = Library.Module.Pulse;
local Cacher = Library.Module.Cacher;
local DebrisGobbler = Library.Module.DebrisGobbler;
local Mathematics = Library.Module.Mathematics;
local Typewriter = Library.Module.Typewriter;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local PhysicsService = Services.PhysicsService;
local Players = Services.Players;
local ServerStorage = Services.ServerStorage;
local TweenService = Services.TweenService;
local Workspace = Services.Workspace;

local EnemyConfig = Settings.EnemySettings;

local MinimumWalkableNormalY: number = 0.75;
local MaximumFootprintSlopeDelta: number = 1.25;
local GroundSearchExtraDepth: number = 64.0;
local MaximumProgressionStep: number = 14; ---> Keeps 8^step exact within IEEE-754 53-bit integer precision.
local MaximumDangerousHighlights: number = 20; ---> Reserves headroom under Roblox's 31-Highlight engine limit.

local ServiceJanitor: any = nil;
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

	local Created = Cacher('Folder', 'EnemyTemplates', ServerStorage) :: Folder;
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

local function BuildGroundRaycastParams(ZoneState: ZoneRuntimeState): (RaycastParams)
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

	local RayParams = RaycastParams.new();
	RayParams.FilterType = Enum.RaycastFilterType.Exclude;
	RayParams.FilterDescendantsInstances = ExcludeList;
	RayParams.RespectCanCollide = true;
	RayParams.IgnoreWater = true;

	return RayParams;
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
	local Configured = EnemyConfig.ZoneStats[ZoneState.ZoneKey];
	local Template = ZoneState.Template;

	local DefaultName: string;
	local DefaultMin: number;
	local DefaultMax: number;
	local DefaultReward: number;

	if Configured then
		DefaultName = Configured.Name;
		DefaultMin = Configured.MinHealth;
		DefaultMax = Configured.MaxHealth;
		DefaultReward = Configured.BaseReward;
	else
		local ProgressionStep: number = math.clamp(
			((ZoneState.RealmIndex * 30) + (ZoneState.WorldIndex * 6) + ZoneState.ZoneIndex),
			0,
			MaximumProgressionStep
		);
		local Scale: number = (8.0 ^ ProgressionStep);

		DefaultName = 'Enemy';
		DefaultMin = math.round(100.0 * Scale);
		DefaultMax = math.round(1500.0 * Scale);
		DefaultReward = math.round(25.0 * (6.0 ^ ProgressionStep));
	end

	local NameAttr = Template:GetAttribute('DisplayName');
	local ResolvedName: string = (typeof(NameAttr) == 'string' and NameAttr ~= '') and NameAttr or DefaultName;
	local MinHealth: number = tonumber(Template:GetAttribute('MinHealth')) or DefaultMin;
	local MaxHealth: number = math.max(MinHealth, tonumber(Template:GetAttribute('MaxHealth')) or DefaultMax);
	local BaseReward: number = tonumber(Template:GetAttribute('BaseReward')) or DefaultReward;

	return ResolvedName, MinHealth, MaxHealth, BaseReward;
end

local function GetZoneDangerousness(RealmIndex: number, WorldIndex: number, ZoneIndex: number): (number)
	local ZoneEntry = LookupZoneMetadata(RealmIndex, WorldIndex, ZoneIndex);

	if (typeof(ZoneEntry) == 'table') and (typeof(ZoneEntry.Dangerousness) == 'number') then
		return math.max(0.0, ZoneEntry.Dangerousness);
	end

	return 0.0;
end

local function ApplySkinVariation(Parts: { BasePart }, IsDangerous: boolean): (Color3)
	local HueDelta: number = Mathematics.RandomFloat(-EnemyConfig.ColorHueShift, EnemyConfig.ColorHueShift);
	local SatDelta: number = Mathematics.RandomFloat(-EnemyConfig.ColorSaturationShift, EnemyConfig.ColorSaturationShift);
	local ValDelta: number = Mathematics.RandomFloat(-EnemyConfig.ColorValueShift, EnemyConfig.ColorValueShift);

	local AccentColor: Color3 = IsDangerous and EnemyConfig.DangerousHighlightFill or Color3.fromRGB(255, 255, 255);

	for Index: number, Part in Parts do
		local H, S, V = Color3.toHSV(Part.Color);
		local NextColor: Color3;

		if IsDangerous then
			local Shifted = Color3.fromHSV(
				(H + HueDelta) % 1.0,
				math.clamp((S + 0.18), 0.0, 1.0),
				math.clamp((V * 0.85), 0.15, 1.0)
			);
			NextColor = Shifted:Lerp(EnemyConfig.DangerousHighlightFill, 0.35);
		else
			NextColor = Color3.fromHSV(
				(H + HueDelta) % 1.0,
				math.clamp((S + SatDelta), 0.0, 1.0),
				math.clamp((V + ValDelta), 0.05, 1.0)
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

	local RingPart = Cacher('Part', 'EnemyLandingRing', Workspace, {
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
	}) :: Part;

	TweenService:Create(
		RingPart,
		TweenInfo.new(IsDangerous and 0.45 or 0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size         = Vector3.new(0.05, EndDiameter, EndDiameter),
			Transparency = 1.0,
		}
	):Play();

	DebrisGobbler:AddItem(RingPart, 0.5);
end

local function PlaySinglePartDropAnimation(
	EnemyPart:      BasePart,
	GroundPos:      Vector3,
	TargetRotation: CFrame,
	FinalSize:      Vector3,
	Snapshots:      { PartStyleSnapshot },
	AccentColor:    Color3,
	IsDangerous:    boolean,
	EnemyJanitor:   any,
	OnLanded:       (() -> ())
): ()
	local DropDuration: number = Mathematics.RandomFloat(EnemyConfig.DropDurationMinSeconds, EnemyConfig.DropDurationMaxSeconds);
	local _, FinalHalfY, _ = SpatialCaster.GetPartWorldHalfExtents(TargetRotation, FinalSize);

	local StartSize: Vector3 = (FinalSize * 0.25);
	local LandingCenter: Vector3 = Vector3.new(GroundPos.X, (GroundPos.Y + FinalHalfY), GroundPos.Z);
	local SkyCenter: Vector3 = (LandingCenter + Vector3.new(0.0, EnemyConfig.DropHeight, 0.0));

	local TargetCFrame: CFrame = (CFrame.new(LandingCenter) * TargetRotation);
	local StartCFrame: CFrame = (CFrame.new(SkyCenter) * CFrame.Angles(0.0, math.rad(-140.0), 0.0) * TargetRotation);

	EnemyPart.Anchored = true;
	EnemyPart.Size = StartSize;
	EnemyPart.CFrame = StartCFrame;

	for _: number, Snapshot in Snapshots do
		Snapshot.Part.Transparency = 1.0;
	end

	local FallTween = TweenService:Create(
		EnemyPart,
		TweenInfo.new(DropDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{
			CFrame = TargetCFrame,
			Size   = FinalSize,
		}
	);
	EnemyJanitor:Add(FallTween, 'Cancel');

	for _: number, Snapshot in Snapshots do
		local FadeTween = TweenService:Create(
			Snapshot.Part,
			TweenInfo.new((DropDuration * 0.45), Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Transparency = Snapshot.Transparency }
		);
		EnemyJanitor:Add(FadeTween, 'Cancel');
		FadeTween:Play();
	end

	FallTween:Play();

	EnemyJanitor:Add(FallTween.Completed:Once(function(PlaybackState: Enum.PlaybackState): ()
		if (PlaybackState ~= Enum.PlaybackState.Completed) or not EnemyPart.Parent then return end

		local ExtX, _, ExtZ = SpatialCaster.GetPartWorldHalfExtents(TargetRotation, FinalSize);
		SpawnLandingRing(GroundPos, math.max(ExtX, ExtZ), AccentColor, IsDangerous);

		local SquashedSize: Vector3 = Vector3.new(
			(FinalSize.X * EnemyConfig.LandingSquashXZ),
			(FinalSize.Y * EnemyConfig.LandingSquashY),
			(FinalSize.Z * EnemyConfig.LandingSquashXZ)
		);
		local _, SquashedHalfY, _ = SpatialCaster.GetPartWorldHalfExtents(TargetRotation, SquashedSize);
		local SquashedCFrame: CFrame = (CFrame.new(GroundPos.X, (GroundPos.Y + SquashedHalfY), GroundPos.Z) * TargetRotation);

		local SquashTween = TweenService:Create(
			EnemyPart,
			TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size   = SquashedSize,
				CFrame = SquashedCFrame,
			}
		);
		EnemyJanitor:Add(SquashTween, 'Cancel');
		SquashTween:Play();

		EnemyJanitor:Add(SquashTween.Completed:Once(function(): ()
			if not EnemyPart.Parent then return end

			local ReboundTween = TweenService:Create(
				EnemyPart,
				TweenInfo.new(0.30, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{
					Size   = FinalSize,
					CFrame = TargetCFrame,
				}
			);
			EnemyJanitor:Add(ReboundTween, 'Cancel');
			ReboundTween:Play();

			EnemyJanitor:Add(ReboundTween.Completed:Once(function(): ()
				if not EnemyPart.Parent then return end

				EnemyPart.Size = FinalSize;
				EnemyPart.CFrame = TargetCFrame;
				OnLanded();
			end), 'Disconnect');
		end), 'Disconnect');
	end), 'Disconnect');
end

local function PlayModelDropAnimation(
	EnemyModel:   Model,
	Parts:        { BasePart },
	GroundPos:    Vector3,
	TargetPivot:  CFrame,
	FinalScale:   number,
	Snapshots:    { PartStyleSnapshot },
	AccentColor:  Color3,
	IsDangerous:  boolean,
	EnemyJanitor: any,
	OnLanded:     (() -> ())
): ()
	local DropDuration: number = Mathematics.RandomFloat(EnemyConfig.DropDurationMinSeconds, EnemyConfig.DropDurationMaxSeconds);
	local StartScale: number = math.max(0.05, (FinalScale * 0.25));
	local SkyPivot: CFrame = (CFrame.new(TargetPivot.Position + Vector3.new(0.0, EnemyConfig.DropHeight, 0.0)) * CFrame.Angles(0.0, math.rad(-140.0), 0.0) * TargetPivot.Rotation);

	EnemyModel:ScaleTo(StartScale);
	EnemyModel:PivotTo(SkyPivot);

	for _: number, Snapshot in Snapshots do
		Snapshot.Part.Transparency = 1.0;

		local FadeTween = TweenService:Create(
			Snapshot.Part,
			TweenInfo.new((DropDuration * 0.45), Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Transparency = Snapshot.Transparency }
		);
		EnemyJanitor:Add(FadeTween, 'Cancel');
		FadeTween:Play();
	end

	local StartClock: number = os.clock();
	local FallHandle: any;

	FallHandle = Pulse.Start({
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

				local BMin, BMax = SpatialCaster.GetAssemblyWorldBounds(Parts);
				local Radius: number = (math.max((BMax.X - BMin.X), (BMax.Z - BMin.Z)) * 0.5);
				SpawnLandingRing(GroundPos, Radius, AccentColor, IsDangerous);

				local BounceStart: number = os.clock();
				local BounceDuration: number = 0.26;
				local BounceHandle: any;

				BounceHandle = Pulse.Start({
					Method = function(): ()
						if not EnemyModel.Parent then
							BounceHandle:Stop();

							return;
						end

						local BounceAlpha: number = math.clamp(((os.clock() - BounceStart) / BounceDuration), 0.0, 1.0);
						local PulseFactor: number = (1.0 + (math.sin(BounceAlpha * math.pi) * 0.12));

						EnemyModel:ScaleTo(math.max(0.05, (FinalScale * PulseFactor)));
						EnemyModel:PivotTo(TargetPivot);

						local CurrentMin, _ = SpatialCaster.GetAssemblyWorldBounds(Parts);
						local FloorCorrectionY: number = (GroundPos.Y - CurrentMin.Y);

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
	RootPart:      BasePart,
	Parts:         { BasePart },
	GroundPos:     Vector3,
	TargetRootCF:  CFrame,
	FinalRootSize: Vector3,
	ChildOffsets:  { AssemblyChildOffset },
	Snapshots:     { PartStyleSnapshot },
	AccentColor:   Color3,
	IsDangerous:   boolean,
	EnemyJanitor:  any,
	OnLanded:      (() -> ())
): ()
	local DropDuration: number = Mathematics.RandomFloat(EnemyConfig.DropDurationMinSeconds, EnemyConfig.DropDurationMaxSeconds);
	local SkyRootCF: CFrame = (CFrame.new(TargetRootCF.Position + Vector3.new(0.0, EnemyConfig.DropHeight, 0.0)) * CFrame.Angles(0.0, math.rad(-140.0), 0.0) * TargetRootCF.Rotation);

	local function ApplyAssemblyTransform(RootCF: CFrame, UniformRatio: number): ()
		RootPart.Size = (FinalRootSize * UniformRatio);
		RootPart.CFrame = RootCF;

		for _: number, Child in ChildOffsets do
			local ScaledLocal: CFrame = (CFrame.new(Child.RelativeCFrame.Position * UniformRatio) * Child.RelativeCFrame.Rotation);
			Child.Part.Size = (Child.BaseSize * UniformRatio);
			Child.Part.CFrame = (RootCF * ScaledLocal);
		end
	end

	ApplyAssemblyTransform(SkyRootCF, 0.25);

	for _: number, Snapshot in Snapshots do
		Snapshot.Part.Transparency = 1.0;

		local FadeTween = TweenService:Create(
			Snapshot.Part,
			TweenInfo.new((DropDuration * 0.45), Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Transparency = Snapshot.Transparency }
		);
		EnemyJanitor:Add(FadeTween, 'Cancel');
		FadeTween:Play();
	end

	local StartClock: number = os.clock();
	local FallHandle: any;

	FallHandle = Pulse.Start({
		Method = function(): ()
			if not RootPart.Parent then
				FallHandle:Stop();

				return;
			end

			local RawAlpha: number = math.clamp(((os.clock() - StartClock) / DropDuration), 0.0, 1.0);
			local EaseAlpha: number = TweenService:GetValue(RawAlpha, Enum.EasingStyle.Quad, Enum.EasingDirection.In);
			local Ratio: number = (0.25 + (0.75 * RawAlpha));

			ApplyAssemblyTransform(SkyRootCF:Lerp(TargetRootCF, EaseAlpha), Ratio);

			if (RawAlpha >= 1.0) then
				FallHandle:Stop();
				ApplyAssemblyTransform(TargetRootCF, 1.0);

				local BMin, BMax = SpatialCaster.GetAssemblyWorldBounds(Parts);
				local Radius: number = (math.max((BMax.X - BMin.X), (BMax.Z - BMin.Z)) * 0.5);
				SpawnLandingRing(GroundPos, Radius, AccentColor, IsDangerous);

				local BounceStart: number = os.clock();
				local BounceDuration: number = 0.26;
				local BounceHandle: any;

				BounceHandle = Pulse.Start({
					Method = function(): ()
						if not RootPart.Parent then
							BounceHandle:Stop();

							return;
						end

						local BounceAlpha: number = math.clamp(((os.clock() - BounceStart) / BounceDuration), 0.0, 1.0);
						local PulseFactor: number = (1.0 + (math.sin(BounceAlpha * math.pi) * 0.12));

						ApplyAssemblyTransform(TargetRootCF, PulseFactor);

						local CurrentMin, _ = SpatialCaster.GetAssemblyWorldBounds(Parts);
						local FloorCorrectionY: number = (GroundPos.Y - CurrentMin.Y);

						if (math.abs(FloorCorrectionY) > 0.0005) then
							ApplyAssemblyTransform((TargetRootCF + Vector3.new(0.0, FloorCorrectionY, 0.0)), PulseFactor);
						end

						if (BounceAlpha >= 1.0) then
							BounceHandle:Stop();
							ApplyAssemblyTransform(TargetRootCF, 1.0);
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
		local ShrinkTween = TweenService:Create(
			Enemy,
			TweenInfo.new(DefeatDuration, Enum.EasingStyle.Back, Enum.EasingDirection.In),
			{
				Size         = Vector3.new(0.1, 0.1, 0.1),
				Transparency = 1.0,
			}
		);
		ShrinkTween:Play();
		ShrinkTween.Completed:Once(function(): ()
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
		TweenService:Create(
			Part,
			TweenInfo.new(DefeatDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{
				Size         = (Part.Size * 0.15),
				Transparency = 1.0,
			}
		):Play();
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

	local BaseName, MinHealth, MaxHealth, BaseReward = GetZoneStats(ZoneState);
	local DangerousChance: number = math.clamp(
		(EnemyConfig.DangerousBaseChance + (ZoneState.Dangerousness * EnemyConfig.DangerousZoneChanceScale)),
		0.0,
		0.75
	);
	local IsDangerous: boolean = Mathematics.Chance(DangerousChance);

	local RolledHealth: number = Mathematics.RandomInteger(MinHealth, MaxHealth);
	local FinalMaxHealth: number = IsDangerous
		and math.round(RolledHealth * EnemyConfig.DangerousHealthMultiplier)
		or RolledHealth;

	local HealthRatio: number = (MaxHealth > MinHealth)
		and ((RolledHealth - MinHealth) / (MaxHealth - MinHealth))
		or 0.5;
	local FinalReward: number = math.max(1, math.round(
		BaseReward * (0.75 + (HealthRatio * 0.75)) * (IsDangerous and EnemyConfig.DangerousRewardMultiplier or 1.0)
	));

	local ScaleMultiplier: number = Mathematics.RandomFloat(EnemyConfig.ScaleVariationMin, EnemyConfig.ScaleVariationMax);

	if IsDangerous then
		ScaleMultiplier *= EnemyConfig.DangerousScaleMultiplier;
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

		local OrigPivot: CFrame = ClonedEnemy:GetPivot();
		ClonedEnemy:PivotTo(CFrame.new(OrigPivot.Position) * YawCFrame * OrigPivot.Rotation);
	elseif ClonedEnemy:IsA('BasePart') then
		FinalRootSize = (ClonedEnemy.Size * ScaleMultiplier);
		TargetSingleRotation = (YawCFrame * ClonedEnemy.CFrame.Rotation);

		if (#Parts > 1) then
			local OrigRootCF: CFrame = ClonedEnemy.CFrame;

			for _: number, Part in Parts do
				if (Part == ClonedEnemy) then continue end

				local LocalCF: CFrame = OrigRootCF:ToObjectSpace(Part.CFrame);
				local ScaledLocal: CFrame = (CFrame.new(LocalCF.Position * ScaleMultiplier) * LocalCF.Rotation);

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

	local MeasuredMin, MeasuredMax = SpatialCaster.GetAssemblyWorldBounds(Parts);
	local EnemyHeight: number = math.max(0.1, (MeasuredMax.Y - MeasuredMin.Y));
	local SquashMargin: number = (#Parts == 1 and ClonedEnemy:IsA('BasePart')) and EnemyConfig.LandingSquashXZ or 1.12;
	local FootprintHalfX: number = (((MeasuredMax.X - MeasuredMin.X) * 0.5) * SquashMargin);
	local FootprintHalfZ: number = (((MeasuredMax.Z - MeasuredMin.Z) * 0.5) * SquashMargin);

	local ObstacleContainers: { Instance }? = ZoneState.BuildingsFolder and { ZoneState.BuildingsFolder } or nil;
	local GroundPosition: Vector3? = SpawnerEngine:PickGroundedPosition(
		ZoneState.RegionPart,
		FootprintHalfX,
		FootprintHalfZ,
		EnemyHeight,
		{
			RayParams                  = BuildGroundRaycastParams(ZoneState),
			ObstacleContainers         = ObstacleContainers,
			OccupiedPositions          = ZoneState.Pool.ActiveEntries,
			MinimumSpacing             = EnemyConfig.MinimumSpacing,
			MaximumAttempts            = math.max(EnemyConfig.MaximumSpawnAttempts, 24),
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
	local MeasuredCenterX: number = ((MeasuredMin.X + MeasuredMax.X) * 0.5);
	local MeasuredCenterZ: number = ((MeasuredMin.Z + MeasuredMax.Z) * 0.5);
	local GroundShift: Vector3 = Vector3.new(
		(ResolvedGround.X - MeasuredCenterX),
		(ResolvedGround.Y - MeasuredMin.Y),
		(ResolvedGround.Z - MeasuredCenterZ)
	);

	local DisplayName: string = IsDangerous
		and `{EnemyConfig.DangerousTitle} {BaseName}`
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

			Cacher('Highlight', 'DangerousHighlight', ClonedEnemy, {
				FillColor           = EnemyConfig.DangerousHighlightFill,
				FillTransparency    = 0.78,
				OutlineColor        = EnemyConfig.DangerousHighlightOutline,
				OutlineTransparency = 0.05,
				DepthMode           = Enum.HighlightDepthMode.Occluded,
			});
		end

		Cacher('PointLight', 'DangerousGlow', Parts[1], {
			Color      = EnemyConfig.DangerousHighlightFill,
			Brightness = 1.6,
			Range      = 12.0,
		});
	end

	ZoneState.SpawnSequence += 1;

	local EnemyID: string = `{ZoneState.ZoneKey} - {Typewriter.Pad(ZoneState.SpawnSequence, 3)}`;

	ClonedEnemy.Name = `{DisplayName} [{EnemyID}]`;
	ClonedEnemy:SetAttribute('EnemyID', EnemyID);
	ClonedEnemy:SetAttribute('RealmIndex', ZoneState.RealmIndex);
	ClonedEnemy:SetAttribute('WorldIndex', ZoneState.WorldIndex);
	ClonedEnemy:SetAttribute('ZoneIndex', ZoneState.ZoneIndex);
	ClonedEnemy:SetAttribute('ZoneKey', ZoneState.ZoneKey);
	ClonedEnemy:SetAttribute('DisplayName', DisplayName);
	ClonedEnemy:SetAttribute('Tier', IsDangerous and EnemyConfig.DangerousTitle or 'Normal');
	ClonedEnemy:SetAttribute('IsDangerous', IsDangerous);
	ClonedEnemy:SetAttribute('MaxHealth', FinalMaxHealth);
	ClonedEnemy:SetAttribute('Health', FinalMaxHealth);
	ClonedEnemy:SetAttribute('Reward', FinalReward);
	ClonedEnemy:SetAttribute('Spawning', true);

	local Humanoid = ClonedEnemy:FindFirstChildOfClass('Humanoid');

	if Humanoid then
		Humanoid.MaxHealth = FinalMaxHealth;
		Humanoid.Health = FinalMaxHealth;
	end

	ZoneState.Pool:RegisterEntry(ClonedEnemy, ResolvedGround);

	local EnemyJanitor = Janitor.New();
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

		EnemyJanitor:Destroy();
		ZoneState.Pool:UnregisterEntry(ClonedEnemy);
		ClonedEnemy:RemoveTag('Enemy');

		if WasDefeated then
			EnemySpawnerService.EnemyDefeated:Fire(ClonedEnemy, ZoneState.ZoneIndex, FinalReward, IsDangerous, ResolvedKiller);
			PlayDefeatEffect(ClonedEnemy, Parts);
		end

		local MinCount: number = math.max(1, tonumber(ZoneState.RegionPart:GetAttribute('MinimumEnemies')) or EnemyConfig.MinimumPerZone);
		local MaxCount: number = math.max(MinCount, tonumber(ZoneState.RegionPart:GetAttribute('MaximumEnemies')) or EnemyConfig.MaximumPerZone);
		ZoneState.Pool:ScheduleReplenish(MinCount, MaxCount);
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
			PlaySinglePartDropAnimation(ClonedEnemy, ResolvedGround, TargetSingleRotation, FinalRootSize, Snapshots, AccentColor, IsDangerous, EnemyJanitor, OnLanded);
		else
			local TargetRootCF: CFrame = (ClonedEnemy.CFrame + GroundShift);
			PlayMultiPartRootDropAnimation(ClonedEnemy, Parts, ResolvedGround, TargetRootCF, FinalRootSize, MultiPartChildOffsets, Snapshots, AccentColor, IsDangerous, EnemyJanitor, OnLanded);
		end
	else
		OnLanded();
	end

	return ClonedEnemy;
end

local function DiscoverZones(): ()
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

		local MinCount: number = math.max(1, tonumber(Descendant:GetAttribute('MinimumEnemies')) or EnemyConfig.MinimumPerZone);
		local MaxCount: number = math.max(MinCount, tonumber(Descendant:GetAttribute('MaximumEnemies')) or EnemyConfig.MaximumPerZone);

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
			SpawnSequence   = 0,
		};

		ZoneState.Pool = SpawnerEngine:CreateManagedPool({
			MinimumCount      = MinCount,
			MaximumCount      = MaxCount,
			ReplenishDelayMin = EnemyConfig.ReplenishDelayMinSeconds,
			ReplenishDelayMax = EnemyConfig.ReplenishDelayMaxSeconds,
			ShouldContinue    = function(): (boolean)
				return IsRunning and (ZoneState.ZoneFolder.Parent ~= nil);
			end,
			SpawnCallback     = function(): (Instance?)
				return SpawnEnemyInZone(ZoneState);
			end,
		});

		table.insert(ZoneStates, ZoneState);
	end
end



function EnemySpawnerService.Initialize(): ()
	ServiceJanitor = Janitor.New();
	SpawnerEngine = RegionSpawnerService.New(nil);
	EnemySpawnerService.EnemySpawned = Signal.New();
	EnemySpawnerService.EnemyDefeated = Signal.New();
	EnemySpawnerService.EnemyDamaged = Signal.New();

	ServiceJanitor:Add(SpawnerEngine, 'Destroy');
	ServiceJanitor:Add(EnemySpawnerService.EnemySpawned, 'Destroy');
	ServiceJanitor:Add(EnemySpawnerService.EnemyDefeated, 'Destroy');
	ServiceJanitor:Add(EnemySpawnerService.EnemyDamaged, 'Destroy');

	EnsureEnemyCollisionGroup();
	DiscoverZones();
end

function EnemySpawnerService.Start(): ()
	if IsRunning then return end

	IsRunning = true;

	for _: number, ZoneState in ZoneStates do
		task.spawn(function(): ()
			for _: number = 1, ZoneState.Pool.TargetCount do
				if not IsRunning then break end

				SpawnEnemyInZone(ZoneState);
				task.wait(EnemyConfig.InitialSpawnStaggerSeconds);
			end
		end);
	end

	Logger.Print(`Spawned enemies across {#ZoneStates} zone(s).`, 'EnemySpawnerService');
end

function EnemySpawnerService.DamageEnemy(Enemy: Instance, Amount: number, Attacker: Player?): (boolean, number)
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
end

function EnemySpawnerService.KillEnemy(Enemy: Instance, Attacker: Player?): ()
	local CurrentHealth: number = tonumber(Enemy:GetAttribute('Health')) or 1.0;
	EnemySpawnerService.DamageEnemy(Enemy, math.max(CurrentHealth, 1.0), Attacker);
end

function EnemySpawnerService.Shutdown(): ()
	if not IsRunning then return end

	IsRunning = false;
	table.clear(LastAttackerByEnemy);
	table.clear(ZoneStates);
	ActiveDangerousHighlights = 0;

	if ServiceJanitor then
		ServiceJanitor:Destroy();
		ServiceJanitor = nil;
	end

	SpawnerEngine = nil;
end



return EnemySpawnerService;
