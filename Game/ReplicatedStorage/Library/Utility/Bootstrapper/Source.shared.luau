--!strict

---> Unified process lifecycle manager combining fluent Registration, Knit-style Promiser-returning Start()/Boot(), reverse-order Shutdown(), and prioritized game:BindToClose hooks.

local Bootstrapper = { };



export type BootstrapperModule = {
	Name:       string?,
	Priority:   number?,
	Initialize: ((self: any) -> ())?,
	Start:      ((self: any) -> ())?,
	Shutdown:   ((self: any) -> ())?,
	[string]:   any,
};

export type StartOptions = {
	FailFast: boolean?,
};

export type CloseHookOptions = {
	Name:        string?,
	Priority:    number?,
	RunInStudio: boolean?,
};

type RegisteredModuleEntry = {
	Identifier: number,
	Name:       string,
	Priority:   number,
	Module:     BootstrapperModule,
};

type CloseHookEntry = {
	Identifier:   number,
	Name:         string,
	Priority:     number,
	RunInStudio:  boolean,
	Disconnected: boolean,
	Callback:     ((RemainingSeconds: number) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;
local Settings = Library.Module.Settings;
local Signal = Library.Module.Signal;
local Promiser = Library.Module.Promiser;
local Pulse = Library.Module.Pulse;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local ShutdownSettings = Settings.ShutdownSettings;
local Players = Services.Players;
local RunService = Services.RunService;

local BootCompletedSignal = Signal.New();
local RegisteredModules: { RegisteredModuleEntry } = { };
local NextModuleIdentifier: number = 0;
local IsBooting: boolean = false;
local IsBooted: boolean = false;
local ActiveBootPromise: any = nil;

local RegisteredCloseHooks: { CloseHookEntry } = { };
local NextHookIdentifier: number = 0;
local IsCloseBound: boolean = false;
local IsClosing: boolean = false;



local function GetSortedModules(): ({ RegisteredModuleEntry })
	local Snapshot: { RegisteredModuleEntry } = table.clone(RegisteredModules);

	table.sort(Snapshot, function(Left: RegisteredModuleEntry, Right: RegisteredModuleEntry): (boolean)
		if (Left.Priority ~= Right.Priority) then
			return (Left.Priority > Right.Priority);
		end

		return (Left.Identifier < Right.Identifier);
	end);

	return Snapshot;
end

local function GetSortedCloseTiers(): ({ { CloseHookEntry } })
	local Snapshot: { CloseHookEntry } = table.clone(RegisteredCloseHooks);

	table.sort(Snapshot, function(Left: CloseHookEntry, Right: CloseHookEntry): (boolean)
		if (Left.Priority ~= Right.Priority) then
			return (Left.Priority > Right.Priority);
		end

		return (Left.Identifier < Right.Identifier);
	end);

	local Tiers: { { CloseHookEntry } } = { };
	local CurrentPriority: number? = nil;
	local CurrentTier: { CloseHookEntry }? = nil;

	for _: number, Entry in Snapshot do
		if (CurrentTier == nil) or (CurrentPriority ~= Entry.Priority) then
			local NewTier: { CloseHookEntry } = { Entry };

			CurrentPriority = Entry.Priority;
			CurrentTier = NewTier;

			table.insert(Tiers, NewTier);
		else
			table.insert(CurrentTier, Entry);
		end
	end

	return Tiers;
end

local function RunCloseTier(Tier: { CloseHookEntry }, IsStudio: boolean, Deadline: number): ()
	local RemainingSeconds: number = math.max(0.0, (Deadline - os.clock()));

	if (RemainingSeconds <= 0.0) then return end

	local HookPromises: { any } = { };

	for _: number, Entry in Tier do
		if Entry.Disconnected then continue end
		if IsStudio and not Entry.RunInStudio then continue end

		local HookPromise = Promiser.New(function(Resolve: (() -> ())): ()
			local HookRemaining: number = math.max(0.0, (Deadline - os.clock()));
			local Success: boolean, ErrorMessage: any = Blunderer.Try(Entry.Callback, HookRemaining);

			if not Success then
				Logger.Warn(`Close hook '{Entry.Name}' failed: {tostring(ErrorMessage)}`, 'Bootstrapper');
			end

			Resolve();
		end);

		table.insert(HookPromises, HookPromise);
	end

	if (#HookPromises == 0) then return end

	local TierPromise = Promiser.AllSettled(HookPromises);
	local TimeoutPromise = Promiser.Delay(RemainingSeconds);

	Promiser.Race({ TierPromise, TimeoutPromise }):Await();
end

local function ExecuteClose(TimeoutOverride: number?): ()
	if IsClosing then return end

	IsClosing = true;

	local IsStudio: boolean = RunService:IsStudio();
	local TimeoutSeconds: number = TimeoutOverride or ShutdownSettings.CloseTimeoutSeconds;
	local Deadline: number = (os.clock() + TimeoutSeconds);

	for _: number, Tier in GetSortedCloseTiers() do
		if (os.clock() >= Deadline) then break end

		RunCloseTier(Tier, IsStudio, Deadline);
	end
end

local function EnsureCloseBound(): ()
	if IsCloseBound or not RunService:IsServer() then return end

	IsCloseBound = true;

	game:BindToClose(function(): ()
		ExecuteClose(nil);
	end);
end



---> Supports both Bootstrapper.Register(Module) and fluent Bootstrapper:Register(Module) chaining.
function Bootstrapper.Register(
	FirstArgument:  any,
	SecondArgument: any,
	ThirdArgument:  any,
	FourthArgument: any
): (any)
	local ModuleTable: BootstrapperModule;
	local NameOverride: string?;
	local PriorityOverride: number?;

	if (FirstArgument == Bootstrapper) then
		ModuleTable = SecondArgument;
		NameOverride = ThirdArgument;
		PriorityOverride = FourthArgument;
	else
		ModuleTable = FirstArgument;
		NameOverride = SecondArgument;
		PriorityOverride = ThirdArgument;
	end

	Ensurer.Rules({
		{ ModuleTable, 'table' },
		{ NameOverride, 'string?' },
		{ PriorityOverride, 'number?' },
	});
	Ensurer.Assert(not IsBooting and not IsBooted, 'Cannot register modules after Bootstrapper.Start() has started.');

	NextModuleIdentifier += 1;

	table.insert(RegisteredModules, {
		Identifier = NextModuleIdentifier,
		Name       = NameOverride or ModuleTable.Name or `Module_{NextModuleIdentifier}`,
		Priority   = PriorityOverride or ModuleTable.Priority or 0,
		Module     = ModuleTable,
	});

	return Bootstrapper;
end

function Bootstrapper.RegisterList(FirstArgument: any, SecondArgument: any?): (any)
	local Modules: { BootstrapperModule } = if (FirstArgument == Bootstrapper) then SecondArgument else FirstArgument;

	Ensurer.Rules({
		{ Modules, 'table' },
	});

	for _: number, ModuleTable in Modules do
		Bootstrapper.Register(ModuleTable, nil, nil);
	end

	return Bootstrapper;
end

function Bootstrapper.Start(FirstArgument: any?, SecondArgument: any?): (any)
	local Options: StartOptions? = if (FirstArgument == Bootstrapper) then SecondArgument else FirstArgument;

	if ActiveBootPromise then
		return ActiveBootPromise;
	end

	local FailFast: boolean = (typeof(Options) == 'table') and (Options.FailFast == true) or false;

	IsBooting = true;

	ActiveBootPromise = Promiser.New(function(Resolve: ((number) -> ()), Reject: ((any) -> ())): ()
		local StartClock: number = os.clock();
		local OrderedModules = GetSortedModules();

		---> Stage 1: Sequential priority-ordered Initialize() so dependencies exist before Start().
		for _: number, Entry in OrderedModules do
			local InitializeMethod = Entry.Module.Initialize;

			if (typeof(InitializeMethod) == 'function') then
				local Success: boolean, ErrorMessage: any = Blunderer.Try(InitializeMethod, Entry.Module);

				if not Success then
					Logger.Warn(`Initialize() failed for '{Entry.Name}': {tostring(ErrorMessage)}`, 'Bootstrapper');

					if FailFast then
						IsBooting = false;
						Reject(`Initialize() failed for '{Entry.Name}': {tostring(ErrorMessage)}`);

						return;
					end
				end
			end
		end

		---> Stage 2: Concurrent priority-ordered Start() tracked via Promiser so callers can chain :Then/:Catch/:Await.
		local StartPromises: { any } = { };

		for _: number, Entry in OrderedModules do
			local StartMethod = Entry.Module.Start;

			if (typeof(StartMethod) == 'function') then
				local StartPromise = Promiser.New(function(ResolveStart: (() -> ()), RejectStart: ((any) -> ())): ()
					local Success: boolean, ResultOrError: any = Blunderer.Try(StartMethod, Entry.Module);

					if not Success then
						Logger.Warn(`Start() failed for '{Entry.Name}': {tostring(ResultOrError)}`, 'Bootstrapper');

						if FailFast then
							RejectStart(`Start() failed for '{Entry.Name}': {tostring(ResultOrError)}`);

							return;
						end
					elseif Promiser.Is(ResultOrError) then
						local Succeeded: boolean, InnerError: any = (ResultOrError :: any):Await();

						if not Succeeded then
							Logger.Warn(`Asynchronous Start() rejected for '{Entry.Name}': {tostring(InnerError)}`, 'Bootstrapper');

							if FailFast then
								RejectStart(InnerError);

								return;
							end
						end
					end

					ResolveStart();
				end);

				table.insert(StartPromises, StartPromise);
			end
		end

		if (#StartPromises > 0) then
			local CombinedPromise = FailFast and Promiser.All(StartPromises) or Promiser.AllSettled(StartPromises);
			local AllSucceeded: boolean, FailureReason: any = CombinedPromise:Await();

			if not AllSucceeded and FailFast then
				IsBooting = false;
				Reject(FailureReason);

				return;
			end
		end

		IsBooting = false;
		IsBooted = true;

		local ElapsedMilliseconds: number = ((os.clock() - StartClock) * 1000.0);
		Logger.Print(`Booted {#OrderedModules} modules in {string.format('%.2f', ElapsedMilliseconds)}ms.`, 'Bootstrapper');

		BootCompletedSignal:Fire(ElapsedMilliseconds);
		Resolve(ElapsedMilliseconds);
	end);

	return ActiveBootPromise;
end

function Bootstrapper.Boot(FirstArgument: any?, SecondArgument: any?): (any)
	return Bootstrapper.Start(FirstArgument, SecondArgument);
end

function Bootstrapper.Shutdown(): (any)
	local OrderedModules = GetSortedModules();

	return Promiser.New(function(Resolve: (() -> ())): ()
		---> Shut down in reverse boot order so dependents tear down before core services.
		for Index: number = #OrderedModules, 1, -1 do
			local Entry = OrderedModules[Index];
			local ShutdownMethod = Entry.Module.Shutdown;

			if (typeof(ShutdownMethod) == 'function') then
				local Success: boolean, ErrorMessage: any = Blunderer.Try(ShutdownMethod, Entry.Module);

				if not Success then
					Logger.Warn(`Shutdown() failed for '{Entry.Name}': {tostring(ErrorMessage)}`, 'Bootstrapper');
				end
			end
		end

		Resolve();
	end);
end

function Bootstrapper.IsBooted(): (boolean)
	return IsBooted;
end

function Bootstrapper.WaitForBoot(): ()
	if IsBooted then return end

	BootCompletedSignal:Wait();
end

function Bootstrapper.WhenBooted(): (any)
	if IsBooted then
		return Promiser.Resolve();
	end

	if ActiveBootPromise then
		return ActiveBootPromise;
	end

	return Promiser.FromEvent(BootCompletedSignal);
end

function Bootstrapper.OnClose(
	Callback: ((RemainingSeconds: number) -> ()),
	Options:  CloseHookOptions?
): (() -> ())
	Ensurer.Rules({
		{ Callback, 'function' },
		{ Options, 'table?' },
	});

	if not RunService:IsServer() or IsClosing then
		return function(): () end :: (() -> ());
	end

	EnsureCloseBound();

	NextHookIdentifier += 1;

	local ResolvedOptions: CloseHookOptions = Options or { };
	local EntryIdentifier: number = NextHookIdentifier;

	local Entry: CloseHookEntry = {
		Identifier   = EntryIdentifier,
		Name         = ResolvedOptions.Name or `CloseHook_{EntryIdentifier}`,
		Priority     = ResolvedOptions.Priority or 0,
		RunInStudio  = (ResolvedOptions.RunInStudio == true),
		Disconnected = false,
		Callback     = Callback,
	};

	table.insert(RegisteredCloseHooks, Entry);

	return function(): ()
		if Entry.Disconnected then return end

		Entry.Disconnected = true;

		for Index: number, Existing in RegisteredCloseHooks do
			if (Existing.Identifier == EntryIdentifier) then
				table.remove(RegisteredCloseHooks, Index);

				break;
			end
		end
	end :: (() -> ());
end

function Bootstrapper.HoldUntilEmpty(TimeoutSeconds: number?, PollIntervalSeconds: number?): ()
	Ensurer.Rules({
		{ TimeoutSeconds, 'number?' },
		{ PollIntervalSeconds, 'number?' },
	});

	if not RunService:IsServer() then return end
	if (#Players:GetPlayers() == 0) then return end

	local Timeout: number = TimeoutSeconds or ShutdownSettings.CloseTimeoutSeconds;
	local PollInterval: number = PollIntervalSeconds or ShutdownSettings.PollIntervalSeconds;

	local Handle: any;

	Handle = Pulse.Start({
		Method = function(): ()
			if (#Players:GetPlayers() == 0) and Handle then
				Handle:Stop();
			end
		end,
		Await          = PollInterval,
		SignalType     = 'Heartbeat',
		Timeout        = Timeout,
		WaitForTimeout = true,
	});

	if Handle then
		Handle:Await();
	end
end

function Bootstrapper.IsClosing(): (boolean)
	return IsClosing;
end

function Bootstrapper.TriggerClose(TimeoutOverride: number?): ()
	Ensurer.Rules({
		{ TimeoutOverride, 'number?' },
	});

	if not RunService:IsServer() then return end

	ExecuteClose(TimeoutOverride);
end



function Bootstrapper.Registered(): ({ { Name: string, Priority: number } })
	local Ordered = GetSortedModules();
	local Snapshot: { { Name: string, Priority: number } } = table.create(#Ordered);

	for Index: number, Entry in Ordered do
		Snapshot[Index] = {
			Name     = Entry.Name,
			Priority = Entry.Priority,
		};
	end

	return Snapshot;
end

function Bootstrapper.CloseHooks(): ({ { Name: string, Priority: number, RunInStudio: boolean } })
	local Snapshot: { { Name: string, Priority: number, RunInStudio: boolean } } = { };

	for _: number, Entry in RegisteredCloseHooks do
		if not Entry.Disconnected then
			table.insert(Snapshot, {
				Name        = Entry.Name,
				Priority    = Entry.Priority,
				RunInStudio = Entry.RunInStudio,
			});
		end
	end

	return Snapshot;
end

Bootstrapper.BootCompleted = BootCompletedSignal;

Nester.AttachModuleProperties(Bootstrapper, {
	Booted = function(): (boolean)
		return IsBooted;
	end,
	Booting = function(): (boolean)
		return IsBooting;
	end,
	Closing = function(): (boolean)
		return IsClosing;
	end,
	ModuleCount = function(): (number)
		return #RegisteredModules;
	end,
});

Registry.Register('Bootstrapper', {
	Query = Bootstrapper.Registered,
	Members = {
		CloseHooks = Bootstrapper.CloseHooks,
	},
	Properties = {
		Count = function(): (number)
			return #RegisteredModules;
		end,
		Booted = function(): (boolean)
			return IsBooted;
		end,
		Closing = function(): (boolean)
			return IsClosing;
		end,
	},
});



return Bootstrapper;
