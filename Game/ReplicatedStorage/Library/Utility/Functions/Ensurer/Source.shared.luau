--!strict

---> Hard runtime assertion, rule-validation, and higher-order argument-guard utility replacing native assert().

local Ensurer = { };



export type AssertionRule = {
	[number]: any,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;

local AssertCheckCount: number = 0;
local AssertFailureCount: number = 0;
local RulesCheckCount: number = 0;
local RulesFailureCount: number = 0;



local function MatchesType(Value: any, ExpectedType: string): (boolean)
	if (string.sub(ExpectedType, -1) == '?') then
		if (Value == nil) then
			return true;
		end

		ExpectedType = string.sub(ExpectedType, 1, -2);
	end

	if (ExpectedType == 'callable') then
		return Nester.IsCallable(Value);
	end

	if (ExpectedType == 'function') then
		return (typeof(Value) == 'function') or Nester.Is(Value);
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



local function AssertRaw(Condition: any, FailureMessage: string?): ()
	assert(Condition, FailureMessage or 'Assertion failed.');
end

local function RulesRaw(Rules: { AssertionRule }): ()
	for _: number, Rule in Rules do
		local Passed: boolean, FailureMessage: string = EvaluateRule(Rule[1], Rule[2], Rule[3], Rule[4]);

		if not Passed then
			error(FailureMessage, 2);
		end
	end
end

Ensurer.Assert = Nester.Wrap(
	function(Condition: any, FailureMessage: string?): ()
		AssertCheckCount += 1;

		if not Condition then
			AssertFailureCount += 1;
			error(`[Ensurer] {FailureMessage or 'Assertion failed.'}`, 2);
		end
	end,
	{
		ResetCounters = function(): ()
			AssertCheckCount = 0;
			AssertFailureCount = 0;
		end,
	},
	{
		CheckCount = function(): (number)
			return AssertCheckCount;
		end,
		FailureCount = function(): (number)
			return AssertFailureCount;
		end,
	}
);

Ensurer.Rules = Nester.Wrap(
	function(Rules: { AssertionRule }): ()
		RulesCheckCount += 1;

		for _: number, Rule in Rules do
			local Passed: boolean, FailureMessage: string = EvaluateRule(Rule[1], Rule[2], Rule[3], Rule[4]);

			if not Passed then
				RulesFailureCount += 1;
				error(`[Ensurer] {FailureMessage}`, 2);
			end
		end
	end,
	{
		ResetCounters = function(): ()
			RulesCheckCount = 0;
			RulesFailureCount = 0;
		end,
	},
	{
		CheckCount = function(): (number)
			return RulesCheckCount;
		end,
		FailureCount = function(): (number)
			return RulesFailureCount;
		end,
	}
);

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

Ensurer.Raw = table.freeze({
	Assert = AssertRaw,
	Rules  = RulesRaw,
});



setmetatable(Ensurer, {
	__call = function(_TargetTable: any, FirstArgument: any, SecondArgument: string?): ()
		if (typeof(FirstArgument) == 'table') and (SecondArgument == nil) then
			Ensurer.Rules(FirstArgument);
		else
			Ensurer.Assert(FirstArgument, SecondArgument);
		end
	end,
});

Nester.AttachModuleProperties(Ensurer, {
	TotalChecks = function(): (number)
		return (AssertCheckCount + RulesCheckCount);
	end,
	TotalFailures = function(): (number)
		return (AssertFailureCount + RulesFailureCount);
	end,
});



Registry.Register('Ensurer', {
	Query = function(): ({ [string]: number })
		return {
			AssertChecks   = AssertCheckCount,
			AssertFailures = AssertFailureCount,
			RulesChecks    = RulesCheckCount,
			RulesFailures  = RulesFailureCount,
			TotalChecks    = (AssertCheckCount + RulesCheckCount),
			TotalFailures  = (AssertFailureCount + RulesFailureCount),
		};
	end,
	Members = {
		ResetCounters = function(): ()
			AssertCheckCount = 0;
			AssertFailureCount = 0;
			RulesCheckCount = 0;
			RulesFailureCount = 0;
		end,
	},
	Properties = {
		TotalChecks = function(): (number)
			return (AssertCheckCount + RulesCheckCount);
		end,
		TotalFailures = function(): (number)
			return (AssertFailureCount + RulesFailureCount);
		end,
	},
});



return Ensurer;