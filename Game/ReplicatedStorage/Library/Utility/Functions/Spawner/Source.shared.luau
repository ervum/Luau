--!strict

---> Asynchronous task spawner and concurrency toolkit unifying Promiser chaining, cancellable delays/defers, event/predicate waiting, backoff retries, bounded batching, and auto-pruning scoped task groups.

local Spawner = { };

local TaskScopeClass = { };
TaskScopeClass.__index = TaskScopeClass;



export type RetryOptions = {
	Attempts:      number?,
	BaseDelay:     number?,
	BackoffFactor: number?,
	ShouldRetry:   ((ErrorReason: any, AttemptNumber: number) -> (boolean))?,
};

export type BatchOptions = {
	MaximumConcurrency:  number?,
	BatchSize:           number?,
	YieldBetweenBatches: boolean?,
	StaggerSeconds:      number?,
};

export type TaskScopeObject = {
	RunningCount:  number,
	ChildCount:    number,
	Destroyed:     boolean,
	Raw:           any,
	Spawn:         ((self: TaskScopeObject, Callback: (( ... any) -> ( ... any)), ... any) -> (any)),
	Defer:         ((self: TaskScopeObject, Callback: (( ... any) -> ( ... any)), ... any) -> (any)),
	Delay:         ((self: TaskScopeObject, Seconds: number, Callback: (( ... any) -> ( ... any))?, ... any) -> (any)),
	WaitFor:       ((self: TaskScopeObject, Predicate: (() -> (any)), TimeoutSeconds: number?, PollInterval: number?) -> (any)),
	FromEvent:     ((self: TaskScopeObject, EventSignal: any, Predicate: (( ... any) -> (boolean))?, TimeoutSeconds: number?) -> (any)),
	Retry:         ((self: TaskScopeObject, Callback: (( ... any) -> ( ... any)), Options: RetryOptions?, ... any) -> (any)),
	Repeat:        ((self: TaskScopeObject, IntervalSeconds: number, Callback: ((number) -> ()), SignalType: string?) -> (any)),
	Track:         ((self: TaskScopeObject, TargetPromise: any) -> (any)),
	CreateChild:   ((self: TaskScopeObject) -> (TaskScopeObject)),
	GetChildCount: ((self: TaskScopeObject) -> (number)),
	ActiveCount:   ((self: TaskScopeObject) -> (number)),
	CancelAll:     ((self: TaskScopeObject) -> (TaskScopeObject)),
	Destroy:       ((self: TaskScopeObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;
local Promiser = Library.Module.Promiser;
local Janitor = Library.Module.Janitor;
local Pulse = Library.Module.Pulse;
local Ensurer = Library.Module.Ensurer;



function Spawner.Run(Callback: (( ... any) -> ( ... any)), ...: any): (any)
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	local Arguments = table.pack( ... );

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;
		local WorkerThread: thread = task.spawn(function(): ()
			local Results = table.pack(xpcall(
				Callback,
				function(ErrorMessage: any): (string)
					return `{tostring(ErrorMessage)}\n{debug.traceback(nil, 2)}`;
				end,
				table.unpack(Arguments, 1, Arguments.n)
			));

			if Cancelled then return end

			if Results[1] then
				Resolve(table.unpack(Results, 2, Results.n));
			else
				Reject(table.unpack(Results, 2, Results.n));
			end
		end);

		OnCancel(function(): ()
			Cancelled = true;

			if (coroutine.running() ~= WorkerThread) and (coroutine.status(WorkerThread) ~= 'dead') then
				pcall(task.cancel, WorkerThread);
			end
		end);
	end);
end

function Spawner.Spawn(Callback: (( ... any) -> ( ... any)), ...: any): (any)
	return Spawner.Run(Callback, ... );
end

function Spawner.Defer(Callback: (( ... any) -> ( ... any)), ...: any): (any)
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	local Arguments = table.pack( ... );

	return Promiser.Defer(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ())): ()
		local Results = table.pack(pcall(Callback, table.unpack(Arguments, 1, Arguments.n)));

		if Results[1] then
			Resolve(table.unpack(Results, 2, Results.n));
		else
			Reject(Results[2]);
		end
	end);
