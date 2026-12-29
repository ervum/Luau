--!strict

---> Observer-driven proximity interaction (continuous distance-based peek + auto-open) and zone audio controller.

local ProximityController = { };
ProximityController.__index = ProximityController;



export type ProximityControllerConfiguration = {
	WindowManager:        any,
	PollInterval:         number?,
	ZonePollInterval:     number?,
	InteractionTag:       string?,
	ZoneTag:              string?,
	AutoOpenThreshold:    number?,
	Songs:                { [string]: (string | Sound) }?,
	CrossfadeDuration:    number?,
	LocationResolver:     ((Instance) -> ({ string }?))?,
	OnMissingWindowFound: ((string, Instance) -> ())?,
	SongResolver:         ((Instance) -> ((string | Sound)?))?,
};

export type ProximityControllerObject = {
	Start:   ((self: ProximityControllerObject) -> (ProximityControllerObject)),
	Stop:    ((self: ProximityControllerObject) -> (ProximityControllerObject)),
	Destroy: ((self: ProximityControllerObject) -> ()),
};

type TrackedInteractionEntry = {
	Source:   Instance,
	Structure: Instance,
	Priority: number,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Janitor = Library.Module.Janitor;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local SoundManager = Library.Module.SoundManager;
local SpatialCaster = Library.Module.SpatialCaster;
local Ensurer = Library.Module.Ensurer;

local Players = Services.Players;
local Workspace = Services.Workspace;



local function ResolveStructure(RegionInstance: Instance): (Instance)
	local Parent = RegionInstance.Parent;

	if Parent and (Parent ~= Workspace) then
		return Parent;
	end

	return RegionInstance;
end

local function ResolveWindowName(RegionInstance: Instance): (string)
	local WindowAttribute = RegionInstance:GetAttribute('WindowName');

	if (typeof(WindowAttribute) == 'string') and (WindowAttribute ~= '') then
		return WindowAttribute;
	end

	local Structure = ResolveStructure(RegionInstance);
	local StructureAttribute = Structure:GetAttribute('WindowName');

	if (typeof(StructureAttribute) == 'string') and (StructureAttribute ~= '') then
		return StructureAttribute;
	end

	return Structure.Name;
end

local function GetRegionBounds(RegionInstance: Instance): (Vector3?, number, number)
	if RegionInstance:IsA('BasePart') then
		local HalfX, HalfY, HalfZ = SpatialCaster.GetPartWorldHalfExtents(RegionInstance.CFrame, RegionInstance.Size);

		return RegionInstance.Position, math.max(HalfX, HalfZ), (HalfY * 2.0);
	end

	if RegionInstance:IsA('Model') then
		---> Prefer the visible circle geometry inside Proximity Aura so entry matches the ring on screen.
		for _: number, PreferredName: string in { 'Outermost Ring', 'Outtermost Ring', 'Ground', 'Aura' } do
			local RingPart = RegionInstance:FindFirstChild(PreferredName);

			if RingPart and RingPart:IsA('BasePart') then
				local HalfX, HalfY, HalfZ = SpatialCaster.GetPartWorldHalfExtents(RingPart.CFrame, RingPart.Size);

				return RingPart.Position, math.max(HalfX, HalfZ), (HalfY * 2.0);
			end
		end

		local BoxCFrame, BoxSize = RegionInstance:GetBoundingBox();

		if (BoxSize.Magnitude > 0.01) then
			local HalfX, HalfY, HalfZ = SpatialCaster.GetPartWorldHalfExtents(BoxCFrame, BoxSize);

			return BoxCFrame.Position, math.max(HalfX, HalfZ), (HalfY * 2.0);
		end
	end

	return nil, 0.0, 0.0;
end

local function ComputeHorizontalProgress(RegionInstance: Instance, RootPosition: Vector3): (number)
	local RegionPosition, Radius, WorldHeight = GetRegionBounds(RegionInstance);

	if not RegionPosition or (Radius <= 0.01) then
		return 0.0;
	end

	local VerticalDelta: number = math.abs(RootPosition.Y - RegionPosition.Y);
	local HalfHeight: number = math.max(((WorldHeight * 0.5) + 8.0), 16.0);

	if (VerticalDelta > HalfHeight) then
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
		_InteractionRegions = { } :: { [Instance]: TrackedInteractionEntry },
		_ZoneRegions        = { } :: { [BasePart]: boolean },
		_InsideMap          = { } :: { [Instance]: boolean },
		_ActiveZone         = nil :: BasePart?,
		_Running            = false,
		_Destroyed          = false,
	};

	setmetatable(InstanceObject, ProximityController);

	return (InstanceObject :: any) :: ProximityControllerObject;
