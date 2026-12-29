--!strict

---> Centralized GUI tween utilities with Offset-preserving resizing, non-blocking cancellable wiggles, and reference-point geometry.

local TweenManager = { };



export type ReferencePoints = {
	TopLeft:     UDim2,
	TopRight:    UDim2,
	BottomLeft:  UDim2,
	BottomRight: UDim2,
	Middle:      UDim2,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Promiser = Library.Module.Promiser;
local Ensurer = Library.Module.Ensurer;

local TweenService = Services.TweenService;

local OriginalSizeMap: { [GuiObject]: UDim2 } = setmetatable({ }, { __mode = 'k' }) :: any;
local OriginalRotationMap: { [GuiObject]: number } = setmetatable({ }, { __mode = 'k' }) :: any;
local ActiveSizeTweens: { [GuiObject]: Tween } = setmetatable({ }, { __mode = 'k' }) :: any;
local ActiveRotationTweens: { [GuiObject]: Tween } = setmetatable({ }, { __mode = 'k' }) :: any;
local ActiveRotationTokens: { [GuiObject]: number } = setmetatable({ }, { __mode = 'k' }) :: any;



local function PlayRotationStep(TargetObject: GuiObject, Degrees: number, Duration: number, ActiveToken: number): (boolean)
	if (ActiveRotationTokens[TargetObject] ~= ActiveToken) or not TargetObject.Parent then
		return false;
	end

	local PreviousTween = ActiveRotationTweens[TargetObject];

	if PreviousTween then
		PreviousTween:Cancel();
	end

	local StepTween = TweenService:Create(
		TargetObject,
		TweenManager.NewTweenInformation(Duration),
		{ Rotation = Degrees }
	);

	ActiveRotationTweens[TargetObject] = StepTween;
	StepTween:Play();
	StepTween.Completed:Wait();

	return (ActiveRotationTokens[TargetObject] == ActiveToken) and (TargetObject.Parent ~= nil);
end



function TweenManager.NewTweenInformation(
	Duration:        number?,
	EasingStyle:     Enum.EasingStyle?,
	EasingDirection: Enum.EasingDirection?,
	RepeatCount:     number?,
	Reverses:        boolean?,
	DelayTime:       number?
): (TweenInfo)
	return TweenInfo.new(
		Duration or 0.35,
		EasingStyle or Enum.EasingStyle.Cubic,
		EasingDirection or Enum.EasingDirection.InOut,
		RepeatCount or 0,
		Reverses or false,
		DelayTime or 0.0
	);
end

function TweenManager.Play(
	TargetInstance:  Instance,
	GoalProperties:  { [string]: any },
	Duration:        number?,
	EasingStyle:     Enum.EasingStyle?,
	EasingDirection: Enum.EasingDirection?
): (Tween)
	Ensurer.Rules({
		{ TargetInstance, 'Instance' },
		{ GoalProperties, 'table' },
		{ Duration, 'number?' },
	});

	local CreatedTween = TweenService:Create(
		TargetInstance,
		TweenManager.NewTweenInformation(Duration, EasingStyle, EasingDirection),
		GoalProperties
	);

	CreatedTween:Play();

	return CreatedTween;
end

function TweenManager.PlayAsynchronously(
	TargetInstance:  Instance,
	GoalProperties:  { [string]: any },
	Duration:        number?,
	EasingStyle:     Enum.EasingStyle?,
	EasingDirection: Enum.EasingDirection?
): (any)
	local ActiveTween = TweenManager.Play(TargetInstance, GoalProperties, Duration, EasingStyle, EasingDirection);

	return Promiser.New(function(Resolve: ((Enum.PlaybackState) -> ()), _Reject: any, OnCancel: ((() -> ()) -> (boolean))): ()
		local Connection: RBXScriptConnection?;

		OnCancel(function(): ()
			if Connection and Connection.Connected then
				Connection:Disconnect();
			end

			ActiveTween:Cancel();
		end);

		Connection = ActiveTween.Completed:Once(function(PlaybackState: Enum.PlaybackState): ()
			Resolve(PlaybackState);
		end);
	end);
end

function TweenManager.GetRelativeReferencePoints(TargetObject: GuiObject): (ReferencePoints)
	Ensurer.Rules({
		{ TargetObject, 'GuiObject', 'IsA' },
	});

	local Position: UDim2 = TargetObject.Position;
	local Size: UDim2 = TargetObject.Size;
	local AnchorPoint: Vector2 = TargetObject.AnchorPoint;

	local RightDelta: Vector2 = (Vector2.new(1.0, 0.0) - AnchorPoint);
	local BottomDelta: Vector2 = (Vector2.new(0.0, 1.0) - AnchorPoint);
	local CornerDelta: Vector2 = (Vector2.one - AnchorPoint);

	local TopLeftCorner: UDim2 = UDim2.new(
		(Position.X.Scale - (Size.X.Scale * AnchorPoint.X)),
		math.round(Position.X.Offset - (Size.X.Offset * AnchorPoint.X)),
		(Position.Y.Scale - (Size.Y.Scale * AnchorPoint.Y)),
		math.round(Position.Y.Offset - (Size.Y.Offset * AnchorPoint.Y))
	);
	local TopRightCorner: UDim2 = UDim2.new(
		(Position.X.Scale + (Size.X.Scale * RightDelta.X)),
		math.round(Position.X.Offset + (Size.X.Offset * RightDelta.X)),
		(Position.Y.Scale + (Size.Y.Scale * RightDelta.Y)),
		math.round(Position.Y.Offset + (Size.Y.Offset * RightDelta.Y))
	);
	local BottomLeftCorner: UDim2 = UDim2.new(
		(Position.X.Scale + (Size.X.Scale * BottomDelta.X)),
		math.round(Position.X.Offset + (Size.X.Offset * BottomDelta.X)),
		(Position.Y.Scale + (Size.Y.Scale * BottomDelta.Y)),
		math.round(Position.Y.Offset + (Size.Y.Offset * BottomDelta.Y))
	);
	local BottomRightCorner: UDim2 = UDim2.new(
		(Position.X.Scale + (Size.X.Scale * CornerDelta.X)),
		math.round(Position.X.Offset + (Size.X.Offset * CornerDelta.X)),
		(Position.Y.Scale + (Size.Y.Scale * CornerDelta.Y)),
		math.round(Position.Y.Offset + (Size.Y.Offset * CornerDelta.Y))
	);
	local Middle: UDim2 = UDim2.new(
		((TopLeftCorner.X.Scale + BottomRightCorner.X.Scale) * 0.5),
		math.round((TopLeftCorner.X.Offset + BottomRightCorner.X.Offset) * 0.5),
		((TopLeftCorner.Y.Scale + BottomRightCorner.Y.Scale) * 0.5),
		math.round((TopLeftCorner.Y.Offset + BottomRightCorner.Y.Offset) * 0.5)
	);

	return {
		TopLeft     = TopLeftCorner,
		TopRight    = TopRightCorner,
		BottomLeft  = BottomLeftCorner,
		BottomRight = BottomRightCorner,
		Middle      = Middle,
	};
end

function TweenManager.Resize(TargetObject: GuiObject, Amplification: number?, Duration: number?): (Tween)
	Ensurer.Rules({
		{ TargetObject, 'GuiObject', 'IsA' },
		{ Amplification, 'number?' },
		{ Duration, 'number?' },
	});

	local ResolvedDuration: number = Duration or 0.2;
	local ResolvedScale: number = Amplification or 1.0;

	if not OriginalSizeMap[TargetObject] then
		OriginalSizeMap[TargetObject] = TargetObject.Size;
	end

	local PreviousTween = ActiveSizeTweens[TargetObject];

	if PreviousTween then
		PreviousTween:Cancel();
	end

	local BaseSize: UDim2 = OriginalSizeMap[TargetObject];
	local TargetSize: UDim2 = UDim2.new(
		(BaseSize.X.Scale * ResolvedScale),
		math.round(BaseSize.X.Offset * ResolvedScale),
		(BaseSize.Y.Scale * ResolvedScale),
		math.round(BaseSize.Y.Offset * ResolvedScale)
	);

	local ResizeTween = TweenManager.Play(TargetObject, { Size = TargetSize }, ResolvedDuration);
	ActiveSizeTweens[TargetObject] = ResizeTween;

	return ResizeTween;
end

function TweenManager.ResizeAsynchronously(TargetObject: GuiObject, Amplification: number?, Duration: number?): (any)
	local ActiveTween = TweenManager.Resize(TargetObject, Amplification, Duration);

	return Promiser.New(function(Resolve: ((Enum.PlaybackState) -> ()), _Reject: any, OnCancel: ((() -> ()) -> (boolean))): ()
		local Connection: RBXScriptConnection?;

		OnCancel(function(): ()
			if Connection and Connection.Connected then
				Connection:Disconnect();
			end

			ActiveTween:Cancel();
		end);

		Connection = ActiveTween.Completed:Once(function(PlaybackState: Enum.PlaybackState): ()
			Resolve(PlaybackState);
		end);
	end);
end

function TweenManager.Rotate(TargetObject: GuiObject, Addition: number, Duration: number?): ()
	Ensurer.Rules({
		{ TargetObject, 'GuiObject', 'IsA' },
		{ Addition, 'number' },
		{ Duration, 'number?' },
	});

	local ResolvedDuration: number = Duration or 0.2;

	if (OriginalRotationMap[TargetObject] == nil) then
		OriginalRotationMap[TargetObject] = TargetObject.Rotation;
	end

	local BaseRotation: number = OriginalRotationMap[TargetObject];
	local ActiveToken: number = ((ActiveRotationTokens[TargetObject] or 0) + 1);
	ActiveRotationTokens[TargetObject] = ActiveToken;

	task.spawn(function(): ()
		if not PlayRotationStep(TargetObject, (BaseRotation + Addition), ResolvedDuration, ActiveToken) then return end
		if not PlayRotationStep(TargetObject, (BaseRotation - Addition), ResolvedDuration, ActiveToken) then return end

		PlayRotationStep(TargetObject, BaseRotation, ResolvedDuration, ActiveToken);
	end);
end

function TweenManager.RotateAsynchronously(TargetObject: GuiObject, Addition: number, Duration: number?): (any)
	Ensurer.Rules({
		{ TargetObject, 'GuiObject', 'IsA' },
		{ Addition, 'number' },
		{ Duration, 'number?' },
	});

	local ResolvedDuration: number = Duration or 0.2;

	if (OriginalRotationMap[TargetObject] == nil) then
		OriginalRotationMap[TargetObject] = TargetObject.Rotation;
	end

	local BaseRotation: number = OriginalRotationMap[TargetObject];
	local ActiveToken: number = ((ActiveRotationTokens[TargetObject] or 0) + 1);
	ActiveRotationTokens[TargetObject] = ActiveToken;

	return Promiser.New(function(Resolve: ((boolean) -> ()), _Reject: any, OnCancel: ((() -> ()) -> (boolean))): ()
		OnCancel(function(): ()
			if (ActiveRotationTokens[TargetObject] == ActiveToken) then
				ActiveRotationTokens[TargetObject] = (ActiveToken + 1);
			end

			local PreviousTween = ActiveRotationTweens[TargetObject];

			if PreviousTween then
				PreviousTween:Cancel();
			end
		end);

		if not PlayRotationStep(TargetObject, (BaseRotation + Addition), ResolvedDuration, ActiveToken) then
			Resolve(false);

			return;
		end

		if not PlayRotationStep(TargetObject, (BaseRotation - Addition), ResolvedDuration, ActiveToken) then
			Resolve(false);

			return;
		end

		local Completed: boolean = PlayRotationStep(TargetObject, BaseRotation, ResolvedDuration, ActiveToken);
		Resolve(Completed);
	end);
end



return TweenManager;