--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = (UtilityFolder.Parent :: Instance):FindFirstChild('Shared') :: Instance;
local ConstantsFolder: Instance = SharedFolder:FindFirstChild('Constants') :: Instance;
local Suffixes = require(ConstantsFolder:FindFirstChild('NumberSuffixes') :: ModuleScript);
local Ordinals = require(ConstantsFolder:FindFirstChild('NumberOrdinals') :: ModuleScript);



local NumberManager: { [string?]: any } = { };

local LowestSuffixValue: number = (math.huge);
local NaN: number = (0.0 / 0.0);



for _: string?, Value: number in Suffixes do
	if (Value < LowestSuffixValue) then
		LowestSuffixValue = Value;
	end
end



function NumberManager.Factorial(NumberValue: number): (number)
	if ((NumberValue < 0) or (NumberValue ~= math.floor(NumberValue))) then
		warn('[Luau-Systems NumberManager] Factorial expects a non-negative integer.');

		return NaN;
	end

	if (NumberValue > 170) then ---> 171! overflows IEEE-754 double precision into math.huge.
		warn('[Luau-Systems NumberManager] Factorial exceeds IEEE-754 finite double limit (170!).');

		return NaN;
	end

	local Result: number = 1.0;

	for i: number = 2, NumberValue do
		Result *= i;
	end

	return Result;
end

function NumberManager.BinomialQuotient(Count: number, Index: number): (number)
	return (NumberManager.Factorial(Count) / (NumberManager.Factorial(Index) * NumberManager.Factorial(Count - Index)));
end

function NumberManager.BernsteinPolynomial(TimeFrame: number, Index: number, Degree: number): (number)
	return (NumberManager.BinomialQuotient(Degree, Index) * ((TimeFrame ^ Index) * ((1.0 - TimeFrame) ^ (Degree - Index))));
end

function NumberManager.Bezier(TimeFrame: number, ControlPoints: { [number?]: number }): (number)
	local Result: number = 0.0;
	local PointCount: number = #ControlPoints;

	for i: number = 1, PointCount do
		local ControlValue: number = (ControlPoints[i]) or 0.0;
		Result += (NumberManager.BernsteinPolynomial(TimeFrame, (i - 1), (PointCount - 1)) * ControlValue);
	end

	return Result;
end

function NumberManager.GetLength(NumberInput: (number | string)): (number)
	return string.len(tostring(NumberInput));
end

function NumberManager.GetLengthWithoutDecimals(NumberInput: (number | string)): (number)
	local Cleaned: string = string.gsub(tostring(NumberInput), '^%-', '');
	local IntegerPart: string = (string.match(Cleaned, '^[^%.]+') :: string?) or Cleaned;

	return string.len(IntegerPart);
end

function NumberManager.Abbreviate(RawNumber: number, Decimals: number?): (string)
	local DecimalCount: number = Decimals or 0;

	if (DecimalCount < 0) then
		DecimalCount = NumberManager.GetLengthWithoutDecimals(RawNumber);
	end

	local IsNegative: boolean = (RawNumber < 0.0);
	local AbsoluteValue: number = math.abs(RawNumber);
	local SignPrefix: string = IsNegative and '-' or '';
	local ScaleFactor: number = (10.0 ^ DecimalCount);

	if (AbsoluteValue < LowestSuffixValue) then
		local Formatted: string = (DecimalCount > 0)
			and string.format(`%.{DecimalCount}f`, math.floor(AbsoluteValue * ScaleFactor) / ScaleFactor)
			or tostring(math.floor(AbsoluteValue));

		return `{SignPrefix}{Formatted}`;
	end

	local Divider: number = 1.0;
	local DividerSuffix: string = '';

	for Suffix: string?, Value: number in Suffixes do
		if (Suffix and (AbsoluteValue >= Value) and (Divider < Value)) then
			Divider = Value;
			DividerSuffix = Suffix;
		end
	end

	if (DividerSuffix == '') then
		return '{INFINITE}';
	end

	local Scaled: number = (math.floor((AbsoluteValue / Divider) * ScaleFactor) / ScaleFactor);
	local Abbreviation: string = (DecimalCount > 0)
		and string.format(`%.{DecimalCount}f`, Scaled)
		or tostring(math.floor(Scaled));

	if (NumberManager.GetLengthWithoutDecimals(Abbreviation) <= 3) then
		return `{SignPrefix}{Abbreviation}{DividerSuffix}`;
	end

	return '{INFINITE}';
end

function NumberManager.Deabbreviate(InputText: string): (number?)
	local Trimmed: string = string.gsub(tostring(InputText), '^%s*(.-)%s*$', '%1');
	local NumericString: string?, SuffixText: string? = string.match(Trimmed, '^([%-%+]?%d*%.?%d+)%s*(%a*)$');

	if not NumericString then
		return nil;
	end

	local BaseNumber: number? = tonumber(NumericString);

	if not BaseNumber then
		return nil;
	end

	if ((not SuffixText) or (SuffixText == '')) then
		return BaseNumber;
	end

	local Multiplier: number? = (Suffixes[string.upper(SuffixText)]);

	if not Multiplier then
		return nil;
	end

	return (BaseNumber * Multiplier);
end

function NumberManager.ToOrdinal(NumberValue: number, UseWordsUnderTen: boolean?): (string)
	local Rounded: number = math.floor(NumberValue);

	if (UseWordsUnderTen and (Rounded >= 0) and (Rounded <= 9)) then
		local WordValue: string? = (Ordinals[Rounded]);

		if WordValue then
			return WordValue;
		end
	end

	local AbsoluteValue: number = math.abs(Rounded);
	local LastTwoDigits: number = (AbsoluteValue % 100);

	if ((LastTwoDigits >= 11) and (LastTwoDigits <= 13)) then
		return `{Rounded}th`;
	end

	local LastDigit: number = (AbsoluteValue % 10);

	if (LastDigit == 1) then
		return `{Rounded}st`;
	elseif (LastDigit == 2) then
		return `{Rounded}nd`;
	elseif (LastDigit == 3) then
		return `{Rounded}rd`;
	end

	return `{Rounded}th`;
end



return NumberManager;
