--!strict

---> Constructor.Controller for client-side ambient world visuals: River/Moved tweens, IdleAnimated NPC animations, and optional WindLines trails.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Services = Library.Module.Services;
local Registry = Library.Module.Registry;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local Stocker = Library.Module.Stocker;
local TweenManager = Library.Module.TweenManager;
local Mathematics = Library.Module.Mathematics;

type WindLineEntry = {
	AttachmentZero: Attachment,
	AttachmentOne:  Attachment,
	Trail:          Trail,
	Lifetime:       number,
	Position:       Vector3,
	Direction:      Vector3,
	Speed:          number,
	StartClock:     number,
	Seed:           number,
};

local Workspace = Services.Workspace;

local EnableWindLines: boolean = false; ---> Flip to true to enable ambient wind trails.
local ActiveWindLineCount: number = 0;
local WindVerticalOffset: Vector3 = Vector3.new(0.0, 0.1, 0.0);
local WindWidthSequence: NumberSequence = NumberSequence.new({
	NumberSequenceKeypoint.new(0.0, 0.3),
	NumberSequenceKeypoint.new(0.2, 1.0),
	NumberSequenceKeypoint.new(0.8, 1.0),
	NumberSequenceKeypoint.new(1.0, 0.3),
});
local WindTransparencySequence: NumberSequence = NumberSequence.new(0.7);



local function AnimateRiver(ControllerScope: any, WaterPart: BasePart): (() -> ())
	local RiverScope = ControllerScope:CreateChild();
	local ActiveHandle: any = nil;
	local LoopDuration: number = tonumber(WaterPart:GetAttribute('LoopTime')) or 5.0;
	local OriginPosition: Vector3 = WaterPart.Position;
	local DestinationPosition: Vector3 = (OriginPosition + Vector3.new(0.0, 0.0, 18.0));

	RiverScope:Delay(Mathematics.Raw.RandomFloat(0.0, 1.0), function(): ()
		if not WaterPart.Parent then return end

		ActiveHandle = TweenManager.Create(
			WaterPart,
			{ Position = DestinationPosition },
			LoopDuration,
			Enum.EasingStyle.Linear,
			Enum.EasingDirection.Out,
			-1,
			false
		):Play();
	end);

	return function(): ()
		RiverScope:Destroy();

		if ActiveHandle then
			ActiveHandle:Destroy();
			ActiveHandle = nil;
		end

		if WaterPart.Parent then
			WaterPart.Position = OriginPosition;
		end
	end;
end

local function AnimateFloatingObject(ControllerScope: any, TargetPart: BasePart): (() -> ())
	local ObjectScope = ControllerScope:CreateChild();
	local ActiveHandle: any = nil;
	local MaximumDisplacement: number = tonumber(TargetPart:GetAttribute('MaxDisplacement')) or 1.0;
	local Duration: number = tonumber(TargetPart:GetAttribute('Duration')) or 5.0;
	local OriginCFrame: CFrame = TargetPart.CFrame;

	local function RunCycle(): ()
		if ObjectScope.Destroyed or not TargetPart.Parent then return end

		local OffsetVector: Vector3 = Vector3.new(
			Mathematics.Raw.RandomFloat(-MaximumDisplacement, MaximumDisplacement),
			Mathematics.Raw.RandomFloat(-MaximumDisplacement, MaximumDisplacement),
			Mathematics.Raw.RandomFloat(-MaximumDisplacement, MaximumDisplacement)
		);

		ActiveHandle = TweenManager.Create(
			TargetPart,
			{ CFrame = (OriginCFrame + OffsetVector) },
			Duration,
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.Out
		);

		ObjectScope:Track(ActiveHandle:PlayAsynchronously())
			:Then(function(): (any)
				if ObjectScope.Destroyed or not TargetPart.Parent then return nil end

				ActiveHandle = TweenManager.Create(
					TargetPart,
					{ CFrame = OriginCFrame },
					Duration,
					Enum.EasingStyle.Quad,
					Enum.EasingDirection.InOut
				);

				return ObjectScope:Track(ActiveHandle:PlayAsynchronously());
			end)
			:Then(function(): ()
				if ObjectScope.Destroyed or not TargetPart.Parent then return end

				ObjectScope:Delay(0.5, RunCycle);
			end);
	end

	ObjectScope:Delay((Mathematics.Raw.RandomFloat(0.0, 1.0) + 0.5), RunCycle);

	return function(): ()
		ObjectScope:Destroy();

		if ActiveHandle then
			ActiveHandle:Destroy();
			ActiveHandle = nil;
		end

		if TargetPart.Parent then
			TargetPart.CFrame = OriginCFrame;
		end
	end;
