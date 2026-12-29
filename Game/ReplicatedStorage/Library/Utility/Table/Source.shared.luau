--!strict

---> Consolidated PascalCase table library combining native Luau operations with deep clone, compare, freeze, merge, dot-path find/modify, flatten, expand, and shuffle.

local Table = {
	Clear    = table.clear,
	Concat   = table.concat,
	Create   = table.create,
	Insert   = table.insert,
	IsFrozen = table.isfrozen,
	Move     = table.move,
	Pack     = table.pack,
	Remove   = table.remove,
	Sort     = table.sort,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Enumerated = Library.Module.Enumerated;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local EmptyTableSentinel = Enumerated.Table.EmptyTable;
local NumericIndexSentinel = Enumerated.Table.NumericIndex;
local NumericIndexSegment: string = tostring(NumericIndexSentinel);
local DefaultRandom: Random = Random.new();

export type TableDifference = {
	Added:   { [any]: any },
	Removed: { [any]: any },
	Changed: { [any]: any },
};



local function IsArrayIndex(EntryKey: any): (boolean)
	return (typeof(EntryKey) == 'number') and (EntryKey >= 1) and (EntryKey == math.floor(EntryKey));
end

local function InstancesMatch(FirstInstance: Instance, SecondInstance: any): (boolean)
	if (typeof(SecondInstance) ~= 'Instance') then
		return false;
	end

	return (FirstInstance.Name == SecondInstance.Name) and (FirstInstance.ClassName == SecondInstance.ClassName);
end

local function PrimitiveEqual(FirstValue: any, SecondValue: any): (boolean)
	if (FirstValue == SecondValue) then
		return true;
	end

	return (FirstValue ~= FirstValue) and (SecondValue ~= SecondValue);
end

local function CloneRecursive(SourceTable: { [any]: any }, CloneMetatable: boolean, Seen: { [any]: any }): ({ [any]: any })
	if Seen[SourceTable] then
		return Seen[SourceTable];
	end

	local Requested: { [any]: any } = { };
	Seen[SourceTable] = Requested;

	for EntryKey: any, EntryValue: any in SourceTable do
		local ClonedKey: any = (typeof(EntryKey) == 'table') and CloneRecursive(EntryKey, CloneMetatable, Seen) or EntryKey;

		if (typeof(EntryValue) == 'table') then
			Requested[ClonedKey] = CloneRecursive(EntryValue, CloneMetatable, Seen);
		else
			Requested[ClonedKey] = EntryValue;
		end
	end

	local Metatable: any = getmetatable(SourceTable :: any);

	if (typeof(Metatable) == 'table') then
		setmetatable(Requested, CloneMetatable and CloneRecursive(Metatable, true, Seen) or Metatable);
	end

	return Requested;
end

local function FreezeRecursive(
	SourceTable:     { [any]: any },
	DeepFreeze:      boolean,
	FreezeMetatable: boolean,
	Seen:            { [any]: boolean }
): ({ [any]: any })
	if Seen[SourceTable] then
		return SourceTable;
	end

	Seen[SourceTable] = true;

	if DeepFreeze then
		for EntryKey: any, EntryValue: any in SourceTable do
			if (typeof(EntryKey) == 'table') then
				FreezeRecursive(EntryKey, true, FreezeMetatable, Seen);
			end

			if (typeof(EntryValue) == 'table') then
				FreezeRecursive(EntryValue, true, FreezeMetatable, Seen);
			end
		end
	end

	if FreezeMetatable then
		local Metatable: any = getmetatable(SourceTable :: any);

		if (typeof(Metatable) == 'table') then
			FreezeRecursive(Metatable, DeepFreeze, true, Seen);
		end
	end

	if not table.isfrozen(SourceTable) then
		table.freeze(SourceTable);
	end

	return SourceTable;
end

local function CompareRecursive(TableA: { [any]: any }, TableB: { [any]: any }, Seen: { [any]: any }): (boolean)
	if (TableA == TableB) or (Seen[TableA] == TableB) then
		return true;
	end

	Seen[TableA] = TableB;

	for EntryKey: any, ValueA: any in TableA do
		local ValueB: any = TableB[EntryKey];

		if (typeof(ValueA) ~= typeof(ValueB)) then
			return false;
		end

		if (typeof(ValueA) == 'table') then
			if not CompareRecursive(ValueA, ValueB, Seen) then
				return false;
			end
		elseif (typeof(ValueA) == 'Instance') then
			if not InstancesMatch(ValueA, ValueB) then
				return false;
			end
		elseif not PrimitiveEqual(ValueA, ValueB) then
			return false;
		end
	end

	for ComparisonKey: any in TableB do
		if (TableA[ComparisonKey] == nil) then
			return false;
		end
	end

	return true;
end

local function CountRecursive(
	SourceTable:     { [any]: any },
	IncludeNonIndex: boolean,
	CountSubtables:  boolean,
	Seen:            { [any]: boolean }
): (number)
	if Seen[SourceTable] then
		return 0;
	end

	Seen[SourceTable] = true;

	local Count: number = 0;

	for EntryKey: any, EntryValue: any in SourceTable do
		if not IncludeNonIndex and not IsArrayIndex(EntryKey) then continue end

		Count += 1;

		if CountSubtables and (typeof(EntryValue) == 'table') then
			Count += CountRecursive(EntryValue, IncludeNonIndex, CountSubtables, Seen);
		end
	end

	return Count;
end

local function FlattenInto(
	SourceTable:   { [any]: any },
	ResultTable:   { [any]: any },
	Prefix:        (boolean | string),
	KeepTables:    boolean,
	SimplifyIndex: boolean,
	ActiveStack:   { [any]: boolean }
): ({ [any]: any })
	if ActiveStack[SourceTable] then
		return ResultTable;
	end

	ActiveStack[SourceTable] = true;

	for EntryKey: any, EntryValue: any in SourceTable do
		local NormalizedKey: any = EntryKey;

		if SimplifyIndex then
			if (tonumber(NormalizedKey) ~= nil) then
				NormalizedKey = NumericIndexSentinel;
			elseif (NormalizedKey == NumericIndexSentinel) or (NormalizedKey == NumericIndexSegment) then
				NormalizedKey = '1';
			end
		end

		local KeyString: string = tostring(NormalizedKey);
		local NewKey: any = EntryKey;

		if (typeof(Prefix) == 'string') then
			NewKey = (Prefix ~= '') and `{Prefix}.{KeyString}` or KeyString;
		end

		if (typeof(EntryValue) == 'table') then
			if (next(EntryValue) ~= nil) then
				local NextPrefix: (boolean | string) = (Prefix ~= false) and tostring(NewKey) or false;
				FlattenInto(EntryValue, ResultTable, NextPrefix, KeepTables, SimplifyIndex, ActiveStack);
			end

			if KeepTables then
				ResultTable[NewKey] = EmptyTableSentinel;
			end
		else
			ResultTable[NewKey] = EntryValue;
		end
	end

	ActiveStack[SourceTable] = nil;

	return ResultTable;
end

local function SetExpandedPath(
	TargetTable:            { [any]: any },
	RawKey:                 any,
	Value:                  any,
	SimplifyIndex:          boolean,
	ConvertNumericSegments: boolean
): ()
	local Segments: { string } = { };

	for Segment: string in string.gmatch(tostring(RawKey), '[^%.]+') do
		table.insert(Segments, Segment);
	end

	local SegmentCount: number = #Segments;

	if (SegmentCount == 0) then return end

	local Cursor: { [any]: any } = TargetTable;

	for Index: number = 1, SegmentCount do
		local RawSegment: string = Segments[Index];
		local FinalSegment: any = RawSegment;

		if SimplifyIndex then
			if (tonumber(RawSegment) ~= nil) then
				FinalSegment = NumericIndexSentinel;
			elseif (RawSegment == NumericIndexSegment) then
				FinalSegment = 1;
			end
		elseif ConvertNumericSegments or (typeof(RawKey) == 'number') then
			local NumericKey: number? = tonumber(RawSegment);

			if (NumericKey ~= nil) then
				FinalSegment = NumericKey;
			end
		end

		if (Index < SegmentCount) then
			if (typeof(Cursor[FinalSegment]) ~= 'table') then
				Cursor[FinalSegment] = { };
			end

			Cursor = Cursor[FinalSegment];
		elseif (Value == EmptyTableSentinel) then
			if (typeof(Cursor[FinalSegment]) ~= 'table') then
				Cursor[FinalSegment] = { };
			end
		else
			Cursor[FinalSegment] = Value;
		end
	end
end

local function ExpandRecursive(
	SourceTable:            { [any]: any },
	SimplifyIndex:          boolean,
	ConvertNumericSegments: boolean
): ({ [any]: any })
	local Expanded: { [any]: any } = { };

	for EntryKey: any, EntryValue: any in SourceTable do
		if (EntryValue == nil) then continue end

		local ResolvedValue: any = (typeof(EntryValue) == 'table')
			and ExpandRecursive(EntryValue, SimplifyIndex, ConvertNumericSegments)
			or EntryValue;

		SetExpandedPath(Expanded, EntryKey, ResolvedValue, SimplifyIndex, ConvertNumericSegments);
	end

	return Expanded;
end

local function LookupSegment(Container: { [any]: any }, Segment: string): (any)
	local Direct: any = Container[Segment];

	if (Direct ~= nil) then
		return Direct;
	end

	local NumericKey: number? = tonumber(Segment);

	if (NumericKey ~= nil) then
		return Container[NumericKey];
	end

	return nil;
end

local function FindRecursive(SourceTable: { [any]: any }, Key: any, Seen: { [any]: boolean }): (any, boolean, boolean)
	if Seen[SourceTable] then
		return nil, false, false;
	end

	Seen[SourceTable] = true;

	local FoundValue: any = nil;
	local HasMatch: boolean = false;

	if (SourceTable[Key] ~= nil) then
		FoundValue = SourceTable[Key];
		HasMatch = true;
	end

	for _: any, NestedValue: any in SourceTable do
		if (typeof(NestedValue) == 'table') then
			local NestedFound: any, NestedHasMatch: boolean, NestedAmbiguous: boolean = FindRecursive(NestedValue, Key, Seen);

			if NestedAmbiguous then
				return nil, false, true;
			end

			if NestedHasMatch then
				if HasMatch then
					Logger.Warn(`Duplicate key <{tostring(Key)}> found in table; pass Disambiguation = true.`, 'Table');

					return nil, false, true;
				end

				FoundValue = NestedFound;
				HasMatch = true;
			end
		end
	end

	return FoundValue, HasMatch, false;
end

local function MergeRecursive(
	TargetTable: { [any]: any },
	SourceTable: { [any]: any },
	Override:    boolean,
	DeepMerge:   boolean,
	Seen:        { [any]: boolean }
): ({ [any]: any })
	if Seen[SourceTable] then
		return TargetTable;
	end

	Seen[SourceTable] = true;

	for EntryKey: any, EntryValue: any in SourceTable do
		local ExistingValue: any = TargetTable[EntryKey];
		local IsExistingEmptyTable: boolean = (typeof(ExistingValue) == 'table') and (next(ExistingValue) == nil);

		if DeepMerge and (typeof(ExistingValue) == 'table') and (typeof(EntryValue) == 'table') then
			MergeRecursive(ExistingValue, EntryValue, Override, true, Seen);
		elseif Override or (ExistingValue == nil) or IsExistingEmptyTable then
			if (typeof(EntryValue) == 'table') then
				TargetTable[EntryKey] = CloneRecursive(EntryValue, false, { });
			else
				TargetTable[EntryKey] = EntryValue;
			end
		end
	end

	Seen[SourceTable] = nil;

	return TargetTable;
end

local function ResolvePathKey(TargetTable: { [any]: any }, Segment: string): (any)
	if (TargetTable[Segment] ~= nil) then
		return Segment;
	end

	local NumericKey: number? = tonumber(Segment);

	if (NumericKey ~= nil) and (TargetTable[NumericKey] ~= nil) then
		return NumericKey;
	end

	return Segment;
end

local function ApplyMutation(
	Container: { [any]: any },
	EntryKey:  any,
	NewValue:  any,
	NewKey:    any?
): ()
	local ExistingValue: any = Container[EntryKey];

	if (typeof(ExistingValue) == 'table') and (NewKey ~= nil) and (NewKey ~= '') then
		if (NewKey == NumericIndexSentinel) then
			table.insert(ExistingValue, NewValue);
		else
			ExistingValue[NewKey] = NewValue;
		end
	else
		Container[EntryKey] = NewValue;
	end
end

local function ModifyRecursive(
	SourceTable: { [any]: any },
	Key:         any,
	NewValue:    any,
	NewKey:      any?,
	Visited:     { [any]: boolean }
): ({ [any]: any })
	if Visited[SourceTable] then
		return SourceTable;
	end

	Visited[SourceTable] = true;

	for EntryKey: any, EntryValue: any in table.clone(SourceTable) do
		if (EntryKey == Key) then
			ApplyMutation(SourceTable, EntryKey, NewValue, NewKey);
		elseif (typeof(EntryValue) == 'table') then
			ModifyRecursive(EntryValue, Key, NewValue, NewKey, Visited);
		end
	end

	return SourceTable;
end



function Table.Clone(SourceTable: { [any]: any }, CloneMetatable: boolean?): ({ [any]: any })
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ CloneMetatable, 'boolean?' },
	});

	return Blunderer.Run(CloneRecursive, { SourceTable, (CloneMetatable == true), { } });
