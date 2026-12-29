--!strict

---> Cancellable asynchronous Promise implementation with Knit-style chaining (:Then, :Tap, :Catch, :Finally, :Timeout, :Expect), consumer-safe cancellation, Race/All/Any/AllSettled/FromEvent/Retry combinators, and Logger diagnostics.

local Promiser = { };
Promiser.__index = Promiser;



export type PromiseStatus = any;

export type SettledResult = {
	Status: PromiseStatus,
	Value:  any,
};

export type PromiserObject = {
	Status:      PromiseStatus,
	Pending:     boolean,
	Resolved:    boolean,
	Rejected:    boolean,
	Cancelled:   boolean,
	AndThen:     ((self: PromiserObject, OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?) -> (PromiserObject)),
	Then:        ((self: PromiserObject, OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?) -> (PromiserObject)),
	Tap:         ((self: PromiserObject, OnResolve: (( ... any) -> ())) -> (PromiserObject)),
	Catch:       ((self: PromiserObject, OnReject: (( ... any) -> ( ... any))) -> (PromiserObject)),
	Finally:     ((self: PromiserObject, OnFinally: ((PromiseStatus) -> ( ... any))) -> (PromiserObject)),
	Timeout:     ((self: PromiserObject, Seconds: number, RejectionValue: any?) -> (PromiserObject)),
	Await:       ((self: PromiserObject) -> (boolean, ... any)),
	AwaitStatus: ((self: PromiserObject) -> (PromiseStatus, ... any)),
	Expect:      ((self: PromiserObject) -> ( ... any)),
	Cancel:      ((self: PromiserObject) -> ()),
	GetStatus:   ((self: PromiserObject) -> (PromiseStatus)),
	IsPending:   ((self: PromiserObject) -> (boolean)),
	IsResolved:  ((self: PromiserObject) -> (boolean)),
	IsRejected:  ((self: PromiserObject) -> (boolean)),
	IsCancelled: ((self: PromiserObject) -> (boolean)),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;
local Enumerated = Library.Module.Enumerated;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local PromiseStatus = Enumerated.PromiseStatus;

Promiser.Status = PromiseStatus;



local function CancelList(Promises: { PromiserObject }, ExcludedPromise: PromiserObject?): ()
	for _: number, ChildPromise in Promises do
		if (ChildPromise ~= ExcludedPromise) then
			ChildPromise:Cancel();
		end
	end
end



function Promiser.Is(Candidate: any): (boolean)
	return (typeof(Candidate) == 'table') and (getmetatable(Candidate) == Promiser);
end

function Promiser.New(
	Executor: ((Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((Hook: (() -> ())) -> (boolean))) -> ())
): (PromiserObject)
	Ensurer.Rules({
		{ Executor, 'function' },
	});

	local InstanceObject = {
		_Status          = PromiseStatus.Started :: PromiseStatus,
		_Values          = nil :: { n: number, [number]: any }?,
		_Queued          = { } :: { (() -> ()) },
		_CancelHooks     = { } :: { (() -> ()) },
		_Thread          = nil :: thread?,
		_ActiveConsumers = 0,
		_Unhandled       = true,
	};

	setmetatable(InstanceObject, Promiser);

	local function Finalize(NewStatus: PromiseStatus, ...: any): ()
		if (InstanceObject._Status ~= PromiseStatus.Started) then return end

		InstanceObject._Status = NewStatus;
		InstanceObject._Values = table.pack( ... );

		local Handlers = InstanceObject._Queued;
		InstanceObject._Queued = { };

		for _: number, Handler in Handlers do
			task.spawn(Handler);
		end

		if (NewStatus == PromiseStatus.Rejected) and InstanceObject._Unhandled and (#Handlers == 0) then
			task.defer(function(): ()
				if InstanceObject._Unhandled then
					local StoredValues = InstanceObject._Values;
					local FirstError: any = StoredValues and StoredValues[1] or 'Unknown rejection';
					Logger.Warn(`Unhandled promise rejection: {tostring(FirstError)}`, 'Promiser');
				end
			end);
		end
	end

	local function Resolve( ...: any): ()
		if (InstanceObject._Status ~= PromiseStatus.Started) then return end

		local FirstValue: any = select(1, ... );

		if Promiser.Is(FirstValue) then
			if (FirstValue == InstanceObject) then
				Finalize(PromiseStatus.Rejected, '[Promiser] Cannot resolve a promise with itself.');

				return;
			end

			local ChildPromise = FirstValue :: PromiserObject;

			ChildPromise:AndThen(
				function( ...: any): ()
					Finalize(PromiseStatus.Resolved, ... );
				end,
				function( ...: any): ()
					Finalize(PromiseStatus.Rejected, ... );
				end
			):Finally(function(ChildStatus: PromiseStatus): ()
				if (ChildStatus == PromiseStatus.Cancelled) then
					(InstanceObject :: any):Cancel();
				end
			end);

			return;
		end

		Finalize(PromiseStatus.Resolved, ... );
	end

	local function Reject( ...: any): ()
		Finalize(PromiseStatus.Rejected, ... );
	end

	local function OnCancel(Hook: (() -> ())): (boolean)
		Ensurer.Rules({
			{ Hook, 'function' },
		});

		if (InstanceObject._Status == PromiseStatus.Cancelled) then
			pcall(Hook);

			return true;
		elseif (InstanceObject._Status == PromiseStatus.Started) then
			table.insert(InstanceObject._CancelHooks, Hook);
		end

		return false;
	end

	InstanceObject._Thread = task.spawn(function(): ()
		local Results = table.pack(xpcall(
			Executor,
			function(ErrorMessage: any): (string)
				return `{tostring(ErrorMessage)}\n{debug.traceback(nil, 2)}`;
			end,
			Resolve,
			Reject,
			OnCancel
		));

		if not Results[1] then
			Reject(table.unpack(Results, 2, Results.n));
		end
	end);

	return (InstanceObject :: any) :: PromiserObject;
end

function Promiser.Defer(
	Executor: ((Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((Hook: (() -> ())) -> (boolean))) -> ())
): (PromiserObject)
	Ensurer.Rules({
		{ Executor, 'function' },
	});

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;
		local DeferredThread: thread = task.defer(function(): ()
			if Cancelled then return end

			local Results = table.pack(xpcall(
				Executor,
				function(ErrorMessage: any): (string)
					return `{tostring(ErrorMessage)}\n{debug.traceback(nil, 2)}`;
				end,
				Resolve,
				Reject,
				OnCancel
			));

			if not Results[1] then
				Reject(table.unpack(Results, 2, Results.n));
			end
		end);

		OnCancel(function(): ()
			Cancelled = true;

			if (coroutine.running() ~= DeferredThread) and (coroutine.status(DeferredThread) ~= 'dead') then
				pcall(task.cancel, DeferredThread);
			end
		end);
	end);
end

function Promiser.Resolve( ...: any): (PromiserObject)
	local Captured = table.pack( ... );

	return Promiser.New(function(Resolve: (( ... any) -> ())): ()
		Resolve(table.unpack(Captured, 1, Captured.n));
	end);
end

function Promiser.Reject( ...: any): (PromiserObject)
	local Captured = table.pack( ... );

	return Promiser.New(function(_Resolve: any, Reject: (( ... any) -> ())): ()
		Reject(table.unpack(Captured, 1, Captured.n));
	end);
end

function Promiser.Try(Callback: (( ... any) -> ( ... any)), ...: any): (PromiserObject)
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	local Arguments = table.pack( ... );

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ())): ()
		local Results = table.pack(pcall(Callback, table.unpack(Arguments, 1, Arguments.n)));

		if Results[1] then
			Resolve(table.unpack(Results, 2, Results.n));
		else
			Reject(Results[2]);
		end
	end);
