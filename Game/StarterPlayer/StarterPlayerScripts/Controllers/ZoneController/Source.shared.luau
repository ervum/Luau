--!strict

---> Constructor.Controller wiring ProximityController to InterfaceController, UniverseIndex zone metadata, SoundManager music crossfading, and per-player 3D Zone Gate unlocking.

type TrackedGateEntry = {
	GateIndex:           number,
	TargetZoneIndex:     number,
	SurfaceGui:          SurfaceGui,
	GatePart:            BasePart?,
	DefaultTransparency: number,
};



local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ControllersFolder = LocalPlayer:WaitForChild('PlayerScripts'):WaitForChild('Controllers');
local ClientDataController = require(ControllersFolder:WaitForChild('ClientDataController'));
local InterfaceController = require(ControllersFolder:WaitForChild('InterfaceController'));

local Constructor = Library.Module.Constructor;
local Services = Library.Module.Services;
local Registry = Library.Module.Registry;
local ProximityController = Library.Module.ProximityController;
local SoundManager = Library.Module.SoundManager;
local TweenManager = Library.Module.TweenManager;
local Blink = Library.Module.Blink;
local Debouncer = Library.Module.Debouncer;
local Observer = Library.Module.Observer;
local Mathematics = Library.Module.Mathematics;
local Blunderer = Library.Module.Blunderer;
local Logger = Library.Module.Logger;

local Workspace = Services.Workspace;

local UniverseIndex: { [string]: any }? = Library.Module('UniverseIndex') or Library.Module('Universe');

local GateClickCooldownSeconds: number = 0.5;

local LastRealmIndex: number? = nil;
local LastWorldIndex: number? = nil;
local HighestUnlockedZone: number = 0;

local ActiveProximityController: any = nil;
local UnlockZoneEndpoint: any = nil;
local GateClickDebounce: any = nil;
local TrackedGates: { [SurfaceGui]: TrackedGateEntry } = { };



local function ResolveHierarchyIndices(RegionPart: Instance): (number?, number?, number?)
	local ZoneContainer = RegionPart.Parent;
	local WorldContainer = ZoneContainer and ZoneContainer.Parent or nil;
	local RealmContainer = WorldContainer and WorldContainer.Parent or nil;

	local ZoneIndex: number? = ZoneContainer and tonumber(ZoneContainer.Name) or nil;
	local WorldIndex: number? = WorldContainer and tonumber(WorldContainer.Name) or nil;
	local RealmIndex: number? = RealmContainer and tonumber(RealmContainer.Name) or nil;

	return RealmIndex, WorldIndex, ZoneIndex;
end

local function LookupEntryByIndex(CategoryTable: any, TargetIndex: number?): (any?)
	if (typeof(CategoryTable) ~= 'table') or (TargetIndex == nil) then
		return nil;
	end

	local DirectEntry = CategoryTable[TargetIndex];

	if (typeof(DirectEntry) == 'table') and ((DirectEntry.Index == nil) or (DirectEntry.Index == TargetIndex)) then
		return DirectEntry;
	end

	for _: any, Candidate in CategoryTable do
		if (typeof(Candidate) == 'table') and (Candidate.Index == TargetIndex) then
			return Candidate;
		end
	end

	return nil;
end

local function LookupZoneEntry(RealmIndex: number?, WorldIndex: number?, ZoneIndex: number?): (any?)
	if not UniverseIndex or (ZoneIndex == nil) then
		return nil;
	end

	local ZonesTable = UniverseIndex.Zones;

	if not ZonesTable then
		return nil;
	end

	if (RealmIndex ~= nil) and (WorldIndex ~= nil) then
		local CompositeKey: string = `{RealmIndex}.{WorldIndex}.{ZoneIndex}`;

		if ZonesTable[CompositeKey] then
			return ZonesTable[CompositeKey];
		end
	end

	return LookupEntryByIndex(ZonesTable, ZoneIndex);
end