end

function Table.Freeze(SourceTable: { [any]: any }, DeepFreeze: boolean?, FreezeMetatable: boolean?): ({ [any]: any })
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ DeepFreeze, 'boolean?' },
		{ FreezeMetatable, 'boolean?' },
	});

	return Blunderer.Run(FreezeRecursive, { SourceTable, (DeepFreeze ~= false), (FreezeMetatable == true), { } });
end

function Table.Compare(
	SourceTable:     { [any]: any },
	ComparisonTable: { [any]: any },
	ComparisonMode:  number?,
	SimplifyIndex:   boolean?
): (boolean)
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ ComparisonTable, 'table' },
		{ ComparisonMode, 'number?' },
		{ SimplifyIndex, 'boolean?' },
	});

	local ResolvedMode: number = ComparisonMode or 0;

	if (ResolvedMode == 0) then
		return Blunderer.Run(CompareRecursive, { SourceTable, ComparisonTable, { } });
	end

	local FlatA = Table.Flatten(SourceTable, true, true, SimplifyIndex);
	local FlatB = Table.Flatten(ComparisonTable, true, true, SimplifyIndex);

	if (ResolvedMode == 1) then
		for EntryKey: any in FlatA do
			if (FlatB[EntryKey] == nil) then
				return false;
			end

			FlatB[EntryKey] = nil;
		end

		return (next(FlatB) == nil);
	elseif (ResolvedMode == 2) then
		for _: any, ValueA: any in FlatA do
			local MatchedKey: any = nil;

			for CandidateKey: any, ValueB: any in FlatB do
				if (typeof(ValueA) == 'Instance') then
					if InstancesMatch(ValueA, ValueB) then
						MatchedKey = CandidateKey;

						break;
					end
				elseif PrimitiveEqual(ValueA, ValueB) then
					MatchedKey = CandidateKey;

					break;
				end
			end

			if (MatchedKey == nil) then
				return false;
			end

			FlatB[MatchedKey] = nil;
		end

		return (next(FlatB) == nil);
	end

	Logger.Warn(`Invalid ComparisonMode <{tostring(ResolvedMode)}>; expected 0, 1, or 2.`, 'Table');

	return false;
