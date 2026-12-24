--!strict

---> Indexed hero accessory pool definitions with type categorization and gacha drop chances.

export type HeroAccessoryEntry = {
	Index:  number,
	Name:   string,
	Type:   string,
	Chance: number,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;
local HeroAccessoriesTypes = Library.Module.HeroAccessoriesTypes;

local HeroAccessoriesIndex: { HeroAccessoryEntry } = {
	{ Index = 0,  Name = 'Hair',              Type = HeroAccessoriesTypes[1], Chance = 19.99 },
	{ Index = 1,  Name = 'Tail',              Type = HeroAccessoriesTypes[2], Chance = 15.0  },
	{ Index = 2,  Name = 'Leg Paws',          Type = HeroAccessoriesTypes[3], Chance = 10.5  },
	{ Index = 3,  Name = 'Arm Paws',          Type = HeroAccessoriesTypes[3], Chance = 10.0  },
	{ Index = 4,  Name = 'Mouse Ears',        Type = HeroAccessoriesTypes[1], Chance = 8.0   },
	{ Index = 5,  Name = 'Bunny Ears',        Type = HeroAccessoriesTypes[1], Chance = 7.5   },
	{ Index = 6,  Name = 'Cat Ears',          Type = HeroAccessoriesTypes[1], Chance = 7.0   },
	{ Index = 7,  Name = 'Hat',               Type = HeroAccessoriesTypes[1], Chance = 5.0   },
	{ Index = 8,  Name = 'Bullet-Hat',        Type = HeroAccessoriesTypes[1], Chance = 4.5   },
	{ Index = 9,  Name = 'Small Hat',         Type = HeroAccessoriesTypes[1], Chance = 3.5   },
	{ Index = 10, Name = 'Small Bullet-Hat',  Type = HeroAccessoriesTypes[1], Chance = 3.0   },
	{ Index = 11, Name = 'Boots',             Type = HeroAccessoriesTypes[3], Chance = 2.0   },
	{ Index = 12, Name = 'Gauntlets',         Type = HeroAccessoriesTypes[3], Chance = 1.7   },
	{ Index = 13, Name = 'Suit-Bow',          Type = HeroAccessoriesTypes[2], Chance = 1.0   },
	{ Index = 14, Name = 'Suit-Tie',          Type = HeroAccessoriesTypes[2], Chance = 0.8   },
	{ Index = 15, Name = 'Halo',              Type = HeroAccessoriesTypes[1], Chance = 0.4   },
	{ Index = 16, Name = 'Orbiting Planet',   Type = HeroAccessoriesTypes[2], Chance = 0.1   },
};



Table.Freeze(HeroAccessoriesIndex);



return HeroAccessoriesIndex;