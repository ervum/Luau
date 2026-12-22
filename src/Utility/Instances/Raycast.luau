--!strict

---> Typed raycast helper expanded from Ervum's standalone mouse raycaster to support both cursor and screen-point casts.

local InstancesFolder: Instance = script.Parent :: Instance;
local UtilityFolder: Instance = InstancesFolder.Parent :: Instance;
local SharedFolder: Instance = (UtilityFolder.Parent :: Instance):FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local GetPlayer = require(InstancesFolder:FindFirstChild('GetPlayer') :: ModuleScript);



local P: Players = (Services.P);
local WS: Workspace = (Services.WS);

local Exclude: Enum.RaycastFilterType = (Enum.RaycastFilterType.Exclude);
local Include: Enum.RaycastFilterType = (Enum.RaycastFilterType.Include);

local Raycast: { [string?]: any } = { };



local function BuildRaycastParams(Targets: { [number?]: Instance }?, IgnoreList: { [number?]: Instance }?): (RaycastParams)
	local Parameters: RaycastParams = RaycastParams.new();

	if (Targets and (next(Targets) ~= nil)) then
		Parameters.FilterDescendantsInstances = Targets;
		Parameters.FilterType = Include;
	else
		local DefaultIgnore: { [number?]: Instance } = IgnoreList or { };

		if (#DefaultIgnore == 0) then
			local LocalPlayer: Player? = (P.LocalPlayer);

			if (LocalPlayer and (LocalPlayer.Character)) then
				DefaultIgnore = { LocalPlayer.Character :: Instance };
			end
		end

		Parameters.FilterDescendantsInstances = DefaultIgnore;
		Parameters.FilterType = Exclude;
	end

	return Parameters;
end



function Raycast.CastRay(Origin: Vector3, Direction: Vector3, Targets: { [number?]: Instance }?, IgnoreList: { [number?]: Instance }?): (boolean, RaycastResult?)
	local Parameters: RaycastParams = BuildRaycastParams(Targets, IgnoreList);
	local Result: RaycastResult? = WS:Raycast(Origin, Direction, Parameters);

	return (Result ~= nil), Result;
end

function Raycast.FromScreenPoint(ScreenX: number, ScreenY: number, Targets: { [number?]: Instance }?, Distance: number?, CameraOverride: Camera?): (boolean, RaycastResult?)
	local ActiveCamera: Camera? = CameraOverride or (WS.CurrentCamera);

	if not ActiveCamera then
		return false, nil;
	end

	local CastDistance: number = Distance or 1000.0;
	local ScreenRay: Ray = ActiveCamera:ViewportPointToRay(ScreenX, ScreenY);

	return Raycast.CastRay(ScreenRay.Origin, (ScreenRay.Direction * CastDistance), Targets, nil);
end

function Raycast.CastMouse(Targets: { [number?]: Instance }?, RaycastSize: number?): (boolean, RaycastResult?)
	local _: Player, Character: Model, _Humanoid: Humanoid, _RootPart: BasePart, PlayerMouse: Mouse?, ActiveCamera: Camera? = GetPlayer();

	if (not PlayerMouse or not ActiveCamera) then
		return false, nil;
	end

	local MaxDistance: number = RaycastSize or 1000.0;
	local Origin: Vector3 = (ActiveCamera.CFrame.Position);
	local TargetPosition: Vector3 = (PlayerMouse.Hit.Position);
	local Delta: Vector3 = (TargetPosition - Origin);

	if ((Delta.Magnitude) <= 0.0001) then
		return false, nil;
	end

	local Direction: Vector3 = ((Delta.Unit) * MaxDistance);

	return Raycast.CastRay(Origin, Direction, Targets, { Character });
end



setmetatable(Raycast, {
	__call = function(_: any, Targets: { [number?]: Instance }?, RaycastSize: number?): (boolean, RaycastResult?)
		return Raycast.CastMouse(Targets, RaycastSize);
	end,
});



return Raycast :: typeof(Raycast);
