--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = (UtilityFolder.Parent :: Instance):FindFirstChild('Shared') :: Instance;
local Types = require(SharedFolder:FindFirstChild('Types') :: ModuleScript);
local Blunder = require((script.Parent :: Instance):FindFirstChild('Blunderer') :: ModuleScript);



export type BenchmarkResult = Types.BenchmarkResult;



local function RunBenchmark(Method: (( ... any) -> ( ... any)), MethodName: string?, Iterations: number?, Arguments: { [number?]: any }?): (BenchmarkResult)
	local Count: number = (Iterations and (Iterations >= 1)) and math.floor(Iterations) or 1;
	local TotalSeconds: number = 0.0;
	local MinSeconds: number = (math.huge);
	local MaxSeconds: number = 0.0;

	for i: number = 1, Count do
		local StartClock: number = os.clock();

		if Arguments then
			Method(table.unpack(Arguments, 1, #Arguments));
		else
			Method();
		end

		local IterationDuration: number = (os.clock() - StartClock);
		TotalSeconds += IterationDuration;

		if (IterationDuration < MinSeconds) then
			MinSeconds = IterationDuration;
		end

		if (IterationDuration > MaxSeconds) then
			MaxSeconds = IterationDuration;
		end
	end

	return {
		Name           = MethodName or 'UnnamedBenchmark',
		Iterations     = Count,
		TotalSeconds   = TotalSeconds,
		AverageSeconds = (TotalSeconds / Count),
		MinSeconds     = MinSeconds,
		MaxSeconds     = MaxSeconds,
	};
end



return function(Method: (( ... any) -> ( ... any)), MethodName: string?, Iterations: number?, Arguments: { [number?]: any }?): (BenchmarkResult)
	return Blunder(RunBenchmark, { Method, MethodName, Iterations, Arguments });
end
