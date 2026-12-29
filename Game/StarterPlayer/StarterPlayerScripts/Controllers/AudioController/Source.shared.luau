--!strict

---> Constructor.Controller managing reactive SoundManager bus muting, passive PlaySound network one-shots, and nearest-emitter distance attenuation.

local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');

local Library = require(ReplicatedStorage.Library);

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ControllersFolder = LocalPlayer:WaitForChild('PlayerScripts'):WaitForChild('Controllers');
local ClientDataController = require(ControllersFolder:WaitForChild('ClientDataController'));

local Constructor = Library.Module.Constructor;
local Registry = Library.Module.Registry;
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



local function CountTrackedEmitters(): (number)
	local Total: number = 0;

	for _: BasePart in TrackedEmitters do
		Total += 1;
	end

	return Total;
end

local AudioController = Constructor.Controller({
	Name     = 'AudioController',
	Priority = 60,

	ComputedProperties = {
		EffectsEnabled = function(_self: any): (boolean)
			return EffectsEnabled;
		end,
		TrackedEmitterCount = function(_self: any): (number)
			return CountTrackedEmitters();
		end,
	},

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

		JanitorReference:Add(Pulse.Raw.Start({
			Method     = UpdateAmbientEmitters,
			Await      = UpdateIntervalSeconds,
			SignalType = 'Heartbeat',
		}), 'Stop');

		self._Scope:WaitFor(function(): (Instance?)
			local ExistingRemote = Library.Communication('PlaySound');

			if ExistingRemote then
				return ExistingRemote;
			end

			local BlinkFolder = ReplicatedStorage:FindFirstChild('Blink');

			return BlinkFolder and BlinkFolder:FindFirstChild('PlaySound') or nil;
		end, 30.0, 0.25):Then(function(RemoteObject: Instance): ()
			ConnectPlaySoundRemote(RemoteObject);
		end):Catch(function(): () end);
	end,

	Shutdown = function(_self: any): ()
		StopAllAmbientMapSounds();
		table.clear(TrackedEmitters);
	end,
});

Registry.Register('AudioController', {
	Query = function(): ({ EffectsEnabled: boolean, TrackedEmitterCount: number })
		return {
			EffectsEnabled      = EffectsEnabled,
			TrackedEmitterCount = CountTrackedEmitters(),
		};
	end,
	Properties = {
		Count = CountTrackedEmitters,
		EffectsEnabled = function(): (boolean)
			return EffectsEnabled;
		end,
	},
});



return AudioController;
