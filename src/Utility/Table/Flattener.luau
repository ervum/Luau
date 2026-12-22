--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local function FlattenInto(
	SourceTable:   { [any]: any },
	ResultTable:   { [any]: any },
	Prefix:        (boolean | string)?,
	KeepTables:    boolean?,
	SimplifyIndex: boolean?,
	Seen:          { [any]: boolean }
): ({ [any]: any })
	if Seen[SourceTable] then
		return ResultTable;
	end

	Seen[SourceTable] = true;

	for EntryKey: any, EntryValue: any in SourceTable do
		local NormalizedKey: any = EntryKey;

		if SimplifyIndex then
			if (tonumber(NormalizedKey) ~= nil) then
				NormalizedKey = '{NUMBER}';
			elseif (NormalizedKey == '{NUMBER}') then
				NormalizedKey = '1';
			end
		end

		local KeyString: string = tostring(NormalizedKey);
		local NewKey: any = EntryKey;

		if (typeof(Prefix) == 'string') then
			NewKey = ((Prefix ~= '') and `{Prefix}.{KeyString}`) or KeyString;
		end

		if (type(EntryValue) == 'table') then
			local HasChildren: boolean = (next(EntryValue) ~= nil);

			if HasChildren then
				if (Prefix ~= false) then
					FlattenInto(EntryValue, ResultTable, NewKey, KeepTables, SimplifyIndex, Seen);
				else
					FlattenInto(EntryValue, ResultTable, false, KeepTables, SimplifyIndex, Seen);
				end
			end

			if (KeepTables and not HasChildren) then
				ResultTable[NewKey] = '{EMPTY TABLE}';
			elseif KeepTables then
				ResultTable[NewKey] = '{EMPTY TABLE}';
			end
		else
			ResultTable[NewKey] = EntryValue;
		end
	end

	return ResultTable;
end

local function Flatten(SourceTable: { [any]: any }, Disambiguate: boolean?, KeepTables: boolean?, SimplifyIndex: boolean?): ({ [any]: any })
	local ResultTable: { [any]: any } = { };
	local InitialPrefix: (boolean | string) = Disambiguate and '' or false;

	return FlattenInto(SourceTable, ResultTable, InitialPrefix, KeepTables, SimplifyIndex, { });
end



return function(SourceTable: { [any]: any }, Disambiguate: boolean?, KeepTables: boolean?, SimplifyIndex: boolean?): ({ [any]: any })
	return Blunder(Flatten, { SourceTable, Disambiguate, KeepTables, SimplifyIndex });
end
