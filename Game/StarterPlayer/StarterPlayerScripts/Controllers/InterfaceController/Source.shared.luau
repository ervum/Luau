--!strict

---> Owns the client WindowManager, dynamic PopUp assembly, tagged button bindings, smooth UIRotate loops, reactive currency HUD, and Notify/Summon callbacks.

local InterfaceController = {
	Name     = 'InterfaceController',
	Priority = 80,
};



local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ControllersFolder = LocalPlayer:WaitForChild('PlayerScripts'):WaitForChild('Controllers');
local ClientDataController = require(ControllersFolder:WaitForChild('ClientDataController'));

local WindowManager = Library.Module.WindowManager;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local Mathematics = Library.Module.Mathematics;
local Blink = Library.Module.Blink;
local Janitor = Library.Module.Janitor;
local Blunderer = Library.Module.Blunderer;
local Logger = Library.Module.Logger;

local RotationDegreesPerSecond: number = 45.0;

local InterfaceRoot: ScreenGui? = nil;
local MainCenter: Instance? = nil;
local ActiveWindowManager: any = nil;
local ControllerJanitor: any = nil;



local function FindInterfaceElement(ElementName: string): (Instance?)
	if not InterfaceRoot then
		return nil;
	end

	return InterfaceRoot:FindFirstChild(ElementName, true);
end

local function BindCurrencyHUD(): ()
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

local function BindNetworkCallbacks(): ()
	---> Soft shutdown and server announcement notifications.
	task.spawn(function(): ()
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
	task.spawn(function(): ()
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



function InterfaceController.Initialize(): ()
	ControllerJanitor = Janitor.New();

	local PlayerGUI = LocalPlayer:WaitForChild('PlayerGui');
	local FoundInterface = PlayerGUI:WaitForChild('Interface', 15.0);

	if not FoundInterface or not FoundInterface:IsA('ScreenGui') then
		Logger.Warn('PlayerGui.Interface ScreenGui was not found.', 'InterfaceController');

		return;
	end

	InterfaceRoot = FoundInterface;
	MainCenter = FindInterfaceElement('Main Center');
	ActiveWindowManager = WindowManager.New(InterfaceRoot, nil);
	ControllerJanitor:Add(ActiveWindowManager, 'Destroy');
end

function InterfaceController.Start(): ()
	if not InterfaceRoot or not ActiveWindowManager then return end

	local StopPopUpObserver = Observer.ObserveTag('PopUp Content', function(PopUpContent: Instance): ()
		BuildPopUpFromContent(PopUpContent);
	end);
	
	local StopButtonObserver = Observer.ObserveTag('GUIButton', function(ButtonInstance: Instance): ()
		BindTaggedButton(ButtonInstance);
	end, { InterfaceRoot });

	local StopRotateObserver = Observer.ObserveTag('UIRotate', function(RotatingObject: Instance): ((() -> ())?)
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
	end, { InterfaceRoot });

	ControllerJanitor:Add(StopPopUpObserver, true);
	ControllerJanitor:Add(StopButtonObserver, true);
	ControllerJanitor:Add(StopRotateObserver, true);

	BindCurrencyHUD();
	BindNetworkCallbacks();
end

function InterfaceController.GetWindowManager(): (any?)
	return ActiveWindowManager;
end



return InterfaceController;