--!strict

---> Protected-call utility preserving sparse nil arguments and routing error traces through Logger or a custom sink.

local Blunderer = {
	Enabled = true,
};



export type ErrorSinkCallback = ((ErrorMessage: string, Arguments: { [number]: any }?, ArgumentCount: number) -> ());



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Logger = Library.Module.Logger;
local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;

local CustomSink: ErrorSinkCallback? = nil;

local TryCallCount: number = 0;
local TryErrorCount: number = 0;
local RunCallCount: number = 0;
local RunErrorCount: number = 0;
local LastCapturedError: string? = nil;



local function GetHighestIndex(SourceTable: { [any]: any }): (number)
	local HighestIndex: number = 0;

	for EntryKey: any in SourceTable do
		if (typeof(EntryKey) == 'number') and (EntryKey == math.floor(EntryKey)) and (EntryKey > HighestIndex) then
			HighestIndex = EntryKey;
		end
	end

	return HighestIndex;
end

local function DefaultErrorHandler(ErrorMessage: any, Arguments: { [number]: any }?, ArgumentCount: number): ()
	local Trace: string = debug.traceback('', 3);

	if CustomSink then
		CustomSink(tostring(ErrorMessage), Arguments, ArgumentCount);

		return;
	end

	local HeaderSuffix: string = (ArgumentCount > 0) and 'with arguments:' or 'with no arguments.';
	Logger.Warn(`{tostring(ErrorMessage)}\n Called by <{Trace}> {HeaderSuffix}`, 'Blunderer');

	if Arguments and (ArgumentCount > 0) then
		for Index: number = 1, ArgumentCount do
			local EntryValue: any = Arguments[Index];
			Logger.Warn(`  [{Index}]: {tostring(EntryValue)} ({typeof(EntryValue)});`, 'Blunderer');
		end
	end
end



function Blunderer.SetEnabled(IsEnabled: boolean): ()
	Blunderer.Enabled = IsEnabled;
end

function Blunderer.SetErrorSink(Sink: ErrorSinkCallback?): ()
	CustomSink = Sink;
end

local function TryRaw(Method: (( ... any) -> ( ... any)), ...: any): (boolean, ... any)
	return true, Method( ... );
end

local function RunRaw(Method: (( ... any) -> ( ... any)), Arguments: { [any]: any }?, ReturnSuccess: boolean?): ( ... any)
	local ArgumentList: { [any]: any } = Arguments or { };
	local ArgumentCount: number = GetHighestIndex(ArgumentList);

	if ReturnSuccess then
		return true, Method(table.unpack(ArgumentList, 1, ArgumentCount));
	end

	return Method(table.unpack(ArgumentList, 1, ArgumentCount));
end

Blunderer.Try = Nester.Wrap(
	function(Method: (( ... any) -> ( ... any)), ...: any): (boolean, ... any)
		TryCallCount += 1;

		local PackedArguments = table.pack( ... );

		if not Blunderer.Enabled then
			local DirectResults = table.pack(Method(table.unpack(PackedArguments, 1, PackedArguments.n)));

			return true, table.unpack(DirectResults, 1, DirectResults.n);
		end

		local CapturedError: string? = nil;
		local CallResults = table.pack(xpcall(
			function(): ( ... any)
				return Method(table.unpack(PackedArguments, 1, PackedArguments.n));
			end,
			function(ErrorObject: any): (string)
				CapturedError = tostring(ErrorObject);
				TryErrorCount += 1;
				LastCapturedError = CapturedError;
				DefaultErrorHandler(ErrorObject, PackedArguments, PackedArguments.n);

				return CapturedError :: string;
			end
		));

		if CallResults[1] then
			return true, table.unpack(CallResults, 2, CallResults.n);
		end

		return false, CapturedError;
	end,
	{
		ResetCounters = function(): ()
			TryCallCount = 0;
			TryErrorCount = 0;
		end,
	},
	{
		CallCount = function(): (number)
			return TryCallCount;
		end,
		ErrorCount = function(): (number)
			return TryErrorCount;
		end,
		LastError = function(): (string?)
			return LastCapturedError;
		end,
	}
);

Blunderer.Run = Nester.Wrap(
	function(Method: (( ... any) -> ( ... any)), Arguments: { [any]: any }?, ReturnSuccess: boolean?): ( ... any)
		RunCallCount += 1;

		local ArgumentList: { [any]: any } = Arguments or { };
		local ArgumentCount: number = GetHighestIndex(ArgumentList);

		if not Blunderer.Enabled then
			if ReturnSuccess then
				return true, Method(table.unpack(ArgumentList, 1, ArgumentCount));
			end

			return Method(table.unpack(ArgumentList, 1, ArgumentCount));
		end

		local CallResults = table.pack(xpcall(
			function(): ( ... any)
				return Method(table.unpack(ArgumentList, 1, ArgumentCount));
			end,
			function(ErrorObject: any): (string)
				local FormattedError: string = tostring(ErrorObject);
				RunErrorCount += 1;
				LastCapturedError = FormattedError;
				DefaultErrorHandler(ErrorObject, ArgumentList, ArgumentCount);

				return FormattedError;
			end
		));

		if CallResults[1] then
			if ReturnSuccess then
				return table.unpack(CallResults, 1, CallResults.n);
			end

			return table.unpack(CallResults, 2, CallResults.n);
		end

		if ReturnSuccess then
			return false, CallResults[2];
		end

		return nil;
	end,
	{
		ResetCounters = function(): ()
			RunCallCount = 0;
			RunErrorCount = 0;
		end,
	},
	{
		CallCount = function(): (number)
			return RunCallCount;
		end,
		ErrorCount = function(): (number)
			return RunErrorCount;
		end,
		LastError = function(): (string?)
			return LastCapturedError;
		end,
	}
);

Blunderer.Raw = table.freeze({
	Try = TryRaw,
	Run = RunRaw,
});



setmetatable(Blunderer, {
	__call = function(_TargetTable: any, Method: (( ... any) -> ( ... any)), Arguments: { [any]: any }?, ReturnSuccess: boolean?): ( ... any)
		return Blunderer.Run(Method, Arguments, ReturnSuccess);
	end,
});

Nester.AttachModuleProperties(Blunderer, {
	TotalCalls = function(): (number)
		return (TryCallCount + RunCallCount);
	end,
	TotalErrors = function(): (number)
		return (TryErrorCount + RunErrorCount);
	end,
	LastError = function(): (string?)
		return LastCapturedError;
	end,
});



Registry.Register('Blunderer', {
	Query = function(): ({ [string]: any })
		return {
			TryCalls    = TryCallCount,
			TryErrors   = TryErrorCount,
			RunCalls    = RunCallCount,
			RunErrors   = RunErrorCount,
			TotalCalls  = (TryCallCount + RunCallCount),
			TotalErrors = (TryErrorCount + RunErrorCount),
			LastError   = LastCapturedError,
		};
	end,
	Members = {
		ResetCounters = function(): ()
			TryCallCount = 0;
			TryErrorCount = 0;
			RunCallCount = 0;
			RunErrorCount = 0;
			LastCapturedError = nil;
		end,
	},
	Properties = {
		TotalCalls = function(): (number)
			return (TryCallCount + RunCallCount);
		end,
		TotalErrors = function(): (number)
			return (TryErrorCount + RunErrorCount);
		end,
		LastError = function(): (string?)
			return LastCapturedError;
		end,
	},
});



return Blunderer;