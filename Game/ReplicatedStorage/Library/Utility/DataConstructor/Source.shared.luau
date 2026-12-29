--!strict

---> Reactive typed data container unifying schema merging, dot-path mutations, Signal subscriptions, Janitor cleanup, and Serializer snapshots.

local DataConstructor = { };
DataConstructor.__index = DataConstructor;



export type DataChangedCallback = ((NewValue: any, OldValue: any) -> ());

export type DataConstructorObject = {
	Changed:        any,
	Keys:           { string },
	Destroyed:      boolean,
	Raw:            any,
	Get:            ((self: DataConstructorObject, DotPath: string?) -> (any)),
	Set:            ((self: DataConstructorObject, DotPath: string, NewValue: any) -> (boolean)),
	GetKeys:        ((self: DataConstructorObject) -> ({ string })),
	Increment:      ((self: DataConstructorObject, DotPath: string, Delta: number) -> (number)),
	BatchUpdate:    ((self: DataConstructorObject, Updates: { [string]: any }) -> ()),
	Reset:          ((self: DataConstructorObject, DotPath: string?) -> ()),
	Snapshot:       ((self: DataConstructorObject) -> ({ [string]: any })),
	Serialize:      ((self: DataConstructorObject) -> (any)),
	SerializeJSON:  ((self: DataConstructorObject) -> (string)),
	LoadSerialized: ((self: DataConstructorObject, Payload: any) -> ()),
	LoadJSON:       ((self: DataConstructorObject, JSONString: string) -> ()),
	OnChanged:      ((self: DataConstructorObject, DotPath: string, Callback: DataChangedCallback) -> (any)),
	Destroy:        ((self: DataConstructorObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;
local Enumerated = Library.Module.Enumerated;
local Signal = Library.Module.Signal;
local Janitor = Library.Module.Janitor;
local Serializer = Library.Module.Serializer;
local Table = Library.Module.Table;
local Ensurer = Library.Module.Ensurer;



local function ValuesEqual(FirstValue: any, SecondValue: any): (boolean)
	if (typeof(FirstValue) == 'table') and (typeof(SecondValue) == 'table') then
		return Table.Compare(FirstValue, SecondValue, 0);
	end

	return (FirstValue == SecondValue);
end

local function ResolveSegmentKey(Container: { [any]: any }, Segment: string): (any)
	if (Container[Segment] ~= nil) then
		return Segment;
	end

	local NumericKey: number? = tonumber(Segment);

	if (NumericKey ~= nil) and (Container[NumericKey] ~= nil) then
		return NumericKey;
	end

	return Segment;
end

local function SetNestedValue(RootTable: { [any]: any }, DotPath: string, NewValue: any): ()
	local Segments: { string } = { };

	for Segment: string in string.gmatch(DotPath, '[^%.]+') do
		table.insert(Segments, Segment);
	end

	local SegmentCount: number = #Segments;

	if (SegmentCount == 0) then return end

	local Cursor: { [any]: any } = RootTable;

	for Index: number = 1, (SegmentCount - 1) do
		local Key: any = ResolveSegmentKey(Cursor, Segments[Index]);

		if (typeof(Cursor[Key]) ~= 'table') then
			if (NewValue == nil) then return end

			Cursor[Key] = { };
		end

		Cursor = Cursor[Key];
	end

	local FinalKey: any = ResolveSegmentKey(Cursor, Segments[SegmentCount]);
	Cursor[FinalKey] = (typeof(NewValue) == 'table') and Table.Clone(NewValue) or NewValue;
end



function DataConstructor.New(SchemaDefaults: { [string]: any }, InitialData: { [string]: any }?): (DataConstructorObject)
	Ensurer.Rules({
		{ SchemaDefaults, 'table' },
		{ InitialData, 'table?' },
	});

	local DefaultsCopy = Table.Clone(SchemaDefaults);
	local InitialState = InitialData and Table.Clone(InitialData) or Table.Clone(SchemaDefaults);

	Table.Merge(InitialState, DefaultsCopy, false, true);

	local ChangedSignal = Signal.New();
	local LifecycleJanitor = Janitor.New();

	LifecycleJanitor:Add(ChangedSignal, 'Destroy');

	local InstanceObject = {
		Changed      = ChangedSignal,
		_Schema      = DefaultsCopy,
		_Data        = InitialState,
		_PathSignals = { },
		_Janitor     = LifecycleJanitor,
		_Destroyed   = false,
	};

	setmetatable(InstanceObject, DataConstructor);

	return (InstanceObject :: any) :: DataConstructorObject;
end

function DataConstructor:Get(DotPath: string?): (any)
	if not DotPath or (DotPath == '') then
		return Table.Clone(self._Data);
	end

	local Value: any = Table.Find(self._Data, DotPath, true);

	if (typeof(Value) == 'table') then
		return Table.Clone(Value);
	end

	return Value;
end

function DataConstructor:Set(DotPath: string, NewValue: any): (boolean)
	Ensurer.Rules({
		{ DotPath, 'string' },
	});

	if self._Destroyed then
		return false;
	end

	local OldValue: any = Table.Find(self._Data, DotPath, true);
	local OldCopy: any = (typeof(OldValue) == 'table') and Table.Clone(OldValue) or OldValue;

	if ValuesEqual(OldCopy, NewValue) then
		return false;
	end

	SetNestedValue(self._Data, DotPath, NewValue);

	local CurrentCopy: any = (typeof(NewValue) == 'table') and Table.Clone(NewValue) or NewValue;
	self.Changed:Fire(DotPath, CurrentCopy, OldCopy);

	local PathSignal = self._PathSignals[DotPath];

	if PathSignal then
		PathSignal:Fire(CurrentCopy, OldCopy);
	end

	return true;
end

function DataConstructor:Increment(DotPath: string, Delta: number): (number)
	Ensurer.Rules({
		{ DotPath, 'string' },
		{ Delta, 'number' },
	});

	local Current: any = self:Get(DotPath);
	local BaseNumber: number = (typeof(Current) == 'number') and Current or 0.0;
	local NextValue: number = (BaseNumber + Delta);

	self:Set(DotPath, NextValue);

	return NextValue;
end

function DataConstructor:BatchUpdate(Updates: { [string]: any }): ()
	Ensurer.Rules({
		{ Updates, 'table' },
	});

	if self._Destroyed then return end

	for DotPath: string, UpdatedValue: any in Updates do
		self:Set(DotPath, UpdatedValue);
	end
end

function DataConstructor:Reset(DotPath: string?): ()
	if self._Destroyed then return end

	if not DotPath or (DotPath == '') then
		local PreviousSnapshot = Table.Clone(self._Data);
		local FreshDefaults = Table.Clone(self._Schema);
		self._Data = FreshDefaults;

		self.Changed:Fire(Enumerated.DataConstructor.AllPaths, Table.Clone(FreshDefaults), PreviousSnapshot);

		for TrackedPath: string, PathSignal in self._PathSignals do
			PathSignal:Fire(self:Get(TrackedPath), Table.Find(PreviousSnapshot, TrackedPath, true));
		end

		return;
	end

	local DefaultValue: any = Table.Find(self._Schema, DotPath, true);
	self:Set(DotPath, (typeof(DefaultValue) == 'table') and Table.Clone(DefaultValue) or DefaultValue);
end

function DataConstructor:Snapshot(): ({ [string]: any })
	return Table.Clone(self._Data);
end

function DataConstructor:Serialize(): (any)
	return Serializer.Encode(self._Data);
end

function DataConstructor:SerializeJSON(): (string)
	return Serializer.EncodeJSON(self._Data);
end

function DataConstructor:LoadSerialized(Payload: any): ()
	if self._Destroyed then return end

	local Decoded: any = Serializer.Decode(Payload);
	Ensurer.Rules({
		{ Decoded, 'table', 'Type', 'Expected table payload in DataConstructor:LoadSerialized.' },
	});

	local PreviousSnapshot = Table.Clone(self._Data);

	Table.Merge(Decoded, Table.Clone(self._Schema), false, true);
	self._Data = Decoded;

	self.Changed:Fire(Enumerated.DataConstructor.AllPaths, self:Snapshot(), PreviousSnapshot);

	for TrackedPath: string, PathSignal in self._PathSignals do
		local NextValue: any = self:Get(TrackedPath);
		local PreviousValue: any = Table.Find(PreviousSnapshot, TrackedPath, true);

		if not ValuesEqual(PreviousValue, NextValue) then
			PathSignal:Fire(NextValue, PreviousValue);
		end
	end
end

function DataConstructor:LoadJSON(JSONString: string): ()
	Ensurer.Rules({
		{ JSONString, 'string' },
	});

	self:LoadSerialized(Serializer.DecodeJSON(JSONString));
end

function DataConstructor:OnChanged(DotPath: string, Callback: DataChangedCallback): (any)
	Ensurer.Rules({
		{ DotPath, 'string' },
		{ Callback, 'function' },
	});
	Ensurer.Assert(not self._Destroyed, 'Cannot subscribe to a destroyed DataConstructor.');

	local PathSignal = self._PathSignals[DotPath];

	if not PathSignal then
		local CreatedSignal = Signal.New();
		self._PathSignals[DotPath] = CreatedSignal;
		self._Janitor:Add(CreatedSignal, 'Destroy');
		PathSignal = CreatedSignal;
	end

	return PathSignal:Connect(Callback);
end

function DataConstructor:GetKeys(): ({ string })
	local Keys: { string } = { };

	for EntryKey: any in self._Data do
		table.insert(Keys, tostring(EntryKey));
	end

	table.sort(Keys);

	return Keys;
end

function DataConstructor:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self._Janitor:Destroy();
	table.clear(self._PathSignals);
end

local DataConstructorRaw = { };

function DataConstructorRaw:Get(DotPath: string?): (any)
	local Target = self._Target or self;

	if not DotPath or (DotPath == '') then
		return Target._Data;
	end

	return Table.Raw.Find(Target._Data, DotPath, true);
end

function DataConstructorRaw:Set(DotPath: string, NewValue: any): ()
	local Target = self._Target or self;

	SetNestedValue(Target._Data, DotPath, NewValue);
end

function DataConstructorRaw:Snapshot(): ({ [string]: any })
	local Target = self._Target or self;

	return Target._Data;
end

Nester.AttachClassIndex(DataConstructor, {
	RawMethods = DataConstructorRaw,
	ComputedProperties = {
		Keys = function(Target: any): ({ string })
			return Target:GetKeys();
		end,
		Destroyed = function(Target: any): (boolean)
			return Target._Destroyed;
		end,
	},
});



return DataConstructor;