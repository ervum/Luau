--!strict

---> Reverse lookup table mapping hero accessory names to their HeroAccessoriesIndex position and metadata.

local HeroAccessoriesInversedIndex: { [string]: InversedAccessoryEntry } = { };

export type InversedAccessoryEntry = {
	['Table Index']: number,
	Index:           number,
	Type:            string,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;
local HeroAccessoriesIndex = Library.Module.HeroAccessoriesIndex;



for TableIndex: number, Accessory in HeroAccessoriesIndex do
	HeroAccessoriesInversedIndex[Accessory.Name] = {
		['Table Index'] = TableIndex,
		Index           = Accessory.Index,
		Type            = Accessory.Type,
	};
end

Table.Freeze(HeroAccessoriesInversedIndex);



return HeroAccessoriesInversedIndex;