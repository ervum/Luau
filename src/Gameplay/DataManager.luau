--!strict

---> Player data lifecycle manager with leave-safe cache cleanup, strict all-key client write validation, and verified BadgeService award flow.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local ConstructorFolder: Instance = UtilityFolder:FindFirstChild('Constructor') :: Instance;
local PlayerClassFolder: Instance = ConstructorFolder:FindFirstChild('PlayerClass') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Signal = require(UtilityFolder:FindFirstChild('Signal') :: ModuleScript);
local ServerPlayerClass = require(PlayerClassFolder:FindFirstChild('ServerPlayerClass') :: ModuleScript);



local BS: BadgeService = (Services.BS);
local P: Players = (Services.P);
local RS: RunService = (Services.RS);

export type ClientFieldRule = (string | { [number?]: any });

export type DataManagerConfig = {
	DatabaseManager:      any,
	PlayerDefaults:       { [string?]: any },
	ClientModifiableData: { [string?]: ClientFieldRule }?,
	WelcomeBadgeID:       number?,
	UsersStoreKey:        string?,
	CacheWaitTimeout:     number?,
	OnValidationFailed:   ((Player, string) -> ())?,
};

export type DataManagerObject = {
	PlayerLoaded:         Signal.SignalObject<Player, any>,
	Start:                ((self: DataManagerObject) -> ()),
	IsDataLoaded:         ((self: DataManagerObject, Target: (Player | string | number)) -> (boolean)),
	WaitForCache:         ((self: DataManagerObject, UserID: number) -> (boolean)),
	GetData:              ((self: DataManagerObject, Target: (Player | string | number), Keys: { [number?]: any }?, Disambiguations: { [number?]: boolean }?) -> ( ... any)),
	SetData:              ((self: DataManagerObject, Target: (Player | string | number), Keys: { [number?]: any }, NewValues: { [number?]: any }?, NewKeys: { [number?]: any }?, Disambiguations: { [number?]: boolean }?) -> (boolean)),
	HandleClientSetData:  ((self: DataManagerObject, RequestingPlayer: Player, Keys: { [number?]: any }, NewValues: { [number?]: any }, NewKeys: { [number?]: any }?, Disambiguations: { [number?]: boolean }?) -> (boolean)),
	AwardWelcomeBadge:    ((self: DataManagerObject, TargetPlayer: Player, BadgeIDOverride: number?) -> (boolean)),
	Destroy:              ((self: DataManagerObject) -> ()),
};

local DataManager: { [string?]: any } = { };
DataManager.__index = DataManager;



local function ExtractLeafKey(RawKey: any): (string?)
	if (typeof(RawKey) ~= 'string') then
		return nil;
	end

	local LeafKey: string? = nil;

	for Segment: string in string.gmatch(RawKey, '[^%.]+') do
		LeafKey = Segment;
	end

	return LeafKey;
end

local function ValueMatchesRule(CandidateValue: any, AllowedRule: ClientFieldRule): (boolean)
	if (typeof(AllowedRule) == 'table') then
		for _: number, AllowedLiteral: any in AllowedRule do
			if (CandidateValue == AllowedLiteral) then
				return true;
			end
		end

		return false;
	end

	return (typeof(CandidateValue) == AllowedRule);
end

