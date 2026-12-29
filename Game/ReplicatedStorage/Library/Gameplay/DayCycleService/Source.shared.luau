--!strict

---> Lighting day/night cycle scheduler using Pulse, Typewriter formatting, fractional-step accumulation, and Janitor cleanup.

local DayCycleService = { };
DayCycleService.__index = DayCycleService;



export type DayCycleConfiguration = {
	StepIntervalSeconds:  number?,
	InGameSecondsPerStep: number?,
};

export type DayCycleServiceObject = {
	AdvanceTime: ((self: DayCycleServiceObject, DeltaGameSeconds: number) -> (string)),
	Start:       ((self: DayCycleServiceObject) -> (DayCycleServiceObject)),
	Stop:        ((self: DayCycleServiceObject) -> (DayCycleServiceObject)),
	Destroy:     ((self: DayCycleServiceObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Janitor = Library.Module.Janitor;
local Pulse = Library.Module.Pulse;
local Typewriter = Library.Module.Typewriter;
local Ensurer = Library.Module.Ensurer;

local Lighting = Services.Lighting;

local SecondsPerDay: number = 86400;



local function ParseTimeToTotalSeconds(TimeText: string): (number)
	local RawHours: string?, RawMinutes: string?, RawSeconds: string? = string.match(TimeText, '(%d+):(%d+):(%d+)');
	local Hours: number = tonumber(RawHours) or 0;
	local Minutes: number = tonumber(RawMinutes) or 0;
	local Seconds: number = tonumber(RawSeconds) or 0;

	return ((Hours * 3600) + (Minutes * 60) + Seconds);
end



function DayCycleService.New(Configuration: DayCycleConfiguration?): (DayCycleServiceObject)
	local ResolvedConfiguration: DayCycleConfiguration = Configuration or { };

	Ensurer.Rules({
		{ ResolvedConfiguration.StepIntervalSeconds, 'number?' },
		{ ResolvedConfiguration.InGameSecondsPerStep, 'number?' },
	});

	local InstanceObject = {
		_StepInterval      = ResolvedConfiguration.StepIntervalSeconds or 1.0,
		_DeltaSeconds      = ResolvedConfiguration.InGameSecondsPerStep or 48.0, ---> 30 real minutes = 1 full 24h in-game cycle.
		_FractionalCarry   = 0.0,
		_Janitor           = Janitor.New(),
		_Running           = false,
		_Destroyed         = false,
	};

	setmetatable(InstanceObject, DayCycleService);

	return (InstanceObject :: any) :: DayCycleServiceObject;
end

function DayCycleService:AdvanceTime(DeltaGameSeconds: number): (string)
	local AccumulatedDelta: number = (DeltaGameSeconds + self._FractionalCarry);
	local WholeSeconds: number = math.floor(AccumulatedDelta);
	self._FractionalCarry = (AccumulatedDelta - WholeSeconds);

	if (WholeSeconds == 0) then
		return Lighting.TimeOfDay;
	end

	local TotalSeconds: number = ((ParseTimeToTotalSeconds(Lighting.TimeOfDay) + WholeSeconds) % SecondsPerDay);
	local Hours: number = (TotalSeconds // 3600);
	local RemainingAfterHours: number = (TotalSeconds % 3600);
	local Minutes: number = (RemainingAfterHours // 60);
	local Seconds: number = (RemainingAfterHours % 60);

	local FormattedTime: string = `{Typewriter.Pad(Hours, 2)}:{Typewriter.Pad(Minutes, 2)}:{Typewriter.Pad(Seconds, 2)}`;
	Lighting.TimeOfDay = FormattedTime;

	return FormattedTime;
end

function DayCycleService:Start(): (DayCycleServiceObject)
	if self._Destroyed or self._Running then
		return (self :: any) :: DayCycleServiceObject;
	end

	self._Running = true;

	local Handle = Pulse.Start({
		Method = function(): ()
			self:AdvanceTime(self._DeltaSeconds);
		end,
		Await      = self._StepInterval,
		SignalType = 'Heartbeat',
	});

	self._Janitor:Add(Handle, 'Stop', 'DayCyclePulse');

	return (self :: any) :: DayCycleServiceObject;
end

function DayCycleService:Stop(): (DayCycleServiceObject)
	if not self._Running then
		return (self :: any) :: DayCycleServiceObject;
	end

	self._Running = false;
	self._Janitor:Cleanup();

	return (self :: any) :: DayCycleServiceObject;
end

function DayCycleService:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:Stop();
	self._Janitor:Destroy();
end



return DayCycleService;