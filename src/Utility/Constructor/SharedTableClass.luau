--!strict

local UtilityFolder: Instance = ((script.Parent :: Instance).Parent :: Instance);
local TableFolder: Instance = UtilityFolder:FindFirstChild('Table') :: Instance;

local Compare = require(TableFolder:FindFirstChild('Comparer') :: ModuleScript);
local Expand = require(TableFolder:FindFirstChild('Expander') :: ModuleScript);
local Find = require(TableFolder:FindFirstChild('Finder') :: ModuleScript);
local Flatten = require(TableFolder:FindFirstChild('Flattener') :: ModuleScript);
local Modify = require(TableFolder:FindFirstChild('Modifier') :: ModuleScript);
local Return = require(TableFolder:FindFirstChild('Returner') :: ModuleScript);
local Shuffle = require(TableFolder:FindFirstChild('Shuffler') :: ModuleScript);



return {
	{ },
	{
		Find = function(self: any, Keys: { [number?]: any }?, Disambiguations: { [number?]: any }?): ( ... any)
			if (Keys and (next(Keys) ~= nil)) then
				local Requested: { [number?]: any } = { };

				for i: number, Key: any in Keys do
					local ShouldDisambiguate: boolean? = Disambiguations and Disambiguations[i] or nil;
					local FoundValue: any = Find((self.Data), Key, ShouldDisambiguate);

					Requested[i] = FoundValue;
				end

				return table.unpack(Requested, 1, #Keys);
			end

			return (self.Data);
		end,

		Flatten = function(self: any, Disambiguate: boolean?, KeepTables: boolean?): ({ [any]: any })
			return Flatten((self.Data), Disambiguate, KeepTables);
		end,

		Expand = function(self: any, SimplifyIndex: boolean?): ({ [any]: any })
			return Expand((self.Data), SimplifyIndex);
		end,

		Modify = function(
			self:            any,
			Keys:            { [any]: any },
			NewValues:       { [number?]: any }?,
			NewKeys:         { [number?]: any }?,
			Disambiguations: { [number?]: boolean }?
		): (any)
			if (NewValues and (next(NewValues) ~= nil)) then
				for i: number, Key: any in Keys do
					local ResolvedNewKey: any = NewKeys and (NewKeys[i]) or nil;
					local ShouldDisambiguate: boolean? = Disambiguations and (Disambiguations[i]) or nil;

					Modify((self.Data), Key, NewValues[i], ResolvedNewKey, ShouldDisambiguate);
				end
			else
				for ExistingKey: any, _: any in pairs(table.clone(self.Data)) do
					self.Data[ExistingKey] = nil;
				end

				for ReplacementKey: any, ReplacementValue: any in Keys do
					self.Data[ReplacementKey] = ReplacementValue;
				end
			end

			return self;
		end,

		Compare = function(
			self:             any,
			ComparisonTables: { [number?]: { [any]: any } },
			ComparisonMode:   number?,
			SimplifyIndex:    boolean?
		): ( ... boolean)
			local Requested: { [number?]: boolean } = { };

			for i: number, ComparisonTable: { [any]: any }? in ComparisonTables do
				if ComparisonTable then
					Requested[i] = Compare((self.Data), ComparisonTable, ComparisonMode, SimplifyIndex);
				end
			end

			return table.unpack(Requested, 1, #ComparisonTables);
		end,

		Return = function(self: any, ReturnType: string, Order: { [any]: any }?): ( ... any)
			return Return((self.Data), ReturnType, Order);
		end,

		Shuffle = function(self: any, RandomObject: Random?, InPlace: boolean?): ({ [number?]: any })
			return Shuffle((self.Data), RandomObject, InPlace);
		end,
	},
	{ },
} :: { [number?]: { [string?]: (( ... any) -> ( ... any)) } };
