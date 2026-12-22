--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local function Pad(NumberString: string, PadLength: number, PadCharacter: string?): (string)
	local FillChar: string = PadCharacter or '0';

	if (PadLength <= 0) then
		return NumberString;
	end

	return `{string.rep(FillChar, PadLength)}{NumberString}`;
end



return function(NumberValue: (number | string), EndWidth: number?, PadCharacter: string?): (string)
	local Normalized: string = tostring(NumberValue);
	local MissingCount: number = EndWidth and math.max(0, (EndWidth - string.len(Normalized))) or 1;

	return Blunder(Pad, { Normalized, MissingCount, PadCharacter });
end
