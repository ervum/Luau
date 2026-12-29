--!strict

---> Resolves a Player alongside timeout-bounded Character, Humanoid, HumanoidRootPart, and CurrentCamera references.

local GetPlayer = { };



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Spawner = Library.Module.Spawner;
local Ensurer = Library.Module.Ensurer;

local Players = Services.Players;
local RunService = Services.RunService;
local Workspace = Services.Workspace;

local DefaultTimeoutSeconds: number = 10.0;



function GetPlayer.Resolve(TargetPlayer: Player?, TimeoutSeconds: number?): (Player?, Model?, Humanoid?, BasePart?, Camera?)
	Ensurer.Rules({
		{ TargetPlayer, 'Player?', 'IsA' },
		{ TimeoutSeconds, 'number?' },
	});

	if RunService:IsServer() then
		Ensurer.Assert(TargetPlayer, 'GetPlayer requires an explicit TargetPlayer on the server.');
	end

	local ResolvedPlayer: Player? = TargetPlayer or Players.LocalPlayer;

	if not ResolvedPlayer then
		return nil, nil, nil, nil, Workspace.CurrentCamera;
	end

	local ResolvedTimeout: number = TimeoutSeconds or DefaultTimeoutSeconds;
	local Character: Model? = ResolvedPlayer.Character;

	if not Character then
		local Deadline: number = (os.clock() + ResolvedTimeout);

		while not ResolvedPlayer.Character and ResolvedPlayer:IsDescendantOf(Players) and (os.clock() < Deadline) do
			task.wait(0.05);
		end

		Character = ResolvedPlayer.Character;
	end

	if not Character then
		return ResolvedPlayer, nil, nil, nil, Workspace.CurrentCamera;
	end

	local HumanoidInstance = Character:WaitForChild('Humanoid', ResolvedTimeout);
	local HumanoidRootPart = Character:WaitForChild('HumanoidRootPart', ResolvedTimeout);

	local ValidHumanoid: Humanoid? = (HumanoidInstance and HumanoidInstance:IsA('Humanoid')) and HumanoidInstance or nil;
	local ValidRootPart: BasePart? = (HumanoidRootPart and HumanoidRootPart:IsA('BasePart')) and HumanoidRootPart or nil;

	return ResolvedPlayer, Character, ValidHumanoid, ValidRootPart, Workspace.CurrentCamera;
end

function GetPlayer.ResolveAsynchronously(TargetPlayer: Player?, TimeoutSeconds: number?): (any)
	return Spawner.Run(function(): (Player?, Model?, Humanoid?, BasePart?, Camera?)
		return GetPlayer.Resolve(TargetPlayer, TimeoutSeconds);
	end);
end



setmetatable(GetPlayer, {
	__call = function(_TargetTable: any, TargetPlayer: Player?, TimeoutSeconds: number?): (Player?, Model?, Humanoid?, BasePart?, Camera?)
		return GetPlayer.Resolve(TargetPlayer, TimeoutSeconds);
	end,
});



return GetPlayer;