end

function Spawner.Delay(Seconds: number, Callback: (( ... any) -> ( ... any))?, ...: any): (any)
	Ensurer.Rules({
		{ Seconds, 'number' },
		{ Callback, 'function?' },
	});

	local DelayPromise = Promiser.Delay(Seconds);

	if not Callback then
		return DelayPromise;
	end

	local Arguments = table.pack( ... );

	return DelayPromise:Then(function(): ( ... any)
		return Callback(table.unpack(Arguments, 1, Arguments.n));
	end);
end

function Spawner.Wrap(Callback: (( ... any) -> ( ... any))): (( ... any) -> (any))
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	return function( ...: any): (any)
		return Spawner.Run(Callback, ... );
	end;
end

function Spawner.FromEvent(EventSignal: any, Predicate: (( ... any) -> (boolean))?, TimeoutSeconds: number?): (any)
	return Promiser.FromEvent(EventSignal, Predicate, TimeoutSeconds);
end

function Spawner.WaitFor(Predicate: (() -> (any)), TimeoutSeconds: number?, PollInterval: number?): (any)
	Ensurer.Rules({
		{ Predicate, 'function' },
		{ TimeoutSeconds, 'number?' },
		{ PollInterval, 'number?' },
	});

	local ImmediateSuccess: boolean, ImmediateValue: any = pcall(Predicate);

	if not ImmediateSuccess then
		return Promiser.Reject(ImmediateValue);
	end

	if ImmediateValue then
		return Promiser.Resolve(ImmediateValue);
	end

	local ResolvedPoll: number = math.max(0.0, (PollInterval or 0.03));

	local WaitPromise = Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Settled: boolean = false;
		local PollHandle: any = nil;

		OnCancel(function(): ()
			Settled = true;

			if PollHandle then
				PollHandle:Stop();
				PollHandle = nil;
			end
		end);

		PollHandle = Pulse.Start({
			Method = function(): ()
				if Settled then return end

				local Success: boolean, Value: any = pcall(Predicate);

				if not Success then
					Settled = true;

					if PollHandle then
						PollHandle:Stop();
						PollHandle = nil;
					end

					Reject(Value);

					return;
				end

				if Value then
					Settled = true;

					if PollHandle then
						PollHandle:Stop();
						PollHandle = nil;
					end

					Resolve(Value);
				end
			end,
			Await      = ResolvedPoll,
			SignalType = 'Heartbeat',
		});
	end);

	if TimeoutSeconds and (TimeoutSeconds > 0.0) then
		return WaitPromise:Timeout(TimeoutSeconds, `Spawner.WaitFor timed out after {TimeoutSeconds}s.`);
	end

	return WaitPromise;
end

function Spawner.Retry(Callback: (( ... any) -> ( ... any)), Options: RetryOptions?, ...: any): (any)
	Ensurer.Rules({
		{ Callback, 'function' },
		{ Options, 'table?' },
	});

	local ResolvedOptions: RetryOptions = Options or { };
	local TotalAttempts: number = math.max(1, math.floor(ResolvedOptions.Attempts or 3));
	local BaseDelay: number = math.max(0.0, (ResolvedOptions.BaseDelay or 0.5));
	local BackoffFactor: number = math.max(1.0, (ResolvedOptions.BackoffFactor or 2.0));
	local ShouldRetry = ResolvedOptions.ShouldRetry;
	local Arguments = table.pack( ... );

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;
		local ActivePromise: any = nil;
		local WaitPromise: any = nil;

		OnCancel(function(): ()
			Cancelled = true;

			if ActivePromise then
				ActivePromise:Cancel();
				ActivePromise = nil;
			end

			if WaitPromise then
				WaitPromise:Cancel();
				WaitPromise = nil;
			end
		end);

		local function Attempt(AttemptNumber: number): ()
			if Cancelled then return end

			local Current = Spawner.Run(Callback, table.unpack(Arguments, 1, Arguments.n));
			ActivePromise = Current;

			Current:Then(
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

					if ShouldRetry then
						local CheckSucceeded: boolean, AllowRetry: any = pcall(ShouldRetry, ErrorReason, AttemptNumber);

						if not CheckSucceeded or not AllowRetry then
							Reject(ErrorReason);

							return;
						end
					end

					local DelayDuration: number = (BaseDelay * (BackoffFactor ^ (AttemptNumber - 1)));

					if (DelayDuration > 0.0) then
						local DelayHandle = Promiser.Delay(DelayDuration);
						WaitPromise = DelayHandle;
						DelayHandle:Then(function(): ()
							WaitPromise = nil;
							Attempt(AttemptNumber + 1);
						end);
					else
						Attempt(AttemptNumber + 1);
					end
				end
			);
		end

		Attempt(1);
	end);
