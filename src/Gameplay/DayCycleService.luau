--!strict

---> Strict-typed Lighting day/night cycle scheduler using Pulse, Padder formatting, and Janitor cleanup.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local MiscellaneousFolder: Instance = UtilityFolder:FindFirstChild('Miscellaneous') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Pulse = require(FunctionsFolder:FindFirstChild('Pulse') :: ModuleScript);
local Padder = require(MiscellaneousFolder:FindFirstChild('Padder') :: ModuleScript);



local L: Lighting = (Services.L);

export type DayCycleConfig = {
	StepIntervalSeconds: number?,
	InGameSecondsPerStep: number?,
};

export type DayCycleServiceObject = {
	AdvanceTime: ((self: DayCycleServiceObject, DeltaGameSeconds: number) -> (string)),
	Start:       ((self: DayCycleServiceObject) -> ()),
	Stop:        ((self: DayCycleServiceObject) -> ()),
	Destroy:     ((self: DayCycleServiceObject) -> ()),
};

local DayCycleService: { [string?]: any } = { };
DayCycleService.__index = DayCycleService;



local function ParseTimeComponents(TimeText: string): (number, number, number)
	local RawHours: string?, RawMinutes: string?, RawSeconds: string? = string.match(TimeText, '(%d+):(%d+):(%d+)');

	return (tonumber(RawHours) or 0), (tonumber(RawMinutes) or 0), (tonumber(RawSeconds) or 0);
end



function DayCycleService.new(Config: DayCycleConfig?): (DayCycleServiceObject)
	local ResolvedConfig: DayCycleConfig = Config or { };

	local InstanceObject: { [string?]: any } = {
		_StepInterval = (ResolvedConfig.StepIntervalSeconds) or 1.0,
		_DeltaSeconds = (ResolvedConfig.InGameSecondsPerStep) or 48, ---> 30 real minutes = 1 full 24h in-game cycle.
		_Janitor      = Janitor.new(),
		_Running      = false,
		_Destroyed    = false,
	};

	setmetatable(InstanceObject, DayCycleService);

	return (InstanceObject :: any) :: DayCycleServiceObject;
end

function DayCycleService:AdvanceTime(DeltaGameSeconds: number): (string)
	local Hours: number, Minutes: number, Seconds: number = ParseTimeComponents(L.TimeOfDay);
	Seconds += math.floor(DeltaGameSeconds);

	if (Seconds >= 60) then
		Minutes += (Seconds // 60);
		Seconds = (Seconds % 60);
	end

	if (Minutes >= 60) then
		Hours += (Minutes // 60);
		Minutes = (Minutes % 60);
	end

	if (Hours >= 24) then
		Hours = (Hours % 24);
	end

	local FormattedTime: string = `{Padder(Hours, 2)}:{Padder(Minutes, 2)}:{Padder(Seconds, 2)}`;
	L.TimeOfDay = FormattedTime;

	return FormattedTime;
end

function DayCycleService:Start(): ()
	if ((self._Destroyed) or (self._Running)) then return end

	self._Running = true;

	local Handle = Pulse.Start({
		Method     = function(): ()
			self:AdvanceTime(self._DeltaSeconds);
		end,
		Await      = (self._StepInterval),
		SignalType = 'Heartbeat',
	});

	(self._Janitor :: Janitor.JanitorObject):Add(Handle, 'Stop', 'DayCyclePulse');
end

function DayCycleService:Stop(): ()
	if not (self._Running) then return end

	self._Running = false;
	(self._Janitor :: Janitor.JanitorObject):Cleanup();
end

function DayCycleService:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	self:Stop();
	(self._Janitor :: Janitor.JanitorObject):Destroy();
end



return DayCycleService :: {
	new: ((Config: DayCycleConfig?) -> (DayCycleServiceObject)),
};
