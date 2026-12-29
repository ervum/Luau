--!strict

---> Constructor.Service for server-authoritative gacha summoning powered by SummonService, declarative Blink Client endpoints, Observer cleanup, and DataService.

export type GachaEntry = {
	Name:     string,
	Chance:   number,
	Type:     string?,
	[string]: any,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local ServerScriptService = game:GetService('ServerScriptService');

local Library = require(ReplicatedStorage.Library);
local DataService = require(ServerScriptService:WaitForChild('Services'):WaitForChild('DataService'));

local Constructor = Library.Module.Constructor;
local Registry = Library.Module.Registry;
local SummonService = Library.Module.SummonService;
local Observer = Library.Module.Observer;
local Logger = Library.Module.Logger;

local Rarities: { GachaEntry } = Library.Module('Rarities') or { };
local HeroAccessoriesIndex: { GachaEntry } = Library.Module('HeroAccessoriesIndex') or { };
local Languages: { [string]: { [string]: string } } = Library.Module('Languages') or { };

local KickOnMaximumExceeded: boolean = false;
local SummonEngine: any = nil;
local TotalSummonsProcessed: number = 0;



local function GetLocalizedMessage(Store: any, MessageKey: string): (string)
	local LanguageName: any = Store:Get('Settings.Audiovisual.Language') or 'English';
	local LanguageTable = (typeof(LanguageName) == 'string') and Languages[LanguageName] or nil;
	local FallbackTable = Languages['English'];

	if LanguageTable and LanguageTable[MessageKey] then
		return LanguageTable[MessageKey];
	end

	if FallbackTable and FallbackTable[MessageKey] then
		return FallbackTable[MessageKey];
	end

	return 'Maximum summon count exceeded.';
end



local SummonServerService = Constructor.Service({
	Name     = 'SummonServerService',
	Priority = 20,

	Client = {
		Summon = {
			Name             = 'Summon',
			Schema           = { 'UInt16' },
			RateLimitSeconds = 0.25,
		},
	},

	ComputedProperties = {
		Enabled = function(_self: any): (boolean)
			return (SummonEngine ~= nil);
		end,
		TotalSummons = function(_self: any): (number)
			return TotalSummonsProcessed;
		end,
		RarityCount = function(_self: any): (number)
			return #Rarities;
		end,
		AccessoryCount = function(_self: any): (number)
			return #HeroAccessoriesIndex;
		end,
	},

	Initialize = function(_self: any): ()
		if (#Rarities == 0) or (#HeroAccessoriesIndex == 0) then
			Logger.Warn('Rarities or HeroAccessoriesIndex is missing/empty; summon requests will stay disabled.', 'SummonServerService');

			return;
		end

		SummonEngine = SummonService.New(Rarities, HeroAccessoriesIndex, 2.0);
	end,

	Start = function(self: any): ()
		local SummonEndpoint = self.Client.Summon;

		if not SummonEndpoint or not SummonEngine then return end

		self._Janitor:Add(SummonEndpoint:OnServerEvent(function(RequestingPlayer: Player, AmountSummoned: number): ()
			local Store = DataService.Raw.GetStore(RequestingPlayer);

			if not Store then return end

			if (AmountSummoned < 1) or (AmountSummoned ~= math.floor(AmountSummoned)) then
				Logger.Warn(`Rejected invalid summon count ({tostring(AmountSummoned)}) from {RequestingPlayer.Name}.`, 'SummonServerService');

				return;
			end

			local BonusMultiSummon: number = tonumber(Store:Get('Inventory.Developer Products.MultiSummon.Stacked')) or 0;
			local MaximumSummoning: number = (1 + BonusMultiSummon);
			local LuckValue: number = DataService.GetStatistic(RequestingPlayer, 'Luck') or 0.0;

			local Success: boolean, Results: any, FailureReason: string? = SummonEngine:ProcessSummon(
				RequestingPlayer,
				AmountSummoned,
				MaximumSummoning,
				LuckValue
			);

			if not Success or not Results then
				if (FailureReason == 'ExceededMaximumSummonCount') then
					Logger.Warn(`{RequestingPlayer.Name} exceeded maximum summon count ({AmountSummoned} > {MaximumSummoning}).`, 'SummonServerService');

					if KickOnMaximumExceeded then
						RequestingPlayer:Kick(GetLocalizedMessage(Store, 'MultiSummoning Maximum Exceeded'));
					end
				end

				return;
			end

			for _: number, RolledItem in Results do
				local RarityEntry: GachaEntry? = Rarities[RolledItem.RarityIndex];
				local AccessoryEntry: GachaEntry? = HeroAccessoriesIndex[RolledItem.AccessoryIndex];

				if RarityEntry and AccessoryEntry then
					local AccessoryType: string = AccessoryEntry.Type or 'General';
					local AccessKey: string = `Inventory.Accessories.{RarityEntry.Name}.{AccessoryType}.{AccessoryEntry.Name}`;
					Store:Increment(AccessKey, 1);
				end
			end

			TotalSummonsProcessed += #Results;
			SummonEndpoint.Raw:FireClient(RequestingPlayer, Results);
		end), 'Disconnect');

		self._Janitor:Add(Observer.ObservePlayer(function(JoinedPlayer: Player): (() -> ())
			return function(): ()
				if SummonEngine then
					SummonEngine:ClearPlayerCooldown(JoinedPlayer);
				end
			end;
		end), true);
	end,

	Shutdown = function(_self: any): ()
		SummonEngine = nil;
	end,
});

Registry.Register('SummonServerService', {
	Query = function(): ({ Enabled: boolean, TotalSummons: number, RarityCount: number, AccessoryCount: number })
		return {
			Enabled        = (SummonEngine ~= nil),
			TotalSummons   = TotalSummonsProcessed,
			RarityCount    = #Rarities,
			AccessoryCount = #HeroAccessoriesIndex,
		};
	end,
	Properties = {
		Count = function(): (number)
			return TotalSummonsProcessed;
		end,
	},
});



return SummonServerService;
