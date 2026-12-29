--!strict

---> Single client entry point registering and booting all Constructor.Controller modules via chainable Bootstrapper.Start().

local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);
local Bootstrapper = Library.Module.Bootstrapper;
local Registry = Library.Module.Registry;
local Logger = Library.Module.Logger;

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
})
	:Start()
	:Timeout(30.0, 'Client bootstrap timed out after 30s.')
	:Tap(function(ElapsedMilliseconds: number): ()
		Logger.Print(
			`Client online in {string.format('%.2f', ElapsedMilliseconds)}ms with {Registry.Count} registry provider(s).`,
			'ClientBootstrap'
		);
	end)
	:Catch(function(ErrorReason: any): ()
		Logger.Warn(`Client bootstrap encountered an error: {tostring(ErrorReason)}`, 'ClientBootstrap');
	end);