end

function Promiser.Delay(Seconds: number): (PromiserObject)
	Ensurer.Rules({
		{ Seconds, 'number' },
	});

	return Promiser.New(function(Resolve: (( ... any) -> ()), _Reject: any, OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;
		local StartTime: number = os.clock();

		local ScheduledThread: thread = task.delay(Seconds, function(): ()
			if not Cancelled then
				Resolve(os.clock() - StartTime);
			end
		end);

		OnCancel(function(): ()
			Cancelled = true;

			if (coroutine.status(ScheduledThread) ~= 'dead') then
				pcall(task.cancel, ScheduledThread);
			end
		end);
	end);
end

function Promiser.FromEvent(
	EventSignal:    any,
	Predicate:      (( ... any) -> (boolean))?,
	TimeoutSeconds: number?
): (PromiserObject)
	Ensurer.Assert(
		(typeof(EventSignal) == 'RBXScriptSignal') or ((typeof(EventSignal) == 'table') and (typeof(EventSignal.Connect) == 'function')),
		'Promiser.FromEvent expects an RBXScriptSignal or Signal with :Connect().'
	);
	Ensurer.Rules({
		{ Predicate, 'function?' },
		{ TimeoutSeconds, 'number?' },
	});

	local EventPromise = Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Connection: any = nil;
		local Settled: boolean = false;

		local function DisconnectEvent(): ()
			if Connection then
				local ActiveConnection = Connection;
				Connection = nil;
				pcall(function(): ()
					ActiveConnection:Disconnect();
				end);
			end
		end

		OnCancel(function(): ()
			Settled = true;
			DisconnectEvent();
		end);

		Connection = EventSignal:Connect(function( ...: any): ()
			if Settled then return end

			if Predicate then
				local Success: boolean, Matched: any = pcall(Predicate, ... );

				if not Success then
					Settled = true;
					DisconnectEvent();
					Reject(Matched);

					return;
				end

				if not Matched then return end
			end

			Settled = true;
			DisconnectEvent();
			Resolve( ... );
		end);
	end);

	if TimeoutSeconds and (TimeoutSeconds > 0.0) then
		return EventPromise:Timeout(TimeoutSeconds, 'Timed out waiting for event.');
	end

	return EventPromise;
