--!strict

---> Client-side ambient world visuals: River/Moved tweens, IdleAnimated NPC animations, and optional WindLines trails.

local WorldVisualController = {
	Name     = 'WorldVisualController',
	Priority = 15,
};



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



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local Cacher = Library.Module.Cacher;
local Mathematics = Library.Module.Mathematics;
local Janitor = Library.Module.Janitor;

local TweenService = Services.TweenService;
local Workspace = Services.Workspace;

local EnableWindLines: boolean = false; ---> Matches disabled Wind_ LocalScript; flip to true to enable ambient wind trails.
local WindVerticalOffset: Vector3 = Vector3.new(0.0, 0.1, 0.0);
local WindWidthSequence: NumberSequence = NumberSequence.new({
	NumberSequenceKeypoint.new(0.0, 0.3),
	NumberSequenceKeypoint.new(0.2, 1.0),
	NumberSequenceKeypoint.new(0.8, 1.0),
	NumberSequenceKeypoint.new(1.0, 0.3),
});
local WindTransparencySequence: NumberSequence = NumberSequence.new(0.7);

local ControllerJanitor: any = nil;



local function AnimateRiver(WaterPart: BasePart): (() -> ())
	local Cancelled: boolean = false;
	local ActiveTween: Tween? = nil;
	local LoopDuration: number = tonumber(WaterPart:GetAttribute('LoopTime')) or 5.0;
	local OriginPosition: Vector3 = WaterPart.Position;
	local DestinationPosition: Vector3 = (OriginPosition + Vector3.new(0.0, 0.0, 18.0));

	local DelayThread: thread = task.delay(Mathematics.RandomFloat(0.0, 1.0), function(): ()
		if Cancelled or not WaterPart.Parent then return end

		local RiverTween = TweenService:Create(
			WaterPart,
			TweenInfo.new(LoopDuration, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1, false),
			{ Position = DestinationPosition }
		);

		ActiveTween = RiverTween;
		RiverTween:Play();
	end);

	return function(): ()
		Cancelled = true;

		if (coroutine.status(DelayThread) ~= 'dead') then
			pcall(task.cancel, DelayThread);
		end

		if ActiveTween then
			ActiveTween:Cancel();
			ActiveTween = nil;
		end

		if WaterPart.Parent then
			WaterPart.Position = OriginPosition;
		end
	end;
end

local function AnimateFloatingObject(TargetPart: BasePart): (() -> ())
	local Cancelled: boolean = false;
	local ActiveTween: Tween? = nil;
	local MaximumDisplacement: number = tonumber(TargetPart:GetAttribute('MaxDisplacement')) or 1.0;
	local Duration: number = tonumber(TargetPart:GetAttribute('Duration')) or 5.0;
	local OriginCFrame: CFrame = TargetPart.CFrame;

	local WorkerThread: thread = task.spawn(function(): ()
		task.wait(Mathematics.RandomFloat(0.0, 1.0));

		while not Cancelled and TargetPart.Parent do
			task.wait(0.5);

			if Cancelled or not TargetPart.Parent then break end

			local OffsetVector: Vector3 = Vector3.new(
				Mathematics.RandomFloat(-MaximumDisplacement, MaximumDisplacement),
				Mathematics.RandomFloat(-MaximumDisplacement, MaximumDisplacement),
				Mathematics.RandomFloat(-MaximumDisplacement, MaximumDisplacement)
			);

			local MoveTween = TweenService:Create(
				TargetPart,
				TweenInfo.new(Duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CFrame = (OriginCFrame + OffsetVector) }
			);

			ActiveTween = MoveTween;
			MoveTween:Play();
			MoveTween.Completed:Wait();

			if Cancelled or not TargetPart.Parent then break end

			local ResetTween = TweenService:Create(
				TargetPart,
				TweenInfo.new(Duration, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
				{ CFrame = OriginCFrame }
			);

			ActiveTween = ResetTween;
			ResetTween:Play();
			ResetTween.Completed:Wait();
		end
	end);

	return function(): ()
		Cancelled = true;

		if ActiveTween then
			ActiveTween:Cancel();
			ActiveTween = nil;
		end

		if (coroutine.status(WorkerThread) ~= 'dead') then
			pcall(task.cancel, WorkerThread);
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
				math.rad(Mathematics.RandomFloat(-30.0, 70.0)),
				math.rad(Mathematics.RandomFloat(-80.0, 80.0)),
				0.0
			)
			* CFrame.new(0.0, 0.0, -Mathematics.RandomFloat(20.0, 60.0));
		local OriginPosition: Vector3 = SpawnCFrame.Position;

		local AttachmentZero = Cacher('Attachment', 'WindAttachmentZero', Terrain, {
			WorldPosition = OriginPosition,
		}) :: Attachment;
		local AttachmentOne = Cacher('Attachment', 'WindAttachmentOne', Terrain, {
			WorldPosition = (OriginPosition + WindVerticalOffset),
		}) :: Attachment;
		local Trail = Cacher('Trail', 'WindTrail', AttachmentZero, {
			Attachment0  = AttachmentZero,
			Attachment1  = AttachmentOne,
			WidthScale   = WindWidthSequence,
			Transparency = WindTransparencySequence,
			FaceCamera   = true,
		}) :: Trail;

		table.insert(Queue, {
			AttachmentZero = AttachmentZero,
			AttachmentOne  = AttachmentOne,
			Trail          = Trail,
			Lifetime       = math.max(0.2, (BaseLifetime + Mathematics.RandomFloat(-1.0, 1.0))),
			Position       = OriginPosition,
			Direction      = UnitDirection,
			Speed          = math.max(0.5, (Speed + Mathematics.RandomFloat(-1.0, 1.0))),
			StartClock     = os.clock(),
			Seed           = Mathematics.RandomFloat(0.1, 100.0),
		});
	end

	local WindHandle = Pulse.Start({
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
	end;
end



function WorldVisualController.Initialize(): ()
	ControllerJanitor = Janitor.New();
end

function WorldVisualController.Start(): ()
	local StopRiverObserver = Observer.ObserveTag('River', function(TaggedInstance: Instance): ((() -> ())?)
		if not TaggedInstance:IsA('BasePart') then
			return nil;
		end

		return AnimateRiver(TaggedInstance);
	end);

	local StopMovedObserver = Observer.ObserveTag('Moved', function(TaggedInstance: Instance): ((() -> ())?)
		if not TaggedInstance:IsA('BasePart') then
			return nil;
		end

		return AnimateFloatingObject(TaggedInstance);
	end);

	local StopIdleObserver = Observer.ObserveTag('IdleAnimated', PlayIdleAnimation);

	ControllerJanitor:Add(StopRiverObserver, true);
	ControllerJanitor:Add(StopMovedObserver, true);
	ControllerJanitor:Add(StopIdleObserver, true);

	if EnableWindLines then
		ControllerJanitor:Add(StartWindLines(), true);
	end
end



return WorldVisualController;