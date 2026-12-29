--!strict

---> Seeded procedural obby generator with 3D bounding-box and drop-skip corridor checks, Cacher part construction, and Observer-managed checkpoint respawns.

local ObbyMapGenerator = { };
ObbyMapGenerator.__index = ObbyMapGenerator;



export type AxisName = 'X' | 'Z';

export type BoundingRecord = {
	Minimum: Vector3,
	Maximum: Vector3,
	Stage:   number,
};

export type ObbyConfiguration = {
	Seed:                 number?,
	StageCount:           number?,
	PlatformsPerStage:    number?,
	OriginCFrame:         CFrame?,
	StepDistanceMinimum:  number?,
	StepDistanceMaximum:  number?,
	StepElevationMinimum: number?,
	StepElevationMaximum: number?,
	DropSkipClearanceY:   number?,
	MaximumStageRetries:  number?,
	PlatformSize:         Vector3?,
	ParentFolder:         Instance?,
	ResetCooldown:        number?,
};

export type ObbyGeneratorObject = {
	Seed:                   number,
	Generate:               ((self: ObbyGeneratorObject, SeedOverride: number?) -> (Folder)),
	GenerateAsynchronously: ((self: ObbyGeneratorObject, SeedOverride: number?) -> (any)),
	Reset:                  ((self: ObbyGeneratorObject, RequestingPlayer: Player?, SeedOverride: number?) -> (boolean, Folder?)),
	ResetAsynchronously:    ((self: ObbyGeneratorObject, RequestingPlayer: Player?, SeedOverride: number?) -> (any)),
	GetCheckpoints:         ((self: ObbyGeneratorObject) -> ({ BasePart })),
	Destroy:                ((self: ObbyGeneratorObject) -> ()),
};

