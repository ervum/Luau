--!strict

---> Constructor.Controller for enemy click/tap targeting using InputManager, SpatialCaster.CastMouse, Observer-cached targets, and leak-free Janitor visuals.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Registry = Library.Module.Registry;
local InputManager = Library.Module.InputManager;
local SpatialCaster = Library.Module.SpatialCaster;
local Observer = Library.Module.Observer;
local TweenManager = Library.Module.TweenManager;
local Logger = Library.Module.Logger;

local MaximumSelectDistance: number = 500.0;

local TrackedEnemies: { Instance } = { };
local ActiveSelectionJanitor: any = nil;
local ActiveSelectionScope: any = nil;
local ActiveSelectionRing: BasePart? = nil;
local SelectedEnemyInstance: Instance? = nil;



local function ResolveTargetPart(Candidate: Instance): (BasePart?)
	if Candidate:IsA('BasePart') then
		return Candidate;
	elseif Candidate:IsA('Model') then
		return Candidate.PrimaryPart or Candidate:FindFirstChildWhichIsA('BasePart', true);
	end

	return nil;
end

local function ClearActiveSelection(): ()
	if ActiveSelectionScope then
		ActiveSelectionScope:CancelAll();
	end

	if ActiveSelectionJanitor then
		ActiveSelectionJanitor:Cleanup();
	end

	ActiveSelectionRing = nil;
	SelectedEnemyInstance = nil;
end

local function SelectEnemy(EnemyInstance: Instance): ()
	local TargetPart = ResolveTargetPart(EnemyInstance);

	if not TargetPart or not ActiveSelectionJanitor or not ActiveSelectionScope then return end

	local SelectionTemplate = Library.Instance('Selection Aura', nil, nil);
	local StatusTemplate = Library.Instance('Status', nil, nil);

	if not SelectionTemplate or not SelectionTemplate:IsA('Model') then
		Logger.Warn('Selection Aura model template was not found.', 'TargetSelectionController');

		return;
	end

	if not StatusTemplate or not StatusTemplate:IsA('BillboardGui') then
		Logger.Warn('Status BillboardGui template was not found.', 'TargetSelectionController');

		return;
	end

	local PreviousOrientation: Vector3? = (ActiveSelectionRing and ActiveSelectionRing.Parent)
		and ActiveSelectionRing.Orientation
		or nil;

	ClearActiveSelection();
	SelectedEnemyInstance = EnemyInstance;

	local NewSelection = SelectionTemplate:Clone();
	local NewStatus = StatusTemplate:Clone();
	local SelectionRing = NewSelection:FindFirstChild('Selection');

	if PreviousOrientation and SelectionRing and SelectionRing:IsA('BasePart') then
		SelectionRing.Orientation = PreviousOrientation;
	end

	NewSelection:PivotTo(CFrame.new(TargetPart.Position));
	NewSelection.Parent = EnemyInstance;

	NewStatus.Adornee = TargetPart;
	NewStatus.Parent = EnemyInstance;

	ActiveSelectionJanitor:Add(NewSelection, 'Destroy');
	ActiveSelectionJanitor:Add(NewStatus, 'Destroy');
	ActiveSelectionJanitor:Add(EnemyInstance.Destroying:Once(ClearActiveSelection), 'Disconnect');

	local StatusHandle = TweenManager.Create(
		NewStatus,
		{ Size = UDim2.new(15.0, 0.0, 3.0, 0.0) },
		2.0,
		Enum.EasingStyle.Quint,
		Enum.EasingDirection.InOut
	):Play();
	ActiveSelectionJanitor:Add(StatusHandle, 'Destroy');

	for _: number, AuraChild in NewSelection:GetChildren() do
		local TargetSize: any = AuraChild:GetAttribute('Size');

		if (typeof(TargetSize) == 'Vector3') and AuraChild:IsA('BasePart') then
			local AuraHandle = TweenManager.Create(
				AuraChild,
				{ Size = TargetSize },
				2.0,
				Enum.EasingStyle.Quint,
				Enum.EasingDirection.InOut
			):Play();
			ActiveSelectionJanitor:Add(AuraHandle, 'Destroy');
		end
	end

	if SelectionRing and SelectionRing:IsA('BasePart') then
		ActiveSelectionRing = SelectionRing;

		ActiveSelectionScope:Delay(5.0, function(): ()
			if not SelectionRing.Parent or not ActiveSelectionJanitor then return end

			local BaseOrientation: Vector3 = SelectionRing.Orientation;
			local EndOrientation: Vector3 = Vector3.new(BaseOrientation.X, (BaseOrientation.Y + 360.0), BaseOrientation.Z);

			local SpinHandle = TweenManager.Create(
				SelectionRing,
				{ Orientation = EndOrientation },
				2.0,
				Enum.EasingStyle.Quint,
				Enum.EasingDirection.InOut,
				-1,
				true
			):Play();
			ActiveSelectionJanitor:Add(SpinHandle, 'Destroy');
		end);
	end
