--!strict

---> High-precision per-key cooldown manager backed by os.clock() with automatic expiry tracking and Prune() cleanup.

local Debouncer = { };
Debouncer.__index = Debouncer;

local ExportedDebouncer = { };



export type DebouncerObject = {
	Check:        ((self: DebouncerObject, Key: string, CooldownSeconds: number) -> (boolean)),
	IsActive:     ((self: DebouncerObject, Key: string, CooldownSeconds: number?) -> (boolean)),
	GetRemaining: ((self: DebouncerObject, Key: string, CooldownSeconds: number?) -> (number)),
	Reset:        ((self: DebouncerObject, Key: string) -> ()),
	Prune:        ((self: DebouncerObject) -> (number)),
	Clear:        ((self: DebouncerObject) -> ()),
};

type CooldownRecord = {
	StartedAt: number,
	ExpiresAt: number,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Ensurer = Library.Module.Ensurer;



function Debouncer.New(): (DebouncerObject)
	local InstanceObject = {
		_Records = { } :: { [string]: CooldownRecord },
	};

	setmetatable(InstanceObject, Debouncer);

	return (InstanceObject :: any) :: DebouncerObject;
end

function Debouncer:IsActive(Key: string, CooldownSeconds: number?): (boolean)
	Ensurer.Rules({
		{ Key, 'string' },
		{ CooldownSeconds, 'number?' },
	});

	local Record: CooldownRecord? = self._Records[Key];

	if not Record then
		return false;
	end

	local Now: number = os.clock();
	local Deadline: number = CooldownSeconds and (Record.StartedAt + CooldownSeconds) or Record.ExpiresAt;

	if (Now >= Deadline) then
		if not CooldownSeconds then
			self._Records[Key] = nil;
		end

		return false;
	end

	return true;
end

function Debouncer:GetRemaining(Key: string, CooldownSeconds: number?): (number)
	Ensurer.Rules({
		{ Key, 'string' },
		{ CooldownSeconds, 'number?' },
	});

	local Record: CooldownRecord? = self._Records[Key];

	if not Record then
		return 0.0;
	end

	local Deadline: number = CooldownSeconds and (Record.StartedAt + CooldownSeconds) or Record.ExpiresAt;

	return math.max(0.0, (Deadline - os.clock()));
end

function Debouncer:Check(Key: string, CooldownSeconds: number): (boolean)
	Ensurer.Rules({
		{ Key, 'string' },
		{ CooldownSeconds, 'number' },
	});

	local Now: number = os.clock();
	local Record: CooldownRecord? = self._Records[Key];

	if Record and ((Now - Record.StartedAt) < CooldownSeconds) then
		return true;
	end

	self._Records[Key] = {
		StartedAt = Now,
		ExpiresAt = (Now + CooldownSeconds),
	};

	return false;
end

function Debouncer:Reset(Key: string): ()
	Ensurer.Rules({
		{ Key, 'string' },
	});

	self._Records[Key] = nil;
end

function Debouncer:Prune(): (number)
	local Now: number = os.clock();
	local RemovedCount: number = 0;

	for EntryKey: string, Record: CooldownRecord in self._Records do
		if (Now >= Record.ExpiresAt) then
			self._Records[EntryKey] = nil;
			RemovedCount += 1;
		end
	end

	return RemovedCount;
end

function Debouncer:Clear(): ()
	table.clear(self._Records);
end



local DefaultDebouncer = Debouncer.New();

ExportedDebouncer.New = Debouncer.New;

function ExportedDebouncer.IsActive(Key: string, CooldownSeconds: number?): (boolean)
	return DefaultDebouncer:IsActive(Key, CooldownSeconds);
end

function ExportedDebouncer.GetRemaining(Key: string, CooldownSeconds: number?): (number)
	return DefaultDebouncer:GetRemaining(Key, CooldownSeconds);
end

function ExportedDebouncer.Check(Key: string, CooldownSeconds: number): (boolean)
	return DefaultDebouncer:Check(Key, CooldownSeconds);
end

function ExportedDebouncer.Reset(Key: string): ()
	DefaultDebouncer:Reset(Key);
end

function ExportedDebouncer.Prune(): (number)
	return DefaultDebouncer:Prune();
end

function ExportedDebouncer.Clear(): ()
	DefaultDebouncer:Clear();
end

setmetatable(ExportedDebouncer, {
	__call = function(_TargetTable: any, Key: string, CooldownSeconds: number): (boolean)
		return DefaultDebouncer:Check(Key, CooldownSeconds);
	end,
});



return ExportedDebouncer;