end

function Promiser.Retry(
	Callback:     (( ... any) -> ( ... any)),
	Attempts:     number,
	DelaySeconds: number?,
	...:          any
): (PromiserObject)
	Ensurer.Rules({
		{ Callback, 'function' },
		{ Attempts, 'number' },
		{ DelaySeconds, 'number?' },
	});

	local TotalAttempts: number = math.max(1, math.floor(Attempts));
	local BaseDelay: number = math.max(0.0, (DelaySeconds or 0.0));
	local Arguments = table.pack( ... );

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;
		local ActivePromise: PromiserObject? = nil;
		local DelayPromise: PromiserObject? = nil;

		OnCancel(function(): ()
			Cancelled = true;

			if ActivePromise then
				ActivePromise:Cancel();
				ActivePromise = nil;
			end

			if DelayPromise then
				DelayPromise:Cancel();
				DelayPromise = nil;
			end
		end);

		local function ExecuteAttempt(AttemptNumber: number): ()
			if Cancelled then return end

			local AttemptPromise = Promiser.Try(Callback, table.unpack(Arguments, 1, Arguments.n));
			ActivePromise = AttemptPromise;

			AttemptPromise:AndThen(
				function( ...: any): ()
					ActivePromise = nil;
					Resolve( ... );
				end,
				function(ErrorReason: any): ()
					ActivePromise = nil;

					if Cancelled then return end

					if (AttemptNumber >= TotalAttempts) then
						Reject(ErrorReason);

						return;
					end

					if (BaseDelay > 0.0) then
						local WaitPromise = Promiser.Delay(BaseDelay * AttemptNumber);
						DelayPromise = WaitPromise;
						WaitPromise:AndThen(function(): ()
							DelayPromise = nil;
							ExecuteAttempt(AttemptNumber + 1);
						end);
					else
						ExecuteAttempt(AttemptNumber + 1);
					end
				end
			);
		end

		ExecuteAttempt(1);
	end);
