--!strict

---> Rarity tier definitions with drop chances, boost ranges, ColorSequence gradients, and optional hatching Sounds.

export type RarityEntry = {
	Index:      number,
	Name:       string,
	Boost:      {
		Minimum: NumberOrString,
		Maximum: NumberOrString,
	},
	Chance:     number,
	Background: string,
	Gradient:   ColorSequence,
	Sound:      Sound?,
};

export type RaritiesType = { RarityEntry };

type NumberOrString = (number | string);



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;

local SoundsFolder = ReplicatedStorage.Library:FindFirstChild('Sounds');
local HatchingFolder = SoundsFolder and SoundsFolder:FindFirstChild('Hatching') or nil;



local function FindHatchingSound(SoundName: string): (Sound?)
	local Candidate = HatchingFolder and HatchingFolder:FindFirstChild(SoundName) or nil;

	if Candidate and Candidate:IsA('Sound') then
		return Candidate;
	end

	return nil;
end

local function BuildGradient(Stops: { [number]: Color3 }): (ColorSequence)
	local OrderedTimes: { number } = { };

	for TimeStamp: number in Stops do
		table.insert(OrderedTimes, TimeStamp);
	end

	table.sort(OrderedTimes);

	local Keypoints: { ColorSequenceKeypoint } = table.create(#OrderedTimes);

	for Index: number, TimeStamp: number in OrderedTimes do
		Keypoints[Index] = ColorSequenceKeypoint.new(TimeStamp, Stops[TimeStamp]);
	end

	return ColorSequence.new(Keypoints);
end



local Rarities: RaritiesType = {
	{
		Index      = 0,
		Name       = 'Common',
		Boost      = { Minimum = 0.001, Maximum = 0.005 },
		Chance     = 9e+01,
		Background = 'rbxassetid://18450000070',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(64, 64, 64),
			[1.0] = Color3.fromRGB(255, 255, 255),
		}),
		Sound      = FindHatchingSound('Common'),
	},
	{
		Index      = 1,
		Name       = 'Uncommon',
		Boost      = { Minimum = 0.005, Maximum = 0.01 },
		Chance     = 9e00,
		Background = 'rbxassetid://18450003235',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(0, 255, 175),
			[1.0] = Color3.fromRGB(135, 255, 225),
		}),
		Sound      = FindHatchingSound('Uncommon'),
	},
	{
		Index      = 2,
		Name       = 'Rare',
		Boost      = { Minimum = 0.01, Maximum = 0.05 },
		Chance     = 9e-01,
		Background = 'rbxassetid://18450005622',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(0, 105, 255),
			[1.0] = Color3.fromRGB(135, 255, 255),
		}),
		Sound      = FindHatchingSound('Rare'),
	},
	{
		Index      = 3,
		Name       = 'Epic',
		Boost      = { Minimum = 0.05, Maximum = 0.1 },
		Chance     = 9e-02,
		Background = 'rbxassetid://18450012978',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(75, 75, 125),
			[1.0] = Color3.fromRGB(185, 185, 255),
		}),
		Sound      = FindHatchingSound('Epic'),
	},
	{
		Index      = 4,
		Name       = 'Unique',
		Boost      = { Minimum = 0.1, Maximum = 0.5 },
		Chance     = 9e-03,
		Background = 'rbxassetid://18450008269',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(155, 35, 35),
			[1.0] = Color3.fromRGB(215, 115, 215),
		}),
		Sound      = FindHatchingSound('Unique'),
	},
	{
		Index      = 5,
		Name       = 'Legendary',
		Boost      = { Minimum = 0.5, Maximum = 1.0 },
		Chance     = 9e-04,
		Background = 'rbxassetid://18450015293',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(255, 25, 0),
			[1.0] = Color3.fromRGB(255, 255, 175),
		}),
		Sound      = FindHatchingSound('Legendary'),
	},
	{
		Index      = 6,
		Name       = 'Mythical',
		Boost      = { Minimum = 1.0, Maximum = 5.0 },
		Chance     = 9e-05,
		Background = 'rbxassetid://18450018131',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(0, 255, 255),
			[1.0] = Color3.fromRGB(255, 55, 255),
		}),
		Sound      = FindHatchingSound('Mythical'),
	},
	{
		Index      = 7,
		Name       = 'Primordial',
		Boost      = { Minimum = 5.0, Maximum = 10.0 },
		Chance     = 9e-06,
		Background = 'rbxassetid://18450020990',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(55, 55, 255),
			[1.0] = Color3.fromRGB(255, 155, 65),
		}),
		Sound      = FindHatchingSound('Primordial'),
	},
	{
		Index      = 8,
		Name       = 'Godlike',
		Boost      = { Minimum = '/10', Maximum = '/1' },
		Chance     = 9e-07,
		Background = 'rbxassetid://18450023122',
		Gradient   = BuildGradient({
			[0.00] = Color3.fromRGB(25, 55, 175),
			[0.25] = Color3.fromRGB(95, 255, 205),
			[0.50] = Color3.fromRGB(255, 255, 135),
			[0.75] = Color3.fromRGB(145, 95, 255),
			[1.00] = Color3.fromRGB(65, 75, 255),
		}),
		Sound      = FindHatchingSound('Godlike'),
	},
	{
		Index      = 9,
		Name       = 'Omnipotent',
		Boost      = { Minimum = '*1', Maximum = '*10' },
		Chance     = 9e-08,
		Background = 'rbxassetid://18450024770',
		Gradient   = BuildGradient({
			[0.0] = Color3.fromRGB(255, 255, 255),
			[1.0] = Color3.fromRGB(255, 255, 255),
		}),
		Sound      = FindHatchingSound('Omnipotent'),
	},
};



Table.Freeze(Rarities);



return Rarities;