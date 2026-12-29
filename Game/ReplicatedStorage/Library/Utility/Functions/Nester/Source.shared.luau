--!strict

---> Zero-dependency callable-table, live computed-property, and zero-closure .Raw accessor composition engine.

local Nester = { };



export type ComputedPropertyMap = { [string]: ((Target: any) -> (any)) };
export type StaticComputedPropertyMap = { [string]: (() -> (any)) };

export type ClassIndexOptions = {
	RawMethods:         { [string]: any }?,
	ComputedProperties: ComputedPropertyMap?,
	ParentIndex:        any?,
};



local WrappedFunctions: { [any]: (( ... any) -> ( ... any)) } = setmetatable({ }, { __mode = 'k' }) :: any;



local function CopyShallow(Source: { [string]: any }?): ({ [string]: any })
	local Result: { [string]: any } = { };

	if Source then
		for Key: string, Value: any in Source do
			Result[Key] = Value;
		end
	end

	return Result;
end

local function WrapInternal(
	Callback:           (( ... any) -> ( ... any)),
	StaticMembers:      { [string]: any }?,
	ComputedProperties: StaticComputedPropertyMap?
): (any)
	local BackingMembers: { [string]: any } = CopyShallow(StaticMembers);
	local PropertyGetters: StaticComputedPropertyMap? = ComputedProperties and CopyShallow(ComputedProperties) or nil;
	local WrapperTable: { [string]: any } = { };

	WrappedFunctions[WrapperTable] = Callback;

	local WrapperMetatable = table.freeze({
		__call = function(_SelfTable: any, ...: any): ( ... any)
			return Callback( ... );
		end,

		__index = function(_SelfTable: any, Key: any): (any)
			local StaticValue: any = BackingMembers[Key];

			if (StaticValue ~= nil) then
				return StaticValue;
			end

			if PropertyGetters then
				local Getter = PropertyGetters[Key];

				if (Getter ~= nil) then
					return Getter();
				end
			end

			return nil;
		end,

		__newindex = function(_SelfTable: any, Key: any): ()
			error(`[Nester] Cannot assign to read-only nested property '{tostring(Key)}'.`, 2);
		end,
	});

	setmetatable(WrapperTable, WrapperMetatable);

	return WrapperTable;
end



function Nester.Wrap(
	Callback:           (( ... any) -> ( ... any)),
	StaticMembers:      { [string]: any }?,
	ComputedProperties: StaticComputedPropertyMap?
): (any)
	if (typeof(Callback) ~= 'function') then
		error(`[Nester] Nester.Wrap expects a function callback, got <{typeof(Callback)}>.`, 2);
	end

	if (StaticMembers ~= nil) and (typeof(StaticMembers) ~= 'table') then
		error(`[Nester] StaticMembers must be a table or nil, got <{typeof(StaticMembers)}>.`, 2);
	end

	if (ComputedProperties ~= nil) and (typeof(ComputedProperties) ~= 'table') then
		error(`[Nester] ComputedProperties must be a table or nil, got <{typeof(ComputedProperties)}>.`, 2);
	end

	return WrapInternal(Callback, StaticMembers, ComputedProperties);
end

function Nester.Is(Candidate: any): (boolean)
	return (typeof(Candidate) == 'table') and (WrappedFunctions[Candidate] ~= nil);
end

function Nester.IsCallable(Candidate: any): (boolean)
	local CandidateType: string = typeof(Candidate);

	if (CandidateType == 'function') then
		return true;
	end

	if (CandidateType == 'table') then
		if (WrappedFunctions[Candidate] ~= nil) then
			return true;
		end

		local Metatable: any = getmetatable(Candidate);

		return (typeof(Metatable) == 'table') and (typeof(Metatable.__call) == 'function');
	end

	return false;
end

function Nester.Unwrap(Target: any): ((( ... any) -> ( ... any))?)
	if (typeof(Target) == 'function') then
		return Target;
	end

	if (typeof(Target) == 'table') then
		return WrappedFunctions[Target];
	end

	return nil;
end

