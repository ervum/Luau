--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local TableFolder: Instance = UtilityFolder:FindFirstChild('Table') :: Instance;
local Return = require(TableFolder:FindFirstChild('Returner') :: ModuleScript);



local Check: { [string?]: any } = { };



function Check.ListMatch(ListA: { [number?]: any }, ListB: { [number?]: any }): (boolean)
	if (#ListA ~= #ListB) then
		return false;
	end

	for i: number = 1, #ListB do
		if ((ListA[i]) ~= (ListB[i])) then
			return false;
		end
	end

	return true;
end

function Check.StringMatch(StringA: string, StringB: string): (boolean)
	local NormalizedA: string = string.gsub(string.lower(StringA), ' ', '');
	local NormalizedB: string = string.gsub(string.lower(StringB), ' ', '');

	local PatternA: string = `%%f[%%a]{NormalizedA}%%f[%%A]`;
	local PatternB: string = `%%f[%%a]{NormalizedB}%%f[%%A]`;

	local FoundInB: boolean = (string.find(NormalizedB, PatternA) ~= nil);
	local FoundInA: boolean = (string.find(NormalizedA, PatternB) ~= nil);

	if (FoundInA or FoundInB) then
		return true;
	end

	return (NormalizedA == NormalizedB);
end

function Check.ForInstance(Keys: { [number?]: string }, Folder: Instance, SearchDescendants: boolean?, ReturnType: string?): ( ... any)
	local Requested: { [any]: Instance } = { };
	local NumericMode: boolean = false;
	local Candidates: { [number?]: Instance } = SearchDescendants and Folder:GetDescendants() or Folder:GetChildren();

	for _: number, Object: Instance? in Candidates do
		if not Object then continue end

		for _: number, Key: string? in Keys do
			if (Key and ((Object.Name) == Key)) then
				if (Requested[Key] and not NumericMode) then
					local Converted: { [number?]: Instance } = { };

					for _: string?, ExistingObject: Instance in Requested do
						table.insert(Converted, ExistingObject);
					end

					Requested = Converted;
					NumericMode = true;
				end

				if NumericMode then
					table.insert(Requested, Object);
				else
					Requested[Key] = Object;
				end
			end
		end
	end

	return Return(Requested, ReturnType or 'Packed', Keys);
end

function Check.ForChild(Objects: { [number?]: Instance }, ChildName: string): ( ... { [number?]: any })
	local Requested: { [number?]: { [number?]: any } } = { };

	for _: number, Object: Instance? in Objects do
		if not Object then continue end

		local CallSuccess: boolean, FoundChild: Instance? = pcall(function(): (Instance?)
			return Object:FindFirstChild(ChildName);
		end);

		if (CallSuccess and FoundChild) then
			table.insert(Requested, { true, FoundChild });
		else
			table.insert(Requested, { false, nil });
		end
	end

	return table.unpack(Requested, 1, #Requested);
end

function Check.ForProperty(Objects: { [number?]: Instance }, PropertyName: string): ( ... { [number?]: any })
	local Requested: { [number?]: { [number?]: any } } = { };

	for _: number, Object: Instance? in Objects do
		if not Object then continue end

		local CallSuccess: boolean, PropertyValue: any = pcall(function(): (any)
			return (Object :: any)[PropertyName];
		end);

		if (CallSuccess and (PropertyValue ~= nil)) then
			table.insert(Requested, { true, PropertyValue });
		else
			table.insert(Requested, { false, nil });
		end
	end

	return table.unpack(Requested, 1, #Requested);
end

function Check.ForKey(SourceTable: { [any]: any }, TargetValue: any): (any?)
	for Key: any, EntryValue: any in SourceTable do
		if (EntryValue == TargetValue) then
			return Key;
		end
	end

	return nil;
end

function Check.Parents(Object: Instance, Limit: Instance): ({ [number?]: Instance })
	local Parents: { [number?]: Instance } = { };
	local ParentInstance: Instance? = (Object.Parent);

	while (ParentInstance and ParentInstance:IsDescendantOf(Limit)) do
		table.insert(Parents, ParentInstance);

		ParentInstance = (ParentInstance.Parent);
	end

	return Parents;
end

function Check.Children(Object: Instance): ({ [number?]: Instance })
	return Object:GetChildren();
end

function Check.Descendants(Object: Instance): ({ [number?]: string })
	local DescendantNames: { [number?]: string } = { };

	for _: number, Descendant: Instance in Object:GetDescendants() do
		table.insert(DescendantNames, Descendant.Name);
	end

	return DescendantNames;
end



return Check;
