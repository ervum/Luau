--!strict

---> Modern OOP Class, Service, and Controller factory supporting inheritance, opt-in mixins, automatic Janitor/Spawner scopes, Signal injection, Knit-style async lifecycle chaining, and optional dot/colon method binding.

local Constructor = { };



export type MixinDefinition = { [string]: any };

export type ClassDefinition = {
	Name:                  string,
	Extends:               any?,
	Mixins:                { MixinDefinition }?,
	Defaults:              { [string]: any }?,
	AutoJanitor:           boolean?,
	AutoScope:             boolean?,
	AutoSignals:           { string }?,
	Lifecycle:             boolean?,
	AsynchronousLifecycle: boolean?,
	AsynchronousMethods:   { string }?,
	BindMethods:           boolean?,
	Methods:               { [string]: (( ... any) -> ( ... any)) }?,
	RawMethods:            { [string]: (( ... any) -> ( ... any)) }?,
	ComputedProperties:    { [string]: ((self: any) -> (any)) }?,
	Initialize:            ((self: any, ... any) -> ())?,
	OnStart:               ((self: any, ... any) -> ( ... any))?,
	OnStop:                ((self: any, ... any) -> ( ... any))?,
	OnDestroy:             ((self: any) -> ())?,
};

export type ServiceEndpointSpecification = {
	Name:             string?,
	Schema:           { string }?,
	Unreliable:       boolean?,
	UseBinaryBuffer:  boolean?,
	RateLimitSeconds: number?,
	IsFunction:       boolean?,
};

export type ServiceDefinition = {
	Name:               string,
	Priority:           number?,
	AutoSignals:        { string }?,
	Client:             { [string]: ServiceEndpointSpecification }?,
	Initialize:         ((self: any) -> ())?,
	Start:              ((self: any) -> ())?,
	Shutdown:           ((self: any) -> ())?,
	Methods:            { [string]: (( ... any) -> ( ... any)) }?,
	RawMethods:         { [string]: (( ... any) -> ( ... any)) }?,
	ComputedProperties: { [string]: ((self: any) -> (any)) }?,
	[string]:           any,
};