end

function Spawner.Batch<T>(
	Items:   { T },
	Worker:  ((Item: T, Index: number) -> ( ... any)),
	Options: BatchOptions?
): (any)
	Ensurer.Rules({
		{ Items, 'table' },
		{ Worker, 'function' },
		{ Options, 'table?' },
	});

	local TotalItems: number = #Items;

	if (TotalItems == 0) then
		return Promiser.Resolve({ });
	end

	local ResolvedOptions: BatchOptions = Options or { };
	local MaximumConcurrency: number = math.max(1, math.floor(ResolvedOptions.MaximumConcurrency or 0));
	local BatchSize: number = math.max(1, math.floor(ResolvedOptions.BatchSize or 32));
	local YieldBetweenBatches: boolean = (ResolvedOptions.YieldBetweenBatches ~= false);
	local StaggerSeconds: number = math.max(0.0, (ResolvedOptions.StaggerSeconds or 0.0));

	---> Bounded concurrent worker pool mode when MaximumConcurrency is explicitly provided.
	if (ResolvedOptions.MaximumConcurrency ~= nil) then
		return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
			local Results: { [number]: any } = table.create(TotalItems);
			local ActivePromises: { [any]: boolean } = { };
			local NextIndex: number = 1;
			local CompletedCount: number = 0;
			local Settled: boolean = false;

			local function CancelAllActive(): ()
				for ActivePromise in table.clone(ActivePromises) do
					ActivePromise:Cancel();
				end

				table.clear(ActivePromises);
			end

			OnCancel(function(): ()
				Settled = true;
				CancelAllActive();
			end);

			local function LaunchNext(): ()
				if Settled or (NextIndex > TotalItems) then return end

				local CurrentIndex: number = NextIndex;
				NextIndex += 1;

				local ItemPromise = Spawner.Run(Worker, Items[CurrentIndex], CurrentIndex);
				ActivePromises[ItemPromise] = true;

				ItemPromise:Then(
					function(FirstResult: any): ()
						ActivePromises[ItemPromise] = nil;

						if Settled then return end

						Results[CurrentIndex] = FirstResult;
						CompletedCount += 1;

						if (CompletedCount == TotalItems) then
							Settled = true;
							Resolve(Results);
						else
							LaunchNext();
						end
					end,
					function(ErrorReason: any): ()
						ActivePromises[ItemPromise] = nil;

						if Settled then return end

						Settled = true;
						CancelAllActive();
						Reject(ErrorReason);
					end
				);
			end

			local InitialWorkers: number = math.min(MaximumConcurrency, TotalItems);

			for _: number = 1, InitialWorkers do
				LaunchNext();
			end
		end);
	end

	---> Frame-budgeted sequential batching / staggered execution mode.
	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;
		local Results: { [number]: any } = table.create(TotalItems);

		local WorkerThread: thread = task.spawn(function(): ()
			for Index: number = 1, TotalItems do
				if Cancelled then return end

				local Success: boolean, Value: any = pcall(Worker, Items[Index], Index);

				if not Success then
					Reject(Value);

					return;
				end

				if Promiser.Is(Value) then
					local Succeeded: boolean, Unpacked: any = (Value :: any):Await();

					if Cancelled then return end

					if not Succeeded then
						Reject(Unpacked);

						return;
					end

					Results[Index] = Unpacked;
				else
					Results[Index] = Value;
				end

				if (StaggerSeconds > 0.0) and (Index < TotalItems) then
					task.wait(StaggerSeconds);
				elseif YieldBetweenBatches and ((Index % BatchSize) == 0) and (Index < TotalItems) then
					task.wait();
				end
			end

			if not Cancelled then
				Resolve(Results);
			end
		end);

		OnCancel(function(): ()
			Cancelled = true;

			if (coroutine.running() ~= WorkerThread) and (coroutine.status(WorkerThread) ~= 'dead') then
				pcall(task.cancel, WorkerThread);
			end
		end);
	end);
