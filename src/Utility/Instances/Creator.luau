--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);

local RootFolder: Instance = UtilityFolder.Parent :: Instance;
local AdaptedFolder: Instance? = RootFolder:FindFirstChild('Adapted');
local CacherModule: Instance? = AdaptedFolder and AdaptedFolder:FindFirstChild('Cacher') or nil;
local Cacher: any? = CacherModule and require(CacherModule :: ModuleScript) or nil;



local function CreateInstance(ClassName: string, InstanceName: string, ParentInstance: Instance?, Properties: { [string?]: any }?): (any)
	if Cacher then
		local CachedWrapper: any;

		if Properties then
			local PropertiesCopy: { [string?]: any } = table.clone(Properties);
			PropertiesCopy['Parent'] = ParentInstance;
			CachedWrapper = Cacher.Get(ClassName, PropertiesCopy);
		else
			CachedWrapper = Cacher.Get(ClassName, ParentInstance);
		end

		CachedWrapper.Real.Name = InstanceName;

		return CachedWrapper;
	end

	local NewObject: Instance = Instance.new(ClassName);
	NewObject.Name = InstanceName;

	if Properties then
		for PropertyName: string?, PropertyValue: any in Properties do
			if (PropertyName and (PropertyName ~= 'Parent')) then
				(NewObject :: any)[PropertyName] = PropertyValue;
			end
		end
	end

	NewObject.Parent = ParentInstance;

	return NewObject;
end



return function(ClassName: string, InstanceName: string, ParentInstance: Instance?, Properties: { [string?]: any }?): (any)
	return Blunder(CreateInstance, { ClassName, InstanceName, ParentInstance, Properties });
end
