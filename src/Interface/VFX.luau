--!strict

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local MathFolder: Instance = UtilityFolder:FindFirstChild('Math') :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Promiser = require(UtilityFolder:FindFirstChild('Promiser') :: ModuleScript);
local NumberManager = require(MathFolder:FindFirstChild('NumberManager') :: ModuleScript);
local Randomizer = require(MathFolder:FindFirstChild('Randomizer') :: ModuleScript);
local Pulse = require(FunctionsFolder:FindFirstChild('Pulse') :: ModuleScript);
local TweenManager = require((script.Parent :: Instance):FindFirstChild('TweenManager') :: ModuleScript);



local RS: RunService = (Services.RS);
local TS: TweenService = (Services.TS);
local WS: Workspace = (Services.WS);

export type BezierWaypoint = {
	Position:   Vector3,
	LookAt:     Vector3?,
	FieldOfView: number?,
};

export type CutsceneOptions = {
	Waypoints:     { [number?]: (BezierWaypoint | CFrame) },
	Duration:      number,
	TargetCamera:  Camera?,
	EasingStyle:   Enum.EasingStyle?,
	EasingDirection: Enum.EasingDirection?,
	KeepScriptable: boolean?,
	LookAheadStep: number?,
};

local VFX: { [string?]: any } = { };



local function SampleBezierVector(TimeAlpha: number, Points: { [number?]: Vector3 }): (Vector3)
	local ControlX: { [number?]: number } = { };
	local ControlY: { [number?]: number } = { };
	local ControlZ: { [number?]: number } = { };

	for i: number, Point: Vector3? in Points do
		if Point then
			ControlX[i] = (Point.X);
			ControlY[i] = (Point.Y);
			ControlZ[i] = (Point.Z);
		end
	end

	return Vector3.new(
		NumberManager.Bezier(TimeAlpha, ControlX),
		NumberManager.Bezier(TimeAlpha, ControlY),
		NumberManager.Bezier(TimeAlpha, ControlZ)
	);
end

local function NormalizeWaypoints(RawWaypoints: { [number?]: (BezierWaypoint | CFrame) }): ({ [number?]: Vector3 }, { [number?]: Vector3 }?)
	local Positions: { [number?]: Vector3 } = { };
	local LookTargets: { [number?]: Vector3 } = { };
	local HasExplicitLooks: boolean = false;

	for i: number, Entry: (BezierWaypoint | CFrame)? in RawWaypoints do
		if not Entry then continue end

		if (typeof(Entry) == 'CFrame') then
			local FrameValue: CFrame = Entry;
			Positions[i] = (FrameValue.Position);
			LookTargets[i] = ((FrameValue.Position) + (FrameValue.LookVector * 12.0));
			HasExplicitLooks = true;
		else
			Positions[i] = (Entry.Position);

			if (Entry.LookAt) then
				LookTargets[i] = (Entry.LookAt :: Vector3);
				HasExplicitLooks = true;
			end
		end
	end

	if HasExplicitLooks then
		local Count: number = #Positions;

		for i: number = 1, Count do
			if not LookTargets[i] then
				local NextPos: Vector3? = (Positions[math.min(i + 1, Count)]);
				LookTargets[i] = NextPos or (Positions[i] + Vector3.new(0.0, 0.0, -10.0));
			end
		end

		return Positions, LookTargets;
	end

	return Positions, nil;
end