end

local function PlayIdleAnimation(TargetInstance: Instance): ((() -> ())?)
	local Humanoid: Humanoid? = TargetInstance:IsA('Humanoid')
		and TargetInstance
		or TargetInstance:FindFirstChildOfClass('Humanoid');

	if not Humanoid then
		return nil;
	end

	local Animator = Humanoid:FindFirstChildOfClass('Animator');
	local IdleAnimation = Humanoid:FindFirstChild('Idle');

	if not Animator or not IdleAnimation or not IdleAnimation:IsA('Animation') then
		return nil;
	end

	local Track: AnimationTrack = Animator:LoadAnimation(IdleAnimation);
	Track.Looped = true;
	Track:Play();

	return function(): ()
		if Track.IsPlaying then
			Track:Stop();
		end

		Track:Destroy();
	end;
end

local function StartWindLines(): (() -> ())
	local Terrain = Workspace:FindFirstChildOfClass('Terrain');

	if not Terrain then
		return function(): () end;
	end

	local Queue: { WindLineEntry } = { };
	local LastSpawnClock: number = os.clock();

	local function DestroyEntry(Entry: WindLineEntry): ()
		Entry.AttachmentZero:Destroy();
		Entry.AttachmentOne:Destroy();
		Entry.Trail:Destroy();
	end

	local function SpawnWindLine(Direction: Vector3, Speed: number, BaseLifetime: number): ()
		local ActiveCamera = Workspace.CurrentCamera;

		if not ActiveCamera or (Speed <= 0.0) then return end

		local UnitDirection: Vector3 = (Direction.Magnitude > 0.001) and Direction.Unit or Vector3.xAxis;
		local SpawnCFrame: CFrame = ActiveCamera.CFrame
			* CFrame.Angles(
				math.rad(Mathematics.Raw.RandomFloat(-30.0, 70.0)),
				math.rad(Mathematics.Raw.RandomFloat(-80.0, 80.0)),
				0.0
			)
			* CFrame.new(0.0, 0.0, -Mathematics.Raw.RandomFloat(20.0, 60.0));
		local OriginPosition: Vector3 = SpawnCFrame.Position;

		local AttachmentOne = Stocker.Raw.Build(Stocker('Attachment', {
			Name          = 'WindAttachmentOne',
			WorldPosition = (OriginPosition + WindVerticalOffset),
		}), Terrain) :: Attachment;

		local AttachmentZero, References = Stocker.Raw.Build(Stocker('Attachment', {
			Name          = 'WindAttachmentZero',
			WorldPosition = OriginPosition,
		}, {
			WindTrail = Stocker('Trail', {
				Reference    = 'Trail',
				WidthScale   = WindWidthSequence,
				Transparency = WindTransparencySequence,
				FaceCamera   = true,
			}),
		}), Terrain);

		local Trail = References.Trail :: Trail;
		Trail.Attachment0 = AttachmentZero :: Attachment;
		Trail.Attachment1 = AttachmentOne;

		table.insert(Queue, {
			AttachmentZero = AttachmentZero :: Attachment,
			AttachmentOne  = AttachmentOne,
			Trail          = Trail,
			Lifetime       = math.max(0.2, (BaseLifetime + Mathematics.Raw.RandomFloat(-1.0, 1.0))),
			Position       = OriginPosition,
			Direction      = UnitDirection,
			Speed          = math.max(0.5, (Speed + Mathematics.Raw.RandomFloat(-1.0, 1.0))),
			StartClock     = os.clock(),
			Seed           = Mathematics.Raw.RandomFloat(0.1, 100.0),
		});
		ActiveWindLineCount = #Queue;
	end

	local WindHandle = Pulse.Raw.Start({
		Method = function(): ()
			local Clock: number = os.clock();
			local SpawnRate: number = math.max(0.1, tonumber(Workspace:GetAttribute('WindSpawnRate')) or 7.0);
			local BaseLifetime: number = tonumber(Workspace:GetAttribute('WindLifetime')) or 1.5;
			local BaseSpeed: number = tonumber(Workspace:GetAttribute('WindSpeed')) or 6.0;
			local RawDirection: any = Workspace:GetAttribute('WindDirection');
			local Direction: Vector3 = (typeof(RawDirection) == 'Vector3' and RawDirection.Magnitude > 0.001)
				and RawDirection
				or ((Workspace.GlobalWind.Magnitude > 0.001) and Workspace.GlobalWind or Vector3.xAxis);

			if ((Clock - LastSpawnClock) >= (1.0 / SpawnRate)) then
				SpawnWindLine(Direction, BaseSpeed, BaseLifetime);
				LastSpawnClock = Clock;
			end

			---> Reverse iteration prevents skipping entries after swap-remove.
			for Index: number = #Queue, 1, -1 do
				local Entry = Queue[Index];
				local AliveTime: number = (Clock - Entry.StartClock);

				if (AliveTime >= Entry.Lifetime) then
					DestroyEntry(Entry);

					local LastIndex: number = #Queue;
					Queue[Index] = Queue[LastIndex];
					Queue[LastIndex] = nil;
					ActiveWindLineCount = #Queue;

					continue;
				end

				Entry.Trail.MaxLength = (20.0 * (1.0 - (AliveTime / Entry.Lifetime)));

				local SeededClock: number = ((Clock + Entry.Seed) * (Entry.Speed * 0.2));
				local TravelFrame: CFrame = CFrame.lookAt(Entry.Position, (Entry.Position + Entry.Direction))
					* CFrame.new(0.0, 0.0, -(Entry.Speed * AliveTime));
				local WaveOffset: Vector3 = Vector3.new(
					(math.sin(SeededClock) * 0.5),
					(math.sin(SeededClock) * 0.8),
					(math.sin(SeededClock) * 0.5)
				);

				local NextPosition: Vector3 = (TravelFrame.Position + WaveOffset);
				Entry.AttachmentZero.WorldPosition = NextPosition;
				Entry.AttachmentOne.WorldPosition = (NextPosition + WindVerticalOffset);
			end
		end,
		Await      = 0.0,
		SignalType = 'Heartbeat',
	});

	return function(): ()
		WindHandle:Stop();

		for _: number, Entry in Queue do
			DestroyEntry(Entry);
		end

		table.clear(Queue);
		ActiveWindLineCount = 0;
	end;
