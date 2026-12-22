--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = (UtilityFolder.Parent :: Instance):FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Blunder = require((script.Parent :: Instance):FindFirstChild('Blunderer') :: ModuleScript);



local RS: RunService = (Services.RS);

export type RenderStepBinding = {
	Name:     string,
	Priority: number,
};

export type PulseOptions = {
	Method:                    (( ... any) -> ( ... any)),
	Await:                     number?,
	SignalType:                (string | RenderStepBinding)?,
	Arguments:                 { [number?]: any }?,
	PassDeltaTime:             { [number?]: boolean }?,
	Timeout:                   number?,
	TimeoutMode:               boolean?,
	TimeoutMethod:             (( ... any) -> ( ... any))?,
	TimeoutMethodArguments:    { [number?]: any }?,
	WaitForTimeout:            boolean?,
	TimeoutCondition:          (( ... any) -> (boolean))?,
	TimeoutConditionArguments: { [number?]: any }?,
};

export type PulseHandle = {
	Stop:       ((self: PulseHandle) -> ()),
	Await:      ((self: PulseHandle) -> (number, boolean, boolean, { [number?]: any }?, { [number?]: any }?)),
	IsRunning:  ((self: PulseHandle) -> (boolean)),
	GetElapsed: ((self: PulseHandle) -> (number)),
};

local PulseHandleClass: { [string?]: any } = { };
PulseHandleClass.__index = PulseHandleClass;



local function BuildCallArguments(IncludeDeltaTime: boolean, DeltaTime: number, BaseArgs: { [number?]: any }?, ExtraArgs: { [number?]: any }?): ({ [number?]: any })
	local Built: { [number?]: any } = { };

	if IncludeDeltaTime then
		table.insert(Built, DeltaTime);
	end

	if BaseArgs then
		for i: number = 1, #BaseArgs do
			table.insert(Built, BaseArgs[i]);
		end
	end

	if ExtraArgs then
		for i: number = 1, #ExtraArgs do
			table.insert(Built, ExtraArgs[i]);
		end
	end

	return Built;
end

