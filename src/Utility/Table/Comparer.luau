--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);
local Clone = require((script.Parent :: Instance):FindFirstChild('Cloner') :: ModuleScript);
local Flatten = require((script.Parent :: Instance):FindFirstChild('Flattener') :: ModuleScript);



local function InstancesMatch(FirstInstance: Instance, SecondInstance: any): (boolean)
	if (typeof(SecondInstance) ~= 'Instance') then
		return false;
	end

	return (((FirstInstance.Name) == (SecondInstance.Name)) and ((FirstInstance.ClassName) == (SecondInstance.ClassName)));
end

local function CompareRecursive(TableA: { [any]: any }, TableB: { [any]: any }, Seen: { [any]: any }): (boolean)
	if (TableA == TableB) then
		return true;
	end

	if (Seen[TableA] and (Seen[TableA] == TableB)) then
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
		else
			if (ValueA ~= ValueB) then
				return false;
			end
		end
	end

	for ComparisonKey: any, _: any in TableB do
		if (TableA[ComparisonKey] == nil) then
			return false;
		end
	end

	return true;
end

local function Compare(SourceTable: { [any]: any }, ComparisonTable: { [any]: any }, ComparisonMode: number?, SimplifyIndex: boolean?): (boolean)
	local ResolvedMode: number = ComparisonMode or 0;

	if (ResolvedMode == 0) then ---> Hierarchy and values.
		return CompareRecursive(SourceTable, ComparisonTable, { });
	end

	local FlatA: { [any]: any } = Clone(Flatten(SourceTable, true, true, SimplifyIndex));
	local FlatB: { [any]: any } = Clone(Flatten(ComparisonTable, true, true, SimplifyIndex));

	if (ResolvedMode == 1) then ---> Only hierarchy.
		for EntryKey: any, _: any in pairs(table.clone(FlatA)) do
			if (FlatB[EntryKey] == nil) then
				return false;
			end

			FlatA[EntryKey] = nil;
			FlatB[EntryKey] = nil;
		end

		return (next(FlatB) == nil);
	elseif (ResolvedMode == 2) then ---> Only values (unordered multiset).
		for EntryKey: any, ValueA: any in pairs(table.clone(FlatA)) do
			local MatchedKey: any = nil;

			for CandidateKey: any, ValueB: any in FlatB do
				if (typeof(ValueA) == 'Instance') then
					if InstancesMatch(ValueA, ValueB) then
						MatchedKey = CandidateKey;

						break;
					end
				elseif (ValueA == ValueB) then
					MatchedKey = CandidateKey;

					break;
				end
			end

			if (MatchedKey == nil) then
				return false;
			end

			FlatA[EntryKey] = nil;
			FlatB[MatchedKey] = nil;
		end

		return (next(FlatB) == nil);
	end

	warn(`[Luau-Systems Comparer] Invalid ComparisonMode <{tostring(ResolvedMode)}>; expected 0, 1, or 2.`);

	return false;
end



return function(SourceTable: { [any]: any }, ComparisonTable: { [any]: any }, ComparisonMode: number?, SimplifyIndex: boolean?): (boolean)
	return Blunder(Compare, { SourceTable, ComparisonTable, ComparisonMode, SimplifyIndex });
end
