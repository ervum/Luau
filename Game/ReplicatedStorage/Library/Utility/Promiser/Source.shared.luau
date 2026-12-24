--!strict

---> Cancellable asynchronous Promise implementation with consumer-safe cancellation, Race/All cleanup, AllSettled, and Logger diagnostics.

local Promiser = { };
Promiser.__index = Promiser;



export type PromiseStatus = 'Started' | 'Resolved' | 'Rejected' | 'Cancelled';

export type SettledResult = {
	Status: PromiseStatus,
	Value:  any,
};

export type PromiserObject = {
	AndThen:   ((self: PromiserObject, OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?) -> (PromiserObject)),
	Catch:     ((self: PromiserObject, OnReject: (( ... any) -> ( ... any))) -> (PromiserObject)),
	Finally:   ((self: PromiserObject, OnFinally: ((PromiseStatus) -> ( ... any))) -> (PromiserObject)),
	Await:     ((self: PromiserObject) -> (boolean, ... any)),
	Cancel:    ((self: PromiserObject) -> ()),
	GetStatus: ((self: PromiserObject) -> (PromiseStatus)),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;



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
		_Status          = 'Started' :: PromiseStatus,
		_Values          = nil :: { n: number, [number]: any }?,
		_Queued          = { } :: { (() -> ()) },
		_CancelHooks     = { } :: { (() -> ()) },
		_Thread          = nil :: thread?,
		_ActiveConsumers = 0,
		_Unhandled       = true,
	};

	setmetatable(InstanceObject, Promiser);

	local function Finalize(NewStatus: PromiseStatus, ...: any): ()
		if (InstanceObject._Status ~= 'Started') then return end

		InstanceObject._Status = NewStatus;
		InstanceObject._Values = table.pack( ... );

		local Handlers = InstanceObject._Queued;
		InstanceObject._Queued = { };

		for _: number, Handler in Handlers do
			task.spawn(Handler);
		end

		if (NewStatus == 'Rejected') and InstanceObject._Unhandled and (#Handlers == 0) then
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
		if (InstanceObject._Status ~= 'Started') then return end

		local FirstValue: any = select(1, ... );

		if Promiser.Is(FirstValue) then
			if (FirstValue == InstanceObject) then
				Finalize('Rejected', '[Promiser] Cannot resolve a promise with itself.');

				return;
			end

			local ChildPromise = FirstValue :: PromiserObject;

			ChildPromise:AndThen(
				function( ...: any): ()
					Finalize('Resolved', ... );
				end,
				function( ...: any): ()
					Finalize('Rejected', ... );
				end
			):Finally(function(ChildStatus: PromiseStatus): ()
				if (ChildStatus == 'Cancelled') then
					(InstanceObject :: any):Cancel();
				end
			end);

			return;
		end

		Finalize('Resolved', ... );
	end

	local function Reject( ...: any): ()
		Finalize('Rejected', ... );
	end

	local function OnCancel(Hook: (() -> ())): (boolean)
		Ensurer.Rules({
			{ Hook, 'function' },
		});

		if (InstanceObject._Status == 'Cancelled') then
			pcall(Hook);

			return true;
		elseif (InstanceObject._Status == 'Started') then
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
					RecordResult('Resolved', FirstValue);
				end,
				function(ErrorValue: any): ()
					RecordResult('Rejected', ErrorValue);
				end
			):Finally(function(ChainStatus: PromiseStatus): ()
				if (ChainStatus == 'Cancelled') then
					RecordResult('Cancelled', nil);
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

function Promiser:Cancel(): ()
	if (self._Status ~= 'Started') then return end

	self._Status = 'Cancelled';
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

			if (CurrentStatus == 'Cancelled') then
				if ChildPromise then
					ChildPromise:Cancel();
				end

				return;
			end

			local Handler = (CurrentStatus == 'Resolved') and OnResolve or OnReject;
			local StoredValues = self._Values;

			if not Handler then
				if (CurrentStatus == 'Resolved') then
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

		if (self._Status == 'Started') then
			table.insert(self._Queued, Dispatch);
		else
			task.defer(Dispatch);
		end
	end);

	return ChildPromise;
end

function Promiser:Catch(OnReject: (( ... any) -> ( ... any))): (PromiserObject)
	Ensurer.Rules({
		{ OnReject, 'function' },
	});

	return self:AndThen(nil, OnReject);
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
				if (CurrentStatus == 'Resolved') then
					if StoredValues then
						Resolve(table.unpack(StoredValues, 1, StoredValues.n));
					else
						Resolve();
					end
				elseif (CurrentStatus == 'Rejected') then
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
					if (HookStatus == 'Cancelled') and ChildPromise then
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

		if (self._Status == 'Started') then
			table.insert(self._Queued, Dispatch);
		else
			task.defer(Dispatch);
		end
	end);

	return ChildPromise;
end

function Promiser:Await(): (boolean, ... any)
	if (self._Status == 'Started') then
		local WaitingThread: thread = coroutine.running();

		table.insert(self._Queued, function(): ()
			if (coroutine.status(WaitingThread) == 'suspended') then
				task.spawn(WaitingThread);
			end
		end);

		coroutine.yield();
	end

	self._Unhandled = false;

	local StoredValues = self._Values;

	if (self._Status == 'Resolved') then
		if StoredValues then
			return true, table.unpack(StoredValues, 1, StoredValues.n);
		end

		return true;
	elseif (self._Status == 'Rejected') then
		if StoredValues then
			return false, table.unpack(StoredValues, 1, StoredValues.n);
		end

		return false;
	end

	return false, 'Cancelled';
end



return Promiser;