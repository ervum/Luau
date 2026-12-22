--!strict

---> Protect-calls the passed function using explicit argument unpacking without circular table dependencies.

export type ErrorSinkCallback = ((ErrorMessage: string, Arguments: { [number?]: any }?) -> ());

local Blunderer: { [string?]: any } = {
	Enabled = true,
};



local CustomSink: ErrorSinkCallback? = nil;



local function DefaultErrorHandler(ErrorMessage: any, Arguments: { [number?]: any }?): ()
	local Trace: string = debug.traceback('', 3);
	local Header: string = `\n Called by <{Trace}>`;

	if CustomSink then
		CustomSink(tostring(ErrorMessage), Arguments);

		return;
	end

	warn(ErrorMessage, Arguments and `{Header} with arguments:` or `{Header} with no arguments.`);

	if Arguments then
		for EntryKey: any, EntryValue: any in Arguments do
			warn(`  [{tostring(EntryKey)}]: {tostring(EntryValue)} ({typeof(EntryValue)});`);
		end
	end
end

local function PackResults( ...: any): ({ n: number, [number?]: any })
	return { n = select('#', ... ), ... };
end



function Blunderer.SetEnabled(IsEnabled: boolean): ()
	Blunderer.Enabled = IsEnabled;
end

function Blunderer.SetErrorSink(Sink: ErrorSinkCallback?): ()
	CustomSink = Sink;
end

function Blunderer.Try(Method: (( ... any) -> ( ... any)), ...: any): (boolean, ... any)
	local PackedArgs: { n: number, [number?]: any } = PackResults( ... );

	if not (Blunderer.Enabled) then
		local DirectResults: { n: number, [number?]: any } = PackResults(Method(table.unpack(PackedArgs, 1, PackedArgs.n)));

		return true, table.unpack(DirectResults, 1, DirectResults.n);
	end

	local CapturedError: string? = nil;
	local CallResults: { n: number, [number?]: any } = PackResults(xpcall(
		function(): ( ... any)
			return Method(table.unpack(PackedArgs, 1, PackedArgs.n));
		end,
		function(ErrorObject: any): (string)
			CapturedError = tostring(ErrorObject);
			DefaultErrorHandler(ErrorObject, PackedArgs);

			return CapturedError :: string;
		end
	));

	if CallResults[1] then
		return true, table.unpack(CallResults, 2, CallResults.n);
	end

	return false, CapturedError;
end

function Blunderer.Run(Method: (( ... any) -> ( ... any)), Arguments: { [any]: any }?, ReturnSuccess: boolean?): ( ... any)
	local ArgList: { [number?]: any } = Arguments or { };
	local ArgCount: number = #ArgList;

	if not (Blunderer.Enabled) then
		if ReturnSuccess then
			return true, Method(table.unpack(ArgList, 1, ArgCount));
		end

		return Method(table.unpack(ArgList, 1, ArgCount));
	end

	local CallResults: { n: number, [number?]: any } = PackResults(xpcall(
		function(): ( ... any)
			return Method(table.unpack(ArgList, 1, ArgCount));
		end,
		function(ErrorObject: any): (string)
			DefaultErrorHandler(ErrorObject, ArgList);

			return tostring(ErrorObject);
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
end



setmetatable(Blunderer, {
	__call = function(_: any, Method: (( ... any) -> ( ... any)), Arguments: { [any]: any }?, ReturnSuccess: boolean?): ( ... any)
		return Blunderer.Run(Method, Arguments, ReturnSuccess);
	end,
});



return Blunderer :: typeof(Blunderer);
