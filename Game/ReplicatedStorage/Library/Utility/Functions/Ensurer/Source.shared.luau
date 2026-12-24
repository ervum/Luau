--!strict

---> Hard runtime assertion, rule-validation, and higher-order argument-guard utility replacing native assert().

local Ensurer = { };



export type AssertionRule = {
	[number]: any,
};



local function MatchesType(Value: any, ExpectedType: string): (boolean)
	if (string.sub(ExpectedType, -1) == '?') then
		if (Value == nil) then
			return true;
		end

		return (typeof(Value) == string.sub(ExpectedType, 1, -2));
	end

	return (typeof(Value) == ExpectedType);
end

local function EvaluateRule(
	Value:                   any,
	ExpectedTypeOrPredicate: (any | ((any) -> (boolean))),
	Operator:                string?,
	CustomMessage:           string?
): (boolean, string)
	if (typeof(ExpectedTypeOrPredicate) == 'function') then
		local PredicateResult: boolean = ExpectedTypeOrPredicate(Value);

		return (PredicateResult == true), (CustomMessage or `Custom predicate rejected value of type <{typeof(Value)}>.`);
	end

	local ActualType: string = typeof(Value);
	local OperatorName: string = Operator or 'Type';

	if (OperatorName == 'Type') then
		local ExpectedText: string = tostring(ExpectedTypeOrPredicate);

		return MatchesType(Value, ExpectedText), (CustomMessage or `Expected type <{ExpectedText}>, got <{ActualType}>.`);
	elseif (OperatorName == 'NotType') then
		local ExpectedText: string = tostring(ExpectedTypeOrPredicate);

		return (not MatchesType(Value, ExpectedText)), (CustomMessage or `Did not expect type <{ExpectedText}>.`);
	elseif (OperatorName == 'IsA') then
		local ClassName: string = tostring(ExpectedTypeOrPredicate);

		if (string.sub(ClassName, -1) == '?') then
			if (Value == nil) then
				return true, '';
			end

			ClassName = string.sub(ClassName, 1, -2);
		end

		local IsMatch: boolean = (ActualType == 'Instance') and (Value :: Instance):IsA(ClassName);

		return IsMatch, (CustomMessage or `Expected Instance:IsA('{ClassName}'), got <{ActualType}>.`);
	elseif (OperatorName == '==') then
		return (Value == ExpectedTypeOrPredicate), (CustomMessage or `Expected {tostring(Value)} == {tostring(ExpectedTypeOrPredicate)}.`);
	elseif (OperatorName == '~=') then
		return (Value ~= ExpectedTypeOrPredicate), (CustomMessage or `Expected {tostring(Value)} ~= {tostring(ExpectedTypeOrPredicate)}.`);
	elseif (OperatorName == '>') then
		return (Value > ExpectedTypeOrPredicate), (CustomMessage or `Expected {tostring(Value)} > {tostring(ExpectedTypeOrPredicate)}.`);
	elseif (OperatorName == '<') then
		return (Value < ExpectedTypeOrPredicate), (CustomMessage or `Expected {tostring(Value)} < {tostring(ExpectedTypeOrPredicate)}.`);
	elseif (OperatorName == '>=') then
		return (Value >= ExpectedTypeOrPredicate), (CustomMessage or `Expected {tostring(Value)} >= {tostring(ExpectedTypeOrPredicate)}.`);
	elseif (OperatorName == '<=') then
		return (Value <= ExpectedTypeOrPredicate), (CustomMessage or `Expected {tostring(Value)} <= {tostring(ExpectedTypeOrPredicate)}.`);
	end

	error(`[Ensurer] Unsupported operator <{OperatorName}>.`, 3);
end



function Ensurer.Assert(Condition: any, FailureMessage: string?): ()
	if not Condition then
		error(`[Ensurer] {FailureMessage or 'Assertion failed.'}`, 2);
	end
end

function Ensurer.Rules(Rules: { AssertionRule }): ()
	for _: number, Rule in Rules do
		local Passed: boolean, FailureMessage: string = EvaluateRule(Rule[1], Rule[2], Rule[3], Rule[4]);

		if not Passed then
			error(`[Ensurer] {FailureMessage}`, 2);
		end
	end
end

function Ensurer.Guard(
	RulesFactory: (( ... any) -> ({ AssertionRule })),
	TargetMethod: (( ... any) -> ( ... any))
): (( ... any) -> ( ... any))
	Ensurer.Rules({
		{ RulesFactory, 'function' },
		{ TargetMethod, 'function' },
	});

	return function( ...: any): ( ... any)
		Ensurer.Rules(RulesFactory( ... ));

		return TargetMethod( ... );
	end :: (( ... any) -> ( ... any));
end



setmetatable(Ensurer, {
	__call = function(_TargetTable: any, FirstArgument: any, SecondArgument: string?): ()
		if (typeof(FirstArgument) == 'table') and (SecondArgument == nil) then
			Ensurer.Rules(FirstArgument);
		else
			Ensurer.Assert(FirstArgument, SecondArgument);
		end
	end,
});



return Ensurer;