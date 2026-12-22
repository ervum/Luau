--!strict

---> Server-side Soft Shutdown and Broadcast coordinator replacing direct client GUIManager calls with RemoteEvent dispatch and ReserveServer teleportation.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);



local MSS: MessagingService = (Services.MSS);
local P: Players = (Services.P);
local TSS: TeleportService = (Services.TSS);

export type SoftShutdownConfig = {
	NotifyRemote:       RemoteEvent?,
	TargetPlaceID:      number?,
	ShutdownTopic:      string?,
	BroadcastTopic:     string?,
	OnSaveAllPlayers:   (() -> ())?,
};

export type SoftShutdownServiceObject = {
	Start:           ((self: SoftShutdownServiceObject) -> ()),
	ExecuteShutdown: ((self: SoftShutdownServiceObject, DelaySeconds: number?) -> ()),
	Broadcast:       ((self: SoftShutdownServiceObject, Title: string, Body: string) -> ()),
	Destroy:         ((self: SoftShutdownServiceObject) -> ()),
};

local SoftShutdownService: { [string?]: any } = { };
SoftShutdownService.__index = SoftShutdownService;



function SoftShutdownService.new(Config: SoftShutdownConfig?): (SoftShutdownServiceObject)
	local ResolvedConfig: SoftShutdownConfig = Config or { };

	local InstanceObject: { [string?]: any } = {
		_Config    = ResolvedConfig,
		_Janitor   = Janitor.new(),
		_Started   = false,
		_Destroyed = false,
	};

	setmetatable(InstanceObject, SoftShutdownService);

	return (InstanceObject :: any) :: SoftShutdownServiceObject;
end

function SoftShutdownService:Broadcast(Title: string, Body: string): ()
	local NotifyRemote: RemoteEvent? = (self._Config.NotifyRemote);

	if NotifyRemote then
		NotifyRemote:FireAllClients(Title, Body);
	end
end

function SoftShutdownService:ExecuteShutdown(DelaySeconds: number?): ()
	local WaitSeconds: number = DelaySeconds or 0.0;

	if (WaitSeconds > 0.0) then
		task.wait(WaitSeconds);
	end

	self:Broadcast(
		'Game is updating!',
		'You will automatically be teleported back into a fresh server shortly.'
	);

	if (self._Config.OnSaveAllPlayers) then
		pcall(self._Config.OnSaveAllPlayers);
	end

	local PlayerList: { [number?]: Player } = P:GetPlayers();

	if (#PlayerList == 0) then return end

	local DestinationPlaceID: number = (self._Config.TargetPlaceID) or (game.PlaceId);

	local ReserveSuccess: boolean, ReservedCode: string? = pcall(function(): (string)
		return TSS:ReserveServer(DestinationPlaceID);
	end);

	local Options: TeleportOptions = Instance.new('TeleportOptions');

	if (ReserveSuccess and ReservedCode) then
		Options.ReservedServerAccessCode = ReservedCode;
	end

	local TeleportSuccess: boolean, TeleportErr: any = pcall(function(): ()
		TSS:TeleportAsync(DestinationPlaceID, PlayerList, Options);
	end);

	if not TeleportSuccess then
		warn(`[Luau-Systems SoftShutdownService] TeleportAsync failed: {tostring(TeleportErr)}`);
	end
end

function SoftShutdownService:Start(): ()
	if ((self._Destroyed) or (self._Started)) then return end

	self._Started = true;

	local ShutdownTopic: string = (self._Config.ShutdownTopic) or 'Soft Shutdown';
	local BroadcastTopic: string = (self._Config.BroadcastTopic) or 'Broadcast Service';

	local ShutdownSubSuccess: boolean, ShutdownConnection: RBXScriptConnection? = pcall(function(): (RBXScriptConnection)
		return MSS:SubscribeAsync(ShutdownTopic, function(Message: any): ()
			local DelayValue: number = (typeof(Message) == 'table') and (tonumber(Message.Data) or 0.0) or 0.0;

			task.spawn(function(): ()
				self:ExecuteShutdown(DelayValue);
			end);
		end);
	end);

	if (ShutdownSubSuccess and ShutdownConnection) then
		(self._Janitor :: Janitor.JanitorObject):Add(ShutdownConnection, 'Disconnect');
	end

	local BroadcastSubSuccess: boolean, BroadcastConnection: RBXScriptConnection? = pcall(function(): (RBXScriptConnection)
		return MSS:SubscribeAsync(BroadcastTopic, function(Message: any): ()
			local Payload: any = (typeof(Message) == 'table') and (Message.Data) or nil;

			if (typeof(Payload) == 'table') then
				self:Broadcast(tostring(Payload[1] or 'Announcement'), tostring(Payload[2] or ''));
			end
		end);
	end);

	if (BroadcastSubSuccess and BroadcastConnection) then
		(self._Janitor :: Janitor.JanitorObject):Add(BroadcastConnection, 'Disconnect');
	end
end

function SoftShutdownService:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	(self._Janitor :: Janitor.JanitorObject):Destroy();
end



return SoftShutdownService :: {
	new: ((Config: SoftShutdownConfig?) -> (SoftShutdownServiceObject)),
};