end



local TargetSelectionController = Constructor.Controller({
	Name     = 'TargetSelectionController',
	Priority = 40,

	ComputedProperties = {
		TrackedEnemyCount = function(_self: any): (number)
			return #TrackedEnemies;
		end,
		HasSelection = function(_self: any): (boolean)
			return (SelectedEnemyInstance ~= nil);
		end,
		SelectedEnemy = function(_self: any): (Instance?)
			return SelectedEnemyInstance;
		end,
	},

	Initialize = function(self: any): ()
		ActiveSelectionJanitor = self._Janitor:CreateChild('Selection');
		ActiveSelectionScope = self._Scope:CreateChild();
	end,

	Start = function(self: any): ()
		self._Janitor:Add(Observer.ObserveTag('Enemy', function(EnemyInstance: Instance): (() -> ())
			table.insert(TrackedEnemies, EnemyInstance);

			return function(): ()
				local FoundIndex: number? = table.find(TrackedEnemies, EnemyInstance);

				if FoundIndex then
					table.remove(TrackedEnemies, FoundIndex);
				end
			end;
		end), true);

		local SelectAction = InputManager.BindAction('SelectEnemy', {
			Inputs = {
				Enum.UserInputType.MouseButton1,
				Enum.UserInputType.Touch,
			},
		});

		self._Janitor:Add(SelectAction, 'Destroy');

		self._Janitor:Add(SelectAction.Began:Connect(function(): ()
			if (#TrackedEnemies == 0) then return end

			local DidHit: boolean, CastResult: RaycastResult? = SpatialCaster.CastMouse(MaximumSelectDistance, {
				FilterInstances = TrackedEnemies,
				FilterType      = Enum.RaycastFilterType.Include,
				CollisionGroup  = 'Enemies',
			}, nil);

			if not DidHit or not CastResult then return end

			local HitInstance: Instance = CastResult.Instance;

			for _: number, TrackedEnemy in TrackedEnemies do
				if (HitInstance == TrackedEnemy) or HitInstance:IsDescendantOf(TrackedEnemy) then
					SelectEnemy(TrackedEnemy);

					break;
				end
			end
		end), 'Disconnect');
	end,

	Shutdown = function(_self: any): ()
		table.clear(TrackedEnemies);
		ActiveSelectionRing = nil;
		SelectedEnemyInstance = nil;
		ActiveSelectionJanitor = nil;
		ActiveSelectionScope = nil;
	end,
});

Registry.Register('TargetSelectionController', {
	Query = function(): ({ TrackedEnemyCount: number, HasSelection: boolean, SelectedEnemyName: string? })
		return {
			TrackedEnemyCount = #TrackedEnemies,
			HasSelection      = (SelectedEnemyInstance ~= nil),
			SelectedEnemyName = SelectedEnemyInstance and SelectedEnemyInstance.Name or nil,
		};
	end,
	Properties = {
		Count = function(): (number)
			return #TrackedEnemies;
		end,
		HasSelection = function(): (boolean)
			return (SelectedEnemyInstance ~= nil);
		end,
	},
});



return TargetSelectionController;