end

function Table.Count(SourceTable: { [any]: any }, IncludeNonIndex: boolean?, CountSubtables: boolean?): (number)
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ IncludeNonIndex, 'boolean?' },
		{ CountSubtables, 'boolean?' },
	});

	return Blunderer.Run(CountRecursive, { SourceTable, (IncludeNonIndex ~= false), (CountSubtables == true), { } });
end

function Table.Flatten(
	SourceTable:   { [any]: any },
	Disambiguate:  boolean?,
	KeepTables:    boolean?,
	SimplifyIndex: boolean?
): ({ [any]: any })
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ Disambiguate, 'boolean?' },
		{ KeepTables, 'boolean?' },
		{ SimplifyIndex, 'boolean?' },
	});

	local InitialPrefix: (boolean | string) = Disambiguate and '' or false;

	return Blunderer.Run(FlattenInto, {
		SourceTable,
		{ },
		InitialPrefix,
		(KeepTables == true),
		(SimplifyIndex == true),
		{ },
	});
end

function Table.Expand(
	SourceTable:            { [any]: any },
	SimplifyIndex:          boolean?,
	ConvertNumericSegments: boolean?
): ({ [any]: any })
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ SimplifyIndex, 'boolean?' },
		{ ConvertNumericSegments, 'boolean?' },
	});

	return Blunderer.Run(ExpandRecursive, { SourceTable, (SimplifyIndex == true), (ConvertNumericSegments == true) });
