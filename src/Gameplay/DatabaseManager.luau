--!strict

---> Retry-hardened DataStore wrapper with atomic UpdateAsync saves, non-mutating default cloning, and native DataStore Versioning helpers.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local TableFolder: Instance = UtilityFolder:FindFirstChild('Table') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Types = require(SharedFolder:FindFirstChild('Types') :: ModuleScript);
local Clone = require(TableFolder:FindFirstChild('Cloner') :: ModuleScript);
local Merge = require(TableFolder:FindFirstChild('Merger') :: ModuleScript);



local DSS: DataStoreService = (Services.DSS);
local HTTP: HttpService = (Services.HTTP);

export type DatabaseConfig = {
	DatabaseName:      string,
	PlayerDefaults:    { [string?]: any }?,
	MaxRetries:        number?,
	RetryBaseDelay:    number?,
	UseVersioning:     boolean?,
};

export type DatabaseManagerObject = {
	GetStore:       ((self: DatabaseManagerObject, StoreNameOverride: string?) -> (DataStore)),
	GetData:        ((self: DatabaseManagerObject, Key: (Player | string | number), ForceDefault: boolean?, StoreNameOverride: string?, DefaultOverride: any?) -> (any)),
	SetData:        ((self: DatabaseManagerObject, Key: (Player | string | number), NewData: any, StoreNameOverride: string?) -> (any)),
	UpdateData:     ((self: DatabaseManagerObject, Key: (Player | string | number), TransformCallback: ((any) -> (any)), StoreNameOverride: string?) -> (any)),
	WipeData:       ((self: DatabaseManagerObject, Key: (Player | string | number)) -> (any)),
	ListVersions:   ((self: DatabaseManagerObject, Key: (Player | string | number), SortDirection: Enum.SortDirection?, MinDate: number?, MaxDate: number?, PageSize: number?, StoreNameOverride: string?) -> ({ [number?]: Types.VersionEntry })),
	GetVersion:     ((self: DatabaseManagerObject, Key: (Player | string | number), VersionID: string, StoreNameOverride: string?) -> (any)),
	RestoreVersion: ((self: DatabaseManagerObject, Key: (Player | string | number), VersionID: string, StoreNameOverride: string?) -> (any)),
};

local DatabaseManager: { [string?]: any } = { };
DatabaseManager.__index = DatabaseManager;



local function NormalizeKey(PlayerOrID: (Player | string | number)): (string)
	if (typeof(PlayerOrID) == 'string') then
		return PlayerOrID;
	elseif (typeof(PlayerOrID) == 'number') then
		return tostring(PlayerOrID);
	end

	return tostring((PlayerOrID :: Player).UserId);
end

local function WithRetry<T>(MaxRetries: number, BaseDelay: number, ActionName: string, Operation: (() -> (T))): (boolean, T?)
	local LastError: any = nil;

	for Attempt: number = 1, MaxRetries do
		local Success: boolean, Result: any = pcall(Operation);

		if Success then
			return true, Result;
		end

		LastError = Result;

		if (Attempt < MaxRetries) then
			task.wait(BaseDelay * (2 ^ (Attempt - 1)));
		end
	end

	warn(`[Luau-Systems DatabaseManager] <{ActionName}> failed after {MaxRetries} attempts: {tostring(LastError)}`);

	return false, nil;
end



function DatabaseManager.new(Config: DatabaseConfig): (DatabaseManagerObject)
	local InstanceObject: { [string?]: any } = {
		_DatabaseName   = (Config.DatabaseName),
		_PlayerDefaults = Config.PlayerDefaults and Clone(Config.PlayerDefaults) or { },
		_MaxRetries     = (Config.MaxRetries) or 4,
		_RetryBaseDelay = (Config.RetryBaseDelay) or 0.5,
		_UseVersioning  = ((Config.UseVersioning) ~= false),
	};

	setmetatable(InstanceObject, DatabaseManager);

	return (InstanceObject :: any) :: DatabaseManagerObject;
end

