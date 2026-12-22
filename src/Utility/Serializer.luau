--!strict

local SharedFolder: Instance = ((script.Parent :: Instance).Parent :: Instance):FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);



local HTTP: HttpService = (Services.HTTP);

local Serialize: { [string?]: any } = { };



local function EncodeInternal(Value: any, Seen: { [any]: boolean }): (any)
	local ValueType: string = typeof(Value);

	if ((ValueType == 'nil') or (ValueType == 'boolean') or (ValueType == 'number') or (ValueType == 'string')) then
		return Value;
	elseif (ValueType == 'Vector3') then
		return { __Type__ = 'Vector3', __Value__ = { Value.X, Value.Y, Value.Z } };
	elseif (ValueType == 'Vector2') then
		return { __Type__ = 'Vector2', __Value__ = { Value.X, Value.Y } };
	elseif (ValueType == 'CFrame') then
		return { __Type__ = 'CFrame', __Value__ = { Value:GetComponents() } };
	elseif (ValueType == 'Color3') then
		return { __Type__ = 'Color3', __Value__ = { Value.R, Value.G, Value.B } };
	elseif (ValueType == 'UDim2') then
		return {
			__Type__  = 'UDim2',
			__Value__ = { Value.X.Scale, Value.X.Offset, Value.Y.Scale, Value.Y.Offset },
		};
	elseif (ValueType == 'UDim') then
		return { __Type__ = 'UDim', __Value__ = { Value.Scale, Value.Offset } };
	elseif (ValueType == 'BrickColor') then
		return { __Type__ = 'BrickColor', __Value__ = (Value.Name) };
	elseif (ValueType == 'NumberRange') then
		return { __Type__ = 'NumberRange', __Value__ = { Value.Min, Value.Max } };
	elseif (ValueType == 'Rect') then
		return {
			__Type__  = 'Rect',
			__Value__ = { Value.Min.X, Value.Min.Y, Value.Max.X, Value.Max.Y },
		};
	elseif (ValueType == 'EnumItem') then
		return {
			__Type__  = 'EnumItem',
			__Value__ = { tostring(Value.EnumType), Value.Name },
		};
	elseif (ValueType == 'ColorSequence') then
		local Keypoints: { [number?]: { [number?]: any } } = { };

		for _: number, Keypoint: ColorSequenceKeypoint in Value.Keypoints do
			table.insert(Keypoints, {
				Keypoint.Time,
				Keypoint.Value.R,
				Keypoint.Value.G,
				Keypoint.Value.B,
			});
		end

		return { __Type__ = 'ColorSequence', __Value__ = Keypoints };
	elseif (ValueType == 'NumberSequence') then
		local Keypoints: { [number?]: { [number?]: number } } = { };

		for _: number, Keypoint: NumberSequenceKeypoint in Value.Keypoints do
			table.insert(Keypoints, {
				Keypoint.Time,
				Keypoint.Value,
				Keypoint.Envelope,
			});
		end

		return { __Type__ = 'NumberSequence', __Value__ = Keypoints };
	elseif (ValueType == 'table') then
		if Seen[Value] then
			error('[Luau-Systems Serializer] Cyclic table reference encountered during Encode.');
		end

		Seen[Value] = true;

		local ResultTable: { [any]: any } = { };

		for EntryKey: any, EntryValue: any in Value do
			local EncodedKey: any = (typeof(EntryKey) == 'string') and EntryKey or tostring(EntryKey);
			ResultTable[EncodedKey] = EncodeInternal(EntryValue, Seen);
		end

		Seen[Value] = nil;

		return ResultTable;
	end

	error(`[Luau-Systems Serializer] Unsupported type <{ValueType}> passed to Encode.`);
end

local function DecodeInternal(Payload: any): (any)
	if (typeof(Payload) ~= 'table') then
		return Payload;
	end

	local TagName: any = (Payload.__Type__);
	local RawData: any = (Payload.__Value__);

	if (typeof(TagName) == 'string') then
		if (TagName == 'Vector3') then
			return Vector3.new(RawData[1], RawData[2], RawData[3]);
		elseif (TagName == 'Vector2') then
			return Vector2.new(RawData[1], RawData[2]);
		elseif (TagName == 'CFrame') then
			return CFrame.new(table.unpack(RawData, 1, 12));
		elseif (TagName == 'Color3') then
			return Color3.new(RawData[1], RawData[2], RawData[3]);
		elseif (TagName == 'UDim2') then
			return UDim2.new(RawData[1], RawData[2], RawData[3], RawData[4]);
		elseif (TagName == 'UDim') then
			return UDim.new(RawData[1], RawData[2]);
		elseif (TagName == 'BrickColor') then
			return BrickColor.new(RawData);
		elseif (TagName == 'NumberRange') then
			return NumberRange.new(RawData[1], RawData[2]);
		elseif (TagName == 'Rect') then
			return Rect.new(RawData[1], RawData[2], RawData[3], RawData[4]);
		elseif (TagName == 'EnumItem') then
			local EnumTypeObject: any = (Enum :: any)[RawData[1]];

			if EnumTypeObject then
				return EnumTypeObject[RawData[2]];
			end

			return nil;
		elseif (TagName == 'ColorSequence') then
			local Keypoints: { [number?]: ColorSequenceKeypoint } = { };

			for _: number, Entry: { [number?]: number } in RawData do
				table.insert(Keypoints, ColorSequenceKeypoint.new(
					Entry[1],
					Color3.new(Entry[2], Entry[3], Entry[4])
				));
			end

			return ColorSequence.new(Keypoints);
		elseif (TagName == 'NumberSequence') then
			local Keypoints: { [number?]: NumberSequenceKeypoint } = { };

			for _: number, Entry: { [number?]: number } in RawData do
				table.insert(Keypoints, NumberSequenceKeypoint.new(Entry[1], Entry[2], Entry[3]));
			end

			return NumberSequence.new(Keypoints);
		end
	end

	local Reconstructed: { [any]: any } = { };

	for EntryKey: any, EntryValue: any in Payload do
		local NormalizedKey: any = tonumber(EntryKey) or EntryKey;
		Reconstructed[NormalizedKey] = DecodeInternal(EntryValue);
	end

	return Reconstructed;
end



function Serialize.Encode(Value: any): (any)
	return EncodeInternal(Value, { });
end

function Serialize.Decode(Payload: any): (any)
	return DecodeInternal(Payload);
end

function Serialize.EncodeJSON(Value: any): (string)
	local EncodedTable: any = Serialize.Encode(Value);

	return HTTP:JSONEncode(EncodedTable);
end

function Serialize.DecodeJSON(JSONString: string): (any)
	local RawDecoded: any = HTTP:JSONDecode(JSONString);

	return Serialize.Decode(RawDecoded);
end



return Serialize :: {
	Encode:     ((Value: any) -> (any)),
	Decode:     ((Payload: any) -> (any)),
	EncodeJSON: ((Value: any) -> (string)),
	DecodeJSON: ((JSONString: string) -> (any)),
};
