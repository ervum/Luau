--!strict

---> Unified spatial query, raycast, cursor/screen-point cast, AoE character detection, and Pulse-driven melee swept-hitbox engine.

local SpatialCaster = { };

local SweepHitboxClass = { };
SweepHitboxClass.__index = SweepHitboxClass;



export type SpatialFilterOptions = {
	FilterInstances:   { Instance }?,
	FilterType:        Enum.RaycastFilterType?,
	IgnoreWater:       boolean?,
	RespectCanCollide: boolean?,
	CollisionGroup:    string?,
	MaximumParts:      number?,
};

export type SweepHitboxConfiguration = {
	Radius:         number?,
	BoxSize:        Vector3?,
	FilterOptions:  SpatialFilterOptions?,
	SignalType:     string?,
	CharactersOnly: boolean?,
};

export type SweepHitboxObject = {
	Hit:     any,
	Start:   ((self: SweepHitboxObject) -> ()),
	Stop:    ((self: SweepHitboxObject) -> ()),
	Destroy: ((self: SweepHitboxObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Signal = Library.Module.Signal;
local Janitor = Library.Module.Janitor;
local Pulse = Library.Module.Pulse;
local Ensurer = Library.Module.Ensurer;

local Players = Services.Players;
local UserInputService = Services.UserInputService;
local Workspace = Services.Workspace;

local DefaultDistance: number = 1000.0;



local function BuildRaycastParameters(Options: SpatialFilterOptions?, ExcludeLocalCharacter: boolean?): (RaycastParams)
	local Parameters = RaycastParams.new();

	if Options then
		if Options.FilterInstances then
			Parameters.FilterDescendantsInstances = Options.FilterInstances;
		end

		if Options.FilterType then
			Parameters.FilterType = Options.FilterType;
		end

		if (Options.IgnoreWater ~= nil) then
			Parameters.IgnoreWater = Options.IgnoreWater;
		end

		if (Options.RespectCanCollide ~= nil) then
			Parameters.RespectCanCollide = Options.RespectCanCollide;
		end

		if Options.CollisionGroup then
			Parameters.CollisionGroup = Options.CollisionGroup;
		end
	end

	if ExcludeLocalCharacter and (not Options or not Options.FilterInstances) then
		local LocalPlayer = Players.LocalPlayer;

		if LocalPlayer and LocalPlayer.Character then
			Parameters.FilterDescendantsInstances = { LocalPlayer.Character };
			Parameters.FilterType = Enum.RaycastFilterType.Exclude;
		end
	end

	return Parameters;
end

local function BuildOverlapParameters(Options: SpatialFilterOptions?): (OverlapParams)
	local Parameters = OverlapParams.new();

	if not Options then
		return Parameters;
	end

	if Options.FilterInstances then
		Parameters.FilterDescendantsInstances = Options.FilterInstances;
	end

	if Options.FilterType then
		Parameters.FilterType = Options.FilterType;
	end

	if (Options.RespectCanCollide ~= nil) then
		Parameters.RespectCanCollide = Options.RespectCanCollide;
	end

	if Options.CollisionGroup then
		Parameters.CollisionGroup = Options.CollisionGroup;
	end

	if Options.MaximumParts then
		Parameters.MaxParts = Options.MaximumParts;
	end

	return Parameters;
end

local function ResolveAnchorCFrame(Anchor: Instance): (CFrame)
	if Anchor:IsA('Attachment') then
		return Anchor.WorldCFrame;
	end

	return (Anchor :: BasePart).CFrame;
end

local function FindAliveCharacter(TargetPart: BasePart): (Model?)
	local CandidateModel = TargetPart:FindFirstAncestorOfClass('Model');

	if CandidateModel then
		local Humanoid = CandidateModel:FindFirstChildOfClass('Humanoid');

		if Humanoid and (Humanoid.Health > 0.0) then
			return CandidateModel;
		end
	end

	return nil;
end



function SweepHitboxClass:Start(): ()
	if self._Destroyed or self._Running then return end

	self._Running = true;
	table.clear(self._AlreadyHit);

	local PreviousFrame: CFrame = ResolveAnchorCFrame(self._Anchor);
	local RaycastParameters = BuildRaycastParameters(self._Configuration.FilterOptions, false);
	local OverlapParameters = BuildOverlapParameters(self._Configuration.FilterOptions);

	local function ProcessPart(HitPart: BasePart, HitPosition: Vector3): ()
		if self._Configuration.CharactersOnly then
			local Character = FindAliveCharacter(HitPart);

			if Character and not self._AlreadyHit[Character] then
				self._AlreadyHit[Character] = true;
				self.Hit:Fire(Character, HitPart, HitPosition);
			end
		elseif not self._AlreadyHit[HitPart] then
			self._AlreadyHit[HitPart] = true;
			self.Hit:Fire(HitPart, HitPart, HitPosition);
		end
	end

	local Handle = Pulse.Start({
		Method = function(): ()
			if not self._Anchor.Parent then
				self:Stop();

				return;
			end

			local CurrentFrame: CFrame = ResolveAnchorCFrame(self._Anchor);
			local Displacement: Vector3 = (CurrentFrame.Position - PreviousFrame.Position);

			if (Displacement.Magnitude > 0.001) then
				local CastResult: RaycastResult?;

				if self._Configuration.BoxSize then
					CastResult = Workspace:Blockcast(PreviousFrame, self._Configuration.BoxSize, Displacement, RaycastParameters);
				else
					CastResult = Workspace:Spherecast(PreviousFrame.Position, (self._Configuration.Radius or 1.5), Displacement, RaycastParameters);
				end

				if CastResult and CastResult.Instance:IsA('BasePart') then
					ProcessPart(CastResult.Instance, CastResult.Position);
				end
			else
				local OverlappingParts: { BasePart };

				if self._Configuration.BoxSize then
					OverlappingParts = Workspace:GetPartBoundsInBox(CurrentFrame, self._Configuration.BoxSize, OverlapParameters);
				else
					OverlappingParts = Workspace:GetPartBoundsInRadius(CurrentFrame.Position, (self._Configuration.Radius or 1.5), OverlapParameters);
				end

				for _: number, Part in OverlappingParts do
					ProcessPart(Part, CurrentFrame.Position);
				end
			end

			PreviousFrame = CurrentFrame;
		end,
		Await      = 0.0,
		SignalType = self._Configuration.SignalType or 'Heartbeat',
	});

	self._Janitor:Add(Handle, 'Stop', 'SweepPulse');
end

function SweepHitboxClass:Stop(): ()
	if not self._Running then return end

	self._Running = false;
	self._Janitor:Remove('SweepPulse');
	table.clear(self._AlreadyHit);
end

function SweepHitboxClass:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:Stop();
	self._Janitor:Destroy();
end

function SpatialCaster.CastRay(
	Origin:    Vector3,
	Direction: Vector3,
	Options:   SpatialFilterOptions?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ Origin, 'Vector3' },
		{ Direction, 'Vector3' },
		{ Options, 'table?' },
	});

	local Result = Workspace:Raycast(Origin, Direction, BuildRaycastParameters(Options, false));

	return (Result ~= nil), Result;
end

function SpatialCaster.FromScreenPoint(
	ScreenX:        number,
	ScreenY:        number,
	Distance:       number?,
	Options:        SpatialFilterOptions?,
	CameraOverride: Camera?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ ScreenX, 'number' },
		{ ScreenY, 'number' },
		{ Distance, 'number?' },
		{ Options, 'table?' },
		{ CameraOverride, 'Camera?', 'IsA' },
	});

	local ActiveCamera = CameraOverride or Workspace.CurrentCamera;

	if not ActiveCamera then
		return false, nil;
	end

	local CastDistance: number = Distance or DefaultDistance;
	local ScreenRay: Ray = ActiveCamera:ViewportPointToRay(ScreenX, ScreenY);
	local Result = Workspace:Raycast(ScreenRay.Origin, (ScreenRay.Direction * CastDistance), BuildRaycastParameters(Options, true));

	return (Result ~= nil), Result;