local function ResolveZoneSong(RegionPart: Instance, SongsMap: { [string]: (string | Sound) }): ((string | Sound)?)
	local SongAttribute = RegionPart:GetAttribute('Song');

	if (SongAttribute ~= nil) then
		local FromAttribute = SongsMap[tostring(SongAttribute)];

		if FromAttribute then
			return FromAttribute;
		end
	end

	local RealmIndex, WorldIndex, ZoneIndex = ResolveHierarchyIndices(RegionPart);
	local ZoneEntry = LookupZoneEntry(RealmIndex, WorldIndex, ZoneIndex);

	if ZoneEntry and (ZoneEntry.Song ~= nil) then
		return SongsMap[tostring(ZoneEntry.Song)];
	end

	return nil;
end

local function ResolveLocationBanner(RegionPart: Instance): ({ string }?)
	if not UniverseIndex then
		return nil;
	end

	local RealmIndex, WorldIndex, ZoneIndex = ResolveHierarchyIndices(RegionPart);

	if (ZoneIndex == nil) then
		return nil;
	end

	Workspace:SetAttribute('CurrentRealm', RealmIndex or 0);
	Workspace:SetAttribute('CurrentWorld', WorldIndex or 0);
	Workspace:SetAttribute('CurrentLocation', ZoneIndex);

	local ZoneEntry = LookupZoneEntry(RealmIndex, WorldIndex, ZoneIndex);

	if not ZoneEntry then
		return nil;
	end

	local Subtitle: string = (ZoneIndex > 0)
		and `{Mathematics.ToOrdinal(ZoneIndex, false)} Trial`
		or ((ZoneIndex == 0) and 'Safe Haven' or 'Hidden Area');

	local Lines: { string } = { };

	---> Only prepend Realm / World when entering a new Realm or World so zone titles appear immediately.
	if (RealmIndex ~= LastRealmIndex) or (WorldIndex ~= LastWorldIndex) then
		LastRealmIndex = RealmIndex;
		LastWorldIndex = WorldIndex;

		local RealmEntry = LookupEntryByIndex(UniverseIndex.Realms, RealmIndex);
		local WorldEntry = LookupEntryByIndex(UniverseIndex.Worlds, WorldIndex);

		if RealmEntry or WorldEntry then
			table.insert(Lines, RealmEntry and RealmEntry.Name or '');
			table.insert(Lines, WorldEntry and WorldEntry.Name or '');
		end
	end

	table.insert(Lines, ZoneEntry.Name or '');
	table.insert(Lines, Subtitle);

	return Lines;
end

local function BuildSongMap(): ({ [string]: (string | Sound) })
	local SongsMap: { [string]: (string | Sound) } = { };

	if not UniverseIndex or (typeof(UniverseIndex.Songs) ~= 'table') then
		return SongsMap;
	end

	for SongKey: any, SongEntry: any in UniverseIndex.Songs do
		local ResolvedKey: string = (typeof(SongEntry) == 'table' and SongEntry.Index ~= nil)
			and tostring(SongEntry.Index)
			or tostring(SongKey);
		local SoundInstance: any = (typeof(SongEntry) == 'table') and SongEntry.Instance or SongEntry;

		if (typeof(SoundInstance) == 'Instance') and SoundInstance:IsA('Sound') then
			SongsMap[ResolvedKey] = SoundInstance;
		elseif (typeof(SoundInstance) == 'string') then
			SongsMap[ResolvedKey] = SoundInstance;
		end
	end

	return SongsMap;
end

local function ApplyGateVisualState(Entry: TrackedGateEntry, IsUnlocked: boolean, Animate: boolean): ()
	Entry.SurfaceGui.Enabled = not IsUnlocked;

	local GatePart = Entry.GatePart;

	if not GatePart or not GatePart.Parent then return end

	GatePart.CanCollide = not IsUnlocked;
	GatePart.CanTouch = not IsUnlocked;

	for _: number, Descendant in GatePart:GetDescendants() do
		if Descendant:IsA('ParticleEmitter') then
			Descendant.Enabled = not IsUnlocked;
		end
	end

	local TargetTransparency: number = IsUnlocked and 1.0 or Entry.DefaultTransparency;

	if Animate then
		TweenManager.Raw.Play(GatePart, { Transparency = TargetTransparency }, 0.45);
	else
		GatePart.Transparency = TargetTransparency;
	end
