--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);
local Clone = require((script.Parent :: Instance):FindFirstChild('Cloner') :: ModuleScript);



local function GetMerged(TargetTable: { [any]: any }, SourceTable: { [any]: any }, Override: boolean?, DeepMerge: boolean?): ({ [any]: any })
	for EntryKey: any, EntryValue: any in SourceTable do
		local ExistingValue: any = (TargetTable[EntryKey]);
		local IsExistingEmptyTable: boolean = ((typeof(ExistingValue) == 'table') and (next(ExistingValue) == nil));

		if (DeepMerge and (typeof(ExistingValue) == 'table') and (typeof(EntryValue) == 'table')) then
			GetMerged(ExistingValue, EntryValue, Override, true);
		elseif (Override or (ExistingValue == nil) or IsExistingEmptyTable) then
			if (typeof(EntryValue) == 'table') then
				TargetTable[EntryKey] = Clone(EntryValue);
			else
				TargetTable[EntryKey] = EntryValue;
			end
		end
	end

	return TargetTable;
end



return function(TargetTable: { [any]: any }, SourceTable: { [any]: any }, Override: boolean?, DeepMerge: boolean?): ({ [any]: any })
	return Blunder(GetMerged, { TargetTable, SourceTable, Override, DeepMerge });
end
