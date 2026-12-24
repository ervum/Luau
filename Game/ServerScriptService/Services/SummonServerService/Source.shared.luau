--!strict

---> Server-authoritative gacha summon handler powered by SummonService, Blink schema validation, Observer cleanup, and DataService.

local SummonServerService = {
	Name     = 'SummonServerService',
	Priority = 20,
};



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

local SummonService = Library.Module.SummonService;
local Blink = Library.Module.Blink;
local Observer = Library.Module.Observer;
local Logger = Library.Module.Logger;

local Rarities: { GachaEntry } = Library.Module('Rarities') or { };
local HeroAccessoriesIndex: { GachaEntry } = Library.Module('HeroAccessoriesIndex') or { };
local Languages: { [string]: { [string]: string } } = Library.Module('Languages') or { };

local KickOnMaxExceeded: boolean = false;

local SummonEngine: any = nil;
local SummonEndpoint: any = nil;
local StopPlayerObserver: (() -> ())? = nil;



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

local function HandleSummonRequest(RequestingPlayer: Player, AmountSummoned: number): ()
	if not SummonEngine or not SummonEndpoint then return end

	local Store = DataService.GetStore(RequestingPlayer);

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

			if KickOnMaxExceeded then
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

	SummonEndpoint:FireClient(RequestingPlayer, Results);
end



function SummonServerService.Initialize(): ()
	if (#Rarities == 0) or (#HeroAccessoriesIndex == 0) then
		Logger.Warn('Rarities or HeroAccessoriesIndex is missing/empty; summon requests will stay disabled.', 'SummonServerService');

		return;
	end

	SummonEngine = SummonService.New(Rarities, HeroAccessoriesIndex, 2.0);
	SummonEndpoint = Blink.Define({
		Name             = 'Summon',
		Schema           = { 'UInt16' },
		RateLimitSeconds = 0.25,
	});
end

function SummonServerService.Start(): ()
	if not SummonEndpoint or not SummonEngine then return end

	SummonEndpoint:OnServerEvent(HandleSummonRequest);

	StopPlayerObserver = Observer.ObservePlayer(function(JoinedPlayer: Player): (() -> ())
		return function(): ()
			if SummonEngine then
				SummonEngine:ClearPlayerCooldown(JoinedPlayer);
			end
		end;
	end);
end



return SummonServerService;