end

local function RefreshAllGates(Animate: boolean): ()
	for _: SurfaceGui, Entry in TrackedGates do
		local IsUnlocked: boolean = (HighestUnlockedZone >= Entry.TargetZoneIndex);
		ApplyGateVisualState(Entry, IsUnlocked, Animate);
	end
end

local function CountTrackedGates(): (number)
	local Count: number = 0;

	for _: SurfaceGui in TrackedGates do
		Count += 1;
	end

	return Count;
end

local function BindGateSurfaceGui(ControllerJanitor: any, GateGui: Instance): ((() -> ())?)
	if not GateGui:IsA('SurfaceGui') or TrackedGates[GateGui] then
		return nil;
	end

	if (GateGui:GetAttribute('ID') ~= 'Gate') then
		return nil;
	end

	local GateIndex: number? = tonumber(GateGui.Name);

	if (GateIndex == nil) then
		return nil;
	end

	local Adornee = GateGui.Adornee;
	local GatePart: BasePart? = (Adornee and Adornee:IsA('BasePart')) and Adornee or nil;
	local TargetZoneIndex: number = (GateIndex + 1);

	local Entry: TrackedGateEntry = {
		GateIndex           = GateIndex,
		TargetZoneIndex     = TargetZoneIndex,
		SurfaceGui          = GateGui,
		GatePart            = GatePart,
		DefaultTransparency = GatePart and GatePart.Transparency or 0.9,
	};

	TrackedGates[GateGui] = Entry;
	ApplyGateVisualState(Entry, (HighestUnlockedZone >= TargetZoneIndex), false);

	local GateJanitor = ControllerJanitor:CreateChild();
	local BuyButton = GateGui:FindFirstChild('02. Buy', true) or GateGui:FindFirstChild('Buy', true);

	if BuyButton and BuyButton:IsA('GuiButton') then
		GateJanitor:Add(BuyButton.Activated:Connect(function(): ()
			if not GateClickDebounce or GateClickDebounce.Raw:Check(tostring(TargetZoneIndex), GateClickCooldownSeconds) then
				return;
			end

			if UnlockZoneEndpoint then
				UnlockZoneEndpoint:FireServer(TargetZoneIndex);
			end
		end), 'Disconnect');
	end

	return function(): ()
		GateJanitor:Destroy();
		TrackedGates[GateGui] = nil;
	end;
end

