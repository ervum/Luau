--!strict

---> Constructor.Controller owning WindowManager, dynamic PopUp assembly, tagged button bindings, smooth UIRotate loops, reactive currency HUD, and Notify/Summon callbacks.

local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ControllersFolder = LocalPlayer:WaitForChild('PlayerScripts'):WaitForChild('Controllers');
local ClientDataController = require(ControllersFolder:WaitForChild('ClientDataController'));

local Constructor = Library.Module.Constructor;
local WindowManager = Library.Module.WindowManager;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local Mathematics = Library.Module.Mathematics;
local Blink = Library.Module.Blink;
local Cacher = Library.Module.Cacher;
local Blunderer = Library.Module.Blunderer;
local Logger = Library.Module.Logger;

local RotationDegreesPerSecond: number = 45.0;

local InterfaceRoot: ScreenGui? = nil;
local MainCenter: Instance? = nil;
local ActiveWindowManager: any = nil;



local function FindInterfaceElement(ElementName: string): (Instance?)
	if not InterfaceRoot then
		return nil;
	end

	return InterfaceRoot:FindFirstChild(ElementName, true);
end

local function BindCurrencyHUD(ControllerJanitor: any): ()
	local GoldCoinsContainer = FindInterfaceElement('00. Gold Coins');
	local DiamondCoinsContainer = FindInterfaceElement('01. Diamond Coins');

	local GoldLabel = GoldCoinsContainer and GoldCoinsContainer:FindFirstChild('Quantity') or nil;
	local DiamondLabel = DiamondCoinsContainer and DiamondCoinsContainer:FindFirstChild('Quantity') or nil;

	if GoldLabel and GoldLabel:IsA('TextLabel') then
		local DisconnectGold = ClientDataController.OnChanged('Inventory.Currencies.Gold Coins', function(NewValue: any): ()
			GoldLabel.Text = Mathematics.Abbreviate(tonumber(NewValue) or 0.0, 1);
		end);

		ControllerJanitor:Add(DisconnectGold, true);
	end

	if DiamondLabel and DiamondLabel:IsA('TextLabel') then
		local DisconnectDiamonds = ClientDataController.OnChanged('Inventory.Currencies.Diamond Coins', function(NewValue: any): ()
			DiamondLabel.Text = Mathematics.Abbreviate(tonumber(NewValue) or 0.0, 1);
		end);

		ControllerJanitor:Add(DisconnectDiamonds, true);
	end
end

