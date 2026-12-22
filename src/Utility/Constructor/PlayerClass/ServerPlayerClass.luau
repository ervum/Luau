--!strict

local PlayerClassFolder: Instance = script.Parent :: Instance;
local ConstructorFolder: Instance = PlayerClassFolder.Parent :: Instance;
local UtilityFolder: Instance = ConstructorFolder.Parent :: Instance;
local SharedFolder: Instance = (UtilityFolder.Parent :: Instance):FindFirstChild('Shared') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Construct = require(ConstructorFolder :: ModuleScript);
local CreateSharedPlayerClass = require(PlayerClassFolder:FindFirstChild('SharedPlayerClass') :: ModuleScript);



local P: Players = (Services.P);

export type ServerPlayerOptions = {
	PlayerDefaults:  { [string?]: any }?,
	InitialData:     { [string?]: any }?,
	Languages:       { [string?]: { [string?]: string } }?,
	IsDataManager:   boolean?,
	GetDataBindable: BindableFunction?,
	SetDataBindable: BindableEvent?,
};



return function(UserID: number, Options: ServerPlayerOptions?): (any)
	local ResolvedOptions: ServerPlayerOptions = Options or { };
	local PlayerDefaults: { [string?]: any } = (ResolvedOptions.PlayerDefaults) or { };
	local InitialData: { [string?]: any } = (ResolvedOptions.InitialData) or table.clone(PlayerDefaults);
	local IsDataManager: boolean = (ResolvedOptions.IsDataManager == true);
	local GetDataBindable: BindableFunction? = (ResolvedOptions.GetDataBindable);
	local SetDataBindable: BindableEvent? = (ResolvedOptions.SetDataBindable);
	local SharedPlayerMethods = CreateSharedPlayerClass({ Languages = (ResolvedOptions.Languages) });

	local PlayerObject: any = Construct(InitialData, {
		WipeData = function(self: any): (any)
			local Keys: { [number?]: any } = { };
			local NewValues: { [number?]: any } = { };

			for KeyName: any, DefaultValue: any in PlayerDefaults do
				table.insert(Keys, KeyName);
				table.insert(NewValues, DefaultValue);
			end

			return self:SetData(Keys, NewValues);
		end,

		GetData = (IsDataManager or not GetDataBindable)
			and function(self: any, Keys: { [number?]: any }?, Disambiguations: { [number?]: boolean }?): ( ... any)
				return self:Find(Keys, Disambiguations);
			end
			or function(_: any, Keys: { [number?]: any }?, Disambiguations: { [number?]: boolean }?): ( ... any)
				return (GetDataBindable :: BindableFunction):Invoke(UserID, Keys or { }, Disambiguations or { });
			end,

		SetData = (IsDataManager or not SetDataBindable)
			and function(
				self:            any,
				Keys:            { [any]: any },
				NewValues:       { [number?]: any }?,
				NewKeys:         { [number?]: any }?,
				Disambiguations: { [number?]: boolean }?
			): (any)
				return self:Modify(Keys, NewValues, NewKeys, Disambiguations);
			end
			or function(
				self:            any,
				Keys:            { [any]: any },
				NewValues:       { [number?]: any }?,
				NewKeys:         { [number?]: any }?,
				Disambiguations: { [number?]: boolean }?
			): (any)
				(SetDataBindable :: BindableEvent):Fire(UserID, Keys, NewValues or { }, NewKeys or { }, Disambiguations or { });

				return self:Modify(Keys, NewValues, NewKeys, Disambiguations);
			end,

		SetPlayer = function(self: any, TargetPlayer: Player?): (Player?, Model?)
			local ResolvedPlayer: Player? = TargetPlayer or (self.Player) or P:GetPlayerByUserId(UserID);
			self.Player = ResolvedPlayer;

			if ResolvedPlayer then
				self.Character = (ResolvedPlayer.Character) or ResolvedPlayer.CharacterAdded:Wait();
			end

			return (self.Player), (self.Character);
		end,

		Ban = function(self: any, DurationSeconds: number): ()
			local EntryInfo: { [number?]: number } = { os.time(), DurationSeconds };

			self:SetData({ 'Banned.Since', 'Banned.Duration' }, EntryInfo, nil, { true, true });
			self:SetData({ 'Banned.Log' }, { EntryInfo }, { '{NUMBER}' }, { true });
		end,

		Mute = function(self: any, DurationSeconds: number): ()
			local EntryInfo: { [number?]: number } = { os.time(), DurationSeconds };

			self:SetData({ 'Muted.Since', 'Muted.Duration' }, EntryInfo, nil, { true, true });
			self:SetData({ 'Muted.Log' }, { EntryInfo }, { '{NUMBER}' }, { true });
		end,

		Kick = function(self: any, Reason: string): ()
			local EntryInfo: { [number?]: (number | string) } = { os.time(), Reason };

			self:SetPlayer();

			if (self.Player) then
				(self.Player :: Player):Kick(Reason);
			end

			self:SetData({ 'Kicked.Log' }, { EntryInfo }, { '{NUMBER}' }, { true });
		end,

		GetStatistic = function(self: any, StatName: string): (any)
			if (StatName == 'Luck') then
				local HasNoble: boolean?, HasLucky: boolean?, LuckLevel: number?, LuckBoost: number? = self:GetData(
					{ 'Gamepasses.Noble', 'Gamepasses.Lucky', 'Upgrades.Luck', 'Inventory.Boosts.Luck.Stacked' },
					table.create(4, true)
				);

				local TotalLuck: number = LuckLevel or 0.0;

				if HasNoble then
					TotalLuck += 1.0;
				end

				if HasLucky then
					TotalLuck += 1.0;
				end

				if (LuckBoost and (LuckBoost > 0.0)) then
					TotalLuck += LuckBoost;
				end

				return TotalLuck;
			end

			return nil;
		end,
	}, '{METATABLELESS}', SharedPlayerMethods, {
		{ },
		{ 'SetData' },
		{ },
	});

	if IsDataManager then
		PlayerObject:SetData({ 'ID' }, { UserID }, nil, { false });
	end

	return PlayerObject;
end
