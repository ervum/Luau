--!strict

export type Connection = {
	Connected:  boolean,
	Disconnect: ((self: Connection) -> ()),
};

export type SignalObject<T ... > = {
	Connect:       ((self: SignalObject<T ... >, Callback: ((T ... ) -> ())) -> (Connection)),
	Once:          ((self: SignalObject<T ... >, Callback: ((T ... ) -> ())) -> (Connection)),
	Wait:          ((self: SignalObject<T ... >) -> (T ... )),
	Fire:          ((self: SignalObject<T ... >, T ... ) -> ()),
	DisconnectAll: ((self: SignalObject<T ... >) -> ()),
	Destroy:       ((self: SignalObject<T ... >) -> ()),
};

type InternalConnection = {
	Connected:  boolean,
	SignalRef:  any,
	Callback:   (( ... any) -> ( ... any)),
	Next:       InternalConnection?,
	Disconnect: ((self: InternalConnection) -> ()),
};



local FreeRunnerThread: thread? = nil;

local ConnectionClass: { [string?]: any } = { };
ConnectionClass.__index = ConnectionClass;

local Signal: { [string?]: any } = { };
Signal.__index = Signal;



local function AcquireRunnerThreadAndCallEventHandler(Callback: (( ... any) -> ()), ...: any): ()
	local AcquiredRunnerThread: thread? = FreeRunnerThread;
	FreeRunnerThread = nil;

	Callback( ... );

	FreeRunnerThread = AcquiredRunnerThread;
end

local function RunEventHandlerInFreeThread( ...: any): ()
	AcquireRunnerThreadAndCallEventHandler( ... );

	while true do
		AcquireRunnerThreadAndCallEventHandler(coroutine.yield());
	end
end



function ConnectionClass.new(SignalRef: any, Callback: (( ... any) -> ())): (InternalConnection)
	local InstanceObject: { [string?]: any } = {
		Connected = true,
		SignalRef = SignalRef,
		Callback  = Callback,
		Next      = nil,
	};

	setmetatable(InstanceObject, ConnectionClass);

	return (InstanceObject :: any) :: InternalConnection;
end

function ConnectionClass:Disconnect(): ()
	if not (self.Connected) then return end

	self.Connected = false;

	local SignalRef: any = (self.SignalRef);

	if ((SignalRef._HandlerListHead) == self) then
		SignalRef._HandlerListHead = (self.Next);
	else
		local Previous: InternalConnection? = (SignalRef._HandlerListHead);

		while (Previous and ((Previous.Next) ~= self)) do
			Previous = (Previous.Next);
		end

		if Previous then
			Previous.Next = (self.Next);
		end
	end

	self.Next = nil;
end



function Signal.new<T ... >(): (SignalObject<T ... >)
	local InstanceObject: { [string?]: any } = {
		_HandlerListHead = nil,
		_Destroyed       = false,
	};

	setmetatable(InstanceObject, Signal);

	return (InstanceObject :: any) :: SignalObject<T ... >;
end

function Signal.Is(Candidate: any): (boolean)
	return ((typeof(Candidate) == 'table') and (getmetatable(Candidate) == Signal));
end

function Signal:Connect(Callback: (( ... any) -> ())): (Connection)
	if (self._Destroyed) then
		error('[Luau-Systems Signal] Cannot connect to a destroyed Signal.');
	end

	local NewConnection: InternalConnection = ConnectionClass.new(self, Callback);

	if (self._HandlerListHead) then
		NewConnection.Next = (self._HandlerListHead);
		self._HandlerListHead = NewConnection;
	else
		self._HandlerListHead = NewConnection;
	end

	return (NewConnection :: any) :: Connection;
end

function Signal:Once(Callback: (( ... any) -> ())): (Connection)
	local OnceConnection: Connection;

	OnceConnection = self:Connect(function( ...: any): ()
		if (OnceConnection.Connected) then
			OnceConnection:Disconnect();
		end

		Callback( ... );
	end);

	return OnceConnection;
end

function Signal:Wait(): ( ... any)
	local WaitingThread: thread = coroutine.running();

	self:Once(function( ...: any): ()
		if (coroutine.status(WaitingThread) == 'suspended') then
			task.spawn(WaitingThread, ... );
		end
	end);

	return coroutine.yield();
end

function Signal:Fire( ...: any): ()
	local Cursor: InternalConnection? = (self._HandlerListHead);

	while Cursor do
		if (Cursor.Connected) then
			if not FreeRunnerThread then
				FreeRunnerThread = coroutine.create(RunEventHandlerInFreeThread);
			end

			task.spawn(FreeRunnerThread :: thread, Cursor.Callback, ... );
		end

		Cursor = (Cursor.Next);
	end
end

function Signal:DisconnectAll(): ()
	local Cursor: InternalConnection? = (self._HandlerListHead);

	while Cursor do
		local NextItem: InternalConnection? = (Cursor.Next);
		Cursor.Connected = false;
		Cursor.Next = nil;
		Cursor = NextItem;
	end

	self._HandlerListHead = nil;
end

function Signal:Destroy(): ()
	self:DisconnectAll();
	self._Destroyed = true;
end



return Signal :: {
	new: (<T ... >() -> (SignalObject<T ... >)),
	Is:  ((Candidate: any) -> (boolean)),
};