end

function ProximityController:_RegisterInteractionRegion(Candidate: Instance, Priority: number): ()
	if not Candidate:IsA('BasePart') and not Candidate:IsA('Model') then return end
	if not Candidate:IsDescendantOf(Workspace) then return end

	local Structure: Instance = ResolveStructure(Candidate);
	local Existing: TrackedInteractionEntry? = self._InteractionRegions[Structure];

	if Existing and (Existing.Priority > Priority) and Existing.Source.Parent then
		return;
	end

	self._InteractionRegions[Structure] = {
		Source    = Candidate,
		Structure = Structure,
		Priority  = Priority,
	};
end

function ProximityController:_UnregisterInteractionRegion(Candidate: Instance, AutoOpenThreshold: number): ()
	local WindowManagerReference = self._Configuration.WindowManager;

	for Structure: Instance, Entry in table.clone(self._InteractionRegions) do
		if (Entry.Source == Candidate) then
			self._InteractionRegions[Structure] = nil;

			---> Fall back to a lower-priority Interaction Region on the same Structure if one still exists.
			local FallbackRegion = Structure.Parent and Structure:FindFirstChild('Interaction Region') or nil;

			if FallbackRegion and (FallbackRegion ~= Candidate) and FallbackRegion:IsA('BasePart') then
				self:_RegisterInteractionRegion(FallbackRegion, 1);

				continue;
			end

			if self._InsideMap[Structure] then
				self._InsideMap[Structure] = nil;

				local WindowHandle = WindowManagerReference:GetWindow(ResolveWindowName(Candidate));

				if WindowHandle then
					WindowHandle:SetProximityProgress(0.0, AutoOpenThreshold);
				end
			end
		end
	end
end

