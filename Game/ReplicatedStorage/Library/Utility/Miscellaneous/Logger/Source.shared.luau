--!strict

---> Unified logger routing messages to custom GUI log containers, print(), warn(), optional sinks, and an introspectable bounded history registry with Nester-wrapped counters and .Raw fast paths.

local Logger = { };



export type LogLevel = ('Print' | 'Warn');
export type PrintSink = ((Message: string, Level: LogLevel, Icon: string?) -> ());

export type LogEntry = {
	Index:         number,
	Timestamp:     number,
	Level:         LogLevel,
	Icon:          string?,
	Text:          string,
	FormattedText: string,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;

local DefaultMaximumEntries: number = 1000;

local LogContainers: { GuiObject } = { };
local CustomPrintSink: PrintSink? = nil;
local ConsoleEnabled: boolean = true;

local RegistryEnabled: boolean = true;
local MaximumEntries: number = DefaultMaximumEntries;
local EntryHistory: { LogEntry } = { };
local NextEntryIndex: number = 0;

local PrintCallCount: number = 0;
local WarnCallCount: number = 0;
local LogCallCount: number = 0;



local function TrimHistoryToLimit(): ()
	while (#EntryHistory > MaximumEntries) do
		table.remove(EntryHistory, 1);
	end
end

local function RecordEntry(Text: string, FormattedText: string, Level: LogLevel, Icon: string?): ()
	if not RegistryEnabled or (MaximumEntries <= 0) then return end

	NextEntryIndex += 1;

	local Entry: LogEntry = table.freeze({
		Index         = NextEntryIndex,
		Timestamp     = os.clock(),
		Level         = Level,
		Icon          = Icon,
		Text          = Text,
		FormattedText = FormattedText,
	});

	table.insert(EntryHistory, Entry);

	if (#EntryHistory > MaximumEntries) then
		table.remove(EntryHistory, 1);
	end
end

local function WriteToContainers(FormattedText: string, Level: LogLevel, Icon: string?): ()
	for Index: number = #LogContainers, 1, -1 do
		local LogsContainer = LogContainers[Index];

		if not LogsContainer or not LogsContainer.Parent then
			table.remove(LogContainers, Index);

			continue;
		end

		local Template = LogsContainer:FindFirstChild('Template');

		if Template and Template:IsA('GuiObject') then
			local NewLog = Template:Clone();
			local VisibleIndex: number = math.max(0, (#LogsContainer:GetChildren() - 2));

			NewLog.Visible = true;
			NewLog.Position = UDim2.fromScale(0.5, (0.01 + (0.08 * VisibleIndex)));
			NewLog:SetAttribute('LogLevel', Level);

			if NewLog:IsA('TextLabel') or NewLog:IsA('TextButton') or NewLog:IsA('TextBox') then
				NewLog.Text = FormattedText;
			end

			if Icon then
				local IconObject = NewLog:FindFirstChild('Icon');

				if IconObject and IconObject:IsA('ImageLabel') then
					IconObject.Image = Icon;
				end
			end

			NewLog.Parent = LogsContainer;
		end
	end
end

local function DispatchLog(Text: string, Icon: string?, Level: LogLevel?): ()
	local ResolvedLevel: LogLevel = Level or 'Print';
	local Prefix: string = Icon and `[{Icon}] ` or '';
	local FormattedText: string = `{Prefix}{Text}`;

	RecordEntry(Text, FormattedText, ResolvedLevel, Icon);

	if CustomPrintSink then
		CustomPrintSink(Text, ResolvedLevel, Icon);
	end

	WriteToContainers(FormattedText, ResolvedLevel, Icon);

	if ConsoleEnabled then
		if (ResolvedLevel == 'Warn') then
			warn(FormattedText);
		else
			print(FormattedText);
		end
	end
end

local function SetMaximumEntriesInternal(Limit: number): ()
	if (typeof(Limit) ~= 'number') then
		error(`[Logger] MaximumEntries limit must be a number, got <{typeof(Limit)}>.`, 2);
	end

	MaximumEntries = math.max(0, math.floor(Limit));
	TrimHistoryToLimit();
end

local function ClearRegistryInternal(): ()
	table.clear(EntryHistory);
end

local function QueryRegistryInternal(LevelFilter: LogLevel?, IconFilter: string?): ({ LogEntry })
	if not LevelFilter and not IconFilter then
		return table.clone(EntryHistory);
	end

	local Filtered: { LogEntry } = { };

	for _: number, Entry in EntryHistory do
		if LevelFilter and (Entry.Level ~= LevelFilter) then continue end
		if IconFilter and (Entry.Icon ~= IconFilter) then continue end

		table.insert(Filtered, Entry);
	end

	return Filtered;
end

local function FilterRegistryInternal(Predicate: ((Entry: LogEntry) -> (boolean))): ({ LogEntry })
	if (typeof(Predicate) ~= 'function') then
		error(`[Logger] Registry.Filter expects a predicate function, got <{typeof(Predicate)}>.`, 2);
	end

	local Filtered: { LogEntry } = { };

	for _: number, Entry in EntryHistory do
		if Predicate(Entry) then
			table.insert(Filtered, Entry);
		end
	end

	return Filtered;
end



function Logger.RegisterContainer(FirstArgument: any, SecondArgument: any?): (any)
	local Container: GuiObject = if (FirstArgument == Logger) then SecondArgument else FirstArgument;

	table.insert(LogContainers, Container);

	return Logger;
end

function Logger.SetSink(FirstArgument: any, SecondArgument: any?): (any)
	local Sink: PrintSink? = if (FirstArgument == Logger) then SecondArgument else FirstArgument;

	CustomPrintSink = Sink;

	return Logger;
end

function Logger.SetConsoleEnabled(FirstArgument: any, SecondArgument: any?): (any)
	local Enabled: boolean = if (FirstArgument == Logger) then SecondArgument else FirstArgument;

	ConsoleEnabled = (Enabled == true);

	return Logger;
end

function Logger.SetMaximumEntries(FirstArgument: any, SecondArgument: any?): (any)
	local Limit: number = if (FirstArgument == Logger) then SecondArgument else FirstArgument;

	SetMaximumEntriesInternal(Limit);

	return Logger;
end

function Logger.GetMaximumEntries(): (number)
	return MaximumEntries;
end

function Logger.SetRegistryEnabled(FirstArgument: any, SecondArgument: any?): (any)
	local Enabled: boolean = if (FirstArgument == Logger) then SecondArgument else FirstArgument;

	RegistryEnabled = (Enabled == true);

	return Logger;
end

function Logger.ClearRegistry(): (any)
	ClearRegistryInternal();

	return Logger;
end

Logger.Registry = Nester.Wrap(
	function(LevelFilter: LogLevel?, IconFilter: string?): ({ LogEntry })
		return QueryRegistryInternal(LevelFilter, IconFilter);
	end,
	{
		Clear = function(): ()
			ClearRegistryInternal();
		end,
		Filter = function(Predicate: ((Entry: LogEntry) -> (boolean))): ({ LogEntry })
			return FilterRegistryInternal(Predicate);
		end,
		SetMaximumEntries = function(Limit: number): ()
			SetMaximumEntriesInternal(Limit);
		end,
		GetMaximumEntries = function(): (number)
			return MaximumEntries;
		end,
		SetEnabled = function(Enabled: boolean): ()
			RegistryEnabled = (Enabled == true);
		end,
		IsEnabled = function(): (boolean)
			return RegistryEnabled;
		end,
	},
	{
		Count = function(): (number)
			return #EntryHistory;
		end,
		Latest = function(): (LogEntry?)
			return EntryHistory[#EntryHistory];
		end,
		MaximumEntries = function(): (number)
			return MaximumEntries;
		end,
		Enabled = function(): (boolean)
			return RegistryEnabled;
		end,
	}
);

Logger.Log = Nester.Wrap(
	function(Text: string, Icon: string?, Level: LogLevel?): ()
		LogCallCount += 1;
		DispatchLog(Text, Icon, Level);
	end,
	{
		ResetCount = function(): ()
			LogCallCount = 0;
		end,
	},
	{
		Count = function(): (number)
			return LogCallCount;
		end,
	}
);

Logger.Print = Nester.Wrap(
	function(Text: string, Icon: string?): ()
		PrintCallCount += 1;
		DispatchLog(Text, Icon, 'Print');
	end,
	{
		ResetCount = function(): ()
			PrintCallCount = 0;
		end,
	},
	{
		Count = function(): (number)
			return PrintCallCount;
		end,
	}
);

Logger.Warn = Nester.Wrap(
	function(Text: string, Icon: string?): ()
		WarnCallCount += 1;
		DispatchLog(Text, Icon, 'Warn');
	end,
	{
		ResetCount = function(): ()
			WarnCallCount = 0;
		end,
	},
	{
		Count = function(): (number)
			return WarnCallCount;
		end,
	}
);

Logger.Raw = table.freeze({
	Print = function(Text: string, Icon: string?): ()
		print(Icon and `[{Icon}] {Text}` or Text);
	end,
	Warn = function(Text: string, Icon: string?): ()
		warn(Icon and `[{Icon}] {Text}` or Text);
	end,
	Log = function(Text: string, Icon: string?, Level: LogLevel?): ()
		local Formatted: string = Icon and `[{Icon}] {Text}` or Text;

		if (Level == 'Warn') then
			warn(Formatted);
		else
			print(Formatted);
		end
	end,
});



setmetatable(Logger, {
	__call = function(_: any, Text: string, Icon: string?, Level: LogLevel?): ()
		LogCallCount += 1;
		DispatchLog(Text, Icon, Level);
	end,
});

Nester.AttachModuleProperties(Logger, {
	EntryCount = function(): (number)
		return #EntryHistory;
	end,
	LatestEntry = function(): (LogEntry?)
		return EntryHistory[#EntryHistory];
	end,
	MaximumEntries = function(): (number)
		return MaximumEntries;
	end,
	ConsoleEnabled = function(): (boolean)
		return ConsoleEnabled;
	end,
});

Registry.Register('Logger', Logger.Registry);



return Logger;
