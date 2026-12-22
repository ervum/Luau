--!strict

---> OOP Window Manager upgraded from GUIManager: per-window Janitor lifecycle, fixed ZIndex sorting, Vector2 parallax fix, viewport-aware resizing, cursor-offset dragging, double-click RestoreDefaults, and drag-to-open ProximityGUI bottom-peek drawers.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;
local AdaptedFolder: Instance = RootFolder:FindFirstChild('Adapted') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Types = require(SharedFolder:FindFirstChild('Types') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Signal = require(UtilityFolder:FindFirstChild('Signal') :: ModuleScript);
local TweenManager = require((script.Parent :: Instance):FindFirstChild('TweenManager') :: ModuleScript);

local TypewriterModule: Instance? = AdaptedFolder:FindFirstChild('Typewriter');
local Typewrite: any? = TypewriterModule and require(TypewriterModule :: ModuleScript) or nil;



local RS: RunService = (Services.RS);
local S: SoundService = (Services.S);
local TS: TweenService = (Services.TS);
local UIS: UserInputService = (Services.UIS);

export type WindowHandle = {
	Name:            string,
	Frame:           GuiObject,
	Defaults:        Types.WindowDefaults,
	OpenedChanged:   Signal.SignalObject<boolean>,
	Open:            ((self: WindowHandle) -> ()),
	Close:           ((self: WindowHandle) -> ()),
	SetMinimized:    ((self: WindowHandle, IsMinimized: boolean) -> ()),
	RestoreDefaults: ((self: WindowHandle) -> ()),
	SetProximityPeek: ((self: WindowHandle, IsPeeking: boolean) -> ()),
	Focus:           ((self: WindowHandle) -> ()),
	Destroy:         ((self: WindowHandle) -> ()),
};

export type WindowManagerObject = {
	RegisterWindow:   ((self: WindowManagerObject, WindowFrame: GuiObject, Config: Types.WindowConfig?) -> (WindowHandle)),
	GetWindow:        ((self: WindowManagerObject, WindowName: string) -> (WindowHandle?)),
	Open:             ((self: WindowManagerObject, WindowName: string) -> ()),
	Close:            ((self: WindowManagerObject, WindowName: string) -> ()),
	SetProximityPeek: ((self: WindowManagerObject, WindowName: string, IsPeeking: boolean) -> ()),
	RestoreDefaults:  ((self: WindowManagerObject, WindowName: string) -> ()),
	SwitchStyleState: ((self: WindowManagerObject, WindowName: string, IsMinimized: boolean) -> ()),
	ToggleSetting:    ((self: WindowManagerObject, Button: GuiButton, StateGetter: ((string) -> (boolean))?, StateSetter: ((string, boolean) -> ())?) -> ()),
	Notify:           ((self: WindowManagerObject, Title: string, Body: string, Duration: number?) -> ()),
	Locate:           ((self: WindowManagerObject, LocationLines: { [number?]: string }) -> ()),
	BindButton:       ((self: WindowManagerObject, Button: GuiButton, ActionName: string?, WindowName: string?, ActionHandler: ((string, string, { [number?]: any }) -> ())?) -> ()),
	Destroy:          ((self: WindowManagerObject) -> ()),
};

local DefaultDoubleClickWindow: number = 0.30;
local DefaultPeekPixels: number = 46;
local DefaultDragOpenDelta: number = 64;

local TweenSettingsPosition: { [number?]: { Position: UDim2 } } = {
	{ Position = UDim2.fromScale(0.0, 0.5) },
	{ Position = UDim2.fromScale(1.0, 0.5) },
	{ Position = UDim2.fromScale(0.5, -0.065) },
	{ Position = UDim2.fromScale(0.5, 2.0) },
	{ Position = UDim2.fromScale(0.5, 0.5) },
	{ Position = UDim2.fromScale(1.5, 0.5) },
	{ Position = UDim2.fromScale(0.5, 1.5) },
	{ Position = UDim2.fromScale(0.5, -1.0) },
};

local TweenSettingsSize: { [number?]: { Size: UDim2 } } = {
	{ Size = UDim2.fromScale(0.3, 1.5) },
	{ Size = UDim2.fromScale(0.15, 1.5) },
	{ Size = UDim2.fromScale(0.2, 0.05) },
	{ Size = UDim2.fromScale(1.0, 1.0) },
	{ Size = UDim2.fromScale(0.0, 1.0) },
	{ Size = UDim2.fromScale(1.0, 0.0) },
	{ Size = UDim2.fromScale(0.0, 0.0) },
};

local TweenSettingsColor: { [number?]: { BackgroundColor3: Color3 } } = {
	{ BackgroundColor3 = Color3.fromRGB(120, 225, 205) },
	{ BackgroundColor3 = Color3.fromRGB(185, 135, 225) },
};

local WindowClass: { [string?]: any } = { };
WindowClass.__index = WindowClass;

local WindowManager: { [string?]: any } = { };
WindowManager.__index = WindowManager;



local function CaptureAspectRatio(WindowFrame: GuiObject): (number?)
	local Constraint: Instance? = WindowFrame:FindFirstChildOfClass('UIAspectRatioConstraint');

	if (Constraint and Constraint:IsA('UIAspectRatioConstraint')) then
		return (Constraint.AspectRatio);
	end

	return nil;
end

local function EnsureAspectRatioConstraint(WindowFrame: GuiObject): (UIAspectRatioConstraint)
	local Existing: Instance? = WindowFrame:FindFirstChildOfClass('UIAspectRatioConstraint');

	if (Existing and Existing:IsA('UIAspectRatioConstraint')) then
		return Existing;
	end

	local Created: UIAspectRatioConstraint = Instance.new('UIAspectRatioConstraint');
	local CurrentAbs: Vector2 = (WindowFrame.AbsoluteSize);
	Created.AspectRatio = ((CurrentAbs.Y) > 0.0) and ((CurrentAbs.X) / (CurrentAbs.Y)) or 1.5;
	Created.Parent = WindowFrame;

	return Created;
end

local function FindAncestorWindowName(StartInstance: Instance, WindowMap: { [string?]: WindowHandle }): (string?)
	local AttributeWindow: any = StartInstance:GetAttribute('WindowName');

	if (typeof(AttributeWindow) == 'string') then
		return AttributeWindow;
	end

	local Cursor: Instance? = (StartInstance.Parent);

	while Cursor do
		if (WindowMap[Cursor.Name]) then
			return (Cursor.Name);
		end

		Cursor = (Cursor.Parent);
	end

	return nil;
end

local function PlayClickSound(SoundParent: Instance?): ()
	local SoundPool: Instance = SoundParent or S;
	local ClickSound: Instance? = SoundPool:FindFirstChild('Click', true);

	if (ClickSound and ClickSound:IsA('Sound')) then
		ClickSound:Play();
	end
end



function WindowClass:_SyncZOrder(Prioritize: boolean): ()
	local Manager: any = (self._Manager);
	local AllWindows: { [string?]: any } = (Manager._Windows);
	local Ordered: { [number?]: any } = { };

	for CandidateName: string?, CandidateWindow: any in AllWindows do
		if (CandidateName ~= (self.Name)) then
			table.insert(Ordered, CandidateWindow);
		end
	end

	table.sort(Ordered, function(First: any, Second: any): (boolean)
		return ((First.Frame.ZIndex) < (Second.Frame.ZIndex));
	end);

	local BaseZ: number = 5;

	for i: number, OtherWindow: any in Ordered do
		OtherWindow.Frame.ZIndex = (BaseZ + i - 1);
	end

	if Prioritize then
		self.Frame.ZIndex = (BaseZ + #Ordered);
	else
		self.Frame.ZIndex = (BaseZ - 1);
	end
end

function WindowClass:_BindDragging(): ()
	local HandlersFolder: Instance? = (self.Frame):FindFirstChild('Handlers');
	local DragHandle: Instance? = HandlersFolder and HandlersFolder:FindFirstChild('Dragger Button') or (self.Frame):FindFirstChild('DragHandle', true);

	if (not DragHandle or not DragHandle:IsA('GuiButton')) then return end

	local JanitorRef: Janitor.JanitorObject = (self._Janitor);
	local ContentFolder: Instance? = (self.Frame):FindFirstChild('Content');
	local StaticFrame: Instance? = ContentFolder and ContentFolder:FindFirstChild('Static') or nil;
	local DraggerIndicator: Instance? = StaticFrame and StaticFrame:FindFirstChild('Dragger') or nil;
	local CanvasGroup: Instance? = (self.Frame):FindFirstChild('CanvasGroup');
	local Background: Instance? = CanvasGroup and CanvasGroup:FindFirstChild('Background') or nil;

	local IsDragging: boolean = false;
	local LastClickTime: number = 0.0;
	local DragStepConnection: RBXScriptConnection? = nil;
	local InputEndedConnection: RBXScriptConnection? = nil;

	local function SetDragVisuals(ImageTransparency: number, IndicatorWidth: number): ()
		if (Background and Background:IsA('ImageLabel')) then
			TS:Create(Background, TweenManager.NewTweenInfo(0.25), { ImageTransparency = ImageTransparency }):Play();
		end

		if (DraggerIndicator and DraggerIndicator:IsA('GuiObject')) then
			TS:Create(DraggerIndicator, TweenManager.NewTweenInfo(0.25), { Size = UDim2.fromScale(IndicatorWidth, 0.04) }):Play();
		end
	end

	local function EndDrag(): ()
		if not IsDragging then return end

		IsDragging = false;

		if DragStepConnection then
			DragStepConnection:Disconnect();
			DragStepConnection = nil;
		end

		if InputEndedConnection then
			InputEndedConnection:Disconnect();
			InputEndedConnection = nil;
		end

		SetDragVisuals(0.3, 0.05);

		if (self._IsPeeking) then
			local DragStartMouseY: number = (self._DragStartPointerY) or 0.0;
			local EndMouseY: number = (UIS:GetMouseLocation().Y);
			local Threshold: number = (self._Config.OpenDragThreshold) or DefaultDragOpenDelta;

			if ((DragStartMouseY - EndMouseY) >= Threshold) then
				self:Open();
			elseif ((EndMouseY - DragStartMouseY) >= (Threshold * 0.6)) then
				self:Close();
			else
				self:SetProximityPeek(true);
			end
		end
	end

	JanitorRef:Add((DragHandle :: GuiButton).MouseEnter:Connect(function(): ()
		SetDragVisuals(0.5, 0.2);
	end), 'Disconnect');

	JanitorRef:Add((DragHandle :: GuiButton).MouseLeave:Connect(function(): ()
		if not IsDragging then
			SetDragVisuals(0.3, 0.05);
		end
	end), 'Disconnect');

	JanitorRef:Add((DragHandle :: GuiButton).MouseButton1Down:Connect(function(): ()
		self:Focus();

		local Now: number = os.clock();
		local DoubleClickEnabled: boolean = ((self._Config.DoubleClickRestore) ~= false);

		if (DoubleClickEnabled and ((Now - LastClickTime) <= DefaultDoubleClickWindow)) then
			LastClickTime = 0.0;
			self:RestoreDefaults();

			return;
		end

		LastClickTime = Now;

		local ScreenSize: Vector2 = (self._Manager):GetViewportSize();
		local PointerPos: Vector2 = UIS:GetMouseLocation();
		local GrabOffset: Vector2 = (PointerPos - ((self.Frame.AbsolutePosition) + ((self.Frame.AbsoluteSize) * (self.Frame.AnchorPoint))));

		self._DragStartPointerY = (PointerPos.Y);
		IsDragging = true;

		if DragStepConnection then
			DragStepConnection:Disconnect();
		end

		DragStepConnection = RS.RenderStepped:Connect(function(): ()
			if not IsDragging then return end

			local CurrentPointer: Vector2 = UIS:GetMouseLocation();
			local CurrentViewport: Vector2 = (self._Manager):GetViewportSize();

			if ((CurrentViewport.X <= 0.0) or (CurrentViewport.Y <= 0.0)) then return end

			local TargetCenter: Vector2 = (CurrentPointer - GrabOffset);
			local TargetXScale: number = math.clamp(((TargetCenter.X) / (CurrentViewport.X)), 0.05, 0.95);
			local TargetYScale: number = math.clamp(((TargetCenter.Y) / (CurrentViewport.Y)), 0.05, 0.95);

			TS:Create(
				self.Frame,
				TweenManager.NewTweenInfo(0.08),
				{ Position = UDim2.fromScale(TargetXScale, TargetYScale) }
			):Play();

			SetDragVisuals(0.5, 0.2);
		end);

		if InputEndedConnection then
			InputEndedConnection:Disconnect();
		end

		InputEndedConnection = UIS.InputEnded:Connect(function(InputObject: InputObject): ()
			if (((InputObject.UserInputType) == (Enum.UserInputType.MouseButton1)) or ((InputObject.UserInputType) == (Enum.UserInputType.Touch))) then
				EndDrag();
			end
		end);

		JanitorRef:Add(DragStepConnection :: RBXScriptConnection, 'Disconnect', 'ActiveDragStep');
		JanitorRef:Add(InputEndedConnection :: RBXScriptConnection, 'Disconnect', 'ActiveDragEnd');
	end), 'Disconnect');
end

function WindowClass:_BindResizing(): ()
	local HandlersFolder: Instance? = (self.Frame):FindFirstChild('Handlers');
	local ResizersFolder: Instance? = HandlersFolder and HandlersFolder:FindFirstChild('Resizers') or nil;

	if not ResizersFolder then return end

	local JanitorRef: Janitor.JanitorObject = (self._Janitor);
	local CanvasGroup: Instance? = (self.Frame):FindFirstChild('CanvasGroup');
	local Background: Instance? = CanvasGroup and CanvasGroup:FindFirstChild('Background') or nil;
	local CornersFolder: Instance? = (self.Frame):FindFirstChild('Corners');
	local MinScale: Vector2 = (self._Config.MinSize) or Vector2.new(0.2, 0.2);
	local MaxScale: Vector2 = (self._Config.MaxSize) or Vector2.new(0.95, 0.95);

	local function SetResizeVisuals(ImageTransparency: number, Thickness: number): ()
		if (Background and Background:IsA('ImageLabel')) then
			TS:Create(Background, TweenManager.NewTweenInfo(0.25), { ImageTransparency = ImageTransparency }):Play();
		end

		if CornersFolder then
			for _: number, Corner: Instance in CornersFolder:GetChildren() do
				local Wrapper: Instance? = Corner:FindFirstChild('Wrapper');
				local Fill: Instance? = Wrapper and Wrapper:FindFirstChild('Fill') or nil;
				local Stroke: Instance? = Fill and Fill:FindFirstChildOfClass('UIStroke') or nil;

				if (Stroke and Stroke:IsA('UIStroke')) then
					TS:Create(Stroke, TweenManager.NewTweenInfo(0.25), { Thickness = Thickness }):Play();
				end
			end
		end
	end

	for _: number, HandleButton: Instance in ResizersFolder:GetChildren() do
		if not HandleButton:IsA('GuiButton') then continue end

		local IsResizing: boolean = false;
		local StepConnection: RBXScriptConnection? = nil;
		local EndConnection: RBXScriptConnection? = nil;

		local function FinishResize(): ()
			if not IsResizing then return end

			IsResizing = false;

			if StepConnection then
				StepConnection:Disconnect();
				StepConnection = nil;
			end

			if EndConnection then
				EndConnection:Disconnect();
				EndConnection = nil;
			end

			EnsureAspectRatioConstraint(self.Frame);
			SetResizeVisuals(0.3, 3.0);
		end

		JanitorRef:Add(HandleButton.MouseEnter:Connect(function(): ()
			SetResizeVisuals(0.5, 5.0);
		end), 'Disconnect');

		JanitorRef:Add(HandleButton.MouseLeave:Connect(function(): ()
			if not IsResizing then
				SetResizeVisuals(0.3, 3.0);
			end
		end), 'Disconnect');

		JanitorRef:Add(HandleButton.MouseButton1Down:Connect(function(): ()
			self:Focus();

			local ExistingConstraint: Instance? = (self.Frame):FindFirstChildOfClass('UIAspectRatioConstraint');

			if ExistingConstraint then
				ExistingConstraint:Destroy();
			end

			IsResizing = true;

			StepConnection = RS.RenderStepped:Connect(function(): ()
				if not IsResizing then return end

				local Viewport: Vector2 = (self._Manager):GetViewportSize();

				if ((Viewport.X <= 0.0) or (Viewport.Y <= 0.0)) then return end

				local Pointer: Vector2 = UIS:GetMouseLocation();
				local Center: Vector2 = ((self.Frame.AbsolutePosition) + ((self.Frame.AbsoluteSize) * 0.5));
				local HalfW: number = math.abs((Pointer.X) - (Center.X));
				local HalfH: number = math.abs((Pointer.Y) - (Center.Y));

				local ScaleX: number = math.clamp(((HalfW * 2.0) / (Viewport.X)), (MinScale.X), (MaxScale.X));
				local ScaleY: number = math.clamp(((HalfH * 2.0) / (Viewport.Y)), (MinScale.Y), (MaxScale.Y));

				TS:Create(
					self.Frame,
					TweenManager.NewTweenInfo(0.08),
					{ Size = UDim2.fromScale(ScaleX, ScaleY) }
				):Play();

				SetResizeVisuals(0.5, 5.0);
			end);

			EndConnection = UIS.InputEnded:Connect(function(InputObject: InputObject): ()
				if (((InputObject.UserInputType) == (Enum.UserInputType.MouseButton1)) or ((InputObject.UserInputType) == (Enum.UserInputType.Touch))) then
					FinishResize();
				end
			end);

			JanitorRef:Add(StepConnection :: RBXScriptConnection, 'Disconnect', `ResizeStep_{(HandleButton.Name)}`);
			JanitorRef:Add(EndConnection :: RBXScriptConnection, 'Disconnect', `ResizeEnd_{(HandleButton.Name)}`);
		end), 'Disconnect');
	end
end

function WindowClass:_BindParallaxBackground(): ()
	local CanvasGroup: Instance? = (self.Frame):FindFirstChild('CanvasGroup');
	local Background: Instance? = CanvasGroup and CanvasGroup:FindFirstChild('Background') or nil;

	if (not Background or not Background:IsA('GuiObject')) then return end

	local JanitorRef: Janitor.JanitorObject = (self._Janitor);
	local BasePosition: UDim2 = (Background.Position);

	local Connection: RBXScriptConnection = (self.Frame).MouseMoved:Connect(function(MouseX: number, MouseY: number): ()
		local FrameAbsSize: Vector2 = (self.Frame.AbsoluteSize);

		if ((FrameAbsSize.X <= 0.0) or (FrameAbsSize.Y <= 0.0)) then return end

		local Center: Vector2 = ((self.Frame.AbsolutePosition) + (FrameAbsSize * 0.5));
		local DeltaX: number = (((Center.X) - MouseX) / (FrameAbsSize.X));
		local DeltaY: number = (((Center.Y) - MouseY) / (FrameAbsSize.Y));

		local LimitX: number = math.abs((((Background :: GuiObject).Size.X.Scale) - 1.0) * 0.5);
		local LimitY: number = math.abs((((Background :: GuiObject).Size.Y.Scale) - 1.0) * 0.5);

		local ClampedX: number = math.clamp(DeltaX, -LimitX, LimitX);
		local ClampedY: number = math.clamp(DeltaY, -LimitY, LimitY);

		TS:Create(
			Background :: GuiObject,
			TweenManager.NewTweenInfo(0.18),
			{ Position = (BasePosition + UDim2.fromScale(ClampedX, ClampedY)) }
		):Play();
	end);

	JanitorRef:Add(Connection, 'Disconnect');
end

function WindowClass:Focus(): ()
	self:_SyncZOrder(true);
end

function WindowClass:Open(): ()
	self:Focus();
	self._IsPeeking = false;
	self._Opened = true;

	local StateFolder: Instance? = (self.Frame):FindFirstChild('State');
	local OpenedValue: Instance? = StateFolder and StateFolder:FindFirstChild('Opened') or nil;

	if (OpenedValue and OpenedValue:IsA('BoolValue')) then
		OpenedValue.Value = true;
	end

	if not (self.Frame.Visible) then
		self.Frame.Position = (TweenSettingsPosition[4] :: any).Position;
		self.Frame.Visible = true;
	end

	TS:Create(
		self.Frame,
		TweenManager.NewTweenInfo(0.45),
		{ Position = (self.Defaults.Position) }
	):Play();

	(self.OpenedChanged :: Signal.SignalObject<boolean>):Fire(true);
end

function WindowClass:Close(): ()
	self._IsPeeking = false;
	self._Opened = false;

	local StateFolder: Instance? = (self.Frame):FindFirstChild('State');
	local OpenedValue: Instance? = StateFolder and StateFolder:FindFirstChild('Opened') or nil;

	if (OpenedValue and OpenedValue:IsA('BoolValue')) then
		OpenedValue.Value = false;
	end

	if not (self.Frame.Visible) then
		self:_SyncZOrder(false);
		(self.OpenedChanged :: Signal.SignalObject<boolean>):Fire(false);

		return;
	end

	local CloseTween: Tween = TS:Create(
		self.Frame,
		TweenManager.NewTweenInfo(0.45),
		TweenSettingsPosition[4]
	);

	CloseTween:Play();
	CloseTween.Completed:Once(function(): ()
		if not (self._Opened or self._IsPeeking) then
			self.Frame.Visible = false;
			self:_SyncZOrder(false);
		end
	end);

	(self.OpenedChanged :: Signal.SignalObject<boolean>):Fire(false);
end

function WindowClass:SetProximityPeek(IsPeeking: boolean): ()
	if IsPeeking then
		if (self._Opened) then return end

		self:Focus();
		self._IsPeeking = true;
		self.Frame.Visible = true;

		local PeekPixels: number = (self._Config.PeekOffsetPixels) or DefaultPeekPixels;
		local FrameHeight: number = math.max((self.Frame.AbsoluteSize.Y), 160.0);
		local PeekYOffset: number = (math.floor(FrameHeight * (self.Frame.AnchorPoint.Y)) - PeekPixels);

		TS:Create(
			self.Frame,
			TweenManager.NewTweenInfo(0.35),
			{ Position = UDim2.new(0.5, 0, 1.0, PeekYOffset) }
		):Play();
	else
		self._IsPeeking = false;

		if not (self._Opened) then
			self:Close();
		end
	end
end

function WindowClass:SetMinimized(IsMinimized: boolean): ()
	self:Focus();
	self._Minimized = IsMinimized;

	local StateFolder: Instance? = (self.Frame):FindFirstChild('State');
	local MinimizedValue: Instance? = StateFolder and StateFolder:FindFirstChild('Minimized') or nil;

	if (MinimizedValue and MinimizedValue:IsA('BoolValue')) then
		MinimizedValue.Value = IsMinimized;
	end

	local TargetSize: UDim2 = IsMinimized and ((TweenSettingsSize[3] :: any).Size) or (self.Defaults.Size);
	local TargetPosition: UDim2 = IsMinimized and ((TweenSettingsPosition[3] :: any).Position) or (self.Defaults.Position);

	TS:Create(
		self.Frame,
		TweenManager.NewTweenInfo(0.4),
		{
			Size     = TargetSize,
			Position = TargetPosition,
		}
	):Play();
end

function WindowClass:RestoreDefaults(): ()
	self:Focus();
	self._IsPeeking = false;
	self._Minimized = false;

	local StateFolder: Instance? = (self.Frame):FindFirstChild('State');
	local MinimizedValue: Instance? = StateFolder and StateFolder:FindFirstChild('Minimized') or nil;

	if (MinimizedValue and MinimizedValue:IsA('BoolValue')) then
		MinimizedValue.Value = false;
	end

	TS:Create(
		self.Frame,
		TweenManager.NewTweenInfo(0.35),
		{
			Position = (self.Defaults.Position),
			Size     = (self.Defaults.Size),
		}
	):Play();

	if (self.Defaults.AspectRatio) then
		local Constraint: UIAspectRatioConstraint = EnsureAspectRatioConstraint(self.Frame);

		TS:Create(
			Constraint,
			TweenManager.NewTweenInfo(0.35),
			{ AspectRatio = (self.Defaults.AspectRatio :: number) }
		):Play();
	end
end

function WindowClass:Destroy(): ()
	(self._Janitor :: Janitor.JanitorObject):Destroy();
end



function WindowManager.new(InterfaceRoot: Instance?): (WindowManagerObject)
	local ManagerJanitor: Janitor.JanitorObject = Janitor.new();

	local InstanceObject: { [string?]: any } = {
		_Root         = InterfaceRoot,
		_Windows      = { },
		_ViewportSize = Vector2.new(1920, 1080),
		_Janitor      = ManagerJanitor,
		_Destroyed    = false,
	};

	setmetatable(InstanceObject, WindowManager);

	if (InterfaceRoot and InterfaceRoot:IsA('GuiBase2d')) then
		InstanceObject._ViewportSize = (InterfaceRoot.AbsoluteSize);

		ManagerJanitor:Add(InterfaceRoot:GetPropertyChangedSignal('AbsoluteSize'):Connect(function(): ()
			InstanceObject._ViewportSize = ((InterfaceRoot :: GuiBase2d).AbsoluteSize);
		end), 'Disconnect');
	end

	return (InstanceObject :: any) :: WindowManagerObject;
end

function WindowManager:GetViewportSize(): (Vector2)
	if ((self._Root) and (self._Root):IsA('GuiBase2d')) then
		return ((self._Root :: GuiBase2d).AbsoluteSize);
	end

	return (self._ViewportSize);
end

function WindowManager:RegisterWindow(WindowFrame: GuiObject, Config: Types.WindowConfig?): (WindowHandle)
	local ResolvedConfig: Types.WindowConfig = Config or { };
	local WindowJanitor: Janitor.JanitorObject = Janitor.new();
	local OpenedSignal: Signal.SignalObject<boolean> = Signal.new();

	WindowJanitor:Add(OpenedSignal, 'Destroy');

	local CapturedDefaults: Types.WindowDefaults = {
		Position    = (WindowFrame.Position),
		Size        = (WindowFrame.Size),
		AspectRatio = CaptureAspectRatio(WindowFrame),
	};

	local HandleObject: { [string?]: any } = {
		Name          = (WindowFrame.Name),
		Frame         = WindowFrame,
		Defaults      = CapturedDefaults,
		OpenedChanged = OpenedSignal,
		_Manager      = self,
		_Config       = ResolvedConfig,
		_Janitor      = WindowJanitor,
		_Opened       = (WindowFrame.Visible),
		_Minimized    = false,
		_IsPeeking    = false,
	};

	setmetatable(HandleObject, WindowClass);
	WindowJanitor:LinkToInstance(WindowFrame, true);

	if ((ResolvedConfig.Draggable) ~= false) then
		HandleObject:_BindDragging();
	end

	if ((ResolvedConfig.Resizable) ~= false) then
		HandleObject:_BindResizing();
	end

	if ((ResolvedConfig.ParallaxBackground) ~= false) then
		HandleObject:_BindParallaxBackground();
	end

	self._Windows[WindowFrame.Name] = HandleObject;
	(self._Janitor :: Janitor.JanitorObject):Add(HandleObject, 'Destroy', WindowFrame.Name);

	return (HandleObject :: any) :: WindowHandle;
end

function WindowManager:GetWindow(WindowName: string): (WindowHandle?)
	return (self._Windows[WindowName]);
end

function WindowManager:Open(WindowName: string): ()
	local Handle: WindowHandle? = self:GetWindow(WindowName);

	if Handle then
		Handle:Open();
	end
end

function WindowManager:Close(WindowName: string): ()
	local Handle: WindowHandle? = self:GetWindow(WindowName);

	if Handle then
		Handle:Close();
	end
end

function WindowManager:SetProximityPeek(WindowName: string, IsPeeking: boolean): ()
	local Handle: WindowHandle? = self:GetWindow(WindowName);

	if Handle then
		Handle:SetProximityPeek(IsPeeking);
	end
end

function WindowManager:RestoreDefaults(WindowName: string): ()
	local Handle: WindowHandle? = self:GetWindow(WindowName);

	if Handle then
		Handle:RestoreDefaults();
	end
end

function WindowManager:SwitchStyleState(WindowName: string, IsMinimized: boolean): ()
	local Handle: WindowHandle? = self:GetWindow(WindowName);

	if Handle then
		Handle:SetMinimized(IsMinimized);
	end
end

function WindowManager:ToggleSetting(
	Button:      GuiButton,
	StateGetter: ((string) -> (boolean))?,
	StateSetter: ((string, boolean) -> ())?
): ()
	local SettingName: string = tostring(Button:GetAttribute('Value') or (Button.Name));
	local CurrentValue: boolean = StateGetter and StateGetter(SettingName) or (Button:GetAttribute('Enabled') == true);
	local NextValue: boolean = not CurrentValue;

	local SliderFrame: Instance? = Button:FindFirstChild('Slider');

	if SliderFrame then
		local LeftToggle: Instance? = SliderFrame:FindFirstChild('Toggle Left');
		local RightToggle: Instance? = SliderFrame:FindFirstChild('Toggle Right');
		local PaletteIndex: number = NextValue and 1 or 2;
		local Info: TweenInfo = TweenManager.NewTweenInfo(0.35);

		if (LeftToggle and LeftToggle:IsA('GuiObject')) then
			TS:Create(LeftToggle, Info, TweenSettingsColor[PaletteIndex]):Play();
			TS:Create(LeftToggle, Info, TweenSettingsSize[PaletteIndex]):Play();
		end

		if (RightToggle and RightToggle:IsA('GuiObject')) then
			TS:Create(RightToggle, Info, TweenSettingsColor[PaletteIndex]):Play();
			TS:Create(RightToggle, Info, TweenSettingsSize[PaletteIndex]):Play();
		end
	end

	Button:SetAttribute('Enabled', NextValue);

	if StateSetter then
		StateSetter(SettingName, NextValue);
	end
end

function WindowManager:Notify(Title: string, Body: string, Duration: number?): ()
	local Root: Instance? = (self._Root);
	local Notification: Instance? = Root and Root:FindFirstChild('Notification', true) or nil;

	if (not Notification or not Notification:IsA('GuiObject') or (Notification :: GuiObject).Visible) then return end

	local NotificationFrame: GuiObject = Notification :: GuiObject;
	NotificationFrame.Visible = true;

	local Content: Instance? = NotificationFrame:FindFirstChild('Content');
	local TitleLabel: Instance? = Content and Content:FindFirstChild('Title', true) or nil;
	local BodyLabel: Instance? = Content and Content:FindFirstChild('Body', true) or nil;

	if (TitleLabel and TitleLabel:IsA('TextLabel')) then
		if (Typewrite and Typewrite.Initialize) then
			Typewrite.Initialize(TitleLabel, Title, 0.01);
		else
			TitleLabel.Text = Title;
		end
	end

	if (BodyLabel and BodyLabel:IsA('TextLabel')) then
		if (Typewrite and Typewrite.Initialize) then
			Typewrite.Initialize(BodyLabel, Body, 0.01);
		else
			BodyLabel.Text = Body;
		end
	end

	task.delay(Duration or 5.0, function(): ()
		NotificationFrame.Visible = false;
	end);
end

function WindowManager:Locate(LocationLines: { [number?]: string }): ()
	local Root: Instance? = (self._Root);
	local LocationFrame: Instance? = Root and Root:FindFirstChild('Location', true) or nil;

	if (not LocationFrame or not LocationFrame:IsA('GuiObject') or (LocationFrame :: GuiObject).Visible) then return end

	local FrameObj: GuiObject = LocationFrame :: GuiObject;
	FrameObj.Visible = true;

	local TitleLabel: Instance? = FrameObj:FindFirstChild('Title', true);
	local BodyLabel: Instance? = FrameObj:FindFirstChild('Body', true);

	for i: number = 1, #LocationLines, 2 do
		if (TitleLabel and TitleLabel:IsA('TextLabel')) then
			TitleLabel.Text = LocationLines[i] or '';
		end

		if (BodyLabel and BodyLabel:IsA('TextLabel')) then
			BodyLabel.Text = LocationLines[i + 1] or '';
		end

		task.wait(1.5);
	end

	FrameObj.Visible = false;
end

function WindowManager:BindButton(
	Button:        GuiButton,
	ActionName:    string?,
	WindowName:    string?,
	ActionHandler: ((string, string, { [number?]: any }) -> ())?
): ()
	local ResolvedWindow: string = WindowName or FindAncestorWindowName(Button, self._Windows) or '';
	local ResolvedAction: string = ActionName or tostring(Button:GetAttribute('Event') or 'Open');
	local JanitorRef: Janitor.JanitorObject = (self._Janitor);

	local function TriggerAction(): ()
		TweenManager.Resize(Button, 1.0);
		PlayClickSound(self._Root);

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
			local Arguments: { [number?]: any } = { };

			for i: number = 0, 16 do
				local ArgValue: any = Button:GetAttribute(`Argument{i}`);

				if (ArgValue == nil) then break end

				table.insert(Arguments, ArgValue);
			end

			ActionHandler(ResolvedWindow, ResolvedAction, Arguments);
		end
	end

	JanitorRef:Add(Button.MouseEnter:Connect(function(): ()
		TweenManager.Resize(Button, 1.1);
		TweenManager.Rotate(Button, 22.5, 0.2);
	end), 'Disconnect');

	JanitorRef:Add(Button.MouseLeave:Connect(function(): ()
		TweenManager.Resize(Button, 1.0);
	end), 'Disconnect');

	JanitorRef:Add(Button.MouseButton1Down:Connect(function(): ()
		TweenManager.Resize(Button, 0.9);
	end), 'Disconnect');

	JanitorRef:Add(Button.MouseButton1Up:Connect(TriggerAction), 'Disconnect');
end

function WindowManager:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	(self._Janitor :: Janitor.JanitorObject):Destroy();
	table.clear(self._Windows);
end



return WindowManager :: {
	new: ((InterfaceRoot: Instance?) -> (WindowManagerObject)),
};
