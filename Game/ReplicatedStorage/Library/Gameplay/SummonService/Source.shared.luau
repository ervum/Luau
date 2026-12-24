--!strict

---> Weighted gacha summon engine with per-player Debouncer rate limiting, conserved luck redistribution, and Mathematics sampling.

local SummonService = { };
SummonService.__index = SummonService;



export type GachaEntry = {
	Name:   string,
	Chance: number,
	[string]: any,
};

export type SummonResultItem = {
	RarityIndex:    number,
	RarityName:     string,
	AccessoryIndex: number,
	AccessoryName:  string,
};

export type SummonServiceObject = {
	RollFromPool:        ((self: SummonServiceObject, GachaList: { GachaEntry }, LuckValue: number?) -> (number)),
	ProcessSummon:       ((self: SummonServiceObject, RequestingPlayer: Player, AmountSummoned: number, MaximumAllowed: number, LuckValue: number) -> (boolean, { SummonResultItem }?, string?)),
	ClearPlayerCooldown: ((self: SummonServiceObject, TargetPlayer: Player) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Mathematics = Library.Module.Mathematics;
local Debouncer = Library.Module.Debouncer;
local Ensurer = Library.Module.Ensurer;



local function SelectIndexByWeight(Weights: { number }, RollValue: number): (number)
	local Cumulative: number = 0.0;

	for Index: number, Weight: number in Weights do
		Cumulative += Weight;

		if (RollValue <= Cumulative) then
			return Index;
		end
	end

	return math.max(1, #Weights);
end



function SummonService.New(
	Rarities:        { GachaEntry },
	Accessories:     { GachaEntry },
	CooldownSeconds: number?
): (SummonServiceObject)
	Ensurer.Rules({
		{ Rarities, 'table' },
		{ Accessories, 'table' },
		{ CooldownSeconds, 'number?' },
	});

	local InstanceObject = {
		_Rarities    = Rarities,
		_Accessories = Accessories,
		_Debounce    = Debouncer.New(),
		_Cooldown    = CooldownSeconds or 2.0,
	};

	setmetatable(InstanceObject, SummonService);

	return (InstanceObject :: any) :: SummonServiceObject;
end

function SummonService:RollFromPool(GachaList: { GachaEntry }, LuckValue: number?): (number)
	local PoolCount: number = #GachaList;
	
	Ensurer.Assert((PoolCount > 0), 'Cannot roll from an empty gacha pool.');

	local WorkingChances: { number } = table.create(PoolCount);
	local InitialTotalWeight: number = 0.0;

	for Index: number = 1, PoolCount do
		local Entry: GachaEntry = GachaList[Index];
		local Chance: number = math.max(0.0, Entry.Chance);

		WorkingChances[Index] = Chance;
		InitialTotalWeight += Chance;
	end

	Ensurer.Assert((InitialTotalWeight > 0.0), 'Gacha pool total weight must be greater than 0.');

	local LuckIterations: number = math.max(0, math.floor(LuckValue or 0));

	for _: number = 1, LuckIterations do
		local HighTierCount: number = 0;
		local LowTierIndices: { number } = { };
		local CommonIndex: number? = nil;

		for Index: number = 1, PoolCount do
			local Chance: number = WorkingChances[Index];

			if (Chance >= 1.0) then
				HighTierCount += 1;

				if not CommonIndex and (Index < PoolCount) then
					CommonIndex = Index;
				end
			else
				table.insert(LowTierIndices, Index);
			end
		end

		local RareCount: number = #LowTierIndices;

		if (RareCount == 0) or not CommonIndex or (HighTierCount <= 1) then break end

		local DonorChance: number = WorkingChances[CommonIndex];
		local RequestedBoost: number = (DonorChance > 9.0) and 4.5 or (DonorChance * 0.25);
		local NextDonorChance: number = math.max(1.0, (DonorChance - RequestedBoost));
		local ActualBoost: number = (DonorChance - NextDonorChance);

		if (ActualBoost > 0.0) then
			WorkingChances[CommonIndex] = NextDonorChance;
			local PerRareShare: number = (ActualBoost / RareCount);

			for _: number, RareIndex: number in LowTierIndices do
				WorkingChances[RareIndex] += PerRareShare;
			end
		end
	end

	local CurrentTotalWeight: number = 0.0;

	for Index: number = 1, PoolCount do
		CurrentTotalWeight += WorkingChances[Index];
	end

	local NormalizedScale: number = (CurrentTotalWeight > 0.0) and (InitialTotalWeight / CurrentTotalWeight) or 1.0;

	for Index: number = 1, PoolCount do
		WorkingChances[Index] *= NormalizedScale;
	end

	local TargetRoll: number = Mathematics.RandomFloat(0.0, InitialTotalWeight);

	return SelectIndexByWeight(WorkingChances, TargetRoll);
end

function SummonService:ProcessSummon(
	RequestingPlayer: Player,
	AmountSummoned:   number,
	MaximumAllowed:   number,
	LuckValue:        number
): (boolean, { SummonResultItem }?, string?)
	local DebounceKey: string = `Summon_{RequestingPlayer.UserId}`;

	if self._Debounce:Check(DebounceKey, self._Cooldown) then
		return false, nil, 'RateLimited';
	end

	if (typeof(AmountSummoned) ~= 'number') or (AmountSummoned ~= math.floor(AmountSummoned)) or (AmountSummoned < 1) then
		return false, nil, 'InvalidSummonCount';
	end

	if (AmountSummoned > MaximumAllowed) then
		return false, nil, 'ExceededMaximumSummonCount';
	end

	local Results: { SummonResultItem } = table.create(AmountSummoned);

	for Index: number = 1, AmountSummoned do
		local RarityIndex: number = self:RollFromPool(self._Rarities, LuckValue);
		local AccessoryIndex: number = self:RollFromPool(self._Accessories, LuckValue);

		local RarityEntry: GachaEntry = self._Rarities[RarityIndex];
		local AccessoryEntry: GachaEntry = self._Accessories[AccessoryIndex];

		Results[Index] = {
			RarityIndex    = RarityIndex,
			RarityName     = RarityEntry.Name,
			AccessoryIndex = AccessoryIndex,
			AccessoryName  = AccessoryEntry.Name,
		};
	end

	return true, Results, nil;
end

function SummonService:ClearPlayerCooldown(TargetPlayer: Player): ()
	self._Debounce:Reset(`Summon_{TargetPlayer.UserId}`);
end



return SummonService;