local function CreateFallbackPopUp(Title: string): (Frame)
	local Frame = Cacher('Frame', Title, nil, {
		AnchorPoint            = Vector2.new(0.5, 0.5),
		Position               = UDim2.fromScale(0.5, 0.5),
		Size                   = UDim2.fromScale(0.45, 0.55),
		BackgroundColor3       = Color3.fromRGB(22, 26, 40),
		BackgroundTransparency = 0.08,
		Active                 = true,
		Visible                = false,
	}) :: Frame;

	Cacher('UICorner', 'Corner', Frame, {
		CornerRadius = UDim.new(0, 14),
	});

	Cacher('UIStroke', 'Stroke', Frame, {
		Color     = Color3.fromRGB(139, 124, 255),
		Thickness = 2,
	});

	local StateFolder = Cacher('Folder', 'State', Frame);
	Cacher('BoolValue', 'Opened', StateFolder, { Value = false });
	Cacher('BoolValue', 'Minimized', StateFolder, { Value = false });

	local HandlersFolder = Cacher('Folder', 'Handlers', Frame);
	Cacher('TextButton', 'Dragger Button', HandlersFolder, {
		Size                   = UDim2.new(1, 0, 0, 48),
		BackgroundTransparency = 1,
		Text                   = '',
		ZIndex                 = 3,
	});

	local ContentFolder = Cacher('Folder', 'Content', Frame);
	local StaticFrame = Cacher('Frame', 'Static', ContentFolder, {
		Size                   = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	});

	local DraggerPill = Cacher('Frame', 'Dragger', StaticFrame, {
		AnchorPoint      = Vector2.new(0.5, 0),
		Position         = UDim2.new(0.5, 0, 0, 8),
		Size             = UDim2.fromScale(0.12, 0.025),
		BackgroundColor3 = Color3.fromRGB(180, 190, 220),
	});
	Cacher('UICorner', 'PillCorner', DraggerPill, {
		CornerRadius = UDim.new(1, 0),
	});

	Cacher('TextLabel', 'Title', StaticFrame, {
		Position               = UDim2.new(0, 16, 0, 20),
		Size                   = UDim2.new(1, -64, 0, 32),
		BackgroundTransparency = 1,
		Font                   = Enum.Font.GothamBold,
		TextSize               = 22,
		TextColor3             = Color3.fromRGB(240, 244, 255),
		TextXAlignment         = Enum.TextXAlignment.Left,
		Text                   = Title,
	});

	local CloseButton = Cacher('TextButton', 'Close', StaticFrame, {
		AnchorPoint      = Vector2.new(1, 0),
		Position         = UDim2.new(1, -12, 0, 14),
		Size             = UDim2.fromOffset(32, 32),
		BackgroundColor3 = Color3.fromRGB(239, 68, 68),
		Font             = Enum.Font.GothamBold,
		TextSize         = 16,
		TextColor3       = Color3.fromRGB(255, 255, 255),
		Text             = 'X',
		ZIndex           = 4,
	}) :: TextButton;

	Cacher('UICorner', 'CloseCorner', CloseButton, {
		CornerRadius = UDim.new(0, 8),
	});

	Cacher('TextLabel', 'PlaceholderBody', StaticFrame, {
		AnchorPoint            = Vector2.new(0.5, 0.5),
		Position               = UDim2.fromScale(0.5, 0.55),
		Size                   = UDim2.new(0.85, 0, 0.5, 0),
		BackgroundTransparency = 1,
		Font                   = Enum.Font.Gotham,
		TextSize               = 16,
		TextWrapped            = true,
		TextColor3             = Color3.fromRGB(185, 196, 224),
		Text                   = `{Title} content coming soon.`,
	});

	return Frame;
end

local function BuildPopUpFromContent(PopUpContent: Instance): ()
	if not MainCenter or not ActiveWindowManager then return end

	local Title: string = PopUpContent.Name;

	if MainCenter:FindFirstChild(Title) then return end

	local PopUpTemplate = FindInterfaceElement('PopUp') or Library.Instance('PopUp', nil, nil);

	if not PopUpTemplate or not PopUpTemplate:IsA('GuiObject') then
		Logger.Warn('PopUp template was not found inside Interface.', 'InterfaceController');

		return;
	end

	local NewPopUp = PopUpTemplate:Clone();
	local ClonedContent = PopUpContent:Clone();
	
	ClonedContent:RemoveTag('PopUp Content');
	
	NewPopUp.Name = Title;
	ClonedContent.Name = 'Dynamic';

	local ContentContainer = NewPopUp:FindFirstChild('Content');

	if ContentContainer then
		ClonedContent.Parent = ContentContainer;

		local StaticFrame = ContentContainer:FindFirstChild('Static');
		local TitleLabel = StaticFrame and StaticFrame:FindFirstChild('Title') or nil;

		if TitleLabel and TitleLabel:IsA('TextLabel') then
			TitleLabel.Text = Title;
		end
	else
		ClonedContent.Parent = NewPopUp;
	end

	NewPopUp.Parent = MainCenter;
	ActiveWindowManager:RegisterWindow(NewPopUp, {
		Draggable          = true,
		Resizable          = true,
		DoubleClickRestore = true,
		ParallaxBackground = true,
		ProximityPeek      = true,
		StartOpen          = false,
	});
end

