--!strict

---> Adapted from bigint.lua by empyreuma (https://github.com/empyreuma/bigint.lua) with human-readable suffix contribution by 123eee555.
---> Modified by Ervum: added bigint.random() range generator, checkForErrors() validation fixes, decoupled _G.Fetch dependency, and strict Luau typing.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local ConstantsFolder: Instance = SharedFolder:FindFirstChild('Constants') :: Instance;
local NamedPowers = require(ConstantsFolder:FindFirstChild('NumberNames') :: ModuleScript);



export type BigIntObject = {
	sign:   string,
	digits: { [number?]: number },
	clone:  ((self: BigIntObject) -> (BigIntObject)),
};

local StrictChecksEnabled: boolean = false;

local BigInt: { [string?]: any } = { };



local function EnsureCondition(ConditionOrMessage: (boolean | string)): ()
	if (ConditionOrMessage ~= true) then
		error(tostring(ConditionOrMessage));
	end
end



function BigInt.new(InitialValue: (number | string | BigIntObject)?): (BigIntObject)
	if ((typeof(InitialValue) == 'table') and ((InitialValue :: any).digits ~= nil)) then
		return (InitialValue :: BigIntObject):clone();
	end

	local InstanceObject: { [string?]: any } = {
		sign   = '+',
		digits = { },
	};

	function InstanceObject:clone(): (BigIntObject)
		local Cloned: BigIntObject = BigInt.new(nil);
		Cloned.sign = (self.sign);

		for i: number = 1, #(self.digits) do
			Cloned.digits[i] = (self.digits[i]);
		end

		return Cloned;
	end

	setmetatable(InstanceObject, {
		__add = function(Left: any, Right: any): (BigIntObject)
			return BigInt.add(Left, Right);
		end,
		__unm = function(): (BigIntObject)
			local Negated: BigIntObject = (InstanceObject :: any):clone();
			Negated.sign = (Negated.sign == '+') and '-' or '+';

			return Negated;
		end,
		__sub = function(Left: any, Right: any): (BigIntObject)
			return BigInt.subtract(Left, Right);
		end,
		__mul = function(Left: any, Right: any): (BigIntObject)
			return BigInt.multiply(Left, Right);
		end,
		__div = function(Left: any, Right: any): (BigIntObject)
			return BigInt.divide(Left, Right);
		end,
		__mod = function(Left: any, Right: any): (BigIntObject)
			return BigInt.modulus(Left, Right);
		end,
		__pow = function(Left: any, Right: any): (BigIntObject)
			return BigInt.exponentiate(Left, Right);
		end,
	});

	if (InitialValue ~= nil) then
		local RawText: string = tostring(InitialValue);

		for DigitChar: string in string.gmatch(RawText, '[0-9]') do
			local ParsedDigit: number? = tonumber(DigitChar);

			if ParsedDigit then
				table.insert(InstanceObject.digits, ParsedDigit);
			end
		end

		if (string.sub(RawText, 1, 1) == '-') then
			InstanceObject.sign = '-';
		end
	end

	return (InstanceObject :: any) :: BigIntObject;
end

function BigInt.check(BigValue: BigIntObject, ForceCheck: boolean?, ProtectCall: boolean?): (boolean)
	local Result: boolean = true;

	if (StrictChecksEnabled or ForceCheck) then
		local function CheckForErrors(): ()
			EnsureCondition((#(BigValue.digits) > 0) or 'BigInt is empty');
			EnsureCondition((type(BigValue.sign) == 'string') or 'BigInt is unsigned');

			for _: number, Digit: number? in (BigValue.digits) do
				EnsureCondition((type(Digit) == 'number') or `{tostring(Digit)} is not a number`);
				EnsureCondition(((Digit :: number) < 10) or `{tostring(Digit)} is greater than or equal to ten`);
			end
		end

		if (ProtectCall == true) then
			Result = pcall(CheckForErrors);
		else
			CheckForErrors();
		end
	end

	return Result;
end

function BigInt.abs(BigValue: BigIntObject): (BigIntObject)
	BigInt.check(BigValue, nil, nil);

	local Result: BigIntObject = BigValue:clone();
	Result.sign = '+';

	return Result;
end

function BigInt.unserialize(BigValue: BigIntObject, OutputType: string?, Precision: number?): (any)
	BigInt.check(BigValue, nil, nil);

	local Serialized: string = ((BigValue.sign) == '-') and '-' or '';

	if (
		(OutputType == nil)
		or (OutputType == 'number')
		or (OutputType == 'n')
		or (OutputType == 'string')
		or (OutputType == 's')
	) then
		for _: number, Digit: number? in (BigValue.digits) do
			if (Digit ~= nil) then
				Serialized = `{Serialized}{math.floor(Digit)}`;
			end
		end

		if ((OutputType == nil) or (OutputType == 'number') or (OutputType == 'n')) then
			return tonumber(Serialized);
		end

		return Serialized;
	end

	local ResolvedPrecision: number = Precision or 3;
	assert(ResolvedPrecision > 0, 'Precision cannot be less than 1');
	assert(math.floor(ResolvedPrecision) == ResolvedPrecision, 'Precision must be a positive integer');

	Serialized = `{Serialized}{tostring(BigValue.digits[1] or 0)}`;

	if (ResolvedPrecision > 1) then
		Serialized = `{Serialized}.`;

		for i: number = 1, (ResolvedPrecision - 1) do
			Serialized = `{Serialized}{tostring(BigValue.digits[i + 1] or 0)}`;
		end
	end

	if ((OutputType == 'human-readable') or (OutputType == 'human') or (OutputType == 'h')) then
		local ScaleName: string? = nil;
		local Walkback: number = 0;

		for PowerIndex: number = (#(BigValue.digits) - 1), (#(BigValue.digits) - 4), -1 do
			local FoundName: string? = (NamedPowers[PowerIndex]);

			if FoundName then
				if (Walkback == 1) then
					ScaleName = `ten {FoundName}`;
				elseif (Walkback == 2) then
					ScaleName = `hundred {FoundName}`;
				else
					ScaleName = FoundName;
				end

				break;
			else
				Walkback += 1;
			end
		end

		return ScaleName and `{Serialized} {ScaleName}` or `{Serialized}*10^{#(BigValue.digits) - 1}`;
	end

	return `{Serialized}*10^{#(BigValue.digits) - 1}`;
end

function BigInt.compare(FirstValue: BigIntObject, SecondValue: BigIntObject, Operator: string): (boolean)
	BigInt.check(FirstValue, nil, nil);
	BigInt.check(SecondValue, nil, nil);

	local IsGreater: boolean = false;
	local IsEqual: boolean = false;

	if (((FirstValue.sign) == '-') and ((SecondValue.sign) == '+')) then
		IsGreater = false;
	elseif ((#(FirstValue.digits) > #(SecondValue.digits)) or (((FirstValue.sign) == '+') and ((SecondValue.sign) == '-'))) then
		IsGreater = true;
	elseif (#(FirstValue.digits) == #(SecondValue.digits)) then
		for DigitIdx: number = 1, #(FirstValue.digits) do
			local DigitA: number = FirstValue.digits[DigitIdx] or 0;
			local DigitB: number = SecondValue.digits[DigitIdx] or 0;

			if (DigitA > DigitB) then
				IsGreater = true;

				break;
			elseif (DigitB > DigitA) then
				break;
			elseif ((DigitIdx == #(FirstValue.digits)) and (DigitA == DigitB)) then
				IsEqual = true;
			end
		end
	end

	if (not IsEqual and ((FirstValue.sign) == '-') and ((SecondValue.sign) == '-')) then
		IsGreater = not IsGreater;
	end

	if ((Operator == '<') or (Operator == 'lt')) then
		return (not IsGreater and not IsEqual);
	elseif ((Operator == '>') or (Operator == 'gt')) then
		return (IsGreater and not IsEqual);
	elseif ((Operator == '==') or (Operator == 'eq')) then
		return IsEqual;
	elseif ((Operator == '>=') or (Operator == 'ge')) then
		return (IsEqual or IsGreater);
	elseif ((Operator == '<=') or (Operator == 'le')) then
		return (IsEqual or not IsGreater);
	elseif ((Operator == '~=') or (Operator == '!=') or (Operator == 'ne')) then
		return (not IsEqual);
	end

	return false;
end

function BigInt.add_raw(FirstValue: BigIntObject, SecondValue: BigIntObject): (BigIntObject)
	BigInt.check(FirstValue, nil, nil);
	BigInt.check(SecondValue, nil, nil);

	local Result: BigIntObject = BigInt.new(nil);
	local MaxDigits: number = math.max(#(FirstValue.digits), #(SecondValue.digits));
	local Carry: number = 0;

	for Offset: number = 0, (MaxDigits - 1) do
		local DigitA: number = FirstValue.digits[#(FirstValue.digits) - Offset] or 0;
		local DigitB: number = SecondValue.digits[#(SecondValue.digits) - Offset] or 0;
		local Sum: number = (DigitA + DigitB + Carry);

		if (Sum >= 10) then
			Carry = 1;
			Sum -= 10;
		else
			Carry = 0;
		end

		Result.digits[MaxDigits - Offset] = Sum;
	end

	if (Carry == 1) then
		table.insert(Result.digits, 1, 1);
	end

	return Result;
end

function BigInt.subtract_raw(FirstValue: BigIntObject, SecondValue: BigIntObject): (BigIntObject)
	assert(
		BigInt.compare(BigInt.abs(FirstValue), BigInt.abs(SecondValue), '>='),
		`{BigInt.unserialize(FirstValue, 'string', nil)} is less than {BigInt.unserialize(SecondValue, 'string', nil)}`
	);

	local Result: BigIntObject = FirstValue:clone();
	local MaxDigits: number = #(FirstValue.digits);
	local Borrow: number = 0;

	for Offset: number = 0, (MaxDigits - 1) do
		local DigitA: number = FirstValue.digits[#(FirstValue.digits) - Offset] or 0;
		local DigitB: number = SecondValue.digits[#(SecondValue.digits) - Offset] or 0;
		local Diff: number = (DigitA - DigitB - Borrow);

		if (Diff < 0) then
			Borrow = 1;
			Diff += 10;
		else
			Borrow = 0;
		end

		Result.digits[MaxDigits - Offset] = Diff;
	end

	while ((#(Result.digits) > 1) and ((Result.digits[1]) == 0)) do
		table.remove(Result.digits, 1);
	end

	return Result;
end

function BigInt.add(FirstValue: BigIntObject, SecondValue: BigIntObject): (BigIntObject)
	local Result: BigIntObject;

	if ((FirstValue.sign) ~= (SecondValue.sign)) then
		if BigInt.compare(BigInt.abs(FirstValue), BigInt.abs(SecondValue), '>') then
			Result = BigInt.subtract_raw(FirstValue, SecondValue);
			Result.sign = (FirstValue.sign);
		else
			Result = BigInt.subtract_raw(SecondValue, FirstValue);
			Result.sign = (SecondValue.sign);
		end
	elseif (((FirstValue.sign) == '+') and ((SecondValue.sign) == '+')) then
		Result = BigInt.add_raw(FirstValue, SecondValue);
	else
		Result = BigInt.add_raw(FirstValue, SecondValue);
		Result.sign = '-';
	end

	return Result;
end

function BigInt.subtract(FirstValue: BigIntObject, SecondValue: BigIntObject): (BigIntObject)
	local NegatedSecond: BigIntObject = SecondValue:clone();
	NegatedSecond.sign = ((SecondValue.sign) == '+') and '-' or '+';

	return BigInt.add(FirstValue, NegatedSecond);
end

function BigInt.multiply_single(FirstValue: BigIntObject, SingleDigitValue: BigIntObject): (BigIntObject)
	BigInt.check(FirstValue, nil, nil);
	BigInt.check(SingleDigitValue, nil, nil);
	assert((#(SingleDigitValue.digits) == 1), `{BigInt.unserialize(SingleDigitValue, 'string', nil)} has more than one digit`);

	local Result: BigIntObject = BigInt.new(nil);
	local Carry: number = 0;
	local MultiplierDigit: number = SingleDigitValue.digits[1] or 0;

	for Offset: number = 0, (#(FirstValue.digits) - 1) do
		local DigitA: number = FirstValue.digits[#(FirstValue.digits) - Offset] or 0;
		local Product: number = ((DigitA * MultiplierDigit) + Carry);

		if (Product >= 10) then
			Carry = math.floor(Product / 10);
			Product -= (Carry * 10);
		else
			Carry = 0;
		end

		Result.digits[#(FirstValue.digits) - Offset] = Product;
	end

	if (Carry > 0) then
		table.insert(Result.digits, 1, Carry);
	end

	return Result;
end

function BigInt.multiply(FirstValue: BigIntObject, SecondValue: BigIntObject): (BigIntObject)
	local Result: BigIntObject = BigInt.new(0);

	if ((BigInt.unserialize(FirstValue, nil, nil) == 0) or (BigInt.unserialize(SecondValue, nil, nil) == 0)) then
		return Result;
	end

	local Larger: BigIntObject = (#(FirstValue.digits) >= #(SecondValue.digits)) and FirstValue or SecondValue;
	local Smaller: BigIntObject = (Larger == FirstValue) and SecondValue or FirstValue;

	for Offset: number = 0, (#(Smaller.digits) - 1) do
		local SubProduct: BigIntObject = BigInt.multiply_single(
			Larger,
			BigInt.new(Smaller.digits[#(Smaller.digits) - Offset])
		);

		if (Offset > 0) then
			for _: number = 1, Offset do
				table.insert(SubProduct.digits, 0);
			end
		end

		Result = BigInt.add(Result, SubProduct);
	end

	Result.sign = ((Larger.sign) == (Smaller.sign)) and '+' or '-';

	return Result;
end

function BigInt.exponentiate(BaseValue: BigIntObject, PowerValue: BigIntObject): (BigIntObject)
	assert(BigInt.compare(PowerValue, BigInt.new(0), '>='), 'Negative powers are not supported');

	local Exp: BigIntObject = PowerValue:clone();

	if BigInt.compare(Exp, BigInt.new(0), '==') then
		return BigInt.new(1);
	elseif BigInt.compare(Exp, BigInt.new(1), '==') then
		return BaseValue:clone();
	end

	local Result: BigIntObject = BaseValue:clone();

	while BigInt.compare(Exp, BigInt.new(1), '>') do
		Result = BigInt.multiply(Result, BaseValue);
		Exp = BigInt.subtract(Exp, BigInt.new(1));
	end

	return Result;
end

function BigInt.divide_raw(FirstValue: BigIntObject, SecondValue: BigIntObject): (BigIntObject, BigIntObject)
	if BigInt.compare(FirstValue, SecondValue, '==') then
		return BigInt.new(1), BigInt.new(0);
	elseif BigInt.compare(FirstValue, SecondValue, '<') then
		return BigInt.new(0), FirstValue:clone();
	end

	assert(BigInt.compare(SecondValue, BigInt.new(0), '!='), 'Divide by zero error');
	assert(((FirstValue.sign) == '+'), 'First operand is not positive');
	assert(((SecondValue.sign) == '+'), 'Second operand is not positive');

	local Result: BigIntObject = BigInt.new(nil);
	local Dividend: BigIntObject = BigInt.new(nil);
	local Divisor: BigIntObject = SecondValue:clone();

	for _: number, Digit: number? in (FirstValue.digits) do
		if (Digit == nil) then continue end

		table.insert(Dividend.digits, Digit);

		if BigInt.compare(Dividend, Divisor, '<') then
			if (#(Result.digits) > 0) then
				table.insert(Result.digits, 0);
			end
		else
			local Factor: number = 0;

			while BigInt.compare(Divisor, Dividend, '<=') do
				Divisor = BigInt.add(Divisor, SecondValue);
				Factor += 1;
			end

			if (Factor == 10) then
				Result.digits[#(Result.digits)] = 1;
				table.insert(Result.digits, 0);
			else
				table.insert(Result.digits, Factor);
			end

			Dividend = BigInt.subtract(Dividend, BigInt.subtract(Divisor, SecondValue));
			Divisor = SecondValue:clone();
		end
	end

	return Result, Dividend;
end

function BigInt.divide(FirstValue: BigIntObject, SecondValue: BigIntObject): (BigIntObject, BigIntObject)
	local Result: BigIntObject, Remainder: BigIntObject = BigInt.divide_raw(
		BigInt.abs(FirstValue),
		BigInt.abs(SecondValue)
	);

	Result.sign = ((FirstValue.sign) == (SecondValue.sign)) and '+' or '-';

	return Result, Remainder;
end

function BigInt.modulus(FirstValue: BigIntObject, SecondValue: BigIntObject): (BigIntObject)
	local _: BigIntObject, Remainder: BigIntObject = BigInt.divide(FirstValue, SecondValue);
	Remainder.sign = (FirstValue.sign);

	return Remainder;
end

---> Ervum addition: bounded uniform-length random BigInt generator within [MinValue, MaxValue].
function BigInt.random(MinValue: BigIntObject, MaxValue: BigIntObject): (BigIntObject)
	assert(BigInt.compare(MinValue, MaxValue, '<='), 'MinValue must be <= MaxValue in BigInt.random');

	local Span: BigIntObject = BigInt.subtract(MaxValue, MinValue);
	local DigitCount: number = #(Span.digits);
	local RandomDigits: { [number?]: string } = { };

	for i: number = 1, DigitCount do
		RandomDigits[i] = tostring(math.random(0, 9));
	end

	local RawRandom: BigIntObject = BigInt.new(table.concat(RandomDigits, ''));
	local BoundedOffset: BigIntObject = BigInt.modulus(RawRandom, BigInt.add(Span, BigInt.new(1)));
	BoundedOffset.sign = '+';

	return BigInt.add(MinValue, BoundedOffset);
end



return BigInt;