end

function Table.Find(SourceTable: { [any]: any }, Key: any, Disambiguation: boolean?): (any)
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ Disambiguation, 'boolean?' },
	});

	if not next(SourceTable) then
		return nil;
	end

	if Disambiguation then
		if (typeof(Key) ~= 'string') then
			return SourceTable[Key];
		end

		local Cursor: any = SourceTable;

		for Segment: string in string.gmatch(Key, '[^%.]+') do
			if (typeof(Cursor) ~= 'table') then
				Logger.Warn(`Path <{Key}> failed at non-table segment before <{Segment}>.`, 'Table');

				return nil;
			end

			Cursor = LookupSegment(Cursor, Segment);

			if (Cursor == nil) then
				return nil;
			end
		end

		return Cursor;
	end

	local FoundValue: any, HasMatch: boolean, IsAmbiguous: boolean = FindRecursive(SourceTable, Key, { });

	if IsAmbiguous or not HasMatch then
		return nil;
	end

	return FoundValue;
end

function Table.FindKey(SourceTable: { [any]: any }, TargetValue: any): (any?)
	Ensurer.Rules({
		{ SourceTable, 'table' },
	});

	for EntryKey: any, EntryValue: any in SourceTable do
		if (EntryValue == TargetValue) then
			return EntryKey;
		end
	end

	return nil;