function DatabaseManager.ReturnUserID(PlayerOrID: (Player | string | number)): (string)
	return NormalizeKey(PlayerOrID);
end

function DatabaseManager:GetStore(StoreNameOverride: string?): (DataStore)
	local StoreName: string = ((StoreNameOverride ~= nil) and (StoreNameOverride ~= ''))
		and StoreNameOverride
		or (self._DatabaseName);

	return DSS:GetDataStore(StoreName);
end

function DatabaseManager:SetData(Key: (Player | string | number), NewData: any, StoreNameOverride: string?): (any)
	local ResolvedKey: string = NormalizeKey(Key);
	local DataStoreRef: DataStore = self:GetStore(StoreNameOverride);
	local EncodedPayload: string = HTTP:JSONEncode(NewData);

	local CallSuccess: boolean = WithRetry(self._MaxRetries, self._RetryBaseDelay, `UpdateAsync:{ResolvedKey}`, function(): (any)
		return DataStoreRef:UpdateAsync(ResolvedKey, function(_PreviousValue: any): (string)
			return EncodedPayload;
		end);
	end);

	if not CallSuccess then
		return nil;
	end

	return NewData;
end

function DatabaseManager:UpdateData(
	Key:               (Player | string | number),
	TransformCallback: ((any) -> (any)),
	StoreNameOverride: string?
): (any)
	local ResolvedKey: string = NormalizeKey(Key);
	local DataStoreRef: DataStore = self:GetStore(StoreNameOverride);
	local UpdatedSnapshot: any = nil;

	WithRetry(self._MaxRetries, self._RetryBaseDelay, `TransformAsync:{ResolvedKey}`, function(): (any)
		return DataStoreRef:UpdateAsync(ResolvedKey, function(RawExisting: any): (string?)
			local DecodedExisting: any = nil;

			if ((typeof(RawExisting) == 'string') and (RawExisting ~= '') and (RawExisting ~= 'null')) then
				local DecodeSuccess: boolean, Parsed: any = pcall(function(): (any)
					return HTTP:JSONDecode(RawExisting);
				end);

				if DecodeSuccess then
					DecodedExisting = Parsed;
				end
			elseif (typeof(RawExisting) == 'table') then
				DecodedExisting = RawExisting;
			end

			local NextState: any = TransformCallback(DecodedExisting);

			if (NextState == nil) then
				return nil;
			end

			UpdatedSnapshot = NextState;

			return HTTP:JSONEncode(NextState);
		end);
	end);

	return UpdatedSnapshot;
end

function DatabaseManager:WipeData(Key: (Player | string | number)): (any)
	local ResolvedKey: string = NormalizeKey(Key);
	local FreshData: { [string?]: any } = Clone(self._PlayerDefaults);
	FreshData.ID = ResolvedKey;

	return self:SetData(ResolvedKey, FreshData, nil);
end

function DatabaseManager:GetData(
	Key:               (Player | string | number),
	ForceDefault:      boolean?,
	StoreNameOverride: string?,
	DefaultOverride:   any?
): (any)
	local ResolvedKey: string = NormalizeKey(Key);
	local DataStoreRef: DataStore = self:GetStore(StoreNameOverride);

	if ForceDefault then
		if (DefaultOverride ~= nil) then
			return self:SetData(ResolvedKey, Clone(DefaultOverride), StoreNameOverride);
		end

		return self:WipeData(ResolvedKey);
	end

	local CallSuccess: boolean, StoredRaw: any = WithRetry(self._MaxRetries, self._RetryBaseDelay, `GetAsync:{ResolvedKey}`, function(): (any)
		return DataStoreRef:GetAsync(ResolvedKey);
	end);

	if not CallSuccess then
		return nil;
	end

	if ((StoredRaw == nil) or (StoredRaw == 'null')) then
		if (DefaultOverride ~= nil) then
			return self:SetData(ResolvedKey, Clone(DefaultOverride), StoreNameOverride);
		end

		return self:WipeData(ResolvedKey);
	end

	local Decoded: any = StoredRaw;

	if (typeof(StoredRaw) == 'string') then
		local DecodeSuccess: boolean, Parsed: any = pcall(function(): (any)
			return HTTP:JSONDecode(StoredRaw);
		end);

		if not DecodeSuccess then
			warn(`[Luau-Systems DatabaseManager] Failed to decode JSON for key <{ResolvedKey}>.`);

			return nil;
		end

		Decoded = Parsed;
	end

	if ((not StoreNameOverride or (StoreNameOverride == '')) and (typeof(Decoded) == 'table')) then
		Merge(Decoded, Clone(self._PlayerDefaults), false, true);
	end

	return Decoded;
