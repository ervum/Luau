--!strict

export type TimeSuffixesType = {
	[string?]: { [number?]: number },
};



return {
	['y']  = { 31536000, 31622400 },
	['mo'] = { 2419200, 2505600, 2592000, 2678400 },
	['w']  = { 604800 },
	['d']  = { 86400 },
	['h']  = { 3600 },
	['m']  = { 60 },
	['s']  = { 1 },
	['ds'] = { 0.1 },
	['cs'] = { 0.01 },
	['ms'] = { 0.001 },
} :: TimeSuffixesType;
