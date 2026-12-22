--!strict

local PlayerClassFolder: Instance = script.Parent :: Instance;
local ConstructorFolder: Instance = PlayerClassFolder.Parent :: Instance;
local UtilityFolder: Instance = ConstructorFolder.Parent :: Instance;
local SharedFolder: Instance = (UtilityFolder.Parent :: Instance):FindFirstChild('Shared') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Construct = require(ConstructorFolder :: ModuleScript);
local CreateSharedPlayerClass = require(PlayerClassFolder:FindFirstChild('SharedPlayerClass') :: ModuleScript);



local P: Players = (Services.P);

export type ClientPlayerOptions = {
	GetDataRemote: RemoteFunction?,
	SetDataRemote: RemoteEvent?,
	LocalCache:    { [string?]: any }?,
	Languages:     { [string?]: { [string?]: string } }?,
};



return function(Options: ClientPlayerOptions?): (any)
	local ResolvedOptions: ClientPlayerOptions = Options or { };
	local LocalPlayer: Player = (P.LocalPlayer) or P.PlayerAdded:Wait();
	local InitialCharacter: Model = (LocalPlayer.Character) or LocalPlayer.CharacterAdded:Wait();
	local GetDataRemote: RemoteFunction? = (ResolvedOptions.GetDataRemote);
	local SetDataRemote: RemoteEvent? = (ResolvedOptions.SetDataRemote);
	local LocalCache: { [string?]: any } = (ResolvedOptions.LocalCache) or { };
	local SharedPlayerMethods = CreateSharedPlayerClass({ Languages = (ResolvedOptions.Languages) });

	return Construct({
		ID        = (LocalPlayer.UserId),
		Player    = LocalPlayer,
		Character = InitialCharacter,
		Cache     = LocalCache,
	}, {
		['GetData'] = function(self: any, Keys: { [number?]: any }?, Disambiguations: { [number?]: boolean }?): ( ... any)
			local ResolvedKeys: { [number?]: any } = Keys or { };
			local ResolvedDisambiguations: { [number?]: boolean } = Disambiguations or { };

			if GetDataRemote then
				return GetDataRemote:InvokeServer(ResolvedKeys, ResolvedDisambiguations);
			end

			return self:Find(ResolvedKeys, ResolvedDisambiguations);
		end,

		['SetData'] = function(
			self:            any,
			Keys:            { [any]: any },
			NewValues:       { [number?]: any }?,
			NewKeys:         { [number?]: any }?,
			Disambiguations: { [number?]: boolean }?
		): (any)
			local ResolvedNewValues: { [number?]: any } = NewValues or { };
			local ResolvedNewKeys: { [number?]: any } = NewKeys or { };
			local ResolvedDisambiguations: { [number?]: boolean } = Disambiguations or { };

			if SetDataRemote then
				SetDataRemote:FireServer(Keys, ResolvedNewValues, ResolvedNewKeys, ResolvedDisambiguations);
			end

			return self:Modify(Keys, ResolvedNewValues, ResolvedNewKeys, ResolvedDisambiguations);
		end,

		['SetPlayer'] = function(self: any): (Player, Model)
			local ActivePlayer: Player = (P.LocalPlayer) or P.PlayerAdded:Wait();
			local ActiveCharacter: Model = (ActivePlayer.Character) or ActivePlayer.CharacterAdded:Wait();

			self.Player = ActivePlayer;
			self.Character = ActiveCharacter;

			return ActivePlayer, ActiveCharacter;
		end,
	}, '{METATABLELESS}', SharedPlayerMethods, {
		{ },
		{ },
		{ },
	});
end
