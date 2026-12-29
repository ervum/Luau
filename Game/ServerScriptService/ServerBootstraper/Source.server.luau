--!strict

---> Single server entry point registering Blink security middleware and booting all Constructor.Service modules via chainable Bootstrapper.Start().

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local ServerScriptService = game:GetService('ServerScriptService');

local Library = require(ReplicatedStorage.Library);
local ServicesFolder = ServerScriptService:WaitForChild('Services');

local Bootstrapper = Library.Module.Bootstrapper;
local Blink = Library.Module.Blink;
local Registry = Library.Module.Registry;
local Logger = Library.Module.Logger;

local DataService = require(ServicesFolder:WaitForChild('DataService'));
local SoftShutdownRunner = require(ServicesFolder:WaitForChild('SoftShutdownRunner'));
local SummonServerService = require(ServicesFolder:WaitForChild('SummonServerService'));
local WorldLoaderService = require(ServicesFolder:WaitForChild('WorldLoaderService'));
local EnemySpawnerService = require(ServicesFolder:WaitForChild('EnemySpawnerService'));
local ZoneUnlockService = require(ServicesFolder:WaitForChild('ZoneUnlockService'));

local ProfileRequiredEndpoints: { [string]: boolean } = {
	SetDataFromClient = true,
	Summon            = true,
	UnlockZone        = true,
};



local function ValidateSessionMiddleware(Sender: Player, EndpointName: string, _Payload: { any }): (boolean)
	if ProfileRequiredEndpoints[EndpointName] and not DataService.Raw.GetProfile(Sender) then
		Logger.Warn(`Blocked '{EndpointName}' from {Sender.Name}: profile not loaded.`, 'ServerBootstrap');

		return false;
	end

	return true;
end



Blink.Use(ValidateSessionMiddleware);

Bootstrapper.RegisterList({
	DataService,
	SoftShutdownRunner,
	SummonServerService,
	WorldLoaderService,
	EnemySpawnerService,
	ZoneUnlockService,
})
	:Start()
	:Timeout(30.0, 'Server bootstrap timed out after 30s.')
	:Tap(function(ElapsedMilliseconds: number): ()
		Logger.Print(
			`Server online in {string.format('%.2f', ElapsedMilliseconds)}ms with {Registry.Count} registry provider(s).`,
			'ServerBootstrap'
		);
	end)
	:Catch(function(ErrorReason: any): ()
		Logger.Warn(`Server bootstrap encountered an error: {tostring(ErrorReason)}`, 'ServerBootstrap');
	end);