function VFX.Shake(
	Duration:         number,
	Intensity:        number?,
	ResetAfter:       boolean?,
	TargetInstance:   Instance?,
	PropertyName:     string?
): (Promiser.PromiserObject)
	local ActiveCamera: Camera? = (WS.CurrentCamera);
	local ResolvedTarget: Instance? = TargetInstance or ActiveCamera;
	local ResolvedProperty: string = PropertyName or 'CFrame';
	local ResolvedIntensity: number = Intensity or 1.0;

	if not ResolvedTarget then
		return Promiser.reject('[Luau-Systems VFX] No target instance or CurrentCamera available for Shake.');
	end

	local InitialValue: any = (ResolvedTarget :: any)[ResolvedProperty];
	local ValueType: string = typeof(InitialValue);
	local TargetJanitor: Janitor.JanitorObject = Janitor.new();
	local StartClock: number = os.clock();

	return Promiser.new(function(Resolve: (() -> ()), _Reject: ((any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Handle = Pulse.Start({
			Method     = function(): ()
				local Elapsed: number = (os.clock() - StartClock);
				local Progress: number = math.clamp((Elapsed / math.max(Duration, 0.001)), 0.0, 1.0);
				local Envelope: number = math.sin(Progress * math.pi);
				local Amplitude: number = (ResolvedIntensity * Envelope);

				local OffsetX: number = Randomizer.randomf(-Amplitude, Amplitude);
				local OffsetY: number = Randomizer.randomf(-Amplitude, Amplitude);
				local OffsetZ: number = Randomizer.randomf(-Amplitude, Amplitude);

				if (ValueType == 'CFrame') then
					(ResolvedTarget :: any)[ResolvedProperty] = (InitialValue * CFrame.new(OffsetX, OffsetY, OffsetZ));
				elseif (ValueType == 'Vector3') then
					(ResolvedTarget :: any)[ResolvedProperty] = (InitialValue + Vector3.new(OffsetX, OffsetY, OffsetZ));
				elseif (ValueType == 'Vector2') then
					(ResolvedTarget :: any)[ResolvedProperty] = (InitialValue + Vector2.new(OffsetX, OffsetY));
				elseif (ValueType == 'UDim2') then
					(ResolvedTarget :: any)[ResolvedProperty] = (InitialValue + UDim2.fromOffset((OffsetX * 8.0), (OffsetY * 8.0)));
				end
			end,
			Await      = 0.0,
			SignalType = 'RenderStepped',
			Timeout    = Duration,
		});

		TargetJanitor:Add(Handle, 'Stop');

		OnCancel(function(): ()
			TargetJanitor:Destroy();

			if ResetAfter then
				pcall(function(): ()
					(ResolvedTarget :: any)[ResolvedProperty] = InitialValue;
				end);
			end
		end);

		Handle:Await();
		TargetJanitor:Destroy();

		if ResetAfter then
			pcall(function(): ()
				(ResolvedTarget :: any)[ResolvedProperty] = InitialValue;
			end);
		end

		Resolve();
	end);
end

function VFX.Cutscene(Options: CutsceneOptions): (Promiser.PromiserObject)
	local ActiveCamera: Camera? = (Options.TargetCamera) or (WS.CurrentCamera);

	if not ActiveCamera then
		return Promiser.reject('[Luau-Systems VFX] CurrentCamera is unavailable for Cutscene.');
	end

	local PositionPoints: { [number?]: Vector3 }, LookPoints: { [number?]: Vector3 }? = NormalizeWaypoints(Options.Waypoints);

	if (#PositionPoints < 2) then
		return Promiser.reject('[Luau-Systems VFX] Cutscene requires at least 2 waypoints.');
	end

	local ResolvedDuration: number = math.max((Options.Duration), 0.01);
	local EasingStyle: Enum.EasingStyle = (Options.EasingStyle) or (Enum.EasingStyle.Sine);
	local EasingDirection: Enum.EasingDirection = (Options.EasingDirection) or (Enum.EasingDirection.InOut);
	local LookAheadStep: number = (Options.LookAheadStep) or 0.02;

	local OriginalCameraType: Enum.CameraType = (ActiveCamera.CameraType);
	local OriginalCFrame: CFrame = (ActiveCamera.CFrame);
	local PlaybackJanitor: Janitor.JanitorObject = Janitor.new();
	local StartClock: number = os.clock();

	return Promiser.new(function(Resolve: (() -> ()), _Reject: ((any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		ActiveCamera.CameraType = (Enum.CameraType.Scriptable);

		local function RestoreCamera(): ()
			if not (Options.KeepScriptable) then
				ActiveCamera.CameraType = OriginalCameraType;
				ActiveCamera.CFrame = OriginalCFrame;
			end
		end

		local StepConnection: RBXScriptConnection = RS.RenderStepped:Connect(function(): ()
			local RawProgress: number = math.clamp(((os.clock() - StartClock) / ResolvedDuration), 0.0, 1.0);
			local Alpha: number = TS:GetValue(RawProgress, EasingStyle, EasingDirection);

			local CurrentPos: Vector3 = SampleBezierVector(Alpha, PositionPoints);
			local TargetLookPos: Vector3;

			if LookPoints then
				TargetLookPos = SampleBezierVector(Alpha, LookPoints);
			else
				local TangentAlpha: number = math.min((Alpha + LookAheadStep), 1.0);
				TargetLookPos = SampleBezierVector(TangentAlpha, PositionPoints);

				if ((TargetLookPos - CurrentPos).Magnitude < 0.001) then
					local PreviousAlpha: number = math.max((Alpha - LookAheadStep), 0.0);
					local PrevPos: Vector3 = SampleBezierVector(PreviousAlpha, PositionPoints);
					TargetLookPos = (CurrentPos + (CurrentPos - PrevPos));
				end
			end

			if ((TargetLookPos - CurrentPos).Magnitude > 0.001) then
				ActiveCamera.CFrame = CFrame.lookAt(CurrentPos, TargetLookPos);
			else
				ActiveCamera.CFrame = CFrame.new(CurrentPos);
			end

			if (RawProgress >= 1.0) then
				PlaybackJanitor:Destroy();
				RestoreCamera();
				Resolve();
			end
		end);

		PlaybackJanitor:Add(StepConnection, 'Disconnect');

		OnCancel(function(): ()
			PlaybackJanitor:Destroy();
			RestoreCamera();
		end);
	end);
end



return VFX;
