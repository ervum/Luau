--!strict

---> Fixed gacha summon engine with per-player rate limiting, integer bounds validation, zero-denominator protection, and seeded/Randomizer support.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local MathFolder: Instance = UtilityFolder:FindFirstChild('Math') :: Instance;
local InstancesFolder: Instance = UtilityFolder:FindFirstChild('Instances') :: Instance;

local Randomizer = require(MathFolder:FindFirstChild('Randomizer') :: ModuleScript);
local Debouncer = require(InstancesFolder:FindFirstChild('Debouncer') :: ModuleScript);

export type GachaEntry = {
	Name:   string,
	Chance: number,
	[string?]: any,
};

export type SummonResultItem = {
	RarityIndex:    number,
	RarityName:     string,
	AccessoryIndex: number,
	AccessoryName:  string,
};

export type SummonServiceObject = {
	RollFromPool: ((self: SummonServiceObject, GachaList: { [number?]: GachaEntry }, LuckValue: number?) -> (number)),
	ProcessSummon: ((self: SummonServiceObject, RequestingPlayer: Player, AmountSummoned: number, MaximumAllowed: number, LuckValue: number) -> (boolean, { [number?]: SummonResultItem }?, string?)),
};

local SummonService: { [string?]: any } = { };
SummonService.__index = SummonService;



local function SelectIndexByWeight(Weights: { [number?]: number }, RollValue: number): (number)
	local Cumulative: number = 0.0;

	for Index: number, Weight: number in Weights do
		Cumulative += Weight;

		if (RollValue <= Cumulative) then
			return Index;
		end
	end

	return math.max(1, #Weights);
end



function SummonService.new(
	Rarities:       { [number?]: GachaEntry },
	Accessories:    { [number?]: GachaEntry },
	CooldownSeconds: number?
): (SummonServiceObject)
	local InstanceObject: { [string?]: any } = {
		_Rarities    = Rarities,
		_Accessories = Accessories,
		_Debounce    = Debouncer.new(),
		_Cooldown    = CooldownSeconds or 2.0,
	};

	setmetatable(InstanceObject, SummonService);

	return (InstanceObject :: any) :: SummonServiceObject;
end

function SummonService:RollFromPool(GachaList: { [number?]: GachaEntry }, LuckValue: number?): (number)
	local PoolCount: number = #GachaList;

	if (PoolCount == 0) then
		error('[Luau-Systems SummonService] Cannot roll from an empty gacha pool.');
	end

	local WorkingChances: { [number?]: number } = table.create(PoolCount);
	local InitialTotalWeight: number = 0.0;

	for i: number = 1, PoolCount do
		local Entry: GachaEntry = (GachaList[i] :: GachaEntry);
		local Chance: number = math.max(0.0, (Entry.Chance));

		WorkingChances[i] = Chance;
		InitialTotalWeight += Chance;
	end

	local LuckIterations: number = math.max(0, math.floor(LuckValue or 0));

	for _: number = 1, LuckIterations do
		local HighTierCount: number = 0;
		local LowTierIndices: { [number?]: number } = { };
		local CommonIndex: number? = nil;

		for i: number = 1, PoolCount do
			local Chance: number = WorkingChances[i];

			if (Chance >= 1.0) then
				HighTierCount += 1;

				if (not CommonIndex and (i < PoolCount)) then
					CommonIndex = i;
				end
			else
				table.insert(LowTierIndices, i);
			end
		end

		local RareCount: number = #LowTierIndices;

		if ((RareCount == 0) or (not CommonIndex) or (HighTierCount <= 1)) then break end

		local DonorChance: number = WorkingChances[CommonIndex];
		local BoostPool: number = (DonorChance > 9.0) and 4.5 or (DonorChance * 0.25);

		if (BoostPool > 0.0) then
			WorkingChances[CommonIndex] = math.max(1.0, (DonorChance - BoostPool));
			local PerRareShare: number = (BoostPool / RareCount);

			for _: number, RareIdx: number? in LowTierIndices do
				if RareIdx then
					WorkingChances[RareIdx] += PerRareShare;
				end
			end
		end
	end

	local CurrentTotalWeight: number = 0.0;

	for i: number = 1, PoolCount do
		CurrentTotalWeight += WorkingChances[i];
	end

	local NormalizedScale: number = (CurrentTotalWeight > 0.0) and (InitialTotalWeight / CurrentTotalWeight) or 1.0;

	for i: number = 1, PoolCount do
		WorkingChances[i] *= NormalizedScale;
	end

	local TargetRoll: number = Randomizer.randomf(0.0, math.max(InitialTotalWeight, 0.0001));

	return SelectIndexByWeight(WorkingChances, TargetRoll);
end

function SummonService:ProcessSummon(
	RequestingPlayer: Player,
	AmountSummoned:   number,
	MaximumAllowed:   number,
	LuckValue:        number
): (boolean, { [number?]: SummonResultItem }?, string?)
	local DebounceKey: string = `Summon_{RequestingPlayer.UserId}`;

	if (self._Debounce):Check(DebounceKey, self._Cooldown) then
		return false, nil, 'RateLimited';
	end

	if ((typeof(AmountSummoned) ~= 'number') or (AmountSummoned ~= math.floor(AmountSummoned)) or (AmountSummoned < 1)) then
		return false, nil, 'InvalidSummonCount';
	end

	if (AmountSummoned > MaximumAllowed) then
		return false, nil, 'ExceededMaximumSummonCount';
	end

	local Results: { [number?]: SummonResultItem } = { };

	for i: number = 1, AmountSummoned do
		local RarityIndex: number = self:RollFromPool((self._Rarities), LuckValue);
		local AccessoryIndex: number = self:RollFromPool((self._Accessories), LuckValue);

		local RarityEntry: GachaEntry = (self._Rarities[RarityIndex]);
		local AccessoryEntry: GachaEntry = (self._Accessories[AccessoryIndex]);

		Results[i] = {
			RarityIndex    = RarityIndex,
			RarityName     = (RarityEntry.Name),
			AccessoryIndex = AccessoryIndex,
			AccessoryName  = (AccessoryEntry.Name),
		};
	end

	return true, Results, nil;
end



return SummonService :: {
	new: ((Rarities: { [number?]: GachaEntry }, Accessories: { [number?]: GachaEntry }, CooldownSeconds: number?) -> (SummonServiceObject)),
};
