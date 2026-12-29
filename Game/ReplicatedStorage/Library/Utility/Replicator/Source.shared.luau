--!strict

---> Automatic server-to-client state replicator synchronizing DataConstructor stores via Heartbeat-batched delta patches.

local Replicator = { };



export type ReplicationChannel = {
	Name:    string,
	Store:   any,
	Target:  Player?,
	Destroy: ((self: ReplicationChannel) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;
local Enumerated = Library.Module.Enumerated;
local DataConstructor = Library.Module.DataConstructor;
local Blink = Library.Module.Blink;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local Janitor = Library.Module.Janitor;
local Signal = Library.Module.Signal;
local Promiser = Library.Module.Promiser;
local Ensurer = Library.Module.Ensurer;

local RunService = Services.RunService;

local SnapshotEndpoint = Blink.Define({
	Name   = 'ReplicatorSnapshot',
	Schema = { 'String', 'Table' },
});

local DeltaEndpoint = Blink.Define({
	Name   = 'ReplicatorDelta',
	Schema = { 'String', 'Table' },
});

local ServerChannels: { [string]: any } = { };
local ClientStores: { [string]: any } = { };
local ClientStoreReady = Signal.New();
local FlushPulseStarted: boolean = false;
local ClientListening: boolean = false;



local function EnsureServerFlushLoop(): ()
	if FlushPulseStarted or not RunService:IsServer() then return end

	FlushPulseStarted = true;

	Pulse.Start({
		Method = function(): ()
			for ChannelName: string, ChannelRecord in ServerChannels do
				if next(ChannelRecord.PendingChanges) or next(ChannelRecord.PendingRemovals) then
					local DeltaPacket = {
						Updated = ChannelRecord.PendingChanges,
						Removed = ChannelRecord.PendingRemovals,
					};

					ChannelRecord.PendingChanges = { };
					ChannelRecord.PendingRemovals = { };

					if ChannelRecord.Target then
						DeltaEndpoint:FireClient(ChannelRecord.Target, ChannelName, DeltaPacket);
					else
						DeltaEndpoint:FireAllClients(ChannelName, DeltaPacket);
					end
				end
			end
		end,
		Await      = 0.0,
		SignalType = 'Heartbeat',
	});

	Observer.ObservePlayer(function(JoinedPlayer: Player): (() -> ())
		for ChannelName: string, ChannelRecord in ServerChannels do
			if (ChannelRecord.Target == nil) or (ChannelRecord.Target == JoinedPlayer) then
				SnapshotEndpoint:FireClient(JoinedPlayer, ChannelName, ChannelRecord.Store:Snapshot());
			end
		end

		return function(): ()
			for ChannelName: string, ChannelRecord in table.clone(ServerChannels) do
				if (ChannelRecord.Target == JoinedPlayer) then
					ChannelRecord:Destroy();
				end
			end
		end;
	end);
end

local function EnsureClientListener(): ()
	if ClientListening or not RunService:IsClient() then return end

	ClientListening = true;

	SnapshotEndpoint:OnClientEvent(function(ChannelName: string, FullSnapshot: { [string]: any }): ()
		local ExistingStore = ClientStores[ChannelName];

		if ExistingStore then
			ExistingStore:LoadSerialized(FullSnapshot);
		else
			local CreatedStore = DataConstructor.New(FullSnapshot, FullSnapshot);
			ClientStores[ChannelName] = CreatedStore;
			ClientStoreReady:Fire(ChannelName, CreatedStore);
		end
	end);

	DeltaEndpoint:OnClientEvent(function(ChannelName: string, DeltaPacket: { [string]: any }): ()
		local TargetStore = ClientStores[ChannelName];

		if not TargetStore then return end

		if (typeof(DeltaPacket.Updated) == 'table') then
			for DotPath: string, UpdatedValue: any in DeltaPacket.Updated do
				TargetStore:Set(DotPath, UpdatedValue);
			end
		end

		if (typeof(DeltaPacket.Removed) == 'table') then
			for DotPath: string in DeltaPacket.Removed do
				TargetStore:Set(DotPath, nil);
			end
		end
	end);
end



function Replicator.Publish(ChannelName: string, Store: any, TargetPlayer: Player?): (ReplicationChannel)
	Ensurer.Assert(RunService:IsServer(), 'Replicator.Publish() may only be called on the server.');
	Ensurer.Rules({
		{ ChannelName, 'string' },
		{ Store, 'table' },
		{ TargetPlayer, 'Player?', 'IsA' },
	});

	EnsureServerFlushLoop();

	if ServerChannels[ChannelName] then
		ServerChannels[ChannelName]:Destroy();
	end

	local ChannelJanitor = Janitor.New();

	local ChannelRecord: any = {
		Name            = ChannelName,
		Store           = Store,
		Target          = TargetPlayer,
		PendingChanges  = { } :: { [string]: any },
		PendingRemovals = { } :: { [string]: boolean },
		_Janitor        = ChannelJanitor,
	};

	function ChannelRecord:Destroy(): ()
		if (ServerChannels[ChannelName] == ChannelRecord) then
			ServerChannels[ChannelName] = nil;
		end

		ChannelJanitor:Destroy();
	end

	ChannelJanitor:Add(Store.Changed:Connect(function(DotPath: any, NewValue: any): ()
		if (DotPath == Enumerated.DataConstructor.AllPaths) then
			ChannelRecord.PendingChanges = { };
			ChannelRecord.PendingRemovals = { };

			if TargetPlayer then
				SnapshotEndpoint:FireClient(TargetPlayer, ChannelName, Store:Snapshot());
			else
				SnapshotEndpoint:FireAllClients(ChannelName, Store:Snapshot());
			end

			return;
		end

		if (NewValue == nil) then
			ChannelRecord.PendingChanges[DotPath] = nil;
			ChannelRecord.PendingRemovals[DotPath] = true;
		else
			ChannelRecord.PendingRemovals[DotPath] = nil;
			ChannelRecord.PendingChanges[DotPath] = NewValue;
		end
	end), 'Disconnect');

	ServerChannels[ChannelName] = ChannelRecord;

	if TargetPlayer then
		SnapshotEndpoint:FireClient(TargetPlayer, ChannelName, Store:Snapshot());
	else
		SnapshotEndpoint:FireAllClients(ChannelName, Store:Snapshot());
	end

	return ChannelRecord;
end

function Replicator.GetStore(ChannelName: string): (any?)
	if RunService:IsClient() then
		EnsureClientListener();

		return ClientStores[ChannelName];
	end

	local Record = ServerChannels[ChannelName];

	return Record and Record.Store or nil;
end

function Replicator.WaitForStoreAsynchronously(ChannelName: string, TimeoutSeconds: number?): (any)
	Ensurer.Assert(RunService:IsClient(), 'Replicator.WaitForStoreAsynchronously() may only be called on the client.');
	Ensurer.Rules({
		{ ChannelName, 'string' },
		{ TimeoutSeconds, 'number?' },
	});

	EnsureClientListener();

	if ClientStores[ChannelName] then
		return Promiser.Resolve(ClientStores[ChannelName]);
	end

	local Timeout: number = TimeoutSeconds or 15.0;

	return Promiser.FromEvent(
		ClientStoreReady,
		function(ReadyChannel: string): (boolean)
			return (ReadyChannel == ChannelName);
		end,
		Timeout
	):Then(function(_ReadyChannel: string, CreatedStore: any): (any)
		return CreatedStore;
	end);
end

function Replicator.WaitForStore(ChannelName: string, TimeoutSeconds: number?): (any?)
	local Success: boolean, LoadedStore: any = Replicator.WaitForStoreAsynchronously(ChannelName, TimeoutSeconds):Await();

	if Success then
		return LoadedStore;
	end

	return ClientStores[ChannelName];
end



function Replicator.Channels(): ({ string })
	local SourceMap = RunService:IsServer() and ServerChannels or ClientStores;
	local Names: { string } = { };

	for ChannelName: string in SourceMap do
		table.insert(Names, ChannelName);
	end

	table.sort(Names);

	return Names;
end

local function CountChannels(): (number)
	local SourceMap = RunService:IsServer() and ServerChannels or ClientStores;
	local Count: number = 0;

	for _: string in SourceMap do
		Count += 1;
	end

	return Count;
end

Nester.AttachModuleProperties(Replicator, {
	ChannelCount = function(): (number)
		return CountChannels();
	end,
});

Registry.Register('Replicator', {
	Query = Replicator.Channels,
	Properties = {
		Count = function(): (number)
			return CountChannels();
		end,
	},
});



return Replicator;