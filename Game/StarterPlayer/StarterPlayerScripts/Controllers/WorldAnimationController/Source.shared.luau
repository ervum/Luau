--!strict

---> Client-side world ambient animator for River and Moved tagged parts, generating fresh random sway each cycle with full cleanup restoration.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Observer = Library.Module.Observer;
local Mathematics = Library.Module.Mathematics;

local TweenService = Services.TweenService;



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



Observer.ObserveTag('River', function(TaggedInstance: Instance): ((() -> ())?)
	if not TaggedInstance:IsA('BasePart') then
		return nil;
	end

	return AnimateRiver(TaggedInstance);
end);

Observer.ObserveTag('Moved', function(TaggedInstance: Instance): ((() -> ())?)
	if not TaggedInstance:IsA('BasePart') then
		return nil;
	end

	return AnimateFloatingObject(TaggedInstance);
end);