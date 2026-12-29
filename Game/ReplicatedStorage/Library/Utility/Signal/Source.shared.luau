--!strict

---> Lightweight linked-list event signal with pooled coroutine reuse, Blunderer-protected dispatch, and disconnect-safe iteration.

local ConnectionClass = { };
ConnectionClass.__index = ConnectionClass;

local Signal = { };
Signal.__index = Signal;



export type Connection = {
	Connected:  boolean,
	Disconnect: ((self: Connection) -> ()),
};

export type SignalObject<T ... > = {
	Connect:            ((self: SignalObject<T ... >, Callback: ((T ... ) -> ())) -> (Connection)),
	Once:               ((self: SignalObject<T ... >, Callback: ((T ... ) -> ())) -> (Connection)),
	Wait:               ((self: SignalObject<T ... >) -> (T ... )),
	WaitAsynchronously: ((self: SignalObject<T ... >, TimeoutSeconds: number?) -> (any)),
	Fire:               ((self: SignalObject<T ... >, T ... ) -> ()),
	DisconnectAll:      ((self: SignalObject<T ... >) -> ()),
	Destroy:            ((self: SignalObject<T ... >) -> ()),
};

type InternalConnection = {
	Connected:       boolean,
	SignalReference: any,
	Callback:        (( ... any) -> ( ... any)),
	Next:            InternalConnection?,
	Disconnect:      ((self: InternalConnection) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Promiser = Library.Module.Promiser;

local FreeRunnerThread: thread? = nil;



local function AcquireRunnerThreadAndCallEventHandler(Callback: (( ... any) -> ()), ...: any): ()
	local AcquiredRunnerThread: thread? = FreeRunnerThread;
	FreeRunnerThread = nil;

	Blunderer.Try(Callback, ... );

	FreeRunnerThread = AcquiredRunnerThread;
end

local function RunEventHandlerInFreeThread( ...: any): ()
	AcquireRunnerThreadAndCallEventHandler( ... );

	while true do
		AcquireRunnerThreadAndCallEventHandler(coroutine.yield());
	end
end



function ConnectionClass.New(SignalReference: any, Callback: (( ... any) -> ())): (InternalConnection)
	local InstanceObject = {
		Connected       = true,
		SignalReference = SignalReference,
		Callback        = Callback,
		Next            = nil,
	};

	setmetatable(InstanceObject, ConnectionClass);

	return (InstanceObject :: any) :: InternalConnection;
end

function ConnectionClass:Disconnect(): ()
	if not self.Connected then return end

	self.Connected = false;

	local SignalReference = self.SignalReference;

	if (SignalReference._HandlerListHead == self) then
		SignalReference._HandlerListHead = self.Next;
	else
		local Previous: InternalConnection? = SignalReference._HandlerListHead;

		while Previous and (Previous.Next ~= self) do
			Previous = Previous.Next;
		end

		if Previous then
			Previous.Next = self.Next;
		end
	end
end

function Signal.New<T ... >(): (SignalObject<T ... >)
	local InstanceObject = {
		_HandlerListHead = nil,
		_Destroyed       = false,
	};

	setmetatable(InstanceObject, Signal);

	return (InstanceObject :: any) :: SignalObject<T ... >;
end

function Signal.Is(Candidate: any): (boolean)
	return (typeof(Candidate) == 'table') and (getmetatable(Candidate) == Signal);
end

function Signal:Connect(Callback: (( ... any) -> ())): (Connection)
	Ensurer.Rules({
		{ Callback, 'function' },
	});
	Ensurer.Assert(not self._Destroyed, 'Cannot connect to a destroyed Signal.');

	local NewConnection = ConnectionClass.New(self, Callback);

	if self._HandlerListHead then
		NewConnection.Next = self._HandlerListHead;
	end

	self._HandlerListHead = NewConnection;

	return (NewConnection :: any) :: Connection;
end

function Signal:Once(Callback: (( ... any) -> ())): (Connection)
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	local OnceConnection: Connection;

	OnceConnection = self:Connect(function( ...: any): ()
		if OnceConnection.Connected then
			OnceConnection:Disconnect();
		end

		Callback( ... );
	end);

	return OnceConnection;
end

function Signal:Wait(): ( ... any)
	Ensurer.Assert(not self._Destroyed, 'Cannot wait on a destroyed Signal.');

	local WaitingThread: thread = coroutine.running();

	self:Once(function( ...: any): ()
		if (coroutine.status(WaitingThread) == 'suspended') then
			task.spawn(WaitingThread, ... );
		end
	end);

	return coroutine.yield();
end

function Signal:WaitAsynchronously(TimeoutSeconds: number?): (any)
	Ensurer.Assert(not self._Destroyed, 'Cannot wait on a destroyed Signal.');

	return Promiser.FromEvent(self, nil, TimeoutSeconds);
end

function Signal:Fire( ...: any): ()
	local Cursor: InternalConnection? = self._HandlerListHead;

	while Cursor do
		local NextConnection: InternalConnection? = Cursor.Next;

		if Cursor.Connected then
			if not FreeRunnerThread then
				FreeRunnerThread = coroutine.create(RunEventHandlerInFreeThread);
			end

			task.spawn(FreeRunnerThread :: thread, Cursor.Callback, ... );
		end

		Cursor = NextConnection;
	end
end

function Signal:DisconnectAll(): ()
	local Cursor: InternalConnection? = self._HandlerListHead;

	while Cursor do
		local NextConnection: InternalConnection? = Cursor.Next;
		Cursor.Connected = false;
		Cursor = NextConnection;
	end

	self._HandlerListHead = nil;
end

function Signal:Destroy(): ()
	self:DisconnectAll();
	self._Destroyed = true;
end



return Signal;