--!strict

---> Immutable 3D spatial axes, unit normals, and horizontal cardinal direction constants.

local Dimensions = {
	Axes               = { 'X', 'Y', 'Z' },
	HorizontalAxes     = { 'X', 'Z' },
	AxisNormals        = {
		X = Vector3.new(1.0, 0.0, 0.0),
		Y = Vector3.new(0.0, 1.0, 0.0),
		Z = Vector3.new(0.0, 0.0, 1.0),
	},
	CardinalDirections = {
		{ Name = '+X', Vector = Vector3.new(1.0, 0.0, 0.0) },
		{ Name = '-X', Vector = Vector3.new(-1.0, 0.0, 0.0) },
		{ Name = '+Z', Vector = Vector3.new(0.0, 0.0, 1.0) },
		{ Name = '-Z', Vector = Vector3.new(0.0, 0.0, -1.0) },
	},
};



export type CardinalDirectionEntry = {
	Name:   string,
	Vector: Vector3,
};

export type DimensionsType = {
	Axes:               { string },
	HorizontalAxes:     { string },
	AxisNormals:        { [string]: Vector3 },
	CardinalDirections: { CardinalDirectionEntry },
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(Dimensions);



return Dimensions;