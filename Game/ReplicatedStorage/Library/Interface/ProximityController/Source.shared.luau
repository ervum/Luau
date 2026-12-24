--!strict

---> Observer-driven proximity interaction (continuous distance-based peek + auto-open) and zone audio controller.

local ProximityController = { };
ProximityController.__index = ProximityController;



export type ProximityControllerConfiguration = {
	WindowManager:        any,
	PollInterval:         number?,
	InteractionTag:       string?,
	ZoneTag:              string?,
	AutoOpenThreshold:    number?,
	Songs:                { [string]: (string | Sound) }?,
	CrossfadeDuration:    number?,
	LocationResolver:     ((Instance) -> ({ string }?))?,
	OnMissingWindowFound: ((string, BasePart) -> ())?,
};

export type ProximityControllerObject = {
	Start:   ((self: ProximityControllerObject) -> ()),
	Stop:    ((self: ProximityControllerObject) -> ()),
	Destroy: ((self: ProximityControllerObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Janitor = Library.Module.Janitor;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local SoundManager = Library.Module.SoundManager;
local Ensurer = Library.Module.Ensurer;

local Players = Services.Players;
local Workspace = Services.Workspace;



local function ResolveWindowName(RegionPart: BasePart): (string)
	local WindowAttribute = RegionPart:GetAttribute('WindowName');

	if (typeof(WindowAttribute) == 'string') and (WindowAttribute ~= '') then
		return WindowAttribute;
	end

	return RegionPart.Parent and RegionPart.Parent.Name or RegionPart.Name;
end

local function ComputeHorizontalProgress(RegionPart: BasePart, RootPosition: Vector3): (number)
	local RegionPosition: Vector3 = RegionPart.Position;
	local VerticalDelta: number = math.abs(RootPosition.Y - RegionPosition.Y);
	local HalfHeight: number = math.max((RegionPart.Size.Y * 0.5), 12.0);

	if (VerticalDelta > HalfHeight) then
		return 0.0;
	end

	local Radius: number = math.max(RegionPart.Size.X, RegionPart.Size.Z) * 0.5;

	if (Radius <= 0.01) then
		return 0.0;
	end

	local DeltaX: number = (RootPosition.X - RegionPosition.X);
	local DeltaZ: number = (RootPosition.Z - RegionPosition.Z);
	local HorizontalDistance: number = math.sqrt((DeltaX * DeltaX) + (DeltaZ * DeltaZ));

	if (HorizontalDistance >= Radius) then
		return 0.0;
	end

	return math.clamp((1.0 - (HorizontalDistance / Radius)), 0.0, 1.0);
end



function ProximityController.New(Configuration: ProximityControllerConfiguration): (ProximityControllerObject)
	Ensurer.Rules({
		{ Configuration, 'table' },
		{ Configuration.WindowManager, 'table' },
		{ Configuration.PollInterval, 'number?' },
		{ Configuration.InteractionTag, 'string?' },
		{ Configuration.ZoneTag, 'string?' },
		{ Configuration.AutoOpenThreshold, 'number?' },
		{ Configuration.CrossfadeDuration, 'number?' },
	});

	local InstanceObject = {
		_Configuration      = Configuration,
		_Janitor            = Janitor.New(),
		_InteractionRegions = { } :: { [BasePart]: boolean },
		_ZoneRegions        = { } :: { [BasePart]: boolean },
		_InsideMap          = { } :: { [BasePart]: boolean },
		_ActiveZone         = nil :: BasePart?,
		_Running            = false,
		_Destroyed          = false,
	};

	setmetatable(InstanceObject, ProximityController);

	return (InstanceObject :: any) :: ProximityControllerObject;
end

function ProximityController:Start(): ()
	if self._Destroyed or self._Running then return end

	self._Running = true;

	local Configuration: ProximityControllerConfiguration = self._Configuration;
	local WindowManagerReference = Configuration.WindowManager;
	local InteractionTag: string = Configuration.InteractionTag or 'Interaction Region';
	local ZoneTag: string = Configuration.ZoneTag or 'Region';
	local PollInterval: number = Configuration.PollInterval or 0.05;
	local AutoOpenThreshold: number = Configuration.AutoOpenThreshold or 0.75;
	local CrossfadeDuration: number = Configuration.CrossfadeDuration or 2.5;
	local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();

	local OverlapParameters = OverlapParams.new();
	OverlapParameters.FilterType = Enum.RaycastFilterType.Include;

	local CachedRootPart: BasePart? = nil;

	local StopInteractionObserver = Observer.ObserveTag(InteractionTag, function(TaggedInstance: Instance): ((() -> ())?)
		if not TaggedInstance:IsA('BasePart') then
			return nil;
		end

		self._InteractionRegions[TaggedInstance] = true;

		return function(): ()
			self._InteractionRegions[TaggedInstance] = nil;

			if self._InsideMap[TaggedInstance] then
				self._InsideMap[TaggedInstance] = nil;

				local WindowHandle = WindowManagerReference:GetWindow(ResolveWindowName(TaggedInstance));

				if WindowHandle then
					WindowHandle:SetProximityProgress(0.0, AutoOpenThreshold);
				end
			end
		end;
	end);

	local StopZoneObserver = Observer.ObserveTag(ZoneTag, function(TaggedInstance: Instance): ((() -> ())?)
		if not TaggedInstance:IsA('BasePart') or TaggedInstance:HasTag(InteractionTag) then
			return nil;
		end

		self._ZoneRegions[TaggedInstance] = true;

		return function(): ()
			self._ZoneRegions[TaggedInstance] = nil;

			if (self._ActiveZone == TaggedInstance) then
				self._ActiveZone = nil;
			end
		end;
	end);

	self._Janitor:Add(StopInteractionObserver, true, 'InteractionObserver');
	self._Janitor:Add(StopZoneObserver, true, 'ZoneObserver');

	local RegionHandle = Pulse.Start({
		Method = function(): ()
			local Character = LocalPlayer.Character;
			local HumanoidRootPart = Character and Character:FindFirstChild('HumanoidRootPart') or nil;

			if not HumanoidRootPart or not HumanoidRootPart:IsA('BasePart') then return end

			local RootPosition: Vector3 = HumanoidRootPart.Position;

			if (CachedRootPart ~= HumanoidRootPart) then
				CachedRootPart = HumanoidRootPart;
				OverlapParameters.FilterDescendantsInstances = { HumanoidRootPart };
			end

			---> Continuous distance-based proximity peek + auto-open for building Interaction Regions.
			for RegionPart: BasePart in self._InteractionRegions do
				local Progress: number = ComputeHorizontalProgress(RegionPart, RootPosition);
				local IsInside: boolean = (Progress > 0.0);
				local WasInside: boolean = (self._InsideMap[RegionPart] == true);
				local WindowName: string = ResolveWindowName(RegionPart);
				local WindowHandle = WindowManagerReference:GetWindow(WindowName);

				if IsInside then
					self._InsideMap[RegionPart] = true;

					if WindowHandle then
						WindowHandle:SetProximityProgress(Progress, AutoOpenThreshold);
					elseif not WasInside then
						if Configuration.OnMissingWindowFound then
							Configuration.OnMissingWindowFound(WindowName, RegionPart);
						else
							WindowManagerReference:Notify('Coming Soon...', `{WindowName} is not available yet.`);
						end
					end
				elseif WasInside then
					self._InsideMap[RegionPart] = false;

					if WindowHandle then
						WindowHandle:SetProximityProgress(0.0, AutoOpenThreshold);
					end
				end
			end

			---> Zone music & location banner transitions.
			for ZonePart: BasePart in self._ZoneRegions do
				local IsInsideZone: boolean = (#Workspace:GetPartsInPart(ZonePart, OverlapParameters) > 0);

				if IsInsideZone and (self._ActiveZone ~= ZonePart) then
					self._ActiveZone = ZonePart;

					if Configuration.Songs then
						local SongKey = ZonePart:GetAttribute('Song');
						local TargetSong = (typeof(SongKey) == 'string') and Configuration.Songs[SongKey] or nil;

						if TargetSong then
							SoundManager.PlayMusic(TargetSong, CrossfadeDuration, nil);
						else
							SoundManager.StopMusic(CrossfadeDuration);
						end
					end

					if Configuration.LocationResolver then
						local Lines = Configuration.LocationResolver(ZonePart);

						if Lines then
							WindowManagerReference:Locate(Lines);
						end
					end
				end
			end
		end,
		Await      = PollInterval,
		SignalType = 'Heartbeat',
	});

	self._Janitor:Add(RegionHandle, 'Stop', 'RegionPulse');
end

function ProximityController:Stop(): ()
	if not self._Running then return end

	self._Running = false;
	self._Janitor:Cleanup();
	table.clear(self._InteractionRegions);
	table.clear(self._ZoneRegions);
	table.clear(self._InsideMap);
	self._ActiveZone = nil;
end

function ProximityController:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:Stop();
	self._Janitor:Destroy();
end



return ProximityController;