local function BindTaggedButton(TargetInstance: Instance): ()
	if not ActiveWindowManager or not TargetInstance:IsA('GuiButton') then return end

	local ActionName: string? = nil;
	local WindowName: string? = nil;
	local TargetButton: GuiButton = TargetInstance;

	if TargetButton:HasTag('UIClose') then
		ActionName = 'Close';
	elseif TargetButton:HasTag('UIMinimize') then
		ActionName = 'ToggleState';
	elseif TargetButton:HasTag('UIStatus') then
		ActionName = 'Toggle';
		WindowName = 'Shop';
	elseif TargetButton:HasTag('UINavigation') then
		ActionName = 'Toggle';
		WindowName = TargetButton.Parent and TargetButton.Parent.Name or TargetButton.Name;
	elseif TargetButton:HasTag('UIAction') then
		ActionName = tostring(TargetButton:GetAttribute('Event') or 'Open');
		WindowName = TargetButton.Name;
	elseif TargetButton:HasTag('UISettings') then
		ActionName = 'Slide';
	elseif TargetButton:HasTag('UISettings Slider') then
		local AncestorButton = TargetButton.Parent and TargetButton.Parent.Parent or nil;

		if AncestorButton and AncestorButton:IsA('GuiButton') then
			TargetButton = AncestorButton;
			ActionName = 'Slide';
		end
	else
		return;
	end

	ActiveWindowManager:BindButton(
		TargetButton,
		ActionName,
		WindowName,
		function(ResolvedWindow: string, ResolvedAction: string, _Arguments: { any }): ()
			if (ResolvedAction == 'Toggle') then
				local WindowHandle = ActiveWindowManager:GetWindow(ResolvedWindow);

				if WindowHandle then
					if WindowHandle.Frame.Visible then
						WindowHandle:Close();
					else
						WindowHandle:Open();
					end
				end
			elseif (ResolvedAction == 'ToggleState') then
				local WindowHandle = ActiveWindowManager:GetWindow(ResolvedWindow);

				if WindowHandle then
					local StateFolder = WindowHandle.Frame:FindFirstChild('State');
					local MinimizedValue = StateFolder and StateFolder:FindFirstChild('Minimized') or nil;
					local CurrentlyMinimized: boolean = (MinimizedValue and MinimizedValue:IsA('BoolValue')) and MinimizedValue.Value or false;

					WindowHandle:SetMinimized(not CurrentlyMinimized);
				end
			elseif (ResolvedAction == 'Slide') then
				ActiveWindowManager:ToggleSetting(
					TargetButton,
					function(SettingKey: string): (boolean)
						local Stored: any = ClientDataController.Get(`Settings.Audiovisual.{SettingKey}`);

						if (Stored == nil) then
							Stored = ClientDataController.Get(SettingKey);
						end

						return (Stored == true);
					end,
					function(SettingKey: string, NextState: boolean): ()
						local SettingPath: string = tostring(TargetButton:GetAttribute('DataPath') or `Settings.Audiovisual.{SettingKey}`);
						ClientDataController.SetSetting(SettingPath, NextState);
					end
				);
			end
		end
	);
end

