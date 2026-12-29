--!strict

---> Unified networking and communication layer combining schema-validated, rate-limited, buffer-capable endpoints with safe ad-hoc dispatch.

local Network = { };

local EndpointClass = { };
EndpointClass.__index = EndpointClass;

local FunctionEndpointClass = { };
FunctionEndpointClass.__index = FunctionEndpointClass;



export type FieldTypeName = (
	'UInt8' | 'UInt16' | 'UInt32' | 'Int8' | 'Int16' | 'Int32'
	| 'Float32' | 'Float64' | 'Boolean' | 'String'
	| 'Vector3' | 'CFrame' | 'Color3' | 'Table' | 'Instance' | 'Any'
);

export type MiddlewareCallback = ((Sender: Player, EndpointName: string, Payload: { any }) -> (boolean));

export type EndpointConfiguration = {
	Name:             string,
	Schema:           { FieldTypeName }?,
	Unreliable:       boolean?,
	UseBinaryBuffer:  boolean?,
	RateLimitSeconds: number?,
	OnRejected:       ((Sender: Player, Reason: string) -> ())?,
};

export type FunctionEndpointConfiguration = {
	Name:                 string,
	Schema:               { FieldTypeName }?,
	RateLimitSeconds:     number?,
	ClientTimeoutSeconds: number?,
	OnRejected:           ((Sender: Player, Reason: string) -> ())?,
};

export type EndpointObject = {
	Name:           string,
	Raw:            any,
	FireServer:     ((self: EndpointObject, ... any) -> ()),
	FireClient:     ((self: EndpointObject, TargetPlayer: Player, ... any) -> ()),
	FireAllClients: ((self: EndpointObject, ... any) -> ()),
	OnServerEvent:  ((self: EndpointObject, Callback: ((Player, ... any) -> ())) -> (RBXScriptConnection)),
	OnClientEvent:  ((self: EndpointObject, Callback: (( ... any) -> ())) -> (RBXScriptConnection)),
	Destroy:        ((self: EndpointObject) -> ()),
};