function Nester.AttachProperties(
	TargetTable:        { [string]: any },
	ComputedProperties: ComputedPropertyMap,
	BaseIndex:          any?
): ({ [string]: any })
	local PropertyGetters: ComputedPropertyMap = CopyShallow(ComputedProperties);
	local ExistingMetatable: any = getmetatable(TargetTable);
	local NewMetatable: { [string]: any } = (typeof(ExistingMetatable) == 'table') and CopyShallow(ExistingMetatable) or { };
	local FallbackIndex: any = BaseIndex or NewMetatable.__index;

	NewMetatable.__index = function(SelfTable: any, Key: any): (any)
		if (FallbackIndex ~= nil) then
			local BaseValue: any;

			if (typeof(FallbackIndex) == 'function') then
				BaseValue = FallbackIndex(SelfTable, Key);
			elseif (typeof(FallbackIndex) == 'table') then
				BaseValue = FallbackIndex[Key];
			end

			if (BaseValue ~= nil) then
				return BaseValue;
			end
		end

		local Getter = PropertyGetters[Key];

		if (Getter ~= nil) then
			return Getter(SelfTable);
		end

		return nil;
	end;

	setmetatable(TargetTable, NewMetatable);

	return TargetTable;
end

function Nester.AttachModuleProperties(
	ModuleTable:        { [string]: any },
	ComputedProperties: StaticComputedPropertyMap
): ({ [string]: any })
	local PropertyGetters: StaticComputedPropertyMap = CopyShallow(ComputedProperties);
	local ExistingMetatable: any = getmetatable(ModuleTable);
	local NewMetatable: { [string]: any } = (typeof(ExistingMetatable) == 'table') and CopyShallow(ExistingMetatable) or { };
	local PreviousIndex: any = NewMetatable.__index;

	NewMetatable.__index = function(SelfTable: any, Key: any): (any)
		local Getter = PropertyGetters[Key];

		if (Getter ~= nil) then
			return Getter();
		end

		if (PreviousIndex ~= nil) then
			if (typeof(PreviousIndex) == 'function') then
				return PreviousIndex(SelfTable, Key);
			elseif (typeof(PreviousIndex) == 'table') then
				return PreviousIndex[Key];
			end
		end

		return nil;
	end;

	setmetatable(ModuleTable, NewMetatable);

	return ModuleTable;
end

function Nester.AttachClassIndex(
	ClassTable: { [string]: any },
	Options:    ClassIndexOptions
): ({ [string]: any })
	local RawMethodTable: { [string]: any }? = Options.RawMethods;
	local PropertyGetters: ComputedPropertyMap? = Options.ComputedProperties and CopyShallow(Options.ComputedProperties) or nil;
	local ParentIndex: any = Options.ParentIndex;

	if RawMethodTable then
		RawMethodTable.__index = RawMethodTable;
		ClassTable.Raw = RawMethodTable;
	end

	ClassTable.__index = function(InstanceObject: any, Key: any): (any)
		if (Key == 'Raw') and RawMethodTable then
			local Proxy = setmetatable({ _Target = InstanceObject }, RawMethodTable);
			rawset(InstanceObject, 'Raw', Proxy);

			return Proxy;
		end

		local DirectMember: any = rawget(ClassTable, Key);

		if (DirectMember ~= nil) then
			return DirectMember;
		end

		if PropertyGetters then
			local Getter = PropertyGetters[Key];

			if (Getter ~= nil) then
				return Getter(InstanceObject);
			end
		end

		if (ParentIndex ~= nil) then
			if (typeof(ParentIndex) == 'function') then
				return ParentIndex(InstanceObject, Key);
			elseif (typeof(ParentIndex) == 'table') then
				return ParentIndex[Key];
			end
		end

		return nil;
	end;

	return ClassTable;
end

function Nester.CreateRawAccessor(
	ClassTable: { [string]: any },
	RawMethods: { [string]: any }
): ({ [string]: any })
	return Nester.AttachClassIndex(ClassTable, {
		RawMethods = RawMethods,
	});
end



Nester.Raw = table.freeze({
	Wrap = WrapInternal,
});



setmetatable(Nester, {
	__call = function(
		_TargetTable:       any,
		Callback:           (( ... any) -> ( ... any)),
		StaticMembers:      { [string]: any }?,
		ComputedProperties: StaticComputedPropertyMap?
	): (any)
		return Nester.Wrap(Callback, StaticMembers, ComputedProperties);
	end,
});



return Nester;
