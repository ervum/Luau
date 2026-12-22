--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);
local Clone = require((script.Parent :: Instance):FindFirstChild('Cloner') :: ModuleScript);
local Expand = require((script.Parent :: Instance):FindFirstChild('Expander') :: ModuleScript);
local Flatten = require((script.Parent :: Instance):FindFirstChild('Flattener') :: ModuleScript);



local function Transform(SourceTable: any, ReturnType: string, Order: { [any]: any }?): ({ [any]: any })
	local WorkingTable: { [any]: any } = (typeof(SourceTable) == 'table') and SourceTable or { SourceTable };

	if ((ReturnType == 'Expanded') or (ReturnType == 'ExpandedUnpacked')) then
		WorkingTable = Expand(WorkingTable);
	elseif ((ReturnType == 'Flattened') or (ReturnType == 'FlattenedUnpacked')) then
		WorkingTable = Flatten(WorkingTable);
	elseif ((ReturnType == 'Cloned') or (ReturnType == 'ClonedUnpacked')) then
		WorkingTable = Clone(WorkingTable);
	elseif (
		(ReturnType ~= 'Packed')
		and (ReturnType ~= 'Unpacked')
	) then
		warn(`[Luau-Systems Returner] Unknown ReturnType <{tostring(ReturnType)}>.`);

		return WorkingTable;
	end

	if (
		(ReturnType == 'Unpacked')
		or (ReturnType == 'ExpandedUnpacked')
		or (ReturnType == 'FlattenedUnpacked')
		or (ReturnType == 'ClonedUnpacked')
	) then
		local UnpackedList: { [number?]: any } = { };

		if (Order and (next(Order) ~= nil)) then
			for EntryKey: any, OrderValue: any in Order do
				if (WorkingTable[OrderValue] ~= nil) then
					table.insert(UnpackedList, WorkingTable[OrderValue]);
				elseif (WorkingTable[EntryKey] ~= nil) then
					table.insert(UnpackedList, WorkingTable[EntryKey]);
				else
					table.insert(UnpackedList, nil);
				end
			end
		else
			for _: any, EntryValue: any in WorkingTable do
				table.insert(UnpackedList, EntryValue);
			end
		end

		return UnpackedList;
	end

	return WorkingTable;
end



return function(SourceTable: any, ReturnType: string, Order: { [any]: any }?): ( ... any)
	local ResolvedOrder: { [any]: any } = Order or { };
	local ResultTable: { [any]: any } = Blunder(Transform, { SourceTable, ReturnType, ResolvedOrder });

	if (
		(ReturnType == 'Unpacked')
		or (ReturnType == 'ExpandedUnpacked')
		or (ReturnType == 'FlattenedUnpacked')
		or (ReturnType == 'ClonedUnpacked')
	) then
		return table.unpack(ResultTable, 1, #ResultTable);
	end

	return ResultTable;
end