local function BindNetworkCallbacks(Controller: any): ()
	local ControllerJanitor = Controller._Janitor;

	---> Soft shutdown and server announcement notifications.
	Controller._Scope:Spawn(function(): ()
		local RemotesFolder = ReplicatedStorage:WaitForChild('Remotes', 10.0);
		local NotifyRemote = (RemotesFolder and RemotesFolder:WaitForChild('NotifyRemote', 10.0))
			or Library.Communication('NotifyRemote');

		if NotifyRemote and NotifyRemote:IsA('RemoteEvent') then
			local Connection = NotifyRemote.OnClientEvent:Connect(function(Title: string, Body: string): ()
				if ActiveWindowManager then
					ActiveWindowManager:Notify(tostring(Title or ''), tostring(Body or ''), nil);
				end
			end);

			ControllerJanitor:Add(Connection, 'Disconnect');
		end
	end);

	---> Summon results pushed from SummonServerService via Blink.
	Controller._Scope:Spawn(function(): ()
		local Success: boolean, SummonEndpoint: any = Blunderer.Try(function(): (any)
			return Blink.Define({
				Name   = 'Summon',
				Schema = { 'UInt16' },
			});
		end);

		if Success and SummonEndpoint then
			local Connection = SummonEndpoint:OnClientEvent(function(Results: any): ()
				if (typeof(Results) ~= 'table') or (#Results == 0) then return end

				local FirstItem = Results[1];

				if ActiveWindowManager and (typeof(FirstItem) == 'table') then
					local TitleText: string = (#Results == 1) and 'Summon Result' or `Summoned {#Results} Items`;
					local BodyText: string = `[{tostring(FirstItem.RarityName)}] {tostring(FirstItem.AccessoryName)}`;
					ActiveWindowManager:Notify(TitleText, BodyText, 4.0);
				end
			end);

			ControllerJanitor:Add(Connection, 'Disconnect');
		end
	end);
end



local InterfaceController = Constructor.Controller({
	Name     = 'InterfaceController',
	Priority = 80,

	Initialize = function(self: any): ()
		local PlayerGUI = LocalPlayer:WaitForChild('PlayerGui');
		local FoundInterface = PlayerGUI:WaitForChild('Interface', 15.0);

		if not FoundInterface or not FoundInterface:IsA('ScreenGui') then
			Logger.Warn('PlayerGui.Interface ScreenGui was not found.', 'InterfaceController');

			return;
		end

		InterfaceRoot = FoundInterface;
		MainCenter = FindInterfaceElement('Main Center');
		ActiveWindowManager = WindowManager.New(InterfaceRoot, nil);
		self._Janitor:Add(ActiveWindowManager, 'Destroy');
	end,

	Start = function(self: any): ()
		if not InterfaceRoot or not ActiveWindowManager then return end

		self._Janitor:Add(Observer.ObserveTag('PopUp Content', function(PopUpContent: Instance): ()
			BuildPopUpFromContent(PopUpContent);
		end), true);

		self._Janitor:Add(Observer.ObserveTag('GUIButton', function(ButtonInstance: Instance): ()
			BindTaggedButton(ButtonInstance);
		end, { InterfaceRoot }), true);

		self._Janitor:Add(Observer.ObserveTag('UIRotate', function(RotatingObject: Instance): ((() -> ())?)
			if not RotatingObject:IsA('GuiObject') then
				return nil;
			end

			local RotateHandle = Pulse.Start({
				Method = function(DeltaTime: number): ()
					if not RotatingObject.Parent then return end

					local NextRotation: number = (RotatingObject.Rotation + (RotationDegreesPerSecond * DeltaTime));

					if (NextRotation > 180.0) then
						NextRotation -= 360.0;
					end

					RotatingObject.Rotation = NextRotation;
				end,
				Await         = 0.0,
				SignalType    = 'RenderStepped',
				PassDeltaTime = { true },
			});

			return function(): ()
				RotateHandle:Stop();
			end;
		end, { InterfaceRoot }), true);

		BindCurrencyHUD(self._Janitor);
		BindNetworkCallbacks(self);
	end,

	Shutdown = function(_self: any): ()
		ActiveWindowManager = nil;
		MainCenter = nil;
		InterfaceRoot = nil;
	end,

	EnsureWindow = function(Title: string): (any?)
		if not MainCenter or not ActiveWindowManager then
			return nil;
		end

		local ExistingHandle = ActiveWindowManager:GetWindow(Title);

		if ExistingHandle then
			return ExistingHandle;
		end

		local PopUpTemplate = FindInterfaceElement('PopUp') or Library.Instance('PopUp', nil, nil);
		local NewPopUp: GuiObject;

		if PopUpTemplate and PopUpTemplate:IsA('GuiObject') then
			NewPopUp = PopUpTemplate:Clone();
			NewPopUp.Name = Title;

			local ContentContainer = NewPopUp:FindFirstChild('Content');
			local StaticFrame = ContentContainer and ContentContainer:FindFirstChild('Static') or nil;
			local TitleLabel = StaticFrame and StaticFrame:FindFirstChild('Title') or nil;

			if TitleLabel and TitleLabel:IsA('TextLabel') then
				TitleLabel.Text = Title;
			end
		else
			NewPopUp = CreateFallbackPopUp(Title);
		end

		NewPopUp.Parent = MainCenter;

		local Handle = ActiveWindowManager:RegisterWindow(NewPopUp, {
			Draggable          = true,
			Resizable          = true,
			DoubleClickRestore = true,
			ParallaxBackground = true,
			ProximityPeek      = true,
			StartOpen          = false,
		});

		local CloseButton = NewPopUp:FindFirstChild('Close', true);

		if CloseButton and CloseButton:IsA('GuiButton') then
			ActiveWindowManager:BindButton(CloseButton, 'Close', Title, nil);
		end

		return Handle;
	end,

	GetWindowManager = function(): (any?)
		return ActiveWindowManager;
	end,
});



return InterfaceController;