end

function SpatialCaster.CastMouse(
	Distance:       number?,
	Options:        SpatialFilterOptions?,
	CameraOverride: Camera?
): (boolean, RaycastResult?)
	local MouseLocation: Vector2 = UserInputService:GetMouseLocation();

	return SpatialCaster.FromScreenPoint(MouseLocation.X, MouseLocation.Y, Distance, Options, CameraOverride);
end

function SpatialCaster.Blockcast(
	OriginCFrame: CFrame,
	Size:         Vector3,
	Direction:    Vector3,
	Options:      SpatialFilterOptions?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ OriginCFrame, 'CFrame' },
		{ Size, 'Vector3' },
		{ Direction, 'Vector3' },
		{ Options, 'table?' },
	});

	local Result = Workspace:Blockcast(OriginCFrame, Size, Direction, BuildRaycastParameters(Options, false));

	return (Result ~= nil), Result;
end

function SpatialCaster.Spherecast(
	Origin:    Vector3,
	Radius:    number,
	Direction: Vector3,
	Options:   SpatialFilterOptions?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ Origin, 'Vector3' },
		{ Radius, 'number' },
		{ Direction, 'Vector3' },
		{ Options, 'table?' },
	});

	local Result = Workspace:Spherecast(Origin, Radius, Direction, BuildRaycastParameters(Options, false));

	return (Result ~= nil), Result;
