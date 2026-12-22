--!strict

export type NumberOrdinalsType = {
	[number?]: string,
};



return {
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
} :: NumberOrdinalsType;