local function ValidateClientBatch(
	Allowlist: { [string?]: ClientFieldRule },
	Keys:      { [number?]: any },
	NewValues: { [number?]: any }
): (boolean, string)
	if ((typeof(Keys) ~= 'table') or (typeof(NewValues) ~= 'table') or (#Keys == 0)) then
		return false, 'Invalid or empty client update payload.';
	end

	for i: number, RawKey: any in Keys do
		local LeafKey: string? = ExtractLeafKey(RawKey);
		local Rule: ClientFieldRule? = LeafKey and (Allowlist[LeafKey]) or nil;

		if not Rule then
			return false, `Disallowed field modification attempted for <{tostring(RawKey)}>.`;
		end

		if not ValueMatchesRule(NewValues[i], Rule) then
			return false, `Type/value mismatch for client-modifiable field <{tostring(RawKey)}>.`;
		end
	end

	return true, '';
end



function DataManager.new(Config: DataManagerConfig): (DataManagerObject)
	local LifecycleJanitor: Janitor.JanitorObject = Janitor.new();
	local LoadedSignal: Signal.SignalObject<Player, any> = Signal.new();

	LifecycleJanitor:Add(LoadedSignal, 'Destroy');

	local InstanceObject: { [string?]: any } = {
		PlayerLoaded    = LoadedSignal,
		_Config         = Config,
		_PlayerCache    = { },
		_Janitor        = LifecycleJanitor,
		_Started        = false,
		_Destroyed      = false,
	};

	setmetatable(InstanceObject, DataManager);

	return (InstanceObject :: any) :: DataManagerObject;
end

function DataManager:AwardWelcomeBadge(TargetPlayer: Player, BadgeIDOverride: number?): (boolean)
	local BadgeID: number? = BadgeIDOverride or (self._Config.WelcomeBadgeID);

	if (not BadgeID or (BadgeID <= 0)) then
		return false;
	end

	local UserID: number = (TargetPlayer.UserId);

	local InfoSuccess: boolean, BadgeInfo: any = pcall(function(): (any)
		return BS:GetBadgeInfoAsync(BadgeID);
	end);

	if (not InfoSuccess or not BadgeInfo or not (BadgeInfo.IsEnabled)) then
		return false;
	end

	local HasSuccess: boolean, AlreadyOwned: boolean = pcall(function(): (boolean)
		return BS:UserHasBadgeAsync(UserID, BadgeID);
	end);

	if (not HasSuccess or AlreadyOwned) then
		return false;
	end

	local AwardSuccess: boolean = pcall(function(): (boolean)
		return BS:AwardBadge(UserID, BadgeID);
	end);

	return AwardSuccess;
end

function DataManager:WaitForCache(UserID: number): (boolean)
	local Timeout: number = (self._Config.CacheWaitTimeout) or 15.0;
	local Deadline: number = (os.clock() + Timeout);

	while ((self._PlayerCache[UserID] == nil) and (os.clock() < Deadline)) do
		local ActivePlayer: Player? = P:GetPlayerByUserId(UserID);

		if not ActivePlayer then
			return false;
		end

		task.wait(0.1);
	end

	return (self._PlayerCache[UserID] ~= nil);
end

function DataManager:IsDataLoaded(Target: (Player | string | number)): (boolean)
	local NumericID: number? = tonumber((self._Config.DatabaseManager).ReturnUserID(Target));

	if (type(NumericID) ~= 'number') then
		return false;
	end

	return (self._PlayerCache[NumericID] ~= nil);
end

function DataManager:GetData(
	Target:          (Player | string | number),
	Keys:            { [number?]: any }?,
	Disambiguations: { [number?]: boolean }?
): ( ... any)
	local NumericID: number? = tonumber((self._Config.DatabaseManager).ReturnUserID(Target));

	if (type(NumericID) ~= 'number') then
		return nil;
	end

	if not self:WaitForCache(NumericID) then
		return nil;
	end

	return (self._PlayerCache[NumericID]):GetData(Keys, Disambiguations);
end

function DataManager:SetData(
	Target:          (Player | string | number),
	Keys:            { [number?]: any },
	NewValues:       { [number?]: any }?,
	NewKeys:         { [number?]: any }?,
	Disambiguations: { [number?]: boolean }?
): (boolean)
	local NumericID: number? = tonumber((self._Config.DatabaseManager).ReturnUserID(Target));

	if (type(NumericID) ~= 'number') then
		return false;
	end

	if not self:WaitForCache(NumericID) then
		return false;
	end

	(self._PlayerCache[NumericID]):SetData(Keys, NewValues, NewKeys, Disambiguations);

	return true;
end

function DataManager:HandleClientSetData(
	RequestingPlayer: Player,
	Keys:             { [number?]: any },
	NewValues:        { [number?]: any },
	NewKeys:          { [number?]: any }?,
	Disambiguations:  { [number?]: boolean }?
): (boolean)
	local Allowlist: { [string?]: ClientFieldRule } = (self._Config.ClientModifiableData) or { };
	local IsValid: boolean, ViolationReason: string = ValidateClientBatch(Allowlist, Keys, NewValues);

	if not IsValid then
		if (self._Config.OnValidationFailed) then
			(self._Config.OnValidationFailed)(RequestingPlayer, ViolationReason);
		else
			warn(`[Luau-Systems DataManager] Rejected SetDataFromClient for {RequestingPlayer.Name}: {ViolationReason}`);
		end

		return false;
	end

	return self:SetData(RequestingPlayer, Keys, NewValues, NewKeys, Disambiguations);
end

function DataManager:_LoadPlayer(JoinedPlayer: Player): ()
	local UserID: number = (JoinedPlayer.UserId);

	if (self._PlayerCache[UserID] ~= nil) then return end

	local DB: any = (self._Config.DatabaseManager);
	local LoadedSnapshot: { [string?]: any } = DB:GetData(UserID, false, nil, nil) or table.clone(self._Config.PlayerDefaults);

	if not JoinedPlayer:IsDescendantOf(P) then return end

	local PlayerClass = ServerPlayerClass(UserID, {
		PlayerDefaults = (self._Config.PlayerDefaults),
		InitialData    = LoadedSnapshot,
		IsDataManager  = true,
	});

	self._PlayerCache[UserID] = PlayerClass;

	if (self._Config.UsersStoreKey) then
		DB:UpdateData(self._Config.UsersStoreKey, function(ExistingUsers: any): ({ [any]: boolean })
			local Directory: { [any]: boolean } = (typeof(ExistingUsers) == 'table') and ExistingUsers or { };
			Directory[tostring(UserID)] = true;

			return Directory;
		end, nil);
	end

	if (self._Config.WelcomeBadgeID) then
		task.spawn(function(): ()
			self:AwardWelcomeBadge(JoinedPlayer, nil);
		end);
	end

	(self.PlayerLoaded :: Signal.SignalObject<Player, any>):Fire(JoinedPlayer, PlayerClass);
end

function DataManager:_SaveAndReleasePlayer(LeavingPlayer: Player): ()
	local UserID: number = (LeavingPlayer.UserId);
	local CachedPlayer: any? = (self._PlayerCache[UserID]);

	if not CachedPlayer then return end

	self._PlayerCache[UserID] = nil;
	(self._Config.DatabaseManager):SetData(UserID, (CachedPlayer.Data), nil);
end

function DataManager:Start(): ()
	if ((self._Destroyed) or (self._Started)) then return end

	self._Started = true;

	local JanitorRef: Janitor.JanitorObject = (self._Janitor);

	JanitorRef:Add(P.PlayerAdded:Connect(function(AddedPlayer: Player): ()
		self:_LoadPlayer(AddedPlayer);
	end), 'Disconnect');

	JanitorRef:Add(P.PlayerRemoving:Connect(function(RemovedPlayer: Player): ()
		self:_SaveAndReleasePlayer(RemovedPlayer);
	end), 'Disconnect');

	game:BindToClose(function(): ()
		if RS:IsStudio() then return end

		for _: number, ActivePlayer: Player in P:GetPlayers() do
			self:_SaveAndReleasePlayer(ActivePlayer);
		end
	end);

	for _: number, ActivePlayer: Player in P:GetPlayers() do
		task.spawn(function(): ()
			self:_LoadPlayer(ActivePlayer);
		end);
	end
end

function DataManager:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	(self._Janitor :: Janitor.JanitorObject):Destroy();
	table.clear(self._PlayerCache);
end



return DataManager :: {
	new: ((Config: DataManagerConfig) -> (DataManagerObject)),
};
