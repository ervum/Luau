--!strict

---> Server-authoritative zone gate unlock service supporting both Blink 3D Gate SurfaceGui buttons and ProximityPrompt Zone Unlocker triggers.

local ZoneUnlockService = {
	Name         = 'ZoneUnlockService',
	Priority     = 30,
	ZoneUnlocked = nil :: any,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local ServerScriptService = game:GetService('ServerScriptService');

local Library = require(ReplicatedStorage.Library);
local DataService = require(ServerScriptService:WaitForChild('Services'):WaitForChild('DataService'));

local Services = Library.Module.Services;
local Blink = Library.Module.Blink;
local Debouncer = Library.Module.Debouncer;
local Signal = Library.Module.Signal;
local Janitor = Library.Module.Janitor;
local Mathematics = Library.Module.Mathematics;
local Logger = Library.Module.Logger;

local ProximityPromptService = Services.ProximityPromptService;

local UniverseIndex: { [string]: any }? = Library.Module('UniverseIndex') or Library.Module('Universe');

local UnlockCooldownSeconds: number = 0.5;
local MaximumPromptDistanceBuffer: number = 12.0;

local CurrencyStorePaths: { [string]: { Path: string, DisplayName: string } } = {
	Coins           = { Path = 'Inventory.Currencies.Gold Coins',    DisplayName = 'Gold Coins'    },
	['Gold Coins']  = { Path = 'Inventory.Currencies.Gold Coins',    DisplayName = 'Gold Coins'    },
	['Diamond Coins'] = { Path = 'Inventory.Currencies.Diamond Coins', DisplayName = 'Diamond Coins' },
};

local ServiceJanitor: any = nil;
local UnlockDebounce: any = nil;
local UnlockZoneEndpoint: any = nil;



local function FindZoneMetadata(ZoneIndex: number): (any?)
	if not UniverseIndex or (typeof(UniverseIndex.Zones) ~= 'table') then
		return nil;
	end

	local ZonesTable = UniverseIndex.Zones;
	local DirectEntry = ZonesTable[ZoneIndex];

	if (typeof(DirectEntry) == 'table') and ((DirectEntry.Index == nil) or (DirectEntry.Index == ZoneIndex)) then
		return DirectEntry;
	end

	for _: any, Candidate in ZonesTable do
		if (typeof(Candidate) == 'table') and (Candidate.Index == ZoneIndex) then
			return Candidate;
		end
	end

	return nil;
end

local function ResolveNotifyRemote(): (RemoteEvent?)
	local RemotesFolder = ReplicatedStorage:FindFirstChild('Remotes');
	local DirectRemote = RemotesFolder and RemotesFolder:FindFirstChild('NotifyRemote') or Library.Communication('NotifyRemote');

	if DirectRemote and DirectRemote:IsA('RemoteEvent') then
		return DirectRemote;
	end

	return nil;
end

local function NotifyPlayer(TargetPlayer: Player, Title: string, Body: string): ()
	local NotifyRemote = ResolveNotifyRemote();

	if NotifyRemote then
		NotifyRemote:FireClient(TargetPlayer, Title, Body);
	end
end

local function IsWithinPromptDistance(TargetPlayer: Player, Prompt: ProximityPrompt): (boolean)
	local PromptParent = Prompt.Parent;

	if not PromptParent then
		return false;
	end

	local Character = TargetPlayer.Character;
	local HumanoidRootPart = Character and Character:FindFirstChild('HumanoidRootPart') or nil;

	if not HumanoidRootPart or not HumanoidRootPart:IsA('BasePart') then
		return false;
	end

	local PromptPosition: Vector3?;

	if PromptParent:IsA('BasePart') then
		PromptPosition = PromptParent.Position;
	elseif PromptParent:IsA('Attachment') then
		PromptPosition = PromptParent.WorldPosition;
	elseif PromptParent:IsA('Model') then
		PromptPosition = PromptParent:GetPivot().Position;
	end

	if not PromptPosition then
		return true;
	end

	local AllowedDistance: number = (Prompt.MaxActivationDistance + MaximumPromptDistanceBuffer);

	return ((HumanoidRootPart.Position - PromptPosition).Magnitude <= AllowedDistance);
end



function ZoneUnlockService.TryUnlockZone(RequestingPlayer: Player, RequestedZoneIndex: number?): (boolean, string)
	if not UnlockDebounce or not UnlockDebounce:Try(RequestingPlayer.UserId) then
		return false, 'Cooldown';
	end

	local Store = DataService.GetStore(RequestingPlayer);

	if not Store then
		return false, 'ProfileUnavailable';
	end

	local CurrentZone: number = tonumber(Store:Get('Statistics.Zone')) or 0;
	local TargetZoneIndex: number = (RequestedZoneIndex ~= nil)
		and math.floor(RequestedZoneIndex)
		or (CurrentZone + 1);

	if (TargetZoneIndex <= CurrentZone) then
		if UnlockZoneEndpoint then
			UnlockZoneEndpoint:FireClient(RequestingPlayer, CurrentZone, true);
		end

		return true, 'AlreadyUnlocked';
	end

	if (TargetZoneIndex ~= (CurrentZone + 1)) then
		NotifyPlayer(RequestingPlayer, 'Zone Locked', 'Unlock the previous zone first.');

		return false, 'PreviousZoneLocked';
	end

	local TargetZone = FindZoneMetadata(TargetZoneIndex);

	if not TargetZone then
		NotifyPlayer(RequestingPlayer, 'Coming Soon...', 'There are no further zones available to unlock yet.');

		return false, 'ZoneNotFound';
	end

	local Price: number = math.max(0, tonumber(TargetZone.Price) or 0);
	local CurrencyKey: string = tostring(TargetZone.Currency or 'Coins');
	local CurrencyInfo = CurrencyStorePaths[CurrencyKey] or CurrencyStorePaths.Coins;
	local CurrentBalance: number = tonumber(Store:Get(CurrencyInfo.Path)) or 0;

	if (CurrentBalance < Price) then
		local MissingAmount: number = (Price - CurrentBalance);
		NotifyPlayer(
			RequestingPlayer,
			'Insufficient Funds',
			`You need {Mathematics.Abbreviate(MissingAmount, 1)} more {CurrencyInfo.DisplayName} to unlock {TargetZone.Name}.`
		);

		return false, 'InsufficientFunds';
	end

	Store:Set(CurrencyInfo.Path, (CurrentBalance - Price));
	Store:Set('Statistics.Zone', TargetZoneIndex);

	if UnlockZoneEndpoint then
		UnlockZoneEndpoint:FireClient(RequestingPlayer, TargetZoneIndex, true);
	end

	NotifyPlayer(RequestingPlayer, 'Zone Unlocked!', `Welcome to {TargetZone.Name}!`);
	ZoneUnlockService.ZoneUnlocked:Fire(RequestingPlayer, TargetZoneIndex, TargetZone.Name);
	Logger.Print(`{RequestingPlayer.Name} unlocked zone {TargetZoneIndex} ({TargetZone.Name}) for {Price} {CurrencyInfo.DisplayName}.`, 'ZoneUnlockService');

	return true, 'Unlocked';
end

function ZoneUnlockService.Initialize(): ()
	ServiceJanitor = Janitor.New();
	UnlockDebounce = Debouncer.New(UnlockCooldownSeconds);
	ZoneUnlockService.ZoneUnlocked = Signal.New();

	ServiceJanitor:Add(ZoneUnlockService.ZoneUnlocked, 'Destroy');

	UnlockZoneEndpoint = Blink.Define({
		Name             = 'UnlockZone',
		Schema           = { 'UInt16' },
		RateLimitSeconds = UnlockCooldownSeconds,
	});
end

function ZoneUnlockService.Start(): ()
	if UnlockZoneEndpoint then
		local Connection = UnlockZoneEndpoint:OnServerEvent(function(Sender: Player, TargetZoneIndex: number): ()
			ZoneUnlockService.TryUnlockZone(Sender, TargetZoneIndex);
		end);
		ServiceJanitor:Add(Connection, 'Disconnect');
	end

	local PromptConnection = ProximityPromptService.PromptTriggered:Connect(function(Prompt: ProximityPrompt, TriggeredPlayer: Player): ()
		if (Prompt.Name ~= 'Zone Unlocker') then return end
		if not IsWithinPromptDistance(TriggeredPlayer, Prompt) then return end

		local ExplicitZone: number? = tonumber(Prompt:GetAttribute('ZoneIndex'));
		ZoneUnlockService.TryUnlockZone(TriggeredPlayer, ExplicitZone);
	end);

	ServiceJanitor:Add(PromptConnection, 'Disconnect');
end

function ZoneUnlockService.Shutdown(): ()
	if ServiceJanitor then
		ServiceJanitor:Destroy();
		ServiceJanitor = nil;
	end
end



return ZoneUnlockService;
