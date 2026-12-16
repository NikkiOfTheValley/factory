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
    print("Running Lua from", url)
  elseif run == false or run == nil then
    print("Installing", filename, "from", url)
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
shell.run("cd factory")

if wget("lualzw.lua", "https://raw.githubusercontent.com/Rochet2/lualzw/refs/heads/master/lualzw.lua") < 0 then
  error("Failed to install lualzw!")
end

if wget(nil, "https://basalt.madefor.cc/2.5/install.lua", true, "compressed") < 0 then
  print("Failed to run Basalt install script from basalt.madefor.cc, trying downloading from GitHub!")
  if wget("basalt.lua", "https://raw.githubusercontent.com/Pyroxenium/Basalt2/refs/heads/basalt2.5/bundle/basalt.compressed.lua") < 0 then
    error("Failed to install Basalt 2.5!")
  end
end

local logistics = 