--!strict

---> Promo code definitions compatible with CodesService (ExpiryDate + functional additive rewards).

local Codes = {
	Release = {
		Rewards = {
			['Inventory.Currencies.Gold Coins'] = function(Current: any): (number)
				return ((tonumber(Current) or 0) + 1e4);
			end,
			['Inventory.Currencies.Diamond Coins'] = function(Current: any): (number)
				return ((tonumber(Current) or 0) + 5e2);
			end,
		},
		ExpiryDate = 1738368000, ---> February 1st, 2025 @ 00:00:00 UTC
	},

	OG = {
		Rewards = {
			['Titles.OG'] = true,
		},
		ExpiryDate = 1738368000,
	},

	Noobiurz = {
		Rewards = {
			['Titles.Noob'] = true,
		},
		ExpiryDate = 1738368000,
	},
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(Codes);



return Codes;