--!strict

---> Constructor.Service for server player-data combining ProfileManager session locking, Replicator sync, schema migrations, Gamepass tracking, Badge awards, and strict SetDataFromClient validation.

export type ClientFieldRule = (string | { any });

export type GamepassEntry = {
	Name:       string,
	ID:         number?,
	Identifier: number?,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Services = Library.Module.Services;
local Registry = Library.Module.Registry;
local ProfileManager = Library.Module.ProfileManager;
local DataConstructor = Library.Module.DataConstructor;
local Replicator = Library.Module.Replicator;
local Promiser = Library.Module.Promiser;
local Observer = Library.Module.Observer;
local Table = Library.Module.Table;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local DataStoreService = Services.DataStoreService;
local MarketplaceService = Services.MarketplaceService;
local Players = Services.Players;

local PlayerDefaults: { [string]: any } = Library.Module('PlayerDefaults') or { };
local PlayerDefaultsIndex: { [string]: any }? = Library.Module('PlayerDefaultsIndex');
local ClientModifiableData: { [string]: ClientFieldRule } = Library.Module('ClientModifiableData') or { };
local Languages: { [string]: { [string]: string } } = Library.Module('Languages') or { };
local DatabaseName: string = Library.Module('DatabaseName') or 'PlayerData';
local Badges: { [string]: number } = Library.Module('Badges') or { };
local Gamepasses: { GamepassEntry } = Library.Module('Gamepasses') or { };

local KickOnInvalidModification: boolean = true;
local MaximumClientBatchSize: number = 32;
local DefaultRankValue: number = 1;

local Profiles: any = nil;
local ActiveProfilesByPlayer: { [Player]: any } = { };
local ActiveChannelsByPlayer: { [Player]: any } = { };
local RankDataPath: string = 'Rank';



local function ResolveSchemaPath(FieldName: string): (string)
	if (PlayerDefaults[FieldName] ~= nil) then
		return FieldName;
	end

	if next(PlayerDefaults) then
		local FlattenedDefaults: { [any]: any } = Table.Raw.Flatten(PlayerDefaults, true, false, false);
		local SuffixPattern: string = `%.{FieldName}$`;

		for FlattenedPath: any in FlattenedDefaults do
			if (typeof(FlattenedPath) == 'string') and ((FlattenedPath == FieldName) or (string.find(FlattenedPath, SuffixPattern) ~= nil)) then
				return FlattenedPath;
			end
		end
	end

	return FieldName;
end

local function ResolveRankAttributeValue(RawValue: any): (any)
	if (RawValue ~= nil) then
		return RawValue;
	end

	return DefaultRankValue;
end

local function GetGamepassIdentifier(Entry: GamepassEntry): (number?)
	return Entry.Identifier or Entry.ID;
end

local function ExtractLeafKey(RawKey: string): (string?)
	local LeafKey: string? = nil;

	for Segment: string in string.gmatch(RawKey, '[^%.]+') do
		LeafKey = Segment;
	end

	return LeafKey;
end

local function MatchesClientRule(CandidateValue: any, Rule: ClientFieldRule): (boolean)
	if (typeof(Rule) == 'table') then
		for _: number, AllowedLiteral: any in Rule do
			if (CandidateValue == AllowedLiteral) then
				return true;
			end
		end

		return false;
	end

	return (typeof(CandidateValue) == Rule);
end

local function ValidateClientBatch(Keys: { any }, NewValues: { any }): (boolean, string)
	local KeyCount: number = #Keys;

	if (KeyCount == 0) or (KeyCount > MaximumClientBatchSize) then
		return false, `Invalid client batch size ({KeyCount}).`;
	end

	if (#NewValues ~= KeyCount) then
		return false, 'Keys and NewValues array lengths do not match.';
	end

	for Index: number = 1, KeyCount do
		local RawKey: any = Keys[Index];

		if (typeof(RawKey) ~= 'string') or (RawKey == '') then
			return false, `Non-string key at index {Index}.`;
		end

		local Rule: ClientFieldRule? = ClientModifiableData[RawKey];

		if not Rule then
			local LeafKey: string? = ExtractLeafKey(RawKey);
			Rule = LeafKey and ClientModifiableData[LeafKey] or nil;
		end

		if not Rule then
			return false, `Disallowed field modification attempted for '{RawKey}'.`;
		end

		if not MatchesClientRule(NewValues[Index], Rule) then
			return false, `Value mismatch for field '{RawKey}'.`;
		end
	end

	return true, '';
end

local function GetLocalizedMessage(ProfileStore: any, MessageKey: string): (string)
	local LanguageName: any = ProfileStore and ProfileStore:Get('Settings.Audiovisual.Language') or 'English';
	local LanguageTable = (typeof(LanguageName) == 'string') and Languages[LanguageName] or nil;
	local FallbackTable = Languages['English'];

	if LanguageTable and LanguageTable[MessageKey] then
		return LanguageTable[MessageKey];
	end

	if FallbackTable and FallbackTable[MessageKey] then
		return FallbackTable[MessageKey];
	end

	return 'Invalid data modification request.';
end

local function MigrateProfileSchema(ProfileStore: any): ()
	if not PlayerDefaultsIndex then return end

	local TargetVersion: number? = tonumber(PlayerDefaultsIndex['Index Version']);
	local CurrentIndexMap: { [string]: string }? = PlayerDefaultsIndex['Index'];

	if not TargetVersion or not CurrentIndexMap then return end

	local PlayerVersion: number = tonumber(ProfileStore:Get('Index Version')) or 0.0;

	if (PlayerVersion >= TargetVersion) then return end

	local MetadataStore = DataStoreService:GetDataStore(DatabaseName);
	local FetchSuccess: boolean, OldIndexMap: any = Blunderer.Try(function(): (any)
		return MetadataStore:GetAsync(`SettingsIndex.{PlayerVersion}`);
	end);

	if not FetchSuccess or (typeof(OldIndexMap) ~= 'table') then
		Logger.Warn(`Missing SettingsIndex.{PlayerVersion}; skipping rename migration.`, 'DataService');

		return;
	end

	local MigratedStore = DataConstructor.New(PlayerDefaults, nil);

	for EntryKey: string, OldPath: string in OldIndexMap do
		if (EntryKey == '00000') then continue end

		local NewPath: string? = CurrentIndexMap[EntryKey];

		if NewPath then
			local ExistingValue: any = ProfileStore:Get(OldPath);

			if (ExistingValue ~= nil) then
				MigratedStore:Set(NewPath, ExistingValue);
			end
		end
	end

	MigratedStore:Set('Index Version', TargetVersion);
	ProfileStore:LoadSerialized(MigratedStore:Serialize());
	MigratedStore:Destroy();
end

local function PublishCurrentIndexVersion(Scope: any): ()
	if not PlayerDefaultsIndex then return end

	local TargetVersion: number? = tonumber(PlayerDefaultsIndex['Index Version']);
	local CurrentIndexMap: { [string]: string }? = PlayerDefaultsIndex['Index'];

	if not TargetVersion or not CurrentIndexMap then return end

	Scope:Spawn(function(): ()
		local MetadataStore = DataStoreService:GetDataStore(DatabaseName);
		local Success: boolean = Blunderer.Try(function(): ()
			MetadataStore:UpdateAsync(`SettingsIndex.{TargetVersion}`, function(_Previous: any): (any)
				return CurrentIndexMap;
			end);
		end);

		if not Success then
			Logger.Warn(`Failed to publish SettingsIndex.{TargetVersion}.`, 'DataService');
		end
	end);
end

local function SynchronizeGamepasses(TargetPlayer: Player, ProfileStore: any): ()
	if (#Gamepasses == 0) then return end

	local UserIdentifier: number = TargetPlayer.UserId;

	for _: number, Entry in Gamepasses do
		local GamepassIdentifier: number? = GetGamepassIdentifier(Entry);

		if not GamepassIdentifier or (GamepassIdentifier <= 0) then continue end

		local Success: boolean, OwnsPass: any = Blunderer.Try(function(): (boolean)
			return MarketplaceService:UserOwnsGamePassAsync(UserIdentifier, GamepassIdentifier);
		end);

		if Success then
			if OwnsPass then
				ProfileStore:Set(`Gamepasses.{Entry.Name}`, true);
			end
		else
			Logger.Warn(`Could not verify ownership of gamepass '{Entry.Name}' for {TargetPlayer.Name}.`, 'DataService');
		end
	end
end

local function HandleClientSetData(Sender: Player, Keys: { any }, NewValues: { any }): ()
	local Profile = ActiveProfilesByPlayer[Sender];

	if not Profile then return end

	local IsValid: boolean, ViolationReason: string = ValidateClientBatch(Keys, NewValues);

	if not IsValid then
		Logger.Warn(`Rejected SetDataFromClient from {Sender.Name}: {ViolationReason}`, 'DataService');

		if KickOnInvalidModification then
			Sender:Kick(GetLocalizedMessage(Profile.Store, 'DataModification Attempt'));
		end

		return;
	end

	for Index: number = 1, #Keys do
		Profile.Store:Set(Keys[Index], NewValues[Index]);
	end
end



local function CountActiveProfiles(): (number)
	local Count: number = 0;

	for _: Player in ActiveProfilesByPlayer do
		Count += 1;
	end

	return Count;
end

local function ListActivePlayerNames(): ({ string })
	local Names: { string } = { };

	for ActivePlayer: Player in ActiveProfilesByPlayer do
		table.insert(Names, ActivePlayer.Name);
	end

	table.sort(Names);

	return Names;
end

local DataService: any;

DataService = Constructor.Service({
	Name        = 'DataService',
	Priority    = 100,
	AutoSignals = { 'ProfileLoaded' },

	Client = {
		SetDataFromClient = {
			Name             = 'SetDataFromClient',
			Schema           = { 'Table', 'Table' },
			RateLimitSeconds = 0.25,
		},
	},

	ComputedProperties = {
		ActivePlayerCount = function(_self: any): (number)
			return CountActiveProfiles();
		end,
		DatabaseName = function(_self: any): (string)
			return DatabaseName;
		end,
	},

	RawMethods = {
		GetProfile = function(TargetPlayer: Player): (any?)
			return ActiveProfilesByPlayer[TargetPlayer];
		end,
		GetStore = function(TargetPlayer: Player): (any?)
			local Profile = ActiveProfilesByPlayer[TargetPlayer];

			return Profile and Profile.Store or nil;
		end,
	},

	Initialize = function(self: any): ()
		RankDataPath = ResolveSchemaPath('Rank');

		Profiles = ProfileManager.New({
			StoreName         = DatabaseName,
			Template          = PlayerDefaults,
			OnSessionConflict = function(ProfileKey: string): ()
				local UserIdentifier: number? = tonumber(string.match(ProfileKey, '(%d+)$'));
				local TargetPlayer: Player? = UserIdentifier and Players:GetPlayerByUserId(UserIdentifier) or nil;

				if TargetPlayer then
					TargetPlayer:Kick('Your session was opened on another server.');
				end
			end,
		});

		self._Janitor:Add(self.Client.SetDataFromClient:OnServerEvent(HandleClientSetData), 'Disconnect');
		PublishCurrentIndexVersion(self._Scope);
	end,

	Start = function(self: any): ()
		Profiles:Start();

		self._Janitor:Add(MarketplaceService.PromptGamePassPurchaseFinished:Connect(
			function(PurchasingPlayer: Player, GamepassIdentifier: number, WasPurchased: boolean): ()
				if not WasPurchased then return end

				local Profile = ActiveProfilesByPlayer[PurchasingPlayer];

				if not Profile then return end

				for _: number, Entry in Gamepasses do
					if (GetGamepassIdentifier(Entry) == GamepassIdentifier) then
						Profile.Store:Set(`Gamepasses.{Entry.Name}`, true);

						break;
					end
				end
			end
		), 'Disconnect');

		self._Janitor:Add(Observer.ObservePlayer(function(JoinedPlayer: Player): (() -> ())
			local ProfileKey: string = tostring(JoinedPlayer.UserId);
			local LoadedProfile = Profiles:LoadProfile(ProfileKey);

			if not LoadedProfile then
				if JoinedPlayer:IsDescendantOf(Players) then
					JoinedPlayer:Kick('Unable to load your saved data right now. Please rejoin.');
				end

				return function(): () end;
			end

			if not JoinedPlayer:IsDescendantOf(Players) then
				LoadedProfile:Release();

				return function(): () end;
			end

			MigrateProfileSchema(LoadedProfile.Store);
			LoadedProfile.Store:Set('ID', JoinedPlayer.UserId);

			ActiveProfilesByPlayer[JoinedPlayer] = LoadedProfile;

			JoinedPlayer:SetAttribute('Rank', ResolveRankAttributeValue(LoadedProfile.Store:Get(RankDataPath)));
			LoadedProfile.Store:OnChanged(RankDataPath, function(NewRank: any): ()
				JoinedPlayer:SetAttribute('Rank', ResolveRankAttributeValue(NewRank));
			end);

			ActiveChannelsByPlayer[JoinedPlayer] = Replicator.Publish(
				`PlayerProfile_{JoinedPlayer.UserId}`,
				LoadedProfile.Store,
				JoinedPlayer
			);

			local WelcomeBadgeIdentifier: number? = Badges['Welcome!'];

			if WelcomeBadgeIdentifier then
				self._Scope:Track(ProfileManager.AwardBadgeAsynchronously(JoinedPlayer, WelcomeBadgeIdentifier))
					:Catch(function(ErrorReason: any): ()
						Logger.Warn(`Failed awarding welcome badge to {JoinedPlayer.Name}: {tostring(ErrorReason)}`, 'DataService');
					end);
			end

			self._Scope:Spawn(SynchronizeGamepasses, JoinedPlayer, LoadedProfile.Store);

			DataService.ProfileLoaded:Fire(JoinedPlayer, LoadedProfile);

			return function(): ()
				local Channel = ActiveChannelsByPlayer[JoinedPlayer];
				ActiveChannelsByPlayer[JoinedPlayer] = nil;

				if Channel then
					Channel:Destroy();
				end

				local ActiveProfile = ActiveProfilesByPlayer[JoinedPlayer];
				ActiveProfilesByPlayer[JoinedPlayer] = nil;

				if ActiveProfile and ActiveProfile:IsActive() then
					ActiveProfile:Release();
				end
			end;
		end), true);
	end,

	Shutdown = function(_self: any): ()
		DataService.ReleaseAll();
	end,

	GetProfile = function(TargetPlayer: Player): (any?)
		return ActiveProfilesByPlayer[TargetPlayer];
	end,

	GetStore = function(TargetPlayer: Player): (any?)
		local Profile = ActiveProfilesByPlayer[TargetPlayer];

		return Profile and Profile.Store or nil;
	end,

	GetStatistic = function(TargetPlayer: Player, StatisticName: string): (any)
		Ensurer.Rules({
			{ TargetPlayer, 'Player', 'IsA' },
			{ StatisticName, 'string' },
		});

		local Store = DataService.Raw.GetStore(TargetPlayer);

		if not Store then
			return (StatisticName == 'Luck') and 0.0 or nil;
		end

		if (StatisticName == 'Luck') then
			local HasNoble: boolean = (Store:Get('Gamepasses.Noble') == true);
			local HasLucky: boolean = (Store:Get('Gamepasses.Lucky') == true);
			local LuckLevel: number = tonumber(Store:Get('Upgrades.Luck')) or 0.0;
			local LuckBoost: number = tonumber(Store:Get('Inventory.Boosts.Luck.Stacked')) or 0.0;

			local TotalLuck: number = LuckLevel;

			if HasNoble then
				TotalLuck += 1.0;
			end

			if HasLucky then
				TotalLuck += 1.0;
			end

			if (LuckBoost > 0.0) then
				TotalLuck += LuckBoost;
			end

			return TotalLuck;
		end

		return nil;
	end,

	SaveAll = function(): ()
		local SavePromises: { any } = { };

		for _: Player, ActiveProfile in table.clone(ActiveProfilesByPlayer) do
			if ActiveProfile:IsActive() then
				table.insert(SavePromises, ActiveProfile:SaveAsynchronously());
			end
		end

		if (#SavePromises > 0) then
			Promiser.AllSettled(SavePromises):Await();
		end
	end,

	ReleaseAll = function(): ()
		for TargetPlayer: Player, Channel in table.clone(ActiveChannelsByPlayer) do
			ActiveChannelsByPlayer[TargetPlayer] = nil;
			Channel:Destroy();
		end

		if Profiles then
			Profiles:ReleaseAll();
		end

		table.clear(ActiveProfilesByPlayer);
	end,
});

Registry.Register('DataService', {
	Query = function(): ({ ActivePlayers: { string }, ActivePlayerCount: number, DatabaseName: string })
		return {
			ActivePlayers     = ListActivePlayerNames(),
			ActivePlayerCount = CountActiveProfiles(),
			DatabaseName      = DatabaseName,
		};
	end,
	Properties = {
		Count = CountActiveProfiles,
		DatabaseName = function(): (string)
			return DatabaseName;
		end,
	},
});



return DataService;
