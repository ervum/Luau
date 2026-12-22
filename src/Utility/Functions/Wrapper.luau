--!strict

return function(Method: (( ... any) -> ( ... any)), WrapperFunction: (( ... any) -> ( ... any)), Arguments: { [number?]: any }?, CallMethodFirst: boolean?): ( ... any)
	local ResolvedArgs: { [number?]: any } = Arguments or { };

	if CallMethodFirst then
		return WrapperFunction(Method(), table.unpack(ResolvedArgs, 1, #ResolvedArgs));
	end

	return WrapperFunction(Method, table.unpack(ResolvedArgs, 1, #ResolvedArgs));
end
