local WindDirection: number = script:WaitForChild('Direction').Value;
local WindSpeed: number = script:WaitForChild('Speed').Value;
local WindPower: number = script:WaitForChild('Power').Value;
local WindLines = require(script['WindLines*']);



WindLines:Init({
	Direction = WindDirection,
	Speed = WindSpeed,
	Lifetime = 1.5,
	SpawnRate = 7.0,
});