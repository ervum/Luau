--!strict

---> Server-side promo code validator fixing the doubled os.time() expiry check bug.

export type CodeDefinition = {
	ExpiryDate: number,
	Rewards:    { [string?]: any },
};

export type RedemptionResponse = {
	Status:  ('Redeemed' | 'Expired' | 'AlreadyRedeemed' | 'NotFound'),
	Message: string,
	Rewards: { [string?]: any }?,
};

local DefaultGraceSeconds: number = 60;

local CodesService: { [string?]: any } = { };
CodesService.__index = CodesService;



local function NormalizeCodeInput(RawInput: string): (string)
	local Trimmed: string = string.gsub(RawInput, '^%s*(.-)%s*$', '%1');

	return string.lower(Trimmed);
end



function CodesService.new(
	CodeDefinitions:     { [string?]: CodeDefinition },
	GracePeriodSeconds:  number?
): (any)
	local InstanceObject: { [string?]: any } = {
		_Codes        = CodeDefinitions,
		_GraceSeconds = GracePeriodSeconds or DefaultGraceSeconds,
	};

	setmetatable(InstanceObject, CodesService);

	return InstanceObject;
end

function CodesService:Redeem(PlayerClass: any, RawInput: string, CurrentUnixTime: number?): (RedemptionResponse)
	local NormalizedInput: string = NormalizeCodeInput(RawInput);
	local NowUnix: number = CurrentUnixTime or os.time();

	for CodeName: string?, CodeInfo: CodeDefinition? in (self._Codes) do
		if (not CodeName or not CodeInfo) then continue end

		if (NormalizedInput == string.lower(CodeName)) then
			local ExpiryLimit: number = ((CodeInfo.ExpiryDate) + (self._GraceSeconds));

			if (NowUnix > ExpiryLimit) then
				return {
					Status  = 'Expired',
					Message = `Code [{CodeName}] has expired.`,
				};
			end

			local CodeDataKey: string = `Statistics.Codes.{CodeName}`;

			if (PlayerClass:GetData({ CodeDataKey }, { true }) == true) then
				return {
					Status  = 'AlreadyRedeemed',
					Message = `Code [{CodeName}] has already been redeemed on this account.`,
				};
			end

			PlayerClass:SetData({ CodeDataKey }, { true }, nil, { true });

			for RewardPath: string?, RewardValue: any in (CodeInfo.Rewards) do
				if RewardPath then
					PlayerClass:SetData({ RewardPath }, { RewardValue }, nil, { true });
				end
			end

			return {
				Status  = 'Redeemed',
				Message = `Successfully redeemed [{CodeName}]!`,
				Rewards = (CodeInfo.Rewards),
			};
		end
	end

	return {
		Status  = 'NotFound',
		Message = `No matching code found for [{NormalizedInput}].`,
	};
end



return CodesService;