local function BindZoneGates(Controller: any): ()
	Controller._Scope:Spawn(function(): ()
		local Success: boolean, Endpoint: any = Blunderer.Try(function(): (any)
			return Blink.Define({
				Name   = 'UnlockZone',
				Schema = { 'UInt16' },
			});
		end);

		if Success and Endpoint then
			UnlockZoneEndpoint = Endpoint;

			Controller._Janitor:Add(Endpoint:OnClientEvent(function(UnlockedZoneIndex: number, DidUnlock: boolean?): ()
				if (DidUnlock == false) or (typeof(UnlockedZoneIndex) ~= 'number') then return end

				if (UnlockedZoneIndex > HighestUnlockedZone) then
					HighestUnlockedZone = UnlockedZoneIndex;
					RefreshAllGates(true);

					local UnlockSound = Library.Instance('ZoneUnlock', nil, 'Sound');

					if UnlockSound and UnlockSound:IsA('Sound') then
						SoundManager.PlayOneShot(UnlockSound, { Bus = 'Effects' });
					end
				end
			end), 'Disconnect');
		end
	end);

	Controller._Janitor:Add(ClientDataController.OnChanged('Statistics.Zone', function(NewZoneValue: any): ()
		local ResolvedZone: number = tonumber(NewZoneValue) or 0;

		if (ResolvedZone ~= HighestUnlockedZone) then
			HighestUnlockedZone = ResolvedZone;
			RefreshAllGates(false);
		end
	end), true);

	local ControllerJanitor = Controller._Janitor;
	local PlayerGui = LocalPlayer:WaitForChild('PlayerGui');
	ControllerJanitor:Add(Observer.ObserveTag('UIModifiable', function(GateGui: Instance): ((() -> ())?)
		return BindGateSurfaceGui(ControllerJanitor, GateGui);
	end, { PlayerGui }), true);

	local function WatchGatesFolder(GatesFolder: Instance): ()
		for _: number, Child in GatesFolder:GetChildren() do
			local Cleanup = BindGateSurfaceGui(ControllerJanitor, Child);

			if Cleanup then
				ControllerJanitor:Add(Cleanup, true);
			end
		end

		ControllerJanitor:Add(GatesFolder.ChildAdded:Connect(function(AddedChild: Instance): ()
			local Cleanup = BindGateSurfaceGui(ControllerJanitor, AddedChild);

			if Cleanup then
				ControllerJanitor:Add(Cleanup, true);
			end
		end), 'Disconnect');
	end

	local ThreeDGUIs = PlayerGui:FindFirstChild('3D GUIs');
	local ExistingGates = ThreeDGUIs and ThreeDGUIs:FindFirstChild('Gates') or nil;

	if ExistingGates then
		WatchGatesFolder(ExistingGates);
	end
end



local ZoneController = Constructor.Controller({
	Name     = 'ZoneController',
	Priority = 50,

	ComputedProperties = {
		HighestUnlockedZone = function(_self: any): (number)
			return HighestUnlockedZone;
		end,
		TrackedGateCount = function(_self: any): (number)
			return CountTrackedGates();
		end,
	},

	Initialize = function(_self: any): ()
		GateClickDebounce = Debouncer.New();
	end,

	Start = function(self: any): ()
		BindZoneGates(self);

		local ActiveWindowManager = InterfaceController.GetWindowManager();

		if not ActiveWindowManager then
			Logger.Warn('WindowManager unavailable; skipping ProximityController startup.', 'ZoneController');

			return;
		end

		local SongsMap = BuildSongMap();

		ActiveProximityController = ProximityController.New({
			WindowManager        = ActiveWindowManager,
			PollInterval         = 0.03,
			ZonePollInterval     = 0.2,
			InteractionTag       = 'Interaction Region',
			ZoneTag              = 'Region',
			AutoOpenThreshold    = 0.75,
			Songs                = SongsMap,
			CrossfadeDuration    = 2.5,
			SongResolver         = function(ZonePart: Instance): ((string | Sound)?)
				return ResolveZoneSong(ZonePart, SongsMap);
			end,
			LocationResolver     = ResolveLocationBanner,
			OnMissingWindowFound = function(_WindowName: string, _RegionInstance: Instance): ()
				ActiveWindowManager:Notify(
					'Coming Soon...',
					'Come back again later in order to uncover the secrets behind this feature!',
					4.0
				);
			end,
		}):Start();

		self._Janitor:Add(ActiveProximityController, 'Destroy');
	end,

	Shutdown = function(_self: any): ()
		ActiveProximityController = nil;
		UnlockZoneEndpoint = nil;
		table.clear(TrackedGates);

		if GateClickDebounce then
			GateClickDebounce:Clear();
			GateClickDebounce = nil;
		end
	end,
});

Registry.Register('ZoneController', {
	Query = function(): ({ HighestUnlockedZone: number, TrackedGateCount: number })
		return {
			HighestUnlockedZone = HighestUnlockedZone,
			TrackedGateCount    = CountTrackedGates(),
		};
	end,
	Properties = {
		Count = CountTrackedGates,
		HighestUnlockedZone = function(): (number)
			return HighestUnlockedZone;
		end,
	},
});



return ZoneController;
