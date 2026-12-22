--!strict

---> CollectionService-driven proximity interaction and zone audio controller using WindowManager's drag-to-open bottom-peek drawer.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local MathFolder: Instance = UtilityFolder:FindFirstChild('Math') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Pulse = require(FunctionsFolder:FindFirstChild('Pulse') :: ModuleScript);
local NumberManager = require(MathFolder:FindFirstChild('NumberManager') :: ModuleScript);
local TweenManager = require((script.Parent :: Instance):FindFirstChild('TweenManager') :: ModuleScript);



local CS: CollectionService = (Services.CS);
local P: Players = (Services.P);
local TS: TweenService = (Services.TS);
local WS: Workspace = (Services.WS);

export type ProximityControllerConfig = {
	WindowManager:      any,
	PollInterval:       number?,
	InteractionTag:     string?,
	ZoneTag:            string?,
	Songs:              { [string?]: Sound }?,
	LocationResolver:   ((Instance) -> ({ [number?]: string }?))?,
};

export type ProximityControllerObject = {
	Start:   ((self: ProximityControllerObject) -> ()),
	Stop:    ((self: ProximityControllerObject) -> ()),
	Destroy: ((self: ProximityControllerObject) -> ()),
};

local ProximityController: { [string?]: any } = { };
ProximityController.__index = ProximityController;



local function CrossfadeSongs(Songs: { [string?]: Sound }, TargetSong: Sound?): ()
	local Info: TweenInfo = TweenManager.NewTweenInfo(2.5);

	for _: string?, SongInstance: Sound? in Songs do
		if (SongInstance and (SongInstance ~= TargetSong) and (SongInstance.Playing)) then
			local SavedVolume: number = (SongInstance.Volume);
			local FadeOut: Tween = TS:Create(SongInstance, Info, { Volume = 0.0 });

			FadeOut:Play();
			FadeOut.Completed:Once(function(): ()
				SongInstance.Playing = false;
				SongInstance.Volume = SavedVolume;
			end);
		end
	end

	if (TargetSong and not (TargetSong.Playing)) then
		local TargetVolume: number = (TargetSong:GetAttribute('BaseVolume') :: number?) or (TargetSong.Volume);
		TargetSong:SetAttribute('BaseVolume', TargetVolume);
		TargetSong.Volume = 0.0;
		TargetSong.Playing = true;

		TS:Create(TargetSong, Info, { Volume = TargetVolume }):Play();
	end
end



function ProximityController.new(Config: ProximityControllerConfig): (ProximityControllerObject)
	local InstanceObject: { [string?]: any } = {
		_Config    = Config,
		_Janitor   = Janitor.new(),
		_InsideMap = { },
		_ActiveZone = nil,
		_Running   = false,
		_Destroyed = false,
	};

	setmetatable(InstanceObject, ProximityController);

	return (InstanceObject :: any) :: ProximityControllerObject;
end

function ProximityController:Start(): ()
	if ((self._Destroyed) or (self._Running)) then return end

	self._Running = true;

	local Config: ProximityControllerConfig = (self._Config);
	local WindowManagerRef: any = (Config.WindowManager);
	local InteractionTag: string = (Config.InteractionTag) or 'Interaction Region';
	local ZoneTag: string = (Config.ZoneTag) or 'Region';
	local PollInterval: number = (Config.PollInterval) or 0.15;
	local LocalPlayer: Player = (P.LocalPlayer) or P.PlayerAdded:Wait();

	local function StepRegions(): ()
		local Character: Model? = (LocalPlayer.Character);
		local HRP: Instance? = Character and Character:FindFirstChild('HumanoidRootPart') or nil;

		if (not HRP or not HRP:IsA('BasePart')) then return end

		local OverlapFilter: OverlapParams = OverlapParams.new();
		OverlapFilter.FilterType = (Enum.RaycastFilterType.Include);
		OverlapFilter.FilterDescendantsInstances = { HRP };

		for _: number, RegionPart: Instance in CS:GetTagged(ZoneTag) do
			if not RegionPart:IsA('BasePart') then continue end

			local IsInside: boolean = (#WS:GetPartsInPart(RegionPart, OverlapFilter) > 0);
			local WasInside: boolean = ((self._InsideMap[RegionPart]) == true);

			if RegionPart:HasTag(InteractionTag) then
				local WindowName: string = tostring(RegionPart:GetAttribute('WindowName') or ((RegionPart.Parent :: Instance).Name));
				local WindowHandle: any? = WindowManagerRef:GetWindow(WindowName);

				if (IsInside and not WasInside) then
					self._InsideMap[RegionPart] = true;

					if WindowHandle then
						WindowHandle:SetProximityPeek(true);
					else
						WindowManagerRef:Notify(
							'Coming Soon...',
							`{WindowName} has no bound window yet ({NumberManager.ToOrdinal(1, true)} unlock slot ready).`
						);
					end
				elseif (not IsInside and WasInside) then
					self._InsideMap[RegionPart] = false;

					if WindowHandle then
						WindowHandle:SetProximityPeek(false);
					end
				end
			elseif (IsInside and ((self._ActiveZone) ~= RegionPart)) then
				self._ActiveZone = RegionPart;

				if Config.Songs then
					local SongKey: any = RegionPart:GetAttribute('Song');
					CrossfadeSongs(Config.Songs, SongKey and (Config.Songs[SongKey]) or nil);
				end

				if Config.LocationResolver then
					local Lines: { [number?]: string }? = Config.LocationResolver(RegionPart);

					if Lines then
						task.spawn(function(): ()
							WindowManagerRef:Locate(Lines);
						end);
					end
				end
			end
		end
	end

	local Handle = Pulse.Start({
		Method     = StepRegions,
		Await      = PollInterval,
		SignalType = 'Heartbeat',
	});

	(self._Janitor :: Janitor.JanitorObject):Add(Handle, 'Stop', 'RegionPulse');
end

function ProximityController:Stop(): ()
	if not (self._Running) then return end

	self._Running = false;
	(self._Janitor :: Janitor.JanitorObject):Cleanup();
	table.clear(self._InsideMap);
end

function ProximityController:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	self:Stop();
	(self._Janitor :: Janitor.JanitorObject):Destroy();
end



return ProximityController :: {
	new: ((Config: ProximityControllerConfig) -> (ProximityControllerObject)),
};
