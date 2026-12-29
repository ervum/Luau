--!strict

---> Central decoupled introspection registry allowing any Library module or game service to expose live queryable entries, counters, and summaries via Registry.<ModuleName>().

local Registry = { };



export type ProviderSpecification = {
	Query:      (( ... any) -> ( ... any)),
	Members:    { [string]: any }?,
	Properties: { [string]: (() -> (any)) }?,
	Summary:    (() -> (any))?,
};

type ProviderRecord = {
	Name:    string,
	Handle:  any,
	Summary: (() -> (any))?,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;

local Providers: { [string]: ProviderRecord } = { };
local ProviderCount: number = 0;

local ReservedNames: { [string]: boolean } = {
	Register   = true,
	Unregister = true,
	Has        = true,
	Get        = true,
	Sources    = true,
	Summary    = true,
	Count      = true,
	Raw        = true,
};



local function RegisterRaw(Name: string, Handle: any, SummaryCallback: (() -> (any))?): (any)
	local IsNew: boolean = (Providers[Name] == nil);

	Providers[Name] = {
		Name    = Name,
		Handle  = Handle,
		Summary = SummaryCallback,
	};

	if IsNew then
		ProviderCount += 1;
	end

	return Handle;
end



function Registry.Register(Name: string, Provider: ((( ... any) -> ( ... any)) | ProviderSpecification | any)): (any)
	if (typeof(Name) ~= 'string') or (Name == '') then
		error(`[Registry] Provider name must be a non-empty string, got <{typeof(Name)}>.`, 2);
	end

	if ReservedNames[Name] then
		error(`[Registry] Cannot register reserved Registry key '{Name}'.`, 2);
	end

	local Handle: any;
	local SummaryCallback: (() -> (any))? = nil;

	if Nester.Is(Provider) then
		Handle = Provider;
	elseif (typeof(Provider) == 'function') then
		Handle = Nester.Wrap(Provider);
	elseif (typeof(Provider) == 'table') and (typeof(Provider.Query) == 'function') then
		Handle = Nester.Wrap(Provider.Query, Provider.Members, Provider.Properties);
		SummaryCallback = Provider.Summary;
	else
		error(`[Registry] Invalid provider passed for '{Name}'; expected function, Nester wrapper, or ProviderSpecification table.`, 2);
	end

	return RegisterRaw(Name, Handle, SummaryCallback);
end

function Registry.Unregister(Name: string): (boolean)
	if (typeof(Name) ~= 'string') or (Providers[Name] == nil) then
		return false;
	end

	Providers[Name] = nil;
	ProviderCount = math.max(0, (ProviderCount - 1));

	return true;
end

function Registry.Has(Name: string): (boolean)
	return (typeof(Name) == 'string') and (Providers[Name] ~= nil);
end

function Registry.Get(Name: string): (any?)
	local Record = Providers[Name];

	return Record and Record.Handle or nil;
end

function Registry.Sources(): ({ string })
	local Names: { string } = table.create(ProviderCount);

	for Name: string in Providers do
		table.insert(Names, Name);
	end

	table.sort(Names);

	return Names;
end

function Registry.Summary(): ({ [string]: any })
	local Snapshot: { [string]: any } = { };

	for Name: string, Record in Providers do
		if Record.Summary then
			local Succeeded: boolean, Result: any = pcall(Record.Summary);
			Snapshot[Name] = Succeeded and Result or `Error: {tostring(Result)}`;
		else
			local Succeeded: boolean, Result: any = pcall(function(): (any)
				local CountValue: any = Record.Handle.Count;

				if (CountValue ~= nil) then
					return CountValue;
				end

				return Record.Handle();
			end);

			Snapshot[Name] = Succeeded and Result or `Error: {tostring(Result)}`;
		end
	end

	return Snapshot;
end

Registry.Raw = table.freeze({
	Register = RegisterRaw,
	Get      = function(Name: string): (any?)
		local Record = Providers[Name];

		return Record and Record.Handle or nil;
	end,
	Providers = Providers,
});



setmetatable(Registry, {
	__index = function(_SelfTable: any, Key: any): (any)
		if (Key == 'Count') then
			return ProviderCount;
		end

		local Record = Providers[Key];

		if Record then
			return Record.Handle;
		end

		return nil;
	end,
	__call = function(_SelfTable: any, ProviderName: string?, ...: any): (any)
		if not ProviderName then
			return Registry.Summary();
		end

		local Record = Providers[ProviderName];

		if not Record then
			return nil;
		end

		return Record.Handle( ... );
	end,
});



return Registry;