local function CreatePulse(Options: PulseOptions): (PulseHandle)
	local Method: (( ... any) -> ( ... any)) = (Options.Method);
	local AwaitInterval: number = Options.Await or 0.017;
	local SignalTarget: (string | RenderStepBinding) = Options.SignalType or 'Heartbeat';
	local BaseArguments: { [number?]: any }? = (Options.Arguments);
	local PassDeltaTimeFlags: { [number?]: boolean } = Options.PassDeltaTime or table.create(3, false);
	local TimeoutDuration: number? = (Options.Timeout);
	local TimeoutMode: boolean? = (Options.TimeoutMode);
	local TimeoutMethod: (( ... any) -> ( ... any))? = (Options.TimeoutMethod);
	local TimeoutMethodBaseArgs: { [number?]: any }? = (Options.TimeoutMethodArguments);
	local WaitForTimeout: boolean = (Options.WaitForTimeout ~= false);
	local TimeoutCondition: (( ... any) -> (boolean))? = (Options.TimeoutCondition);
	local TimeoutConditionBaseArgs: { [number?]: any }? = (Options.TimeoutConditionArguments);

	local StartTime: number = os.clock();
	local HistoricalElapsed: number = 0.0;
	local TimeoutElapsed: number = 0.0;
	local Elapsed: number = 0.0;

	local IsActive: boolean = true;
	local TimeoutTriedTriggering: boolean = false;
	local TimeoutTriggered: boolean = false;

	local ControlFlags: { [string?]: boolean } = { };
	local LastResults: { [number?]: any } = { };
	local TimeoutResults: { [number?]: any }? = nil;
	local WaitingThreads: { [number?]: thread } = { };

	local BoundToRenderStep: boolean = (typeof(SignalTarget) == 'table');
	local BindName: string = BoundToRenderStep and ((SignalTarget :: RenderStepBinding).Name) or tostring(SignalTarget);
	local Connection: RBXScriptConnection? = nil;

	local HandleObject: { [string?]: any } = { };
	setmetatable(HandleObject, PulseHandleClass);

	local function StopInternal(): ()
		if not IsActive then return end

		IsActive = false;

		if BoundToRenderStep then
			pcall(function(): ()
				RS:UnbindFromRenderStep(BindName);
			end);
		elseif (Connection and (Connection.Connected)) then
			Connection:Disconnect();
			Connection = nil;
		end

		for _: number, WaitingThread: thread? in WaitingThreads do
			if (WaitingThread and (coroutine.status(WaitingThread) == 'suspended')) then
				task.spawn(WaitingThread);
			end
		end

		table.clear(WaitingThreads);
	end

	local function StepCallback(DeltaTime: number): ()
		if not IsActive then return end

		HistoricalElapsed += DeltaTime;
		TimeoutElapsed += DeltaTime;
		Elapsed += DeltaTime;

		if ((TimeoutMode == nil) and TimeoutTriedTriggering) then
			TimeoutElapsed = -1.0;
		end

		if ((Elapsed >= AwaitInterval) and not (ControlFlags['{STOP UNTIL TIMEOUT}'])) then
			Elapsed = 0.0;

			local CallArgs: { [number?]: any } = BuildCallArguments((PassDeltaTimeFlags[1] == true), DeltaTime, BaseArguments, nil);
			LastResults = { Method(table.unpack(CallArgs, 1, #CallArgs)) };

			if (next(LastResults) and (typeof(LastResults[1]) == 'table') and LastResults[1]['{RETURNED ARGUMENTS}']) then
				ControlFlags = LastResults[1];

				table.remove(LastResults, 1);
			end
		end

		if (TimeoutDuration and (TimeoutElapsed >= TimeoutDuration)) then
			if (TimeoutMode == true) then
				TimeoutElapsed = 0.0;
			end

			if (ControlFlags['{NO TIMEOUT}']) then
				StopInternal();

				return;
			end

			local ShouldTrigger: boolean = true;
			TimeoutTriedTriggering = true;

			if TimeoutCondition then
				local ConditionArgs: { [number?]: any } = BuildCallArguments(
					(PassDeltaTimeFlags[2] == true),
					DeltaTime,
					TimeoutConditionBaseArgs,
					LastResults
				);

				if not TimeoutCondition(table.unpack(ConditionArgs, 1, #ConditionArgs)) then
					ShouldTrigger = false;
				end
			end

			if ShouldTrigger then
				TimeoutTriggered = true;

				if TimeoutMethod then
					local TimeoutArgs: { [number?]: any } = BuildCallArguments(
						(PassDeltaTimeFlags[3] == true),
						DeltaTime,
						TimeoutMethodBaseArgs,
						LastResults
					);

					TimeoutResults = { TimeoutMethod(table.unpack(TimeoutArgs, 1, #TimeoutArgs)) };
				end

				StopInternal();
			end
		end
	end

	local function IsHandleActive(): (boolean)
		return IsActive;
	end

	local function GetHandleStartTime(): (number)
		return StartTime;
	end

	local function AwaitHandleInternal(): (number, boolean, boolean, { [number?]: any }?, { [number?]: any }?)
		if (TimeoutDuration and WaitForTimeout and IsActive) then
			table.insert(WaitingThreads, coroutine.running());
			coroutine.yield();

			return HistoricalElapsed, TimeoutTriggered, TimeoutTriedTriggering, LastResults, TimeoutResults;
		end

		return (os.clock() - StartTime), TimeoutTriggered, TimeoutTriedTriggering, LastResults, TimeoutResults;
	end

	HandleObject._StopInternal = StopInternal;
	HandleObject._IsActive = IsHandleActive;
	HandleObject._GetStartTime = GetHandleStartTime;
	HandleObject._AwaitInternal = AwaitHandleInternal;

	if BoundToRenderStep then
		local RenderBinding: RenderStepBinding = SignalTarget :: RenderStepBinding;
		RS:BindToRenderStep(RenderBinding.Name, RenderBinding.Priority, StepCallback);
	else
		local SignalEvent: RBXScriptSignal = (RS :: any)[SignalTarget :: string];
		Connection = SignalEvent:Connect(StepCallback);
	end

	return (HandleObject :: any) :: PulseHandle;
end



function PulseHandleClass:Stop(): ()
	self._StopInternal();
end

function PulseHandleClass:IsRunning(): (boolean)
	return self._IsActive();
end

function PulseHandleClass:GetElapsed(): (number)
	return (os.clock() - self._GetStartTime());
end

function PulseHandleClass:Await(): (number, boolean, boolean, { [number?]: any }?, { [number?]: any }?)
	return self._AwaitInternal();
end



local PulseModule: { [string?]: any } = { };

function PulseModule.Start(Options: PulseOptions): (PulseHandle)
	return Blunder(CreatePulse, { Options });
end

setmetatable(PulseModule, {
	__call = function(
		_:                         any,
		MethodOrOptions:           ((( ... any) -> ( ... any)) | PulseOptions),
		Await:                     number?,
		SignalType:                (string | RenderStepBinding)?,
		Arguments:                 { [number?]: any }?,
		PassDeltaTime:             { [number?]: boolean }?,
		Timeout:                   number?,
		TimeoutMode:               boolean?,
		TimeoutMethod:             (( ... any) -> ( ... any))?,
		TimeoutMethodArguments:    { [number?]: any }?,
		WaitForTimeout:            boolean?,
		TimeoutCondition:          (( ... any) -> (boolean))?,
		TimeoutConditionArguments: { [number?]: any }?
	): (PulseHandle)
		if (typeof(MethodOrOptions) == 'table') then
			return Blunder(CreatePulse, { MethodOrOptions });
		end

		local ConstructedOptions: PulseOptions = {
			Method                    = MethodOrOptions,
			Await                     = Await,
			SignalType                = SignalType,
			Arguments                 = Arguments,
			PassDeltaTime             = PassDeltaTime,
			Timeout                   = Timeout,
			TimeoutMode               = TimeoutMode,
			TimeoutMethod             = TimeoutMethod,
			TimeoutMethodArguments    = TimeoutMethodArguments,
			WaitForTimeout            = WaitForTimeout,
			TimeoutCondition          = TimeoutCondition,
			TimeoutConditionArguments = TimeoutConditionArguments,
		};

		return Blunder(CreatePulse, { ConstructedOptions });
	end,
});



return PulseModule :: typeof(PulseModule);
