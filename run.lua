-- Factory runner script. Loads and decompresses
-- Factory's scripts.
-- Author: NikkiOfTheValley

local lualzw = require("lualzw")

local function runCompressedScript(name, path)
    local file, err = io.open(path)
    if file == nil then
        error("Failed to open " .. name .. ": " .. err)
    end
    local compressed = file:read("a")
    local decompressed, lzwErr = lualzw.decompress(compressed)
    if decompressed == nil then
        error("Failed to decompress " .. name .. ": " .. lzwErr)
    end
    return load(decompressed)()
end

-- Add a searcher to the searchers list that loads the compressed Logistics library
table.insert(package.searchers, 1, function(modname)
    if modname == "logistics" then
        return function()
            return runCompressedScript("logistics.lzw", "logistics.lzw")
        end
    end
    return nil
end)

runCompressedScript("factory.lzw", "factory.lzw")