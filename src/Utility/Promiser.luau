--!strict

export type PromiseStatus = 'Started' | 'Resolved' | 'Rejected' | 'Cancelled';

export type PromiserObject = {
	andThen:   ((self: PromiserObject, OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?) -> (PromiserObject)),
	catch:     ((self: PromiserObject, OnReject: (( ... any) -> ( ... any))) -> (PromiserObject)),
	finally:   ((self: PromiserObject, OnFinally: ((PromiseStatus) -> ( ... any))) -> (PromiserObject)),
	await:     ((self: PromiserObject) -> (boolean, ... any)),
	cancel:    ((self: PromiserObject) -> ()),
	getStatus: ((self: PromiserObject) -> (PromiseStatus)),
};

local Promiser: { [string?]: any } = { };
Promiser.__index = Promiser;



local function PackVariadic( ...: any): ({ n: number, [number?]: any })
	return { n = select('#', ... ), ... };
end

local function UnpackPacked(Packed: { n: number, [number?]: any }): ( ... any)
	return table.unpack(Packed, 1, Packed.n);
end



function Promiser.Is(Candidate: any): (boolean)
	return ((typeof(Candidate) == 'table') and (getmetatable(Candidate) == Promiser));
end

function Promiser.new(Executor: ((Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((Hook: (() -> ())) -> (boolean))) -> ())): (PromiserObject)
	local InstanceObject: { [string?]: any } = {
		_Status      = 'Started',
		_Values      = nil,
		_Queued      = { },
		_CancelHooks = { },
		_Parent      = nil,
		_Thread      = nil,
		_Unhandled   = true,
	};

	setmetatable(InstanceObject, Promiser);

	local function Finalize(NewStatus: PromiseStatus, ...: any): ()
		if ((InstanceObject._Status) ~= 'Started') then return end

		InstanceObject._Status = NewStatus;
		InstanceObject._Values = PackVariadic( ... );

		local Handlers: { [number?]: (( ... any) -> ()) } = (InstanceObject._Queued);
		InstanceObject._Queued = { };

		for _: number, Handler: (( ... any) -> ()) in Handlers do
			task.spawn(Handler);
		end

		if ((NewStatus == 'Rejected') and (InstanceObject._Unhandled) and (#Handlers == 0)) then
			task.defer(function(): ()
				if (InstanceObject._Unhandled) then
					warn('[Luau-Systems Promiser] Unhandled promise rejection:', UnpackPacked(InstanceObject._Values));
				end
			end);
		end
	end

	local function Resolve( ...: any): ()
		if ((InstanceObject._Status) ~= 'Started') then return end

		local FirstValue: any = (select(1, ... ));

		if Promiser.Is(FirstValue) then
			if (FirstValue == InstanceObject) then
				Finalize('Rejected', '[Luau-Systems Promiser] Cannot resolve a promise with itself.');

				return;
			end

			local ChildPromise: PromiserObject = FirstValue;

			ChildPromise:andThen(
				function( ...: any): ()
					Finalize('Resolved', ... );
				end,
				function( ...: any): ()
					Finalize('Rejected', ... );
				end
			);

			return;
		end

		Finalize('Resolved', ... );
	end

	local function Reject( ...: any): ()
		Finalize('Rejected', ... );
	end

	local function OnCancel(Hook: (() -> ())): (boolean)
		if ((InstanceObject._Status) == 'Cancelled') then
			pcall(Hook);

			return true;
		elseif ((InstanceObject._Status) == 'Started') then
			table.insert(InstanceObject._CancelHooks, Hook);
		end

		return false;
	end

	InstanceObject._Thread = task.spawn(function(): ()
		local Results: { n: number, [number?]: any } = PackVariadic(xpcall(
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

function Promiser.resolve( ...: any): (PromiserObject)
	local Captured: { n: number, [number?]: any } = PackVariadic( ... );

	return Promiser.new(function(Resolve: (( ... any) -> ())): ()
		Resolve(UnpackPacked(Captured));
	end);
end

function Promiser.reject( ...: any): (PromiserObject)
	local Captured: { n: number, [number?]: any } = PackVariadic( ... );

	return Promiser.new(function(_: any, Reject: (( ... any) -> ())): ()
		Reject(UnpackPacked(Captured));
	end);
end

function Promiser.try(Callback: (( ... any) -> ( ... any)), ...: any): (PromiserObject)
	local Arguments: { n: number, [number?]: any } = PackVariadic( ... );

	return Promiser.new(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ())): ()
		local Results: { n: number, [number?]: any } = PackVariadic(pcall(Callback, UnpackPacked(Arguments)));

		if Results[1] then
			Resolve(table.unpack(Results, 2, Results.n));
		else
			Reject(Results[2]);
		end
	end);
end

function Promiser.delay(Seconds: number): (PromiserObject)
	return Promiser.new(function(Resolve: (( ... any) -> ()), _: any, OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;
		local StartTime: number = os.clock();

		local ScheduledThread: thread = task.delay(Seconds, function(): ()
			if not Cancelled then
				Resolve(os.clock() - StartTime);
			end
		end);

		OnCancel(function(): ()
			Cancelled = true;

			pcall(task.cancel, ScheduledThread);
		end);
	end);
end

function Promiser.all(Promises: { [number?]: PromiserObject }): (PromiserObject)
	local TotalCount: number = #Promises;

	if (TotalCount == 0) then
		return Promiser.resolve({ });
	end

	return Promiser.new(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local ResolvedValues: { [number?]: any } = table.create(TotalCount);
		local CompletedCount: number = 0;

		OnCancel(function(): ()
			for _: number, Child: PromiserObject? in Promises do
				if Child then
					Child:cancel();
				end
			end
		end);

		for Index: number, Child: PromiserObject? in Promises do
			if not Child then continue end

			Child:andThen(
				function(FirstValue: any): ()
					ResolvedValues[Index] = FirstValue;
					CompletedCount += 1;

					if (CompletedCount == TotalCount) then
						Resolve(ResolvedValues);
					end
				end,
				function( ...: any): ()
					Reject( ... );
				end
			);
		end
	end);
end

function Promiser.race(Promises: { [number?]: PromiserObject }): (PromiserObject)
	return Promiser.new(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		OnCancel(function(): ()
			for _: number, Child: PromiserObject? in Promises do
				if Child then
					Child:cancel();
				end
			end
		end);

		for _: number, Child: PromiserObject? in Promises do
			if not Child then continue end

			Child:andThen(Resolve, Reject);
		end
	end);
end

function Promiser:getStatus(): (PromiseStatus)
	return (self._Status);
end

function Promiser:cancel(): ()
	if ((self._Status) ~= 'Started') then return end

	self._Status = 'Cancelled';
	self._Unhandled = false;

	if ((self._Thread) and (coroutine.running() ~= (self._Thread))) then
		pcall(task.cancel, self._Thread);
	end

	for _: number, Hook: (() -> ()) in (self._CancelHooks) do
		pcall(Hook);
	end

	table.clear(self._CancelHooks);

	local Handlers: { [number?]: (() -> ()) } = (self._Queued);
	self._Queued = { };

	for _: number, Handler: (() -> ()) in Handlers do
		task.spawn(Handler);
	end
end

function Promiser:andThen(OnResolve: (( ... any) -> ( ... any))?, OnReject: (( ... any) -> ( ... any))?): (PromiserObject)
	self._Unhandled = false;

	local NextPromise: PromiserObject = Promiser.new(function(Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local function Dispatch(): ()
			local CurrentStatus: PromiseStatus = (self._Status);

			if (CurrentStatus == 'Cancelled') then
				Reject('[Luau-Systems Promiser] Parent promise was cancelled.');

				return;
			end

			local Handler: (( ... any) -> ( ... any))? = (CurrentStatus == 'Resolved') and OnResolve or OnReject;

			if not Handler then
				if (CurrentStatus == 'Resolved') then
					Resolve(UnpackPacked(self._Values));
				else
					Reject(UnpackPacked(self._Values));
				end

				return;
			end

			local Results: { n: number, [number?]: any } = PackVariadic(pcall(Handler, UnpackPacked(self._Values)));

			if Results[1] then
				Resolve(table.unpack(Results, 2, Results.n));
			else
				Reject(Results[2]);
			end
		end

		OnCancel(function(): ()
			self:cancel();
		end);

		if ((self._Status) == 'Started') then
			table.insert(self._Queued, Dispatch);
		else
			task.spawn(Dispatch);
		end
	end);

	return NextPromise;
end

function Promiser:catch(OnReject: (( ... any) -> ( ... any))): (PromiserObject)
	return self:andThen(nil, OnReject);
end

function Promiser:finally(OnFinally: ((PromiseStatus) -> ( ... any))): (PromiserObject)
	return self:andThen(
		function( ...: any): ( ... any)
			local Saved: { n: number, [number?]: any } = PackVariadic( ... );
			OnFinally('Resolved');

			return UnpackPacked(Saved);
		end,
		function( ...: any): ( ... any)
			local Saved: { n: number, [number?]: any } = PackVariadic( ... );
			OnFinally('Rejected');

			return Promiser.reject(UnpackPacked(Saved));
		end
	);
end

function Promiser:await(): (boolean, ... any)
	if ((self._Status) == 'Started') then
		local WaitingThread: thread = coroutine.running();

		table.insert(self._Queued, function(): ()
			if (coroutine.status(WaitingThread) == 'suspended') then
				task.spawn(WaitingThread);
			end
		end);

		coroutine.yield();
	end

	self._Unhandled = false;

	if ((self._Status) == 'Resolved') then
		return true, UnpackPacked(self._Values);
	elseif ((self._Status) == 'Rejected') then
		return false, UnpackPacked(self._Values);
	end

	return false, 'Cancelled';
end



return Promiser :: {
	Is:      ((Candidate: any) -> (boolean)),
	new:     ((Executor: ((Resolve: (( ... any) -> ()), Reject: (( ... any) -> ()), OnCancel: ((Hook: (() -> ())) -> (boolean))) -> ())) -> (PromiserObject)),
	resolve: (( ... any) -> (PromiserObject)),
	reject:  (( ... any) -> (PromiserObject)),
	try:     ((Callback: (( ... any) -> ( ... any)), ... any) -> (PromiserObject)),
	delay:   ((Seconds: number) -> (PromiserObject)),
	all:     ((Promises: { [number?]: PromiserObject }) -> (PromiserObject)),
	race:    ((Promises: { [number?]: PromiserObject }) -> (PromiserObject)),
};
