--!strict

---> Server-side Soft Shutdown and Broadcast coordinator with immediate notifications, late-joiner migration, Lifecycle integration, Network dispatch, and Cacher options.

local SoftShutdownService = { };
SoftShutdownService.__index = SoftShutdownService;



export type SoftShutdownConfiguration = {
	NotifyRemote:           RemoteEvent?,
	TargetPlaceIdentifier:  number?,
	UseReservedServer:      boolean?,
	BindOnClose:            boolean?,
	ShutdownTopic:          string?,
	BroadcastTopic:         string?,
	OnSaveAllPlayers:       (() -> ())?,
};

export type SoftShutdownServiceObject = {
	Start:           ((self: SoftShutdownServiceObject) -> (SoftShutdownServiceObject)),
	ExecuteShutdown: ((self: SoftShutdownServiceObject, DelaySeconds: number?) -> ()),
	Broadcast:       ((self: SoftShutdownServiceObject, Title: string, Body: string) -> (SoftShutdownServiceObject)),
	Destroy:         ((self: SoftShutdownServiceObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Settings = Library.Module.Settings;
local Janitor = Library.Module.Janitor;
local Bootstrapper = Library.Module.Bootstrapper;
local Blink = Library.Module.Blink;
local Cacher = Library.Module.Cacher;
local Blunderer = Library.Module.Blunderer;
local Logger = Library.Module.Logger;

local ShutdownSettings = Settings.ShutdownSettings;
local MessagingService = Services.MessagingService;
local Players = Services.Players;
local TeleportService = Services.TeleportService;



function SoftShutdownService.New(Configuration: SoftShutdownConfiguration?): (SoftShutdownServiceObject)
	local ResolvedConfiguration: SoftShutdownConfiguration = Configuration or { };

	local InstanceObject = {
		_Configuration = ResolvedConfiguration,
		_Janitor       = Janitor.New(),
		_Started       = false,
		_ShuttingDown  = false,
		_Destroyed     = false,
	};

	setmetatable(InstanceObject, SoftShutdownService);

	return (InstanceObject :: any) :: SoftShutdownServiceObject;
end

function SoftShutdownService:Broadcast(Title: string, Body: string): (SoftShutdownServiceObject)
	local NotifyRemote: RemoteEvent? = self._Configuration.NotifyRemote;

	if NotifyRemote then
		Blink.Dispatch(NotifyRemote, { Title, Body });
	end

	return (self :: any) :: SoftShutdownServiceObject;
end

function SoftShutdownService:_TeleportPlayers(
	DestinationPlaceIdentifier: number,
	PlayerList:                 { Player },
	TeleportOptionsInstance:    TeleportOptions
): ()
	if (#PlayerList == 0) then return end

	local TeleportSuccess: boolean, TeleportError: any = Blunderer.Try(function(): ()
		TeleportService:TeleportAsync(DestinationPlaceIdentifier, PlayerList, TeleportOptionsInstance);
	end);

	if not TeleportSuccess then
		Logger.Warn(`TeleportAsync failed: {tostring(TeleportError)}`, 'SoftShutdownService');
	end
end

function SoftShutdownService:ExecuteShutdown(DelaySeconds: number?): ()
	if self._Destroyed or self._ShuttingDown then return end

	self._ShuttingDown = true;

	self:Broadcast(
		'Game is updating!',
		'You will automatically be teleported back into a fresh server shortly.'
	);

	local WaitSeconds: number = DelaySeconds or 0.0;

	if (WaitSeconds > 0.0) then
		task.wait(WaitSeconds);
	end

	if self._Configuration.OnSaveAllPlayers then
		Blunderer.Try(self._Configuration.OnSaveAllPlayers);
	end

	local DestinationPlaceIdentifier: number = self._Configuration.TargetPlaceIdentifier or game.PlaceId;
	local ShouldReserveServer: boolean = (self._Configuration.UseReservedServer ~= false);
	local OptionsProperties: { [string]: any } = { };

	if ShouldReserveServer then
		local ReserveSuccess: boolean, ReservedCode: any = Blunderer.Try(function(): (string)
			return TeleportService:ReserveServer(DestinationPlaceIdentifier);
		end);

		if ReserveSuccess and (typeof(ReservedCode) == 'string') then
			OptionsProperties.ReservedServerAccessCode = ReservedCode;
		end
	end

	local TeleportOptionsInstance = Cacher(
		'TeleportOptions',
		'ShutdownTeleportOptions',
		nil,
		OptionsProperties
	) :: TeleportOptions;

	self._Janitor:Add(Players.PlayerAdded:Connect(function(LatePlayer: Player): ()
		if self._Configuration.NotifyRemote then
			Blink.Dispatch(
				self._Configuration.NotifyRemote,
				{ 'Game is updating!', 'Redirecting you to a fresh server...' },
				LatePlayer
			);
		end

		self:_TeleportPlayers(DestinationPlaceIdentifier, { LatePlayer }, TeleportOptionsInstance);
	end), 'Disconnect', 'LateJoinerRedirect');

	self:_TeleportPlayers(DestinationPlaceIdentifier, Players:GetPlayers(), TeleportOptionsInstance);
end

function SoftShutdownService:Start(): (SoftShutdownServiceObject)
	if self._Destroyed or self._Started then
		return (self :: any) :: SoftShutdownServiceObject;
	end

	self._Started = true;

	local ShutdownTopic: string = self._Configuration.ShutdownTopic or ShutdownSettings.ShutdownTopic;
	local BroadcastTopic: string = self._Configuration.BroadcastTopic or ShutdownSettings.BroadcastTopic;

	local ShutdownSubscriptionSuccess: boolean, ShutdownConnection: any = Blunderer.Try(function(): (RBXScriptConnection)
		return MessagingService:SubscribeAsync(ShutdownTopic, function(Message: any): ()
			local DelayValue: number = (typeof(Message) == 'table') and (tonumber(Message.Data) or 0.0) or 0.0;

			task.spawn(function(): ()
				self:ExecuteShutdown(DelayValue);
			end);
		end);
	end);

	if ShutdownSubscriptionSuccess and ShutdownConnection then
		self._Janitor:Add(ShutdownConnection, 'Disconnect');
	end

	local BroadcastSubscriptionSuccess: boolean, BroadcastConnection: any = Blunderer.Try(function(): (RBXScriptConnection)
		return MessagingService:SubscribeAsync(BroadcastTopic, function(Message: any): ()
			local Payload: any = (typeof(Message) == 'table') and Message.Data or nil;

			if (typeof(Payload) == 'table') then
				self:Broadcast(tostring(Payload[1] or 'Announcement'), tostring(Payload[2] or ''));
			end
		end);
	end);

	if BroadcastSubscriptionSuccess and BroadcastConnection then
		self._Janitor:Add(BroadcastConnection, 'Disconnect');
	end

	if self._Configuration.BindOnClose then
		local DisconnectClose = Bootstrapper.OnClose(function(RemainingSeconds: number): ()
			if (#Players:GetPlayers() == 0) then return end

			self:ExecuteShutdown(0.0);
			Bootstrapper.HoldUntilEmpty(RemainingSeconds);
		end, {
			Name        = 'SoftShutdownMigration',
			Priority    = 50,
			RunInStudio = false,
		});

		self._Janitor:Add(DisconnectClose, true);
	end

	return (self :: any) :: SoftShutdownServiceObject;
end

function SoftShutdownService:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self._Janitor:Destroy();
end



return SoftShutdownService;