end

function Table.Merge(
	TargetTable: { [any]: any },
	SourceTable: { [any]: any },
	Override:    boolean?,
	DeepMerge:   boolean?
): ({ [any]: any })
	Ensurer.Rules({
		{ TargetTable, 'table' },
		{ SourceTable, 'table' },
		{ Override, 'boolean?' },
		{ DeepMerge, 'boolean?' },
	});

	return Blunderer.Run(MergeRecursive, { TargetTable, SourceTable, (Override == true), (DeepMerge == true), { } });
end

function Table.Modify(
	SourceTable:    { [any]: any },
	Key:            any,
	NewValue:       any,
	NewKey:         any?,
	Disambiguation: boolean?
): ({ [any]: any })
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ Disambiguation, 'boolean?' },
	});

	if Disambiguation then
		local Segments: { string } = { };

		for Segment: string in string.gmatch(tostring(Key), '[^%.]+') do
			table.insert(Segments, Segment);
		end

		local SegmentCount: number = #Segments;

		if (SegmentCount == 0) then
			return SourceTable;
		end

		local Cursor: { [any]: any } = SourceTable;

		for Index: number = 1, (SegmentCount - 1) do
			local Segment: string = Segments[Index];
			local ResolvedKey: any = ResolvePathKey(Cursor, Segment);
			local NextContainer: any = Cursor[ResolvedKey];

			if (typeof(NextContainer) ~= 'table') then
				Logger.Warn(`Expected table at segment <{Segment}> while resolving <{tostring(Key)}>.`, 'Table');

				return SourceTable;
			end

			Cursor = NextContainer;
		end

		local FinalKey: any = ResolvePathKey(Cursor, Segments[SegmentCount]);
		ApplyMutation(Cursor, FinalKey, NewValue, NewKey);

		return SourceTable;
	end

	return Blunderer.Run(ModifyRecursive, { SourceTable, Key, NewValue, NewKey, { } });
end

