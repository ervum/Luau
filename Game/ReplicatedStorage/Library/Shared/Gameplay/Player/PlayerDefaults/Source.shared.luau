--!strict

---> Immutable canonical schema defaults for every player profile loaded by ProfileManager.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;
local PlayerDefaultsIndex = Library.Module.PlayerDefaultsIndex;
local PlayerUpgrades = Library.Module.PlayerUpgrades;
local PlayerTitles = Library.Module.PlayerTitles;
local Codes = Library.Module.Codes;
local Hero = Library.Module.Hero;
local HeroAccessories = Library.Module.HeroAccessories;
local Boosts = Library.Module.Boosts;
local GameSettings = Library.Module.GameSettings;
local Gamepasses = Library.Module.Gamepasses;
local DeveloperProducts = Library.Module.DeveloperProducts;
local Interface = Library.Module.Interface;

local DefaultUpgrades: { [string]: number } = { };
local DefaultGamepasses: { [string]: boolean } = { };
local DefaultCodes: { [string]: boolean } = { };
local DefaultDeveloperProducts: { [string]: { 
	Stacked: number,
	Amount:  number
} } = { };



for UpgradeName: string in PlayerUpgrades do
	DefaultUpgrades[UpgradeName] = 0;
end

for _: number, Gamepass in Gamepasses do
	DefaultGamepasses[Gamepass.Name] = false;
end

for _: number, Product in DeveloperProducts do
	DefaultDeveloperProducts[Product.Name] = {
		Stacked = 0,
		Amount  = 0,
	};
end

for CodeName: string in Codes do
	DefaultCodes[CodeName] = false;
end



local PlayerDefaults: { [string]: any } = {
	['Index Version'] = PlayerDefaultsIndex['Index Version'],
	ID                = 0,

	Inventory = {
		Heroes = {
			Table.Clone(Hero),
		},
		Companions  = { },
		Accessories = Table.Clone(HeroAccessories),
		Boosts      = Table.Clone(Boosts),
		Currencies  = {
			['Gold Coins']    = 0,
			['Diamond Coins'] = 0,
		},
		['Developer Products'] = DefaultDeveloperProducts,
	},

	Titles   = Table.Clone(PlayerTitles),
	Upgrades = DefaultUpgrades,

	Statistics = {
		Playtime        = 0,
		['Robux Spent'] = 0,
		Realm           = 0,
		World           = 0,
		Zone            = 0,
		Summons         = 0,
		Upgrades        = 0,
		Codes           = DefaultCodes,
	},

	Interface  = Table.Clone(Interface),
	Settings   = Table.Clone(GameSettings),
	Gamepasses = DefaultGamepasses,

	State = {
		Banned = {
			Since    = 0,
			Duration = 0,
			Log      = { },
		},
		Muted = {
			Since    = 0,
			Duration = 0,
			Log      = { },
		},
		Kicked = {
			Log = { },
		},
	},
};



Table.Freeze(PlayerDefaults);



return PlayerDefaults;