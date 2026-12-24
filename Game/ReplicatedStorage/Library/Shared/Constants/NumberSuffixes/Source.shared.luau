--!strict

---> Immutable short-scale numeric abbreviation suffixes used by Mathematics.Abbreviate and Deabbreviate.

local NumberSuffixes = {
	['TG']  = 1e93,
	['NV']  = 1e90,
	['OV']  = 1e87,
	['SPV'] = 1e84,
	['SV']  = 1e81,
	['QTV'] = 1e78,
	['QV']  = 1e75,
	['TV']  = 1e72,
	['DV']  = 1e69,
	['UV']  = 1e66,
	['V']   = 1e63,
	['ND']  = 1e60,
	['OD']  = 1e57,
	['SPD'] = 1e54,
	['SD']  = 1e51,
	['QTD'] = 1e48,
	['QD']  = 1e45,
	['TD']  = 1e42,
	['DD']  = 1e39,
	['UD']  = 1e36,
	['D']   = 1e33,
	['N']   = 1e30,
	['O']   = 1e27,
	['SP']  = 1e24,
	['S']   = 1e21,
	['QT']  = 1e18,
	['Q']   = 1e15,
	['T']   = 1e12,
	['B']   = 1e9,
	['M']   = 1e6,
	['K']   = 1e3,
};



export type NumberSuffixesType = {
	[string]: number,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(NumberSuffixes);



return NumberSuffixes;