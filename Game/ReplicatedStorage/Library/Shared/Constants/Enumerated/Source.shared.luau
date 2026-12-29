--!strict

---> Central frozen enumeration and opaque sentinel registry replacing raw string sentinels across the framework.

local function CreateSentinel(FullName: string): (any)
	local SentinelTable = { };

	setmetatable(SentinelTable, table.freeze({
		__tostring = function(): (string)
			return `Enumerated:{FullName}`;
		end,
	}));

	return table.freeze(SentinelTable);
end



local Enumerated = table.freeze({
	PromiseStatus = table.freeze({
		Started   = CreateSentinel('PromiseStatus:Started'),
		Resolved  = CreateSentinel('PromiseStatus:Resolved'),
		Rejected  = CreateSentinel('PromiseStatus:Rejected'),
		Cancelled = CreateSentinel('PromiseStatus:Cancelled'),
	}),

	Pulse = table.freeze({
		ReturnedArguments = CreateSentinel('Pulse:ReturnedArguments'),
		StopUntilTimeout  = CreateSentinel('Pulse:StopUntilTimeout'),
		NoTimeout         = CreateSentinel('Pulse:NoTimeout'),
	}),

	Table = table.freeze({
		EmptyTable   = CreateSentinel('Table:EmptyTable'),
		NumericIndex = CreateSentinel('Table:NumericIndex'),
	}),

	DataConstructor = table.freeze({
		AllPaths = CreateSentinel('DataConstructor:AllPaths'),
	}),
});



export type Sentinel = typeof(Enumerated.Table.EmptyTable);
export type PromiseStatus = Sentinel;



return Enumerated;
