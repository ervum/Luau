--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local function Shuffle(SourceTable: { [number?]: any }, RandomObject: Random?, InPlace: boolean?): ({ [number?]: any })
	local TargetTable: { [number?]: any } = InPlace and SourceTable or table.clone(SourceTable);

	for i: number = #TargetTable, 2, -1 do
		local j: number = RandomObject and RandomObject:NextInteger(1, i) or math.random(1, i);
		TargetTable[i], TargetTable[j] = TargetTable[j], TargetTable[i];
	end

	return TargetTable;
end



return function(SourceTable: { [number?]: any }, RandomObject: Random?, InPlace: boolean?): ({ [number?]: any })
	return Blunder(Shuffle, { SourceTable, RandomObject, InPlace });
end
