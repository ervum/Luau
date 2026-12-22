--!strict

local SharedConstructionClass = require(script:FindFirstChild('SharedConstructionClass') :: ModuleScript);
local SharedTableClass = require(script:FindFirstChild('SharedTableClass') :: ModuleScript);



local function AddSharedData(MergedTuple: { [number?]: { [any]: any } }, DataToAdd: { [number?]: { [any]: any } }?): ()
	if not DataToAdd then return end

	for SharedDataType: number, SharedData: { [any]: any }? in DataToAdd do
		if (SharedData and (MergedTuple[SharedDataType])) then
			for SharedDataKey: any, SharedDataValue: any in SharedData do
				MergedTuple[SharedDataType][SharedDataKey] = SharedDataValue;
			end
		end
	end
end



local function Construct(
	Data:                { [any]: any }?,
	Methods:             { [string?]: (( ... any) -> ( ... any)) }?,
	MetaTable:           (string | { [string?]: any })?,
	ClassBoundaryShared: { [number?]: { [any]: any } }?,
	SafetyBlacklist:     { [number?]: { [number?]: string } }?
): (any)
	local ResolvedData: { [any]: any } = Data and table.clone(Data) or { };
	local ResolvedMethods: { [string?]: (( ... any) -> ( ... any)) } = Methods and table.clone(Methods) or { };
	local ResolvedMetaTable: (string | { [string?]: any }) = (typeof(MetaTable) == 'table') and table.clone(MetaTable) or (MetaTable or { });

	local CombinedData: { [number?]: any } = { ResolvedData, ResolvedMethods, ResolvedMetaTable };

	AddSharedData(CombinedData, ClassBoundaryShared);
	AddSharedData(CombinedData, SharedTableClass);
	AddSharedData(CombinedData, SharedConstructionClass(SafetyBlacklist, Construct));

	ResolvedData, ResolvedMethods, ResolvedMetaTable = table.unpack(CombinedData, 1, 3);

	local ObjectInstance: { [string?]: any } = {
		['Data']    = ResolvedData,
		Construct   = Construct,
	};

	for MethodName: string?, MethodCallback: (( ... any) -> ( ... any)) in ResolvedMethods do
		if not MethodName then continue end

		local function WrappedMethod( ...: any): ( ... any)
			local FirstArg: any = (select(1, ... ));

			if (FirstArg == ObjectInstance) then
				return MethodCallback( ... );
			elseif (FirstArg == '{SELFLESS}') then
				return MethodCallback(select(2, ... ));
			end

			return MethodCallback(ObjectInstance, ... );
		end

		ObjectInstance[MethodName] = WrappedMethod;
	end

	if (ResolvedMetaTable == '{METATABLELESS}') then
		return ObjectInstance;
	elseif ((typeof(ResolvedMetaTable) == 'table') and (next(ResolvedMetaTable) ~= nil)) then
		return setmetatable(ObjectInstance, ResolvedMetaTable);
	end

	return setmetatable(ObjectInstance, {
		__index = function(TargetObject: { [string?]: any }, Key: any): (any)
			return (TargetObject.Data[Key]);
		end,

		__newindex = function(TargetObject: { [string?]: any }, Key: any, Value: any): ()
			TargetObject.Data[Key] = Value;
		end,
	});
end



return Construct;