end



local WorldVisualController = Constructor.Controller({
	Name     = 'WorldVisualController',
	Priority = 15,

	ComputedProperties = {
		WindLinesEnabled = function(_self: any): (boolean)
			return EnableWindLines;
		end,
		ActiveWindLines = function(_self: any): (number)
			return ActiveWindLineCount;
		end,
	},

	Start = function(self: any): ()
		local ControllerScope = self._Scope;

		self._Janitor:Add(Observer.ObserveTag('River', function(TaggedInstance: Instance): ((() -> ())?)
			if not TaggedInstance:IsA('BasePart') then
				return nil;
			end

			return AnimateRiver(ControllerScope, TaggedInstance);
		end), true);

		self._Janitor:Add(Observer.ObserveTag('Moved', function(TaggedInstance: Instance): ((() -> ())?)
			if not TaggedInstance:IsA('BasePart') then
				return nil;
			end

			return AnimateFloatingObject(ControllerScope, TaggedInstance);
		end), true);

		self._Janitor:Add(Observer.ObserveTag('IdleAnimated', PlayIdleAnimation), true);

		if EnableWindLines then
			self._Janitor:Add(StartWindLines(), true);
		end
	end,
});

Registry.Register('WorldVisualController', {
	Query = function(): ({ WindLinesEnabled: boolean, ActiveWindLines: number })
		return {
			WindLinesEnabled = EnableWindLines,
			ActiveWindLines  = ActiveWindLineCount,
		};
	end,
	Properties = {
		Count = function(): (number)
			return ActiveWindLineCount;
		end,
	},
});



return WorldVisualController;