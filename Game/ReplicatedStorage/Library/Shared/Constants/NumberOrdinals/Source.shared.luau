--!strict

---> Immutable English word ordinals for single-digit integers used by Mathematics.ToOrdinal.

local NumberOrdinals = {
	[0] = 'Zeroth',
	'First',
	'Second',
	'Third',
	'Fourth',
	'Fifth',
	'Sixth',
	'Seventh',
	'Eighth',
	'Ninth',
};



export type NumberOrdinalsType = {
	[number]: string,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(NumberOrdinals);



return NumberOrdinals;