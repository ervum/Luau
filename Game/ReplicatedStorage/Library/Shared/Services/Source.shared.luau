--!strict

---> Dynamic lazy-loading Roblox service locator supporting any full service name on demand.

local Services = { };



export type ServicesType = {
	[string]:  (
		AssetService |
		BadgeService |
		ContextActionService |
		CollectionService |
		DataStoreService |
		Debris |
		GuiService |
		HttpService |
		Lighting |
		LocalizationService |
		MarketplaceService |
		MessagingService |
		PhysicsService |
		Players |
		ProximityPromptService |
		RunService |
		ReplicatedStorage |
		SoundService |
		StarterGui |
		StarterPlayer |
		ServerStorage |
		ServerScriptService |
		Stats |
		TweenService |
		TeleportService |
		UserInputService |
		Workspace
	),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;



setmetatable(Services, {
	__index = function(TargetTable: { [string]: any }, Key: string): (any)
		Ensurer.Rules({
			{ Key, 'string' },
		});

		local Success: boolean, ServiceInstance: any = Blunderer.Try(function(): (Instance)
			return game:GetService(Key);
		end);

		Ensurer.Assert(Success and ServiceInstance, `Unable to resolve Roblox service <{Key}>.`);

		rawset(TargetTable, Key, ServiceInstance);

		return ServiceInstance;
	end,
});



return Services;