local function IsPureArray(SourceTable: { [any]: any }): (boolean)
	local ElementCount: number = 0;

	for EntryKey: any in SourceTable do
		if not IsArrayIndex(EntryKey) then
			return false;
		end

		ElementCount += 1;
	end

	return (ElementCount == #SourceTable);
end

local function EnsureInternal(SourceTable: { [any]: any }, DotPath: string, DefaultValue: any?): (any)
	local Segments: { string } = { };

	for Segment: string in string.gmatch(DotPath, '[^%.]+') do
		table.insert(Segments, Segment);
	end

	local SegmentCount: number = #Segments;

	if (SegmentCount == 0) then
		return SourceTable;
	end

	local Cursor: { [any]: any } = SourceTable;

	for Index: number = 1, (SegmentCount - 1) do
		local ResolvedKey: any = ResolvePathKey(Cursor, Segments[Index]);

		if (typeof(Cursor[ResolvedKey]) ~= 'table') then
			Cursor[ResolvedKey] = { };
		end

		Cursor = Cursor[ResolvedKey];
	end

	local FinalKey: any = ResolvePathKey(Cursor, Segments[SegmentCount]);

	if (Cursor[FinalKey] == nil) then
		if (DefaultValue == nil) then
			Cursor[FinalKey] = { };
		elseif (typeof(DefaultValue) == 'table') then
			Cursor[FinalKey] = CloneRecursive(DefaultValue, false, { });
		else
			Cursor[FinalKey] = DefaultValue;
		end
	end

	return Cursor[FinalKey];
end

local function DeleteInternal(SourceTable: { [any]: any }, DotPath: string): (boolean, any)
	local Segments: { string } = { };

	for Segment: string in string.gmatch(DotPath, '[^%.]+') do
		table.insert(Segments, Segment);
	end

	local SegmentCount: number = #Segments;

	if (SegmentCount == 0) then
		return false, nil;
	end

	local Cursor: { [any]: any } = SourceTable;

	for Index: number = 1, (SegmentCount - 1) do
		local ResolvedKey: any = ResolvePathKey(Cursor, Segments[Index]);
		local NextContainer: any = Cursor[ResolvedKey];

		if (typeof(NextContainer) ~= 'table') then
			return false, nil;
		end

		Cursor = NextContainer;
	end

	local FinalKey: any = ResolvePathKey(Cursor, Segments[SegmentCount]);
	local PreviousValue: any = Cursor[FinalKey];

	if (PreviousValue == nil) then
		return false, nil;
	end

	Cursor[FinalKey] = nil;

	return true, PreviousValue;
end

local function WalkInternal(
	SourceTable:     { [any]: any },
	VisitorCallback: ((DotPath: string, EntryKey: any, EntryValue: any, ParentTable: { [any]: any }) -> ()),
	Prefix:          string,
	Seen:            { [any]: boolean }
): ()
	if Seen[SourceTable] then return end

	Seen[SourceTable] = true;

	for EntryKey: any, EntryValue: any in SourceTable do
		local KeyText: string = tostring(EntryKey);
		local CurrentPath: string = (Prefix ~= '') and `{Prefix}.{KeyText}` or KeyText;

		VisitorCallback(CurrentPath, EntryKey, EntryValue, SourceTable);

		if (typeof(EntryValue) == 'table') then
			WalkInternal(EntryValue, VisitorCallback, CurrentPath, Seen);
		end
	end

	Seen[SourceTable] = nil;
end

local function MapInternal(
	SourceTable:    { [any]: any },
	MapperCallback: ((EntryValue: any, EntryKey: any) -> (any))
): ({ [any]: any })
	local Result: { [any]: any } = { };

	for EntryKey: any, EntryValue: any in SourceTable do
		Result[EntryKey] = MapperCallback(EntryValue, EntryKey);
	end

	return Result;
end

local function FilterInternal(
	SourceTable:       { [any]: any },
	PredicateCallback: ((EntryValue: any, EntryKey: any) -> (boolean))
): ({ [any]: any })
	local Result: { [any]: any } = { };

	if IsPureArray(SourceTable) then
		for Index: number = 1, #SourceTable do
			local EntryValue: any = SourceTable[Index];

			if PredicateCallback(EntryValue, Index) then
				table.insert(Result, EntryValue);
			end
		end
	else
		for EntryKey: any, EntryValue: any in SourceTable do
			if PredicateCallback(EntryValue, EntryKey) then
				Result[EntryKey] = EntryValue;
			end
		end
	end

	return Result;
end

local function DifferenceInternal(BeforeTable: { [any]: any }, AfterTable: { [any]: any }): (TableDifference)
	local Added: { [any]: any } = { };
	local Removed: { [any]: any } = { };
	local Changed: { [any]: any } = { };

	for EntryKey: any, BeforeValue: any in BeforeTable do
		local AfterValue: any = AfterTable[EntryKey];

		if (AfterValue == nil) then
			Removed[EntryKey] = (typeof(BeforeValue) == 'table') and CloneRecursive(BeforeValue, false, { }) or BeforeValue;
		elseif (typeof(BeforeValue) == 'table') and (typeof(AfterValue) == 'table') then
			if not CompareRecursive(BeforeValue, AfterValue, { }) then
				local NestedDifference = DifferenceInternal(BeforeValue, AfterValue);
				Changed[EntryKey] = {
					Nested     = true,
					Difference = NestedDifference,
				};
			end
		elseif not PrimitiveEqual(BeforeValue, AfterValue) then
			Changed[EntryKey] = {
				Nested = false,
				Before = BeforeValue,
				After  = AfterValue,
			};
		end
	end

	for EntryKey: any, AfterValue: any in AfterTable do
		if (BeforeTable[EntryKey] == nil) then
			Added[EntryKey] = (typeof(AfterValue) == 'table') and CloneRecursive(AfterValue, false, { }) or AfterValue;
		end
	end

	return {
		Added   = Added,
		Removed = Removed,
		Changed = Changed,
	};
end

local function PatchInternal(TargetTable: { [any]: any }, DifferenceTable: TableDifference): ({ [any]: any })
	if DifferenceTable.Removed then
		for EntryKey: any in DifferenceTable.Removed do
			TargetTable[EntryKey] = nil;
		end
	end

	if DifferenceTable.Added then
		for EntryKey: any, AddedValue: any in DifferenceTable.Added do
			TargetTable[EntryKey] = (typeof(AddedValue) == 'table') and CloneRecursive(AddedValue, false, { }) or AddedValue;
		end
	end

	if DifferenceTable.Changed then
		for EntryKey: any, ChangeRecord: any in DifferenceTable.Changed do
			if (typeof(ChangeRecord) == 'table') and (ChangeRecord.Nested == true) and (typeof(ChangeRecord.Difference) == 'table') then
				if (typeof(TargetTable[EntryKey]) ~= 'table') then
					TargetTable[EntryKey] = { };
				end

				PatchInternal(TargetTable[EntryKey], ChangeRecord.Difference);
			elseif (typeof(ChangeRecord) == 'table') then
				local AfterValue: any = ChangeRecord.After;
				TargetTable[EntryKey] = (typeof(AfterValue) == 'table') and CloneRecursive(AfterValue, false, { }) or AfterValue;
			end
		end
	end

	return TargetTable;
end

local function FindInternal(SourceTable: { [any]: any }, Key: any, Disambiguation: boolean?): (any)
	if not next(SourceTable) then
		return nil;
	end

	if Disambiguation then
		if (typeof(Key) ~= 'string') then
			return SourceTable[Key];
		end

		local Cursor: any = SourceTable;

		for Segment: string in string.gmatch(Key, '[^%.]+') do
			if (typeof(Cursor) ~= 'table') then
				return nil;
			end

			Cursor = LookupSegment(Cursor, Segment);

			if (Cursor == nil) then
				return nil;
			end
		end

		return Cursor;
	end

	local FoundValue: any, HasMatch: boolean, IsAmbiguous: boolean = FindRecursive(SourceTable, Key, { });

	if IsAmbiguous or not HasMatch then
		return nil;
	end

	return FoundValue;
end

local function ShuffleInternal(SourceTable: { any }, RandomGenerator: any?, InPlace: boolean?): ({ any })
	local TargetTable: { any } = InPlace and SourceTable or table.clone(SourceTable);

	for Index: number = #TargetTable, 2, -1 do
		local SwapIndex: number = RandomGenerator
			and RandomGenerator:NextInteger(1, Index)
			or DefaultRandom:NextInteger(1, Index);

		TargetTable[Index], TargetTable[SwapIndex] = TargetTable[SwapIndex], TargetTable[Index];
	end

	return TargetTable;
end

function Table.Ensure(SourceTable: { [any]: any }, DotPath: string, DefaultValue: any?): (any)
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ DotPath, 'string' },
	});

	return EnsureInternal(SourceTable, DotPath, DefaultValue);