export type ControllerDefinition = {
	Name:               string,
	Priority:           number?,
	AutoSignals:        { string }?,
	Initialize:         ((self: any) -> ())?,
	Start:              ((self: any) -> ())?,
	Shutdown:           ((self: any) -> ())?,
	Methods:            { [string]: (( ... any) -> ( ... any)) }?,
	RawMethods:         { [string]: (( ... any) -> ( ... any)) }?,
	ComputedProperties: { [string]: ((self: any) -> (any)) }?,
	[string]:           any,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;
local Nester = Library.Module.Nester;
local Serializer = Library.Module.Serializer;
local Janitor = Library.Module.Janitor;
local Signal = Library.Module.Signal;
local Promiser = Library.Module.Promiser;
local Spawner = Library.Module.Spawner;
local Blink = Library.Module.Blink;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;



local TableOperationsMixin: MixinDefinition = {
	Find = function(self: any, DotPath: string, Disambiguate: boolean?): (any)
		return Table.Find(self, DotPath, Disambiguate);
	end,

	Flatten = function(self: any, Disambiguate: boolean?, KeepTables: boolean?): ({ [any]: any })
		local Snapshot: { [string]: any } = self:Deconstruct();

		return Table.Flatten(Snapshot, Disambiguate, KeepTables);
	end,

	Merge = function(self: any, SourceTable: { [any]: any }, Overwrite: boolean?): (any)
		Table.Merge(self, SourceTable, (Overwrite ~= false), true);

		return self;
	end,
};

local SerializableMixin: MixinDefinition = {
	Serialize = function(self: any, Blacklist: { string }?): (any)
		return Serializer.Encode(self:Deconstruct(Blacklist));
	end,

	SerializeJSON = function(self: any, Blacklist: { string }?): (string)
		return Serializer.EncodeJSON(self:Deconstruct(Blacklist));
	end,
};

Constructor.Mixins = {
	TableOperations = TableOperationsMixin,
	Serializable    = SerializableMixin,
};



local function CopyDictionary(Source: { [any]: any }): ({ [any]: any })
	local Result: { [any]: any } = { };

	for Key: any, Value: any in Source do
		Result[Key] = Value;
	end

	return Result;
end

local function BindInstanceMethods(InstanceObject: { [string]: any }, MethodTable: { [string]: any }): ()
	for MethodName: string, MemberValue: any in MethodTable do
		if (typeof(MemberValue) ~= 'function') then continue end
		if (string.sub(MethodName, 1, 2) == '__') then continue end
		if (MethodName == 'New') or (MethodName == 'Is') or (MethodName == 'Extend') then continue end

		local RawCallback: (( ... any) -> ( ... any)) = MemberValue;

		InstanceObject[MethodName] = function( ...: any): ( ... any)
			if (select(1, ... ) == InstanceObject) then
				return RawCallback( ... );
			end

			return RawCallback(InstanceObject, ... );
		end;
	end
end

local function BuildBlueprint(Definition: ClassDefinition, ParentBlueprint: any?): (any)
	Ensurer.Rules({
		{ Definition, 'table' },
		{ Definition.Name, 'string' },
	});

	local ClassName: string = Definition.Name;
	local BaseBlueprint: any = ParentBlueprint or Definition.Extends;
	local HasLifecycle: boolean = (Definition.Lifecycle == true) or (Definition.AsynchronousLifecycle == true);
	local IsAsynchronousLifecycle: boolean = (Definition.AsynchronousLifecycle == true);
	local UseJanitor: boolean = (Definition.AutoJanitor ~= false) and (Definition.AutoJanitor == true or HasLifecycle or (Definition.AutoSignals ~= nil));
	local UseScope: boolean = (Definition.AutoScope == true) or IsAsynchronousLifecycle;
	local ShouldBindMethods: boolean = (Definition.BindMethods == true);
	local AutoSignalNames: { string } = Definition.AutoSignals or { };
	local AsynchronousMethodSet: { [string]: boolean } = { };

	if Definition.AsynchronousMethods then
		for _: number, MethodName: string in Definition.AsynchronousMethods do
			AsynchronousMethodSet[MethodName] = true;
		end
	end

	local ClassTable: { [string]: any } = {
		ClassName = ClassName,
		Super     = BaseBlueprint,
	};

	ClassTable.__index = ClassTable;
	ClassTable.__tostring = function(self: any): (string)
		if (typeof(self.Name) == 'string') and (self.Name ~= '') then
			return `<{ClassName}:{self.Name}>`;
		end

		return `<{ClassName}>`;
	end;

	if BaseBlueprint then
		setmetatable(ClassTable, { __index = BaseBlueprint });
	end

	local MergedRawMethods: { [string]: any }? = nil;

	if BaseBlueprint and (typeof(BaseBlueprint.Raw) == 'table') then
		MergedRawMethods = CopyDictionary(BaseBlueprint.Raw);
	end

	if Definition.RawMethods then
		if not MergedRawMethods then
			MergedRawMethods = { };
		end

		for RawMethodName: string, RawMethodFunction in Definition.RawMethods do
			(MergedRawMethods :: { [string]: any })[RawMethodName] = function(self: any, ...: any): ( ... any)
				local Target = (typeof(self) == 'table' and self._Target) or self;

				return RawMethodFunction(Target, ... );
			end;
		end
	end

	if MergedRawMethods or Definition.ComputedProperties or (BaseBlueprint and (typeof(BaseBlueprint.__index) == 'function')) then
		local ParentIndex: any = nil;

		if BaseBlueprint then
			ParentIndex = (typeof(BaseBlueprint.__index) == 'function') and BaseBlueprint.__index or BaseBlueprint;
		end

		Nester.AttachClassIndex(ClassTable, {
			RawMethods         = MergedRawMethods,
			ComputedProperties = Definition.ComputedProperties,
			ParentIndex        = ParentIndex,
		});
	end

	---> Apply opt-in mixins first so class-defined methods override mixin defaults cleanly.
	if Definition.Mixins then
		for _: number, Mixin in Definition.Mixins do
			for Key: string, Value: any in Mixin do
				ClassTable[Key] = Value;
			end
		end
	end

	if Definition.Methods then
		for MethodName: string, MethodFunction in Definition.Methods do
			if AsynchronousMethodSet[MethodName] then
				ClassTable[MethodName] = Spawner.Wrap(MethodFunction);
			else
				ClassTable[MethodName] = MethodFunction;
			end
		end
	end

	function ClassTable.Is(Candidate: any): (boolean)
		if (typeof(Candidate) ~= 'table') then
			return false;
		end

		local Metatable: any = getmetatable(Candidate);

		while Metatable do
			if (Metatable == ClassTable) then
				return true;
			end

			local ParentMetatable: any = getmetatable(Metatable);
			Metatable = (typeof(ParentMetatable) == 'table') and ParentMetatable.__index or nil;
		end

		return false;
	end

	function ClassTable:GetJanitor(): (any?)
		return self._Janitor;
	end

	function ClassTable:GetScope(): (any?)
		return self._Scope;
	end

	function ClassTable:IsRunning(): (boolean)
		return (self._Running == true);
	end

	function ClassTable:IsDestroyed(): (boolean)
		return (self._Destroyed == true);
	end

	function ClassTable:Deconstruct(Blacklist: { string }?): ({ [string]: any })
		local Excluded: { [string]: boolean } = {
			_Janitor     = true,
			_Scope       = true,
			_Running     = true,
			_Destroyed   = true,
			_StartPromise = true,
		};

		for _: number, SignalName: string in AutoSignalNames do
			Excluded[SignalName] = true;
		end

		if Blacklist then
			for _: number, KeyName: string in Blacklist do
				Excluded[KeyName] = true;
			end
		end

		local Snapshot: { [string]: any } = { };

		for Key: any, Value: any in self do
			if (typeof(Key) ~= 'string') or Excluded[Key] or (typeof(Value) == 'function') then continue end

			if (typeof(Value) == 'table') then
				if Signal.Is(Value) or Janitor.Is(Value) or Promiser.Is(Value) then continue end

				Snapshot[Key] = Table.Clone(Value);
			else
				Snapshot[Key] = Value;
			end
		end

		return Snapshot;
	end

	function ClassTable:Clone(Overrides: { [string]: any }?, Blacklist: { string }?): (any)
		local DataCopy: { [string]: any } = self:Deconstruct(Blacklist);

		if Overrides then
			for Key: string, Value: any in Overrides do
				DataCopy[Key] = Value;
			end
		end

		local ClonedInstance = ClassTable.New();

		for Key: string, Value: any in DataCopy do
			ClonedInstance[Key] = Value;
		end

		return ClonedInstance;
	end

	if HasLifecycle then
		if IsAsynchronousLifecycle then
			function ClassTable:Start( ...: any): (any)
				if self._Destroyed then
					return Promiser.Reject(`[{ClassName}] Cannot start a destroyed instance.`);
				end

				if self._Running then
					return self._StartPromise or Promiser.Resolve(self);
				end

				self._Running = true;

				if not Definition.OnStart then
					local ReadyPromise = Promiser.Resolve(self);
					self._StartPromise = ReadyPromise;

					return ReadyPromise;
				end

				local StartPromise = Spawner.Run(Definition.OnStart, self, ... ):Then(function( ...: any): ( ... any)
					if (select('#', ... ) == 0) then
						return self;
					end

					return ... ;
				end):Catch(function(ErrorReason: any): (any)
					self._Running = false;
					self._StartPromise = nil;

					return Promiser.Reject(ErrorReason);
				end);

				self._StartPromise = StartPromise;

				return StartPromise;
			end

			function ClassTable:Stop( ...: any): (any)
				if not self._Running then
					return Promiser.Resolve(self);
				end

				self._Running = false;
				self._StartPromise = nil;

				if self._Scope then
					self._Scope:CancelAll();
				end

				if not Definition.OnStop then
					return Promiser.Resolve(self);
				end

				return Spawner.Run(Definition.OnStop, self, ... ):Then(function( ...: any): ( ... any)
					if (select('#', ... ) == 0) then
						return self;
					end

					return ... ;
				end);
			end
		else
			function ClassTable:Start( ...: any): (any)
				if self._Destroyed or self._Running then
					return self;
				end

				self._Running = true;

				if Definition.OnStart then
					Definition.OnStart(self, ... );
				end

				return self;
			end

			function ClassTable:Stop( ...: any): (any)
				if not self._Running then
					return self;
				end

				self._Running = false;

				if self._Scope then
					self._Scope:CancelAll();
				end

				if Definition.OnStop then
					Definition.OnStop(self, ... );
				end

				return self;
			end
		end
	end

	function ClassTable:Destroy(): ()
		if self._Destroyed then return end

		if self._Running and HasLifecycle then
			self._Running = false;
			self._StartPromise = nil;

			if Definition.OnStop then
				Blunderer.Try(Definition.OnStop, self);
			end
		end

		self._Destroyed = true;

		if Definition.OnDestroy then
			Blunderer.Try(Definition.OnDestroy, self);
		end

		if self._Scope then
			self._Scope:Destroy();
			self._Scope = nil;
		end

		if self._Janitor then
			self._Janitor:Destroy();
			self._Janitor = nil;
		end
	end

	function ClassTable.New( ...: any): (any)
		local InstanceObject: { [string]: any } = Definition.Defaults and Table.Clone(Definition.Defaults) or { };
		InstanceObject._Running = false;
		InstanceObject._Destroyed = false;

		if UseJanitor then
			InstanceObject._Janitor = Janitor.New();
		end

		if UseScope then
			InstanceObject._Scope = Spawner.CreateScope();

			if InstanceObject._Janitor then
				InstanceObject._Janitor:Add(InstanceObject._Scope, 'Destroy');
			end
		end

		for _: number, SignalName: string in AutoSignalNames do
			local CreatedSignal = Signal.New();
			InstanceObject[SignalName] = CreatedSignal;

			if InstanceObject._Janitor then
				InstanceObject._Janitor:Add(CreatedSignal, 'Destroy');
			end
		end

		setmetatable(InstanceObject, ClassTable);

		if ShouldBindMethods then
			BindInstanceMethods(InstanceObject, ClassTable);
		end

		if Definition.Initialize then
			Definition.Initialize(InstanceObject, ... );
		end

		return InstanceObject;
	end

	function ClassTable.Extend(SubclassDefinition: ClassDefinition): (any)
		local MergedDefinition: ClassDefinition = CopyDictionary(SubclassDefinition) :: any;
		MergedDefinition.Extends = ClassTable;

		return BuildBlueprint(MergedDefinition, ClassTable);
	end

	return ClassTable;
end

local function BuildSingletonModule(Definition: (ServiceDefinition | ControllerDefinition), IsService: boolean): (any)
	Ensurer.Rules({
		{ Definition, 'table' },
		{ Definition.Name, 'string' },
		{ Definition.Priority, 'number?' },
	});

	local ReservedKeys: { [string]: boolean } = {
		Name               = true,
		Priority           = true,
		AutoSignals        = true,
		Client             = true,
		Initialize         = true,
		Start              = true,
		Shutdown           = true,
		Methods            = true,
		RawMethods         = true,
		ComputedProperties = true,
	};

	local ModuleObject: { [string]: any } = {
		Name     = Definition.Name,
		Priority = Definition.Priority or 0,
		Client   = { },
		_Janitor = nil,
		_Scope   = nil,
		_Running = false,
	};

	---> Copy custom public methods & properties directly onto the singleton module table.
	for Key: string, Value: any in Definition do
		if not ReservedKeys[Key] then
			ModuleObject[Key] = Value;
		end
	end

	if Definition.Methods then
		for MethodName: string, MethodFunction in Definition.Methods do
			ModuleObject[MethodName] = MethodFunction;
		end
	end

	if Definition.RawMethods then
		local RawTable: { [string]: any } = { };

		for MethodName: string, MethodFunction in Definition.RawMethods do
			RawTable[MethodName] = MethodFunction;
		end

		ModuleObject.Raw = table.freeze(RawTable);
	end

	if Definition.ComputedProperties then
		local BoundGetters: { [string]: (() -> (any)) } = { };

		for PropertyName: string, Getter in Definition.ComputedProperties do
			BoundGetters[PropertyName] = function(): (any)
				return Getter(ModuleObject);
			end;
		end

		Nester.AttachModuleProperties(ModuleObject, BoundGetters);
	end

	local AutoSignalNames: { string } = Definition.AutoSignals or { };
	local ClientSpecifications = IsService and (Definition :: ServiceDefinition).Client or nil;
	local UserInitialize = Definition.Initialize;
	local UserStart = Definition.Start;
	local UserShutdown = Definition.Shutdown;

	function ModuleObject.GetJanitor(): (any)
		if not ModuleObject._Janitor then
			ModuleObject._Janitor = Janitor.New();
		end

		return ModuleObject._Janitor;
	end

	function ModuleObject.GetScope(): (any)
		if not ModuleObject._Scope then
			ModuleObject._Scope = Spawner.CreateScope();

			if ModuleObject._Janitor then
				ModuleObject._Janitor:Add(ModuleObject._Scope, 'Destroy');
			end
		end

		return ModuleObject._Scope;
	end

	function ModuleObject.Initialize(): ()
		ModuleObject._Janitor = Janitor.New();
		ModuleObject._Scope = Spawner.CreateScope();
		ModuleObject._Janitor:Add(ModuleObject._Scope, 'Destroy');

		for _: number, SignalName: string in AutoSignalNames do
			local CreatedSignal = Signal.New();
			ModuleObject[SignalName] = CreatedSignal;
			ModuleObject._Janitor:Add(CreatedSignal, 'Destroy');
		end

		if ClientSpecifications then
			for EndpointKey: string, Specification in ClientSpecifications do
				local EndpointName: string = Specification.Name or `{Definition.Name}_{EndpointKey}`;

				if Specification.IsFunction then
					ModuleObject.Client[EndpointKey] = Blink.DefineFunction({
						Name             = EndpointName,
						Schema           = Specification.Schema :: any,
						RateLimitSeconds = Specification.RateLimitSeconds,
					});
				else
					ModuleObject.Client[EndpointKey] = Blink.Define({
						Name             = EndpointName,
						Schema           = Specification.Schema :: any,
						Unreliable       = Specification.Unreliable,
						UseBinaryBuffer  = Specification.UseBinaryBuffer,
						RateLimitSeconds = Specification.RateLimitSeconds,
					});
				end
			end
		end

		if UserInitialize then
			UserInitialize(ModuleObject);
		end
	end

	function ModuleObject.Start(): ()
		if ModuleObject._Running then return end

		ModuleObject._Running = true;

		if UserStart then
			UserStart(ModuleObject);
		end
	end

	function ModuleObject.Shutdown(): ()
		if not ModuleObject._Running and not ModuleObject._Janitor then return end

		ModuleObject._Running = false;

		if UserShutdown then
			Blunderer.Try(UserShutdown, ModuleObject);
		end

		if ModuleObject._Janitor then
			ModuleObject._Janitor:Destroy();
			ModuleObject._Janitor = nil;
		end

		ModuleObject._Scope = nil;
	end

	return ModuleObject;
end



function Constructor.Class(Definition: ClassDefinition): (any)
	return BuildBlueprint(Definition, nil);
end

function Constructor.Service(Definition: ServiceDefinition): (any)
	return BuildSingletonModule(Definition, true);
end

function Constructor.Controller(Definition: ControllerDefinition): (any)
	return BuildSingletonModule(Definition, false);
end



return Constructor;
