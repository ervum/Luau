--!strict

---> Single client entry point registering and booting all client Controllers via Bootstrapper.

local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);
local Bootstrapper = Library.Module.Bootstrapper;

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local PlayerScripts = LocalPlayer:WaitForChild('PlayerScripts');
local ControllersFolder = PlayerScripts:WaitForChild('Controllers');

local ClientDataController = require(ControllersFolder:WaitForChild('ClientDataController'));
local InterfaceController = require(ControllersFolder:WaitForChild('InterfaceController'));
local AudioController = require(ControllersFolder:WaitForChild('AudioController'));
local ZoneController = require(ControllersFolder:WaitForChild('ZoneController'));
local TargetSelectionController = require(ControllersFolder:WaitForChild('TargetSelectionController'));
local SprintController = require(ControllersFolder:WaitForChild('SprintController'));
local OverheadController = require(ControllersFolder:WaitForChild('OverheadController'));
local WorldVisualController = require(ControllersFolder:WaitForChild('WorldVisualController'));



Bootstrapper.RegisterList({
	ClientDataController,
	InterfaceController,
	AudioController,
	ZoneController,
	TargetSelectionController,
	SprintController,
	OverheadController,
	WorldVisualController,
});

Bootstrapper.Boot();