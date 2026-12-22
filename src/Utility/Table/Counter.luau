--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local function GetCounted(SourceTable: { [any]: any }, IncludeNonIndex: boolean?, CountSubTables: boolean?, Seen: { [any]: boolean }): (number)
	if Seen[SourceTable] then
		return 0;
	end

	Seen[SourceTable] = true;

	local Count: number = 0;

	for EntryKey: any, EntryValue: any in SourceTable do
		if (typeof(EntryKey) ~= 'number') then
			if not IncludeNonIndex then continue end
		end

		Count += 1;

		if (CountSubTables and (typeof(EntryValue) == 'table')) then
			Count += GetCounted(EntryValue, IncludeNonIndex, CountSubTables, Seen);
		end
	end

	return Count;
end



return function(SourceTable: { [any]: any }, IncludeNonIndex: boolean?, CountSubTables: boolean?): (number)
	local ShouldIncludeNonIndex: boolean = (IncludeNonIndex ~= false);

	return Blunder(GetCounted, { SourceTable, ShouldIncludeNonIndex, CountSubTables, { } });
end
