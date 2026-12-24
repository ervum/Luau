--!strict

---> Wires Library.Module.ProximityController to InterfaceController, UniverseIndex zone metadata, and SoundManager music crossfading.

local ZoneController = {
	Name     = 'ZoneController',
	Priority = 50,
};



local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ControllersFolder = LocalPlayer:WaitForChild('PlayerScripts'):WaitForChild('Controllers');
local InterfaceController = require(ControllersFolder:WaitForChild('InterfaceController'));

local Services = Library.Module.Services;
local ProximityController = Library.Module.ProximityController;
local Mathematics = Library.Module.Mathematics;
local Logger = Library.Module.Logger;

local Workspace = Services.Workspace;

local UniverseIndex: { [string]: any }? = Library.Module('UniverseIndex') or Library.Module('Universe');

local ActiveProximityController: any = nil;



local function BuildSongMap(): ({ [string]: (string | Sound) })
	local SongsMap: { [string]: (string | Sound) } = { };

	if not UniverseIndex or (typeof(UniverseIndex.Songs) ~= 'table') then
		return SongsMap;
	end

	for SongKey: any, SongEntry: any in UniverseIndex.Songs do
		local SoundInstance: any = (typeof(SongEntry) == 'table') and SongEntry.Instance or SongEntry;

		if (typeof(SoundInstance) == 'Instance') and SoundInstance:IsA('Sound') then
			SongsMap[tostring(SongKey)] = SoundInstance;
		elseif (typeof(SoundInstance) == 'string') then
			SongsMap[tostring(SongKey)] = SoundInstance;
		end
	end

	return SongsMap;
end

local function ResolveLocationBanner(RegionPart: Instance): ({ string }?)
	if not UniverseIndex then
		return nil;
	end

	local ZoneContainer = RegionPart.Parent;
	local ZoneIndex: number? = ZoneContainer and tonumber(ZoneContainer.Name) or nil;

	if (ZoneIndex == nil) then
		return nil;
	end

	Workspace:SetAttribute('CurrentLocation', ZoneIndex);

	local ZonesTable = UniverseIndex.Zones;
	local ZoneEntry = ZonesTable and (ZonesTable[ZoneIndex] or ZonesTable[ZoneIndex + 1]) or nil;

	if not ZoneEntry then
		return nil;
	end

	local WorldContainer = ZoneContainer and ZoneContainer.Parent or nil;
	local RealmContainer = WorldContainer and WorldContainer.Parent or nil;

	local WorldIndex: number? = WorldContainer and tonumber(WorldContainer.Name) or nil;
	local RealmIndex: number? = RealmContainer and tonumber(RealmContainer.Name) or nil;

	local RealmEntry = (RealmIndex ~= nil) and UniverseIndex.Realms and UniverseIndex.Realms[RealmIndex] or nil;
	local WorldEntry = (WorldIndex ~= nil) and UniverseIndex.Worlds and UniverseIndex.Worlds[WorldIndex] or nil;

	return {
		RealmEntry and RealmEntry.Name or '',
		WorldEntry and WorldEntry.Name or '',
		ZoneEntry.Name or '',
		`{Mathematics.ToOrdinal(ZoneIndex, false)} Trial`,
	};
end



function ZoneController.Start(): ()
	local ActiveWindowManager = InterfaceController.GetWindowManager();

	if not ActiveWindowManager then
		Logger.Warn('WindowManager unavailable; skipping ProximityController startup.', 'ZoneController');

		return;
	end

	ActiveProximityController = ProximityController.New({
		WindowManager        = ActiveWindowManager,
		PollInterval         = 0.2,
		InteractionTag       = 'Interaction Region',
		ZoneTag              = 'Region',
		Songs                = BuildSongMap(),
		CrossfadeDuration    = 2.5,
		LocationResolver     = ResolveLocationBanner,
		OnMissingWindowFound = function(_WindowName: string, _RegionPart: BasePart): ()
			ActiveWindowManager:Notify(
				'Coming Soon...',
				'Come back again later in order to uncover the secrets behind this feature!',
				4.0
			);
		end,
	});

	ActiveProximityController:Start();
end



return ZoneController;