--!strict

---> Seeded procedural obby generator with 3D AABB + vertical drop-skip corridor checks, fixed CFrame.Angles orientation, and lifecycle-managed checkpoint binding.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local ConstantsFolder: Instance = SharedFolder:FindFirstChild('Constants') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local MathFolder: Instance = UtilityFolder:FindFirstChild('Math') :: Instance;
local InstancesFolder: Instance = UtilityFolder:FindFirstChild('Instances') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Types = require(SharedFolder:FindFirstChild('Types') :: ModuleScript);
local Dimensions = require(ConstantsFolder:FindFirstChild('Dimensions') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Randomizer = require(MathFolder:FindFirstChild('Randomizer') :: ModuleScript);
local Debouncer = require(InstancesFolder:FindFirstChild('Debouncer') :: ModuleScript);



local P: Players = (Services.P);
local WS: Workspace = (Services.WS);

export type AxisName = 'X' | 'Z';

export type BoundingRecord = {
	Min:   Vector3,
	Max:   Vector3,
	Stage: number,
};

export type ObbyGeneratorObject = {
	Seed:        number,
	Generate:    ((self: ObbyGeneratorObject, SeedOverride: number?) -> (Folder)),
	Reset:       ((self: ObbyGeneratorObject, RequestingPlayer: Player?, SeedOverride: number?) -> (boolean, Folder?)),
	GetCheckpoints: ((self: ObbyGeneratorObject) -> ({ [number?]: BasePart })),
	Destroy:     ((self: ObbyGeneratorObject) -> ()),
};

local ContraryAxes: { [AxisName]: AxisName } = {
	X = 'Z',
	Z = 'X',
};

local ObbyMapGenerator: { [string?]: any } = { };
ObbyMapGenerator.__index = ObbyMapGenerator;



local function ComputeRotatedAABB(Frame: CFrame, PartSize: Vector3, Padding: number): (Vector3, Vector3)
	local Half: Vector3 = (PartSize * 0.5);
	local RightX: number, UpX: number, LookX: number, RightY: number, UpY: number, LookY: number, RightZ: number, UpZ: number, LookZ: number;
	local _: number;

	_, _, _, RightX, UpX, LookX, RightY, UpY, LookY, RightZ, UpZ, LookZ = Frame:GetComponents();

	local ExtentX: number = ((math.abs(RightX) * (Half.X)) + (math.abs(UpX) * (Half.Y)) + (math.abs(LookX) * (Half.Z)) + Padding);
	local ExtentY: number = ((math.abs(RightY) * (Half.X)) + (math.abs(UpY) * (Half.Y)) + (math.abs(LookY) * (Half.Z)) + Padding);
	local ExtentZ: number = ((math.abs(RightZ) * (Half.X)) + (math.abs(UpZ) * (Half.Y)) + (math.abs(LookZ) * (Half.Z)) + Padding);

	local Center: Vector3 = (Frame.Position);
	local Extents: Vector3 = Vector3.new(ExtentX, ExtentY, ExtentZ);

	return (Center - Extents), (Center + Extents);
end

local function IntervalsOverlap(MinA: number, MaxA: number, MinB: number, MaxB: number): (boolean)
	return ((MinA <= MaxB) and (MaxA >= MinB));
end

local function CheckPlacementSafe(
	Occupied:           { [number?]: BoundingRecord },
	CandidateMin:       Vector3,
	CandidateMax:       Vector3,
	CurrentStage:       number,
	DropSkipClearanceY: number
): (boolean)
	for _: number, Existing: BoundingRecord? in Occupied do
		if not Existing then continue end

		local OverlapsXZ: boolean = (
			IntervalsOverlap((CandidateMin.X), (CandidateMax.X), (Existing.Min.X), (Existing.Max.X))
			and IntervalsOverlap((CandidateMin.Z), (CandidateMax.Z), (Existing.Min.Z), (Existing.Max.Z))
		);

		if not OverlapsXZ then continue end

		---> Direct 3D collision against earlier stages.
		if ((Existing.Stage < CurrentStage) and IntervalsOverlap((CandidateMin.Y), (CandidateMax.Y), (Existing.Min.Y), (Existing.Max.Y))) then
			return false;
		end

		---> Prevent generating underneath an earlier stage's drop corridor where players could skip stages by falling.
		if (((CurrentStage - (Existing.Stage)) >= 2) and ((CandidateMax.Y) <= ((Existing.Min.Y) - DropSkipClearanceY))) then
			return false;
		end

		if (((CurrentStage - (Existing.Stage)) >= 2) and ((Existing.Min.Y) >= (CandidateMax.Y))) then
			return false;
		end
	end

	return true;
end

local function BuildAxisTranslation(
	Axis:             AxisName,
	AxisPositive:     boolean,
	PreviousSize:     Vector3,
	NextSize:         Vector3,
	ForwardGap:       number,
	VerticalOffset:   number,
	LateralOffset:    number
): (Vector3)
	local ContrAxis: AxisName = ContraryAxes[Axis];
	local DirectionSign: number = AxisPositive and 1.0 or -1.0;

	local HalfSum: number = (((PreviousSize[Axis :: any] :: number) + (NextSize[Axis :: any] :: number)) * 0.5);
	local Coordinates: { [string?]: number } = {
		Y = VerticalOffset,
	};

	Coordinates[Axis] = ((HalfSum + ForwardGap) * DirectionSign);
	Coordinates[ContrAxis] = LateralOffset;

	return Vector3.new(Coordinates['X'], Coordinates['Y'], Coordinates['Z']);
end

local function SpawnPart(Name: string, Size: Vector3, TargetCFrame: CFrame, Material: Enum.Material, Color: Color3, ParentInstance: Instance): (Part)
	local NewPart: Part = Instance.new('Part');
	NewPart.Name = Name;
	NewPart.Size = Size;
	NewPart.CFrame = TargetCFrame;
	NewPart.Anchored = true;
	NewPart.Material = Material;
	NewPart.Color = Color;
	NewPart.TopSurface = (Enum.SurfaceType.Smooth);
	NewPart.BottomSurface = (Enum.SurfaceType.Smooth);
	NewPart.Parent = ParentInstance;

	return NewPart;
end



function ObbyMapGenerator.new(Config: Types.ObbyConfig?): (ObbyGeneratorObject)
	local ResolvedConfig: Types.ObbyConfig = Config or { };
	local InitialSeed: number = (ResolvedConfig.Seed) or math.random(1, 999999);

	local MapJanitor: Janitor.JanitorObject = Janitor.new();
	local RespawnPoints: { [number]: Vector3 } = { };

	local PlayerAddedConnection: RBXScriptConnection = P.PlayerAdded:Connect(function(AddedPlayer: Player): ()
		local CharacterConn: RBXScriptConnection = AddedPlayer.CharacterAdded:Connect(function(Character: Model): ()
			local SavedPosition: Vector3? = RespawnPoints[AddedPlayer.UserId];

			if SavedPosition then
				local HRP: Instance? = Character:WaitForChild('HumanoidRootPart', 5.0);

				if (HRP and HRP:IsA('BasePart')) then
					HRP.CFrame = CFrame.new(SavedPosition);
				end
			end
		end);

		MapJanitor:Add(CharacterConn, 'Disconnect');
	end);

	MapJanitor:Add(PlayerAddedConnection, 'Disconnect');

	local InstanceObject: { [string?]: any } = {
		Seed           = InitialSeed,
		_Config        = ResolvedConfig,
		_Janitor       = MapJanitor,
		_StageJanitor  = Janitor.new(),
		_Checkpoints   = { },
		_RespawnPoints = RespawnPoints,
		_ResetDebounce = Debouncer.new(),
		_Destroyed     = false,
	};

	setmetatable(InstanceObject, ObbyMapGenerator);

	return (InstanceObject :: any) :: ObbyGeneratorObject;
end

function ObbyMapGenerator:Generate(SeedOverride: number?): (Folder)
	local StageJanitor: Janitor.JanitorObject = (self._StageJanitor);
	StageJanitor:Cleanup();
	table.clear(self._Checkpoints);
	table.clear(self._RespawnPoints);

	local ActiveSeed: number = SeedOverride or (self.Seed);
	self.Seed = ActiveSeed;

	local RNG: Randomizer.SeededRandomizer = Randomizer.CreateSeeded(ActiveSeed);
	local Config: Types.ObbyConfig = (self._Config);

	local StageCount: number = (Config.StageCount) or RNG:NextInteger(7, 11);
	local ParentFolder: Instance = (Config.ParentFolder) or WS;
	local OriginFrame: CFrame = (Config.OriginCFrame) or CFrame.new(0.0, 20.0, 0.0);
	local JumpMin: number = (Config.StepDistanceMin) or 2.5;
	local JumpMax: number = (Config.StepDistanceMax) or 6.5;
	local DropClearanceY: number = (Config.DropSkipClearanceY) or 12.0;
	local MaxRetries: number = (Config.MaxStageRetries) or 16;
	local CheckpointSize: Vector3 = (Config.PlatformSize) or Vector3.new(14.0, 1.0, 14.0);

	local MapFolder: Folder = Instance.new('Folder');
	MapFolder.Name = `ObbyMap_{ActiveSeed}`;
	MapFolder.Parent = ParentFolder;
	StageJanitor:Add(MapFolder, 'Destroy');

	local SpawnPartInstance: Part = SpawnPart(
		'SpawnPlatform',
		CheckpointSize,
		OriginFrame,
		(Enum.Material.SmoothPlastic),
		Color3.fromRGB(40, 48, 72),
		MapFolder
	);

	local OccupiedBounds: { [number?]: BoundingRecord } = { };
	local SpawnMin: Vector3, SpawnMax: Vector3 = ComputeRotatedAABB(OriginFrame, CheckpointSize, 2.0);
	table.insert(OccupiedBounds, { Min = SpawnMin, Max = SpawnMax, Stage = 0 });

	local AnchorFrame: CFrame = OriginFrame;
	local AnchorSize: Vector3 = CheckpointSize;
	local PreviousAxis: AxisName? = nil;
	local PreviousPositive: boolean = true;

	local StageModes: { [number?]: string } = { 'StraightPath', 'AltitudeSquares', 'MultiPlatform' };

	for StageIndex: number = 1, StageCount do
		local StageMode: string = RNG:Pick(StageModes);
		local StagePlaced: boolean = false;

		for _: number = 1, MaxRetries do
			local CandidateAxis: AxisName = (RNG:Pick(Dimensions.HorizontalAxes) :: AxisName);
			local CandidatePositive: boolean = RNG:NextBoolean();

			---> Never reverse directly backward into the previous stage.
			if ((PreviousAxis == CandidateAxis) and (PreviousPositive ~= CandidatePositive)) then
				CandidatePositive = PreviousPositive;
			end

			local CandidateRecords: { [number?]: { Size: Vector3, Frame: CFrame } } = { };
			local StageOccupied: { [number?]: BoundingRecord } = { };
			local CursorFrame: CFrame = AnchorFrame;
			local CursorSize: Vector3 = AnchorSize;
			local ValidStage: boolean = true;

			local PlatformCount: number = (Config.PlatformsPerStage) or RNG:NextInteger(3, 6);

			if (StageMode == 'StraightPath') then
				for _: number = 1, PlatformCount do
					local NextSize: Vector3 = Vector3.new(
						RNG:NextNumber(4.0, 9.0),
						RNG:NextNumber(0.8, 2.0),
						RNG:NextNumber(4.0, 9.0)
					);
					local Translation: Vector3 = BuildAxisTranslation(
						CandidateAxis,
						CandidatePositive,
						CursorSize,
						NextSize,
						RNG:NextNumber(JumpMin, JumpMax),
						RNG:NextNumber(-1.5, 2.0),
						0.0
					);
					local NextFrame: CFrame = CFrame.new((CursorFrame.Position) + Translation);
					local MinB: Vector3, MaxB: Vector3 = ComputeRotatedAABB(NextFrame, NextSize, 1.5);

					if not CheckPlacementSafe(OccupiedBounds, MinB, MaxB, StageIndex, DropClearanceY) then
						ValidStage = false;

						break;
					end

					table.insert(CandidateRecords, { Size = NextSize, Frame = NextFrame });
					table.insert(StageOccupied, { Min = MinB, Max = MaxB, Stage = StageIndex });

					CursorFrame = NextFrame;
					CursorSize = NextSize;
				end
			elseif (StageMode == 'AltitudeSquares') then
				local GoesDown: boolean = RNG:NextBoolean();
				local ContrAxis: AxisName = ContraryAxes[CandidateAxis];

				for PlatformIndex: number = 1, PlatformCount do
					local SideSign: number = ((PlatformIndex % 2) == 0) and 1.0 or -1.0;
					local CubeEdge: number = RNG:NextNumber(4.0, 6.5);
					local NextSize: Vector3 = Vector3.new(CubeEdge, CubeEdge, CubeEdge);

					local StepY: number = RNG:NextNumber(1.5, 4.0) * (GoesDown and -1.0 or 1.0);
					local Translation: Vector3 = BuildAxisTranslation(
						CandidateAxis,
						CandidatePositive,
						CursorSize,
						NextSize,
						RNG:NextNumber(JumpMin, JumpMax),
						StepY,
						(SideSign * 4.0)
					);

					local TiltAngle: number = math.rad(RNG:NextNumber(10.0, 28.0) * SideSign);
					local NextAngles: CFrame = (ContrAxis == 'X')
						and CFrame.Angles(TiltAngle, math.rad(SideSign * 15.0), 0.0)
						or CFrame.Angles(0.0, math.rad(SideSign * 15.0), TiltAngle);
					local NextFrame: CFrame = (CFrame.new((CursorFrame.Position) + Translation) * NextAngles);
					local MinB: Vector3, MaxB: Vector3 = ComputeRotatedAABB(NextFrame, NextSize, 1.5);

					if not CheckPlacementSafe(OccupiedBounds, MinB, MaxB, StageIndex, DropClearanceY) then
						ValidStage = false;

						break;
					end

					table.insert(CandidateRecords, { Size = NextSize, Frame = NextFrame });
					table.insert(StageOccupied, { Min = MinB, Max = MaxB, Stage = StageIndex });

					CursorFrame = NextFrame;
					CursorSize = NextSize;
				end
			else
				local BeamLength: number = RNG:NextNumber(10.0, 18.0);
				local BeamWidth: number = RNG:NextNumber(5.0, 9.0);
				local ContrAxis: AxisName = ContraryAxes[CandidateAxis];
				local NextSize: Vector3 = Vector3.new(
					(CandidateAxis == 'X') and BeamLength or BeamWidth,
					1.0,
					(CandidateAxis == 'Z') and BeamLength or BeamWidth
				);

				local Steps: number = math.max(2, math.floor(PlatformCount * 0.5));
				local BasePos: Vector3 = (CursorFrame.Position);

				for StepIndex: number = 1, Steps do
					local Translation: Vector3 = BuildAxisTranslation(
						CandidateAxis,
						CandidatePositive,
						CursorSize,
						NextSize,
						RNG:NextNumber(JumpMin, JumpMax),
						((StepIndex - 1) * 4.5),
						0.0
					);
					local SlopeSign: number = (StepIndex % 2 == 0) and 1.0 or -1.0;
					local SlopeRadians: number = math.rad(12.0 * SlopeSign);
					local BeamAngles: CFrame = (ContrAxis == 'X')
						and CFrame.Angles(SlopeRadians, 0.0, 0.0)
						or CFrame.Angles(0.0, 0.0, SlopeRadians);
					local NextFrame: CFrame = (CFrame.new(BasePos + Translation) * BeamAngles);
					local MinB: Vector3, MaxB: Vector3 = ComputeRotatedAABB(NextFrame, NextSize, 1.5);

					if not CheckPlacementSafe(OccupiedBounds, MinB, MaxB, StageIndex, DropClearanceY) then
						ValidStage = false;

						break;
					end

					table.insert(CandidateRecords, { Size = NextSize, Frame = NextFrame });
					table.insert(StageOccupied, { Min = MinB, Max = MaxB, Stage = StageIndex });
				end

				if (#CandidateRecords > 0) then
					local LastRecord = CandidateRecords[#CandidateRecords] :: { Size: Vector3, Frame: CFrame };
					CursorFrame = (LastRecord.Frame);
					CursorSize = (LastRecord.Size);
				end
			end

			if ValidStage then
				local CheckpointTranslation: Vector3 = BuildAxisTranslation(
					CandidateAxis,
					CandidatePositive,
					CursorSize,
					CheckpointSize,
					JumpMin,
					0.5,
					0.0
				);
				local CheckpointFrame: CFrame = CFrame.new((CursorFrame.Position) + CheckpointTranslation);
				local CpMin: Vector3, CpMax: Vector3 = ComputeRotatedAABB(CheckpointFrame, CheckpointSize, 2.0);

				if CheckPlacementSafe(OccupiedBounds, CpMin, CpMax, StageIndex, DropClearanceY) then
					local StageFolder: Folder = Instance.new('Folder');
					StageFolder.Name = `Stage_{StageIndex}`;
					StageFolder:SetAttribute('Stage', StageIndex);
					StageFolder:SetAttribute('TypeOfStage', StageMode);
					StageFolder:SetAttribute('PathGoingTo', CandidateAxis);
					StageFolder:SetAttribute('PathAxisPositive', CandidatePositive);
					StageFolder.Parent = MapFolder;

					for PlatformIdx: number, Record in CandidateRecords do
						SpawnPart(
							`Platform_{PlatformIdx}`,
							Record.Size,
							Record.Frame,
							(Enum.Material.SmoothPlastic),
							Color3.fromHSV(((StageIndex * 0.085) % 1.0), 0.55, 0.85),
							StageFolder
						);
					end

					local CheckpointPart: Part = SpawnPart(
						'Checkpoint',
						CheckpointSize,
						CheckpointFrame,
						(Enum.Material.Neon),
						Color3.fromRGB(52, 211, 153),
						StageFolder
					);
					CheckpointPart:SetAttribute('Stage', StageIndex);
					CheckpointPart:AddTag('Checkpoint');

					table.insert(self._Checkpoints, CheckpointPart);

					StageJanitor:Add(CheckpointPart.Touched:Connect(function(HitPart: BasePart): ()
						local HitCharacter: Instance? = (HitPart.Parent);
						local TouchedPlayer: Player? = HitCharacter and P:GetPlayerFromCharacter(HitCharacter :: Model) or nil;

						if TouchedPlayer then
							self._RespawnPoints[TouchedPlayer.UserId] = ((CheckpointPart.Position) + Vector3.new(0.0, 4.0, 0.0));
						end
					end), 'Disconnect');

					for _: number, Box: BoundingRecord? in StageOccupied do
						if Box then
							table.insert(OccupiedBounds, Box);
						end
					end

					table.insert(OccupiedBounds, { Min = CpMin, Max = CpMax, Stage = StageIndex });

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
			warn(`[Luau-Systems ObbyMapGenerator] Terminated early at stage {StageIndex} due to spatial clearance constraints.`);

			break;
		end
	end

	return MapFolder;
end

function ObbyMapGenerator:Reset(RequestingPlayer: Player?, SeedOverride: number?): (boolean, Folder?)
	local Cooldown: number = (self._Config.ResetCooldown) or 1.5;
	local DebounceKey: string = RequestingPlayer and tostring(RequestingPlayer.UserId) or 'ServerReset';

	if (self._ResetDebounce):Check(DebounceKey, Cooldown) then
		return false, nil;
	end

	local NewSeed: number = SeedOverride or math.random(1, 999999);
	local GeneratedFolder: Folder = self:Generate(NewSeed);

	return true, GeneratedFolder;
end

function ObbyMapGenerator:GetCheckpoints(): ({ [number?]: BasePart })
	return table.clone(self._Checkpoints);
end

function ObbyMapGenerator:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	(self._StageJanitor :: Janitor.JanitorObject):Destroy();
	(self._Janitor :: Janitor.JanitorObject):Destroy();
end



return ObbyMapGenerator :: {
	new: ((Config: Types.ObbyConfig?) -> (ObbyGeneratorObject)),
};
