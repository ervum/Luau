--!strict

---> Top-center client performance pill HUD displaying rolling-window FPS and live server Ping (ms).

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);
local Signal = require(UtilityFolder:FindFirstChild('Signal') :: ModuleScript);
local TweenManager = require((script.Parent :: Instance):FindFirstChild('TweenManager') :: ModuleScript);



local P: Players = (Services.P);
local RS: RunService = (Services.RS);
local TS: TweenService = (Services.TS);
local Stats: Stats = (Services.Stats);

export type PerformanceMetrics = {
	FPS:  number,
	Ping: number,
};

export type PerformanceHUDConfig = {
	SampleWindowSeconds: number?,
	UpdateInterval:      number?,
	StartVisible:        boolean?,
	ShowToggleButton:    boolean?,
};

export type PerformanceHUDObject = {
	Updated:    Signal.SignalObject<number, number>,
	Show:       ((self: PerformanceHUDObject) -> ()),
	Hide:       ((self: PerformanceHUDObject) -> ()),
	Toggle:     ((self: PerformanceHUDObject) -> ()),
	GetMetrics: ((self: PerformanceHUDObject) -> (PerformanceMetrics)),
	Destroy:    ((self: PerformanceHUDObject) -> ()),
};

local Colors = {
	Background  = Color3.fromRGB(16, 19, 30),
	Stroke      = Color3.fromRGB(139, 124, 255),
	TextPrimary = Color3.fromRGB(238, 242, 255),
	TextMuted   = Color3.fromRGB(165, 176, 202),
	Good        = Color3.fromRGB(52, 211, 153),
	Warning     = Color3.fromRGB(251, 191, 36),
	Critical    = Color3.fromRGB(248, 113, 113),
};

local PerformanceHUD: { [string?]: any } = { };
PerformanceHUD.__index = PerformanceHUD;



local function ReadDataPingMS(): (number)
	local CallSuccess: boolean, PingValue: any = pcall(function(): (number)
		local NetworkStats: any = (Stats.Network);
		local DataPingItem: any = (NetworkStats.ServerStatsItem['Data Ping']);

		return DataPingItem:GetValue();
	end);

	if (CallSuccess and (typeof(PingValue) == 'number')) then
		return math.max(0, math.round(PingValue));
	end

	return 0;
end

local function PickFPSColor(FPSValue: number): (Color3)
	if (FPSValue >= 50) then
		return (Colors.Good);
	elseif (FPSValue >= 30) then
		return (Colors.Warning);
	end

	return (Colors.Critical);
end

local function PickPingColor(PingValue: number): (Color3)
	if (PingValue <= 90) then
		return (Colors.Good);
	elseif (PingValue <= 175) then
		return (Colors.Warning);
	end

	return (Colors.Critical);
end

local function BuildHUDTree(ParentGui: Instance, StartVisible: boolean): (ScreenGui, Frame, TextLabel, TextLabel)
	local ContainerGui: ScreenGui;

	if ParentGui:IsA('ScreenGui') then
		ContainerGui = ParentGui;
	else
		local CreatedGui: ScreenGui = Instance.new('ScreenGui');
		CreatedGui.Name = 'PerformanceHUDGui';
		CreatedGui.ResetOnSpawn = false;
		CreatedGui.IgnoreGuiInset = true;
		CreatedGui.DisplayOrder = 50;
		CreatedGui.Parent = ParentGui;
		ContainerGui = CreatedGui;
	end

	local PillFrame: Frame = Instance.new('Frame');
	PillFrame.Name = 'PerformancePill';
	PillFrame.AnchorPoint = Vector2.new(0.5, 0.0);
	PillFrame.Position = UDim2.new(0.5, 0, 0, 12);
	PillFrame.Size = UDim2.fromOffset(184, 30);
	PillFrame.BackgroundColor3 = (Colors.Background);
	PillFrame.BackgroundTransparency = 0.14;
	PillFrame.Visible = StartVisible;
	PillFrame.Parent = ContainerGui;

	local Corner: UICorner = Instance.new('UICorner');
	Corner.CornerRadius = UDim.new(1.0, 0);
	Corner.Parent = PillFrame;

	local Stroke: UIStroke = Instance.new('UIStroke');
	Stroke.Color = (Colors.Stroke);
	Stroke.Thickness = 1.2;
	Stroke.Transparency = 0.55;
	Stroke.Parent = PillFrame;

	local Layout: UIListLayout = Instance.new('UIListLayout');
	Layout.FillDirection = (Enum.FillDirection.Horizontal);
	Layout.HorizontalAlignment = (Enum.HorizontalAlignment.Center);
	Layout.VerticalAlignment = (Enum.VerticalAlignment.Center);
	Layout.Padding = UDim.new(0, 10);
	Layout.Parent = PillFrame;

	local FPSLabel: TextLabel = Instance.new('TextLabel');
	FPSLabel.Name = 'FPSLabel';
	FPSLabel.BackgroundTransparency = 1.0;
	FPSLabel.Size = UDim2.fromOffset(74, 24);
	FPSLabel.Font = (Enum.Font.Code);
	FPSLabel.TextSize = 13;
	FPSLabel.TextColor3 = (Colors.Good);
	FPSLabel.Text = '60 FPS';
	FPSLabel.Parent = PillFrame;

	local Divider: Frame = Instance.new('Frame');
	Divider.Name = 'Divider';
	Divider.Size = UDim2.fromOffset(1, 14);
	Divider.BorderSizePixel = 0;
	Divider.BackgroundColor3 = (Colors.TextMuted);
	Divider.BackgroundTransparency = 0.65;
	Divider.Parent = PillFrame;

	local PingLabel: TextLabel = Instance.new('TextLabel');
	PingLabel.Name = 'PingLabel';
	PingLabel.BackgroundTransparency = 1.0;
	PingLabel.Size = UDim2.fromOffset(76, 24);
	PingLabel.Font = (Enum.Font.Code);
	PingLabel.TextSize = 13;
	PingLabel.TextColor3 = (Colors.Good);
	PingLabel.Text = '0 ms';
	PingLabel.Parent = PillFrame;

	return ContainerGui, PillFrame, FPSLabel, PingLabel;