end

function Table.Delete(SourceTable: { [any]: any }, DotPath: string): (boolean, any)
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ DotPath, 'string' },
	});

	return DeleteInternal(SourceTable, DotPath);
end

function Table.Walk(
	SourceTable:     { [any]: any },
	VisitorCallback: ((DotPath: string, EntryKey: any, EntryValue: any, ParentTable: { [any]: any }) -> ())
): ()
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ VisitorCallback, 'function' },
	});

	WalkInternal(SourceTable, VisitorCallback, '', { });
end

function Table.Map(
	SourceTable:    { [any]: any },
	MapperCallback: ((EntryValue: any, EntryKey: any) -> (any))
): ({ [any]: any })
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ MapperCallback, 'function' },
	});

	return MapInternal(SourceTable, MapperCallback);
end

function Table.Filter(
	SourceTable:       { [any]: any },
	PredicateCallback: ((EntryValue: any, EntryKey: any) -> (boolean))
): ({ [any]: any })
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ PredicateCallback, 'function' },
	});

	return FilterInternal(SourceTable, PredicateCallback);
end

function Table.Difference(BeforeTable: { [any]: any }, AfterTable: { [any]: any }): (TableDifference)
	Ensurer.Rules({
		{ BeforeTable, 'table' },
		{ AfterTable, 'table' },
	});

	return DifferenceInternal(BeforeTable, AfterTable);
