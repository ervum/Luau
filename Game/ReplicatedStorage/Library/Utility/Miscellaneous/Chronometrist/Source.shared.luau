--!strict

---> Synchronized UTC clock built on Workspace:GetServerTimeNow() with optional server-side HTTP Date header calibration, half-RTT latency compensation, and daily/countdown helpers.

local Chronometrist = { };



export type UTCDateTable = {
	Year:        number,
	Month:       number,
	Day:         number,
	Hour:        number,
	Minute:      number,
	Second:      number,
	Millisecond: number,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Nester = Library.Module.Nester;
local Spawner = Library.Module.Spawner;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local HttpService = Services.HttpService;
local RunService = Services.RunService;
local Workspace = Services.Workspace;

local DefaultCalibrationUrl: string = 'https://www.google.com';
local SecondsPerDay: number = 86400;

local MonthStringMap: { [string]: number } = {
	Jan = 1,
	Feb = 2,
	Mar = 3,
	Apr = 4,
	May = 5,
	Jun = 6,
	Jul = 7,
	Aug = 8,
	Sep = 9,
	Oct = 10,
	Nov = 11,
	Dec = 12,
};

local CalibrationOffsetSeconds: number = 0.0;
local LastSynchronizedClock: number = 0.0;
local IsCalibrated: boolean = false;



local function GetHeaderCaseInsensitive(Headers: { [string]: string }?, TargetName: string): (string?)
	if (typeof(Headers) ~= 'table') then
		return nil;
	end

	local Direct = Headers[TargetName] or Headers[string.lower(TargetName)];

	if (typeof(Direct) == 'string') then
		return Direct;
	end

	local LowerTarget: string = string.lower(TargetName);

	for Key: string, Value: string in Headers do
		if (string.lower(Key) == LowerTarget) and (typeof(Value) == 'string') then
			return Value;
		end
	end

	return nil;
end



function Chronometrist.ParseHTTPDate(DateHeader: string): (number?)
	Ensurer.Rules({
		{ DateHeader, 'string' },
	});

	---> Parses RFC 1123 headers such as "Mon, 28 Dec 2026 23:45:12 GMT".
	local DayText, MonthText, YearText, HourText, MinuteText, SecondText =
		string.match(DateHeader, '^%a+,%s+(%d+)%s+(%a+)%s+(%d+)%s+(%d+):(%d+):(%d+)%s+GMT');

	if not DayText or not MonthText or not YearText or not HourText or not MinuteText or not SecondText then
		return nil;
	end

	local MonthNumber: number? = MonthStringMap[MonthText];
	local DayNumber: number? = tonumber(DayText);
	local YearNumber: number? = tonumber(YearText);
	local HourNumber: number? = tonumber(HourText);
	local MinuteNumber: number? = tonumber(MinuteText);
	local SecondNumber: number? = tonumber(SecondText);

	if not MonthNumber or not DayNumber or not YearNumber or not HourNumber or not MinuteNumber or not SecondNumber then
		return nil;
	end

	local Success: boolean, ParsedDateTime: any = Blunderer.Try(function(): (DateTime)
		return DateTime.fromUniversalTime(YearNumber, MonthNumber, DayNumber, HourNumber, MinuteNumber, SecondNumber, 0);
	end);

	if not Success or not ParsedDateTime then
		return nil;
	end

	return (ParsedDateTime :: DateTime).UnixTimestamp;
end

function Chronometrist.SynchronizeWithHTTP(TargetUrl: string?): (boolean, number)
	Ensurer.Rules({
		{ TargetUrl, 'string?' },
	});

	if not RunService:IsServer() then
		Logger.Warn('SynchronizeWithHTTP can only be called on the server; using Workspace:GetServerTimeNow().', 'Chronometrist');

		return false, CalibrationOffsetSeconds;
	end

	local ResolvedUrl: string = TargetUrl or DefaultCalibrationUrl;
	local RequestSentClock: number = os.clock();

	local Success: boolean, Response: any = Blunderer.Try(function(): (any)
		return HttpService:RequestAsync({
			Url    = ResolvedUrl,
			Method = 'HEAD',
		});
	end);

	local ResponseReceivedClock: number = os.clock();

	if not Success or (typeof(Response) ~= 'table') then
		return false, CalibrationOffsetSeconds;
	end

	local DateHeader: string? = GetHeaderCaseInsensitive(Response.Headers, 'date');

	if not DateHeader then
		return false, CalibrationOffsetSeconds;
	end

	local RemoteUnixSeconds: number? = Chronometrist.ParseHTTPDate(DateHeader);

	if not RemoteUnixSeconds then
		return false, CalibrationOffsetSeconds;
	end

	---> Compensate for half the round-trip latency from request dispatch to header receipt.
	local HalfRoundTripSeconds: number = (math.max(0.0, (ResponseReceivedClock - RequestSentClock)) * 0.5);
	local EstimatedRemoteNow: number = (RemoteUnixSeconds + HalfRoundTripSeconds);

	CalibrationOffsetSeconds = (EstimatedRemoteNow - Workspace:GetServerTimeNow());
	LastSynchronizedClock = ResponseReceivedClock;
	IsCalibrated = true;

	return true, CalibrationOffsetSeconds;
end

function Chronometrist.SynchronizeAsynchronously(TargetUrl: string?): (any)
	Ensurer.Rules({
		{ TargetUrl, 'string?' },
	});

	return Spawner.Run(function(): (number)
		local Synchronized: boolean, OffsetSeconds: number = Chronometrist.SynchronizeWithHTTP(TargetUrl);

		if not Synchronized then
			error('[Chronometrist] HTTP UTC calibration failed; falling back to Workspace:GetServerTimeNow().');
		end

		return OffsetSeconds;
	end);
end

function Chronometrist.ResetCalibration(): ()
	CalibrationOffsetSeconds = 0.0;
	LastSynchronizedClock = 0.0;
	IsCalibrated = false;
end

function Chronometrist.IsCalibrated(): (boolean)
	return IsCalibrated;
end

function Chronometrist.GetOffset(): (number)
	return CalibrationOffsetSeconds;
end

function Chronometrist.GetLastSynchronizationAge(): (number?)
	if not IsCalibrated then
		return nil;
	end

	return math.max(0.0, (os.clock() - LastSynchronizedClock));
end

function Chronometrist.Now(): (number)
	return (Workspace:GetServerTimeNow() + CalibrationOffsetSeconds);
end

function Chronometrist.UnixSeconds(): (number)
	return math.floor(Chronometrist.Now());
end

function Chronometrist.GetUTCDate(TimestampSeconds: number?): (UTCDateTable)
	local ResolvedSeconds: number = TimestampSeconds or Chronometrist.Now();
	local ResolvedDateTime: DateTime = DateTime.fromUnixTimestampMillis(math.round(ResolvedSeconds * 1000.0));

	return ResolvedDateTime:ToUniversalTime() :: any;
end

function Chronometrist.GetDayKey(TimestampSeconds: number?): (string)
	local DateTable: UTCDateTable = Chronometrist.GetUTCDate(TimestampSeconds);

	return string.format('%04d-%02d-%02d', DateTable.Year, DateTable.Month, DateTable.Day);
end

function Chronometrist.SecondsUntilNextUTCDay(TimestampSeconds: number?): (number)
	local CurrentSeconds: number = TimestampSeconds or Chronometrist.Now();
	local ElapsedToday: number = (CurrentSeconds % SecondsPerDay);

	return (SecondsPerDay - ElapsedToday);
end

function Chronometrist.SecondsUntil(TargetUnixSeconds: number): (number)
	Ensurer.Rules({
		{ TargetUnixSeconds, 'number' },
	});

	return math.max(0.0, (TargetUnixSeconds - Chronometrist.Now()));
end

function Chronometrist.FormatCountdown(RemainingSeconds: number): (string)
	Ensurer.Rules({
		{ RemainingSeconds, 'number' },
	});

	local TotalSeconds: number = math.max(0, math.floor(RemainingSeconds));
	local Days: number = math.floor(TotalSeconds / SecondsPerDay);
	local Hours: number = math.floor((TotalSeconds % SecondsPerDay) / 3600);
	local Minutes: number = math.floor((TotalSeconds % 3600) / 60);
	local Seconds: number = (TotalSeconds % 60);

	if (Days > 0) then
		return string.format('%dd %02d:%02d:%02d', Days, Hours, Minutes, Seconds);
	elseif (Hours > 0) then
		return string.format('%02d:%02d:%02d', Hours, Minutes, Seconds);
	end

	return string.format('%02d:%02d', Minutes, Seconds);
end



Chronometrist.Raw = table.freeze({
	Now = function(): (number)
		return Workspace:GetServerTimeNow();
	end,
	UnixSeconds = function(): (number)
		return math.floor(Workspace:GetServerTimeNow());
	end,
});

Nester.AttachModuleProperties(Chronometrist, {
	CurrentTime = function(): (number)
		return (Workspace:GetServerTimeNow() + CalibrationOffsetSeconds);
	end,
	Offset = function(): (number)
		return CalibrationOffsetSeconds;
	end,
	Calibrated = function(): (boolean)
		return IsCalibrated;
	end,
	DayKey = function(): (string)
		return Chronometrist.GetDayKey();
	end,
});



return Chronometrist;
