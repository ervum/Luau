--!strict

---> OOP Window Manager with per-window Janitor cleanup, Pulse dragging/resizing, parallax backgrounds, bottom-peek proximity drawers, SoundManager clicks, and Text typewriting.

local WindowClass = { };
WindowClass.__index = WindowClass;

local WindowManager = { };
WindowManager.__index = WindowManager;



export type WindowDefaults = {
	Position:    UDim2,
	Size:        UDim2,
	AspectRatio: number?,
};

export type WindowConfiguration = {
	Draggable:          boolean?,
	Resizable:          boolean?,
	DoubleClickRestore: boolean?,
	ParallaxBackground: boolean?,
	ProximityPeek:      boolean?,
	StartOpen:          boolean?,
	MinimumSize:        Vector2?,
	MaximumSize:        Vector2?,
	PeekOffsetPixels:   number?,
	OpenDragThreshold:  number?,
};

export type WindowHandle = {
	Name:                 string,
	Frame:                GuiObject,
	Defaults:             WindowDefaults,
	OpenedChanged:        any,
	Opened:               boolean,
	Minimized:            boolean,
	Dragging:             boolean,
	Peeking:              boolean,
	Open:                 ((self: WindowHandle, FromProximity: boolean?) -> (WindowHandle)),
	Close:                ((self: WindowHandle, FromProximity: boolean?) -> (WindowHandle)),
	SetMinimized:         ((self: WindowHandle, IsMinimized: boolean) -> (WindowHandle)),
	RestoreDefaults:      ((self: WindowHandle) -> (WindowHandle)),
	SetProximityPeek:     ((self: WindowHandle, IsPeeking: boolean) -> (WindowHandle)),
	SetProximityProgress: ((self: WindowHandle, Progress: number, AutoOpenThreshold: number?) -> ()),
	Focus:                ((self: WindowHandle) -> (WindowHandle)),
	Destroy:              ((self: WindowHandle) -> ()),
};

