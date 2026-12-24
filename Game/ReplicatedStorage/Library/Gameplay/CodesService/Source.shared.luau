--!strict

---> Server-side promo code validator backed by DataConstructor stores with O(1) case-insensitive lookup, expiry grace period, and single-redemption tracking.

local CodesService = { };
CodesService.__index = CodesService;



export type CodeDefinition = {
	ExpiryDate: number,
	Rewards:    { [string]: any },
};

export type RedemptionResponse = {
	Status:  ('Redeemed' | 'Expired' | 'AlreadyRedeemed' | 'NotFound'),
	Message: string,
	Rewards: { [string]: any }?,
};

export type CodesServiceObject = {
	Redeem: ((self: CodesServiceObject, Store: any, RawInput: string, CurrentUnixTime: number?) -> (RedemptionResponse)),
};

type IndexedCodeEntry = {
	CanonicalName: string,
	Definition:    CodeDefinition,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Ensurer = Library.Module.Ensurer;

local DefaultGraceSeconds: number = 60;



local function NormalizeCodeInput(RawInput: string): (string)
	local Trimmed: string = string.gsub(RawInput, '^%s*(.-)%s*$', '%1');

	return string.lower(Trimmed);
end



function CodesService.New(
	CodeDefinitions:    { [string]: CodeDefinition },
	GracePeriodSeconds: number?
): (CodesServiceObject)
	Ensurer.Rules({
		{ CodeDefinitions, 'table' },
		{ GracePeriodSeconds, 'number?' },
	});

	local IndexedCodes: { [string]: IndexedCodeEntry } = { };

	for CodeName: string, Definition: CodeDefinition in CodeDefinitions do
		local NormalizedName: string = NormalizeCodeInput(CodeName);

		IndexedCodes[NormalizedName] = {
			CanonicalName = CodeName,
			Definition    = Definition,
		};
	end

	local InstanceObject = {
		_IndexedCodes = IndexedCodes,
		_GraceSeconds = GracePeriodSeconds or DefaultGraceSeconds,
	};

	setmetatable(InstanceObject, CodesService);

	return (InstanceObject :: any) :: CodesServiceObject;
end

function CodesService:Redeem(Store: any, RawInput: string, CurrentUnixTime: number?): (RedemptionResponse)
	Ensurer.Rules({
		{ Store, 'table' },
	});

	if (typeof(RawInput) ~= 'string') or (RawInput == '') then
		return {
			Status  = 'NotFound',
			Message = 'Invalid code input.',
		};
	end

	local NormalizedInput: string = NormalizeCodeInput(RawInput);
	local CodeEntry: IndexedCodeEntry? = self._IndexedCodes[NormalizedInput];

	if not CodeEntry then
		return {
			Status  = 'NotFound',
			Message = `No matching code found for [{NormalizedInput}].`,
		};
	end

	local NowUnix: number = CurrentUnixTime or os.time();
	local CanonicalName: string = CodeEntry.CanonicalName;
	local Definition: CodeDefinition = CodeEntry.Definition;
	local ExpiryLimit: number = (Definition.ExpiryDate + self._GraceSeconds);

	if (NowUnix > ExpiryLimit) then
		return {
			Status  = 'Expired',
			Message = `Code [{CanonicalName}] has expired.`,
		};
	end

	local CodeDataKey: string = `Statistics.Codes.{CanonicalName}`;

	if (Store:Get(CodeDataKey) == true) then
		return {
			Status  = 'AlreadyRedeemed',
			Message = `Code [{CanonicalName}] has already been redeemed on this account.`,
		};
	end

	Store:Set(CodeDataKey, true);

	for RewardPath: string, RewardValue: any in Definition.Rewards do
		if (typeof(RewardValue) == 'function') then
			Store:Set(RewardPath, RewardValue(Store:Get(RewardPath)));
		else
			Store:Set(RewardPath, RewardValue);
		end
	end

	return {
		Status  = 'Redeemed',
		Message = `Successfully redeemed [{CanonicalName}]!`,
		Rewards = Definition.Rewards,
	};
end



return CodesService;