--!strict

export type DimensionsType = {
	Axes:           { [number?]: string },
	HorizontalAxes: { [number?]: string },
	AxisNormals:    { [string?]: Vector3 },
	CardinalDirections: {
		[number?]: {
			Name:   string,
			Vector: Vector3,
		},
	},
};



return {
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
} :: DimensionsType;
