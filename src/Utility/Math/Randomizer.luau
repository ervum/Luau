--!strict

export type SeededRandomizer = {
	NextNumber:  ((self: SeededRandomizer, Min: number?, Max: number?) -> (number)),
	NextInteger: ((self: SeededRandomizer, Min: number, Max: number) -> (number)),
	NextBoolean: ((self: SeededRandomizer) -> (boolean)),
	Pick:        ((self: SeededRandomizer, Items: { [number?]: any }) -> (any)),
};

export type RandomizerModule = typeof(math) & {
	randomf:      ((Min: number?, Max: number?) -> (number)),
	randomb:      (() -> (boolean)),
	CreateSeeded: ((Seed: number?) -> (SeededRandomizer)),
};



local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);

local SeededClass: { [string?]: any } = { };
SeededClass.__index = SeededClass;

local math: RandomizerModule = table.clone(math) :: any;



local function GetRandomFloat(Min: number, Max: number): (number)
	return (Min + (math.random() * (Max - Min)));
end

local function GetRandomBoolean(): (boolean)
	return (math.random(1, 2) == 1);
end

local function RandomFloat(Min: number?, Max: number?): (number)
	local ResolvedMin: number = Min or 0.0;
	local ResolvedMax: number = Max or (Min and (ResolvedMin + 1.0) or 1.0);

	if (Max and not Min) then
		ResolvedMin = (Max - 1.0);
		ResolvedMax = Max;
	end

	return Blunder(GetRandomFloat, { ResolvedMin, ResolvedMax });
end

local function RandomBoolean(): (boolean)
	return Blunder(GetRandomBoolean, { });
end



function SeededClass.new(Seed: number?): (SeededRandomizer)
	local InstanceObject: { [string?]: any } = {
		_Generator = Seed and Random.new(Seed) or Random.new(),
	};

	setmetatable(InstanceObject, SeededClass);

	return (InstanceObject :: any) :: SeededRandomizer;
end

function SeededClass:NextNumber(Min: number?, Max: number?): (number)
	local ResolvedMin: number = Min or 0.0;
	local ResolvedMax: number = Max or (Min and (ResolvedMin + 1.0) or 1.0);

	if (Max and not Min) then
		ResolvedMin = (Max - 1.0);
		ResolvedMax = Max;
	end

	return (self._Generator :: Random):NextNumber(ResolvedMin, ResolvedMax);
end

function SeededClass:NextInteger(Min: number, Max: number): (number)
	return (self._Generator :: Random):NextInteger(Min, Max);
end

function SeededClass:NextBoolean(): (boolean)
	return ((self._Generator :: Random):NextInteger(1, 2) == 1);
end

function SeededClass:Pick(Items: { [number?]: any }): (any)
	local Count: number = #Items;

	if (Count == 0) then
		return nil;
	end

	return (Items[(self._Generator :: Random):NextInteger(1, Count)]);
end



math.randomf      = RandomFloat;
math.randomb      = RandomBoolean;
math.CreateSeeded = SeededClass.new;



return math;
