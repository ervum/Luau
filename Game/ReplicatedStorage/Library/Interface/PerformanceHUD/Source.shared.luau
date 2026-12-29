--!strict

---> Top-center client performance pill HUD displaying rolling-window FPS and live server Ping using Pulse, Cacher, Blunderer, and TweenManager.

local PerformanceHUD = { };
PerformanceHUD.__index = PerformanceHUD;



export type PerformanceMetrics = {
	FPS:  number,
	Ping: number,
};

export type PerformanceHUDConfiguration = {
	SampleWindowSeconds: number?,
	UpdateInterval:      number?,
	StartVisible:        boolean?,
	ShowToggleButton:    boolean?,
};

export type PerformanceHUDObject = {
	Updated:    any,
	Show:       ((self: PerformanceHUDObject) -> (PerformanceHUDObject)),
	Hide:       ((self: PerformanceHUDObject) -> (PerformanceHUDObject)),
	Toggle:     ((self: PerformanceHUDObject) -> (PerformanceHUDObject)),
	GetMetrics: ((self: PerformanceHUDObject) -> (PerformanceMetrics)),
	Destroy:    ((self: PerformanceHUDObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Janitor = Library.Module.Janitor;
local Signal = Library.Module.Signal;
local Pulse = Library.Module.Pulse;
local Cacher = Library.Module.Cacher;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local TweenManager = Library.Module.TweenManager;

local Players = Services.Players;
local RunService = Services.RunService;
local Statistics = Services.Stats;

local Colors = {
	Background  = Color3.fromRGB(16, 19, 30),
	Stroke      = Color3.fromRGB(139, 124, 255),
	TextPrimary = Color3.fromRGB(238, 242, 255),
	TextMuted   = Color3.fromRGB(165, 176, 202),
	Good        = Color3.fromRGB(52, 211, 153),
	Warning     = Color3.fromRGB(251, 191, 36),
	Critical    = Color3.fromRGB(248, 113, 113),
};

local VisiblePosition: UDim2 = UDim2.new(0.5, 0, 0, 12);
local HiddenPosition: UDim2 = UDim2.new(0.5, 0, 0, -40);



local function ReadDataPingMilliseconds(): (number)
	if not RunService:IsClient() then
		return 0;
	end

	local CallSuccess: boolean, PingValue: any = Blunderer.Try(function(): (number)
		local NetworkStatistics: any = Statistics.Network;
		local DataPingItem: any = NetworkStatistics.ServerStatsItem['Data Ping'];

		return DataPingItem:GetValue();
	end);

	if CallSuccess and (typeof(PingValue) == 'number') then
		return math.max(0, math.round(PingValue));
	end

	return 0;
end

local function PickFPSColor(FPSValue: number): (Color3)
	if (FPSValue >= 50) then
		return Colors.Good;
	elseif (FPSValue >= 30) then
		return Colors.Warning;
	end

	return Colors.Critical;
end

local function PickPingColor(PingValue: number): (Color3)
	if (PingValue <= 90) then
		return Colors.Good;
	elseif (PingValue <= 175) then
		return Colors.Warning;
	end

	return Colors.Critical;
end

local function BuildHUDTree(ParentGUI: Instance, StartVisible: boolean, ShowToggleButton: boolean): (ScreenGui, Frame, TextLabel, TextLabel, TextButton?)
	local ContainerGUI: ScreenGui;

	if ParentGUI:IsA('ScreenGui') then
		ContainerGUI = ParentGUI;
	else
		ContainerGUI = Cacher('ScreenGui', 'PerformanceHUDGui', ParentGUI, {
			ResetOnSpawn   = false,
			IgnoreGuiInset = true,
			DisplayOrder   = 50,
		});
	end

	local PillFrame = Cacher('Frame', 'PerformancePill', ContainerGUI, {
		AnchorPoint            = Vector2.new(0.5, 0.0),
		Position               = StartVisible and VisiblePosition or HiddenPosition,
		Size                   = UDim2.fromOffset(184, 30),
		BackgroundColor3       = Colors.Background,
		BackgroundTransparency = 0.14,
		Visible                = StartVisible,
	});

	Cacher('UICorner', 'PillCorner', PillFrame, {
		CornerRadius = UDim.new(1.0, 0),
	});

	Cacher('UIStroke', 'PillStroke', PillFrame, {
		Color        = Colors.Stroke,
		Thickness    = 1.2,
		Transparency = 0.55,
	});

	Cacher('UIListLayout', 'PillLayout', PillFrame, {
		FillDirection       = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment   = Enum.VerticalAlignment.Center,
		Padding             = UDim.new(0, 10),
	});

	local FPSLabel = Cacher('TextLabel', 'FPSLabel', PillFrame, {
		BackgroundTransparency = 1.0,
		Size                   = UDim2.fromOffset(74, 24),
		Font                   = Enum.Font.Code,
		TextSize               = 13,
		TextColor3             = Colors.Good,
		Text                   = '60 FPS',
	});

	Cacher('Frame', 'Divider', PillFrame, {
		Size                   = UDim2.fromOffset(1, 14),
		BorderSizePixel        = 0,
		BackgroundColor3       = Colors.TextMuted,
		BackgroundTransparency = 0.65,
	});

	local PingLabel = Cacher('TextLabel', 'PingLabel', PillFrame, {
		BackgroundTransparency = 1.0,
		Size                   = UDim2.fromOffset(76, 24),
		Font                   = Enum.Font.Code,
		TextSize               = 13,
		TextColor3             = Colors.Good,
		Text                   = '0 ms',
	});

	local ToggleButton: TextButton? = nil;

	if ShowToggleButton then
		ToggleButton = Cacher('TextButton', 'PerformanceToggleButton', ContainerGUI, {
			AnchorPoint            = Vector2.new(0.5, 0.0),
			Position               = UDim2.new(0.5, 114, 0, 15),
			Size                   = UDim2.fromOffset(24, 24),
			BackgroundColor3       = Colors.Background,
			BackgroundTransparency = 0.2,
			Font                   = Enum.Font.Code,
			TextSize               = 12,
			TextColor3             = Colors.TextPrimary,
			Text                   = StartVisible and '-' or '+',
		});

		Cacher('UICorner', 'ToggleCorner', ToggleButton, {
			CornerRadius = UDim.new(1.0, 0),
		});

		Cacher('UIStroke', 'ToggleStroke', ToggleButton, {
			Color        = Colors.Stroke,
			Thickness    = 1.0,
			Transparency = 0.6,
		});
	end

	return ContainerGUI, PillFrame, FPSLabel, PingLabel, ToggleButton;
end



function PerformanceHUD.New(ParentOverride: Instance?, Configuration: PerformanceHUDConfiguration?): (PerformanceHUDObject)
	local ResolvedConfiguration: PerformanceHUDConfiguration = Configuration or { };

	Ensurer.Rules({
		{ ParentOverride, 'Instance?' },
		{ ResolvedConfiguration.SampleWindowSeconds, 'number?' },
		{ ResolvedConfiguration.UpdateInterval, 'number?' },
	});

	local LocalPlayer = Players.LocalPlayer;
	local DefaultParent = ParentOverride or (LocalPlayer and LocalPlayer:FindFirstChild('PlayerGui')) or nil;

	Ensurer.Assert(DefaultParent, 'Expected ParentOverride or LocalPlayer PlayerGui.');

	local StartVisible: boolean = (ResolvedConfiguration.StartVisible ~= false);
	local ShowToggleButton: boolean = (ResolvedConfiguration.ShowToggleButton == true);
	local SampleWindow: number = math.max((ResolvedConfiguration.SampleWindowSeconds or 0.5), 0.05);
	local UpdateInterval: number = math.max((ResolvedConfiguration.UpdateInterval or 0.25), 0.05);

	local ContainerGUI, PillFrame, FPSLabel, PingLabel, ToggleButton = BuildHUDTree(
		DefaultParent,
		StartVisible,
		ShowToggleButton
	);

	local HUDJanitor = Janitor.New();
	local UpdatedSignal = Signal.New();

	HUDJanitor:Add(UpdatedSignal, 'Destroy');

	if (ContainerGUI ~= DefaultParent) then
		HUDJanitor:Add(ContainerGUI, 'Destroy');
	else
		HUDJanitor:Add(PillFrame, 'Destroy');

		if ToggleButton then
			HUDJanitor:Add(ToggleButton, 'Destroy');
		end
	end

	local FrameTimestamps: { number } = { };
	local HeadIndex: number = 1;
	local TailIndex: number = 0;
	local StartClock: number = os.clock();
	local LastPaintTime: number = 0.0;
	local CurrentFPS: number = 60;
	local CurrentPing: number = 0;

	local InstanceObject = {
		Updated             = UpdatedSignal,
		_Visible            = StartVisible,
		_Pill               = PillFrame,
		_ToggleButton       = ToggleButton,
		_FPSLabel           = FPSLabel,
		_PingLabel          = PingLabel,
		_VisibilityTween    = nil :: Tween?,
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

	if ToggleButton then
		HUDJanitor:Add(ToggleButton.Activated:Connect(function(): ()
			InstanceObject:Toggle();
		end), 'Disconnect');
	end

	local RenderHandle = Pulse.Start({
		Method = function(): ()
			if InstanceObject._Destroyed then return end

			local Now: number = os.clock();
			TailIndex += 1;
			FrameTimestamps[TailIndex] = Now;

			while (HeadIndex <= TailIndex) and ((Now - FrameTimestamps[HeadIndex]) > SampleWindow) do
				FrameTimestamps[HeadIndex] = nil :: any;
				HeadIndex += 1;
			end

			if (HeadIndex > 128) then
				local ActiveCount: number = ((TailIndex - HeadIndex) + 1);
				local Compacted: { number } = table.create(ActiveCount);

				for Index: number = 1, ActiveCount do
					Compacted[Index] = FrameTimestamps[(HeadIndex + Index) - 1];
				end

				FrameTimestamps = Compacted;
				HeadIndex = 1;
				TailIndex = ActiveCount;
			end

			if ((Now - LastPaintTime) < UpdateInterval) then return end

			LastPaintTime = Now;

			local SampleCount: number = ((TailIndex - HeadIndex) + 1);
			local ElapsedWindow: number = math.max(math.min((Now - StartClock), SampleWindow), 0.05);
			local ComputedFPS: number = math.round(SampleCount / ElapsedWindow);
			local ComputedPing: number = ReadDataPingMilliseconds();

			CurrentFPS = ComputedFPS;
			CurrentPing = ComputedPing;

			FPSLabel.Text = `{ComputedFPS} FPS`;
			FPSLabel.TextColor3 = PickFPSColor(ComputedFPS);
			PingLabel.Text = `{ComputedPing} ms`;
			PingLabel.TextColor3 = PickPingColor(ComputedPing);

			UpdatedSignal:Fire(ComputedFPS, ComputedPing);
		end,
		Await      = 0.0,
		SignalType = 'RenderStepped',
	});

	HUDJanitor:Add(RenderHandle, 'Stop');
	HUDJanitor:LinkToInstance(PillFrame, true);

	return (InstanceObject :: any) :: PerformanceHUDObject;
end

function PerformanceHUD:Show(): (PerformanceHUDObject)
	if self._Destroyed or self._Visible then
		return (self :: any) :: PerformanceHUDObject;
	end

	self._Visible = true;

	if self._VisibilityTween then
		self._VisibilityTween:Cancel();
	end

	if self._ToggleButton then
		self._ToggleButton.Text = '-';
	end

	self._Pill.Visible = true;
	self._Pill.Position = HiddenPosition;
	self._VisibilityTween = TweenManager.Play(self._Pill, { Position = VisiblePosition }, 0.25);

	return (self :: any) :: PerformanceHUDObject;
end

function PerformanceHUD:Hide(): (PerformanceHUDObject)
	if self._Destroyed or not self._Visible then
		return (self :: any) :: PerformanceHUDObject;
	end

	self._Visible = false;

	if self._VisibilityTween then
		self._VisibilityTween:Cancel();
	end

	if self._ToggleButton then
		self._ToggleButton.Text = '+';
	end

	local HideTween = TweenManager.Play(self._Pill, { Position = HiddenPosition }, 0.2);
	self._VisibilityTween = HideTween;

	HideTween.Completed:Once(function(PlaybackState: Enum.PlaybackState): ()
		if (PlaybackState == Enum.PlaybackState.Completed) and not self._Visible and not self._Destroyed then
			self._Pill.Visible = false;
		end
	end);

	return (self :: any) :: PerformanceHUDObject;
end

function PerformanceHUD:Toggle(): (PerformanceHUDObject)
	if self._Visible then
		self:Hide();
	else
		self:Show();
	end

	return (self :: any) :: PerformanceHUDObject;
end

function PerformanceHUD:GetMetrics(): (PerformanceMetrics)
	return self._GetMetricsInternal();
end

function PerformanceHUD:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;

	if self._VisibilityTween then
		self._VisibilityTween:Cancel();
		self._VisibilityTween = nil;
	end

	self._Janitor:Destroy();
end



return PerformanceHUD;