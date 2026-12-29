--!strict

---> Constructor.Service resolving the migration PlaceId concurrently during Start() and launching SoftShutdownService wired to DataService.ReleaseAll and Bootstrapper.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local ServerScriptService = game:GetService('ServerScriptService');

local Library = require(ReplicatedStorage.Library);
local DataService = require(ServerScriptService:WaitForChild('Services'):WaitForChild('DataService'));

local Constructor = Library.Module.Constructor;
local Services = Library.Module.Services;
local Registry = Library.Module.Registry;
local Settings = Library.Module.Settings;
local SoftShutdownService = Library.Module.SoftShutdownService;
local Stocker = Library.Module.Stocker;
local Blunderer = Library.Module.Blunderer;
local Logger = Library.Module.Logger;

local AssetService = Services.AssetService;
local ShutdownSettings = Settings.ShutdownSettings;

local NotifyRemote: RemoteEvent? = nil;
local ActiveService: any = nil;



local function ResolvePlaceIdentifierByName(TargetName: string): (number?)
	local Success: boolean, Pages: any = Blunderer.Try(function(): (any)
		return AssetService:GetGamePlacesAsync();
	end);

	if not Success or not Pages then
		return nil;
	end

	while true do
		for _: number, PlaceInformation: any in Pages:GetCurrentPage() do
			if (PlaceInformation.Name == TargetName) then
				return PlaceInformation.PlaceId;
			end
		end

		if Pages.IsFinished then break end

		local AdvanceSuccess: boolean = Blunderer.Try(function(): ()
			Pages:AdvanceToNextPageAsync();
		end);

		if not AdvanceSuccess then break end
	end

	return nil;
end

local function EnsureNotifyRemote(): (RemoteEvent)
	local Existing = Library.Communication('NotifyRemote');

	if Existing and Existing:IsA('RemoteEvent') then
		return Existing;
	end

	local ExistingFolder = ReplicatedStorage:FindFirstChild('Remotes');

	if ExistingFolder then
		return Stocker.Build(Stocker('RemoteEvent', { Name = 'NotifyRemote' }), ExistingFolder) :: RemoteEvent;
	end

	local _Folder, References = Stocker.Build(
		Stocker('Folder', { Name = 'Remotes' }, {
			NotifyRemote = Stocker('RemoteEvent', { Reference = 'NotifyRemote' }),
		}),
		ReplicatedStorage
	);

	return References.NotifyRemote :: RemoteEvent;
end



local SoftShutdownRunner = Constructor.Service({
	Name     = 'SoftShutdownRunner',
	Priority = 50,

	ComputedProperties = {
		Active = function(_self: any): (boolean)
			return (ActiveService ~= nil);
		end,
		NotifyRemote = function(_self: any): (RemoteEvent?)
			return NotifyRemote;
		end,
	},

	Initialize = function(_self: any): ()
		NotifyRemote = EnsureNotifyRemote();
	end,

	Start = function(self: any): ()
		local MigrationPlaceIdentifier: number = ResolvePlaceIdentifierByName(ShutdownSettings.MigrationPlaceName) or game.PlaceId;

		ActiveService = SoftShutdownService.New({
			NotifyRemote          = NotifyRemote or EnsureNotifyRemote(),
			TargetPlaceIdentifier = MigrationPlaceIdentifier,
			UseReservedServer     = true,
			BindOnClose           = true,
			ShutdownTopic         = ShutdownSettings.ShutdownTopic,
			BroadcastTopic        = ShutdownSettings.BroadcastTopic,
			OnSaveAllPlayers      = function(): ()
				DataService.ReleaseAll();
			end,
		}):Start();

		self._Janitor:Add(ActiveService, 'Destroy');
		Logger.Print('SoftShutdownService started.', 'SoftShutdownRunner');
	end,

	Shutdown = function(_self: any): ()
		ActiveService = nil;
	end,
});

Registry.Register('SoftShutdownRunner', {
	Query = function(): ({ Active: boolean, HasNotifyRemote: boolean })
		return {
			Active          = (ActiveService ~= nil),
			HasNotifyRemote = (NotifyRemote ~= nil),
		};
	end,
	Properties = {
		Active = function(): (boolean)
			return (ActiveService ~= nil);
		end,
	},
});



return SoftShutdownRunner;