end

function SpatialCaster.Shapecast(
	ShapePart: BasePart,
	Direction: Vector3,
	Options:   SpatialFilterOptions?
): (boolean, RaycastResult?)
	Ensurer.Rules({
		{ ShapePart, 'BasePart', 'IsA' },
		{ Direction, 'Vector3' },
		{ Options, 'table?' },
	});

	local Result = Workspace:Shapecast(ShapePart, Direction, BuildRaycastParameters(Options, false));

	return (Result ~= nil), Result;
end

function SpatialCaster.GetPartsInBox(
	BoxCFrame: CFrame,
	Size:      Vector3,
	Options:   SpatialFilterOptions?
): ({ BasePart })
	Ensurer.Rules({
		{ BoxCFrame, 'CFrame' },
		{ Size, 'Vector3' },
		{ Options, 'table?' },
	});

	return Workspace:GetPartBoundsInBox(BoxCFrame, Size, BuildOverlapParameters(Options));
end

function SpatialCaster.GetPartsInRadius(
	Center:  Vector3,
	Radius:  number,
	Options: SpatialFilterOptions?
): ({ BasePart })
	Ensurer.Rules({
		{ Center, 'Vector3' },
		{ Radius, 'number' },
		{ Options, 'table?' },
	});

	return Workspace:GetPartBoundsInRadius(Center, Radius, BuildOverlapParameters(Options));
end

function SpatialCaster.GetCharactersInRadius(
	Center:  Vector3,
	Radius:  number,
	Options: SpatialFilterOptions?
): ({ Model })
	local Parts = SpatialCaster.GetPartsInRadius(Center, Radius, Options);
	local Seen: { [Model]: boolean } = { };
	local Characters: { Model } = { };

	for _: number, Part in Parts do
		local Character = FindAliveCharacter(Part);

		if Character and not Seen[Character] then
			Seen[Character] = true;
			table.insert(Characters, Character);
		end
	end

	return Characters;
end

function SpatialCaster.CreateSweepHitbox(
	Anchor:        (BasePart | Attachment),
	Configuration: SweepHitboxConfiguration?
): (SweepHitboxObject)
	Ensurer.Assert(
		(typeof(Anchor) == 'Instance') and (Anchor:IsA('BasePart') or Anchor:IsA('Attachment')),
		'CreateSweepHitbox expects a BasePart or Attachment anchor.'
	);

	local LifecycleJanitor = Janitor.New();
	local HitSignal = Signal.New();

	LifecycleJanitor:Add(HitSignal, 'Destroy');
	LifecycleJanitor:LinkToInstance(Anchor, true);

	local InstanceObject = {
		Hit            = HitSignal,
		_Anchor        = Anchor,
		_Configuration = Configuration or { },
		_AlreadyHit    = { },
		_Janitor       = LifecycleJanitor,
		_Running       = false,
		_Destroyed     = false,
	};

	setmetatable(InstanceObject, SweepHitboxClass);

	return (InstanceObject :: any) :: SweepHitboxObject;
end



return SpatialCaster;