--!strict

local Cloner = require(script:FindFirstChild('Cloner') :: ModuleScript);
local Comparer = require(script:FindFirstChild('Comparer') :: ModuleScript);
local Counter = require(script:FindFirstChild('Counter') :: ModuleScript);
local Expander = require(script:FindFirstChild('Expander') :: ModuleScript);
local Filler = require(script:FindFirstChild('Filler') :: ModuleScript);
local Finder = require(script:FindFirstChild('Finder') :: ModuleScript);
local Flattener = require(script:FindFirstChild('Flattener') :: ModuleScript);
local Merger = require(script:FindFirstChild('Merger') :: ModuleScript);
local Modifier = require(script:FindFirstChild('Modifier') :: ModuleScript);
local Returner = require(script:FindFirstChild('Returner') :: ModuleScript);
local Shuffler = require(script:FindFirstChild('Shuffler') :: ModuleScript);
local Unpacker = require(script:FindFirstChild('Unpacker') :: ModuleScript);



local table: typeof(table) & { [string?]: any } = table.clone(table) :: any;



table.fill    = Filler;
table.merge   = Merger;
table.unpack  = Unpacker;
table.count   = Counter;
table.clone   = Cloner;
table.compare = Comparer;
table.expand  = Expander;
table.find    = Finder;
table.flatten = Flattener;
table.modify  = Modifier;
table.Return  = Returner;
table.shuffle = Shuffler;



return table;
