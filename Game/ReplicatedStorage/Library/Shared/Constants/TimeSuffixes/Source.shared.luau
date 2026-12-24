--!strict

---> Immutable canonical time unit durations in seconds for Mathematics duration formatting and parsing.

local TimeSuffixes = {
	SecondsBySuffix = {
		['y']  = 31536000,
		['mo'] = 2592000,
		['w']  = 604800,
		['d']  = 86400,
		['h']  = 3600,
		['m']  = 60,
		['s']  = 1,
		['ds'] = 0.1,
		['cs'] = 0.01,
		['ms'] = 0.001,
	},
	OrderedUnits = {
		{ Suffix = 'y',  Seconds = 31536000 },
		{ Suffix = 'mo', Seconds = 2592000 },
		{ Suffix = 'w',  Seconds = 604800 },
		{ Suffix = 'd',  Seconds = 86400 },
		{ Suffix = 'h',  Seconds = 3600 },
		{ Suffix = 'm',  Seconds = 60 },
		{ Suffix = 's',  Seconds = 1 },
		{ Suffix = 'ds', Seconds = 0.1 },
		{ Suffix = 'cs', Seconds = 0.01 },
		{ Suffix = 'ms', Seconds = 0.001 },
	},
};



export type TimeUnitEntry = {
	Suffix:  string,
	Seconds: number,
};

export type TimeSuffixesType = {
	SecondsBySuffix: { [string]: number },
	OrderedUnits:    { TimeUnitEntry },
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(TimeSuffixes);



return TimeSuffixes;