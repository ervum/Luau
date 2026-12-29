--!strict

---> Unified text utilities covering padding, normalized fuzzy matching, LocalizationService translation, and Pulse-driven grapheme typewriting.

local Typewriter = { };



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Promiser = Library.Module.Promiser;
local Spawner = Library.Module.Spawner;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Pulse = Library.Module.Pulse;

local LocalizationService = Services.LocalizationService;
local Players = Services.Players;

local ActiveTranslator: Translator? = nil;
local ActiveTypewriterHandles: { [TextLabel]: any } = setmetatable({ }, { __mode = 'k' }) :: any;



local function EscapePatternCharacters(RawText: string): (string)
	local Escaped: string = string.gsub(RawText, '([%(%)%.%%%+%-%*%?%[%]%^%$])', '%%%1');

	return Escaped;
end



function Typewriter.Pad(
	InputValue:   (number | string),
	TargetWidth:  number?,
	PadCharacter: string?,
	PadRight:     boolean?
): (string)
	Ensurer.Rules({
		{ TargetWidth, 'number?' },
		{ PadCharacter, 'string?' },
		{ PadRight, 'boolean?' },
	});

	local Normalized: string = tostring(InputValue);
	local MissingCount: number = TargetWidth and math.max(0, (math.floor(TargetWidth) - string.len(Normalized))) or 1;

	if (MissingCount <= 0) then
		return Normalized;
	end

	local FillCharacter: string = (PadCharacter and (PadCharacter ~= '')) and PadCharacter or '0';
	local RepeatCount: number = math.ceil(MissingCount / string.len(FillCharacter));
	local Padding: string = string.sub(string.rep(FillCharacter, RepeatCount), 1, MissingCount);

	if PadRight then
		return `{Normalized}{Padding}`;
	end

	return `{Padding}{Normalized}`;
end

function Typewriter.Match(FirstText: string, SecondText: string): (boolean)
	Ensurer.Rules({
		{ FirstText, 'string' },
		{ SecondText, 'string' },
	});

	local NormalizedFirst: string = string.gsub(string.lower(FirstText), '%s+', '');
	local NormalizedSecond: string = string.gsub(string.lower(SecondText), '%s+', '');

	if (NormalizedFirst == NormalizedSecond) then
		return true;
	end

	if (NormalizedFirst == '') or (NormalizedSecond == '') then
		return false;
	end

	local PatternFirst: string = `%f[%a]{EscapePatternCharacters(NormalizedFirst)}%f[%A]`;
	local PatternSecond: string = `%f[%a]{EscapePatternCharacters(NormalizedSecond)}%f[%A]`;

	local FoundInSecond: boolean = (string.find(NormalizedSecond, PatternFirst) ~= nil);
	local FoundInFirst: boolean = (string.find(NormalizedFirst, PatternSecond) ~= nil);

	return FoundInFirst or FoundInSecond;
end

function Typewriter.LoadTranslator(TargetPlayer: Player?): (Translator?)
	if ActiveTranslator then
		return ActiveTranslator;
	end

	local PlayerInstance = TargetPlayer or Players.LocalPlayer;

	Blunderer.Try(function(): ()
		if PlayerInstance then
			ActiveTranslator = LocalizationService:GetTranslatorForPlayerAsync(PlayerInstance);
		end

		if not ActiveTranslator then
			ActiveTranslator = LocalizationService:GetTranslatorForLocaleAsync('en');
		end
	end);

	return ActiveTranslator;
end

function Typewriter.LoadTranslatorAsynchronously(TargetPlayer: Player?): (any)
	return Spawner.Run(function(): (Translator)
		local Loaded = Typewriter.LoadTranslator(TargetPlayer);

		if not Loaded then
			error('[Typewriter] Unable to load LocalizationService translator.');
		end

		return Loaded;
	end);
end

function Typewriter.StopTypewrite(Label: TextLabel): ()
	local ExistingHandle = ActiveTypewriterHandles[Label];

	if ExistingHandle then
		ActiveTypewriterHandles[Label] = nil;
		ExistingHandle:Stop();
	end
end

function Typewriter.Typewrite(Label: TextLabel, NewText: string, CharacterDelay: number?): ()
	Ensurer.Rules({
		{ Label, 'TextLabel', 'IsA' },
		{ NewText, 'string' },
		{ CharacterDelay, 'number?' },
	});

	Typewriter.StopTypewrite(Label);

	local ResolvedText: string = NewText;
	local DelayPerCharacter: number = CharacterDelay or 0.02;

	if ActiveTranslator then
		local Success: boolean, Translated: any = Blunderer.Try(function(): (string)
			return (ActiveTranslator :: Translator):Translate(Label, ResolvedText);
		end);

		if Success and (typeof(Translated) == 'string') then
			ResolvedText = Translated;
		end
	end

	if not Label.RichText then
		ResolvedText = ResolvedText:gsub('<br%s*/>', '\n');
		ResolvedText = ResolvedText:gsub('<[^<>]->', '');
	end

	Label.Visible = true;
	Label.AutoLocalize = false;
	Label.Text = ResolvedText;

	local TotalGraphemes: number = 0;

	for _: number, _: number in utf8.graphemes(ResolvedText) do
		TotalGraphemes += 1;
	end

	if (DelayPerCharacter <= 0.0) or (TotalGraphemes == 0) then
		Label.MaxVisibleGraphemes = -1;

		return;
	end

	Label.MaxVisibleGraphemes = 0;

	local GraphemeIndex: number = 0;
	local SafetyTimeout: number = ((TotalGraphemes * math.max(DelayPerCharacter, 0.02)) + 2.0);
	local Handle: any;

	Handle = Pulse.Start({
		Method = function(): ()
			if not Label.Parent then
				Handle:Stop();

				return;
			end

			GraphemeIndex += 1;
			Label.MaxVisibleGraphemes = GraphemeIndex;

			if (GraphemeIndex >= TotalGraphemes) then
				Label.MaxVisibleGraphemes = -1;
				Handle:Stop();
			end
		end,
		Await          = DelayPerCharacter,
		SignalType     = 'RenderStepped',
		Timeout        = SafetyTimeout,
		WaitForTimeout = true,
	});

	ActiveTypewriterHandles[Label] = Handle;

	Handle:Await();

	if (ActiveTypewriterHandles[Label] == Handle) then
		ActiveTypewriterHandles[Label] = nil;
	end

	if Label.Parent and (GraphemeIndex >= TotalGraphemes) then
		Label.MaxVisibleGraphemes = -1;
	end
end

function Typewriter.TypewriteAsynchronously(Label: TextLabel, NewText: string, CharacterDelay: number?): (any)
	return Promiser.New(function(Resolve: (() -> ()), Reject: ((any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;

		OnCancel(function(): ()
			Cancelled = true;
			Typewriter.StopTypewrite(Label);
		end);

		local Success: boolean, ErrorMessage: any = pcall(Typewriter.Typewrite, Label, NewText, CharacterDelay);

		if Cancelled then return end

		if Success then
			Resolve();
		else
			Reject(ErrorMessage);
		end
	end);
end



return Typewriter;