end

function Promiser.All(Promises: { PromiserObject }): (PromiserObject)
	Ensurer.Rules({
		{ Promises, 'table' },
	});

	local TotalCount: number = #Promises;

	if (TotalCount == 0) then
		return Promiser.Resolve({ });
	end

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local ResolvedValues: { [number]: any } = table.create(TotalCount);
		local CompletedCount: number = 0;
		local Settled: boolean = false;

		OnCancel(function(): ()
			Settled = true;
			CancelList(Promises, nil);
		end);

		for Index: number = 1, TotalCount do
			local ChildPromise = Promises[Index];

			ChildPromise:AndThen(
				function(FirstValue: any): ()
					if Settled then return end

					ResolvedValues[Index] = FirstValue;
					CompletedCount += 1;

					if (CompletedCount == TotalCount) then
						Settled = true;
						Resolve(ResolvedValues);
					end
				end,
				function( ...: any): ()
					if Settled then return end

					Settled = true;
					CancelList(Promises, ChildPromise);
					Reject( ... );
				end
			);
		end
	end);
end

function Promiser.Any(Promises: { PromiserObject }): (PromiserObject)
	Ensurer.Rules({
		{ Promises, 'table' },
	});

	local TotalCount: number = #Promises;

	if (TotalCount == 0) then
		return Promiser.Reject('[Promiser] Promiser.Any() received an empty promise list.');
	end

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local RejectionReasons: { [number]: any } = table.create(TotalCount);
		local RejectedCount: number = 0;
		local Settled: boolean = false;

		OnCancel(function(): ()
			Settled = true;
			CancelList(Promises, nil);
		end);

		for Index: number = 1, TotalCount do
			local ChildPromise = Promises[Index];

			ChildPromise:AndThen(
				function( ...: any): ()
					if Settled then return end

					Settled = true;
					CancelList(Promises, ChildPromise);
					Resolve( ... );
				end,
				function(Reason: any): ()
					if Settled then return end

					RejectionReasons[Index] = Reason;
					RejectedCount += 1;

					if (RejectedCount == TotalCount) then
						Settled = true;
						Reject(RejectionReasons);
					end
				end
			);
		end
	end);
end

function Promiser.AllSettled(Promises: { PromiserObject }): (PromiserObject)
	Ensurer.Rules({
		{ Promises, 'table' },
	});

	local TotalCount: number = #Promises;

	if (TotalCount == 0) then
		return Promiser.Resolve({ });
	end

	return Promiser.New(function(Resolve: (( ... any) -> ()), _Reject: any, OnCancel: ((() -> ()) -> (boolean))): ()
		local Results: { SettledResult } = table.create(TotalCount);
		local CompletedCount: number = 0;

		OnCancel(function(): ()
			CancelList(Promises, nil);
		end);

		for Index: number = 1, TotalCount do
			local ChildPromise = Promises[Index];
			local ChildRecorded: boolean = false;

			local function RecordResult(Status: PromiseStatus, Value: any): ()
				if ChildRecorded then return end

				ChildRecorded = true;
				Results[Index] = { Status = Status, Value = Value };
				CompletedCount += 1;

				if (CompletedCount == TotalCount) then
					Resolve(Results);
				end
			end

			ChildPromise:AndThen(
				function(FirstValue: any): ()
					RecordResult(PromiseStatus.Resolved, FirstValue);
				end,
				function(ErrorValue: any): ()
					RecordResult(PromiseStatus.Rejected, ErrorValue);
				end
			):Finally(function(ChainStatus: PromiseStatus): ()
				if (ChainStatus == PromiseStatus.Cancelled) then
					RecordResult(PromiseStatus.Cancelled, nil);
				end
			end);
		end
	end);
