--!strict

---> Default player inventory matrix mapping Rarity -> AccessoryType -> AccessoryName -> 0 count.

local HeroAccessories: HeroAccessoriesMatrix = { };



export type HeroAccessoriesMatrix = {
	[string]: {
		[string]: {
			[string]: number,
		},
	},
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;
local HeroAccessoriesIndex = Library.Module.HeroAccessoriesIndex;
local Rarities = Library.Module.Rarities;



for _: number, Accessory in HeroAccessoriesIndex do
	for _: number, Rarity in Rarities do
		local RarityBucket = HeroAccessories[Rarity.Name];

		if not RarityBucket then
			RarityBucket = { };
			HeroAccessories[Rarity.Name] = RarityBucket;
		end

		local TypeBucket = RarityBucket[Accessory.Type];

		if not TypeBucket then
			TypeBucket = { };
			RarityBucket[Accessory.Type] = TypeBucket;
		end

		TypeBucket[Accessory.Name] = 0;
	end
end

Table.Freeze(HeroAccessories);



return HeroAccessories;