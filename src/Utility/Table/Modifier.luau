--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local function ApplySelfExpression(CurrentValue: any, RawExpression: any): (any)
	if (typeof(RawExpression) ~= 'string') then
		return RawExpression;
	end

	local Operator: string?, RawOperand: string? = string.match(RawExpression, '^%s*{SELF}%s*([%+%-*%/%^])%s*([%-%d%.eE%+]+)%s*$');

	if (Operator and RawOperand) then
		local OperandNumber: number? = tonumber(RawOperand);
		local CurrentNumber: number = (typeof(CurrentValue) == 'number') and CurrentValue or 0.0;

		if not OperandNumber then
			return RawExpression;
		end

		if (Operator == '+') then
			return (CurrentNumber + OperandNumber);
		elseif (Operator == '-') then
			return (CurrentNumber - OperandNumber);
		elseif (Operator == '*') then
			return (CurrentNumber * OperandNumber);
		elseif (Operator == '/') then
			if (OperandNumber == 0.0) then
				warn('[Luau-Systems Modifier] Division by zero ignored in {SELF} expression.');

				return CurrentNumber;
			end

			return (CurrentNumber / OperandNumber);
		elseif (Operator == '^') then
			return (CurrentNumber ^ OperandNumber);
		end
	end

	return RawExpression;
end

local function ResolvePathKey(TargetTable: { [any]: any }, Segment: string): (any)
	if (TargetTable[Segment] ~= nil) then
		return Segment;
	end

	local NumericKey: number? = tonumber(Segment);

	if ((NumericKey ~= nil) and (TargetTable[NumericKey] ~= nil)) then
		return NumericKey;
	end

	return Segment;
end

local function Modify(
	SourceTable:    { [any]: any },
	Key:            any,
	NewValue:       any,
	NewKey:         (number | string | boolean)?,
	Disambiguation: boolean?,
	Seen:           { [any]: boolean }?
): ({ [any]: any })
	local Visited: { [any]: boolean } = Seen or { };

	if Disambiguation then
		local Segments: { [number?]: string } = { };

		for Segment: string in string.gmatch(tostring(Key), '[^%.]+') do
			table.insert(Segments, Segment);
		end

		local FirstSegment: string? = Segments[1];

		if not FirstSegment then
			return SourceTable;
		end

		local ResolvedKey: any = ResolvePathKey(SourceTable, FirstSegment);

		if (#Segments > 1) then
			if (typeof(SourceTable[ResolvedKey]) == 'table') then
				Modify(SourceTable[ResolvedKey], table.concat(Segments, '.', 2), NewValue, NewKey, true, Visited);
			else
				warn(`[Luau-Systems Modifier] Expected table at segment <{FirstSegment}> while resolving <{tostring(Key)}>.`);
			end
		else
			local ExistingValue: any = (SourceTable[ResolvedKey]);

			if ((typeof(ExistingValue) == 'table') and (NewKey ~= nil) and (NewKey ~= '')) then
				if (NewKey == '{NUMBER}') then
					table.insert(ExistingValue, ApplySelfExpression(nil, NewValue));
				else
					ExistingValue[NewKey] = ApplySelfExpression(ExistingValue[NewKey], NewValue);
				end
			else
				SourceTable[ResolvedKey] = ApplySelfExpression(ExistingValue, NewValue);
			end
		end

		return SourceTable;
	end

	if Visited[SourceTable] then
		return SourceTable;
	end

	Visited[SourceTable] = true;

	for EntryKey: any, EntryValue: any in pairs(table.clone(SourceTable)) do
		if (EntryKey == Key) then
			if (typeof(EntryValue) == 'table') then
				if ((NewKey ~= nil) and (NewKey ~= '')) then
					if (NewKey == '{NUMBER}') then
						table.insert(EntryValue, ApplySelfExpression(nil, NewValue));
					else
						EntryValue[NewKey] = ApplySelfExpression(EntryValue[NewKey], NewValue);
					end
				else
					SourceTable[EntryKey] = ApplySelfExpression(EntryValue, NewValue);
				end
			else
				SourceTable[EntryKey] = ApplySelfExpression(EntryValue, NewValue);
			end
		elseif (typeof(EntryValue) == 'table') then
			Modify(EntryValue, Key, NewValue, NewKey, false, Visited);
		end
	end

	return SourceTable;
end



return function(SourceTable: { [any]: any }, Key: any, NewValue: any, NewKey: (number | string | boolean)?, Disambiguation: boolean?): ({ [any]: any })
	return Blunder(Modify, { SourceTable, Key, NewValue, NewKey, Disambiguation });
end
