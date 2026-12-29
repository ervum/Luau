--!strict

---> Lightweight Entity-Component-System world with smallest-store query intersection, component Signals, and Pulse system scheduling.

local ECS = { };
ECS.__index = ECS;



export type SystemDefinition = {
	Name:     string,
	Priority: number?,
	Update:   ((World: WorldObject, DeltaTime: number) -> ()),
};

export type WorldObject = {
	EntityCount:    number,
	SystemCount:    number,
	Destroyed:      boolean,
	Raw:            any,
	Spawn:          ((self: WorldObject, InitialComponents: { [string]: any }?) -> (number)),
	Despawn:        ((self: WorldObject, Entity: number) -> ()),
	IsAlive:        ((self: WorldObject, Entity: number) -> (boolean)),
	Set:            ((self: WorldObject, Entity: number, ComponentName: string, Value: any) -> ()),
	Get:            ((self: WorldObject, Entity: number, ComponentName: string) -> (any)),
	Has:            ((self: WorldObject, Entity: number, ComponentName: string) -> (boolean)),
	Remove:         ((self: WorldObject, Entity: number, ComponentName: string) -> ()),
	Query:          ((self: WorldObject, ComponentNames: { string }) -> (() -> (number?, ... any))),
	OnAdded:        ((self: WorldObject, ComponentName: string, Callback: ((Entity: number, Value: any) -> ())) -> (any)),
	OnRemoved:      ((self: WorldObject, ComponentName: string, Callback: ((Entity: number, OldValue: any) -> ())) -> (any)),
	GetEntityCount: ((self: WorldObject) -> (number)),
	GetSystemNames: ((self: WorldObject) -> ({ string })),
	RegisterSystem: ((self: WorldObject, Definition: SystemDefinition) -> (WorldObject)),
	Step:           ((self: WorldObject, DeltaTime: number) -> ()),
	Start:          ((self: WorldObject, SignalType: string?) -> (WorldObject)),
	Stop:           ((self: WorldObject) -> (WorldObject)),
	Destroy:        ((self: WorldObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;
local Signal = Library.Module.Signal;
local Janitor = Library.Module.Janitor;
local Pulse = Library.Module.Pulse;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;



function ECS.New(): (WorldObject)
	local InstanceObject = {
		_NextEntity       = 0,
		_EntityCount      = 0,
		_Alive            = { } :: { [number]: boolean },
		_Stores           = { } :: { [string]: { [number]: any } },
		_StoreCounts      = { } :: { [string]: number },
		_EntityComponents = { } :: { [number]: { [string]: boolean } },
		_AddedSignals     = { } :: { [string]: any },
		_RemovedSignals   = { } :: { [string]: any },
		_Systems          = { } :: { SystemDefinition },
		_SystemsDirty     = false,
		_Janitor          = Janitor.New(),
		_Destroyed        = false,
	};

	setmetatable(InstanceObject, ECS);

	return (InstanceObject :: any) :: WorldObject;
end

function ECS:Spawn(InitialComponents: { [string]: any }?): (number)
	Ensurer.Assert(not self._Destroyed, 'Cannot spawn entity in a destroyed ECS world.');

	self._NextEntity += 1;
	local Entity: number = self._NextEntity;

	self._Alive[Entity] = true;
	self._EntityCount += 1;
	self._EntityComponents[Entity] = { };

	if InitialComponents then
		for ComponentName: string, ComponentValue: any in InitialComponents do
			self:Set(Entity, ComponentName, ComponentValue);
		end
	end

	return Entity;
end

function ECS:IsAlive(Entity: number): (boolean)
	return (self._Alive[Entity] == true);
end

function ECS:Despawn(Entity: number): ()
	if not self._Alive[Entity] then return end

	local ComponentSet = self._EntityComponents[Entity];

	if ComponentSet then
		for ComponentName: string in table.clone(ComponentSet) do
			self:Remove(Entity, ComponentName);
		end
	end

	self._Alive[Entity] = nil;
	self._EntityCount = math.max(0, (self._EntityCount - 1));
	self._EntityComponents[Entity] = nil;
end

function ECS:Set(Entity: number, ComponentName: string, Value: any): ()
	Ensurer.Assert(self._Alive[Entity], `Cannot set component '{ComponentName}' on dead entity {Entity}.`);
	Ensurer.Rules({
		{ ComponentName, 'string' },
	});

	if (Value == nil) then
		self:Remove(Entity, ComponentName);

		return;
	end

	local Store = self._Stores[ComponentName];

	if not Store then
		Store = { };
		self._Stores[ComponentName] = Store;
		self._StoreCounts[ComponentName] = 0;
	end

	local IsNew: boolean = (Store[Entity] == nil);
	Store[Entity] = Value;

	if IsNew then
		self._StoreCounts[ComponentName] += 1;
		self._EntityComponents[Entity][ComponentName] = true;

		local AddedSignal = self._AddedSignals[ComponentName];

		if AddedSignal then
			AddedSignal:Fire(Entity, Value);
		end
	end
end

function ECS:Get(Entity: number, ComponentName: string): (any)
	local Store = self._Stores[ComponentName];

	return Store and Store[Entity] or nil;
end

function ECS:Has(Entity: number, ComponentName: string): (boolean)
	local Store = self._Stores[ComponentName];

	return (Store ~= nil) and (Store[Entity] ~= nil);
end

function ECS:Remove(Entity: number, ComponentName: string): ()
	local Store = self._Stores[ComponentName];

	if not Store or (Store[Entity] == nil) then return end

	local PreviousValue: any = Store[Entity];
	Store[Entity] = nil;
	self._StoreCounts[ComponentName] = math.max(0, (self._StoreCounts[ComponentName] - 1));

	if self._EntityComponents[Entity] then
		self._EntityComponents[Entity][ComponentName] = nil;
	end

	local RemovedSignal = self._RemovedSignals[ComponentName];

	if RemovedSignal then
		RemovedSignal:Fire(Entity, PreviousValue);
	end
end

function ECS:Query(ComponentNames: { string }): (() -> (number?, ... any))
	Ensurer.Rules({
		{ ComponentNames, 'table' },
	});

	local ComponentCount: number = #ComponentNames;

	if (ComponentCount == 0) then
		return function(): (number?) return nil end :: (() -> (number?, ... any));
	end

	---> Pick the smallest component store to minimize intersection checks.
	local SmallestStore: { [number]: any }? = nil;
	local SmallestCount: number = math.huge;
	local ResolvedStores: { { [number]: any } } = table.create(ComponentCount);

	for Index: number = 1, ComponentCount do
		local Name: string = ComponentNames[Index];
		local Store = self._Stores[Name];

		if not Store or (self._StoreCounts[Name] == 0) then
			return function(): (number?) return nil end :: (() -> (number?, ... any));
		end

		ResolvedStores[Index] = Store;

		local Count: number = self._StoreCounts[Name];

		if (Count < SmallestCount) then
			SmallestCount = Count;
			SmallestStore = Store;
		end
	end

	local DrivingStore = SmallestStore :: { [number]: any };
	local CursorEntity: number? = nil;
	local ResultBuffer: { any } = table.create(ComponentCount);

	return function(): (number?, ... any)
		while true do
			local NextEntity: number? = next(DrivingStore, CursorEntity);
			CursorEntity = NextEntity;

			if (NextEntity == nil) then
				return nil;
			end

			local MatchesAll: boolean = true;

			for Index: number = 1, ComponentCount do
				local ComponentValue: any = ResolvedStores[Index][NextEntity];

				if (ComponentValue == nil) then
					MatchesAll = false;

					break;
				end

				ResultBuffer[Index] = ComponentValue;
			end

			if MatchesAll then
				return NextEntity, table.unpack(ResultBuffer, 1, ComponentCount);
			end
		end
	end :: (() -> (number?, ... any));
end

function ECS:OnAdded(ComponentName: string, Callback: ((Entity: number, Value: any) -> ())): (any)
	local TargetSignal = self._AddedSignals[ComponentName];

	if not TargetSignal then
		TargetSignal = Signal.New();
		self._AddedSignals[ComponentName] = TargetSignal;
		self._Janitor:Add(TargetSignal, 'Destroy');
	end

	return TargetSignal:Connect(Callback);
end

function ECS:OnRemoved(ComponentName: string, Callback: ((Entity: number, OldValue: any) -> ())): (any)
	local TargetSignal = self._RemovedSignals[ComponentName];

	if not TargetSignal then
		TargetSignal = Signal.New();
		self._RemovedSignals[ComponentName] = TargetSignal;
		self._Janitor:Add(TargetSignal, 'Destroy');
	end

	return TargetSignal:Connect(Callback);
end

function ECS:RegisterSystem(Definition: SystemDefinition): (WorldObject)
	Ensurer.Rules({
		{ Definition, 'table' },
		{ Definition.Name, 'string' },
		{ Definition.Update, 'function' },
	});

	table.insert(self._Systems, Definition);
	self._SystemsDirty = true;

	return (self :: any) :: WorldObject;
end

function ECS:Step(DeltaTime: number): ()
	if self._Destroyed then return end

	if self._SystemsDirty then
		self._SystemsDirty = false;

		table.sort(self._Systems, function(Left: SystemDefinition, Right: SystemDefinition): (boolean)
			return ((Left.Priority or 0) > (Right.Priority or 0));
		end);
	end

	for _: number, System in self._Systems do
		Blunderer.Try(System.Update, self, DeltaTime);
	end
end

function ECS:Start(SignalType: string?): (WorldObject)
	if self._Destroyed then
		return (self :: any) :: WorldObject;
	end

	local Handle = Pulse.Start({
		Method = function(DeltaTime: number): ()
			self:Step(DeltaTime);
		end,
		Await         = 0.0,
		SignalType    = SignalType or 'Heartbeat',
		PassDeltaTime = { true },
	});

	self._Janitor:Add(Handle, 'Stop', 'SystemPulse');

	return (self :: any) :: WorldObject;
end

function ECS:Stop(): (WorldObject)
	self._Janitor:Remove('SystemPulse');

	return (self :: any) :: WorldObject;
end

function ECS:GetEntityCount(): (number)
	return self._EntityCount;
end

function ECS:GetSystemNames(): ({ string })
	local Names: { string } = table.create(#self._Systems);

	for Index: number, System in self._Systems do
		Names[Index] = System.Name;
	end

	return Names;
end

function ECS:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:Stop();
	self._Janitor:Destroy();
	self._EntityCount = 0;
	table.clear(self._Alive);
	table.clear(self._Stores);
	table.clear(self._StoreCounts);
	table.clear(self._EntityComponents);
	table.clear(self._Systems);
end

local ECSRaw = { };

function ECSRaw:Set(Entity: number, ComponentName: string, Value: any): ()
	local Target = self._Target or self;
	local Store = Target._Stores[ComponentName];

	if not Store then
		Store = { };
		Target._Stores[ComponentName] = Store;
		Target._StoreCounts[ComponentName] = 0;
	end

	if (Value == nil) then
		if (Store[Entity] ~= nil) then
			Store[Entity] = nil;
			Target._StoreCounts[ComponentName] = math.max(0, (Target._StoreCounts[ComponentName] - 1));

			if Target._EntityComponents[Entity] then
				Target._EntityComponents[Entity][ComponentName] = nil;
			end
		end

		return;
	end

	local IsNew: boolean = (Store[Entity] == nil);
	Store[Entity] = Value;

	if IsNew then
		Target._StoreCounts[ComponentName] += 1;
		Target._EntityComponents[Entity][ComponentName] = true;
	end
end

function ECSRaw:Get(Entity: number, ComponentName: string): (any)
	local Target = self._Target or self;
	local Store = Target._Stores[ComponentName];

	return Store and Store[Entity] or nil;
end

function ECSRaw:Remove(Entity: number, ComponentName: string): ()
	local Target = self._Target or self;
	local Store = Target._Stores[ComponentName];

	if not Store or (Store[Entity] == nil) then return end

	Store[Entity] = nil;
	Target._StoreCounts[ComponentName] = math.max(0, (Target._StoreCounts[ComponentName] - 1));

	if Target._EntityComponents[Entity] then
		Target._EntityComponents[Entity][ComponentName] = nil;
	end
end

function ECSRaw:Step(DeltaTime: number): ()
	local Target = self._Target or self;

	if Target._SystemsDirty then
		Target._SystemsDirty = false;

		table.sort(Target._Systems, function(Left: SystemDefinition, Right: SystemDefinition): (boolean)
			return ((Left.Priority or 0) > (Right.Priority or 0));
		end);
	end

	for _: number, System in Target._Systems do
		System.Update(Target, DeltaTime);
	end
end

Nester.AttachClassIndex(ECS, {
	RawMethods = ECSRaw,
	ComputedProperties = {
		EntityCount = function(Target: any): (number)
			return Target._EntityCount;
		end,
		SystemCount = function(Target: any): (number)
			return #Target._Systems;
		end,
		Destroyed = function(Target: any): (boolean)
			return Target._Destroyed;
		end,
	},
});



return ECS;