end



function PerformanceHUD.new(ParentOverride: Instance?, Config: PerformanceHUDConfig?): (PerformanceHUDObject)
	local ResolvedConfig: PerformanceHUDConfig = Config or { };
	local LocalPlayer: Player? = (P.LocalPlayer);
	local DefaultParent: Instance? = ParentOverride or (LocalPlayer and LocalPlayer:FindFirstChild('PlayerGui')) or nil;

	if not DefaultParent then
		error('[Luau-Systems PerformanceHUD] Expected ParentGui or LocalPlayer PlayerGui.');
	end

	local StartVisible: boolean = ((ResolvedConfig.StartVisible) ~= false);
	local SampleWindow: number = (ResolvedConfig.SampleWindowSeconds) or 0.5;
	local UpdateInterval: number = (ResolvedConfig.UpdateInterval) or 0.25;

	local ContainerGui: ScreenGui, PillFrame: Frame, FPSLabel: TextLabel, PingLabel: TextLabel = BuildHUDTree(
		DefaultParent,
		StartVisible
	);

	local HUDJanitor: Janitor.JanitorObject = Janitor.new();
	local UpdatedSignal: Signal.SignalObject<number, number> = Signal.new();

	HUDJanitor:Add(UpdatedSignal, 'Destroy');

	if (ContainerGui ~= DefaultParent) then
		HUDJanitor:Add(ContainerGui, 'Destroy');
	else
		HUDJanitor:Add(PillFrame, 'Destroy');
	end

	local FrameTimestamps: { [number?]: number } = { };
	local LastPaintTime: number = 0.0;
	local CurrentFPS: number = 60;
	local CurrentPing: number = 0;

	local InstanceObject: { [string?]: any } = {
		Updated             = UpdatedSignal,
		_Visible            = StartVisible,
		_Pill               = PillFrame,
		_FPSLabel           = FPSLabel,
		_PingLabel          = PingLabel,
		_Janitor            = HUDJanitor,
		_Destroyed          = false,
		_GetMetricsInternal = function(): (PerformanceMetrics)
			return {
				FPS  = CurrentFPS,
				Ping = CurrentPing,
			};
		end,
	};

	setmetatable(InstanceObject, PerformanceHUD);

	local RenderConnection: RBXScriptConnection = RS.RenderStepped:Connect(function(): ()
		if (InstanceObject._Destroyed) then return end

		local Now: number = os.clock();
		table.insert(FrameTimestamps, Now);

		while ((#FrameTimestamps > 0) and ((Now - (FrameTimestamps[1] :: number)) > SampleWindow)) do
			table.remove(FrameTimestamps, 1);
		end

		if ((Now - LastPaintTime) < UpdateInterval) then return end

		LastPaintTime = Now;

		local SpanSeconds: number = math.max(SampleWindow, 0.05);
		local ComputedFPS: number = math.round(#FrameTimestamps / SpanSeconds);
		local ComputedPing: number = ReadDataPingMS();

		CurrentFPS = ComputedFPS;
		CurrentPing = ComputedPing;

		FPSLabel.Text = `{ComputedFPS} FPS`;
		FPSLabel.TextColor3 = PickFPSColor(ComputedFPS);
		PingLabel.Text = `{ComputedPing} ms`;
		PingLabel.TextColor3 = PickPingColor(ComputedPing);

		UpdatedSignal:Fire(ComputedFPS, ComputedPing);
	end);

	HUDJanitor:Add(RenderConnection, 'Disconnect');
	HUDJanitor:LinkToInstance(PillFrame, true);

	return (InstanceObject :: any) :: PerformanceHUDObject;
end

function PerformanceHUD:Show(): ()
	if ((self._Destroyed) or (self._Visible)) then return end

	self._Visible = true;
	(self._Pill :: Frame).Visible = true;
	(self._Pill :: Frame).Position = UDim2.new(0.5, 0, 0, -40);

	TS:Create(
		self._Pill :: Frame,
		TweenManager.NewTweenInfo(0.25),
		{ Position = UDim2.new(0.5, 0, 0, 12) }
	):Play();
end

function PerformanceHUD:Hide(): ()
	if ((self._Destroyed) or not (self._Visible)) then return end

	self._Visible = false;

	local HideTween: Tween = TS:Create(
		self._Pill :: Frame,
		TweenManager.NewTweenInfo(0.2),
		{ Position = UDim2.new(0.5, 0, 0, -40) }
	);

	HideTween:Play();
	HideTween.Completed:Once(function(): ()
		if not (self._Visible) then
			(self._Pill :: Frame).Visible = false;
		end
	end);
end

function PerformanceHUD:Toggle(): ()
	if (self._Visible) then
		self:Hide();
	else
		self:Show();
	end
end

function PerformanceHUD:GetMetrics(): (PerformanceMetrics)
	return self._GetMetricsInternal();
end

function PerformanceHUD:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	(self._Janitor :: Janitor.JanitorObject):Destroy();
end



return PerformanceHUD :: {
	new: ((ParentOverride: Instance?, Config: PerformanceHUDConfig?) -> (PerformanceHUDObject)),
};
