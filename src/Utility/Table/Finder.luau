--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local function LookupSegment(Container: { [any]: any }, Segment: string): (any)
	local Direct: any = Container[Segment];

	if (Direct ~= nil) then
		return Direct;
	end

	local NumericKey: number? = tonumber(Segment);

	if (NumericKey ~= nil) then
		return (Container[NumericKey]);
	end

	return nil;
end

local function FindRecursive(SourceTable: { [any]: any }, Key: any, Seen: { [any]: boolean }): (any, boolean)
	if Seen[SourceTable] then
		return nil, false;
	end

	Seen[SourceTable] = true;

	local FoundValue: any = nil;
	local HasMatch: boolean = false;

	if (SourceTable[Key] ~= nil) then
		FoundValue = (SourceTable[Key]);
		HasMatch = true;
	end

	for _: any, SubValue: any in SourceTable do
		if (typeof(SubValue) == 'table') then
			local SubFound: any, SubHasMatch: boolean = FindRecursive(SubValue, Key, Seen);

			if SubHasMatch then
				if HasMatch then
					warn(`[Luau-Systems Finder] Duplicate key <{tostring(Key)}> found in table; pass Disambiguation = true.`);

					return nil, false;
				end

				FoundValue = SubFound;
				HasMatch = true;
			end
		end
	end

	return FoundValue, HasMatch;
end

local function Find(SourceTable: { [any]: any }, Key: any, Disambiguation: boolean?): (any)
	if ((SourceTable == nil) or (next(SourceTable) == nil)) then
		return nil;
	end

	if Disambiguation then
		if (typeof(Key) ~= 'string') then
			return (SourceTable[Key]);
		end

		local Cursor: any = SourceTable;

		for Segment: string in string.gmatch(Key, '[^%.]+') do
			if (typeof(Cursor) ~= 'table') then
				warn(`[Luau-Systems Finder] Path <{Key}> failed at non-table segment before <{Segment}>.`);

				return nil;
			end

			Cursor = LookupSegment(Cursor, Segment);

			if (Cursor == nil) then
				return nil;
			end
		end

		return Cursor;
	end

	local Value: any = FindRecursive(SourceTable, Key, { });

	return Value;
end



return function(SourceTable: { [any]: any }, Key: any, Disambiguation: boolean?): (any)
	return Blunder(Find, { SourceTable, Key, Disambiguation });
end
