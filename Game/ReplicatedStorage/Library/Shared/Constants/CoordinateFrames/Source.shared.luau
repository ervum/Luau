--!strict

local CoordinateFrames = {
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
};



export type CoordinateFramesType = {
	[string?]: {
		[number?]: {
			[number?]: string,
		},
	},
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(CoordinateFrames);



return CoordinateFrames;