end

function Promiser.Race(Promises: { PromiserObject }): (PromiserObject)
	Ensurer.Rules({
		{ Promises, 'table' },
	});

	local TotalCount: number = #Promises;

	if (TotalCount == 0) then
		return Promiser.Resolve(nil);
	end

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Settled: boolean = false;

		OnCancel(function(): ()
			Settled = true;
			CancelList(Promises, nil);
		end);

		for Index: number = 1, TotalCount do
			local ChildPromise = Promises[Index];

			ChildPromise:AndThen(
				function( ...: any): ()
					if Settled then return end

					Settled = true;
					CancelList(Promises, ChildPromise);
					Resolve( ... );
				end,
				function( ...: any): ()
					if Settled then return end

					Settled = true;
					CancelList(Promises, ChildPromise);
					Reject( ... );
				end
			);
		end
	end);
end

function Promiser:GetStatus(): (PromiseStatus)
	return self._Status;
end

function Promiser:IsPending(): (boolean)
	return (self._Status == PromiseStatus.Started);
end

function Promiser:IsResolved(): (boolean)
	return (self._Status == PromiseStatus.Resolved);
end

function Promiser:IsRejected(): (boolean)
	return (self._Status == PromiseStatus.Rejected);
end

function Promiser:IsCancelled(): (boolean)
	return (self._Status == PromiseStatus.Cancelled);
end

function Promiser:Cancel(): ()
	if (self._Status ~= PromiseStatus.Started) then return end

	self._Status = PromiseStatus.Cancelled;
	self._Unhandled = false;

	if self._Thread and (coroutine.running() ~= self._Thread) and (coroutine.status(self._Thread) ~= 'dead') then
		pcall(task.cancel, self._Thread);
	end

	local CancelHooks = self._CancelHooks;
	self._CancelHooks = { };

	for _: number, Hook in CancelHooks do
		pcall(Hook);
	end

	local Handlers = self._Queued;
	self._Queued = { };

	for _: number, Handler in Handlers do
		task.spawn(Handler);
	end
end

function Promiser:AndThen(
	OnResolve: (( ... any) -> ( ... any))?,
	OnReject:  (( ... any) -> ( ... any))?
): (PromiserObject)
	self._Unhandled = false;
	self._ActiveConsumers += 1;

	local ConsumerReleased: boolean = false;

	local function ReleaseConsumer(CancelParentIfUnused: boolean): ()
		if ConsumerReleased then return end

		ConsumerReleased = true;
		self._ActiveConsumers = math.max(0, (self._ActiveConsumers - 1));

		if CancelParentIfUnused and (self._ActiveConsumers == 0) then
			self:Cancel();
		end
	end

	local ChildPromise: PromiserObject;

	ChildPromise = Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local function Dispatch(): ()
			ReleaseConsumer(false);

			local CurrentStatus: PromiseStatus = self._Status;

			if (CurrentStatus == PromiseStatus.Cancelled) then
				if ChildPromise then
					ChildPromise:Cancel();
				end

				return;
			end

			local Handler: (( ... any) -> ( ... any))? = nil;

			if (CurrentStatus == PromiseStatus.Resolved) then
				Handler = OnResolve;
			elseif (CurrentStatus == PromiseStatus.Rejected) then
				Handler = OnReject;
			end

			local StoredValues = self._Values;

			if not Handler then
				if (CurrentStatus == PromiseStatus.Resolved) then
					if StoredValues then
						Resolve(table.unpack(StoredValues, 1, StoredValues.n));
					else
						Resolve();
					end
				else
					if StoredValues then
						Reject(table.unpack(StoredValues, 1, StoredValues.n));
					else
						Reject();
					end
				end

				return;
			end

			local Results = StoredValues
				and table.pack(pcall(Handler, table.unpack(StoredValues, 1, StoredValues.n)))
				or table.pack(pcall(Handler));

			if Results[1] then
				Resolve(table.unpack(Results, 2, Results.n));
			else
				Reject(Results[2]);
			end
		end

		OnCancel(function(): ()
			ReleaseConsumer(true);
		end);

		if (self._Status == PromiseStatus.Started) then
			table.insert(self._Queued, Dispatch);
		else
			task.defer(Dispatch);
		end
	end);

	return ChildPromise;
