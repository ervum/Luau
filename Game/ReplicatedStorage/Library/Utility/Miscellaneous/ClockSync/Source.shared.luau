--!strict

---> Synchronized UTC clock built on Workspace:GetServerTimeNow() with optional server-side HTTP Date header calibration, half-RTT latency compensation, and daily/countdown helpers.

local ClockSync = { };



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
local LastSyncedClock: number = 0.0;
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



function ClockSync.ParseHTTPDate(DateHeader: string): (number?)
	Ensurer.Rules({
		{ DateHeader, 'string' },
	});

	---> Parses RFC 1123 headers such as "Mon, 28 Dec 2026 23:45:12 GMT".
	local DayStr, MonthStr, YearStr, HourStr, MinuteStr, SecondStr =
		string.match(DateHeader, '^%a+,%s+(%d+)%s+(%a+)%s+(%d+)%s+(%d+):(%d+):(%d+)%s+GMT');

	if not DayStr or not MonthStr or not YearStr or not HourStr or not MinuteStr or not SecondStr then
		return nil;
	end

	local MonthNumber: number? = MonthStringMap[MonthStr];
	local DayNumber: number? = tonumber(DayStr);
	local YearNumber: number? = tonumber(YearStr);
	local HourNumber: number? = tonumber(HourStr);
	local MinuteNumber: number? = tonumber(MinuteStr);
	local SecondNumber: number? = tonumber(SecondStr);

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

function ClockSync.SyncWithHTTP(TargetUrl: string?): (boolean, number)
	Ensurer.Rules({
		{ TargetUrl, 'string?' },
	});

	if not RunService:IsServer() then
		Logger.Warn('SyncWithHTTP can only be called on the server; using Workspace:GetServerTimeNow().', 'ClockSync');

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

	local RemoteUnixSeconds: number? = ClockSync.ParseHTTPDate(DateHeader);

	if not RemoteUnixSeconds then
		return false, CalibrationOffsetSeconds;
	end

	---> Compensate for half the round-trip latency from request dispatch to header receipt.
	local HalfRoundTripSeconds: number = (math.max(0.0, (ResponseReceivedClock - RequestSentClock)) * 0.5);
	local EstimatedRemoteNow: number = (RemoteUnixSeconds + HalfRoundTripSeconds);

	CalibrationOffsetSeconds = (EstimatedRemoteNow - Workspace:GetServerTimeNow());
	LastSyncedClock = ResponseReceivedClock;
	IsCalibrated = true;

	return true, CalibrationOffsetSeconds;
end

function ClockSync.ResetCalibration(): ()
	CalibrationOffsetSeconds = 0.0;
	LastSyncedClock = 0.0;
	IsCalibrated = false;
end

function ClockSync.IsCalibrated(): (boolean)
	return IsCalibrated;
end

function ClockSync.GetOffset(): (number)
	return CalibrationOffsetSeconds;
end

function ClockSync.GetLastSyncAge(): (number?)
	if not IsCalibrated then
		return nil;
	end

	return math.max(0.0, (os.clock() - LastSyncedClock));
end

function ClockSync.Now(): (number)
	return (Workspace:GetServerTimeNow() + CalibrationOffsetSeconds);
end

function ClockSync.UnixSeconds(): (number)
	return math.floor(ClockSync.Now());
end

function ClockSync.GetUTCDate(TimestampSeconds: number?): (UTCDateTable)
	local ResolvedSeconds: number = TimestampSeconds or ClockSync.Now();
	local ResolvedDateTime: DateTime = DateTime.fromUnixTimestampMillis(math.round(ResolvedSeconds * 1000.0));

	return ResolvedDateTime:ToUniversalTime() :: any;
end

function ClockSync.GetDayKey(TimestampSeconds: number?): (string)
	local DateTable: UTCDateTable = ClockSync.GetUTCDate(TimestampSeconds);

	return string.format('%04d-%02d-%02d', DateTable.Year, DateTable.Month, DateTable.Day);
end

function ClockSync.SecondsUntilNextUTCDay(TimestampSeconds: number?): (number)
	local CurrentSeconds: number = TimestampSeconds or ClockSync.Now();
	local ElapsedToday: number = (CurrentSeconds % SecondsPerDay);

	return (SecondsPerDay - ElapsedToday);
end

function ClockSync.SecondsUntil(TargetUnixSeconds: number): (number)
	Ensurer.Rules({
		{ TargetUnixSeconds, 'number' },
	});

	return math.max(0.0, (TargetUnixSeconds - ClockSync.Now()));
end

function ClockSync.FormatCountdown(RemainingSeconds: number): (string)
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



return ClockSync;
