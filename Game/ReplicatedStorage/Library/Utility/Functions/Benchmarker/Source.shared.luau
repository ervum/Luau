--!strict

---> High-precision function micro-benchmarker supporting warmup passes, sparse arguments, Logger reporting, and head-to-head comparisons.

local Benchmarker = { };



export type BenchmarkResult = {
	Name:           string,
	Iterations:     number,
	TotalSeconds:   number,
	AverageSeconds: number,
	MinimumSeconds: number,
	MaximumSeconds: number,
};

export type BenchmarkEntry = {
	Name:       string,
	Method:     (( ... any) -> ( ... any)),
	Arguments:  { [any]: any }?,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;



local function GetHighestIndex(SourceTable: { [any]: any }): (number)
	local HighestIndex: number = 0;

	for EntryKey: any in SourceTable do
		if (typeof(EntryKey) == 'number') and (EntryKey == math.floor(EntryKey)) and (EntryKey > HighestIndex) then
			HighestIndex = EntryKey;
		end
	end

	return HighestIndex;
end

local function ExecuteBenchmark(
	Method:           (( ... any) -> ( ... any)),
	MethodName:       string?,
	Iterations:       number?,
	Arguments:        { [any]: any }?,
	WarmupIterations: number?,
	ShouldLog:        boolean?
): (BenchmarkResult)
	local Count: number = (Iterations and (Iterations >= 1)) and math.floor(Iterations) or 1;
	local WarmupCount: number = (WarmupIterations and (WarmupIterations > 0)) and math.floor(WarmupIterations) or 0;
	local ArgumentCount: number = Arguments and GetHighestIndex(Arguments) or 0;

	for _: number = 1, WarmupCount do
		if Arguments then
			Method(table.unpack(Arguments, 1, ArgumentCount));
		else
			Method();
		end
	end

	local TotalSeconds: number = 0.0;
	local MinimumSeconds: number = math.huge;
	local MaximumSeconds: number = 0.0;

	for _: number = 1, Count do
		local StartClock: number = os.clock();

		if Arguments then
			Method(table.unpack(Arguments, 1, ArgumentCount));
		else
			Method();
		end

		local IterationDuration: number = (os.clock() - StartClock);
		TotalSeconds += IterationDuration;

		if (IterationDuration < MinimumSeconds) then
			MinimumSeconds = IterationDuration;
		end

		if (IterationDuration > MaximumSeconds) then
			MaximumSeconds = IterationDuration;
		end
	end

	local Result: BenchmarkResult = {
		Name           = MethodName or 'UnnamedBenchmark',
		Iterations     = Count,
		TotalSeconds   = TotalSeconds,
		AverageSeconds = (TotalSeconds / Count),
		MinimumSeconds = MinimumSeconds,
		MaximumSeconds = MaximumSeconds,
	};

	if ShouldLog then
		Logger.Print(
			`{Result.Name} ({Result.Iterations}x) -> Total: {string.format('%.4f', (Result.TotalSeconds * 1000.0))}ms | Avg: {string.format('%.4f', (Result.AverageSeconds * 1000.0))}ms | Min: {string.format('%.4f', (Result.MinimumSeconds * 1000.0))}ms | Max: {string.format('%.4f', (Result.MaximumSeconds * 1000.0))}ms`,
			'Benchmarker'
		);
	end

	return Result;
end



function Benchmarker.Run(
	Method:           (( ... any) -> ( ... any)),
	MethodName:       string?,
	Iterations:       number?,
	Arguments:        { [any]: any }?,
	WarmupIterations: number?,
	ShouldLog:        boolean?
): (BenchmarkResult)
	Ensurer.Rules({
		{ Method, 'function' },
		{ MethodName, 'string?' },
		{ Iterations, 'number?' },
		{ Arguments, 'table?' },
		{ WarmupIterations, 'number?' },
		{ ShouldLog, 'boolean?' },
	});

	return Blunderer.Run(ExecuteBenchmark, { Method, MethodName, Iterations, Arguments, WarmupIterations, ShouldLog });
end

function Benchmarker.Compare(
	Entries:          { BenchmarkEntry },
	Iterations:       number?,
	WarmupIterations: number?,
	ShouldLog:        boolean?
): ({ BenchmarkResult })
	Ensurer.Rules({
		{ Entries, 'table' },
		{ Iterations, 'number?' },
		{ WarmupIterations, 'number?' },
	});

	local Results: { BenchmarkResult } = table.create(#Entries);

	for Index: number, Entry in Entries do
		Results[Index] = Benchmarker.Run(
			Entry.Method,
			Entry.Name,
			Iterations,
			Entry.Arguments,
			WarmupIterations,
			ShouldLog
		);
	end

	table.sort(Results, function(Left: BenchmarkResult, Right: BenchmarkResult): (boolean)
		return (Left.AverageSeconds < Right.AverageSeconds);
	end);

	return Results;
end



setmetatable(Benchmarker, {
	__call = function(
		_TargetTable:     any,
		Method:           (( ... any) -> ( ... any)),
		MethodName:       string?,
		Iterations:       number?,
		Arguments:        { [any]: any }?,
		WarmupIterations: number?,
		ShouldLog:        boolean?
	): (BenchmarkResult)
		return Benchmarker.Run(Method, MethodName, Iterations, Arguments, WarmupIterations, ShouldLog);
	end,
});



return Benchmarker;