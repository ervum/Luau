--!strict

---> Unified numeric and randomness module combining combinatorics, Bezier interpolation, formatting, durations, and Random.new() streams.

local Mathematics = { };

local SeededClass = { };
SeededClass.__index = SeededClass;



export type SeededMathematics = {
	NextNumber:  ((self: SeededMathematics, Minimum: number?, Maximum: number?) -> (number)),
	NextInteger: ((self: SeededMathematics, Minimum: number, Maximum: number) -> (number)),
	NextBoolean: ((self: SeededMathematics) -> (boolean)),
	Chance:      ((self: SeededMathematics, Probability: number) -> (boolean)),
	Pick:        ((self: SeededMathematics, Items: { any }) -> (any)),
};

type SuffixEntry = {
	Suffix: string,
	Value:  number,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local NumberSuffixes = Library.Module.NumberSuffixes;
local NumberOrdinals = Library.Module.NumberOrdinals;
local TimeSuffixes = Library.Module.TimeSuffixes;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local NotANumber: number = (0.0 / 0.0);
local DefaultGenerator: Random = Random.new();
local SortedSuffixes: { SuffixEntry } = { };
local LowestSuffixValue: number = math.huge;



local function IsNotANumber(Value: number): (boolean)
	return (Value ~= Value);
end

local function ResolveFloatBounds(Minimum: number?, Maximum: number?): (number, number)
	local ResolvedMinimum: number;
	local ResolvedMaximum: number;

	if (Minimum ~= nil) and (Maximum ~= nil) then
		ResolvedMinimum = Minimum;
		ResolvedMaximum = Maximum;
	elseif (Minimum ~= nil) then
		ResolvedMinimum = 0.0;
		ResolvedMaximum = Minimum;
	elseif (Maximum ~= nil) then
		ResolvedMinimum = 0.0;
		ResolvedMaximum = Maximum;
	else
		ResolvedMinimum = 0.0;
		ResolvedMaximum = 1.0;
	end

	if (ResolvedMinimum > ResolvedMaximum) then
		return ResolvedMaximum, ResolvedMinimum;
	end

	return ResolvedMinimum, ResolvedMaximum;
end

local function ResolveIntegerBounds(Minimum: number, Maximum: number): (number, number)
	local FlooredMinimum: number = math.floor(Minimum);
	local FlooredMaximum: number = math.floor(Maximum);

	if (FlooredMinimum > FlooredMaximum) then
		return FlooredMaximum, FlooredMinimum;
	end

	return FlooredMinimum, FlooredMaximum;
end



function SeededClass.New(Seed: number?): (SeededMathematics)
	Ensurer.Rules({
		{ Seed, 'number?' },
	});

	local InstanceObject = {
		_Generator = Seed and Random.new(Seed) or Random.new(),
	};

	setmetatable(InstanceObject, SeededClass);

	return (InstanceObject :: any) :: SeededMathematics;
end

function SeededClass:NextNumber(Minimum: number?, Maximum: number?): (number)
	Ensurer.Rules({
		{ Minimum, 'number?' },
		{ Maximum, 'number?' },
	});

	local ResolvedMinimum, ResolvedMaximum = ResolveFloatBounds(Minimum, Maximum);

	return self._Generator:NextNumber(ResolvedMinimum, ResolvedMaximum);
end

function SeededClass:NextInteger(Minimum: number, Maximum: number): (number)
	Ensurer.Rules({
		{ Minimum, 'number' },
		{ Maximum, 'number' },
	});

	local ResolvedMinimum, ResolvedMaximum = ResolveIntegerBounds(Minimum, Maximum);

	return self._Generator:NextInteger(ResolvedMinimum, ResolvedMaximum);
end

function SeededClass:NextBoolean(): (boolean)
	return (self._Generator:NextInteger(1, 2) == 1);
end

function SeededClass:Chance(Probability: number): (boolean)
	Ensurer.Rules({
		{ Probability, 'number' },
	});

	if (Probability <= 0.0) then
		return false;
	elseif (Probability >= 1.0) then
		return true;
	end

	return (self._Generator:NextNumber(0.0, 1.0) <= Probability);
end

function SeededClass:Pick(Items: { any }): (any)
	Ensurer.Rules({
		{ Items, 'table' },
	});

	local Count: number = #Items;

	if (Count == 0) then
		return nil;
	end

	return Items[self._Generator:NextInteger(1, Count)];
end

function Mathematics.Factorial(NumberValue: number): (number)
	Ensurer.Rules({
		{ NumberValue, 'number' },
	});

	if (NumberValue < 0) or (NumberValue ~= math.floor(NumberValue)) then
		Logger.Warn('Factorial expects a non-negative integer.', 'Mathematics');

		return NotANumber;
	end

	if (NumberValue > 170) then
		Logger.Warn('Factorial exceeds IEEE-754 finite double limit (170!).', 'Mathematics');

		return NotANumber;
	end

	local Result: number = 1.0;

	for Factor: number = 2, NumberValue do
		Result *= Factor;
	end

	return Result;
end

function Mathematics.BinomialQuotient(Count: number, Index: number): (number)
	Ensurer.Rules({
		{ Count, 'number' },
		{ Index, 'number' },
	});

	if (Index < 0) or (Index > Count) then
		return 0.0;
	end

	local ReducedIndex: number = math.min(Index, (Count - Index));
	local Result: number = 1.0;

	for Step: number = 1, ReducedIndex do
		Result = ((Result * ((Count - ReducedIndex) + Step)) / Step);
	end

	return Result;
end

function Mathematics.BernsteinPolynomial(TimeFrame: number, Index: number, Degree: number): (number)
	return (Mathematics.BinomialQuotient(Degree, Index) * ((TimeFrame ^ Index) * ((1.0 - TimeFrame) ^ (Degree - Index))));
end

function Mathematics.Bezier(TimeFrame: number, ControlPoints: { number }): (number)
	Ensurer.Rules({
		{ TimeFrame, 'number' },
		{ ControlPoints, 'table' },
	});

	local PointCount: number = #ControlPoints;

	if (PointCount == 0) then
		return 0.0;
	elseif (PointCount == 1) then
		return ControlPoints[1];
	end

	local WorkingPoints: { number } = table.clone(ControlPoints);
	local InverseTime: number = (1.0 - TimeFrame);

	for Level: number = 1, (PointCount - 1) do
		for Index: number = 1, (PointCount - Level) do
			WorkingPoints[Index] = ((WorkingPoints[Index] * InverseTime) + (WorkingPoints[Index + 1] * TimeFrame));
		end
	end

	return WorkingPoints[1];
end

function Mathematics.GetLength(NumberInput: (number | string)): (number)
	return string.len(tostring(NumberInput));
end

function Mathematics.GetLengthWithoutDecimals(NumberInput: (number | string)): (number)
	if (typeof(NumberInput) == 'number') then
		if IsNotANumber(NumberInput) or (math.abs(NumberInput) == math.huge) then
			return 0;
		end

		local AbsoluteFloor: number = math.floor(math.abs(NumberInput));

		if (AbsoluteFloor < 10) then
			return 1;
		end

		return (math.floor(math.log10(AbsoluteFloor)) + 1);
	end

	local Cleaned: string = string.gsub(NumberInput, '^%-', '');
	local IntegerPart: string = string.match(Cleaned, '^[^%.]+') or Cleaned;

	return string.len(IntegerPart);
end

function Mathematics.Abbreviate(RawNumber: number, Decimals: number?): (string)
	Ensurer.Rules({
		{ RawNumber, 'number' },
		{ Decimals, 'number?' },
	});

	if IsNotANumber(RawNumber) then
		return 'NaN';
	end

	if (math.abs(RawNumber) == math.huge) then
		return (RawNumber < 0.0) and '-Infinite' or 'Infinite';
	end

	local DecimalCount: number = math.max(0, math.floor(Decimals or 0));
	local IsNegative: boolean = (RawNumber < 0.0);
	local AbsoluteValue: number = math.abs(RawNumber);
	local SignPrefix: string = (IsNegative and (AbsoluteValue > 0.0)) and '-' or '';
	local ScaleFactor: number = (10.0 ^ DecimalCount);

	if (AbsoluteValue < LowestSuffixValue) then
		local Truncated: number = (math.floor((AbsoluteValue * ScaleFactor) + 1e-9) / ScaleFactor);
		local Formatted: string = (DecimalCount > 0)
			and string.format(`%.{DecimalCount}f`, Truncated)
			or tostring(math.floor(Truncated));

		return `{SignPrefix}{Formatted}`;
	end

	local SelectedEntry: SuffixEntry? = nil;

	for _: number, Entry in SortedSuffixes do
		if (AbsoluteValue >= Entry.Value) then
			SelectedEntry = Entry;

			break;
		end
	end

	if not SelectedEntry then
		return `{SignPrefix}Infinite`;
	end

	local Scaled: number = (math.floor(((AbsoluteValue / SelectedEntry.Value) * ScaleFactor) + 1e-9) / ScaleFactor);
	local Abbreviation: string = (DecimalCount > 0)
		and string.format(`%.{DecimalCount}f`, Scaled)
		or tostring(math.floor(Scaled));

	if (Mathematics.GetLengthWithoutDecimals(Abbreviation) <= 3) then
		return `{SignPrefix}{Abbreviation}{SelectedEntry.Suffix}`;
	end

	return `{SignPrefix}Infinite`;
end

function Mathematics.Deabbreviate(InputText: string): (number?)
	local Trimmed: string = string.gsub(tostring(InputText), '^%s*(.-)%s*$', '%1');
	local NumericString: string?, SuffixText: string? = string.match(Trimmed, '^([%-%+]?%d*%.?%d+)%s*(%a*)$');

	if not NumericString then
		return nil;
	end

	local BaseNumber: number? = tonumber(NumericString);

	if not BaseNumber then
		return nil;
	end

	if not SuffixText or (SuffixText == '') then
		return BaseNumber;
	end

	local Multiplier: number? = NumberSuffixes[string.upper(SuffixText)];

	if not Multiplier then
		return nil;
	end

	return (BaseNumber * Multiplier);
end

function Mathematics.ToOrdinal(NumberValue: number, UseWordsUnderTen: boolean?): (string)
	Ensurer.Rules({
		{ NumberValue, 'number' },
	});

	local Rounded: number = math.floor(NumberValue);

	if UseWordsUnderTen and (Rounded >= 0) and (Rounded <= 9) then
		local WordValue: string? = NumberOrdinals[Rounded];

		if WordValue then
			return WordValue;
		end
	end

	local AbsoluteValue: number = math.abs(Rounded);
	local LastTwoDigits: number = (AbsoluteValue % 100);

	if (LastTwoDigits >= 11) and (LastTwoDigits <= 13) then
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

function Mathematics.FormatDuration(TotalSeconds: number, MaximumUnits: number?): (string)
	Ensurer.Rules({
		{ TotalSeconds, 'number' },
		{ MaximumUnits, 'number?' },
	});

	local Remaining: number = math.max(0.0, TotalSeconds);
	local UnitLimit: number = math.max(1, math.floor(MaximumUnits or 2));
	local Parts: { string } = { };

	for _: number, UnitEntry in TimeSuffixes.OrderedUnits do
		if (UnitEntry.Seconds < 1.0) and (#Parts > 0) then break end

		local WholeCount: number = math.floor((Remaining / UnitEntry.Seconds) + 1e-9);

		if (WholeCount > 0) then
			table.insert(Parts, `{WholeCount}{UnitEntry.Suffix}`);
			Remaining -= (WholeCount * UnitEntry.Seconds);

			if (#Parts >= UnitLimit) then break end
		end
	end

	if (#Parts == 0) then
		return '0s';
	end

	return table.concat(Parts, ' ');
end

function Mathematics.ParseDuration(DurationText: string): (number?)
	Ensurer.Rules({
		{ DurationText, 'string' },
	});

	local TotalSeconds: number = 0.0;
	local MatchedAny: boolean = false;

	for NumericPart: string, SuffixPart: string in string.gmatch(string.lower(DurationText), '(%d*%.?%d+)%s*(%a+)') do
		local Quantity: number? = tonumber(NumericPart);
		local UnitSeconds: number? = TimeSuffixes.SecondsBySuffix[SuffixPart];

		if not Quantity or not UnitSeconds then
			return nil;
		end

		TotalSeconds += (Quantity * UnitSeconds);
		MatchedAny = true;
	end

	return MatchedAny and TotalSeconds or nil;
end

function Mathematics.RandomFloat(Minimum: number?, Maximum: number?): (number)
	Ensurer.Rules({
		{ Minimum, 'number?' },
		{ Maximum, 'number?' },
	});

	local ResolvedMinimum, ResolvedMaximum = ResolveFloatBounds(Minimum, Maximum);

	return DefaultGenerator:NextNumber(ResolvedMinimum, ResolvedMaximum);
end

function Mathematics.RandomInteger(Minimum: number, Maximum: number): (number)
	Ensurer.Rules({
		{ Minimum, 'number' },
		{ Maximum, 'number' },
	});

	local ResolvedMinimum, ResolvedMaximum = ResolveIntegerBounds(Minimum, Maximum);

	return DefaultGenerator:NextInteger(ResolvedMinimum, ResolvedMaximum);
end

function Mathematics.RandomBoolean(): (boolean)
	return (DefaultGenerator:NextInteger(1, 2) == 1);
end

function Mathematics.Chance(Probability: number): (boolean)
	Ensurer.Rules({
		{ Probability, 'number' },
	});

	if (Probability <= 0.0) then
		return false;
	elseif (Probability >= 1.0) then
		return true;
	end

	return (DefaultGenerator:NextNumber(0.0, 1.0) <= Probability);
end

function Mathematics.Pick(Items: { any }): (any)
	Ensurer.Rules({
		{ Items, 'table' },
	});

	local Count: number = #Items;

	if (Count == 0) then
		return nil;
	end

	return Items[DefaultGenerator:NextInteger(1, Count)];
end

function Mathematics.CreateSeeded(Seed: number?): (SeededMathematics)
	return SeededClass.New(Seed);
end

Mathematics.Raw = table.freeze({
	Factorial = function(NumberValue: number): (number)
		local Result: number = 1.0;

		for Factor: number = 2, NumberValue do
			Result *= Factor;
		end

		return Result;
	end,
	BinomialQuotient = function(Count: number, Index: number): (number)
		if (Index < 0) or (Index > Count) then
			return 0.0;
		end

		local ReducedIndex: number = math.min(Index, (Count - Index));
		local Result: number = 1.0;

		for Step: number = 1, ReducedIndex do
			Result = ((Result * ((Count - ReducedIndex) + Step)) / Step);
		end

		return Result;
	end,
	Bezier = function(TimeFrame: number, ControlPoints: { number }): (number)
		local PointCount: number = #ControlPoints;

		if (PointCount == 0) then
			return 0.0;
		elseif (PointCount == 1) then
			return ControlPoints[1];
		end

		local WorkingPoints: { number } = table.clone(ControlPoints);
		local InverseTime: number = (1.0 - TimeFrame);

		for Level: number = 1, (PointCount - 1) do
			for Index: number = 1, (PointCount - Level) do
				WorkingPoints[Index] = ((WorkingPoints[Index] * InverseTime) + (WorkingPoints[Index + 1] * TimeFrame));
			end
		end

		return WorkingPoints[1];
	end,
	RandomFloat = function(Minimum: number?, Maximum: number?): (number)
		return DefaultGenerator:NextNumber(Minimum or 0.0, Maximum or 1.0);
	end,
	RandomInteger = function(Minimum: number, Maximum: number): (number)
		return DefaultGenerator:NextInteger(Minimum, Maximum);
	end,
	Pick = function(Items: { any }): (any)
		return Items[DefaultGenerator:NextInteger(1, #Items)];
	end,
});



for Suffix: string, Value: number in NumberSuffixes do
	table.insert(SortedSuffixes, {
		Suffix = Suffix,
		Value  = Value,
	});

	if (Value < LowestSuffixValue) then
		LowestSuffixValue = Value;
	end
end

table.sort(SortedSuffixes, function(Left: SuffixEntry, Right: SuffixEntry): (boolean)
	return (Left.Value > Right.Value);
end);



return Mathematics;