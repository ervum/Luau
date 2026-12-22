--!strict

---> Reactive typed data container unifying Constructor, Table utilities, Signal change subscriptions, Janitor lifecycle, and Serializer snapshots.

local UtilityFolder: Instance = script.Parent :: Instance;
local TableFolder: Instance = UtilityFolder:FindFirstChild('Table') :: Instance;

local Signal = require(UtilityFolder:FindFirstChild('Signal') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Serializer = require(UtilityFolder:FindFirstChild('Serializer') :: ModuleScript);

local Clone = require(TableFolder:FindFirstChild('Cloner') :: ModuleScript);
local Compare = require(TableFolder:FindFirstChild('Comparer') :: ModuleScript);
local Find = require(TableFolder:FindFirstChild('Finder') :: ModuleScript);
local Merge = require(TableFolder:FindFirstChild('Merger') :: ModuleScript);
local Modify = require(TableFolder:FindFirstChild('Modifier') :: ModuleScript);

export type DataChangedCallback = ((NewValue: any, OldValue: any) -> ());

export type DataConstructorObject = {
	Changed:        Signal.SignalObject<string, any, any>,
	Get:            ((self: DataConstructorObject, DotPath: string?) -> (any)),
	Set:            ((self: DataConstructorObject, DotPath: string, NewValue: any) -> (boolean)),
	Increment:      ((self: DataConstructorObject, DotPath: string, Delta: number) -> (number)),
	BatchUpdate:    ((self: DataConstructorObject, Updates: { [string?]: any }) -> ()),
	Reset:          ((self: DataConstructorObject, DotPath: string?) -> ()),
	Snapshot:       ((self: DataConstructorObject) -> ({ [string?]: any })),
	Serialize:      ((self: DataConstructorObject) -> (any)),
	SerializeJSON:  ((self: DataConstructorObject) -> (string)),
	LoadSerialized: ((self: DataConstructorObject, Payload: any) -> ()),
	LoadJSON:       ((self: DataConstructorObject, JSONString: string) -> ()),
	OnChanged:      ((self: DataConstructorObject, DotPath: string, Callback: DataChangedCallback) -> (Signal.Connection)),
	Destroy:        ((self: DataConstructorObject) -> ()),
};

local DataConstructor: { [string?]: any } = { };
DataConstructor.__index = DataConstructor;



local function ValuesEqual(FirstValue: any, SecondValue: any): (boolean)
	if ((typeof(FirstValue) == 'table') and (typeof(SecondValue) == 'table')) then
		return Compare(FirstValue, SecondValue, 0);
	end

	return (FirstValue == SecondValue);
end

local function SetNestedValue(RootTable: { [any]: any }, DotPath: string, NewValue: any): ()
	local Segments: { [number?]: string } = { };

	for Segment: string in string.gmatch(DotPath, '[^%.]+') do
		table.insert(Segments, Segment);
	end

	if (#Segments == 0) then return end

	if (Find(RootTable, DotPath, true) ~= nil) then
		local PreparedValue: any = (typeof(NewValue) == 'table') and Clone(NewValue) or NewValue;
		Modify(RootTable, DotPath, PreparedValue, nil, true);

		return;
	end

	local Cursor: { [any]: any } = RootTable;

	for i: number = 1, (#Segments - 1) do
		local Segment: string = Segments[i] :: string;
		local Key: any = tonumber(Segment) or Segment;

		if ((Cursor[Key] == nil) or (typeof(Cursor[Key]) ~= 'table')) then
			Cursor[Key] = { };
		end

		Cursor = Cursor[Key];
	end

	local FinalSegment: string = Segments[#Segments] :: string;
	local FinalKey: any = tonumber(FinalSegment) or FinalSegment;
	Cursor[FinalKey] = (typeof(NewValue) == 'table') and Clone(NewValue) or NewValue;
end



function DataConstructor.new(SchemaDefaults: { [string?]: any }, InitialData: { [string?]: any }?): (DataConstructorObject)
	local DefaultsCopy: { [string?]: any } = Clone(SchemaDefaults);
	local InitialState: { [string?]: any } = InitialData and Clone(InitialData) or Clone(SchemaDefaults);

	Merge(InitialState, DefaultsCopy, false, true);

	local ChangedSignal: Signal.SignalObject<string, any, any> = Signal.new();
	local LifecycleJanitor: Janitor.JanitorObject = Janitor.new();

	LifecycleJanitor:Add(ChangedSignal, 'Destroy');

	local InstanceObject: { [string?]: any } = {
		Changed       = ChangedSignal,
		_Schema       = DefaultsCopy,
		_Data         = InitialState,
		_PathSignals  = { },
		_Janitor      = LifecycleJanitor,
		_Destroyed    = false,
	};

	setmetatable(InstanceObject, DataConstructor);

	return (InstanceObject :: any) :: DataConstructorObject;
end

function DataConstructor:Get(DotPath: string?): (any)
	if (not DotPath or (DotPath == '')) then
		return Clone(self._Data);
	end

	local Value: any = Find((self._Data), DotPath, true);

	if (typeof(Value) == 'table') then
		return Clone(Value);
	end

	return Value;
end

function DataConstructor:Set(DotPath: string, NewValue: any): (boolean)
	if (self._Destroyed) then return false end

	local OldValue: any = Find((self._Data), DotPath, true);
	local OldCopy: any = (typeof(OldValue) == 'table') and Clone(OldValue) or OldValue;

	if ValuesEqual(OldCopy, NewValue) then
		return false;
	end

	SetNestedValue((self._Data), DotPath, NewValue);

	local CurrentCopy: any = (typeof(NewValue) == 'table') and Clone(NewValue) or NewValue;
	(self.Changed :: Signal.SignalObject<string, any, any>):Fire(DotPath, CurrentCopy, OldCopy);

	local PathSignal: Signal.SignalObject<any, any>? = (self._PathSignals[DotPath]);

	if PathSignal then
		PathSignal:Fire(CurrentCopy, OldCopy);
	end

	return true;
end

function DataConstructor:Increment(DotPath: string, Delta: number): (number)
	local Current: any = self:Get(DotPath);
	local BaseNumber: number = (typeof(Current) == 'number') and Current or 0.0;
	local NextValue: number = (BaseNumber + Delta);

	self:Set(DotPath, NextValue);

	return NextValue;
end

function DataConstructor:BatchUpdate(Updates: { [string?]: any }): ()
	for DotPath: string?, UpdatedValue: any in Updates do
		if DotPath then
			self:Set(DotPath, UpdatedValue);
		end
	end
end

function DataConstructor:Reset(DotPath: string?): ()
	if (not DotPath or (DotPath == '')) then
		local FreshDefaults: { [string?]: any } = Clone(self._Schema);
		self._Data = FreshDefaults;

		(self.Changed :: Signal.SignalObject<string, any, any>):Fire('*', FreshDefaults, nil);

		for TrackedPath: string?, PathSignal: Signal.SignalObject<any, any> in (self._PathSignals) do
			if TrackedPath then
				PathSignal:Fire(self:Get(TrackedPath), nil);
			end
		end

		return;
	end

	local DefaultValue: any = Find((self._Schema), DotPath, true);
	self:Set(DotPath, (typeof(DefaultValue) == 'table') and Clone(DefaultValue) or DefaultValue);
end

function DataConstructor:Snapshot(): ({ [string?]: any })
	return Clone(self._Data);
end

function DataConstructor:Serialize(): (any)
	return Serializer.Encode(self._Data);
end

function DataConstructor:SerializeJSON(): (string)
	return Serializer.EncodeJSON(self._Data);
end

function DataConstructor:LoadSerialized(Payload: any): ()
	local Decoded: any = Serializer.Decode(Payload);

	if (typeof(Decoded) ~= 'table') then
		error('[Luau-Systems DataConstructor] Expected table payload in LoadSerialized.');
	end

	Merge(Decoded, Clone(self._Schema), false, true);
	self._Data = Decoded;

	(self.Changed :: Signal.SignalObject<string, any, any>):Fire('*', self:Snapshot(), nil);
end

function DataConstructor:LoadJSON(JSONString: string): ()
	self:LoadSerialized(Serializer.DecodeJSON(JSONString));
end

function DataConstructor:OnChanged(DotPath: string, Callback: DataChangedCallback): (Signal.Connection)
	local PathSignal: Signal.SignalObject<any, any>? = (self._PathSignals[DotPath]);

	if not PathSignal then
		local CreatedSignal: Signal.SignalObject<any, any> = Signal.new();
		self._PathSignals[DotPath] = CreatedSignal;
		(self._Janitor :: Janitor.JanitorObject):Add(CreatedSignal, 'Destroy');
		PathSignal = CreatedSignal;
	end

	return (PathSignal :: Signal.SignalObject<any, any>):Connect(Callback);
end

function DataConstructor:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	(self._Janitor :: Janitor.JanitorObject):Destroy();
	table.clear(self._PathSignals);
end



return DataConstructor :: {
	new: ((SchemaDefaults: { [string?]: any }, InitialData: { [string?]: any }?) -> (DataConstructorObject)),
};
