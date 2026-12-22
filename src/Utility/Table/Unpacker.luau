--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);
local Count = require((script.Parent :: Instance):FindFirstChild('Counter') :: ModuleScript);



local function CollectValues(SourceTable: { [any]: any }, IncludeNonIndex: boolean): ({ [number?]: any }, number)
	local Collected: { [number?]: any } = { };
	local NumericLength: number = #SourceTable;

	for i: number = 1, NumericLength do
		Collected[i] = (SourceTable[i]);
	end

	local TotalCount: number = NumericLength;

	if IncludeNonIndex then
		for EntryKey: any, EntryValue: any in SourceTable do
			if ((typeof(EntryKey) ~= 'number') or (EntryKey < 1) or (EntryKey > NumericLength) or (EntryKey ~= math.floor(EntryKey))) then
				TotalCount += 1;
				Collected[TotalCount] = EntryValue;
			end
		end
	end

	return Collected, TotalCount;
end



return function(SourceTable: { [any]: any }, IncludeNonIndex: boolean?): ( ... any)
	local ShouldIncludeNonIndex: boolean = (IncludeNonIndex ~= false);
	local _CountCheck: number = Count(SourceTable, ShouldIncludeNonIndex, false);
	local Collected: { [number?]: any }, TotalCount: number = Blunder(CollectValues, { SourceTable, ShouldIncludeNonIndex });

	return table.unpack(Collected, 1, TotalCount);
end
