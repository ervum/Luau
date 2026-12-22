--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local function GetCloned(SourceTable: { [any]: any }, Seen: { [any]: any }): ({ [any]: any })
	if Seen[SourceTable] then
		return Seen[SourceTable];
	end

	local Requested: { [any]: any } = { };
	Seen[SourceTable] = Requested;

	for EntryKey: any, EntryValue: any in SourceTable do
		local ClonedKey: any = (typeof(EntryKey) == 'table') and GetCloned(EntryKey, Seen) or EntryKey;

		if (typeof(EntryValue) == 'table') then
			Requested[ClonedKey] = GetCloned(EntryValue, Seen);
		else
			Requested[ClonedKey] = EntryValue;
		end
	end

	local Metatable: any = getmetatable(SourceTable :: any);

	if (typeof(Metatable) == 'table') then
		setmetatable(Requested, Metatable);
	end

	return Requested;
end



return function(SourceTable: { [any]: any }): ({ [any]: any })
	return Blunder(GetCloned, { SourceTable, { } });
end
