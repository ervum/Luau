--!strict

---> Promise-backed camera/instance Shake and Bezier Cutscene controller using Pulse, Mathematics, Janitor, and Blunderer.

local VFX = { };



export type BezierWaypoint = {
	Position:    Vector3,
	LookAt:      Vector3?,
	FieldOfView: number?,
};

export type CutsceneOptions = {
	Waypoints:       { BezierWaypoint | CFrame },
	Duration:        number,
	TargetCamera:    Camera?,
	EasingStyle:     Enum.EasingStyle?,
	EasingDirection: Enum.EasingDirection?,
	KeepScriptable:  boolean?,
	LookAheadStep:   number?,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Janitor = Library.Module.Janitor;
local Promiser = Library.Module.Promiser;
local Mathematics = Library.Module.Mathematics;
local Pulse = Library.Module.Pulse;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;

type PromiserObject = {
	AndThen:     ((self: PromiserObject, OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?) -> (PromiserObject)),
	Then:        ((self: PromiserObject, OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?) -> (PromiserObject)),
	Tap:         ((self: PromiserObject, OnResolve: (( ... any) -> ())) -> (PromiserObject)),
	Catch:       ((self: PromiserObject, OnReject: (( ... any) -> ( ... any))) -> (PromiserObject)),
	Finally:     ((self: PromiserObject, OnFinally: ((any) -> ( ... any))) -> (PromiserObject)),
	Timeout:     ((self: PromiserObject, Seconds: number, RejectionValue: any?) -> (PromiserObject)),
	Await:       ((self: PromiserObject) -> (boolean, ... any)),
	AwaitStatus: ((self: PromiserObject) -> (any, ... any)),
	Expect:      ((self: PromiserObject) -> ( ... any)),
	Cancel:      ((self: PromiserObject) -> ()),
	GetStatus:   ((self: PromiserObject) -> (any)),
};

local TweenService = Services.TweenService;
local Workspace = Services.Workspace;

local NextShakeIdentifier: number = 0;



local function SampleBezierVector(TimeAlpha: number, Points: { Vector3 }): (Vector3)
	local ControlX: { number } = table.create(#Points);
	local ControlY: { number } = table.create(#Points);
	local ControlZ: { number } = table.create(#Points);

	for Index: number, Point in Points do
		ControlX[Index] = Point.X;
		ControlY[Index] = Point.Y;
		ControlZ[Index] = Point.Z;
	end

	return Vector3.new(
		Mathematics.Bezier(TimeAlpha, ControlX),
		Mathematics.Bezier(TimeAlpha, ControlY),
		Mathematics.Bezier(TimeAlpha, ControlZ)
	);
end

local function NormalizeWaypoints(
	RawWaypoints:       { BezierWaypoint | CFrame },
	DefaultFieldOfView: number
): ({ Vector3 }, { Vector3 }?, { number }?)
	local Positions: { Vector3 } = { };
	local LookTargets: { Vector3 } = { };
	local FieldOfViewPoints: { number } = { };
	local HasExplicitLooks: boolean = false;
	local HasExplicitFieldOfView: boolean = false;

	for Index: number, Entry in RawWaypoints do
		if (typeof(Entry) == 'CFrame') then
			Positions[Index] = Entry.Position;
			LookTargets[Index] = (Entry.Position + (Entry.LookVector * 12.0));
			FieldOfViewPoints[Index] = DefaultFieldOfView;
			HasExplicitLooks = true;
		else
			Positions[Index] = Entry.Position;

			if Entry.LookAt then
				LookTargets[Index] = Entry.LookAt;
				HasExplicitLooks = true;
			end

			if Entry.FieldOfView then
				FieldOfViewPoints[Index] = Entry.FieldOfView;
				HasExplicitFieldOfView = true;
			else
				FieldOfViewPoints[Index] = DefaultFieldOfView;
			end
		end
	end

	if HasExplicitLooks then
		local Count: number = #Positions;

		for Index: number = 1, Count do
			if not LookTargets[Index] then
				local NextPosition: Vector3? = Positions[math.min((Index + 1), Count)];
				LookTargets[Index] = NextPosition or (Positions[Index] + Vector3.new(0.0, 0.0, -10.0));
			end
		end
	end

	return Positions, (HasExplicitLooks and LookTargets or nil), (HasExplicitFieldOfView and FieldOfViewPoints or nil);
end



function VFX.Shake(
	Duration:       number,
	Intensity:      number?,
	ResetAfter:     boolean?,
	TargetInstance: Instance?,
	PropertyName:   string?
): (PromiserObject)
	Ensurer.Rules({
		{ Duration, 'number' },
		{ Intensity, 'number?' },
		{ TargetInstance, 'Instance?' },
		{ PropertyName, 'string?' },
	});

	local ActiveCamera = Workspace.CurrentCamera;
	local ResolvedTarget = TargetInstance or ActiveCamera;
	local ResolvedProperty: string = PropertyName or 'CFrame';
	local ResolvedIntensity: number = Intensity or 1.0;

	if not ResolvedTarget then
		return Promiser.Reject('[VFX] No target instance or CurrentCamera available for Shake.');
	end

	local InitialValue: any = (ResolvedTarget :: any)[ResolvedProperty];
	local ValueType: string = typeof(InitialValue);
	local IsLiveCameraShake: boolean = ResolvedTarget:IsA('Camera')
		and (ResolvedProperty == 'CFrame')
		and ((ResolvedTarget :: Camera).CameraType ~= Enum.CameraType.Scriptable);

	local TargetJanitor = Janitor.New();
	local StartClock: number = os.clock();
	local SafeDuration: number = math.max(Duration, 0.001);

	local SignalTarget: any = 'RenderStepped';

	if IsLiveCameraShake then
		NextShakeIdentifier += 1;
		SignalTarget = {
			Name     = `CameraShake_{NextShakeIdentifier}`,
			Priority = (Enum.RenderPriority.Camera.Value + 1),
		};
	end

	return Promiser.New(function(Resolve: (() -> ()), _Reject: ((any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Handle = Pulse.Start({
			Method = function(): ()
				local Elapsed: number = (os.clock() - StartClock);
				local Progress: number = math.clamp((Elapsed / SafeDuration), 0.0, 1.0);
				local Envelope: number = math.sin(Progress * math.pi);
				local Amplitude: number = (ResolvedIntensity * Envelope);

				local OffsetX: number = Mathematics.RandomFloat(-Amplitude, Amplitude);
				local OffsetY: number = Mathematics.RandomFloat(-Amplitude, Amplitude);
				local OffsetZ: number = Mathematics.RandomFloat(-Amplitude, Amplitude);

				if IsLiveCameraShake then
					local TargetCamera = ResolvedTarget :: Camera;
					TargetCamera.CFrame = (TargetCamera.CFrame * CFrame.new(OffsetX, OffsetY, OffsetZ));
				elseif (ValueType == 'CFrame') then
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
			SignalType = SignalTarget,
			Timeout    = SafeDuration,
		});

		TargetJanitor:Add(Handle, 'Stop');

		local function RestoreTarget(): ()
			if ResetAfter and not IsLiveCameraShake then
				Blunderer.Try(function(): ()
					(ResolvedTarget :: any)[ResolvedProperty] = InitialValue;
				end);
			end
		end

		OnCancel(function(): ()
			TargetJanitor:Destroy();
			RestoreTarget();
		end);

		Handle:Await();
		TargetJanitor:Destroy();
		RestoreTarget();
		Resolve();
	end);
end

function VFX.Cutscene(Options: CutsceneOptions): (PromiserObject)
	Ensurer.Rules({
		{ Options, 'table' },
		{ Options.Waypoints, 'table' },
		{ Options.Duration, 'number' },
	});

	local ActiveCamera = Options.TargetCamera or Workspace.CurrentCamera;

	if not ActiveCamera then
		return Promiser.Reject('[VFX] CurrentCamera is unavailable for Cutscene.');
	end

	local OriginalCameraType: Enum.CameraType = ActiveCamera.CameraType;
	local OriginalCFrame: CFrame = ActiveCamera.CFrame;
	local OriginalFieldOfView: number = ActiveCamera.FieldOfView;

	local PositionPoints, LookPoints, FieldOfViewPoints = NormalizeWaypoints(Options.Waypoints, OriginalFieldOfView);

	if (#PositionPoints < 2) then
		return Promiser.Reject('[VFX] Cutscene requires at least 2 waypoints.');
	end

	local ResolvedDuration: number = math.max(Options.Duration, 0.01);
	local EasingStyle: Enum.EasingStyle = Options.EasingStyle or Enum.EasingStyle.Sine;
	local EasingDirection: Enum.EasingDirection = Options.EasingDirection or Enum.EasingDirection.InOut;
	local LookAheadStep: number = Options.LookAheadStep or 0.02;

	local PlaybackJanitor = Janitor.New();
	local StartClock: number = os.clock();

	return Promiser.New(function(Resolve: (() -> ()), _Reject: ((any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		ActiveCamera.CameraType = Enum.CameraType.Scriptable;

		local function RestoreCamera(): ()
			if not Options.KeepScriptable then
				ActiveCamera.CameraType = OriginalCameraType;
				ActiveCamera.CFrame = OriginalCFrame;
				ActiveCamera.FieldOfView = OriginalFieldOfView;
			end
		end

		local CutsceneHandle: any;

		CutsceneHandle = Pulse.Start({
			Method = function(): ()
				local RawProgress: number = math.clamp(((os.clock() - StartClock) / ResolvedDuration), 0.0, 1.0);
				local Alpha: number = TweenService:GetValue(RawProgress, EasingStyle, EasingDirection);

				local CurrentPosition: Vector3 = SampleBezierVector(Alpha, PositionPoints);
				local TargetLookPosition: Vector3;

				if LookPoints then
					TargetLookPosition = SampleBezierVector(Alpha, LookPoints);
				else
					local TangentAlpha: number = math.min((Alpha + LookAheadStep), 1.0);
					TargetLookPosition = SampleBezierVector(TangentAlpha, PositionPoints);

					if ((TargetLookPosition - CurrentPosition).Magnitude < 0.001) then
						local PreviousAlpha: number = math.max((Alpha - LookAheadStep), 0.0);
						local PreviousPosition: Vector3 = SampleBezierVector(PreviousAlpha, PositionPoints);
						TargetLookPosition = (CurrentPosition + (CurrentPosition - PreviousPosition));
					end
				end

				if ((TargetLookPosition - CurrentPosition).Magnitude > 0.001) then
					ActiveCamera.CFrame = CFrame.lookAt(CurrentPosition, TargetLookPosition);
				else
					ActiveCamera.CFrame = CFrame.new(CurrentPosition);
				end

				if FieldOfViewPoints then
					ActiveCamera.FieldOfView = Mathematics.Bezier(Alpha, FieldOfViewPoints);
				end

				if (RawProgress >= 1.0) then
					PlaybackJanitor:Destroy();
					RestoreCamera();
					Resolve();
				end
			end,
			Await      = 0.0,
			SignalType = 'RenderStepped',
		});

		PlaybackJanitor:Add(CutsceneHandle, 'Stop');

		OnCancel(function(): ()
			PlaybackJanitor:Destroy();
			RestoreCamera();
		end);
	end);
end



return VFX;