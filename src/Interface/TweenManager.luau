--!strict

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);



local TS: TweenService = (Services.TS);

local OriginalSizeMap: { [GuiObject]: Vector2 } = setmetatable({ }, { __mode = 'k' }) :: any;
local OriginalRotationMap: { [GuiObject]: number } = setmetatable({ }, { __mode = 'k' }) :: any;

local TweenManager: { [string?]: any } = { };



local function RotateStep(Object: GuiObject, Degrees: number, Duration: number): ()
	local Tween: Tween = TS:Create(
		Object,
		TweenManager.NewTweenInfo(Duration),
		{ Rotation = Degrees }
	);

	Tween:Play();
	Tween.Completed:Wait();
end



function TweenManager.NewTweenInfo(Duration: number?, EasingStyle: Enum.EasingStyle?, EasingDirection: Enum.EasingDirection?): (TweenInfo)
	return TweenInfo.new(
		Duration or 0.35,
		EasingStyle or (Enum.EasingStyle.Cubic),
		EasingDirection or (Enum.EasingDirection.InOut)
	);
end

function TweenManager.GetRelativeReferencePoints(GUIObject: GuiObject): ({ [string?]: UDim2 })
	local Position: UDim2 = (GUIObject.Position);
	local Size: UDim2 = (GUIObject.Size);
	local AnchorPoint: Vector2 = (GUIObject.AnchorPoint);

	local RightDelta: Vector2 = (Vector2.new(1.0, 0.0) - AnchorPoint);
	local BottomDelta: Vector2 = (Vector2.new(0.0, 1.0) - AnchorPoint);
	local CornerDelta: Vector2 = ((Vector2.one) - AnchorPoint);

	local TopLeftCorner: UDim2 = UDim2.fromScale(
		((Position.X.Scale) - ((Size.X.Scale) * (AnchorPoint.X))),
		((Position.Y.Scale) - ((Size.Y.Scale) * (AnchorPoint.Y)))
	);
	local TopRightCorner: UDim2 = UDim2.fromScale(
		((Position.X.Scale) + ((Size.X.Scale) * (RightDelta.X))),
		((Position.Y.Scale) + ((Size.Y.Scale) * (RightDelta.Y)))
	);
	local BottomLeftCorner: UDim2 = UDim2.fromScale(
		((Position.X.Scale) + ((Size.X.Scale) * (BottomDelta.X))),
		((Position.Y.Scale) + ((Size.Y.Scale) * (BottomDelta.Y)))
	);
	local BottomRightCorner: UDim2 = UDim2.fromScale(
		((Position.X.Scale) + ((Size.X.Scale) * (CornerDelta.X))),
		((Position.Y.Scale) + ((Size.Y.Scale) * (CornerDelta.Y)))
	);
	local Middle: UDim2 = (TopLeftCorner + UDim2.fromScale(
		(((BottomRightCorner.X.Scale) - (TopLeftCorner.X.Scale)) / 2.0),
		(((BottomRightCorner.Y.Scale) - (TopLeftCorner.Y.Scale)) / 2.0)
	));

	return {
		TopLeft     = TopLeftCorner,
		TopRight    = TopRightCorner,
		BottomLeft  = BottomLeftCorner,
		BottomRight = BottomRightCorner,
		Middle      = Middle,
	};
end

function TweenManager.Resize(Object: GuiObject, Amplification: number?, Duration: number?): ()
	local ResolvedDuration: number = Duration or 0.2;
	local ResolvedScale: number = Amplification or 1.0;

	if not OriginalSizeMap[Object] then
		OriginalSizeMap[Object] = Vector2.new((Object.Size.X.Scale), (Object.Size.Y.Scale));
	end

	local BaseSize: Vector2 = OriginalSizeMap[Object];

	TS:Create(
		Object,
		TweenManager.NewTweenInfo(ResolvedDuration),
		{ Size = UDim2.fromScale(((BaseSize.X) * ResolvedScale), ((BaseSize.Y) * ResolvedScale)) }
	):Play();
end

function TweenManager.Rotate(Object: GuiObject, Addition: number, Duration: number?): ()
	local ResolvedDuration: number = Duration or 0.2;

	if (OriginalRotationMap[Object] == nil) then
		OriginalRotationMap[Object] = (Object.Rotation);
	end

	local BaseRotation: number = OriginalRotationMap[Object];

	RotateStep(Object, (BaseRotation + Addition), ResolvedDuration);
	RotateStep(Object, (BaseRotation - Addition), ResolvedDuration);
	RotateStep(Object, BaseRotation, ResolvedDuration);
end



return TweenManager;
