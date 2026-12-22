--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);
local Count = require((script.Parent :: Instance):FindFirstChild('Counter') :: ModuleScript);



local function Fill(SourceTable: { [any]: any }, FillerValue: any?, UpTo: number?): ({ [any]: any })
	local ResolvedFiller: any = (FillerValue ~= nil) and FillerValue or '{NIL}';
	local TargetLength: number = UpTo or Count(SourceTable, false, false);

	for i: number = 1, TargetLength do
		if (SourceTable[i] == nil) then
			SourceTable[i] = ResolvedFiller;
		end
	end

	return SourceTable;
end



return function(SourceTable: { [any]: any }, FillerValue: any?, UpTo: number?): ({ [any]: any })
	return Blunder(Fill, { SourceTable, FillerValue, UpTo });
end
