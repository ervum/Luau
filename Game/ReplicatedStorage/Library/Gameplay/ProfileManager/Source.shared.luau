--!strict

---> Session-locked DataStore persistence manager with MessagingService lock handoff, DataStore versioning rollback, Pulse autosave, BadgeService awards, and Lifecycle flush.

local ProfileManager = { };
ProfileManager.__index = ProfileManager;

local ProfileHandleClass = { };
ProfileHandleClass.__index = ProfileHandleClass;



export type VersionEntry = {
	Version:     string,
	CreatedTime: number,
	Deleted:     boolean,
};

export type ProfileManagerConfiguration = {
	StoreName:             string,
	Template:              { [string]: any },
	AutoSaveInterval:      number?,
	LockStaleSeconds:      number?,
	MaximumLoadAttempts:   number?,
	RetryBaseDelaySeconds: number?,
	OnSessionConflict:     ((Key: string) -> ())?,
};

export type ProfileObject = {
	Key:                   string,
	Store:                 any,
	MetaData:              { [string]: any },
	SessionEnded:          any,
	IsActive:              ((self: ProfileObject) -> (boolean)),
	Save:                  ((self: ProfileObject) -> (boolean)),
	SaveAsynchronously:    ((self: ProfileObject) -> (any)),
	Release:               ((self: ProfileObject) -> (boolean)),
	ReleaseAsynchronously: ((self: ProfileObject) -> (any)),
};

export type ProfileManagerObject = {
	Start:                        ((self: ProfileManagerObject) -> (ProfileManagerObject)),
	LoadProfile:                  ((self: ProfileManagerObject, Key: string) -> (ProfileObject?)),
	LoadProfileAsynchronously:    ((self: ProfileManagerObject, Key: string) -> (any)),
	GetProfile:                   ((self: ProfileManagerObject, Key: string) -> (ProfileObject?)),
	ListVersions:                 ((self: ProfileManagerObject, Key: string, SortDirection: Enum.SortDirection?, MinimumDate: number?, MaximumDate: number?, PageSize: number?) -> ({ VersionEntry })),
	ListVersionsAsynchronously:   ((self: ProfileManagerObject, Key: string, SortDirection: Enum.SortDirection?, MinimumDate: number?, MaximumDate: number?, PageSize: number?) -> (any)),
	GetVersion:                   ((self: ProfileManagerObject, Key: string, VersionIdentifier: string) -> ({ [string]: any }?)),
	GetVersionAsynchronously:     ((self: ProfileManagerObject, Key: string, VersionIdentifier: string) -> (any)),
	RestoreVersion:               ((self: ProfileManagerObject, Key: string, VersionIdentifier: string, ForceOverrideLock: boolean?) -> (boolean)),
	RestoreVersionAsynchronously: ((self: ProfileManagerObject, Key: string, VersionIdentifier: string, ForceOverrideLock: boolean?) -> (any)),
	ReleaseAll:                   ((self: ProfileManagerObject) -> ()),
	Destroy:                      ((self: ProfileManagerObject) -> ()),
};

type SessionLockRecord = {
	JobIdentifier:   string,
	PlaceIdentifier: number,
	Timestamp:       number,
};