end

function Table.Patch(TargetTable: { [any]: any }, DifferenceTable: TableDifference): ({ [any]: any })
	Ensurer.Rules({
		{ TargetTable, 'table' },
		{ DifferenceTable, 'table' },
	});

	return PatchInternal(TargetTable, DifferenceTable);
end

function Table.Shuffle(SourceTable: { any }, RandomGenerator: any?, InPlace: boolean?): ({ any })
	Ensurer.Rules({
		{ SourceTable, 'table' },
		{ InPlace, 'boolean?' },
	});

	return ShuffleInternal(SourceTable, RandomGenerator, InPlace);
end

Table.Raw = table.freeze({
	Clone = function(SourceTable: { [any]: any }, CloneMetatable: boolean?): ({ [any]: any })
		return CloneRecursive(SourceTable, (CloneMetatable == true), { });
	end,
	Freeze = function(SourceTable: { [any]: any }, DeepFreeze: boolean?, FreezeMetatable: boolean?): ({ [any]: any })
		return FreezeRecursive(SourceTable, (DeepFreeze ~= false), (FreezeMetatable == true), { });
	end,
	Compare = function(SourceTable: { [any]: any }, ComparisonTable: { [any]: any }): (boolean)
		return CompareRecursive(SourceTable, ComparisonTable, { });
	end,
	Count = function(SourceTable: { [any]: any }, IncludeNonIndex: boolean?, CountSubtables: boolean?): (number)
		return CountRecursive(SourceTable, (IncludeNonIndex ~= false), (CountSubtables == true), { });
	end,
	Flatten = function(SourceTable: { [any]: any }, Disambiguate: boolean?, KeepTables: boolean?, SimplifyIndex: boolean?): ({ [any]: any })
		local InitialPrefix: (boolean | string) = Disambiguate and '' or false;

		return FlattenInto(SourceTable, { }, InitialPrefix, (KeepTables == true), (SimplifyIndex == true), { });
	end,
	Expand = function(SourceTable: { [any]: any }, SimplifyIndex: boolean?, ConvertNumericSegments: boolean?): ({ [any]: any })
		return ExpandRecursive(SourceTable, (SimplifyIndex == true), (ConvertNumericSegments == true));
	end,
	Find = FindInternal,
	Merge = function(TargetTable: { [any]: any }, SourceTable: { [any]: any }, Override: boolean?, DeepMerge: boolean?): ({ [any]: any })
		return MergeRecursive(TargetTable, SourceTable, (Override == true), (DeepMerge == true), { });
	end,
	Modify = function(SourceTable: { [any]: any }, Key: any, NewValue: any, NewKey: any?): ({ [any]: any })
		return ModifyRecursive(SourceTable, Key, NewValue, NewKey, { });
	end,
	Ensure     = EnsureInternal,
	Delete     = DeleteInternal,
	Walk       = function(SourceTable: { [any]: any }, VisitorCallback: ((string, any, any, { [any]: any }) -> ())): ()
		WalkInternal(SourceTable, VisitorCallback, '', { });
	end,
	Map        = MapInternal,
	Filter     = FilterInternal,
	Difference = DifferenceInternal,
	Patch      = PatchInternal,
	Shuffle    = ShuffleInternal,
});



return Table;