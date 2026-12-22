--!strict

export type CoordinateFramesType = {
	[string?]: {
		[number?]: {
			[number?]: string,
		},
	},
};



return {
	['1D'] = {
		{ 'Scale' },
		{ 'Scale', 'Offset' },
	},

	['2D'] = {
		{ 'X', 'Y' },
		{ 'XScale', 'XOffset', 'YScale', 'YOffset' },
	},

	['3D'] = {
		{ 'X', 'Y', 'Z' },
	},

	['Matrix'] = {
		{ 'Position', 'XVector', 'YVector', 'ZVector' },
	},
} :: CoordinateFramesType;
