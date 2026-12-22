--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local function SetByPath(TargetTable: { [any]: any }, RawKey: any, Value: any, SimplifyIndex: boolean?): ()
	local KeyString: string = tostring(RawKey);
	local Segments: { [number?]: string } = { };

	for Segment: string in string.gmatch(KeyString, '[^%.]+') do
		table.insert(Segments, Segment);
	end

	if (#Segments == 0) then return end

	local Cursor: { [any]: any } = TargetTable;
	local SegmentCount: number = #Segments;

	for i: number = 1, SegmentCount do
		local RawSegment: string = Segments[i] :: string;
		local FinalSegment: any = RawSegment;

		if SimplifyIndex then
			if (tonumber(RawSegment) ~= nil) then
				FinalSegment = '{NUMBER}';
			elseif (RawSegment == '{NUMBER}') then
				FinalSegment = 1;
			end
		else
			local NumericKey: number? = tonumber(RawSegment);

			if ((NumericKey ~= nil) and (typeof(RawKey) == 'number')) then
				FinalSegment = NumericKey;
			end
		end

		if (i < SegmentCount) then
			if ((Cursor[FinalSegment] == nil) or (typeof(Cursor[FinalSegment]) ~= 'table')) then
				Cursor[FinalSegment] = { };
			end

			Cursor = Cursor[FinalSegment];
		else
			if (Value == '{EMPTY TABLE}') then
				if (typeof(Cursor[FinalSegment]) ~= 'table') then
					Cursor[FinalSegment] = { };
				end
			else
				Cursor[FinalSegment] = Value;
			end
		end
	end
end

local function Expand(SourceTable: { [any]: any }, SimplifyIndex: boolean?): ({ [any]: any })
	local ExpandedTable: { [any]: any } = { };

	for EntryKey: any, EntryValue: any in SourceTable do
		if (EntryValue == nil) then continue end

		if (typeof(EntryValue) == 'table') then
			SetByPath(ExpandedTable, EntryKey, Expand(EntryValue, SimplifyIndex), SimplifyIndex);
		else
			SetByPath(ExpandedTable, EntryKey, EntryValue, SimplifyIndex);
		end
	end

	return ExpandedTable;
end



return function(SourceTable: { [any]: any }, SimplifyIndex: boolean?): ({ [any]: any })
	return Blunder(Expand, { SourceTable, SimplifyIndex });
end