end

function DatabaseManager:ListVersions(
	Key:               (Player | string | number),
	SortDirection:     Enum.SortDirection?,
	MinDate:           number?,
	MaxDate:           number?,
	PageSize:          number?,
	StoreNameOverride: string?
): ({ [number?]: Types.VersionEntry })
	local ResolvedKey: string = NormalizeKey(Key);
	local DataStoreRef: DataStore = self:GetStore(StoreNameOverride);
	local CollectedVersions: { [number?]: Types.VersionEntry } = { };

	local CallSuccess: boolean, VersionPages: DataStoreVersionPages? = WithRetry(
		self._MaxRetries,
		self._RetryBaseDelay,
		`ListVersions:{ResolvedKey}`,
		function(): (DataStoreVersionPages)
			return DataStoreRef:ListVersionsAsync(
				ResolvedKey,
				SortDirection or (Enum.SortDirection.Descending),
				MinDate,
				MaxDate,
				PageSize or 10
			);
		end
	);

	if (not CallSuccess or not VersionPages) then
		return CollectedVersions;
	end

	local CurrentPage: { [number?]: DataStoreObjectVersionInfo } = (VersionPages :: DataStoreVersionPages):GetCurrentPage();

	for _: number, VersionInfo: DataStoreObjectVersionInfo? in CurrentPage do
		if VersionInfo then
			table.insert(CollectedVersions, {
				Version     = (VersionInfo.Version),
				CreatedTime = (VersionInfo.CreatedTime),
				Deleted     = (VersionInfo.IsDeleted),
			});
		end
	end

	return CollectedVersions;
end

function DatabaseManager:GetVersion(Key: (Player | string | number), VersionID: string, StoreNameOverride: string?): (any)
	local ResolvedKey: string = NormalizeKey(Key);
	local DataStoreRef: DataStore = self:GetStore(StoreNameOverride);

	local CallSuccess: boolean, RawSnapshot: any = WithRetry(
		self._MaxRetries,
		self._RetryBaseDelay,
		`GetVersion:{ResolvedKey}:{VersionID}`,
		function(): (any)
			return DataStoreRef:GetVersionAsync(ResolvedKey, VersionID);
		end
	);

	if (not CallSuccess or (RawSnapshot == nil)) then
		return nil;
	end

	if (typeof(RawSnapshot) == 'string') then
		local DecodeSuccess: boolean, Decoded: any = pcall(function(): (any)
			return HTTP:JSONDecode(RawSnapshot);
		end);

		return DecodeSuccess and Decoded or nil;
	end

	return RawSnapshot;
end

function DatabaseManager:RestoreVersion(Key: (Player | string | number), VersionID: string, StoreNameOverride: string?): (any)
	local SnapshotData: any = self:GetVersion(Key, VersionID, StoreNameOverride);

	if (SnapshotData == nil) then
		warn(`[Luau-Systems DatabaseManager] Cannot restore empty or missing version <{VersionID}> for key <{NormalizeKey(Key)}>.`);

		return nil;
	end

	return self:SetData(Key, SnapshotData, StoreNameOverride);
end



return DatabaseManager :: {
	new:          ((Config: DatabaseConfig) -> (DatabaseManagerObject)),
	ReturnUserID: ((PlayerOrID: (Player | string | number)) -> (string)),
};
