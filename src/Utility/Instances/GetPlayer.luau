--!strict

---> Resolves a Player alongside fresh respawn-safe Character, Humanoid, HumanoidRootPart, Mouse, and CurrentCamera references.

local InstancesFolder: Instance = script.Parent :: Instance;
local UtilityFolder: Instance = InstancesFolder.Parent :: Instance;
local SharedFolder: Instance = (UtilityFolder.Parent :: Instance):FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);



local P: Players = (Services.P);
local WS: Workspace = (Services.WS);



local function GetPlayer(TargetPlayer: Player?): (Player, Model, Humanoid, BasePart, Mouse?, Camera?)
	local ResolvedPlayer: Player = TargetPlayer or (P.LocalPlayer) or P.PlayerAdded:Wait();
	local Character: Model = (ResolvedPlayer.Character) or ResolvedPlayer.CharacterAdded:Wait();

	local HumanoidInstance: Humanoid = Character:WaitForChild('Humanoid') :: Humanoid;
	local RootPart: BasePart = Character:WaitForChild('HumanoidRootPart') :: BasePart;
	local PlayerMouse: Mouse? = ((P.LocalPlayer) == ResolvedPlayer) and ResolvedPlayer:GetMouse() or nil;
	local ActiveCamera: Camera? = (WS.CurrentCamera);

	return ResolvedPlayer, Character, HumanoidInstance, RootPart, PlayerMouse, ActiveCamera;
end



return GetPlayer;
