--!strict

---> High-precision per-key cooldown manager backed by os.clock().

export type DebouncerObject = {
	Check:        ((self: DebouncerObject, Key: string, CooldownSeconds: number) -> (boolean)),
	IsActive:     ((self: DebouncerObject, Key: string, CooldownSeconds: number) -> (boolean)),
	GetRemaining: ((self: DebouncerObject, Key: string, CooldownSeconds: number) -> (number)),
	Reset:        ((self: DebouncerObject, Key: string) -> ()),
	Clear:        ((self: DebouncerObject) -> ()),
};

local Debouncer: { [string?]: any } = { };
Debouncer.__index = Debouncer;



function Debouncer.new(): (DebouncerObject)
	local InstanceObject: { [string?]: any } = {
		_LastCalls = { },
	};

	setmetatable(InstanceObject, Debouncer);

	return (InstanceObject :: any) :: DebouncerObject;
end

function Debouncer:IsActive(Key: string, CooldownSeconds: number): (boolean)
	local LastCallTime: number? = (self._LastCalls[Key]);

	if not LastCallTime then
		return false;
	end

	return ((os.clock() - LastCallTime) < CooldownSeconds);
end

function Debouncer:GetRemaining(Key: string, CooldownSeconds: number): (number)
	local LastCallTime: number? = (self._LastCalls[Key]);

	if not LastCallTime then
		return 0.0;
	end

	return math.max(0.0, (CooldownSeconds - (os.clock() - LastCallTime)));
end

function Debouncer:Check(Key: string, CooldownSeconds: number): (boolean)
	local Now: number = os.clock();
	local LastCallTime: number? = (self._LastCalls[Key]);

	if (LastCallTime and ((Now - LastCallTime) < CooldownSeconds)) then
		return true;
	end

	self._LastCalls[Key] = Now;

	return false;
end

function Debouncer:Reset(Key: string): ()
	self._LastCalls[Key] = nil;
end

function Debouncer:Clear(): ()
	table.clear(self._LastCalls);
end



local DefaultDebouncer: DebouncerObject = Debouncer.new();

local ExportedDebouncer: { [string?]: any } = {
	new          = Debouncer.new,
	IsActive     = function(Key: string, CooldownSeconds: number): (boolean)
		return DefaultDebouncer:IsActive(Key, CooldownSeconds);
	end,
	GetRemaining = function(Key: string, CooldownSeconds: number): (number)
		return DefaultDebouncer:GetRemaining(Key, CooldownSeconds);
	end,
	Check        = function(Key: string, CooldownSeconds: number): (boolean)
		return DefaultDebouncer:Check(Key, CooldownSeconds);
	end,
	Reset        = function(Key: string): ()
		DefaultDebouncer:Reset(Key);
	end,
	Clear        = function(): ()
		DefaultDebouncer:Clear();
	end,
};

setmetatable(ExportedDebouncer, {
	__call = function(_: any, Key: string, CooldownSeconds: number): (boolean)
		return DefaultDebouncer:Check(Key, CooldownSeconds);
	end,
});



return ExportedDebouncer :: typeof(ExportedDebouncer);
