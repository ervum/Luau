--!strict

return function(SafetyBlacklist: { [number?]: { [number?]: string } }?, ReconstructCallback: (( ... any) -> (any))?): ({ [number?]: { [string?]: any } })
	local Blacklist: { [number?]: { [number?]: string } } = SafetyBlacklist or { };

	return {
		{ },
		{
			['Deconstruct'] = function(self: any): ({ [number?]: any })
				local DeconstructedMethods: { [string?]: (( ... any) -> ( ... any)) } = { };
				local MethodsList: { [string?]: any } = table.clone(self);

				MethodsList.Data = nil;
				MethodsList.Deconstruct = nil;
				MethodsList.SafeDeconstruct = nil;
				MethodsList.Reconstruct = nil;
				MethodsList.SafeReconstruct = nil;

				for MethodName: string?, MethodValue: any in MethodsList do
					if (MethodName and (typeof(MethodValue) == 'function')) then
						DeconstructedMethods[MethodName] = MethodValue;
					end
				end

				return {
					(self.Data),
					DeconstructedMethods,
					getmetatable(self),
					{ { }, { }, { } },
					Blacklist,
				};
			end,

			['Reconstruct'] = function(self: any): (any)
				local Builder: (( ... any) -> (any))? = ReconstructCallback or (self.Construct);

				if not Builder then
					error('[Luau-Systems SharedConstructionClass] No Construct callback available for Reconstruct.');
				end

				return Builder(table.unpack(self:Deconstruct()));
			end,

			['SafeDeconstruct'] = function(self: any): ({ [number?]: any })
				local DeconstructionData: { [number?]: any } = self:Deconstruct();

				for BlacklistedDataIndex: number, BlacklistedList: { [number?]: string }? in Blacklist do
					local TargetSection: any = (DeconstructionData[BlacklistedDataIndex]);

					if ((typeof(TargetSection) == 'table') and BlacklistedList) then
						for _: number, BlacklistedItem: string? in BlacklistedList do
							if BlacklistedItem then
								TargetSection[BlacklistedItem] = nil;
							end
						end
					end
				end

				return DeconstructionData;
			end,

			['SafeReconstruct'] = function(self: any): (any)
				local Builder: (( ... any) -> (any))? = ReconstructCallback or (self.Construct);

				if not Builder then
					error('[Luau-Systems SharedConstructionClass] No Construct callback available for SafeReconstruct.');
				end

				return Builder(table.unpack(self:SafeDeconstruct()));
			end,
		},
		{ },
	};
end