end

function Promiser:Then(
	OnResolve: (( ... any) -> ( ... any))?,
	OnReject:  (( ... any) -> ( ... any))?
): (PromiserObject)
	return self:AndThen(OnResolve, OnReject);
end

function Promiser:Tap(OnResolve: (( ... any) -> ())): (PromiserObject)
	Ensurer.Rules({
		{ OnResolve, 'function' },
	});

	return self:AndThen(function( ...: any): ( ... any)
		local Captured = table.pack( ... );
		local TapResult = OnResolve(table.unpack(Captured, 1, Captured.n));

		if Promiser.Is(TapResult) then
			return (TapResult :: PromiserObject):AndThen(function(): ( ... any)
				return table.unpack(Captured, 1, Captured.n);
			end);
		end

		return table.unpack(Captured, 1, Captured.n);
	end, nil);
end

function Promiser:Catch(OnReject: (( ... any) -> ( ... any))): (PromiserObject)
	Ensurer.Rules({
		{ OnReject, 'function' },
	});

	return self:AndThen(nil, OnReject);
end

function Promiser:Timeout(Seconds: number, RejectionValue: any?): (PromiserObject)
	Ensurer.Rules({
		{ Seconds, 'number' },
	});

	local TimerPromise = Promiser.Delay(Seconds):AndThen(function(): (PromiserObject)
		return Promiser.Reject(RejectionValue or `Timed out after {Seconds}s.`);
	end);

	return Promiser.Race({ self, TimerPromise });
end

function Promiser:Finally(OnFinally: ((PromiseStatus) -> ( ... any))): (PromiserObject)
	Ensurer.Rules({
		{ OnFinally, 'function' },
	});

	self._Unhandled = false;
	self._ActiveConsumers += 1;

	local ConsumerReleased: boolean = false;

	local function ReleaseConsumer(CancelParentIfUnused: boolean): ()
		if ConsumerReleased then return end

		ConsumerReleased = true;
		self._ActiveConsumers = math.max(0, (self._ActiveConsumers - 1));

		if CancelParentIfUnused and (self._ActiveConsumers == 0) then
			self:Cancel();
		end
	end

	local ChildPromise: PromiserObject;

	ChildPromise = Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local function Dispatch(): ()
			ReleaseConsumer(false);

			local CurrentStatus: PromiseStatus = self._Status;
			local StoredValues = self._Values;
			local Success: boolean, HookResult: any = pcall(OnFinally, CurrentStatus);

			if not Success then
				Reject(HookResult);

				return;
			end

			local function PropagateOutcome(): ()
				if (CurrentStatus == PromiseStatus.Resolved) then
					if StoredValues then
						Resolve(table.unpack(StoredValues, 1, StoredValues.n));
					else
						Resolve();
					end
				elseif (CurrentStatus == PromiseStatus.Rejected) then
					if StoredValues then
						Reject(table.unpack(StoredValues, 1, StoredValues.n));
					else
						Reject();
					end
				elseif ChildPromise then
					ChildPromise:Cancel();
				end
			end

			if Promiser.Is(HookResult) then
				(HookResult :: PromiserObject):AndThen(PropagateOutcome, Reject):Finally(function(HookStatus: PromiseStatus): ()
					if (HookStatus == PromiseStatus.Cancelled) and ChildPromise then
						ChildPromise:Cancel();
					end
				end);
			else
				PropagateOutcome();
			end
		end

		OnCancel(function(): ()
			ReleaseConsumer(true);
		end);

		if (self._Status == PromiseStatus.Started) then
			table.insert(self._Queued, Dispatch);
		else
			task.defer(Dispatch);
		end
	end);

	return ChildPromise;
