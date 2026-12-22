--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local Blunder = require((script.Parent :: Instance):FindFirstChild('Blunderer') :: ModuleScript);



export type AssertionRule = {
	[number?]: any,
};



local function AssertCondition(ConditionResult: boolean, FailureMessage: string): ()
	if not ConditionResult then
		error(`[Luau-Systems Ensurer] {FailureMessage}`, 3);
	end
end

local function EvaluateRule(Value: any, ExpectedTypeOrPredicate: (string | ((any) -> (boolean))), Operator: string?): (boolean, string)
	if (typeof(ExpectedTypeOrPredicate) == 'function') then
		local PredicateResult: boolean = ExpectedTypeOrPredicate(Value);

		return (PredicateResult == true), `Custom predicate rejected value of type <{typeof(Value)}>.`;
	end

	local ActualType: string = typeof(Value);
	local Op: string = Operator or '==';
	local Message: string = `Expected {Op} <{ExpectedTypeOrPredicate}>, got <{ActualType}>.`;

	if (Op == '==') then
		return (ActualType == ExpectedTypeOrPredicate), Message;
	elseif (Op == '~=') then
		return (ActualType ~= ExpectedTypeOrPredicate), Message;
	elseif (Op == 'IsA') then
		local IsInstanceMatch: boolean = ((ActualType == 'Instance') and (Value :: Instance):IsA(ExpectedTypeOrPredicate));

		return IsInstanceMatch, `Expected Instance:IsA('{ExpectedTypeOrPredicate}'), got <{ActualType}>.`;
	elseif (Op == '>') then
		return (Value > ExpectedTypeOrPredicate), `Comparison failed: {tostring(Value)} > {tostring(ExpectedTypeOrPredicate)}.`;
	elseif (Op == '<') then
		return (Value < ExpectedTypeOrPredicate), `Comparison failed: {tostring(Value)} < {tostring(ExpectedTypeOrPredicate)}.`;
	elseif (Op == '>=') then
		return (Value >= ExpectedTypeOrPredicate), `Comparison failed: {tostring(Value)} >= {tostring(ExpectedTypeOrPredicate)}.`;
	elseif (Op == '<=') then
		return (Value <= ExpectedTypeOrPredicate), `Comparison failed: {tostring(Value)} <= {tostring(ExpectedTypeOrPredicate)}.`;
	end

	error(`[Luau-Systems Ensurer] Unsupported operator <{tostring(Op)}>!`);
end

local function EnsureAll(Rules: { [number?]: AssertionRule }): ()
	for _: number, Rule: AssertionRule? in Rules do
		if not Rule then continue end

		local Passed: boolean, FailureMessage: string = EvaluateRule(Rule[1], Rule[2], Rule[3]);

		AssertCondition(Passed, FailureMessage);
	end
end



return function(Rules: { [number?]: AssertionRule }): ()
	Blunder(EnsureAll, { Rules });
end
