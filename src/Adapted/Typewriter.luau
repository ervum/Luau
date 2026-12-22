--!strict

---> Adapted by Ervum: grapheme-safe typewriter with LocalizationService translation, HTML tag stripping, decoupled _G.Services, and strict Luau typing.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);



local LS: LocalizationService = (Services.LS);
local P: Players = (Services.P);

local ActiveTranslator: Translator? = nil;

local Typewrite: { [string?]: any } = { };



function Typewrite.LoadTranslator(TargetPlayer: Player?): (Translator?)
	if ActiveTranslator then
		return ActiveTranslator;
	end

	local PlayerInstance: Player? = TargetPlayer or (P.LocalPlayer);

	pcall(function(): ()
		if PlayerInstance then
			ActiveTranslator = LS:GetTranslatorForPlayerAsync(PlayerInstance);
		end

		if not ActiveTranslator then
			ActiveTranslator = LS:GetTranslatorForLocaleAsync('en');
		end
	end);

	return ActiveTranslator;
end

function Typewrite.Initialize(Label: TextLabel, NewText: string, CharacterDelay: number?): ()
	local ResolvedText: string = NewText;
	local DelayPerChar: number = CharacterDelay or 0.02;

	if ActiveTranslator then
		local Success: boolean, Translated: string = pcall(function(): (string)
			return (ActiveTranslator :: Translator):Translate(Label, ResolvedText);
		end);

		if Success then
			ResolvedText = Translated;
		end
	end

	ResolvedText = ResolvedText:gsub('<br%s*/>', '\n');
	ResolvedText = ResolvedText:gsub('<[^<>]->', '');

	Label.Visible = true;
	Label.AutoLocalize = false;
	Label.Text = ResolvedText;

	local GraphemeIndex: number = 0;

	for _: number, _: number in utf8.graphemes(ResolvedText) do
		if not (Label.Parent) then break end

		GraphemeIndex += 1;
		Label.MaxVisibleGraphemes = GraphemeIndex;

		if (DelayPerChar > 0.0) then
			task.wait(DelayPerChar);
		end
	end

	Label.MaxVisibleGraphemes = -1;
end



return Typewrite;