end

function Promiser:AwaitStatus(): (PromiseStatus, ... any)
	if (self._Status == PromiseStatus.Started) then
		local WaitingThread: thread = coroutine.running();

		table.insert(self._Queued, function(): ()
			if (coroutine.status(WaitingThread) == 'suspended') then
				task.spawn(WaitingThread);
			end
		end);

		coroutine.yield();
	end

	self._Unhandled = false;

	local CurrentStatus: PromiseStatus = self._Status;
	local StoredValues = self._Values;

	if (CurrentStatus == PromiseStatus.Cancelled) then
		return PromiseStatus.Cancelled, PromiseStatus.Cancelled;
	end

	if StoredValues then
		return CurrentStatus, table.unpack(StoredValues, 1, StoredValues.n);
	end

	return CurrentStatus;
end

function Promiser:Await(): (boolean, ... any)
	local Results = table.pack(self:AwaitStatus());
	local Status: PromiseStatus = Results[1];

	if (Status == PromiseStatus.Resolved) then
		return true, table.unpack(Results, 2, Results.n);
	end

	return false, table.unpack(Results, 2, Results.n);
end

function Promiser:Expect(): ( ... any)
	local Results = table.pack(self:AwaitStatus());
	local Status: PromiseStatus = Results[1];

	if (Status == PromiseStatus.Resolved) then
		return table.unpack(Results, 2, Results.n);
	end

	error(tostring(Results[2] or `Promise ended with status '{tostring(Status)}'.`), 2);
end



local function CreateSettledRaw(TargetStatus: PromiseStatus, ...: any): (PromiserObject)
	local InstanceObject = {
		_Status          = TargetStatus,
		_Values          = table.pack( ... ),
		_Queued          = { } :: { (() -> ()) },
		_CancelHooks     = { } :: { (() -> ()) },
		_Thread          = nil :: thread?,
		_ActiveConsumers = 0,
		_Unhandled       = false,
	};

	setmetatable(InstanceObject, Promiser);

	return (InstanceObject :: any) :: PromiserObject;
end

Promiser.Raw = table.freeze({
	Resolve = function( ...: any): (PromiserObject)
		return CreateSettledRaw(PromiseStatus.Resolved, ... );
	end,
	Reject = function( ...: any): (PromiserObject)
		return CreateSettledRaw(PromiseStatus.Rejected, ... );
	end,
	Try = function(Callback: (( ... any) -> ( ... any)), ...: any): (PromiserObject)
		local Results = table.pack(pcall(Callback, ... ));

		if Results[1] then
			return CreateSettledRaw(PromiseStatus.Resolved, table.unpack(Results, 2, Results.n));
		end

		return CreateSettledRaw(PromiseStatus.Rejected, Results[2]);
	end,
});

Nester.AttachClassIndex(Promiser, {
	ComputedProperties = {
		Status = function(Target: any): (PromiseStatus)
			return Target._Status;
		end,
		Pending = function(Target: any): (boolean)
			return (Target._Status == PromiseStatus.Started);
		end,
		Resolved = function(Target: any): (boolean)
			return (Target._Status == PromiseStatus.Resolved);
		end,
		Rejected = function(Target: any): (boolean)
			return (Target._Status == PromiseStatus.Rejected);
		end,
		Cancelled = function(Target: any): (boolean)
			return (Target._Status == PromiseStatus.Cancelled);
		end,
	},
});



return Promiser;
