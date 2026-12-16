-- Factory install script, installs all of Factory's
-- dependencies and installs and compresses Factory's
-- scripts.
-- Author: NikkiOfTheValley

local function wgetStr(url)
  local response, err = http.get(url)
  local content = nil

  if response then
    content = response.readAll()
    response.close()
  else
    print("HTTP request failed: " .. tostring(err))
  end

  return content
end

local function wget(filename, url, run, ...)
  if run == true then
    print("Running Lua from", url .. "...")
  elseif run == false or run == nil then
    print("Installing", filename, "from", url .. "...")
  else
    error("`run` cannot be type " .. type(run))
  end

  local data = wgetStr(url)

  if data == nil then
    return -2
  end

  if run == true then
    local chunk, chunkErr = load(data)

    if chunk then
      chunk(...)
    else
      print(chunkErr)
      return -3
    end
  elseif run == false or run == nil then
    local file = fs.open(filename, "w")
    file.write(data)
    file.close()
  end

  return 0
end

shell.run("mkdir factory")

if wget(shell.dir() .. "/factory/lualzw.lua", "https://raw.githubusercontent.com/Rochet2/lualzw/refs/heads/master/lualzw.lua") < 0 then
  error("Failed to install lualzw!")
end

-- The lualzw library is required to compress the
-- Factory and Logistics scripts.
-- The reason why we load the library like this is because
-- doing require() on a local path when using `wget run` just
-- doesn't work.
local lualzw = load(io.open(shell.dir() .. "/factory/lualzw.lua", "r"):read("a"))()

if wget(nil, "https://basalt.madefor.cc/2.5/install.lua", true, "compressed") < 0 then
  print("Failed to run Basalt install script from basalt.madefor.cc, trying downloading from GitHub!")
  if wget("basalt.lua", "https://raw.githubusercontent.com/Pyroxenium/Basalt2/refs/heads/basalt2.5/bundle/basalt.compressed.lua") < 0 then
    error("Failed to install Basalt 2.5!")
  end
end

shell.run("mv /basalt.lua /factory/basalt.lua")

-- msgpack.lua needs some patches to work with CC:Tweaked's Lua 5.2
local msgpackPatches = {
  {
    original = "local mtype, utf8len = math.type, utf8.len",
    new = [[
--------!! Modified by NikkiOfTheValley !!--------
-- Added definition of mtype() for Lua 5.2
--local mtype, utf8len = math.type, utf8.len
local mtype = math.type or function(value)
  if type(value) ~= "number" then
    return nil
  end
  if value ~= value or value == math.huge or value == -math.huge then
    return "float"
  end
  if value % 1 == 0 then
    return "integer"
  else
    return "float"
  end
end
local utf8len = utf8.len
    ]],
    max_replacements = 1
  },
  {
    original = "local length = #elements // 2",
    new = [[
            --------!! Modified by NikkiOfTheValley !!--------
            -- Replaced Lua 5.3 floor division with 5.2 equivalent
			      --local length = #elements // 2
            local length = math.floor(#elements / 2)
    ]],
    max_replacements = 1
  },
  {
    original = "return nil, 'cannot encode MessagePack'",
    new = [[
                --------!! Modified by NikkiOfTheValley !!--------
                -- Replaced the useless 'cannot encode MessagePack' error
                -- message with one that outputs the error message from pcall()
				        --return nil, 'cannot encode MessagePack'
                return nil, 'cannot encode MessagePack: ' .. tostring(data[i])
    ]],
    max_replacements = 1
  }
}

print("Downloading msgpack...")
local msgpackStr = wgetStr("https://github.com/kieselsteini/msgpack/raw/refs/heads/master/msgpack.lua")
if msgpackStr == nil then
  error("Failed to download msgpack!")
end

print("Patching msgpack...")
for _, patch in ipairs(msgpackPatches) do
  msgpackStr = string.gsub(msgpackStr, patch.original, patch.new, patch.max_replacements)
end

print("Compressing msgpack...")
local compressedMsgpack = lualzw.compress(msgpackStr)

print("Checking msgpack integrity...")
if lualzw.decompress(compressedMsgpack) ~= msgpackStr then
  error("msgpack integrity check failed!")
end

print("Installing msgpack...")
local msgpackFile = io.open(shell.dir() .. "/factory/msgpack.lzw", "w")
if msgpackFile == nil then
  error("Failed to open " .. shell.dir() .. "/factory/msgpack.lzw!")
end
msgpackFile:write(compressedMsgpack)
msgpackFile:close()

print("Downloading Logistics...")
local logisticsRawStr = wgetStr("https://github.com/NikkiOfTheValley/factory/raw/refs/heads/main/logistics.lua")
if logisticsRawStr == nil then
  error("Failed to download Logistics library!")
end

print("Compressing Logistics...")
local compressedLogistics = lualzw.compress(logisticsRawStr)

print("Checking Logistics integrity...")
if lualzw.decompress(compressedLogistics) ~= logisticsRawStr then
  error("Logistics integrity check failed!")
end

print("Installing Logistics...")
local logisticsFile = io.open(shell.dir() .. "/factory/logistics.lzw", "w+b")
if logisticsFile == nil then
  error("Failed to open " .. shell.dir() .. "/factory/logistics.lzw!")
end
logisticsFile:write(compressedLogistics)
logisticsFile:close()

print("Downloading Factory...")
local factoryRawStr = wgetStr("https://github.com/NikkiOfTheValley/factory/raw/refs/heads/main/factory.lua")
if factoryRawStr == nil then
  error("Failed to download Factory!")
end

print("Compressing Factory...")
local compressedFactory = lualzw.compress(factoryRawStr)

print("Checking Factory integrity...")
if lualzw.decompress(compressedFactory) ~= factoryRawStr then
  error("Factory integrity check failed!")
end

print("Installing Factory...")
local factoryFile = io.open(shell.dir() .. "/factory/factory.lzw", "w+b")
if factoryFile == nil then
  error("Failed to open " .. shell.dir() .. "/factory/factory.lzw!")
end
factoryFile:write(compressedFactory)
factoryFile:close()

if wget(shell.dir() .. "/factory/run.lua", "https://github.com/NikkiOfTheValley/factory/raw/refs/heads/main/run.lua") < 0 then
  error("Failed to install Factory run script!")
end