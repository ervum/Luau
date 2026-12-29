--!strict

---> Frame-driven interval, timeout, and RenderStep scheduler replacing raw while-true polling loops.

local Pulse = { };

local PulseHandleClass = { };
PulseHandleClass.__index = PulseHandleClass;



export type RenderStepBinding = {
	Name:     string,
	Priority: number,
};

export type PulseOptions = {
	Method:                    (( ... any) -> ( ... any)),
	Await:                     number?,
	SignalType:                (string | RenderStepBinding)?,
	Arguments:                 { [any]: any }?,
	PassDeltaTime:             { boolean }?,
	Timeout:                   number?,
	TimeoutMode:               boolean?,
	TimeoutMethod:             (( ... any) -> ( ... any))?,
	TimeoutMethodArguments:    { [any]: any }?,
	WaitForTimeout:            boolean?,
	TimeoutCondition:          (( ... any) -> (boolean))?,
	TimeoutConditionArguments: { [any]: any }?,
};

export type PulseHandle = {
	Running:    boolean,
	Elapsed:    number,
	Stop:       ((self: PulseHandle) -> ()),
	Await:      ((self: PulseHandle) -> (number, boolean, boolean, { any }?, { any }?)),
	ToPromise:  ((self: PulseHandle) -> (any)),
	Then:       ((self: PulseHandle, OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?) -> (any)),
	Catch:      ((self: PulseHandle, OnReject: (( ... any) -> ( ... any))) -> (any)),
	Finally:    ((self: PulseHandle, OnFinally: ((any) -> ( ... any))) -> (any)),
	IsRunning:  ((self: PulseHandle) -> (boolean)),
	GetElapsed: ((self: PulseHandle) -> (number)),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Nester = Library.Module.Nester;
local Enumerated = Library.Module.Enumerated;
local Promiser = Library.Module.Promiser;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;

local RunService = Services.RunService;
local PulseFlags = Enumerated.Pulse;

Pulse.Flags = PulseFlags;

local ValidRunServiceSignals: { [string]: boolean } = {
	Heartbeat      = true,
	RenderStepped  = true,
	Stepped        = true,
	PreRender      = true,
	PreAnimation   = true,
	PreSimulation  = true,
	PostSimulation = true,
};



local function GetHighestIndex(SourceTable: { [any]: any }): (number)
	local HighestIndex: number = 0;

	for EntryKey: any in SourceTable do
		if (typeof(EntryKey) == 'number') and (EntryKey == math.floor(EntryKey)) and (EntryKey > HighestIndex) then
			HighestIndex = EntryKey;
		end
	end

	return HighestIndex;
end

local function BuildCallArguments(
	IncludeDeltaTime: boolean,
	DeltaTime:        number,
	BaseArguments:    { [any]: any }?,
	ExtraArguments:   { [any]: any }?
): ({ [number]: any }, number)
	local Built: { [number]: any } = { };
	local TotalCount: number = 0;

	if IncludeDeltaTime then
		TotalCount += 1;
		Built[TotalCount] = DeltaTime;
	end

	if BaseArguments then
		local BaseCount: number = GetHighestIndex(BaseArguments);

		for Index: number = 1, BaseCount do
			TotalCount += 1;
			Built[TotalCount] = BaseArguments[Index];
		end
	end

	if ExtraArguments then
		local ExtraCount: number = GetHighestIndex(ExtraArguments);

		for Index: number = 1, ExtraCount do
			TotalCount += 1;
			Built[TotalCount] = ExtraArguments[Index];
		end
	end

	return Built, TotalCount;
end

local function CreatePulse(Options: PulseOptions): (PulseHandle)
	Ensurer.Rules({
		{ Options, 'table' },
		{ Options.Method, 'function' },
		{ Options.Await, 'number?' },
		{ Options.Timeout, 'number?' },
	});

	local Method = Options.Method;
	local AwaitInterval: number = math.max((Options.Await or 0.017), 0.0);
	local SignalTarget: (string | RenderStepBinding) = Options.SignalType or 'Heartbeat';
	local BaseArguments = Options.Arguments;
	local PassDeltaTimeFlags: { boolean } = Options.PassDeltaTime or table.create(3, false);
	local TimeoutDuration: number? = Options.Timeout;
	local TimeoutMode: boolean? = Options.TimeoutMode;
	local TimeoutMethod = Options.TimeoutMethod;
	local TimeoutMethodBaseArguments = Options.TimeoutMethodArguments;
	local WaitForTimeout: boolean = (Options.WaitForTimeout ~= false);
	local TimeoutCondition = Options.TimeoutCondition;
	local TimeoutConditionBaseArguments = Options.TimeoutConditionArguments;

	local BoundToRenderStep: boolean = (typeof(SignalTarget) == 'table');

	if BoundToRenderStep then
		local RenderBinding = SignalTarget :: RenderStepBinding;
		Ensurer.Rules({
			{ RenderBinding.Name, 'string' },
			{ RenderBinding.Priority, 'number' },
		});
	else
		Ensurer.Assert(
			ValidRunServiceSignals[SignalTarget :: string] == true,
			`Invalid RunService signal name <{tostring(SignalTarget)}>.`
		);
	end

	local StartTime: number = os.clock();
	local HistoricalElapsed: number = 0.0;
	local TimeoutElapsed: number = 0.0;
	local Elapsed: number = 0.0;

	local IsActive: boolean = true;
	local TimeoutTriedTriggering: boolean = false;
	local TimeoutTriggered: boolean = false;
	local TimeoutExhausted: boolean = false;

	local ControlFlags: { [any]: boolean } = { };
	local LastResults: { any } = { };
	local TimeoutResults: { any }? = nil;
	local WaitingThreads: { thread } = { };

	local BindName: string = BoundToRenderStep and (SignalTarget :: RenderStepBinding).Name or tostring(SignalTarget);
	local Connection: RBXScriptConnection? = nil;

	local HandleObject = { };
	setmetatable(HandleObject, PulseHandleClass);

	local function StopInternal(): ()
		if not IsActive then return end

		IsActive = false;

		if BoundToRenderStep then
			Blunderer.Try(function(): ()
				RunService:UnbindFromRenderStep(BindName);
			end);
		elseif Connection and Connection.Connected then
			Connection:Disconnect();
			Connection = nil;
		end

		local PendingThreads = table.clone(WaitingThreads);
		table.clear(WaitingThreads);

		for _: number, WaitingThread in PendingThreads do
			if (coroutine.status(WaitingThread) == 'suspended') then
				task.spawn(WaitingThread);
			end
		end
	end

	local function StepCallback(DeltaTime: number): ()
		if not IsActive then return end

		HistoricalElapsed += DeltaTime;
		TimeoutElapsed += DeltaTime;
		Elapsed += DeltaTime;

		if (Elapsed >= AwaitInterval) and not ControlFlags[PulseFlags.StopUntilTimeout] then
			Elapsed = (AwaitInterval > 0.0) and (Elapsed % AwaitInterval) or 0.0;

			local CallArguments, CallCount = BuildCallArguments((PassDeltaTimeFlags[1] == true), DeltaTime, BaseArguments, nil);
			local StepPacked = table.pack(Blunderer.Try(Method, table.unpack(CallArguments, 1, CallCount)));

			if StepPacked[1] then
				LastResults = { table.unpack(StepPacked, 2, StepPacked.n) };

				if next(LastResults) and (typeof(LastResults[1]) == 'table') and LastResults[1][PulseFlags.ReturnedArguments] then
					ControlFlags = LastResults[1];
					table.remove(LastResults, 1);
				end
			end
		end

		if not IsActive then return end

		if TimeoutDuration and not TimeoutExhausted and (TimeoutElapsed >= TimeoutDuration) then
			if (TimeoutMode == true) then
				TimeoutElapsed = 0.0;
			elseif (TimeoutMode == nil) then
				TimeoutExhausted = true;
			end

			if ControlFlags[PulseFlags.NoTimeout] then
				StopInternal();

				return;
			end

			local ShouldTrigger: boolean = true;
			TimeoutTriedTriggering = true;

			if TimeoutCondition then
				local ConditionArguments, ConditionCount = BuildCallArguments(
					(PassDeltaTimeFlags[2] == true),
					DeltaTime,
					TimeoutConditionBaseArguments,
					LastResults
				);

				local ConditionSuccess: boolean, ConditionResult: any = Blunderer.Try(
					TimeoutCondition,
					table.unpack(ConditionArguments, 1, ConditionCount)
				);

				if not ConditionSuccess or not ConditionResult then
					ShouldTrigger = false;
				end
			end

			if ShouldTrigger then
				TimeoutTriggered = true;

				if TimeoutMethod then
					local TimeoutArguments, TimeoutCount = BuildCallArguments(
						(PassDeltaTimeFlags[3] == true),
						DeltaTime,
						TimeoutMethodBaseArguments,
						LastResults
					);

					local TimeoutPacked = table.pack(Blunderer.Try(TimeoutMethod, table.unpack(TimeoutArguments, 1, TimeoutCount)));

					if TimeoutPacked[1] then
						TimeoutResults = { table.unpack(TimeoutPacked, 2, TimeoutPacked.n) };
					end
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

	local function AwaitHandleInternal(): (number, boolean, boolean, { any }?, { any }?)
		if IsActive and WaitForTimeout then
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
		local RenderBinding = SignalTarget :: RenderStepBinding;
		RunService:BindToRenderStep(RenderBinding.Name, RenderBinding.Priority, StepCallback);
	else
		local SignalEvent: RBXScriptSignal = (RunService :: any)[SignalTarget :: string];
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

function PulseHandleClass:Await(): (number, boolean, boolean, { any }?, { any }?)
	return self._AwaitInternal();
end

function PulseHandleClass:ToPromise(): (any)
	if self._CachedPromise then
		return self._CachedPromise;
	end

	local BackingPromise = Promiser.New(function(Resolve: (( ... any) -> ()), _Reject: any, OnCancel: ((() -> ()) -> (boolean))): ()
		OnCancel(function(): ()
			self:Stop();
		end);

		Resolve(self:Await());
	end);

	self._CachedPromise = BackingPromise;

	return BackingPromise;
end

function PulseHandleClass:Then(OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?): (any)
	return self:ToPromise():Then(OnResolve, OnReject);
end

function PulseHandleClass:Catch(OnReject: (( ... any) -> ( ... any))): (any)
	return self:ToPromise():Catch(OnReject);
end

function PulseHandleClass:Finally(OnFinally: ((any) -> ( ... any))): (any)
	return self:ToPromise():Finally(OnFinally);
end

function Pulse.Start(Options: PulseOptions): (PulseHandle)
	return Blunderer.Run(CreatePulse, { Options });
end

Nester.AttachClassIndex(PulseHandleClass, {
	ComputedProperties = {
		Running = function(Target: any): (boolean)
			return Target._IsActive();
		end,
		Elapsed = function(Target: any): (number)
			return (os.clock() - Target._GetStartTime());
		end,
	},
});

Pulse.Raw = table.freeze({
	Start = CreatePulse,
});



setmetatable(Pulse, {
	__call = function(
		_TargetTable:              any,
		MethodOrOptions:           ((( ... any) -> ( ... any)) | PulseOptions),
		Await:                     number?,
		SignalType:                (string | RenderStepBinding)?,
		Arguments:                 { [any]: any }?,
		PassDeltaTime:             { boolean }?,
		Timeout:                   number?,
		TimeoutMode:               boolean?,
		TimeoutMethod:             (( ... any) -> ( ... any))?,
		TimeoutMethodArguments:    { [any]: any }?,
		WaitForTimeout:            boolean?,
		TimeoutCondition:          (( ... any) -> (boolean))?,
		TimeoutConditionArguments: { [any]: any }?
	): (PulseHandle)
		if (typeof(MethodOrOptions) == 'table') then
			return Blunderer.Run(CreatePulse, { MethodOrOptions });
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

		return Blunderer.Run(CreatePulse, { ConstructedOptions });
	end,
});



return Pulse;