function ProximityController:Start(): (ProximityControllerObject)
	if self._Destroyed or self._Running then
		return (self :: any) :: ProximityControllerObject;
	end

	self._Running = true;

	local Configuration: ProximityControllerConfiguration = self._Configuration;
	local WindowManagerReference = Configuration.WindowManager;
	local InteractionTag: string = Configuration.InteractionTag or 'Interaction Region';
	local ZoneTag: string = Configuration.ZoneTag or 'Region';
	local PollInterval: number = Configuration.PollInterval or 0.03;
	local ZonePollInterval: number = Configuration.ZonePollInterval or 0.2;
	local AutoOpenThreshold: number = Configuration.AutoOpenThreshold or 0.75;
	local CrossfadeDuration: number = Configuration.CrossfadeDuration or 2.5;
	local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
	local LastZonePollClock: number = 0.0;

	local OverlapParameters = OverlapParams.new();
	OverlapParameters.FilterType = Enum.RaycastFilterType.Include;

	local CachedRootPart: BasePart? = nil;

	---> 1) Observe instances explicitly tagged with InteractionTag (supports both BasePart and Model).
	local StopInteractionObserver = Observer.ObserveTag(InteractionTag, function(TaggedInstance: Instance): ((() -> ())?)
		if not TaggedInstance:IsA('BasePart') and not TaggedInstance:IsA('Model') then
			return nil;
		end

		local Priority: number = (TaggedInstance.Name == 'Proximity Aura') and 3 or 2;
		self:_RegisterInteractionRegion(TaggedInstance, Priority);

		return function(): ()
			self:_UnregisterInteractionRegion(TaggedInstance, AutoOpenThreshold);
		end;
	end, { Workspace });

	---> 2) Auto-discover Proximity Aura models (highest priority) and Interaction Region parts in Workspace.
	local function InspectWorldDescendant(Descendant: Instance): ()
		if (Descendant.Name == 'Proximity Aura') and (Descendant:IsA('Model') or Descendant:IsA('BasePart')) then
			self:_RegisterInteractionRegion(Descendant, 3);
		elseif (Descendant.Name == 'Interaction Region') and Descendant:IsA('BasePart') then
			self:_RegisterInteractionRegion(Descendant, 1);
		elseif (Descendant.Name == 'Region') and Descendant:IsA('BasePart') then
			local MapFolder = Workspace:FindFirstChild('Map');
			if MapFolder and Descendant:IsDescendantOf(MapFolder) then
				self._ZoneRegions[Descendant] = true;
			end
		end
	end

	for _: number, Descendant in Workspace:GetDescendants() do
		InspectWorldDescendant(Descendant);
	end

	local DescendantAddedConnection = Workspace.DescendantAdded:Connect(InspectWorldDescendant);
	local DescendantRemovingConnection = Workspace.DescendantRemoving:Connect(function(Removed: Instance): ()
		if (Removed.Name == 'Proximity Aura') or (Removed.Name == 'Interaction Region') then
			self:_UnregisterInteractionRegion(Removed, AutoOpenThreshold);
		elseif Removed:IsA('BasePart') and self._ZoneRegions[Removed] then
			self._ZoneRegions[Removed] = nil;

			if (self._ActiveZone == Removed) then
				self._ActiveZone = nil;
			end
		end
	end);

	local StopZoneObserver = Observer.ObserveTag(ZoneTag, function(TaggedInstance: Instance): ((() -> ())?)
		if not TaggedInstance:IsA('BasePart')
			or TaggedInstance:HasTag(InteractionTag)
			or (TaggedInstance.Name == 'Interaction Region')
		then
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
	self._Janitor:Add(DescendantAddedConnection, 'Disconnect', 'AuraDescendantAdded');
	self._Janitor:Add(DescendantRemovingConnection, 'Disconnect', 'AuraDescendantRemoving');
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

			---> Continuous distance-based proximity peek + auto-open for structures.
			for Structure: Instance, Entry: TrackedInteractionEntry in self._InteractionRegions do
				local RegionInstance: Instance = Entry.Source;

				if not RegionInstance.Parent then continue end

				local Progress: number = ComputeHorizontalProgress(RegionInstance, RootPosition);
				local IsInside: boolean = (Progress > 0.0);
				local WasInside: boolean = (self._InsideMap[Structure] == true);
				local WindowName: string = ResolveWindowName(RegionInstance);
				local WindowHandle = WindowManagerReference:GetWindow(WindowName);

				if IsInside then
					self._InsideMap[Structure] = true;

					if WindowHandle then
						WindowHandle:SetProximityProgress(Progress, AutoOpenThreshold);
					elseif not WasInside then
						if Configuration.OnMissingWindowFound then
							Configuration.OnMissingWindowFound(WindowName, RegionInstance);
						else
							WindowManagerReference:Notify('Coming Soon...', `{WindowName} is not available yet.`);
						end
					end
				elseif WasInside then
					self._InsideMap[Structure] = false;

					if WindowHandle then
						WindowHandle:SetProximityProgress(0.0, AutoOpenThreshold);
					end
				end
			end

			---> Zone music & location banner transitions (throttled independently from smooth UI proximity peek).
			local NowClock: number = os.clock();

			if ((NowClock - LastZonePollClock) < ZonePollInterval) then
				return;
			end

			LastZonePollClock = NowClock;

			for ZonePart: BasePart in self._ZoneRegions do
				if not ZonePart.Parent then continue end

				local IsInsideZone: boolean = (#Workspace:GetPartsInPart(ZonePart, OverlapParameters) > 0);

				if IsInsideZone and (self._ActiveZone ~= ZonePart) then
					self._ActiveZone = ZonePart;

					local TargetSong: (string | Sound)? = nil;

					if Configuration.SongResolver then
						TargetSong = Configuration.SongResolver(ZonePart);
					elseif Configuration.Songs then
						local SongKey = ZonePart:GetAttribute('Song');

						if (SongKey ~= nil) then
							TargetSong = Configuration.Songs[tostring(SongKey)];
						end
					end

					if TargetSong then
						SoundManager.PlayMusic(TargetSong, CrossfadeDuration, nil);
					elseif Configuration.SongResolver or Configuration.Songs then
						SoundManager.StopMusic(CrossfadeDuration);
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

	return (self :: any) :: ProximityControllerObject;
end

function ProximityController:Stop(): (ProximityControllerObject)
	if not self._Running then
		return (self :: any) :: ProximityControllerObject;
	end

	self._Running = false;
	self._Janitor:Cleanup();
	table.clear(self._InteractionRegions);
	table.clear(self._ZoneRegions);
	table.clear(self._InsideMap);
	self._ActiveZone = nil;

	return (self :: any) :: ProximityControllerObject;
end

function ProximityController:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:Stop();
	self._Janitor:Destroy();
end



return ProximityController;