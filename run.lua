-- Factory runner script. Loads and decompresses
-- Factory's scripts.
-- Author: NikkiOfTheValley

local lualzw = require("lualzw")

local function getCompressedScript(path)
    local file, err = io.open(path)
    if file == nil then
        error("Failed to open " .. path .. ": " .. err)
    end
    local compressed = file:read("a")
    local decompressed, lzwErr = lualzw.decompress(compressed)
    if decompressed == nil then
        error("Failed to decompress " .. path .. ": " .. lzwErr)
    end
    return load(decompressed)
end

-- Preload the decompressed Logistics library
package.preload["logistics"] = getCompressedScript("logistics.lzw")

getCompressedScript("factory.lzw")()