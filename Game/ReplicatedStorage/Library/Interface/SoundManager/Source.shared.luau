--!strict

---> SoundGroup bus mixer with 2D/3D one-shot playback, Mathematics pitch jitter, DebrisGobbler cleanup, and TweenManager music crossfading.

local SoundManager = { };



export type BusName = ('Master' | 'Music' | 'Effects' | 'Interface');

export type OneShotOptions = {
	Bus:              BusName?,
	Volume:           number?,
	PlaybackSpeed:    number?,
	PitchJitter:      number?,
	Position:         Vector3?,
	ParentInstance:   Instance?,
	RollOffMinimum:   number?,
	RollOffMaximum:   number?,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;
local Cacher = Library.Module.Cacher;
local DebrisGobbler = Library.Module.DebrisGobbler;
local Mathematics = Library.Module.Mathematics;
local TweenManager = Library.Module.TweenManager;
local Ensurer = Library.Module.Ensurer;

local SoundService = Services.SoundService;
local Workspace = Services.Workspace;

local BusGroups: { [string]: SoundGroup } = { };
local BusSavedVolumes: { [string]: number } = { };
local ActiveMusicSound: Sound? = nil;
local ActiveMusicTween: Tween? = nil;



local function EnsureBusGroups(): ()
	if BusGroups.Master and BusGroups.Master.Parent then return end

	local MasterGroup = SoundService:FindFirstChild('MasterBus') or Cacher('SoundGroup', 'MasterBus', SoundService, {
		Volume = 1.0,
	});
	BusGroups.Master = MasterGroup :: SoundGroup;
	BusSavedVolumes.Master = (MasterGroup :: SoundGroup).Volume;

	for _: number, ChildName: string in { 'Music', 'Effects', 'Interface' } do
		local GroupName: string = `{ChildName}Bus`;
		local Existing = MasterGroup:FindFirstChild(GroupName) or Cacher('SoundGroup', GroupName, MasterGroup, {
			Volume = 1.0,
		});
		BusGroups[ChildName] = Existing :: SoundGroup;
		BusSavedVolumes[ChildName] = (Existing :: SoundGroup).Volume;
	end
end

local function CreateSoundInstance(SoundSource: (string | Sound), Bus: BusName): (Sound)
	EnsureBusGroups();

	local SoundInstance: Sound;

	if (typeof(SoundSource) == 'Instance') then
		SoundInstance = SoundSource:Clone();
	else
		SoundInstance = Cacher('Sound', 'ManagedSound', nil, {
			SoundId = SoundSource,
		}) :: Sound;
	end

	SoundInstance.SoundGroup = BusGroups[Bus] or BusGroups.Effects;

	return SoundInstance;
end



function SoundManager.GetBus(Bus: BusName): (SoundGroup)
	EnsureBusGroups();

	return BusGroups[Bus] or BusGroups.Master;
end

function SoundManager.SetBusVolume(FirstArgument: any, SecondArgument: any, ThirdArgument: any?): (any)
	local Bus: BusName = if (FirstArgument == SoundManager) then SecondArgument else FirstArgument;
	local Volume: number = if (FirstArgument == SoundManager) then ThirdArgument else SecondArgument;

	Ensurer.Rules({
		{ Bus, 'string' },
		{ Volume, 'number' },
	});

	local ClampedVolume: number = math.clamp(Volume, 0.0, 2.0);
	local Group = SoundManager.GetBus(Bus);

	BusSavedVolumes[Bus] = ClampedVolume;
	Group.Volume = ClampedVolume;

	return SoundManager;
end

function SoundManager.SetBusMuted(FirstArgument: any, SecondArgument: any, ThirdArgument: any?): (any)
	local Bus: BusName = if (FirstArgument == SoundManager) then SecondArgument else FirstArgument;
	local IsMuted: boolean = if (FirstArgument == SoundManager) then ThirdArgument else SecondArgument;

	Ensurer.Rules({
		{ Bus, 'string' },
		{ IsMuted, 'boolean' },
	});

	local Group = SoundManager.GetBus(Bus);
	Group.Volume = IsMuted and 0.0 or (BusSavedVolumes[Bus] or 1.0);

	return SoundManager;
end

function SoundManager.PlayOneShot(SoundSource: (string | Sound), Options: OneShotOptions?): (Sound)
	local ResolvedOptions: OneShotOptions = Options or { };
	local Bus: BusName = ResolvedOptions.Bus or 'Effects';
	local SoundInstance = CreateSoundInstance(SoundSource, Bus);

	if ResolvedOptions.Volume then
		SoundInstance.Volume = ResolvedOptions.Volume;
	end

	local BaseSpeed: number = ResolvedOptions.PlaybackSpeed or SoundInstance.PlaybackSpeed;

	if ResolvedOptions.PitchJitter and (ResolvedOptions.PitchJitter > 0.0) then
		local Jitter: number = Mathematics.RandomFloat(-ResolvedOptions.PitchJitter, ResolvedOptions.PitchJitter);
		SoundInstance.PlaybackSpeed = math.max(0.1, (BaseSpeed + Jitter));
	else
		SoundInstance.PlaybackSpeed = BaseSpeed;
	end

	if ResolvedOptions.RollOffMinimum then
		SoundInstance.RollOffMinDistance = ResolvedOptions.RollOffMinimum;
	end

	if ResolvedOptions.RollOffMaximum then
		SoundInstance.RollOffMaxDistance = ResolvedOptions.RollOffMaximum;
	end

	local CleanupTarget: Instance = SoundInstance;

	if ResolvedOptions.Position then
		local WorldAttachment = Cacher('Attachment', 'SoundAnchor', Workspace.Terrain, {
			WorldPosition = ResolvedOptions.Position,
		});
		SoundInstance.Parent = WorldAttachment;
		CleanupTarget = WorldAttachment;
	else
		SoundInstance.Parent = ResolvedOptions.ParentInstance or SoundService;
	end

	SoundInstance.Looped = false;
	SoundInstance:Play();

	local EstimatedDuration: number = (SoundInstance.TimeLength > 0.0)
		and ((SoundInstance.TimeLength / math.max(SoundInstance.PlaybackSpeed, 0.1)) + 0.5)
		or 8.0;

	SoundInstance.Ended:Once(function(): ()
		DebrisGobbler:RemoveItem(CleanupTarget);

		if CleanupTarget.Parent then
			CleanupTarget:Destroy();
		end
	end);

	DebrisGobbler:AddItem(CleanupTarget, EstimatedDuration);

	return SoundInstance;
end

function SoundManager.PlayMusic(SoundSource: (string | Sound), FadeDuration: number?, TargetVolume: number?): (Sound)
	EnsureBusGroups();

	local IncomingSoundId: string = (typeof(SoundSource) == 'Instance') and SoundSource.SoundId or SoundSource;

	if ActiveMusicSound and ActiveMusicSound.Parent and (ActiveMusicSound.SoundId == IncomingSoundId) then
		return ActiveMusicSound;
	end

	local Duration: number = FadeDuration or 2.0;
	
	if ActiveMusicTween then
		ActiveMusicTween:Cancel();
		ActiveMusicTween = nil;
	end

	if ActiveMusicSound then
		local OutgoingSound = ActiveMusicSound;
		ActiveMusicSound = nil;

		local FadeOut = TweenManager.Play(OutgoingSound, { Volume = 0.0 }, Duration);
		FadeOut.Completed:Once(function(): ()
			OutgoingSound:Stop();
			OutgoingSound:Destroy();
		end);
	end

	local NextSound = CreateSoundInstance(SoundSource, 'Music');
	local ResolvedVolume: number = TargetVolume or NextSound.Volume;

	NextSound.Looped = true;
	NextSound.Volume = 0.0;
	NextSound.Parent = SoundService;
	NextSound:Play();

	ActiveMusicSound = NextSound;
	ActiveMusicTween = TweenManager.Play(NextSound, { Volume = ResolvedVolume }, Duration);

	return NextSound;
end

function SoundManager.StopMusic(FadeDuration: number?): ()
	if not ActiveMusicSound then return end

	local OutgoingSound = ActiveMusicSound;
	ActiveMusicSound = nil;

	if ActiveMusicTween then
		ActiveMusicTween:Cancel();
		ActiveMusicTween = nil;
	end

	local FadeOut = TweenManager.Play(OutgoingSound, { Volume = 0.0 }, FadeDuration or 1.5);
	FadeOut.Completed:Once(function(): ()
		OutgoingSound:Stop();
		OutgoingSound:Destroy();
	end);
end



function SoundManager.ActiveMusic(): (Sound?)
	return ActiveMusicSound;
end

function SoundManager.BusNames(): ({ BusName })
	return { 'Master', 'Music', 'Effects', 'Interface' };
end

Nester.AttachModuleProperties(SoundManager, {
	CurrentMusic = function(): (Sound?)
		return ActiveMusicSound;
	end,
});

Registry.Register('SoundManager', {
	Query = function(): ({ CurrentMusic: Sound?, Buses: { BusName } })
		return {
			CurrentMusic = ActiveMusicSound,
			Buses        = SoundManager.BusNames(),
		};
	end,
	Properties = {
		CurrentMusic = function(): (Sound?)
			return ActiveMusicSound;
		end,
	},
});



return SoundManager;