export type FunctionEndpointObject = {
	Name:                       string,
	InvokeServer:               ((self: FunctionEndpointObject, ... any) -> ( ... any)),
	InvokeServerAsynchronously: ((self: FunctionEndpointObject, ... any) -> (any)),
	InvokeClient:               ((self: FunctionEndpointObject, TargetPlayer: Player, ... any) -> ( ... any)),
	InvokeClientAsynchronously: ((self: FunctionEndpointObject, TargetPlayer: Player, ... any) -> (any)),
	OnServerInvoke:             ((self: FunctionEndpointObject, Callback: ((Player, ... any) -> ( ... any))) -> ()),
	OnClientInvoke:             ((self: FunctionEndpointObject, Callback: (( ... any) -> ( ... any))) -> ()),
	Destroy:                    ((self: FunctionEndpointObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;
local Enumerated = Library.Module.Enumerated;
local Cacher = Library.Module.Cacher;
local Debouncer = Library.Module.Debouncer;
local Promiser = Library.Module.Promiser;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local RunService = Services.RunService;

local DefaultClientInvokeTimeoutSeconds: number = 10.0;

local Endpoints: { [string]: EndpointObject } = { };
local FunctionEndpoints: { [string]: FunctionEndpointObject } = { };
local GlobalMiddlewares: { MiddlewareCallback } = { };
local RemotesContainer: Folder? = nil;

local FixedByteSizes: { [string]: number } = {
	UInt8   = 1,
	UInt16  = 2,
	UInt32  = 4,
	Int8    = 1,
	Int16   = 2,
	Int32   = 4,
	Float32 = 4,
	Float64 = 8,
	Boolean = 1,
	Vector3 = 12,
	Color3  = 12,
	CFrame  = 24,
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

local function EnsureRemotesFolder(): (Folder)
	if RemotesContainer and RemotesContainer.Parent then
		return RemotesContainer;
	end

	local Existing = ReplicatedStorage:FindFirstChild('Blink');

	if Existing and Existing:IsA('Folder') then
		RemotesContainer = Existing;

		return Existing;
	end

	if RunService:IsServer() then
		local Created = Cacher('Folder', 'Blink', ReplicatedStorage) :: Folder;
		RemotesContainer = Created;

		return Created;
	end

	local Waited = ReplicatedStorage:WaitForChild('Blink', 15.0);
	Ensurer.Assert(Waited and Waited:IsA('Folder'), 'Timed out waiting for Blink folder from server.');

	RemotesContainer = Waited :: Folder;

	return Waited :: Folder;
end

local function MatchesFieldType(Value: any, ExpectedType: FieldTypeName): (boolean)
	if (ExpectedType == 'Any') then
		return true;
	elseif (ExpectedType == 'Boolean') then
		return (typeof(Value) == 'boolean');
	elseif (ExpectedType == 'String') then
		return (typeof(Value) == 'string');
	elseif (ExpectedType == 'Vector3') then
		return (typeof(Value) == 'Vector3');
	elseif (ExpectedType == 'CFrame') then
		return (typeof(Value) == 'CFrame');
	elseif (ExpectedType == 'Color3') then
		return (typeof(Value) == 'Color3');
	elseif (ExpectedType == 'Table') then
		return (typeof(Value) == 'table');
	elseif (ExpectedType == 'Instance') then
		return (typeof(Value) == 'Instance');
	end

	---> Numeric types: reject NaN and Infinity.
	return (typeof(Value) == 'number') and (Value == Value) and (math.abs(Value) ~= math.huge);
end

local function ValidateSchema(Schema: { FieldTypeName }?, Arguments: { any }): (boolean, string)
	if not Schema then
		return true, '';
	end

	for Index: number, ExpectedType in Schema do
		if not MatchesFieldType(Arguments[Index], ExpectedType) then
			return false, `Argument #{Index} failed schema check (expected {ExpectedType}, got {typeof(Arguments[Index])}).`;
		end
	end

	return true, '';
end

local function RunMiddlewares(Sender: Player, EndpointName: string, Payload: { any }): (boolean)
	for _: number, Middleware in GlobalMiddlewares do
		local Success: boolean, Allowed: any = Blunderer.Try(Middleware, Sender, EndpointName, Payload);

		if not Success or not Allowed then
			return false;
		end
	end

	return true;
end

local function MeasurePacketBytes(Schema: { FieldTypeName }, Arguments: { any }): (number)
	local TotalBytes: number = 0;

	for Index: number, FieldType in Schema do
		if (FieldType == 'String') then
			TotalBytes += (2 + string.len(Arguments[Index] :: string));
		else
			local Size: number? = FixedByteSizes[FieldType];
			Ensurer.Assert(Size, `Field type '{FieldType}' is not binary-buffer packable.`);
			TotalBytes += (Size :: number);
		end
	end

	return TotalBytes;
end

local function PackBuffer(Schema: { FieldTypeName }, Arguments: { any }): (buffer)
	local Packet = buffer.create(MeasurePacketBytes(Schema, Arguments));
	local Offset: number = 0;

	for Index: number, FieldType in Schema do
		local Value: any = Arguments[Index];

		if (FieldType == 'UInt8') then
			buffer.writeu8(Packet, Offset, Value);
			Offset += 1;
		elseif (FieldType == 'UInt16') then
			buffer.writeu16(Packet, Offset, Value);
			Offset += 2;
		elseif (FieldType == 'UInt32') then
			buffer.writeu32(Packet, Offset, Value);
			Offset += 4;
		elseif (FieldType == 'Int8') then
			buffer.writei8(Packet, Offset, Value);
			Offset += 1;
		elseif (FieldType == 'Int16') then
			buffer.writei16(Packet, Offset, Value);
			Offset += 2;
		elseif (FieldType == 'Int32') then
			buffer.writei32(Packet, Offset, Value);
			Offset += 4;
		elseif (FieldType == 'Float32') then
			buffer.writef32(Packet, Offset, Value);
			Offset += 4;
		elseif (FieldType == 'Float64') then
			buffer.writef64(Packet, Offset, Value);
			Offset += 8;
		elseif (FieldType == 'Boolean') then
			buffer.writeu8(Packet, Offset, Value and 1 or 0);
			Offset += 1;
		elseif (FieldType == 'String') then
			local Text: string = Value;
			local TextLength: number = string.len(Text);
			buffer.writeu16(Packet, Offset, TextLength);
			buffer.writestring(Packet, (Offset + 2), Text, TextLength);
			Offset += (2 + TextLength);
		elseif (FieldType == 'Vector3') then
			buffer.writef32(Packet, Offset, Value.X);
			buffer.writef32(Packet, (Offset + 4), Value.Y);
			buffer.writef32(Packet, (Offset + 8), Value.Z);
			Offset += 12;
		elseif (FieldType == 'Color3') then
			buffer.writef32(Packet, Offset, Value.R);
			buffer.writef32(Packet, (Offset + 4), Value.G);
			buffer.writef32(Packet, (Offset + 8), Value.B);
			Offset += 12;
		elseif (FieldType == 'CFrame') then
			local RotationX, RotationY, RotationZ = Value:ToOrientation();
			buffer.writef32(Packet, Offset, Value.X);
			buffer.writef32(Packet, (Offset + 4), Value.Y);
			buffer.writef32(Packet, (Offset + 8), Value.Z);
			buffer.writef32(Packet, (Offset + 12), RotationX);
			buffer.writef32(Packet, (Offset + 16), RotationY);
			buffer.writef32(Packet, (Offset + 20), RotationZ);
			Offset += 24;
		end
	end

	return Packet;
end

local function UnpackBuffer(Schema: { FieldTypeName }, Packet: buffer): (boolean, { any }?)
	local PacketLength: number = buffer.len(Packet);
	local Output: { any } = table.create(#Schema);
	local Offset: number = 0;

	for Index: number, FieldType in Schema do
		if (FieldType == 'String') then
			if ((Offset + 2) > PacketLength) then
				return false, nil;
			end

			local TextLength: number = buffer.readu16(Packet, Offset);
			Offset += 2;

			if ((Offset + TextLength) > PacketLength) then
				return false, nil;
			end

			Output[Index] = buffer.readstring(Packet, Offset, TextLength);
			Offset += TextLength;
		else
			local Size: number? = FixedByteSizes[FieldType];

			if not Size or ((Offset + Size) > PacketLength) then
				return false, nil;
			end

			if (FieldType == 'UInt8') then
				Output[Index] = buffer.readu8(Packet, Offset);
			elseif (FieldType == 'UInt16') then
				Output[Index] = buffer.readu16(Packet, Offset);
			elseif (FieldType == 'UInt32') then
				Output[Index] = buffer.readu32(Packet, Offset);
			elseif (FieldType == 'Int8') then
				Output[Index] = buffer.readi8(Packet, Offset);
			elseif (FieldType == 'Int16') then
				Output[Index] = buffer.readi16(Packet, Offset);
			elseif (FieldType == 'Int32') then
				Output[Index] = buffer.readi32(Packet, Offset);
			elseif (FieldType == 'Float32') then
				Output[Index] = buffer.readf32(Packet, Offset);
			elseif (FieldType == 'Float64') then
				Output[Index] = buffer.readf64(Packet, Offset);
			elseif (FieldType == 'Boolean') then
				Output[Index] = (buffer.readu8(Packet, Offset) == 1);
			elseif (FieldType == 'Vector3') then
				Output[Index] = Vector3.new(
					buffer.readf32(Packet, Offset),
					buffer.readf32(Packet, (Offset + 4)),
					buffer.readf32(Packet, (Offset + 8))
				);
			elseif (FieldType == 'Color3') then
				Output[Index] = Color3.new(
					buffer.readf32(Packet, Offset),
					buffer.readf32(Packet, (Offset + 4)),
					buffer.readf32(Packet, (Offset + 8))
				);
			elseif (FieldType == 'CFrame') then
				local Position = Vector3.new(
					buffer.readf32(Packet, Offset),
					buffer.readf32(Packet, (Offset + 4)),
					buffer.readf32(Packet, (Offset + 8))
				);
				local Orientation = CFrame.fromOrientation(
					buffer.readf32(Packet, (Offset + 12)),
					buffer.readf32(Packet, (Offset + 16)),
					buffer.readf32(Packet, (Offset + 20))
				);
				Output[Index] = (CFrame.new(Position) * Orientation);
			end

			Offset += Size;
		end
	end

	return true, Output;
end

local function InvokeClientWithTimeout(
	RemoteFunctionObject: RemoteFunction,
	TargetPlayer:         Player,
	Arguments:            { [any]: any },
	ArgumentCount:        number,
	TimeoutSeconds:       number
): ( ... any)
	local InvokePromise = Promiser.Try(function(): ( ... any)
		return RemoteFunctionObject:InvokeClient(TargetPlayer, table.unpack(Arguments, 1, ArgumentCount));
	end);
	local TimeoutPromise = Promiser.Delay(TimeoutSeconds);

	Promiser.Race({ InvokePromise, TimeoutPromise }):Await();

	local Status: any = InvokePromise:GetStatus();

	if (Status ~= Enumerated.PromiseStatus.Resolved) then
		if (Status == Enumerated.PromiseStatus.Cancelled) or (Status == Enumerated.PromiseStatus.Started) then
			Logger.Warn(`InvokeClient on <{RemoteFunctionObject.Name}> timed out after {TimeoutSeconds}s for {TargetPlayer.Name}.`, 'Network');
		else
			local _, ErrorValue: any = InvokePromise:Await();
			Logger.Warn(`InvokeClient on <{RemoteFunctionObject.Name}> failed for {TargetPlayer.Name}: {tostring(ErrorValue)}`, 'Network');
		end

		return nil;
	end

	local PackedResults = table.pack(InvokePromise:Await());

	return table.unpack(PackedResults, 2, PackedResults.n);
end



function EndpointClass:FireServer( ...: any): ()
	Ensurer.Assert(RunService:IsClient(), `Endpoint '{self.Name}':FireServer() may only be called on the client.`);

	if self._UseBinaryBuffer and self._Schema then
		local Arguments = { ... };
		local Valid, Reason = ValidateSchema(self._Schema, Arguments);
		Ensurer.Assert(Valid, Reason);

		self._Remote:FireServer(PackBuffer(self._Schema, Arguments));

		return;
	end

	self._Remote:FireServer( ... );
end

function EndpointClass:FireClient(TargetPlayer: Player, ...: any): ()
	Ensurer.Assert(RunService:IsServer(), `Endpoint '{self.Name}':FireClient() may only be called on the server.`);

	if self._UseBinaryBuffer and self._Schema then
		local Arguments = { ... };
		local Valid, Reason = ValidateSchema(self._Schema, Arguments);
		Ensurer.Assert(Valid, Reason);

		self._Remote:FireClient(TargetPlayer, PackBuffer(self._Schema, Arguments));

		return;
	end

	self._Remote:FireClient(TargetPlayer, ... );
end

function EndpointClass:FireAllClients( ...: any): ()
	Ensurer.Assert(RunService:IsServer(), `Endpoint '{self.Name}':FireAllClients() may only be called on the server.`);

	if self._UseBinaryBuffer and self._Schema then
		local Arguments = { ... };
		local Valid, Reason = ValidateSchema(self._Schema, Arguments);
		Ensurer.Assert(Valid, Reason);

		self._Remote:FireAllClients(PackBuffer(self._Schema, Arguments));

		return;
	end

	self._Remote:FireAllClients( ... );
end

function EndpointClass:OnServerEvent(Callback: ((Player, ... any) -> ())): (RBXScriptConnection)
	Ensurer.Assert(RunService:IsServer(), `Endpoint '{self.Name}':OnServerEvent() may only be called on the server.`);
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	return self._Remote.OnServerEvent:Connect(function(Sender: Player, ...: any): ()
		local RateLimit: number = self._RateLimitSeconds;

		if (RateLimit > 0.0) and self._Debouncer:Check(tostring(Sender.UserId), RateLimit) then
			if self._OnRejected then
				Blunderer.Try(self._OnRejected, Sender, 'RateLimited');
			end

			return;
		end

		local Payload: { any };
		local ArgumentCount: number;

		if self._UseBinaryBuffer and self._Schema then
			local RawPacket: any = select(1, ... );

			if (typeof(RawPacket) ~= 'buffer') then
				if self._OnRejected then
					Blunderer.Try(self._OnRejected, Sender, 'InvalidBufferPacket');
				end

				return;
			end

			local UnpackSuccess: boolean, Decoded: { any }? = UnpackBuffer(self._Schema, RawPacket);

			if not UnpackSuccess or not Decoded then
				if self._OnRejected then
					Blunderer.Try(self._OnRejected, Sender, 'MalformedBufferPacket');
				end

				return;
			end

			Payload = Decoded;
			ArgumentCount = #self._Schema;
		else
			local Packed = table.pack( ... );
			Payload = Packed;
			ArgumentCount = Packed.n;

			local Valid, Reason = ValidateSchema(self._Schema, Payload);

			if not Valid then
				if self._OnRejected then
					Blunderer.Try(self._OnRejected, Sender, Reason);
				else
					Logger.Warn(`Rejected packet on '{self.Name}' from {Sender.Name}: {Reason}`, 'Network');
				end

				return;
			end
		end

		if not RunMiddlewares(Sender, self.Name, Payload) then return end

		Blunderer.Try(Callback, Sender, table.unpack(Payload, 1, ArgumentCount));
	end);
end

function EndpointClass:OnClientEvent(Callback: (( ... any) -> ())): (RBXScriptConnection)
	Ensurer.Assert(RunService:IsClient(), `Endpoint '{self.Name}':OnClientEvent() may only be called on the client.`);
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	return self._Remote.OnClientEvent:Connect(function( ...: any): ()
		if self._UseBinaryBuffer and self._Schema then
			local RawPacket: any = select(1, ... );

			if (typeof(RawPacket) ~= 'buffer') then return end

			local UnpackSuccess: boolean, Decoded: { any }? = UnpackBuffer(self._Schema, RawPacket);

			if UnpackSuccess and Decoded then
				Blunderer.Try(Callback, table.unpack(Decoded, 1, #self._Schema));
			end

			return;
		end

		Blunderer.Try(Callback, ... );
	end);
end

function EndpointClass:Destroy(): ()
	Endpoints[self.Name] = nil;
	self._Debouncer:Clear();

	if RunService:IsServer() and self._Remote and self._Remote.Parent then
		self._Remote:Destroy();
	end
end

function FunctionEndpointClass:InvokeServer( ...: any): ( ... any)
	Ensurer.Assert(RunService:IsClient(), `FunctionEndpoint '{self.Name}':InvokeServer() may only be called on the client.`);

	return self._Remote:InvokeServer( ... );
end

function FunctionEndpointClass:InvokeServerAsynchronously( ...: any): (any)
	Ensurer.Assert(RunService:IsClient(), `FunctionEndpoint '{self.Name}':InvokeServerAsynchronously() may only be called on the client.`);

	local Packed = table.pack( ... );

	return Promiser.Try(function(): ( ... any)
		return self._Remote:InvokeServer(table.unpack(Packed, 1, Packed.n));
	end);
end

function FunctionEndpointClass:InvokeClient(TargetPlayer: Player, ...: any): ( ... any)
	Ensurer.Assert(RunService:IsServer(), `FunctionEndpoint '{self.Name}':InvokeClient() may only be called on the server.`);
	Ensurer.Rules({
		{ TargetPlayer, 'Player', 'IsA' },
	});

	local Packed = table.pack( ... );

	return InvokeClientWithTimeout(
		self._Remote,
		TargetPlayer,
		Packed,
		Packed.n,
		self._ClientTimeoutSeconds
	);
end

function FunctionEndpointClass:InvokeClientAsynchronously(TargetPlayer: Player, ...: any): (any)
	Ensurer.Assert(RunService:IsServer(), `FunctionEndpoint '{self.Name}':InvokeClientAsynchronously() may only be called on the server.`);
	Ensurer.Rules({
		{ TargetPlayer, 'Player', 'IsA' },
	});

	local Packed = table.pack( ... );

	return Promiser.Try(function(): ( ... any)
		return InvokeClientWithTimeout(
			self._Remote,
			TargetPlayer,
			Packed,
			Packed.n,
			self._ClientTimeoutSeconds
		);
	end);
end

function FunctionEndpointClass:OnServerInvoke(Callback: ((Player, ... any) -> ( ... any))): ()
	Ensurer.Assert(RunService:IsServer(), `FunctionEndpoint '{self.Name}':OnServerInvoke() may only be called on the server.`);
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	self._Remote.OnServerInvoke = function(Sender: Player, ...: any): ( ... any)
		local RateLimit: number = self._RateLimitSeconds;

		if (RateLimit > 0.0) and self._Debouncer:Check(tostring(Sender.UserId), RateLimit) then
			if self._OnRejected then
				Blunderer.Try(self._OnRejected, Sender, 'RateLimited');
			end

			return nil;
		end

		local Packed = table.pack( ... );
		local Valid, Reason = ValidateSchema(self._Schema, Packed);

		if not Valid then
			if self._OnRejected then
				Blunderer.Try(self._OnRejected, Sender, Reason);
			else
				Logger.Warn(`Rejected invoke on '{self.Name}' from {Sender.Name}: {Reason}`, 'Network');
			end

			return nil;
		end

		if not RunMiddlewares(Sender, self.Name, Packed) then
			return nil;
		end

		local Results = table.pack(Blunderer.Try(Callback, Sender, table.unpack(Packed, 1, Packed.n)));

		if Results[1] then
			return table.unpack(Results, 2, Results.n);
		end

		return nil;
	end;
end

function FunctionEndpointClass:OnClientInvoke(Callback: (( ... any) -> ( ... any))): ()
	Ensurer.Assert(RunService:IsClient(), `FunctionEndpoint '{self.Name}':OnClientInvoke() may only be called on the client.`);
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	self._Remote.OnClientInvoke = function( ...: any): ( ... any)
		local Results = table.pack(Blunderer.Try(Callback, ... ));

		if Results[1] then
			return table.unpack(Results, 2, Results.n);
		end

		return nil;
	end;
end

function FunctionEndpointClass:Destroy(): ()
	FunctionEndpoints[self.Name] = nil;
	self._Debouncer:Clear();

	if RunService:IsServer() and self._Remote and self._Remote.Parent then
		self._Remote:Destroy();
	end
end

function Network.Use(Middleware: MiddlewareCallback): ()
	Ensurer.Rules({
		{ Middleware, 'function' },
	});

	table.insert(GlobalMiddlewares, Middleware);
end

function Network.Define(Configuration: EndpointConfiguration): (EndpointObject)
	Ensurer.Rules({
		{ Configuration, 'table' },
		{ Configuration.Name, 'string' },
		{ Configuration.Schema, 'table?' },
		{ Configuration.RateLimitSeconds, 'number?' },
	});

	local Existing = Endpoints[Configuration.Name];

	if Existing then
		return Existing;
	end

	local Folder = EnsureRemotesFolder();
	local RemoteClassName: string = Configuration.Unreliable and 'UnreliableRemoteEvent' or 'RemoteEvent';
	local RemoteInstance: any;

	if RunService:IsServer() then
		RemoteInstance = Folder:FindFirstChild(Configuration.Name) or Cacher(RemoteClassName, Configuration.Name, Folder);
	else
		RemoteInstance = Folder:WaitForChild(Configuration.Name, 15.0);
		Ensurer.Assert(RemoteInstance, `Timed out waiting for Network endpoint '{Configuration.Name}'.`);
	end

	local EndpointInstance = {
		Name              = Configuration.Name,
		_Remote           = RemoteInstance,
		_Schema           = Configuration.Schema,
		_UseBinaryBuffer  = (Configuration.UseBinaryBuffer == true),
		_RateLimitSeconds = Configuration.RateLimitSeconds or 0.0,
		_OnRejected       = Configuration.OnRejected,
		_Debouncer        = Debouncer.New(),
	};

	setmetatable(EndpointInstance, EndpointClass);
	Endpoints[Configuration.Name] = (EndpointInstance :: any) :: EndpointObject;

	return Endpoints[Configuration.Name];
end

function Network.DefineFunction(Configuration: FunctionEndpointConfiguration): (FunctionEndpointObject)
	Ensurer.Rules({
		{ Configuration, 'table' },
		{ Configuration.Name, 'string' },
		{ Configuration.Schema, 'table?' },
		{ Configuration.RateLimitSeconds, 'number?' },
		{ Configuration.ClientTimeoutSeconds, 'number?' },
	});

	local Existing = FunctionEndpoints[Configuration.Name];

	if Existing then
		return Existing;
	end

	local Folder = EnsureRemotesFolder();
	local RemoteInstance: any;

	if RunService:IsServer() then
		RemoteInstance = Folder:FindFirstChild(Configuration.Name) or Cacher('RemoteFunction', Configuration.Name, Folder);
	else
		RemoteInstance = Folder:WaitForChild(Configuration.Name, 15.0);
		Ensurer.Assert(RemoteInstance, `Timed out waiting for Network function '{Configuration.Name}'.`);
	end

	local FunctionInstance = {
		Name                  = Configuration.Name,
		_Remote               = RemoteInstance,
		_Schema               = Configuration.Schema,
		_RateLimitSeconds     = Configuration.RateLimitSeconds or 0.0,
		_ClientTimeoutSeconds = Configuration.ClientTimeoutSeconds or DefaultClientInvokeTimeoutSeconds,
		_OnRejected           = Configuration.OnRejected,
		_Debouncer            = Debouncer.New(),
	};

	setmetatable(FunctionInstance, FunctionEndpointClass);
	FunctionEndpoints[Configuration.Name] = (FunctionInstance :: any) :: FunctionEndpointObject;

	return FunctionEndpoints[Configuration.Name];
end

function Network.Get(EndpointName: string): (EndpointObject?)
	return Endpoints[EndpointName];
end

function Network.GetFunction(EndpointName: string): (FunctionEndpointObject?)
	return FunctionEndpoints[EndpointName];
end

function Network.Dispatch(
	EventOrName:    (string | Instance),
	Arguments:      { [any]: any }?,
	TargetPlayer:   Player?,
	RootOverride:   Instance?,
	TimeoutSeconds: number?
): ( ... any)
	Ensurer.Rules({
		{ Arguments, 'table?' },
		{ TargetPlayer, 'Player?', 'IsA' },
		{ RootOverride, 'Instance?' },
		{ TimeoutSeconds, 'number?' },
	});

	local BoundaryObject: Instance? = (typeof(EventOrName) == 'Instance')
		and EventOrName
		or Library.Communication(EventOrName, RootOverride);

	Ensurer.Assert(BoundaryObject, `Unable to locate communication object <{tostring(EventOrName)}>.`);

	local ResolvedObject = BoundaryObject :: Instance;
	local ArgumentList: { [any]: any } = Arguments or { };
	local ArgumentCount: number = GetHighestIndex(ArgumentList);
	local ServerSide: boolean = RunService:IsServer();

	if ResolvedObject:IsA('RemoteEvent') or ResolvedObject:IsA('UnreliableRemoteEvent') then
		local RemoteObject = ResolvedObject :: RemoteEvent;

		if ServerSide then
			if TargetPlayer then
				RemoteObject:FireClient(TargetPlayer, table.unpack(ArgumentList, 1, ArgumentCount));
			else
				RemoteObject:FireAllClients(table.unpack(ArgumentList, 1, ArgumentCount));
			end
		else
			RemoteObject:FireServer(table.unpack(ArgumentList, 1, ArgumentCount));
		end

		return nil;
	elseif ResolvedObject:IsA('RemoteFunction') then
		if ServerSide then
			Ensurer.Rules({
				{ TargetPlayer, 'Player', 'IsA', 'InvokeClient requires a valid TargetPlayer.' },
			});

			return InvokeClientWithTimeout(
				ResolvedObject,
				TargetPlayer :: Player,
				ArgumentList,
				ArgumentCount,
				TimeoutSeconds or DefaultClientInvokeTimeoutSeconds
			);
		end

		return ResolvedObject:InvokeServer(table.unpack(ArgumentList, 1, ArgumentCount));
	elseif ResolvedObject:IsA('BindableEvent') then
		ResolvedObject:Fire(table.unpack(ArgumentList, 1, ArgumentCount));

		return nil;
	elseif ResolvedObject:IsA('BindableFunction') then
		return ResolvedObject:Invoke(table.unpack(ArgumentList, 1, ArgumentCount));
	end

	error(`[Blink] Unsupported communication instance class <{ResolvedObject.ClassName}>.`);
end



local EndpointRaw = { };

function EndpointRaw:FireServer( ...: any): ()
	local Target = self._Target or self;

	Target._Remote:FireServer( ... );
end

function EndpointRaw:FireClient(TargetPlayer: Player, ...: any): ()
	local Target = self._Target or self;

	Target._Remote:FireClient(TargetPlayer, ... );
end

function EndpointRaw:FireAllClients( ...: any): ()
	local Target = self._Target or self;

	Target._Remote:FireAllClients( ... );
end

Nester.AttachClassIndex(EndpointClass, {
	RawMethods = EndpointRaw,
});

function Network.Endpoints(): ({ string })
	local Names: { string } = { };

	for EndpointName: string in Endpoints do
		table.insert(Names, EndpointName);
	end

	table.sort(Names);

	return Names;
end

function Network.FunctionEndpoints(): ({ string })
	local Names: { string } = { };

	for EndpointName: string in FunctionEndpoints do
		table.insert(Names, EndpointName);
	end

	table.sort(Names);

	return Names;
end

local function CountEndpoints(): (number)
	local Total: number = 0;

	for _: string in Endpoints do
		Total += 1;
	end

	for _: string in FunctionEndpoints do
		Total += 1;
	end

	return Total;
end

Nester.AttachModuleProperties(Network, {
	EndpointCount = function(): (number)
		return CountEndpoints();
	end,
	MiddlewareCount = function(): (number)
		return #GlobalMiddlewares;
	end,
});

Registry.Register('Blink', {
	Query = function(): ({ Endpoints: { string }, FunctionEndpoints: { string } })
		return {
			Endpoints         = Network.Endpoints(),
			FunctionEndpoints = Network.FunctionEndpoints(),
		};
	end,
	Properties = {
		Count = function(): (number)
			return CountEndpoints();
		end,
		EndpointCount = function(): (number)
			return CountEndpoints();
		end,
		MiddlewareCount = function(): (number)
			return #GlobalMiddlewares;
		end,
	},
});



return Network;