type StoredEnvelope = {
	SessionLock: SessionLockRecord?,
	Data:        { [string]: any },
	MetaData:    {
		SaveCount:  number,
		LastUpdate: number,
	},
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Table = Library.Module.Table;
local DataConstructor = Library.Module.DataConstructor;
local Serializer = Library.Module.Serializer;
local Signal = Library.Module.Signal;
local Janitor = Library.Module.Janitor;
local Promiser = Library.Module.Promiser;
local Spawner = Library.Module.Spawner;
local Pulse = Library.Module.Pulse;
local Bootstrapper = Library.Module.Bootstrapper;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local BadgeService = Services.BadgeService;
local DataStoreService = Services.DataStoreService;
local MessagingService = Services.MessagingService;
local RunService = Services.RunService;

local CurrentJobIdentifier: string = (game.JobId ~= '') and game.JobId or 'Studio_Local';



local function DecodeEnvelope(RawValue: any): (StoredEnvelope?)
	if (RawValue == nil) or (RawValue == 'null') then
		return nil;
	end

	if (typeof(RawValue) == 'string') then
		local Success: boolean, Decoded: any = Blunderer.Try(Serializer.DecodeJSON, RawValue);

		if Success and (typeof(Decoded) == 'table') then
			return Decoded;
		end

		return nil;
	end

	if (typeof(RawValue) == 'table') then
		return RawValue;
	end

	return nil;
end



function ProfileHandleClass:IsActive(): (boolean)
	return self._Active;
end

function ProfileHandleClass:Save(): (boolean)
	if not self._Active then
		return false;
	end

	return self._Manager:_WriteProfile(self, false);
end

function ProfileHandleClass:SaveAsynchronously(): (any)
	return Spawner.Run(function(): (boolean)
		local Saved: boolean = self:Save();

		if not Saved then
			error(`[ProfileManager] Failed to save profile '{self.Key}'.`);
		end

		return true;
	end);
end

function ProfileHandleClass:Release(): (boolean)
	if not self._Active then
		return false;
	end

	self._Active = false;
	self._Manager._ActiveProfiles[self.Key] = nil;

	local Saved: boolean = self._Manager:_WriteProfile(self, true);

	self.SessionEnded:Fire();
	self.SessionEnded:Destroy();
	self.Store:Destroy();

	return Saved;
end

function ProfileHandleClass:ReleaseAsynchronously(): (any)
	return Spawner.Run(function(): (boolean)
		return self:Release();
	end);
end

function ProfileManager.New(Configuration: ProfileManagerConfiguration): (ProfileManagerObject)
	Ensurer.Rules({
		{ Configuration, 'table' },
		{ Configuration.StoreName, 'string' },
		{ Configuration.Template, 'table' },
		{ Configuration.AutoSaveInterval, 'number?' },
		{ Configuration.LockStaleSeconds, 'number?' },
	});

	local InstanceObject = {
		_Configuration    = Configuration,
		_Template         = Table.Clone(Configuration.Template),
		_DataStore        = DataStoreService:GetDataStore(Configuration.StoreName),
		_ReleaseTopic     = `SiliconProfileRelease_{Configuration.StoreName}`,
		_AutoSaveInterval = Configuration.AutoSaveInterval or 300.0,
		_LockStaleSeconds = Configuration.LockStaleSeconds or 1800.0,
		_MaximumAttempts  = Configuration.MaximumLoadAttempts or 6,
		_RetryBaseDelay   = Configuration.RetryBaseDelaySeconds or 1.0,
		_ActiveProfiles   = { } :: { [string]: any },
		_Janitor          = Janitor.New(),
		_Started          = false,
		_Destroyed        = false,
	};

	setmetatable(InstanceObject, ProfileManager);

	return (InstanceObject :: any) :: ProfileManagerObject;
end

function ProfileManager.AwardBadge(TargetPlayer: Player, BadgeIdentifier: number): (boolean)
	Ensurer.Rules({
		{ TargetPlayer, 'Player', 'IsA' },
		{ BadgeIdentifier, 'number' },
	});

	if (BadgeIdentifier <= 0) then
		return false;
	end

	local UserIdentifier: number = TargetPlayer.UserId;

	local InformationSuccess: boolean, BadgeInformation: any = Blunderer.Try(function(): (any)
		return BadgeService:GetBadgeInfoAsync(BadgeIdentifier);
	end);

	if not InformationSuccess or not BadgeInformation or not BadgeInformation.IsEnabled then
		return false;
	end

	local OwnedSuccess: boolean, AlreadyOwned: any = Blunderer.Try(function(): (boolean)
		return BadgeService:UserHasBadgeAsync(UserIdentifier, BadgeIdentifier);
	end);

	if not OwnedSuccess or AlreadyOwned then
		return false;
	end

	local AwardSuccess: boolean = Blunderer.Try(function(): (boolean)
		return BadgeService:AwardBadge(UserIdentifier, BadgeIdentifier);
	end);

	return AwardSuccess;
end

function ProfileManager.AwardBadgeAsynchronously(TargetPlayer: Player, BadgeIdentifier: number): (any)
	return Spawner.Run(function(): (boolean)
		return ProfileManager.AwardBadge(TargetPlayer, BadgeIdentifier);
	end);
end

function ProfileManager:_WriteProfile(Profile: any, ReleaseLock: boolean): (boolean)
	if Profile._IsMockSession then
		return true;
	end

	local SnapshotData = Profile.Store:Snapshot();
	local MaximumAttempts: number = 3;

	for Attempt: number = 1, MaximumAttempts do
		local LockLost: boolean = false;

		local Success: boolean, CallError: any = pcall(function(): ()
			self._DataStore:UpdateAsync(Profile.Key, function(RawExisting: any): (string?)
				local Existing: StoredEnvelope? = DecodeEnvelope(RawExisting);

				if Existing and Existing.SessionLock and (Existing.SessionLock.JobIdentifier ~= CurrentJobIdentifier) then
					LockLost = true;

					return nil;
				end

				local PreviousSaveCount: number = (Existing and Existing.MetaData) and Existing.MetaData.SaveCount or 0;
				local NextMetaData = {
					SaveCount  = (PreviousSaveCount + 1),
					LastUpdate = os.time(),
				};

				Profile.MetaData = NextMetaData;

				local NextEnvelope: StoredEnvelope = {
					SessionLock = ReleaseLock and nil or {
						JobIdentifier   = CurrentJobIdentifier,
						PlaceIdentifier = game.PlaceId,
						Timestamp       = os.time(),
					},
					Data     = SnapshotData,
					MetaData = NextMetaData,
				};

				return Serializer.EncodeJSON(NextEnvelope);
			end);
		end);

		if LockLost then
			Logger.Warn(`Session lock lost for key '{Profile.Key}'; aborting overwrite.`, 'ProfileManager');

			return false;
		end

		if Success then
			return true;
		end

		Logger.Warn(`Write attempt {Attempt}/{MaximumAttempts} failed for '{Profile.Key}': {tostring(CallError)}`, 'ProfileManager');

		if (Attempt < MaximumAttempts) then
			task.wait(self._RetryBaseDelay * Attempt);
		end
	end

	Logger.Warn(`Failed to write profile '{Profile.Key}' after {MaximumAttempts} attempts.`, 'ProfileManager');

	return false;
end

function ProfileManager:Start(): (ProfileManagerObject)
	if self._Destroyed or self._Started then
		return (self :: any) :: ProfileManagerObject;
	end

	self._Started = true;

	local SubscriptionSuccess: boolean, SubscriptionConnection: any = Blunderer.Try(function(): (RBXScriptConnection)
		return MessagingService:SubscribeAsync(self._ReleaseTopic, function(Message: any): ()
			local Payload: any = (typeof(Message) == 'table') and Message.Data or nil;

			if (typeof(Payload) ~= 'table') then return end
			if (Payload.RequesterJob == CurrentJobIdentifier) then return end

			local TargetKey: any = Payload.Key;
			local ActiveProfile = (typeof(TargetKey) == 'string') and self._ActiveProfiles[TargetKey] or nil;

			if ActiveProfile and ActiveProfile:IsActive() then
				task.spawn(function(): ()
					ActiveProfile:Release();

					if self._Configuration.OnSessionConflict then
						Blunderer.Try(self._Configuration.OnSessionConflict, TargetKey);
					end
				end);
			end
		end);
	end);

	if SubscriptionSuccess and SubscriptionConnection then
		self._Janitor:Add(SubscriptionConnection, 'Disconnect');
	end

	local AutoSaveHandle = Pulse.Start({
		Method = function(): ()
			for _: string, ActiveProfile in table.clone(self._ActiveProfiles) do
				if ActiveProfile:IsActive() then
					task.spawn(function(): ()
						ActiveProfile:Save();
					end);
				end
			end
		end,
		Await      = self._AutoSaveInterval,
		SignalType = 'Heartbeat',
	});

	self._Janitor:Add(AutoSaveHandle, 'Stop');

	local DisconnectClose = Bootstrapper.OnClose(function(): ()
		self:ReleaseAll();
	end, {
		Name        = `ProfileManager_{self._Configuration.StoreName}`,
		Priority    = 100,
		RunInStudio = true,
	});

	self._Janitor:Add(DisconnectClose, true);

	return (self :: any) :: ProfileManagerObject;
end

function ProfileManager:LoadProfileAsynchronously(Key: string): (any)
	return Spawner.Run(function(): (ProfileObject)
		local Loaded = self:LoadProfile(Key);

		if not Loaded then
			error(`[ProfileManager] Unable to claim session lock for profile '{Key}'.`);
		end

		return Loaded;
	end);
end

function ProfileManager:LoadProfile(Key: string): (ProfileObject?)
	Ensurer.Rules({
		{ Key, 'string' },
	});

	if self._Destroyed then
		return nil;
	end

	if self._ActiveProfiles[Key] then
		return self._ActiveProfiles[Key];
	end

	if not self._Started then
		self:Start();
	end

	local UseStudioMock: boolean = RunService:IsStudio() and (game.PlaceId <= 0);
	local ClaimedEnvelope: StoredEnvelope? = nil;
	local RequestedRemoteRelease: boolean = false;
	local LastError: any = nil;

	if not UseStudioMock then
		for Attempt: number = 1, self._MaximumAttempts do
			local LockedByOther: boolean = false;

			local CallSuccess: boolean, CallError: any = pcall(function(): ()
				self._DataStore:UpdateAsync(Key, function(RawExisting: any): (string?)
					local Existing: StoredEnvelope? = DecodeEnvelope(RawExisting);
					local NowUnix: number = os.time();

					if Existing and Existing.SessionLock and (Existing.SessionLock.JobIdentifier ~= CurrentJobIdentifier) then
						local LockAge: number = (NowUnix - (Existing.SessionLock.Timestamp or 0));
						local IsPreviousStudioLock: boolean = RunService:IsStudio()
							and (typeof(Existing.SessionLock.JobIdentifier) == 'string')
							and (string.sub(Existing.SessionLock.JobIdentifier, 1, 7) == 'Studio_');

						if not IsPreviousStudioLock and (LockAge < self._LockStaleSeconds) then
							LockedByOther = true;

							return nil;
						end
					end

					local ResolvedData: { [string]: any } = Existing and Existing.Data or Table.Clone(self._Template);
					Table.Merge(ResolvedData, Table.Clone(self._Template), false, true);

					local NextMetaData = {
						SaveCount  = (Existing and Existing.MetaData) and Existing.MetaData.SaveCount or 0,
						LastUpdate = NowUnix,
					};

					local NextEnvelope: StoredEnvelope = {
						SessionLock = {
							JobIdentifier   = CurrentJobIdentifier,
							PlaceIdentifier = game.PlaceId,
							Timestamp       = NowUnix,
						},
						Data     = ResolvedData,
						MetaData = NextMetaData,
					};

					ClaimedEnvelope = NextEnvelope;

					return Serializer.EncodeJSON(NextEnvelope);
				end);
			end);

			if CallSuccess and ClaimedEnvelope then break end

			LastError = CallError;

			---> In Studio, immediately fall back to a mock profile if API Services are disabled.
			if RunService:IsStudio() and not CallSuccess and (string.find(tostring(CallError), '403') or string.find(tostring(CallError), 'Studio access') or string.find(tostring(CallError), 'not allowed')) then
				UseStudioMock = true;

				break;
			end

			if LockedByOther and not RequestedRemoteRelease and not RunService:IsStudio() then
				RequestedRemoteRelease = true;

				Blunderer.Try(function(): ()
					MessagingService:PublishAsync(self._ReleaseTopic, {
						Key          = Key,
						RequesterJob = CurrentJobIdentifier,
					});
				end);
			end

			if (Attempt < self._MaximumAttempts) then
				task.wait(self._RetryBaseDelay * (1.5 ^ (Attempt - 1)));
			end
		end
	end

	if UseStudioMock then
		Logger.Warn(`Using in-memory Studio mock profile for '{Key}' (unpublished place or Studio API access disabled).`, 'ProfileManager');

		ClaimedEnvelope = {
			SessionLock = nil,
			Data        = Table.Clone(self._Template),
			MetaData    = {
				SaveCount  = 0,
				LastUpdate = os.time(),
			},
		};
	end

	if not ClaimedEnvelope then
		Logger.Warn(`Unable to claim session lock for profile '{Key}': {tostring(LastError)}`, 'ProfileManager');

		return nil;
	end

	local ProfileObject = {
		Key            = Key,
		Store          = DataConstructor.New(self._Template, ClaimedEnvelope.Data),
		MetaData       = ClaimedEnvelope.MetaData,
		SessionEnded   = Signal.New(),
		_Manager       = self,
		_Active        = true,
		_IsMockSession = UseStudioMock,
	};

	setmetatable(ProfileObject, ProfileHandleClass);
	self._ActiveProfiles[Key] = ProfileObject;

	return (ProfileObject :: any) :: ProfileObject;
end

function ProfileManager:GetProfile(Key: string): (ProfileObject?)
	return self._ActiveProfiles[Key];
end

function ProfileManager:ListVersions(
	Key:           string,
	SortDirection: Enum.SortDirection?,
	MinimumDate:   number?,
	MaximumDate:   number?,
	PageSize:      number?
): ({ VersionEntry })
	Ensurer.Rules({
		{ Key, 'string' },
		{ MinimumDate, 'number?' },
		{ MaximumDate, 'number?' },
		{ PageSize, 'number?' },
	});

	local CollectedVersions: { VersionEntry } = { };

	local CallSuccess: boolean, VersionPages: any = Blunderer.Try(function(): (DataStoreVersionPages)
		return self._DataStore:ListVersionsAsync(
			Key,
			SortDirection or Enum.SortDirection.Descending,
			MinimumDate,
			MaximumDate,
			PageSize or 10
		);
	end);

	if not CallSuccess or not VersionPages then
		return CollectedVersions;
	end

	for _: number, VersionInformation: DataStoreObjectVersionInfo in VersionPages:GetCurrentPage() do
		table.insert(CollectedVersions, {
			Version     = VersionInformation.Version,
			CreatedTime = VersionInformation.CreatedTime,
			Deleted     = VersionInformation.IsDeleted,
		});
	end

	return CollectedVersions;
end

function ProfileManager:ListVersionsAsynchronously(
	Key:           string,
	SortDirection: Enum.SortDirection?,
	MinimumDate:   number?,
	MaximumDate:   number?,
	PageSize:      number?
): (any)
	return Spawner.Run(function(): ({ VersionEntry })
		return self:ListVersions(Key, SortDirection, MinimumDate, MaximumDate, PageSize);
	end);
end

function ProfileManager:GetVersion(Key: string, VersionIdentifier: string): ({ [string]: any }?)
	Ensurer.Rules({
		{ Key, 'string' },
		{ VersionIdentifier, 'string' },
	});

	local CallSuccess: boolean, RawSnapshot: any = Blunderer.Try(function(): (any)
		return self._DataStore:GetVersionAsync(Key, VersionIdentifier);
	end);

	if not CallSuccess or (RawSnapshot == nil) then
		return nil;
	end

	local Envelope: StoredEnvelope? = DecodeEnvelope(RawSnapshot);

	if not Envelope then
		return nil;
	end

	return Envelope.Data or Envelope;
end

function ProfileManager:GetVersionAsynchronously(Key: string, VersionIdentifier: string): (any)
	return Spawner.Run(function(): ({ [string]: any })
		local Snapshot = self:GetVersion(Key, VersionIdentifier);

		if not Snapshot then
			error(`[ProfileManager] Version '{VersionIdentifier}' not found for key '{Key}'.`);
		end

		return Snapshot;
	end);
end

function ProfileManager:RestoreVersion(Key: string, VersionIdentifier: string, ForceOverrideLock: boolean?): (boolean)
	Ensurer.Rules({
		{ Key, 'string' },
		{ VersionIdentifier, 'string' },
		{ ForceOverrideLock, 'boolean?' },
	});

	local SnapshotData = self:GetVersion(Key, VersionIdentifier);

	if not SnapshotData then
		Logger.Warn(`Cannot restore empty or missing version <{VersionIdentifier}> for key <{Key}>.`, 'ProfileManager');

		return false;
	end

	local ActiveProfile = self._ActiveProfiles[Key];

	if ActiveProfile and ActiveProfile:IsActive() then
		ActiveProfile.Store:LoadSerialized(SnapshotData);

		return ActiveProfile:Save();
	end

	local BlockedByLock: boolean = false;
	local WriteSuccess: boolean = Blunderer.Try(function(): ()
		self._DataStore:UpdateAsync(Key, function(RawExisting: any): (string?)
			local Existing: StoredEnvelope? = DecodeEnvelope(RawExisting);

			if not ForceOverrideLock and Existing and Existing.SessionLock then
				local LockAge: number = (os.time() - (Existing.SessionLock.Timestamp or 0));

				if (LockAge < self._LockStaleSeconds) then
					BlockedByLock = true;

					return nil;
				end
			end

			local PreviousSaveCount: number = (Existing and Existing.MetaData) and Existing.MetaData.SaveCount or 0;
			local RestoredData = Table.Clone(SnapshotData);
			Table.Merge(RestoredData, Table.Clone(self._Template), false, true);

			local RestoredEnvelope: StoredEnvelope = {
				SessionLock = nil,
				Data        = RestoredData,
				MetaData    = {
					SaveCount  = (PreviousSaveCount + 1),
					LastUpdate = os.time(),
				},
			};

			return Serializer.EncodeJSON(RestoredEnvelope);
		end);
	end);

	if BlockedByLock then
		Logger.Warn(`Cannot restore version <{VersionIdentifier}> for '{Key}': profile is actively locked by another server.`, 'ProfileManager');

		return false;
	end

	return WriteSuccess;
end

function ProfileManager:RestoreVersionAsynchronously(Key: string, VersionIdentifier: string, ForceOverrideLock: boolean?): (any)
	return Spawner.Run(function(): (boolean)
		local Restored: boolean = self:RestoreVersion(Key, VersionIdentifier, ForceOverrideLock);

		if not Restored then
			error(`[ProfileManager] Failed to restore version '{VersionIdentifier}' for key '{Key}'.`);
		end

		return true;
	end);
end

function ProfileManager:ReleaseAll(): ()
	local ReleasePromises: { any } = { };

	for _: string, ActiveProfile in table.clone(self._ActiveProfiles) do
		local ReleasePromise = Promiser.Try(function(): ()
			ActiveProfile:Release();
		end);

		table.insert(ReleasePromises, ReleasePromise);
	end

	if (#ReleasePromises > 0) then
		Promiser.AllSettled(ReleasePromises):Await();
	end
end

function ProfileManager:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:ReleaseAll();
	self._Janitor:Destroy();
end



return ProfileManager;