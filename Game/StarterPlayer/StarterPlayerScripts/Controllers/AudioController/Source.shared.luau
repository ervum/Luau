--!strict

---> Manages reactive SoundManager bus muting, passive PlaySound network one-shots, and nearest-emitter distance attenuation for SoundEmitting parts.

local AudioController = {
	Name     = 'AudioController',
	Priority = 60,
};



local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ControllersFolder = LocalPlayer:WaitForChild('PlayerScripts'):WaitForChild('Controllers');
local ClientDataController = require(ControllersFolder:WaitForChild('ClientDataController'));

local SoundManager = Library.Module.SoundManager;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;
local Janitor = Library.Module.Janitor;

local MaximumHearingDistance: number = 100.0;
local UpdateIntervalSeconds: number = 0.1;

local SoundsContainer: Instance? = nil;
local MapSoundsContainer: Instance? = nil;
local TrackedEmitters: { [BasePart]: boolean } = { };
local EffectsEnabled: boolean = true;
local ControllerJanitor: any = nil;



local function StopAllAmbientMapSounds(): ()
	if not MapSoundsContainer then return end

	for _: number, Child in MapSoundsContainer:GetChildren() do
		if Child:IsA('Sound') and Child.Playing then
			Child:Stop();
		end
	end
end

local function UpdateAmbientEmitters(): ()
	if not MapSoundsContainer then return end

	if not EffectsEnabled then
		StopAllAmbientMapSounds();

		return;
	end

	local Character = LocalPlayer.Character;
	local HumanoidRootPart = Character and Character:FindFirstChild('HumanoidRootPart') or nil;

	if not HumanoidRootPart or not HumanoidRootPart:IsA('BasePart') then return end

	local RootPosition: Vector3 = HumanoidRootPart.Position;
	local NearestDistanceByName: { [string]: number } = { };

	for EmitterPart: BasePart in TrackedEmitters do
		if not EmitterPart.Parent then continue end

		local SoundName: string = EmitterPart.Name;
		local Distance: number = (EmitterPart.Position - RootPosition).Magnitude;
		local PreviousNearest: number? = NearestDistanceByName[SoundName];

		if (PreviousNearest == nil) or (Distance < PreviousNearest) then
			NearestDistanceByName[SoundName] = Distance;
		end
	end

	for _: number, SoundObject in MapSoundsContainer:GetChildren() do
		if not SoundObject:IsA('Sound') then continue end

		local ClosestDistance: number? = NearestDistanceByName[SoundObject.Name];

		if (ClosestDistance == nil) then
			if SoundObject.Playing then
				SoundObject:Stop();
			end

			continue;
		end

		local NormalizedLevel: number = math.clamp((1.0 - (ClosestDistance / MaximumHearingDistance)), 0.0, 1.0);
		local Divisor: number = (SoundObject.Name == 'Tree Base') and 6.0 or 5.0;

		SoundObject.Volume = (NormalizedLevel / Divisor);

		if (NormalizedLevel > 0.05) then
			if not SoundObject.Playing then
				SoundObject:Play();
			end
		elseif SoundObject.Playing then
			SoundObject:Stop();
		end
	end
end

local function ConnectPlaySoundRemote(RemoteObject: Instance): ()
	if not RemoteObject:IsA('RemoteEvent') then return end

	local Connection = RemoteObject.OnClientEvent:Connect(function(SoundName: string): ()
		if not EffectsEnabled or not SoundsContainer or (typeof(SoundName) ~= 'string') then return end

		local FoundSound = SoundsContainer:FindFirstChild(SoundName);

		if FoundSound and FoundSound:IsA('Sound') then
			SoundManager.PlayOneShot(FoundSound, { Bus = 'Effects' });
		end
	end);

	ControllerJanitor:Add(Connection, 'Disconnect', 'PlaySoundRemote');
end

local function WatchBlinkFolderForPlaySound(BlinkFolder: Instance): ()
	local ExistingPlaySound = BlinkFolder:FindFirstChild('PlaySound');

	if ExistingPlaySound then
		ConnectPlaySoundRemote(ExistingPlaySound);

		return;
	end

	ControllerJanitor:Add(BlinkFolder.ChildAdded:Connect(function(AddedChild: Instance): ()
		if (AddedChild.Name == 'PlaySound') then
			ConnectPlaySoundRemote(AddedChild);
			ControllerJanitor:Remove('PlaySoundChildWatch');
		end
	end), 'Disconnect', 'PlaySoundChildWatch');
end



function AudioController.Initialize(): ()
	ControllerJanitor = Janitor.New();
	SoundsContainer = ReplicatedStorage.Library:FindFirstChild('Sounds');
	MapSoundsContainer = SoundsContainer and SoundsContainer:FindFirstChild('Map') or nil;
end

function AudioController.Start(): ()
	---> Sync audio bus mute states reactively from the player's profile settings.
	local DisconnectEffects = ClientDataController.OnChanged('Settings.Audiovisual.SFX', function(NewValue: any): ()
		if (NewValue == nil) then return end

		EffectsEnabled = (NewValue == true);
		SoundManager.SetBusMuted('Effects', not EffectsEnabled);
		SoundManager.SetBusMuted('Interface', not EffectsEnabled);

		if not EffectsEnabled then
			StopAllAmbientMapSounds();
		end
	end);

	local DisconnectMusic = ClientDataController.OnChanged('Settings.Audiovisual.Music', function(NewValue: any): ()
		if (NewValue == nil) then return end

		SoundManager.SetBusMuted('Music', NewValue ~= true);
	end);

	ControllerJanitor:Add(DisconnectEffects, true);
	ControllerJanitor:Add(DisconnectMusic, true);

	local StopEmitterObserver = Observer.ObserveTag('SoundEmitting', function(TaggedInstance: Instance): ((() -> ())?)
		if not TaggedInstance:IsA('BasePart') then
			return nil;
		end

		TrackedEmitters[TaggedInstance] = true;

		return function(): ()
			TrackedEmitters[TaggedInstance] = nil;
		end;
	end);

	ControllerJanitor:Add(StopEmitterObserver, true);

	local AmbientPulse = Pulse.Start({
		Method     = UpdateAmbientEmitters,
		Await      = UpdateIntervalSeconds,
		SignalType = 'Heartbeat',
	});

	ControllerJanitor:Add(AmbientPulse, 'Stop');

	---> Passive PlaySound listener (attaches immediately if present, or whenever the server creates it).
	local ExistingRemote = Library.Communication('PlaySound');

	if ExistingRemote then
		ConnectPlaySoundRemote(ExistingRemote);

		return;
	end

	local BlinkFolder = ReplicatedStorage:FindFirstChild('Blink');

	if BlinkFolder then
		WatchBlinkFolderForPlaySound(BlinkFolder);
	else
		ControllerJanitor:Add(ReplicatedStorage.ChildAdded:Connect(function(AddedChild: Instance): ()
			if (AddedChild.Name == 'Blink') then
				WatchBlinkFolderForPlaySound(AddedChild);
				ControllerJanitor:Remove('BlinkFolderWatch');
			end
		end), 'Disconnect', 'BlinkFolderWatch');
	end
end



return AudioController;