type PlatformPlacement = {
	Size:  Vector3,
	Frame: CFrame,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Dimensions = Library.Module.Dimensions;
local Janitor = Library.Module.Janitor;
local Observer = Library.Module.Observer;
local Spawner = Library.Module.Spawner;
local Mathematics = Library.Module.Mathematics;
local Debouncer = Library.Module.Debouncer;
local Cacher = Library.Module.Cacher;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local Players = Services.Players;
local Workspace = Services.Workspace;

local ContraryAxes: { [AxisName]: AxisName } = {
	X = 'Z',
	Z = 'X',
};

local StageModes: { string } = {
	'StraightPath',
	'AltitudeSquares',
	'MultiPlatform',
};



local function GetAxisComponent(Vector: Vector3, Axis: AxisName): (number)
	if (Axis == 'X') then
		return Vector.X;
	end

	return Vector.Z;
end

local function ComputeRotatedBoundingBox(Frame: CFrame, PartSize: Vector3, Padding: number): (Vector3, Vector3)
	local HalfSize: Vector3 = (PartSize * 0.5);
	local _, _, _, RightX, UpX, LookX, RightY, UpY, LookY, RightZ, UpZ, LookZ = Frame:GetComponents();

	local ExtentX: number = ((math.abs(RightX) * HalfSize.X) + (math.abs(UpX) * HalfSize.Y) + (math.abs(LookX) * HalfSize.Z) + Padding);
	local ExtentY: number = ((math.abs(RightY) * HalfSize.X) + (math.abs(UpY) * HalfSize.Y) + (math.abs(LookY) * HalfSize.Z) + Padding);
	local ExtentZ: number = ((math.abs(RightZ) * HalfSize.X) + (math.abs(UpZ) * HalfSize.Y) + (math.abs(LookZ) * HalfSize.Z) + Padding);

	local Center: Vector3 = Frame.Position;
	local Extents: Vector3 = Vector3.new(ExtentX, ExtentY, ExtentZ);

	return (Center - Extents), (Center + Extents);
end

local function IntervalsOverlap(MinimumA: number, MaximumA: number, MinimumB: number, MaximumB: number): (boolean)
	return (MinimumA <= MaximumB) and (MaximumA >= MinimumB);
end

local function CheckPlacementSafe(
	Occupied:           { BoundingRecord },
	StageOccupied:      { BoundingRecord },
	CandidateMinimum:   Vector3,
	CandidateMaximum:   Vector3,
	CurrentStage:       number,
	DropSkipClearanceY: number
): (boolean)
	for _: number, Existing in Occupied do
		local OverlapsHorizontal: boolean = IntervalsOverlap(CandidateMinimum.X, CandidateMaximum.X, Existing.Minimum.X, Existing.Maximum.X)
			and IntervalsOverlap(CandidateMinimum.Z, CandidateMaximum.Z, Existing.Minimum.Z, Existing.Maximum.Z);

		if not OverlapsHorizontal then continue end

		if (Existing.Stage < CurrentStage) and IntervalsOverlap(CandidateMinimum.Y, CandidateMaximum.Y, Existing.Minimum.Y, Existing.Maximum.Y) then
			return false;
		end

		if ((CurrentStage - Existing.Stage) >= 2) and (CandidateMaximum.Y <= (Existing.Maximum.Y + DropSkipClearanceY)) then
			return false;
		end
	end

	for _: number, StageExisting in StageOccupied do
		local OverlapsStage: boolean = IntervalsOverlap(CandidateMinimum.X, CandidateMaximum.X, StageExisting.Minimum.X, StageExisting.Maximum.X)
			and IntervalsOverlap(CandidateMinimum.Y, CandidateMaximum.Y, StageExisting.Minimum.Y, StageExisting.Maximum.Y)
			and IntervalsOverlap(CandidateMinimum.Z, CandidateMaximum.Z, StageExisting.Minimum.Z, StageExisting.Maximum.Z);

		if OverlapsStage then
			return false;
		end
	end

	return true;
end

local function BuildAxisTranslation(
	Axis:           AxisName,
	AxisPositive:   boolean,
	PreviousSize:   Vector3,
	NextSize:       Vector3,
	ForwardGap:     number,
	VerticalOffset: number,
	LateralOffset:  number
): (Vector3)
	local DirectionSign: number = AxisPositive and 1.0 or -1.0;
	local HalfSum: number = ((GetAxisComponent(PreviousSize, Axis) + GetAxisComponent(NextSize, Axis)) * 0.5);
	local ForwardDelta: number = ((HalfSum + ForwardGap) * DirectionSign);

	if (Axis == 'X') then
		return Vector3.new(ForwardDelta, VerticalOffset, LateralOffset);
	end

	return Vector3.new(LateralOffset, VerticalOffset, ForwardDelta);
end

local function SpawnPlatformPart(
	Name:           string,
	Size:           Vector3,
	TargetCFrame:   CFrame,
	Material:       Enum.Material,
	Color:          Color3,
	ParentInstance: Instance,
	Attributes:     { [string]: any }?,
	Tags:           { string }?
): (Part)
	return Cacher('Part', Name, ParentInstance, {
		Size          = Size,
		CFrame        = TargetCFrame,
		Anchored      = true,
		Material      = Material,
		Color         = Color,
		TopSurface    = Enum.SurfaceType.Smooth,
		BottomSurface = Enum.SurfaceType.Smooth,
		Attributes    = Attributes,
		Tags          = Tags,
	}) :: Part;
end



function ObbyMapGenerator.New(Configuration: ObbyConfiguration?): (ObbyGeneratorObject)
	local ResolvedConfiguration: ObbyConfiguration = Configuration or { };

	Ensurer.Rules({
		{ ResolvedConfiguration.Seed, 'number?' },
		{ ResolvedConfiguration.StageCount, 'number?' },
		{ ResolvedConfiguration.PlatformsPerStage, 'number?' },
		{ ResolvedConfiguration.ResetCooldown, 'number?' },
	});

	local InitialSeed: number = ResolvedConfiguration.Seed or Mathematics.RandomInteger(1, 999999);
	local MapJanitor = Janitor.New();
	local RespawnPoints: { [number]: Vector3 } = { };

	local StopObservingPlayers = Observer.ObservePlayer(function(TargetPlayer: Player): (() -> ())
		local UserIdentifier: number = TargetPlayer.UserId;

		return function(): ()
			RespawnPoints[UserIdentifier] = nil;
		end;
	end);

	local StopObservingCharacters = Observer.ObserveCharacter(function(TargetPlayer: Player, Character: Model): ()
		local SavedPosition: Vector3? = RespawnPoints[TargetPlayer.UserId];

		if SavedPosition then
			local HumanoidRootPart = Character:WaitForChild('HumanoidRootPart', 5.0);

			if HumanoidRootPart and HumanoidRootPart:IsA('BasePart') then
				HumanoidRootPart.CFrame = CFrame.new(SavedPosition);
			end
		end
	end);

	MapJanitor:Add(StopObservingPlayers, true);
	MapJanitor:Add(StopObservingCharacters, true);

	local InstanceObject = {
		Seed           = InitialSeed,
		_Configuration = ResolvedConfiguration,
		_Janitor       = MapJanitor,
		_StageJanitor  = Janitor.New(),
		_Checkpoints   = { },
		_RespawnPoints = RespawnPoints,
		_ResetDebounce = Debouncer.New(),
		_Destroyed     = false,
	};

	setmetatable(InstanceObject, ObbyMapGenerator);

	return (InstanceObject :: any) :: ObbyGeneratorObject;
end

function ObbyMapGenerator:Generate(SeedOverride: number?): (Folder)
	Ensurer.Assert(not self._Destroyed, 'Cannot generate obby map on a destroyed ObbyMapGenerator.');

	local StageJanitor = self._StageJanitor;
	StageJanitor:Cleanup();
	table.clear(self._Checkpoints);
	table.clear(self._RespawnPoints);

	local ActiveSeed: number = SeedOverride or self.Seed;
	self.Seed = ActiveSeed;

	local RandomGenerator = Mathematics.CreateSeeded(ActiveSeed);
	local Configuration: ObbyConfiguration = self._Configuration;

	local StageCount: number = Configuration.StageCount or RandomGenerator:NextInteger(7, 11);
	local ParentFolder: Instance = Configuration.ParentFolder or Workspace;
	local OriginCFrame: CFrame = Configuration.OriginCFrame or CFrame.new(0.0, 20.0, 0.0);
	local JumpMinimum: number = Configuration.StepDistanceMinimum or 2.5;
	local JumpMaximum: number = Configuration.StepDistanceMaximum or 6.5;
	local ElevationMinimum: number = Configuration.StepElevationMinimum or -1.5;
	local ElevationMaximum: number = Configuration.StepElevationMaximum or 2.0;
	local DropClearanceY: number = Configuration.DropSkipClearanceY or 12.0;
	local MaximumRetries: number = Configuration.MaximumStageRetries or 16;
	local CheckpointSize: Vector3 = Configuration.PlatformSize or Vector3.new(14.0, 1.0, 14.0);

	local MapFolder = Cacher('Folder', `ObbyMap_{ActiveSeed}`, ParentFolder) :: Folder;
	StageJanitor:Add(MapFolder, 'Destroy');

	SpawnPlatformPart(
		'SpawnPlatform',
		CheckpointSize,
		OriginCFrame,
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(40, 48, 72),
		MapFolder,
		nil,
		nil
	);

	local OccupiedBounds: { BoundingRecord } = { };
	local SpawnMinimum, SpawnMaximum = ComputeRotatedBoundingBox(OriginCFrame, CheckpointSize, 2.0);
	table.insert(OccupiedBounds, { Minimum = SpawnMinimum, Maximum = SpawnMaximum, Stage = 0 });

	local AnchorFrame: CFrame = OriginCFrame;
	local AnchorSize: Vector3 = CheckpointSize;
	local PreviousAxis: AxisName? = nil;
	local PreviousPositive: boolean = true;

	for StageIndex: number = 1, StageCount do
		local StageMode: string = RandomGenerator:Pick(StageModes);
		local StagePlaced: boolean = false;

		for _: number = 1, MaximumRetries do
			local CandidateAxis: AxisName = RandomGenerator:Pick(Dimensions.HorizontalAxes);
			local CandidatePositive: boolean = RandomGenerator:NextBoolean();

			if (PreviousAxis == CandidateAxis) and (PreviousPositive ~= CandidatePositive) then
				CandidatePositive = PreviousPositive;
			end

			local CandidateRecords: { PlatformPlacement } = { };
			local StageOccupied: { BoundingRecord } = { };
			local CursorFrame: CFrame = AnchorFrame;
			local CursorSize: Vector3 = AnchorSize;
			local ValidStage: boolean = true;

			local PlatformCount: number = Configuration.PlatformsPerStage or RandomGenerator:NextInteger(3, 6);

			if (StageMode == 'StraightPath') then
				for _: number = 1, PlatformCount do
					local NextSize: Vector3 = Vector3.new(
						RandomGenerator:NextNumber(4.0, 9.0),
						RandomGenerator:NextNumber(0.8, 2.0),
						RandomGenerator:NextNumber(4.0, 9.0)
					);
					local Translation: Vector3 = BuildAxisTranslation(
						CandidateAxis,
						CandidatePositive,
						CursorSize,
						NextSize,
						RandomGenerator:NextNumber(JumpMinimum, JumpMaximum),
						RandomGenerator:NextNumber(ElevationMinimum, ElevationMaximum),
						0.0
					);
					local NextFrame: CFrame = CFrame.new(CursorFrame.Position + Translation);
					local BoundingMinimum, BoundingMaximum = ComputeRotatedBoundingBox(NextFrame, NextSize, 1.5);

					if not CheckPlacementSafe(OccupiedBounds, StageOccupied, BoundingMinimum, BoundingMaximum, StageIndex, DropClearanceY) then
						ValidStage = false;

						break;
					end

					table.insert(CandidateRecords, { Size = NextSize, Frame = NextFrame });
					table.insert(StageOccupied, { Minimum = BoundingMinimum, Maximum = BoundingMaximum, Stage = StageIndex });

					CursorFrame = NextFrame;
					CursorSize = NextSize;
				end
			elseif (StageMode == 'AltitudeSquares') then
				local GoesDown: boolean = RandomGenerator:NextBoolean();
				local ContraryAxis: AxisName = ContraryAxes[CandidateAxis];

				for PlatformIndex: number = 1, PlatformCount do
					local SideSign: number = ((PlatformIndex % 2) == 0) and 1.0 or -1.0;
					local CubeEdge: number = RandomGenerator:NextNumber(4.0, 6.5);
					local NextSize: Vector3 = Vector3.new(CubeEdge, CubeEdge, CubeEdge);

					local StepY: number = (RandomGenerator:NextNumber(1.5, 4.0) * (GoesDown and -1.0 or 1.0));
					local Translation: Vector3 = BuildAxisTranslation(
						CandidateAxis,
						CandidatePositive,
						CursorSize,
						NextSize,
						RandomGenerator:NextNumber(JumpMinimum, JumpMaximum),
						StepY,
						(SideSign * 4.0)
					);

					local TiltAngle: number = math.rad(RandomGenerator:NextNumber(10.0, 28.0) * SideSign);
					local NextAngles: CFrame = (ContraryAxis == 'X')
						and CFrame.Angles(TiltAngle, math.rad(SideSign * 15.0), 0.0)
						or CFrame.Angles(0.0, math.rad(SideSign * 15.0), TiltAngle);
					local NextFrame: CFrame = (CFrame.new(CursorFrame.Position + Translation) * NextAngles);
					local BoundingMinimum, BoundingMaximum = ComputeRotatedBoundingBox(NextFrame, NextSize, 1.5);

					if not CheckPlacementSafe(OccupiedBounds, StageOccupied, BoundingMinimum, BoundingMaximum, StageIndex, DropClearanceY) then
						ValidStage = false;

						break;
					end

					table.insert(CandidateRecords, { Size = NextSize, Frame = NextFrame });
					table.insert(StageOccupied, { Minimum = BoundingMinimum, Maximum = BoundingMaximum, Stage = StageIndex });

					CursorFrame = NextFrame;
					CursorSize = NextSize;
				end
			else
				local BeamLength: number = RandomGenerator:NextNumber(10.0, 18.0);
				local BeamWidth: number = RandomGenerator:NextNumber(5.0, 9.0);
				local ContraryAxis: AxisName = ContraryAxes[CandidateAxis];
				local NextSize: Vector3 = Vector3.new(
					(CandidateAxis == 'X') and BeamLength or BeamWidth,
					1.0,
					(CandidateAxis == 'Z') and BeamLength or BeamWidth
				);

				local StepCount: number = math.max(2, math.floor(PlatformCount * 0.5));

				for StepIndex: number = 1, StepCount do
					local Translation: Vector3 = BuildAxisTranslation(
						CandidateAxis,
						CandidatePositive,
						CursorSize,
						NextSize,
						RandomGenerator:NextNumber(JumpMinimum, JumpMaximum),
						RandomGenerator:NextNumber(1.0, 3.0),
						0.0
					);
					local SlopeSign: number = ((StepIndex % 2) == 0) and 1.0 or -1.0;
					local SlopeRadians: number = math.rad(12.0 * SlopeSign);
					local BeamAngles: CFrame = (ContraryAxis == 'X')
						and CFrame.Angles(SlopeRadians, 0.0, 0.0)
						or CFrame.Angles(0.0, 0.0, SlopeRadians);
					local NextFrame: CFrame = (CFrame.new(CursorFrame.Position + Translation) * BeamAngles);
					local BoundingMinimum, BoundingMaximum = ComputeRotatedBoundingBox(NextFrame, NextSize, 1.5);

					if not CheckPlacementSafe(OccupiedBounds, StageOccupied, BoundingMinimum, BoundingMaximum, StageIndex, DropClearanceY) then
						ValidStage = false;

						break;
					end

					table.insert(CandidateRecords, { Size = NextSize, Frame = NextFrame });
					table.insert(StageOccupied, { Minimum = BoundingMinimum, Maximum = BoundingMaximum, Stage = StageIndex });

					CursorFrame = NextFrame;
					CursorSize = NextSize;
				end
			end

			if ValidStage then
				local CheckpointTranslation: Vector3 = BuildAxisTranslation(
					CandidateAxis,
					CandidatePositive,
					CursorSize,
					CheckpointSize,
					JumpMinimum,
					0.5,
					0.0
				);
				local CheckpointFrame: CFrame = CFrame.new(CursorFrame.Position + CheckpointTranslation);
				local CheckpointMinimum, CheckpointMaximum = ComputeRotatedBoundingBox(CheckpointFrame, CheckpointSize, 2.0);

				if CheckPlacementSafe(OccupiedBounds, StageOccupied, CheckpointMinimum, CheckpointMaximum, StageIndex, DropClearanceY) then
					local StageFolder = Cacher('Folder', `Stage_{StageIndex}`, MapFolder, {
						Attributes = {
							Stage            = StageIndex,
							TypeOfStage      = StageMode,
							PathGoingTo      = CandidateAxis,
							PathAxisPositive = CandidatePositive,
						},
					}) :: Folder;

					for PlatformIndex: number, Record in CandidateRecords do
						SpawnPlatformPart(
							`Platform_{PlatformIndex}`,
							Record.Size,
							Record.Frame,
							Enum.Material.SmoothPlastic,
							Color3.fromHSV(((StageIndex * 0.085) % 1.0), 0.55, 0.85),
							StageFolder,
							nil,
							nil
						);
					end

					local CheckpointPart = SpawnPlatformPart(
						'Checkpoint',
						CheckpointSize,
						CheckpointFrame,
						Enum.Material.Neon,
						Color3.fromRGB(52, 211, 153),
						StageFolder,
						{ Stage = StageIndex },
						{ 'Checkpoint' }
					);

					table.insert(self._Checkpoints, CheckpointPart);

					StageJanitor:Add(CheckpointPart.Touched:Connect(function(HitPart: BasePart): ()
						local HitCharacter = HitPart.Parent;

						if not HitCharacter or not HitCharacter:IsA('Model') then return end

						local Humanoid = HitCharacter:FindFirstChildOfClass('Humanoid');

						if not Humanoid or (Humanoid.Health <= 0.0) then return end

						local TouchedPlayer = Players:GetPlayerFromCharacter(HitCharacter);

						if TouchedPlayer then
							self._RespawnPoints[TouchedPlayer.UserId] = (CheckpointPart.Position + Vector3.new(0.0, 4.0, 0.0));
						end
					end), 'Disconnect');

					for _: number, BoxRecord in StageOccupied do
						table.insert(OccupiedBounds, BoxRecord);
					end

					table.insert(OccupiedBounds, { Minimum = CheckpointMinimum, Maximum = CheckpointMaximum, Stage = StageIndex });

					AnchorFrame = CheckpointFrame;
					AnchorSize = CheckpointSize;
					PreviousAxis = CandidateAxis;
					PreviousPositive = CandidatePositive;
					StagePlaced = true;

					break;
				end
			end
		end

		if not StagePlaced then
			Logger.Warn(`Terminated early at stage {StageIndex} due to spatial clearance constraints.`, 'ObbyMapGenerator');

			break;
		end
	end

	return MapFolder;
end

function ObbyMapGenerator:GenerateAsynchronously(SeedOverride: number?): (any)
	return Spawner.Run(function(): (Folder)
		return self:Generate(SeedOverride);
	end);
end

function ObbyMapGenerator:Reset(RequestingPlayer: Player?, SeedOverride: number?): (boolean, Folder?)
	if self._Destroyed then
		return false, nil;
	end

	local Cooldown: number = self._Configuration.ResetCooldown or 1.5;
	local DebounceKey: string = RequestingPlayer and tostring(RequestingPlayer.UserId) or 'ServerReset';

	if self._ResetDebounce:Check(DebounceKey, Cooldown) then
		return false, nil;
	end

	local NewSeed: number = SeedOverride or Mathematics.RandomInteger(1, 999999);
	local GeneratedFolder = self:Generate(NewSeed);

	return true, GeneratedFolder;
end

function ObbyMapGenerator:ResetAsynchronously(RequestingPlayer: Player?, SeedOverride: number?): (any)
	return Spawner.Run(function(): (Folder)
		local DidReset: boolean, FolderInstance: Folder? = self:Reset(RequestingPlayer, SeedOverride);

		if not DidReset or not FolderInstance then
			error('[ObbyMapGenerator] Reset rejected (cooldown active or generator destroyed).');
		end

		return FolderInstance;
	end);
end

function ObbyMapGenerator:GetCheckpoints(): ({ BasePart })
	return table.clone(self._Checkpoints);
end

function ObbyMapGenerator:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self._StageJanitor:Destroy();
	self._Janitor:Destroy();
	table.clear(self._Checkpoints);
	table.clear(self._RespawnPoints);
end



return ObbyMapGenerator;