export type WindowManagerObject = {
	GetViewportSize:  ((self: WindowManagerObject) -> (Vector2)),
	RegisterWindow:   ((self: WindowManagerObject, WindowFrame: GuiObject, Configuration: WindowConfiguration?) -> (WindowHandle)),
	GetWindow:        ((self: WindowManagerObject, WindowName: string) -> (WindowHandle?)),
	GetWindows:       ((self: WindowManagerObject) -> ({ [string]: WindowHandle })),
	Open:             ((self: WindowManagerObject, WindowName: string) -> ()),
	Close:            ((self: WindowManagerObject, WindowName: string) -> ()),
	SetProximityPeek: ((self: WindowManagerObject, WindowName: string, IsPeeking: boolean) -> ()),
	RestoreDefaults:  ((self: WindowManagerObject, WindowName: string) -> ()),
	SwitchStyleState: ((self: WindowManagerObject, WindowName: string, IsMinimized: boolean) -> ()),
	ToggleSetting:    ((self: WindowManagerObject, Button: GuiButton, StateGetter: ((string) -> (boolean))?, StateSetter: ((string, boolean) -> ())?) -> ()),
	Notify:           ((self: WindowManagerObject, Title: string, Body: string, Duration: number?) -> ()),
	Locate:           ((self: WindowManagerObject, LocationLines: { string }) -> ()),
	BindButton:       ((self: WindowManagerObject, Button: GuiButton, ActionName: string?, WindowName: string?, ActionHandler: ((string, string, { any }) -> ())?) -> ()),
	Destroy:          ((self: WindowManagerObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Nester = Library.Module.Nester;
local Janitor = Library.Module.Janitor;
local Spawner = Library.Module.Spawner;
local Signal = Library.Module.Signal;
local Pulse = Library.Module.Pulse;
local Cacher = Library.Module.Cacher;
local Ensurer = Library.Module.Ensurer;
local SoundManager = Library.Module.SoundManager;
local TweenManager = Library.Module.TweenManager;
local Typewriter = Library.Module.Typewriter;

local GuiService = Services.GuiService;
local SoundService = Services.SoundService;
local UserInputService = Services.UserInputService;

local DefaultDoubleClickWindow: number = 0.30;
local DefaultPeekPixels: number = 46;
local DefaultDragOpenDelta: number = 64;

local PositionPresets = {
	MinimizedHeader = UDim2.fromScale(0.5, -0.065),
	OffscreenBottom = UDim2.fromScale(0.5, 2.0),
};

local SizePresets = {
	ToggleEnabled   = UDim2.fromScale(0.3, 1.5),
	ToggleDisabled  = UDim2.fromScale(0.15, 1.5),
	MinimizedHeader = UDim2.fromScale(0.2, 0.05),
};

local ColorPresets = {
	ToggleEnabled  = Color3.fromRGB(120, 225, 205),
	ToggleDisabled = Color3.fromRGB(185, 135, 225),
};



local function CaptureAspectRatio(WindowFrame: GuiObject): (number?)
	local Constraint = WindowFrame:FindFirstChildOfClass('UIAspectRatioConstraint');

	if Constraint and Constraint:IsA('UIAspectRatioConstraint') then
		return Constraint.AspectRatio;
	end

	return nil;
end

local function EnsureAspectRatioConstraint(WindowFrame: GuiObject): (UIAspectRatioConstraint)
	local Existing = WindowFrame:FindFirstChildOfClass('UIAspectRatioConstraint');

	if Existing and Existing:IsA('UIAspectRatioConstraint') then
		return Existing;
	end

	local CurrentAbsoluteSize: Vector2 = WindowFrame.AbsoluteSize;
	local ComputedRatio: number = (CurrentAbsoluteSize.Y > 0.0) and (CurrentAbsoluteSize.X / CurrentAbsoluteSize.Y) or 1.5;

	return Cacher('UIAspectRatioConstraint', 'WindowAspectRatioConstraint', WindowFrame, {
		AspectRatio = ComputedRatio,
	});
end

local function FindAncestorWindowName(StartInstance: Instance, WindowMap: { [string]: WindowHandle }): (string?)
	local AttributeWindow = StartInstance:GetAttribute('WindowName');

	if (typeof(AttributeWindow) == 'string') then
		return AttributeWindow;
	end

	local Cursor: Instance? = StartInstance.Parent;

	while Cursor do
		if WindowMap[Cursor.Name] then
			return Cursor.Name;
		end

		Cursor = Cursor.Parent;
	end

	return nil;
end

local function ResolveDefaultClickSound(InterfaceRoot: Instance?): (Sound?)
	local SearchContainer: Instance = InterfaceRoot or SoundService;
	local FoundSound = SearchContainer:FindFirstChild('Click', true);

	if FoundSound and FoundSound:IsA('Sound') then
		return FoundSound;
	end

	return nil;
end



function WindowClass:_GetPointerInGuiSpace(): (Vector2)
	local RawPointer: Vector2 = UserInputService:GetMouseLocation();
	local Root = self._Manager._Root;

	if Root and Root:IsA('ScreenGui') and not Root.IgnoreGuiInset then
		local TopLeftInset: Vector2 = GuiService:GetGuiInset();

		return (RawPointer - TopLeftInset);
	end

	return RawPointer;
end

function WindowClass:_GetParentGeometry(): (Vector2, Vector2)
	local Parent = self.Frame.Parent;

	if Parent and Parent:IsA('GuiBase2d') then
		return Parent.AbsolutePosition, Parent.AbsoluteSize;
	end

	return Vector2.zero, self._Manager:GetViewportSize();
end

function WindowClass:_ComputeBottomPeekPosition(PeekPixels: number): (UDim2)
	local Root = self._Manager._Root;
	local ScreenBottomY: number;

	if Root and Root:IsA('GuiBase2d') then
		ScreenBottomY = (Root.AbsolutePosition.Y + Root.AbsoluteSize.Y);
	else
		ScreenBottomY = self._Manager:GetViewportSize().Y;
	end

	local ParentAbsolutePosition, _ = self:_GetParentGeometry();
	local FrameHeight: number = math.max(self.Frame.AbsoluteSize.Y, 160.0);
	local LocalBottomY: number = (ScreenBottomY - ParentAbsolutePosition.Y);
	local LocalAnchorY: number = (LocalBottomY - PeekPixels + (FrameHeight * self.Frame.AnchorPoint.Y));

	return UDim2.new(
		self.Defaults.Position.X.Scale,
		self.Defaults.Position.X.Offset,
		0,
		math.round(LocalAnchorY)
	);
end

function WindowClass:_TweenPosition(TargetPosition: UDim2, Duration: number, EasingStyle: Enum.EasingStyle?, EasingDirection: Enum.EasingDirection?): (Tween)
	if self._PositionTween then
		self._PositionTween:Cancel();
		self._PositionTween = nil;
	end

	local PositionTween = TweenManager.Play(
		self.Frame,
		{ Position = TargetPosition },
		Duration,
		EasingStyle,
		EasingDirection
	);

	self._PositionTween = PositionTween;

	return PositionTween;
end

function WindowClass:_TweenSize(TargetSize: UDim2, Duration: number, EasingStyle: Enum.EasingStyle?, EasingDirection: Enum.EasingDirection?): (Tween)
	if self._SizeTween then
		self._SizeTween:Cancel();
		self._SizeTween = nil;
	end

	local SizeTween = TweenManager.Play(
		self.Frame,
		{ Size = TargetSize },
		Duration,
		EasingStyle,
		EasingDirection
	);

	self._SizeTween = SizeTween;

	return SizeTween;
end

function WindowClass:_CancelTransformTweens(): ()
	if self._PositionTween then
		self._PositionTween:Cancel();
		self._PositionTween = nil;
	end

	if self._SizeTween then
		self._SizeTween:Cancel();
		self._SizeTween = nil;
	end
end

function WindowClass:_SynchronizeZOrder(Prioritize: boolean): ()
	local Manager = self._Manager;
	local AllWindows = Manager._Windows;
	local Ordered: { any } = { };

	for CandidateName: string, CandidateWindow in AllWindows do
		if (CandidateName ~= self.Name) then
			table.insert(Ordered, CandidateWindow);
		end
	end

	table.sort(Ordered, function(First: any, Second: any): (boolean)
		return (First.Frame.ZIndex < Second.Frame.ZIndex);
	end);

	local BaseZIndex: number = 5;

	for Index: number, OtherWindow in Ordered do
		OtherWindow.Frame.ZIndex = ((BaseZIndex + Index) - 1);
	end

	if Prioritize then
		self.Frame.ZIndex = (BaseZIndex + #Ordered);
	else
		self.Frame.ZIndex = (BaseZIndex - 1);
	end
end

function WindowClass:_BindDragging(): ()
	local HandlersFolder = self.Frame:FindFirstChild('Handlers');
	local DragHandle = HandlersFolder and HandlersFolder:FindFirstChild('Dragger Button') or self.Frame:FindFirstChild('DragHandle', true);

	local JanitorReference = self._Janitor;
	local ContentFolder = self.Frame:FindFirstChild('Content');
	local StaticFrame = ContentFolder and ContentFolder:FindFirstChild('Static') or nil;
	local DraggerIndicator = StaticFrame and StaticFrame:FindFirstChild('Dragger') or nil;
	local CanvasGroup = self.Frame:FindFirstChild('CanvasGroup');
	local Background = CanvasGroup and CanvasGroup:FindFirstChild('Background') or nil;

	local LastClickTime: number = 0.0;

	local function SetDragVisuals(ImageTransparency: number, IndicatorWidth: number): ()
		if Background and Background:IsA('ImageLabel') then
			TweenManager.Play(Background, { ImageTransparency = ImageTransparency }, 0.25);
		end

		if DraggerIndicator and DraggerIndicator:IsA('GuiObject') then
			TweenManager.Play(DraggerIndicator, { Size = UDim2.fromScale(IndicatorWidth, 0.04) }, 0.25);
		end
	end

	local function EndDrag(): ()
		if not self._IsDragging then return end

		self._IsDragging = false;
		JanitorReference:Remove('ActiveDragPulse');
		JanitorReference:Remove('ActiveDragEnd');

		SetDragVisuals(0.3, 0.05);

		if self._IsPeeking then
			local DragStartMouseY: number = self._DragStartPointerY or 0.0;
			local EndMouseY: number = self:_GetPointerInGuiSpace().Y;
			local Threshold: number = self._Configuration.OpenDragThreshold or DefaultDragOpenDelta;

			if ((DragStartMouseY - EndMouseY) >= Threshold) then
				self:Open(false);
			elseif ((EndMouseY - DragStartMouseY) >= (Threshold * 0.6)) then
				self._DismissedInProximity = true;
				self:Close(false);
			elseif self._LastPeekPosition then
				self:_TweenPosition(self._LastPeekPosition, 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out);
			else
				self:SetProximityPeek(true);
			end
		end
	end

	local function BeginDrag(AllowDoubleClickRestore: boolean): ()
		if self._IsDragging then return end

		self:Focus();

		if AllowDoubleClickRestore and not self._IsPeeking then
			local Now: number = os.clock();
			local DoubleClickEnabled: boolean = (self._Configuration.DoubleClickRestore ~= false);

			if DoubleClickEnabled and ((Now - LastClickTime) <= DefaultDoubleClickWindow) then
				LastClickTime = 0.0;
				self:RestoreDefaults();

				return;
			end

			LastClickTime = Now;
		end

		if self._PositionTween then
			self._PositionTween:Cancel();
			self._PositionTween = nil;
		end

		local PointerPosition: Vector2 = self:_GetPointerInGuiSpace();
		local FrameAnchorAbsolute: Vector2 = (self.Frame.AbsolutePosition + (self.Frame.AbsoluteSize * self.Frame.AnchorPoint));
		local GrabOffset: Vector2 = (PointerPosition - FrameAnchorAbsolute);

		self._DragStartPointerY = PointerPosition.Y;
		self._IsDragging = true;
		SetDragVisuals(0.5, 0.2);

		local DragPulseHandle = Pulse.Start({
			Method = function(): ()
				if not self._IsDragging then return end

				local CurrentPointer: Vector2 = self:_GetPointerInGuiSpace();
				local ParentAbsolutePosition, ParentAbsoluteSize = self:_GetParentGeometry();

				if (ParentAbsoluteSize.X <= 0.0) or (ParentAbsoluteSize.Y <= 0.0) then return end

				local TargetLocal: Vector2 = ((CurrentPointer - GrabOffset) - ParentAbsolutePosition);

				if self._IsPeeking then
					---> Follow pointer smoothly upward from below the screen edge without clamping to 0.95.
					local LocalY: number = math.max(TargetLocal.Y, (ParentAbsoluteSize.Y * 0.25));
					self.Frame.Position = UDim2.new(
						self.Defaults.Position.X.Scale,
						self.Defaults.Position.X.Offset,
						0,
						math.round(LocalY)
					);
				else
					local TargetHorizontalScale: number = math.clamp((TargetLocal.X / ParentAbsoluteSize.X), 0.05, 0.95);
					local TargetVerticalScale: number = math.clamp((TargetLocal.Y / ParentAbsoluteSize.Y), 0.05, 0.95);

					self:_TweenPosition(UDim2.fromScale(TargetHorizontalScale, TargetVerticalScale), 0.08);
				end
			end,
			Await      = 0.0,
			SignalType = 'RenderStepped',
		});

		local InputEndedConnection = UserInputService.InputEnded:Connect(function(InputObject: InputObject): ()
			if (InputObject.UserInputType == Enum.UserInputType.MouseButton1) or (InputObject.UserInputType == Enum.UserInputType.Touch) then
				EndDrag();
			end
		end);

		JanitorReference:Add(DragPulseHandle, 'Stop', 'ActiveDragPulse');
		JanitorReference:Add(InputEndedConnection, 'Disconnect', 'ActiveDragEnd');
	end

	if DragHandle and DragHandle:IsA('GuiButton') then
		JanitorReference:Add(DragHandle.MouseEnter:Connect(function(): ()
			SetDragVisuals(0.5, 0.2);
		end), 'Disconnect');

		JanitorReference:Add(DragHandle.MouseLeave:Connect(function(): ()
			if not self._IsDragging then
				SetDragVisuals(0.3, 0.05);
			end
		end), 'Disconnect');

		JanitorReference:Add(DragHandle.MouseButton1Down:Connect(function(): ()
			BeginDrag(true);
		end), 'Disconnect');
	end

	---> Allow dragging anywhere on the peeking window upward to pull it onto the screen.
	JanitorReference:Add(self.Frame.InputBegan:Connect(function(InputObject: InputObject): ()
		if not self._IsPeeking then return end

		if (InputObject.UserInputType == Enum.UserInputType.MouseButton1)
			or (InputObject.UserInputType == Enum.UserInputType.Touch)
		then
			BeginDrag(false);
		end
	end), 'Disconnect');
end

function WindowClass:_BindResizing(): ()
	local HandlersFolder = self.Frame:FindFirstChild('Handlers');
	local ResizersFolder = HandlersFolder and HandlersFolder:FindFirstChild('Resizers') or nil;

	if not ResizersFolder then return end

	local JanitorReference = self._Janitor;
	local CanvasGroup = self.Frame:FindFirstChild('CanvasGroup');
	local Background = CanvasGroup and CanvasGroup:FindFirstChild('Background') or nil;
	local CornersFolder = self.Frame:FindFirstChild('Corners');
	local MinimumScale: Vector2 = self._Configuration.MinimumSize or Vector2.new(0.2, 0.2);
	local MaximumScale: Vector2 = self._Configuration.MaximumSize or Vector2.new(0.95, 0.95);

	local function SetResizeVisuals(ImageTransparency: number, Thickness: number): ()
		if Background and Background:IsA('ImageLabel') then
			TweenManager.Play(Background, { ImageTransparency = ImageTransparency }, 0.25);
		end

		if CornersFolder then
			for _: number, Corner in CornersFolder:GetChildren() do
				local Wrapper = Corner:FindFirstChild('Wrapper');
				local Fill = Wrapper and Wrapper:FindFirstChild('Fill') or nil;
				local Stroke = Fill and Fill:FindFirstChildOfClass('UIStroke') or nil;

				if Stroke and Stroke:IsA('UIStroke') then
					TweenManager.Play(Stroke, { Thickness = Thickness }, 0.25);
				end
			end
		end
	end

	for _: number, HandleButton in ResizersFolder:GetChildren() do
		if not HandleButton:IsA('GuiButton') then continue end

		local IsResizing: boolean = false;

		local function FinishResize(): ()
			if not IsResizing then return end

			IsResizing = false;
			JanitorReference:Remove('ActiveResizePulse');
			JanitorReference:Remove('ActiveResizeEnd');

			if self.Defaults.AspectRatio then
				EnsureAspectRatioConstraint(self.Frame);
			end

			SetResizeVisuals(0.3, 3.0);
		end

		JanitorReference:Add(HandleButton.MouseEnter:Connect(function(): ()
			SetResizeVisuals(0.5, 5.0);
		end), 'Disconnect');

		JanitorReference:Add(HandleButton.MouseLeave:Connect(function(): ()
			if not IsResizing then
				SetResizeVisuals(0.3, 3.0);
			end
		end), 'Disconnect');

		JanitorReference:Add(HandleButton.MouseButton1Down:Connect(function(): ()
			self:Focus();

			local ExistingConstraint = self.Frame:FindFirstChildOfClass('UIAspectRatioConstraint');

			if ExistingConstraint then
				ExistingConstraint:Destroy();
			end

			IsResizing = true;
			SetResizeVisuals(0.5, 5.0);

			local ResizePulseHandle = Pulse.Start({
				Method = function(): ()
					if not IsResizing then return end

					local _, ParentAbsoluteSize = self:_GetParentGeometry();

					if (ParentAbsoluteSize.X <= 0.0) or (ParentAbsoluteSize.Y <= 0.0) then return end

					local Pointer: Vector2 = self:_GetPointerInGuiSpace();
					local Center: Vector2 = (self.Frame.AbsolutePosition + (self.Frame.AbsoluteSize * 0.5));
					local HalfWidth: number = math.abs(Pointer.X - Center.X);
					local HalfHeight: number = math.abs(Pointer.Y - Center.Y);

					local ScaleX: number = math.clamp(((HalfWidth * 2.0) / ParentAbsoluteSize.X), MinimumScale.X, MaximumScale.X);
					local ScaleY: number = math.clamp(((HalfHeight * 2.0) / ParentAbsoluteSize.Y), MinimumScale.Y, MaximumScale.Y);

					self:_TweenSize(UDim2.fromScale(ScaleX, ScaleY), 0.08);
				end,
				Await      = 0.0,
				SignalType = 'RenderStepped',
			});

			local InputEndedConnection = UserInputService.InputEnded:Connect(function(InputObject: InputObject): ()
				if (InputObject.UserInputType == Enum.UserInputType.MouseButton1) or (InputObject.UserInputType == Enum.UserInputType.Touch) then
					FinishResize();
				end
			end);

			JanitorReference:Add(ResizePulseHandle, 'Stop', 'ActiveResizePulse');
			JanitorReference:Add(InputEndedConnection, 'Disconnect', 'ActiveResizeEnd');
		end), 'Disconnect');
	end
end

function WindowClass:_BindParallaxBackground(): ()
	local CanvasGroup = self.Frame:FindFirstChild('CanvasGroup');
	local Background = CanvasGroup and CanvasGroup:FindFirstChild('Background') or nil;

	if not Background or not Background:IsA('GuiObject') then return end

	local BasePosition: UDim2 = Background.Position;

	local MoveConnection = self.Frame.MouseMoved:Connect(function(MouseX: number, MouseY: number): ()
		local FrameAbsoluteSize: Vector2 = self.Frame.AbsoluteSize;

		if (FrameAbsoluteSize.X <= 0.0) or (FrameAbsoluteSize.Y <= 0.0) then return end

		local Center: Vector2 = (self.Frame.AbsolutePosition + (FrameAbsoluteSize * 0.5));
		local DeltaX: number = ((Center.X - MouseX) / FrameAbsoluteSize.X);
		local DeltaY: number = ((Center.Y - MouseY) / FrameAbsoluteSize.Y);

		local LimitX: number = math.abs((Background.Size.X.Scale - 1.0) * 0.5);
		local LimitY: number = math.abs((Background.Size.Y.Scale - 1.0) * 0.5);

		local ClampedX: number = math.clamp(DeltaX, -LimitX, LimitX);
		local ClampedY: number = math.clamp(DeltaY, -LimitY, LimitY);

		TweenManager.Play(Background, { Position = (BasePosition + UDim2.fromScale(ClampedX, ClampedY)) }, 0.18);
	end);

	self._Janitor:Add(MoveConnection, 'Disconnect');
end

function WindowClass:Focus(): (WindowHandle)
	self:_SynchronizeZOrder(true);

	return (self :: any) :: WindowHandle;
end

function WindowClass:Open(FromProximity: boolean?): (WindowHandle)
	self:Focus();
	self._IsPeeking = false;
	self._Opened = true;
	self._ProximityOpened = (FromProximity == true);
	self._DismissedInProximity = false;

	local StateFolder = self.Frame:FindFirstChild('State');
	local OpenedValue = StateFolder and StateFolder:FindFirstChild('Opened') or nil;

	if OpenedValue and OpenedValue:IsA('BoolValue') then
		OpenedValue.Value = true;
	end

	if not self.Frame.Visible then
		self.Frame.Position = self:_ComputeBottomPeekPosition(-24);
		self.Frame.Visible = true;
	end

	self:_TweenPosition(self.Defaults.Position, 0.45);
	self.OpenedChanged:Fire(true);

	return (self :: any) :: WindowHandle;
end

function WindowClass:Close(FromProximity: boolean?): (WindowHandle)
	self._IsPeeking = false;
	self._Opened = false;
	self._ProximityOpened = false;

	if not FromProximity and self._InProximity then
		self._DismissedInProximity = true;
	end

	local StateFolder = self.Frame:FindFirstChild('State');
	local OpenedValue = StateFolder and StateFolder:FindFirstChild('Opened') or nil;

	if OpenedValue and OpenedValue:IsA('BoolValue') then
		OpenedValue.Value = false;
	end

	if not self.Frame.Visible then
		self:_SynchronizeZOrder(false);
		self.OpenedChanged:Fire(false);

		return (self :: any) :: WindowHandle;
	end

	local CloseTween = self:_TweenPosition(self:_ComputeBottomPeekPosition(-32), 0.35);

	CloseTween.Completed:Once(function(PlaybackState: Enum.PlaybackState): ()
		if (PlaybackState == Enum.PlaybackState.Completed) and not self._Opened and not self._IsPeeking then
			self.Frame.Visible = false;
			self.Frame.Position = PositionPresets.OffscreenBottom;
			self:_SynchronizeZOrder(false);
		end
	end);

	self.OpenedChanged:Fire(false);

	return (self :: any) :: WindowHandle;
end

function WindowClass:SetProximityPeek(IsPeeking: boolean): (WindowHandle)
	if IsPeeking then
		if self._Opened then
			return (self :: any) :: WindowHandle;
		end

		self:Focus();
		self._IsPeeking = true;

		if not self.Frame.Visible then
			self.Frame.Position = self:_ComputeBottomPeekPosition(-16);
			self.Frame.Visible = true;
		end

		local PeekPixels: number = self._Configuration.PeekOffsetPixels or DefaultPeekPixels;
		local TargetPosition: UDim2 = self:_ComputeBottomPeekPosition(PeekPixels);
		self._LastPeekPosition = TargetPosition;

		self:_TweenPosition(TargetPosition, 0.35);
	else
		self._IsPeeking = false;

		if not self._Opened then
			self:Close(true);
		end
	end

	return (self :: any) :: WindowHandle;
end

function WindowClass:SetProximityProgress(Progress: number, AutoOpenThreshold: number?): ()
	local ClampedProgress: number = math.clamp(Progress, 0.0, 1.0);
	local Threshold: number = AutoOpenThreshold or 0.75;

	if (ClampedProgress <= 0.0) then
		self._InProximity = false;
		self._DismissedInProximity = false;
		self._IsPeeking = false;
		self._LastPeekPosition = nil;

		if self._ProximityOpened or (not self._Opened and self.Frame.Visible) then
			self:Close(true);
		end

		return;
	end

	self._InProximity = true;

	if self._IsDragging or self._DismissedInProximity then return end

	if (ClampedProgress >= Threshold) then
		if not self._Opened then
			self:Open(true);
		end

		return;
	end

	---> Inside the proximity aura but below the auto-open threshold: slide smoothly from offscreen bottom up to max peek.
	if self._Opened then return end

	self:Focus();
	self._IsPeeking = true;

	local NormalizedPeek: number = math.clamp((ClampedProgress / math.max(Threshold, 0.01)), 0.0, 1.0);
	local FrameHeight: number = math.max(self.Frame.AbsoluteSize.Y, 160.0);
	local MaximumPeekPixels: number = self._Configuration.PeekOffsetPixels or math.max(math.floor(FrameHeight * 0.35), 96);
	local CurrentPeekPixels: number = math.round(-16 + (NormalizedPeek * (MaximumPeekPixels + 16)));
	local TargetPosition: UDim2 = self:_ComputeBottomPeekPosition(CurrentPeekPixels);

	self._LastPeekPosition = TargetPosition;

	if not self.Frame.Visible then
		self.Frame.Position = self:_ComputeBottomPeekPosition(-16);
		self.Frame.Visible = true;
	end

	self:_TweenPosition(TargetPosition, 0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out);
end

function WindowClass:SetMinimized(IsMinimized: boolean): (WindowHandle)
	self:Focus();
	self._Minimized = IsMinimized;

	local StateFolder = self.Frame:FindFirstChild('State');
	local MinimizedValue = StateFolder and StateFolder:FindFirstChild('Minimized') or nil;

	if MinimizedValue and MinimizedValue:IsA('BoolValue') then
		MinimizedValue.Value = IsMinimized;
	end

	local TargetSize: UDim2 = IsMinimized and SizePresets.MinimizedHeader or self.Defaults.Size;
	local TargetPosition: UDim2 = IsMinimized and PositionPresets.MinimizedHeader or self.Defaults.Position;

	self:_CancelTransformTweens();
	self:_TweenPosition(TargetPosition, 0.4);
	self:_TweenSize(TargetSize, 0.4);

	return (self :: any) :: WindowHandle;
end

function WindowClass:RestoreDefaults(): (WindowHandle)
	self:Focus();
	self._IsPeeking = false;
	self._Minimized = false;

	local StateFolder = self.Frame:FindFirstChild('State');
	local MinimizedValue = StateFolder and StateFolder:FindFirstChild('Minimized') or nil;

	if MinimizedValue and MinimizedValue:IsA('BoolValue') then
		MinimizedValue.Value = false;
	end

	self:_CancelTransformTweens();
	self:_TweenPosition(self.Defaults.Position, 0.35);
	self:_TweenSize(self.Defaults.Size, 0.35);

	if self.Defaults.AspectRatio then
		local Constraint = EnsureAspectRatioConstraint(self.Frame);

		TweenManager.Play(Constraint, { AspectRatio = self.Defaults.AspectRatio }, 0.35);
	end

	return (self :: any) :: WindowHandle;
end

function WindowClass:Destroy(): ()
	self:_CancelTransformTweens();

	self._Janitor:Destroy();
end



function WindowManager.New(InterfaceRoot: Instance?, ClickSoundSource: (string | Sound)?): (WindowManagerObject)
	Ensurer.Rules({
		{ InterfaceRoot, 'Instance?' },
	});

	local ManagerJanitor = Janitor.New();
	local ManagerScope = Spawner.CreateScope();
	ManagerJanitor:Add(ManagerScope, 'Destroy');

	local InstanceObject = {
		_Root         = InterfaceRoot,
		_ClickSound   = ClickSoundSource or ResolveDefaultClickSound(InterfaceRoot),
		_Windows      = { },
		_ViewportSize = Vector2.new(1920, 1080),
		_Janitor      = ManagerJanitor,
		_Scope        = ManagerScope,
		_Destroyed    = false,
	};

	setmetatable(InstanceObject, WindowManager);

	if InterfaceRoot and InterfaceRoot:IsA('GuiBase2d') then
		InstanceObject._ViewportSize = InterfaceRoot.AbsoluteSize;

		ManagerJanitor:Add(InterfaceRoot:GetPropertyChangedSignal('AbsoluteSize'):Connect(function(): ()
			InstanceObject._ViewportSize = InterfaceRoot.AbsoluteSize;
		end), 'Disconnect');
	end

	return (InstanceObject :: any) :: WindowManagerObject;
end

function WindowManager:GetViewportSize(): (Vector2)
	if self._Root and self._Root:IsA('GuiBase2d') then
		return self._Root.AbsoluteSize;
	end

	return self._ViewportSize;
end

function WindowManager:RegisterWindow(WindowFrame: GuiObject, Configuration: WindowConfiguration?): (WindowHandle)
	Ensurer.Rules({
		{ WindowFrame, 'GuiObject', 'IsA' },
		{ Configuration, 'table?' },
	});

	local ResolvedConfiguration: WindowConfiguration = Configuration or { };
	local WindowJanitor = self._Janitor:CreateChild();
	local OpenedSignal = Signal.New();

	WindowJanitor:Add(OpenedSignal, 'Destroy');

	local DefaultPosition: UDim2 = WindowFrame.Position;

	if (DefaultPosition.Y.Scale >= 0.95) or (DefaultPosition.Y.Scale <= -0.5) then
		DefaultPosition = UDim2.fromScale(0.5, 0.5);
	end

	local CapturedDefaults: WindowDefaults = {
		Position    = DefaultPosition,
		Size        = WindowFrame.Size,
		AspectRatio = CaptureAspectRatio(WindowFrame),
	};

	local StateFolder = WindowFrame:FindFirstChild('State');
	local OpenedValue = StateFolder and StateFolder:FindFirstChild('Opened') or nil;
	local InitialOpened: boolean;

	if (ResolvedConfiguration.StartOpen ~= nil) then
		InitialOpened = ResolvedConfiguration.StartOpen;
	elseif OpenedValue and OpenedValue:IsA('BoolValue') then
		InitialOpened = OpenedValue.Value;
	else
		InitialOpened = WindowFrame.Visible and (WindowFrame.Position.Y.Scale < 0.95);
	end

	if not InitialOpened then
		WindowFrame.Visible = false;
		WindowFrame.Position = PositionPresets.OffscreenBottom;
	end

	local HandleObject = {
		Name                  = WindowFrame.Name,
		Frame                 = WindowFrame,
		Defaults              = CapturedDefaults,
		OpenedChanged         = OpenedSignal,
		_Manager              = self,
		_Configuration        = ResolvedConfiguration,
		_Janitor              = WindowJanitor,
		_Opened               = InitialOpened,
		_ProximityOpened      = false,
		_InProximity          = false,
		_DismissedInProximity = false,
		_Minimized            = false,
		_IsPeeking            = false,
		_IsDragging           = false,
		_PositionTween        = nil :: Tween?,
		_SizeTween            = nil :: Tween?,
		_LastPeekPosition     = nil :: UDim2?,
	};

	setmetatable(HandleObject, WindowClass);
	WindowJanitor:LinkToInstance(WindowFrame, true);

	if (ResolvedConfiguration.Draggable ~= false) then
		HandleObject:_BindDragging();
	end

	if (ResolvedConfiguration.Resizable ~= false) then
		HandleObject:_BindResizing();
	end

	if (ResolvedConfiguration.ParallaxBackground ~= false) then
		HandleObject:_BindParallaxBackground();
	end

	self._Windows[WindowFrame.Name] = HandleObject;
	self._Janitor:Add(HandleObject, 'Destroy', WindowFrame.Name);

	return (HandleObject :: any) :: WindowHandle;
end

function WindowManager:GetWindow(WindowName: string): (WindowHandle?)
	return self._Windows[WindowName];
end

function WindowManager:Open(WindowName: string): ()
	local Handle = self:GetWindow(WindowName);

	if Handle then
		Handle:Open(false);
	end
end

function WindowManager:Close(WindowName: string): ()
	local Handle = self:GetWindow(WindowName);

	if Handle then
		Handle:Close(false);
	end
end

function WindowManager:SetProximityPeek(WindowName: string, IsPeeking: boolean): ()
	local Handle = self:GetWindow(WindowName);

	if Handle then
		Handle:SetProximityPeek(IsPeeking);
	end
end

function WindowManager:RestoreDefaults(WindowName: string): ()
	local Handle = self:GetWindow(WindowName);

	if Handle then
		Handle:RestoreDefaults();
	end
end

function WindowManager:SwitchStyleState(WindowName: string, IsMinimized: boolean): ()
	local Handle = self:GetWindow(WindowName);

	if Handle then
		Handle:SetMinimized(IsMinimized);
	end
end

function WindowManager:ToggleSetting(
	Button:      GuiButton,
	StateGetter: ((string) -> (boolean))?,
	StateSetter: ((string, boolean) -> ())?
): ()
	Ensurer.Rules({
		{ Button, 'GuiButton', 'IsA' },
	});

	local SettingName: string = tostring(Button:GetAttribute('Value') or Button.Name);
	local CurrentValue: boolean = StateGetter and StateGetter(SettingName) or (Button:GetAttribute('Enabled') == true);
	local NextValue: boolean = not CurrentValue;

	local SliderFrame = Button:FindFirstChild('Slider');

	if SliderFrame then
		local LeftToggle = SliderFrame:FindFirstChild('Toggle Left');
		local RightToggle = SliderFrame:FindFirstChild('Toggle Right');
		local TargetColor: Color3 = NextValue and ColorPresets.ToggleEnabled or ColorPresets.ToggleDisabled;
		local TargetSize: UDim2 = NextValue and SizePresets.ToggleEnabled or SizePresets.ToggleDisabled;

		if LeftToggle and LeftToggle:IsA('GuiObject') then
			TweenManager.Play(LeftToggle, {
				BackgroundColor3 = TargetColor,
				Size             = TargetSize,
			}, 0.35);
		end

		if RightToggle and RightToggle:IsA('GuiObject') then
			TweenManager.Play(RightToggle, {
				BackgroundColor3 = TargetColor,
				Size             = TargetSize,
			}, 0.35);
		end
	end

	Button:SetAttribute('Enabled', NextValue);

	if StateSetter then
		StateSetter(SettingName, NextValue);
	end
end

function WindowManager:Notify(Title: string, Body: string, Duration: number?): ()
	if self._Destroyed then return end

	local Root = self._Root;
	local NotificationFrame = Root and Root:FindFirstChild('Notification', true) or nil;

	if not NotificationFrame or not NotificationFrame:IsA('GuiObject') then return end

	local Content = NotificationFrame:FindFirstChild('Content');
	local TitleLabel = Content and Content:FindFirstChild('Title', true) or nil;
	local BodyLabel = Content and Content:FindFirstChild('Body', true) or nil;

	if TitleLabel and TitleLabel:IsA('TextLabel') then
		Typewriter.StopTypewrite(TitleLabel);
	end

	if BodyLabel and BodyLabel:IsA('TextLabel') then
		Typewriter.StopTypewrite(BodyLabel);
	end

	NotificationFrame.Visible = true;

	local DisplayDuration: number = Duration or 5.0;
	local NotificationScope = self._Scope:CreateChild();
	self._Janitor:Add(NotificationScope, 'Destroy', 'ActiveNotification');

	local NotificationChain: any = NotificationScope:Spawn(function(): () end);

	if TitleLabel and TitleLabel:IsA('TextLabel') then
		NotificationChain = NotificationChain:Then(function(): (any)
			return NotificationScope:Track(Typewriter.TypewriteAsynchronously(TitleLabel, Title, 0.01));
		end);
	end

	if BodyLabel and BodyLabel:IsA('TextLabel') then
		NotificationChain = NotificationChain:Then(function(): (any)
			return NotificationScope:Track(Typewriter.TypewriteAsynchronously(BodyLabel, Body, 0.01));
		end);
	end

	NotificationChain:Then(function(): (any)
		return NotificationScope:Delay(DisplayDuration);
	end):Then(function(): ()
		if not self._Destroyed and NotificationFrame.Parent then
			NotificationFrame.Visible = false;
		end
	end);
end

function WindowManager:Locate(LocationLines: { string }): ()
	if self._Destroyed or (#LocationLines == 0) then return end

	local Root = self._Root;
	local LocationFrame = Root and Root:FindFirstChild('Location', true) or nil;

	if not LocationFrame or not LocationFrame:IsA('GuiObject') then return end

	LocationFrame.Visible = true;

	local TitleLabel = LocationFrame:FindFirstChild('Title', true);
	local BodyLabel = LocationFrame:FindFirstChild('Body', true);

	local LocationScope = self._Scope:CreateChild();
	self._Janitor:Add(LocationScope, 'Destroy', 'ActiveLocation');

	local Pairs: { { Title: string, Body: string } } = { };

	for Index: number = 1, #LocationLines, 2 do
		table.insert(Pairs, {
			Title = LocationLines[Index] or '',
			Body  = LocationLines[Index + 1] or '',
		});
	end

	LocationScope:Track(Spawner.Batch(
		Pairs,
		function(Entry: { Title: string, Body: string }): ()
			if self._Destroyed or not LocationFrame.Parent then return end

			if TitleLabel and TitleLabel:IsA('TextLabel') then
				TitleLabel.Text = Entry.Title;
			end

			if BodyLabel and BodyLabel:IsA('TextLabel') then
				BodyLabel.Text = Entry.Body;
			end
		end,
		{
			StaggerSeconds = 1.5,
		}
	)):Then(function(): (any)
		return LocationScope:Delay(1.5);
	end):Then(function(): ()
		if not self._Destroyed and LocationFrame.Parent then
			LocationFrame.Visible = false;
		end
	end);
end

function WindowManager:BindButton(
	Button:        GuiButton,
	ActionName:    string?,
	WindowName:    string?,
	ActionHandler: ((string, string, { any }) -> ())?
): ()
	Ensurer.Rules({
		{ Button, 'GuiButton', 'IsA' },
	});

	local ResolvedWindow: string = WindowName or FindAncestorWindowName(Button, self._Windows) or '';
	local ResolvedAction: string = ActionName or tostring(Button:GetAttribute('Event') or 'Open');

	local ButtonJanitor = self._Janitor:CreateChild(Button);

	ButtonJanitor:LinkToInstance(Button, true);

	local function TriggerAction(): ()
		TweenManager.Resize(Button, 1.0);

		if self._ClickSound then
			SoundManager.PlayOneShot(self._ClickSound, { Bus = 'Interface' });
		end

		if (ResolvedAction == 'Open') then
			self:Open(ResolvedWindow);
		elseif (ResolvedAction == 'Close') then
			self:Close(ResolvedWindow);
		elseif (ResolvedAction == 'RestoreDefaults') then
			self:RestoreDefaults(ResolvedWindow);
		elseif (ResolvedAction == 'StyleMinimize') then
			self:SwitchStyleState(ResolvedWindow, true);
		elseif (ResolvedAction == 'StyleMaximize') then
			self:SwitchStyleState(ResolvedWindow, false);
		elseif ActionHandler then
			local Arguments: { any } = { };

			for Index: number = 0, 16 do
				local ArgumentValue: any = Button:GetAttribute(`Argument{Index}`);

				if (ArgumentValue == nil) then break end

				table.insert(Arguments, ArgumentValue);
			end

			ActionHandler(ResolvedWindow, ResolvedAction, Arguments);
		end
	end

	ButtonJanitor:Add(Button.MouseEnter:Connect(function(): ()
		TweenManager.Resize(Button, 1.1);
		TweenManager.Rotate(Button, 22.5, 0.2);
	end), 'Disconnect');

	ButtonJanitor:Add(Button.MouseLeave:Connect(function(): ()
		TweenManager.Resize(Button, 1.0);
	end), 'Disconnect');

	ButtonJanitor:Add(Button.MouseButton1Down:Connect(function(): ()
		TweenManager.Resize(Button, 0.9);
	end), 'Disconnect');

	ButtonJanitor:Add(Button.MouseButton1Up:Connect(function(): ()
		TweenManager.Resize(Button, 1.0);
	end), 'Disconnect');

	ButtonJanitor:Add(Button.Activated:Connect(TriggerAction), 'Disconnect');
end

function WindowManager:GetWindows(): ({ [string]: WindowHandle })
	return table.clone(self._Windows);
end

function WindowManager:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self._Janitor:Destroy();
	table.clear(self._Windows);
end

Nester.AttachClassIndex(WindowClass, {
	ComputedProperties = {
		Opened = function(Target: any): (boolean)
			return (Target._Opened == true);
		end,
		Minimized = function(Target: any): (boolean)
			return (Target._Minimized == true);
		end,
		Dragging = function(Target: any): (boolean)
			return (Target._IsDragging == true);
		end,
		Peeking = function(Target: any): (boolean)
			return (Target._IsPeeking == true);
		end,
	},
});



return WindowManager;