end

local function RunUnchecked(Callback: (( ... any) -> ( ... any)), ...: any): (any)
	local Arguments = table.pack( ... );

	return Promiser.New(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;
		local WorkerThread: thread = task.spawn(function(): ()
			local Results = table.pack(pcall(Callback, table.unpack(Arguments, 1, Arguments.n)));

			if Cancelled then return end

			if Results[1] then
				Resolve(table.unpack(Results, 2, Results.n));
			else
				Reject(table.unpack(Results, 2, Results.n));
			end
		end);

		OnCancel(function(): ()
			Cancelled = true;

			if (coroutine.running() ~= WorkerThread) and (coroutine.status(WorkerThread) ~= 'dead') then
				pcall(task.cancel, WorkerThread);
			end
		end);
	end);
end

local function CreateScopeWithJanitor(BackingJanitor: any, ParentScope: any?): (TaskScopeObject)
	local ScopeObject = {
		_Janitor     = BackingJanitor,
		_ParentScope = ParentScope,
		_ChildScopes = { },
		_NextKey     = 0,
		_LiveCount   = 0,
		_Destroyed   = false,
	};

	setmetatable(ScopeObject, TaskScopeClass);

	return (ScopeObject :: any) :: TaskScopeObject;
end

function Spawner.CreateScope(): (TaskScopeObject)
	return CreateScopeWithJanitor(Janitor.New(), nil);
end



function TaskScopeClass:Track(TargetPromise: any): (any)
	Ensurer.Assert(Promiser.Is(TargetPromise), 'TaskScope:Track() expects a PromiserObject.');

	if self._Destroyed then
		TargetPromise:Cancel();

		return TargetPromise;
	end

	self._NextKey += 1;

	local Key: string = `Task_{self._NextKey}`;
	local Released: boolean = false;

	local function ReleaseKey(): ()
		if Released then return end

		Released = true;
		self._LiveCount = math.max(0, (self._LiveCount - 1));
		self._Janitor:RemoveNoClean(Key);
	end

	self._LiveCount += 1;
	self._Janitor:Add(function(): ()
		if not Released then
			Released = true;
			self._LiveCount = math.max(0, (self._LiveCount - 1));
			TargetPromise:Cancel();
		end
	end, true, Key);

	TargetPromise:Finally(function(): ()
		ReleaseKey();
	end);

	return TargetPromise;
end

function TaskScopeClass:Spawn(Callback: (( ... any) -> ( ... any)), ...: any): (any)
	return self:Track(Spawner.Run(Callback, ... ));
end

function TaskScopeClass:Defer(Callback: (( ... any) -> ( ... any)), ...: any): (any)
	return self:Track(Spawner.Defer(Callback, ... ));
end

function TaskScopeClass:Delay(Seconds: number, Callback: (( ... any) -> ( ... any))?, ...: any): (any)
	return self:Track(Spawner.Delay(Seconds, Callback, ... ));
end

function TaskScopeClass:WaitFor(Predicate: (() -> (any)), TimeoutSeconds: number?, PollInterval: number?): (any)
	return self:Track(Spawner.WaitFor(Predicate, TimeoutSeconds, PollInterval));
end

function TaskScopeClass:FromEvent(EventSignal: any, Predicate: (( ... any) -> (boolean))?, TimeoutSeconds: number?): (any)
	return self:Track(Spawner.FromEvent(EventSignal, Predicate, TimeoutSeconds));
