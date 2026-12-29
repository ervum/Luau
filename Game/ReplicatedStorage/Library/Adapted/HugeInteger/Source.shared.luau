--!strict

---> Adapted from bigint.lua by empyreuma (https://github.com/empyreuma/bigint.lua) with human-readable suffix contribution by 123eee555.
---> Modified by Ervum: added .random() range generator, checkForErrors() validation fixes, decoupled _G.Fetch dependency, and strict Luau typing.

---> Arbitrary-precision integer arithmetic with normalized digits, exponentiation by squaring, and human-readable scaling.

local HugeInteger = { };



export type HugeIntegerObject = {
	Sign:   string,
	Digits: { number },
	Clone:  ((self: HugeIntegerObject) -> (HugeIntegerObject)),
};



local RS = game:GetService('ReplicatedStorage');
local Library = require(RS.Library);

local NamedPowers = Library.Module.NumberNames;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Mathematics = Library.Module.Mathematics;


local StrictChecksEnabled: boolean = false;



local function Normalize(BigValue: HugeIntegerObject): (HugeIntegerObject)
	local Digits = BigValue.Digits;

	if (#Digits == 0) then
		Digits[1] = 0;
		BigValue.Sign = '+';

		return BigValue;
	end

	local FirstNonZero: number = 1;
	local TotalDigits: number = #Digits;

	while (FirstNonZero < TotalDigits) and (Digits[FirstNonZero] == 0) do
		FirstNonZero += 1;
	end

	if (FirstNonZero > 1) then
		local Trimmed: { number } = table.create((TotalDigits - FirstNonZero) + 1);

		for Index: number = FirstNonZero, TotalDigits do
			table.insert(Trimmed, Digits[Index]);
		end

		BigValue.Digits = Trimmed;
	end

	if (#BigValue.Digits == 1) and (BigValue.Digits[1] == 0) then
		BigValue.Sign = '+';
	end

	return BigValue;
end

local function IsZero(BigValue: HugeIntegerObject): (boolean)
	return (#BigValue.Digits == 1) and (BigValue.Digits[1] == 0);
end

local function CreateUnchecked(Sign: string, Digits: { number }): (HugeIntegerObject)
	local InstanceObject = {
		Sign   = Sign,
		Digits = Digits,
	};

	function InstanceObject:Clone(): (HugeIntegerObject)
		return CreateUnchecked(self.Sign, table.clone(self.Digits));
	end

	setmetatable(InstanceObject, {
		__add = function(Left: any, Right: any): (HugeIntegerObject)
			return HugeInteger.Add(Left, Right);
		end,
		__unm = function(): (HugeIntegerObject)
			local Negated = InstanceObject:Clone();

			if not IsZero(Negated) then
				Negated.Sign = (Negated.Sign == '+') and '-' or '+';
			end

			return Negated;
		end,
		__sub = function(Left: any, Right: any): (HugeIntegerObject)
			return HugeInteger.Subtract(Left, Right);
		end,
		__mul = function(Left: any, Right: any): (HugeIntegerObject)
			return HugeInteger.Multiply(Left, Right);
		end,
		__div = function(Left: any, Right: any): (HugeIntegerObject)
			local Quotient = HugeInteger.Divide(Left, Right);

			return Quotient;
		end,
		__mod = function(Left: any, Right: any): (HugeIntegerObject)
			return HugeInteger.Modulus(Left, Right);
		end,
		__pow = function(Left: any, Right: any): (HugeIntegerObject)
			return HugeInteger.Exponentiate(Left, Right);
		end,
		__eq = function(Left: any, Right: any): (boolean)
			return HugeInteger.Compare(Left, Right, '==');
		end,
		__lt = function(Left: any, Right: any): (boolean)
			return HugeInteger.Compare(Left, Right, '<');
		end,
		__le = function(Left: any, Right: any): (boolean)
			return HugeInteger.Compare(Left, Right, '<=');
		end,
		__tostring = function(): (string)
			return HugeInteger.Unserialize(InstanceObject, 'string', nil);
		end,
	});

	return (InstanceObject :: any) :: HugeIntegerObject;
end



function HugeInteger.New(InitialValue: (number | string | HugeIntegerObject)?): (HugeIntegerObject)
	if (typeof(InitialValue) == 'table') and ((InitialValue :: any).Digits ~= nil) then
		return Normalize((InitialValue :: HugeIntegerObject):Clone());
	end

	local Sign: string = '+';
	local Digits: { number } = { };

	if (InitialValue ~= nil) then
		local RawText: string = tostring(InitialValue);

		if (string.sub(RawText, 1, 1) == '-') then
			Sign = '-';
		end

		for DigitChar: string in string.gmatch(RawText, '[0-9]') do
			local ParsedDigit: number? = tonumber(DigitChar);

			if ParsedDigit then
				table.insert(Digits, ParsedDigit);
			end
		end
	end

	return Normalize(CreateUnchecked(Sign, Digits));
end

function HugeInteger.Check(BigValue: HugeIntegerObject, ForceCheck: boolean?, ProtectCall: boolean?): (boolean)
	if not StrictChecksEnabled and not ForceCheck then
		return true;
	end

	local function Validate(): ()
		Ensurer.Assert((#BigValue.Digits > 0), 'HugeInteger is empty.');
		Ensurer.Assert((BigValue.Sign == '+') or (BigValue.Sign == '-'), 'HugeInteger has invalid sign.');

		for _: number, Digit: number in BigValue.Digits do
			Ensurer.Assert((type(Digit) == 'number') and (Digit >= 0) and (Digit < 10) and (Digit == math.floor(Digit)), `Invalid HugeInteger digit: {tostring(Digit)}.`);
		end
	end

	if (ProtectCall == true) then
		local Success: boolean = Blunderer.Try(Validate);

		return Success;
	end

	Validate();

	return true;
end

function HugeInteger.Abs(BigValue: HugeIntegerObject): (HugeIntegerObject)
	HugeInteger.Check(BigValue, nil, nil);

	local Result = BigValue:Clone();
	Result.Sign = '+';

	return Result;
end

function HugeInteger.Unserialize(BigValue: HugeIntegerObject, OutputType: string?, Precision: number?): (any)
	HugeInteger.Check(BigValue, nil, nil);

	local SignPrefix: string = (BigValue.Sign == '-') and '-' or '';

	if (OutputType == nil) or (OutputType == 'number') or (OutputType == 'n') or (OutputType == 'string') or (OutputType == 's') then
		local Buffer: { string } = table.create(#BigValue.Digits + 1);

		if (SignPrefix ~= '') then
			table.insert(Buffer, SignPrefix);
		end

		for _: number, Digit: number in BigValue.Digits do
			table.insert(Buffer, tostring(math.floor(Digit)));
		end

		local Joined: string = table.concat(Buffer);

		if (OutputType == nil) or (OutputType == 'number') or (OutputType == 'n') then
			return tonumber(Joined);
		end

		return Joined;
	end

	local ResolvedPrecision: number = Precision or 3;
	Ensurer.Assert((ResolvedPrecision > 0) and (math.floor(ResolvedPrecision) == ResolvedPrecision), 'Precision must be a positive integer.');

	local MantissaParts: { string } = { SignPrefix, tostring(BigValue.Digits[1] or 0) };

	if (ResolvedPrecision > 1) then
		table.insert(MantissaParts, '.');

		for Index: number = 1, (ResolvedPrecision - 1) do
			table.insert(MantissaParts, tostring(BigValue.Digits[Index + 1] or 0));
		end
	end

	local Mantissa: string = table.concat(MantissaParts);
	local Exponent: number = (#BigValue.Digits - 1);

	if (OutputType == 'human-readable') or (OutputType == 'human') or (OutputType == 'h') then
		local ScaleName: string? = nil;
		local Walkback: number = 0;

		for PowerIndex: number = Exponent, (Exponent - 3), -1 do
			local FoundName: string? = NamedPowers[PowerIndex];

			if FoundName then
				if (Walkback == 1) then
					ScaleName = `ten {FoundName}`;
				elseif (Walkback == 2) then
					ScaleName = `hundred {FoundName}`;
				else
					ScaleName = FoundName;
				end

				break;
			end

			Walkback += 1;
		end

		return ScaleName and `{Mantissa} {ScaleName}` or `{Mantissa}*10^{Exponent}`;
	end

	return `{Mantissa}*10^{Exponent}`;
end

function HugeInteger.Compare(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject, Operator: string): (boolean)
	HugeInteger.Check(FirstValue, nil, nil);
	HugeInteger.Check(SecondValue, nil, nil);

	local IsGreater: boolean = false;
	local IsEqual: boolean = false;

	if (FirstValue.Sign == '-') and (SecondValue.Sign == '+') then
		IsGreater = false;
	elseif (#FirstValue.Digits > #SecondValue.Digits) or ((FirstValue.Sign == '+') and (SecondValue.Sign == '-')) then
		IsGreater = true;
	elseif (#FirstValue.Digits == #SecondValue.Digits) then
		IsEqual = true;

		for DigitIdx: number = 1, #FirstValue.Digits do
			local DigitA: number = FirstValue.Digits[DigitIdx] or 0;
			local DigitB: number = SecondValue.Digits[DigitIdx] or 0;

			if (DigitA > DigitB) then
				IsGreater = true;
				IsEqual = false;

				break;
			elseif (DigitB > DigitA) then
				IsEqual = false;

				break;
			end
		end
	end

	if not IsEqual and (FirstValue.Sign == '-') and (SecondValue.Sign == '-') then
		IsGreater = not IsGreater;
	end

	if (Operator == '<') or (Operator == 'lt') then
		return (not IsGreater) and (not IsEqual);
	elseif (Operator == '>') or (Operator == 'gt') then
		return IsGreater and (not IsEqual);
	elseif (Operator == '==') or (Operator == 'eq') then
		return IsEqual;
	elseif (Operator == '>=') or (Operator == 'ge') then
		return IsEqual or IsGreater;
	elseif (Operator == '<=') or (Operator == 'le') then
		return IsEqual or (not IsGreater);
	elseif (Operator == '~=') or (Operator == '!=') or (Operator == 'ne') then
		return not IsEqual;
	end

	return false;
end

function HugeInteger.AddRaw(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject): (HugeIntegerObject)
	HugeInteger.Check(FirstValue, nil, nil);
	HugeInteger.Check(SecondValue, nil, nil);

	local MaxDigits: number = math.max(#FirstValue.Digits, #SecondValue.Digits);
	local ResultDigits: { number } = table.create(MaxDigits);
	local Carry: number = 0;

	for Offset: number = 0, (MaxDigits - 1) do
		local DigitA: number = FirstValue.Digits[#FirstValue.Digits - Offset] or 0;
		local DigitB: number = SecondValue.Digits[#SecondValue.Digits - Offset] or 0;
		local Sum: number = (DigitA + DigitB + Carry);

		if (Sum >= 10) then
			Carry = 1;
			Sum -= 10;
		else
			Carry = 0;
		end

		ResultDigits[MaxDigits - Offset] = Sum;
	end

	if (Carry == 1) then
		table.insert(ResultDigits, 1, 1);
	end

	return Normalize(CreateUnchecked('+', ResultDigits));
end

function HugeInteger.SubtractRaw(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject): (HugeIntegerObject)
	Ensurer.Assert(
		HugeInteger.Compare(HugeInteger.Abs(FirstValue), HugeInteger.Abs(SecondValue), '>='),
		`{HugeInteger.Unserialize(FirstValue, 'string', nil)} is less than {HugeInteger.Unserialize(SecondValue, 'string', nil)}.`
	);

	local MaxDigits: number = #FirstValue.Digits;
	local ResultDigits: { number } = table.create(MaxDigits);
	local Borrow: number = 0;

	for Offset: number = 0, (MaxDigits - 1) do
		local DigitA: number = FirstValue.Digits[#FirstValue.Digits - Offset] or 0;
		local DigitB: number = SecondValue.Digits[#SecondValue.Digits - Offset] or 0;
		local Diff: number = (DigitA - DigitB - Borrow);

		if (Diff < 0) then
			Borrow = 1;
			Diff += 10;
		else
			Borrow = 0;
		end

		ResultDigits[MaxDigits - Offset] = Diff;
	end

	return Normalize(CreateUnchecked(FirstValue.Sign, ResultDigits));
end

function HugeInteger.Add(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject): (HugeIntegerObject)
	local Result: HugeIntegerObject;

	if (FirstValue.Sign ~= SecondValue.Sign) then
		if HugeInteger.Compare(HugeInteger.Abs(FirstValue), HugeInteger.Abs(SecondValue), '>') then
			Result = HugeInteger.SubtractRaw(FirstValue, SecondValue);
			Result.Sign = FirstValue.Sign;
		else
			Result = HugeInteger.SubtractRaw(SecondValue, FirstValue);
			Result.Sign = SecondValue.Sign;
		end
	elseif (FirstValue.Sign == '+') and (SecondValue.Sign == '+') then
		Result = HugeInteger.AddRaw(FirstValue, SecondValue);
	else
		Result = HugeInteger.AddRaw(FirstValue, SecondValue);
		Result.Sign = '-';
	end

	return Normalize(Result);
end

function HugeInteger.Subtract(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject): (HugeIntegerObject)
	local NegatedSecond = SecondValue:Clone();

	if not IsZero(NegatedSecond) then
		NegatedSecond.Sign = (SecondValue.Sign == '+') and '-' or '+';
	end

	return HugeInteger.Add(FirstValue, NegatedSecond);
end

function HugeInteger.MultiplySingle(FirstValue: HugeIntegerObject, SingleDigitValue: HugeIntegerObject): (HugeIntegerObject)
	HugeInteger.Check(FirstValue, nil, nil);
	HugeInteger.Check(SingleDigitValue, nil, nil);
	Ensurer.Assert((#SingleDigitValue.Digits == 1), `{HugeInteger.Unserialize(SingleDigitValue, 'string', nil)} has more than one digit.`);

	local MultiplierDigit: number = SingleDigitValue.Digits[1] or 0;

	if (MultiplierDigit == 0) or IsZero(FirstValue) then
		return HugeInteger.New(0);
	end

	local DigitCount: number = #FirstValue.Digits;
	local ResultDigits: { number } = table.create(DigitCount);
	local Carry: number = 0;

	for Offset: number = 0, (DigitCount - 1) do
		local DigitA: number = FirstValue.Digits[DigitCount - Offset] or 0;
		local Product: number = ((DigitA * MultiplierDigit) + Carry);

		if (Product >= 10) then
			Carry = (Product // 10);
			Product -= (Carry * 10);
		else
			Carry = 0;
		end

		ResultDigits[DigitCount - Offset] = Product;
	end

	if (Carry > 0) then
		table.insert(ResultDigits, 1, Carry);
	end

	return Normalize(CreateUnchecked('+', ResultDigits));
end

function HugeInteger.Multiply(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject): (HugeIntegerObject)
	if IsZero(FirstValue) or IsZero(SecondValue) then
		return HugeInteger.New(0);
	end

	local Larger = (#FirstValue.Digits >= #SecondValue.Digits) and FirstValue or SecondValue;
	local Smaller = (Larger == FirstValue) and SecondValue or FirstValue;
	local Result = HugeInteger.New(0);

	for Offset: number = 0, (#Smaller.Digits - 1) do
		local SubProduct = HugeInteger.MultiplySingle(
			Larger,
			HugeInteger.New(Smaller.Digits[#Smaller.Digits - Offset])
		);

		if (Offset > 0) and not IsZero(SubProduct) then
			for _: number = 1, Offset do
				table.insert(SubProduct.Digits, 0);
			end
		end

		Result = HugeInteger.Add(Result, SubProduct);
	end

	Result.Sign = (Larger.Sign == Smaller.Sign) and '+' or '-';

	return Normalize(Result);
end

function HugeInteger.DivideRaw(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject): (HugeIntegerObject, HugeIntegerObject)
	Ensurer.Assert(not IsZero(SecondValue), 'Divide by zero error.');
	Ensurer.Assert((FirstValue.Sign == '+'), 'First operand is not positive.');
	Ensurer.Assert((SecondValue.Sign == '+'), 'Second operand is not positive.');

	if HugeInteger.Compare(FirstValue, SecondValue, '==') then
		return HugeInteger.New(1), HugeInteger.New(0);
	elseif HugeInteger.Compare(FirstValue, SecondValue, '<') then
		return HugeInteger.New(0), FirstValue:Clone();
	end

	local ResultDigits: { number } = { };
	local Dividend = HugeInteger.New(0);

	for _: number, Digit: number in FirstValue.Digits do
		if IsZero(Dividend) then
			Dividend.Digits[1] = Digit;
		else
			table.insert(Dividend.Digits, Digit);
		end

		if HugeInteger.Compare(Dividend, SecondValue, '<') then
			if (#ResultDigits > 0) then
				table.insert(ResultDigits, 0);
			end
		else
			local Factor: number = 0;
			local RunningMultiple = SecondValue:Clone();

			while HugeInteger.Compare(RunningMultiple, Dividend, '<=') do
				RunningMultiple = HugeInteger.Add(RunningMultiple, SecondValue);
				Factor += 1;
			end

			table.insert(ResultDigits, Factor);

			local Subtracted = HugeInteger.Subtract(RunningMultiple, SecondValue);
			Dividend = HugeInteger.Subtract(Dividend, Subtracted);
		end
	end

	return Normalize(CreateUnchecked('+', ResultDigits)), Normalize(Dividend);
end

function HugeInteger.Divide(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject): (HugeIntegerObject, HugeIntegerObject)
	local Quotient, Remainder = HugeInteger.DivideRaw(
		HugeInteger.Abs(FirstValue),
		HugeInteger.Abs(SecondValue)
	);

	Quotient.Sign = (FirstValue.Sign == SecondValue.Sign) and '+' or '-';

	return Normalize(Quotient), Normalize(Remainder);
end

function HugeInteger.Modulus(FirstValue: HugeIntegerObject, SecondValue: HugeIntegerObject): (HugeIntegerObject)
	local _, Remainder = HugeInteger.Divide(FirstValue, SecondValue);
	Remainder.Sign = FirstValue.Sign;

	return Normalize(Remainder);
end

function HugeInteger.Exponentiate(BaseValue: HugeIntegerObject, PowerValue: HugeIntegerObject): (HugeIntegerObject)
	Ensurer.Assert(HugeInteger.Compare(PowerValue, HugeInteger.New(0), '>='), 'Negative powers are not supported.');

	local Zero = HugeInteger.New(0);
	local One = HugeInteger.New(1);
	local Two = HugeInteger.New(2);

	if HugeInteger.Compare(PowerValue, Zero, '==') then
		return One;
	elseif HugeInteger.Compare(PowerValue, One, '==') then
		return BaseValue:Clone();
	end

	local Result = One;
	local Base = BaseValue:Clone();
	local Exp = PowerValue:Clone();

	while HugeInteger.Compare(Exp, Zero, '>') do
		local LastDigit: number = Exp.Digits[#Exp.Digits] or 0;

		if ((LastDigit % 2) == 1) then
			Result = HugeInteger.Multiply(Result, Base);
		end

		Exp = HugeInteger.Divide(Exp, Two);

		if HugeInteger.Compare(Exp, Zero, '>') then
			Base = HugeInteger.Multiply(Base, Base);
		end
	end

	return Result;
end

function HugeInteger.Random(MinValue: HugeIntegerObject, MaxValue: HugeIntegerObject): (HugeIntegerObject)
	Ensurer.Assert(HugeInteger.Compare(MinValue, MaxValue, '<='), 'MinValue must be <= MaxValue in HugeInteger.Random.');

	local Span = HugeInteger.Subtract(MaxValue, MinValue);

	if IsZero(Span) then
		return MinValue:Clone();
	end

	local DigitCount: number = #Span.Digits;
	local RandomDigits: { string } = table.create(DigitCount);

	for Index: number = 1, DigitCount do
		RandomDigits[Index] = tostring(Mathematics.RandomInteger(0, 9));
	end

	local RawRandom = HugeInteger.New(table.concat(RandomDigits));
	local BoundedOffset = HugeInteger.Modulus(RawRandom, HugeInteger.Add(Span, HugeInteger.New(1)));
	BoundedOffset.Sign = '+';

	return HugeInteger.Add(MinValue, Normalize(BoundedOffset));
end

HugeInteger.Raw = table.freeze({
	Add      = HugeInteger.AddRaw,
	Subtract = HugeInteger.SubtractRaw,
	Divide   = HugeInteger.DivideRaw,
});



return HugeInteger;