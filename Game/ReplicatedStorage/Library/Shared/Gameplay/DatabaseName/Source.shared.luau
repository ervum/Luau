--!strict

---> Resolves the DataStore name from the place's Marketplace product info with safe Studio/offline fallback.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Blunderer = Library.Module.Blunderer;
local Logger = Library.Module.Logger;

local MarketplaceService = Services.MarketplaceService;

local DefaultDatabaseName: string = 'OrbCompanionsDatabase';



local function ResolveDatabaseName(): (string)
	if (game.PlaceId <= 0) then
		return DefaultDatabaseName;
	end

	local Success: boolean, ProductInformation: any = Blunderer.Try(function(): (any)
		return MarketplaceService:GetProductInfo(game.PlaceId);
	end);

	if Success and (typeof(ProductInformation) == 'table') and (typeof(ProductInformation.Name) == 'string') then
		local SanitizedName: string = string.gsub(`{ProductInformation.Name}Database`, '%W', '');

		if (SanitizedName ~= '') then
			return SanitizedName;
		end
	else
		Logger.Warn(`Unable to fetch PlaceId {game.PlaceId} name; using fallback '{DefaultDatabaseName}'.`, 'DatabaseName');
	end

	return DefaultDatabaseName;
end



return ResolveDatabaseName();