end

function TaskScopeClass:Retry(Callback: (( ... any) -> ( ... any)), Options: RetryOptions?, ...: any): (any)
	return self:Track(Spawner.Retry(Callback, Options, ... ));
end

function TaskScopeClass:Repeat(IntervalSeconds: number, Callback: ((number) -> ()), SignalType: string?): (any)
	Ensurer.Rules({
		{ IntervalSeconds, 'number' },
		{ Callback, 'function' },
		{ SignalType, 'string?' },
	});

	if self._Destroyed then
		return nil;
	end

	local Handle = Pulse.Start({
		Method        = Callback,
		Await         = IntervalSeconds,
		SignalType    = SignalType or 'Heartbeat',
		PassDeltaTime = { true },
	});

	self._NextKey += 1;
	self._Janitor:Add(Handle, 'Stop', `Repeat_{self._NextKey}`);

	return Handle;
end

function TaskScopeClass:CreateChild(): (TaskScopeObject)
	if self._Destroyed then
		local DeadChild = CreateScopeWithJanitor(Janitor.New(), nil);
		DeadChild:Destroy();

		return DeadChild;
	end

	local ChildJanitor = self._Janitor:CreateChild();
	local ChildScope = CreateScopeWithJanitor(ChildJanitor, self);

	self._ChildScopes[ChildScope] = true;
	ChildJanitor:Add(function(): ()
		(ChildScope :: any)._Destroyed = true;
		(ChildScope :: any)._LiveCount = 0;
		self._ChildScopes[ChildScope] = nil;
	end, true);

	return ChildScope;
end

function TaskScopeClass:GetChildCount(): (number)
	local Count: number = 0;

	for _: any in self._ChildScopes do
		Count += 1;
	end

	return Count;
end

function TaskScopeClass:ActiveCount(): (number)
	return self._LiveCount;
end

function TaskScopeClass:CancelAll(): (TaskScopeObject)
	for ChildScope in table.clone(self._ChildScopes) do
		ChildScope:CancelAll();
	end

	self._Janitor:Cleanup();
	table.clear(self._ChildScopes);
	self._LiveCount = 0;

	return self;
end

function TaskScopeClass:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;

	if self._ParentScope then
		self._ParentScope._ChildScopes[self] = nil;
		self._ParentScope = nil;
	end

	for ChildScope in table.clone(self._ChildScopes) do
		ChildScope:Destroy();
	end

	table.clear(self._ChildScopes);
	self:CancelAll();
	self._Janitor:Destroy();
end

local TaskScopeRaw = { };

function TaskScopeRaw:Spawn(Callback: (( ... any) -> ( ... any)), ...: any): (any)
	local Target = self._Target or self;

	return Target:Track(RunUnchecked(Callback, ... ));
end

function TaskScopeRaw:Delay(Seconds: number, Callback: (( ... any) -> ( ... any))?, ...: any): (any)
	local Target = self._Target or self;
	local DelayPromise = Promiser.Delay(Seconds);

	if not Callback then
		return Target:Track(DelayPromise);
	end

	local Arguments = table.pack( ... );

	return Target:Track(DelayPromise:Then(function(): ( ... any)
		return Callback(table.unpack(Arguments, 1, Arguments.n));
	end));
end

Nester.AttachClassIndex(TaskScopeClass, {
	RawMethods = TaskScopeRaw,
	ComputedProperties = {
		RunningCount = function(Target: any): (number)
			return Target._LiveCount;
		end,
		ChildCount = function(Target: any): (number)
			return Target:GetChildCount();
		end,
		Destroyed = function(Target: any): (boolean)
			return Target._Destroyed;
		end,
	},
});

Spawner.Raw = table.freeze({
	Run   = RunUnchecked,
	Spawn = task.spawn,
	Defer = task.defer,
	Delay = task.delay,
});



setmetatable(Spawner, {
	__call = function(_TargetTable: any, Callback: (( ... any) -> ( ... any)), ...: any): (any)
		return Spawner.Run(Callback, ... );
	end,
});



return Spawner;
