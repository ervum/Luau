--!strict

---> Constructor.Controller for smooth momentum sprinting ramping WalkSpeed and Camera FieldOfView via Observer.ObserveCharacter, Pulse, and TweenManager.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Services = Library.Module.Services;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local TweenManager = Library.Module.TweenManager;
local Janitor = Library.Module.Janitor;

local Players = Services.Players;
local StarterPlayer = Services.StarterPlayer;
local Workspace = Services.Workspace;

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();

local BaseWalkSpeed: number = StarterPlayer.CharacterWalkSpeed;
local MinimumBoost: number = 1.0;
local MaximumBoost: number = 20.0;
local RampUpdateInterval: number = 0.1;
local FieldOfViewTweenDuration: number = 0.5;



local function BindCharacterSprint(Character: Model): (() -> ())
	local CharacterJanitor = Janitor.New();
	local HumanoidInstance = Character:WaitForChild('Humanoid', 10.0);

	if not HumanoidInstance or not HumanoidInstance:IsA('Humanoid') then
		CharacterJanitor:Destroy();

		return function(): () end;
	end

	local Humanoid: Humanoid = HumanoidInstance;
	local ActiveCamera = Workspace.CurrentCamera;
	local BaseFieldOfView: number = ActiveCamera and ActiveCamera.FieldOfView or 70.0;

	local IsRunning: boolean = false;
	local RunStartClock: number = 0.0;
	local ActiveFieldOfViewTween: Tween? = nil;

	local function TweenFieldOfView(TargetFieldOfView: number): ()
		local CurrentCamera = Workspace.CurrentCamera;

		if not CurrentCamera then return end

		if ActiveFieldOfViewTween then
			ActiveFieldOfViewTween:Cancel();
			ActiveFieldOfViewTween = nil;
		end

		ActiveFieldOfViewTween = TweenManager.Play(
			CurrentCamera,
			{ FieldOfView = TargetFieldOfView },
			FieldOfViewTweenDuration,
			Enum.EasingStyle.Quint,
			Enum.EasingDirection.Out
		);
	end

	local function StopSprinting(): ()
		if not IsRunning then return end

		IsRunning = false;
		CharacterJanitor:Remove('SprintRampPulse');
		Humanoid.WalkSpeed = BaseWalkSpeed;
		TweenFieldOfView(BaseFieldOfView);
	end

	local function StartSprinting(): ()
		if IsRunning then return end

		IsRunning = true;
		RunStartClock = os.clock();

		local RampHandle = Pulse.Start({
			Method = function(): ()
				if not IsRunning or not Humanoid.Parent or (Humanoid.Health <= 0.0) then
					StopSprinting();

					return;
				end

				local Boost: number = math.clamp((os.clock() - RunStartClock), MinimumBoost, MaximumBoost);
				Humanoid.WalkSpeed = (BaseWalkSpeed + Boost);
				TweenFieldOfView(BaseFieldOfView + Boost);
			end,
			Await      = RampUpdateInterval,
			SignalType = 'Heartbeat',
		});

		CharacterJanitor:Add(RampHandle, 'Stop', 'SprintRampPulse');
	end

	CharacterJanitor:Add(Humanoid.Running:Connect(function(Speed: number): ()
		local IsMoving: boolean = (Speed > 0.1) and (Humanoid.MoveDirection.Magnitude > 0.05);

		if IsMoving then
			StartSprinting();
		else
			StopSprinting();
		end
	end), 'Disconnect');

	CharacterJanitor:Add(Humanoid.Died:Connect(StopSprinting), 'Disconnect');

	return function(): ()
		StopSprinting();

		if ActiveFieldOfViewTween then
			ActiveFieldOfViewTween:Cancel();
			ActiveFieldOfViewTween = nil;
		end

		CharacterJanitor:Destroy();
	end;
end



local SprintController = Constructor.Controller({
	Name     = 'SprintController',
	Priority = 30,

	Start = function(self: any): ()
		self._Janitor:Add(Observer.ObserveCharacter(function(TargetPlayer: Player, Character: Model): ((() -> ())?)
			if (TargetPlayer ~= LocalPlayer) then
				return nil;
			end

			return BindCharacterSprint(Character);
		end), true);
	end,
});



return SprintController;
