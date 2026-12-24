--!strict

---> Immutable power-of-ten scale names used by HugeInteger human-readable formatting.

local NumberNames = {
	[2]   = 'hundred',
	[3]   = 'thousand',
	[6]   = 'million',
	[9]   = 'billion',
	[12]  = 'trillion',
	[15]  = 'quadrillion',
	[18]  = 'quintillion',
	[21]  = 'sextillion',
	[24]  = 'septillion',
	[27]  = 'octillion',
	[30]  = 'nonillion',
	[33]  = 'decillion',
	[36]  = 'undecillion',
	[39]  = 'duodecillion',
	[42]  = 'tredecillion',
	[45]  = 'quattuordecillion',
	[48]  = 'quindecillion',
	[51]  = 'sexdecillion',
	[54]  = 'septendecillion',
	[57]  = 'octodecillion',
	[60]  = 'novemdecillion',
	[63]  = 'vigintillion',
	[66]  = 'unvigintillion',
	[69]  = 'duovigintillion',
	[72]  = 'trevigintillion',
	[75]  = 'quattuorvigintillion',
	[78]  = 'quinvigintillion',
	[81]  = 'sexvigintillion',
	[84]  = 'septenvigintillion',
	[87]  = 'octovigintillion',
	[90]  = 'novemvigintillion',
	[93]  = 'trigintillion',
	[96]  = 'untrigintillion',
	[99]  = 'duotrigintillion',
	[102] = 'tretrigintillion',
	[105] = 'quattuortrigintillion',
	[108] = 'quintrigintillion',
	[111] = 'sextrigintillion',
	[114] = 'septentrigintillion',
	[117] = 'octotrigintillion',
	[120] = 'novemtrigintillion',
	[123] = 'quadragintillion',
	[153] = 'quinquagintillion',
	[183] = 'sexagintillion',
	[213] = 'septuagintillion',
	[243] = 'octagintillion',
	[273] = 'nonagintillion',
	[303] = 'centillion',
};



export type NumberNamesType = {
	[number]: string,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(NumberNames);



return NumberNames;