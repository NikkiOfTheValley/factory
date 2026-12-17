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

local lualzwURL = "https://raw.githubusercontent.com/Rochet2/lualzw/refs/heads/master/lualzw.lua"
local basaltURL = "https://basalt.madefor.cc/2.5/install.lua"
local basaltGithubURL =
"https://raw.githubusercontent.com/Pyroxenium/Basalt2/refs/heads/basalt2.5/bundle/basalt.compressed.lua"
local msgpackURL = "https://github.com/kieselsteini/msgpack/raw/refs/heads/master/msgpack.lua"
local releaseURL = ""

print("-- Factory Install Script --")
print("Factory version:")
print("(1) Minified latest release")
print("    (default, recommended)")
print("(2) Latest release")
print("    (Factory, Logistics, and msgpack")
print("     are not human-readable)")
print("(3) Development version")
print("    (fully human-readable)")

local devVersion = false
local input = tonumber(io.read())
if input == 3 then
  releaseURL = "https://github.com/NikkiOfTheValley/factory/raw/refs/heads/main/"
  devVersion = true
  print("Installing development version...")
elseif input == 2 then
  releaseURL = "https://github.com/NikkiOfTheValley/factory/releases/latest/download/"
  print("Installing latest release...")
else
  releaseURL = "https://github.com/NikkiOfTheValley/factory/releases/latest/download/minified-"
  print("Installing minified latest release...")
end

shell.run("mkdir factory")

if wget(shell.dir() .. "/factory/lualzw.lua", lualzwURL) < 0 then
  error("Failed to install lualzw!")
end

-- The lualzw library is required to compress the
-- Factory and Logistics scripts.
-- The reason why we load the library like this is because
-- doing require() on a local path when using `wget run` just
-- doesn't work.
local lualzw = load(io.open(shell.dir() .. "/factory/lualzw.lua", "r"):read("a"))()

if wget(nil, basaltURL, true, "compressed") < 0 then
  print("Failed to run Basalt install script from basalt.madefor.cc, trying downloading from GitHub!")
  if wget(shell.dir() .. "/factory/basalt.lua", basaltGithubURL) < 0 then
    error("Failed to install Basalt 2.5!")
  end
else
  shell.run("mv /basalt.lua " .. shell.dir() .. "/factory/basalt.lua")
end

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
local msgpackStr = wgetStr(msgpackURL)
if msgpackStr == nil then
  error("Failed to download msgpack!")
end

print("Patching msgpack...")
for i, patch in ipairs(msgpackPatches) do
  local str, cnt = string.gsub(msgpackStr, patch.original, patch.new, patch.max_replacements)
  
  -- Make sure the patch was actually applied
  if cnt == 0 then
    term.setTextColor(colors.orange)
    print("Failed to apply msgpack patch #" .. tonumber(i) .. "!")
    term.setTextColor(colors.white)
    print("Continue? (y/N)")
    print("(this is very likely to lead to a broken install)")
    local input = string.lower(io.read())
    if input == "y" or input == "yes" then
      -- Do nothing
    else
      -- Exit
      print("Stopping install!")
      print("It is highly recommended to delete")
      print("all installed files & directories")
      print("before trying again!")
      error("", 0)
    end
  else
    msgpackStr = str
  end
end

if not devVersion then
  print("Compressing msgpack...")
  local compressedMsgpack = lualzw.compress(msgpackStr)

  print("Checking msgpack integrity...")
  if lualzw.decompress(compressedMsgpack) ~= msgpackStr then
    error("msgpack integrity check failed!")
  end

  print("Installing msgpack...")
  local msgpackFile = io.open(shell.dir() .. "/factory/msgpack.lzw", "w+b")
  if msgpackFile == nil then
    error("Failed to open " .. shell.dir() .. "/factory/msgpack.lzw!")
  end
  msgpackFile:write(compressedMsgpack)
  msgpackFile:close()
else
  print("Installing msgpack...")
  local msgpackFile = io.open(shell.dir() .. "/factory/msgpack.lua", "w+")
  if msgpackFile == nil then
    error("Failed to open " .. shell.dir() .. "/factory/msgpack.lzw!")
  end
  msgpackFile:write(msgpackStr)
  msgpackFile:close()
end


print("Downloading Logistics...")
local logisticsRawStr = wgetStr(releaseURL .. "logistics.lua")
if logisticsRawStr == nil then
  error("Failed to download Logistics library!")
end

if not devVersion then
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
else
  print("Installing Logistics...")
  local logisticsFile = io.open(shell.dir() .. "/factory/logistics.lua", "w+")
  if logisticsFile == nil then
    error("Failed to open " .. shell.dir() .. "/factory/logistics.lua!")
  end
  logisticsFile:write(logisticsRawStr)
  logisticsFile:close()
end

print("Downloading Factory...")
local factoryRawStr = wgetStr(releaseURL .. "factory.lua")
if factoryRawStr == nil then
  error("Failed to download Factory!")
end

if not devVersion then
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
else
  print("Installing Factory...")
  local factoryFile = io.open(shell.dir() .. "/factory/factory.lua", "w+")
  if factoryFile == nil then
    error("Failed to open " .. shell.dir() .. "/factory/factory.lua!")
  end
  factoryFile:write(factoryRawStr)
  factoryFile:close()
end

if wget(shell.dir() .. "/factory/run.lua", releaseURL .. "run.lua") < 0 then
  error("Failed to install Factory run script!")
end

print("Factory is now installed!")
if not devVersion then
  print("Run Factory by running factory/run.lua")
else
  print("Run Factory by running factory/factory.lua")
end
