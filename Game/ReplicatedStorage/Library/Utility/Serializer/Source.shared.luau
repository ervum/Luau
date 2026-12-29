--!strict

---> Lossless Roblox datatype and table serializer/JSON codec preserving sequential arrays, numeric strings, and sparse numeric keys.

local Serializer = { };



export type SerializedPayload = {
	__Type__:  string,
	__Value__: any,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Ensurer = Library.Module.Ensurer;

local HttpService = Services.HttpService;

local NumberKeyPrefix: string = '__NumberKey__:';
local NumberKeyPrefixLength: number = string.len(NumberKeyPrefix);



local function IsPureArray(SourceTable: { [any]: any }): (boolean)
	local ElementCount: number = 0;

	for EntryKey: any in SourceTable do
		if (typeof(EntryKey) ~= 'number') or (EntryKey < 1) or (EntryKey ~= math.floor(EntryKey)) then
			return false;
		end

		ElementCount += 1;
	end

	return (ElementCount == #SourceTable);
end

local function EncodeInternal(Value: any, Seen: { [any]: boolean }): (any)
	local ValueType: string = typeof(Value);

	if (ValueType == 'nil') or (ValueType == 'boolean') or (ValueType == 'number') or (ValueType == 'string') then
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
		return { __Type__ = 'BrickColor', __Value__ = Value.Name };
	elseif (ValueType == 'NumberRange') then
		return { __Type__ = 'NumberRange', __Value__ = { Value.Min, Value.Max } };
	elseif (ValueType == 'Rect') then
		return {
			__Type__  = 'Rect',
			__Value__ = { Value.Min.X, Value.Min.Y, Value.Max.X, Value.Max.Y },
		};
	elseif (ValueType == 'Ray') then
		return {
			__Type__  = 'Ray',
			__Value__ = {
				Value.Origin.X, Value.Origin.Y, Value.Origin.Z,
				Value.Direction.X, Value.Direction.Y, Value.Direction.Z,
			},
		};
	elseif (ValueType == 'Font') then
		return {
			__Type__  = 'Font',
			__Value__ = { Value.Family, Value.Weight.Name, Value.Style.Name },
		};
	elseif (ValueType == 'DateTime') then
		return { __Type__ = 'DateTime', __Value__ = Value.UnixTimestampMillis };
	elseif (ValueType == 'EnumItem') then
		local EnumTypeName: string = string.gsub(tostring(Value.EnumType), '^Enum%.', '');

		return {
			__Type__  = 'EnumItem',
			__Value__ = { EnumTypeName, Value.Name },
		};
	elseif (ValueType == 'ColorSequence') then
		local Keypoints: { { number } } = table.create(#Value.Keypoints);

		for Index: number, Keypoint: ColorSequenceKeypoint in Value.Keypoints do
			Keypoints[Index] = {
				Keypoint.Time,
				Keypoint.Value.R,
				Keypoint.Value.G,
				Keypoint.Value.B,
			};
		end

		return { __Type__ = 'ColorSequence', __Value__ = Keypoints };
	elseif (ValueType == 'NumberSequence') then
		local Keypoints: { { number } } = table.create(#Value.Keypoints);

		for Index: number, Keypoint: NumberSequenceKeypoint in Value.Keypoints do
			Keypoints[Index] = {
				Keypoint.Time,
				Keypoint.Value,
				Keypoint.Envelope,
			};
		end

		return { __Type__ = 'NumberSequence', __Value__ = Keypoints };
	elseif (ValueType == 'table') then
		Ensurer.Assert(not Seen[Value], 'Cyclic table reference encountered during Serializer.Encode.');

		Seen[Value] = true;

		if IsPureArray(Value) then
			local ArrayLength: number = #Value;
			local ResultArray: { any } = table.create(ArrayLength);

			for Index: number = 1, ArrayLength do
				ResultArray[Index] = EncodeInternal(Value[Index], Seen);
			end

			Seen[Value] = nil;

			return ResultArray;
		end

		local ResultDictionary: { [string]: any } = { };

		for EntryKey: any, EntryValue: any in Value do
			local EncodedKey: string;

			if (typeof(EntryKey) == 'number') then
				EncodedKey = `{NumberKeyPrefix}{tostring(EntryKey)}`;
			else
				EncodedKey = tostring(EntryKey);
			end

			ResultDictionary[EncodedKey] = EncodeInternal(EntryValue, Seen);
		end

		Seen[Value] = nil;

		return ResultDictionary;
	end

	error(`Unsupported type <{ValueType}> passed to Encode.`);
end

local function DecodeInternal(Payload: any): (any)
	if (typeof(Payload) ~= 'table') then
		return Payload;
	end

	local TagName: any = Payload.__Type__;
	local RawData: any = Payload.__Value__;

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
		elseif (TagName == 'Ray') then
			return Ray.new(
				Vector3.new(RawData[1], RawData[2], RawData[3]),
				Vector3.new(RawData[4], RawData[5], RawData[6])
			);
		elseif (TagName == 'Font') then
			local WeightEnum: Enum.FontWeight = (Enum.FontWeight :: any)[RawData[2]] or Enum.FontWeight.Regular;
			local StyleEnum: Enum.FontStyle = (Enum.FontStyle :: any)[RawData[3]] or Enum.FontStyle.Normal;

			return Font.new(RawData[1], WeightEnum, StyleEnum);
		elseif (TagName == 'DateTime') then
			return DateTime.fromUnixTimestampMillis(RawData);
		elseif (TagName == 'EnumItem') then
			local CleanTypeName: string = string.gsub(tostring(RawData[1]), '^Enum%.', '');
			local EnumTypeObject: any = (Enum :: any)[CleanTypeName];

			if EnumTypeObject then
				return EnumTypeObject[RawData[2]];
			end

			return nil;
		elseif (TagName == 'ColorSequence') then
			local Keypoints: { ColorSequenceKeypoint } = table.create(#RawData);

			for Index: number, Entry: { number } in RawData do
				Keypoints[Index] = ColorSequenceKeypoint.new(
					Entry[1],
					Color3.new(Entry[2], Entry[3], Entry[4])
				);
			end

			return ColorSequence.new(Keypoints);
		elseif (TagName == 'NumberSequence') then
			local Keypoints: { NumberSequenceKeypoint } = table.create(#RawData);

			for Index: number, Entry: { number } in RawData do
				Keypoints[Index] = NumberSequenceKeypoint.new(Entry[1], Entry[2], Entry[3]);
			end

			return NumberSequence.new(Keypoints);
		end
	end

	local Reconstructed: { [any]: any } = { };

	for EntryKey: any, EntryValue: any in Payload do
		local DecodedKey: any = EntryKey;

		if (typeof(EntryKey) == 'string') and (string.sub(EntryKey, 1, NumberKeyPrefixLength) == NumberKeyPrefix) then
			local NumericKey: number? = tonumber(string.sub(EntryKey, (NumberKeyPrefixLength + 1)));

			if (NumericKey ~= nil) then
				DecodedKey = NumericKey;
			end
		end

		Reconstructed[DecodedKey] = DecodeInternal(EntryValue);
	end

	return Reconstructed;
end



function Serializer.Encode(Value: any): (any)
	return EncodeInternal(Value, { });
end

function Serializer.Decode(Payload: any): (any)
	return DecodeInternal(Payload);
end

function Serializer.EncodeJSON(Value: any): (string)
	local EncodedTable: any = Serializer.Encode(Value);

	return HttpService:JSONEncode(EncodedTable);
end

function Serializer.DecodeJSON(JSONString: string): (any)
	Ensurer.Rules({
		{ JSONString, 'string' },
	});

	local RawDecoded: any = HttpService:JSONDecode(JSONString);

	return Serializer.Decode(RawDecoded);
end

Serializer.Raw = table.freeze({
	Encode = function(Value: any): (any)
		return EncodeInternal(Value, { });
	end,
	Decode = DecodeInternal,
	EncodeJSON = function(Value: any): (string)
		return HttpService:JSONEncode(EncodeInternal(Value, { }));
	end,
	DecodeJSON = function(JSONString: string): (any)
		return DecodeInternal(HttpService:JSONDecode(JSONString));
	end,
});



return Serializer;