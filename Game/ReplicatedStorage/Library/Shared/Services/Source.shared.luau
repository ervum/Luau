--!strict

---> Dynamic lazy-loading Roblox service locator supporting any full service name on demand, with toggleable legacy short aliases.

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

local Table = Library.Module.Table;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;

local AllowLegacyAliases: boolean = true; ---> true: Services.P / Services.RS resolve alongside full names; false: full service names only.

local LegacyAliases: { [string]: string } = {
	AS    = 'AssetService',
	BS    = 'BadgeService',
	CAS   = 'ContextActionService',
	CS    = 'CollectionService',
	DSS   = 'DataStoreService',
	D     = 'Debris',
	GS    = 'GuiService',
	HTTP  = 'HttpService',
	L     = 'Lighting',
	LS    = 'LocalizationService',
	MPS   = 'MarketplaceService',
	MSS   = 'MessagingService',
	PS    = 'PhysicsService',
	P     = 'Players',
	PPS   = 'ProximityPromptService',
	RS    = 'RunService',
	RSS   = 'ReplicatedStorage',
	S     = 'SoundService',
	SG    = 'StarterGui',
	SP    = 'StarterPlayer',
	SS    = 'ServerStorage',
	SSS   = 'ServerScriptService',
	STATS = 'Stats',
	TS    = 'TweenService',
	TSS   = 'TeleportService',
	UIS   = 'UserInputService',
	WS    = 'Workspace',
};



Table.Freeze(LegacyAliases);

setmetatable(Services, {
	__index = function(TargetTable: { [string]: any }, Key: string): (any)
		Ensurer.Rules({
			{ Key, 'string' },
		});

		local ServiceName: string = (AllowLegacyAliases and LegacyAliases[string.upper(Key)]) or Key;

		local Success: boolean, ServiceInstance: any = Blunderer.Try(function(): (Instance)
			return game:GetService(ServiceName);
		end);

		Ensurer.Assert(Success and ServiceInstance, `Unable to resolve Roblox service <{ServiceName}> from key <{Key}>.`);

		rawset(TargetTable, Key, ServiceInstance);

		if (ServiceName ~= Key) then
			rawset(TargetTable, ServiceName, ServiceInstance);
		end

		return ServiceInstance;
	end,
});



return Services;