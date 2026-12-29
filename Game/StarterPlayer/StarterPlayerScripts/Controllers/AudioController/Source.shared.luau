--!strict

---> Constructor.Controller managing reactive SoundManager bus muting, passive PlaySound network one-shots, and nearest-emitter distance attenuation.

local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ControllersFolder = LocalPlayer:WaitForChild('PlayerScripts'):WaitForChild('Controllers');
local ClientDataController = require(ControllersFolder:WaitForChild('ClientDataController'));

local Constructor = Library.Module.Constructor;
local SoundManager = Library.Module.SoundManager;
local Observer = Library.Module.Observer;
local Pulse = Library.Module.Pulse;

local MaximumHearingDistance: number = 100.0;
local UpdateIntervalSeconds: number = 0.1;

local SoundsContainer: Instance? = nil;
local MapSoundsContainer: Instance? = nil;
local TrackedEmitters: { [BasePart]: boolean } = { };
local EffectsEnabled: boolean = true;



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



local AudioController = Constructor.Controller({
	Name     = 'AudioController',
	Priority = 60,

	Initialize = function(_self: any): ()
		SoundsContainer = ReplicatedStorage.Library:FindFirstChild('Sounds');
		MapSoundsContainer = SoundsContainer and SoundsContainer:FindFirstChild('Map') or nil;
	end,

	Start = function(self: any): ()
		local JanitorReference = self._Janitor;

		local function ConnectPlaySoundRemote(RemoteObject: Instance): ()
			if not RemoteObject:IsA('RemoteEvent') then return end

			local Connection = RemoteObject.OnClientEvent:Connect(function(SoundName: string): ()
				if not EffectsEnabled or not SoundsContainer or (typeof(SoundName) ~= 'string') then return end

				local FoundSound = SoundsContainer:FindFirstChild(SoundName);

				if FoundSound and FoundSound:IsA('Sound') then
					SoundManager.PlayOneShot(FoundSound, { Bus = 'Effects' });
				end
			end);

			JanitorReference:Add(Connection, 'Disconnect', 'PlaySoundRemote');
		end

		local function WatchBlinkFolderForPlaySound(BlinkFolder: Instance): ()
			local ExistingPlaySound = BlinkFolder:FindFirstChild('PlaySound');

			if ExistingPlaySound then
				ConnectPlaySoundRemote(ExistingPlaySound);

				return;
			end

			JanitorReference:Add(BlinkFolder.ChildAdded:Connect(function(AddedChild: Instance): ()
				if (AddedChild.Name == 'PlaySound') then
					ConnectPlaySoundRemote(AddedChild);
					JanitorReference:Remove('PlaySoundChildWatch');
				end
			end), 'Disconnect', 'PlaySoundChildWatch');
		end

		JanitorReference:Add(ClientDataController.OnChanged('Settings.Audiovisual.SFX', function(NewValue: any): ()
			if (NewValue == nil) then return end

			EffectsEnabled = (NewValue == true);
			SoundManager.SetBusMuted('Effects', not EffectsEnabled):SetBusMuted('Interface', not EffectsEnabled);

			if not EffectsEnabled then
				StopAllAmbientMapSounds();
			end
		end), true);

		JanitorReference:Add(ClientDataController.OnChanged('Settings.Audiovisual.Music', function(NewValue: any): ()
			if (NewValue == nil) then return end

			SoundManager.SetBusMuted('Music', NewValue ~= true);
		end), true);

		JanitorReference:Add(Observer.ObserveTag('SoundEmitting', function(TaggedInstance: Instance): ((() -> ())?)
			if not TaggedInstance:IsA('BasePart') then
				return nil;
			end

			TrackedEmitters[TaggedInstance] = true;

			return function(): ()
				TrackedEmitters[TaggedInstance] = nil;
			end;
		end), true);

		JanitorReference:Add(Pulse.Start({
			Method     = UpdateAmbientEmitters,
			Await      = UpdateIntervalSeconds,
			SignalType = 'Heartbeat',
		}), 'Stop');

		local ExistingRemote = Library.Communication('PlaySound');

		if ExistingRemote then
			ConnectPlaySoundRemote(ExistingRemote);

			return;
		end

		local BlinkFolder = ReplicatedStorage:FindFirstChild('Blink');

		if BlinkFolder then
			WatchBlinkFolderForPlaySound(BlinkFolder);
		else
			JanitorReference:Add(ReplicatedStorage.ChildAdded:Connect(function(AddedChild: Instance): ()
				if (AddedChild.Name == 'Blink') then
					WatchBlinkFolderForPlaySound(AddedChild);
					JanitorReference:Remove('BlinkFolderWatch');
				end
			end), 'Disconnect', 'BlinkFolderWatch');
		end
	end,

	Shutdown = function(_self: any): ()
		StopAllAmbientMapSounds();
		table.clear(TrackedEmitters);
	end,
});



return AudioController;
