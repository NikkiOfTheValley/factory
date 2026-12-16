local msgpack = require("msgpack")

local lualzw = require("lualzw")


-- Example Usage
--local text = dataStr

local function test(path, isSerialized)
  print("---- TEST:", path, "----")
  local dataStr = io.open(path, "r"):read("a")
  local text = ""
  if isSerialized then
    local dataTable = textutils.unserialise(dataStr)
    local data, res = msgpack.encode(dataTable)
    if data == nil then
      error(res)
    end
    text = data
  else
    text = dataStr
  end
  local compressed = lualzw.compress(text)
  local compressedText = lualzw.compress(dataStr)
  print("Raw:", string.sub(dataStr, 1, 10))
  print("Encoded:", string.sub(compressed, 1, 10))
  print("Decoded:", string.sub(lualzw.decompress(compressed), 1, 10))

  local len = #dataStr
  local lenCompressed = (#compressed)
  if isSerialized then
    print("textutils.serialize:", #dataStr)
    print("textutils.serialize + lualzw:", #compressedText)
    print("msgpack.encode:", #text)
    print("msgpack.encode + lualzw:")
  else
    print("raw:", #dataStr)
    print("raw + lualzw:", #compressedText)
  end
  print("Compression ratio:", len, "->", tostring(lenCompressed) .. ", or", string.format("%.2f", len / lenCompressed))
end

test("valid_items", true)
os.pullEvent("key")
test("logistics_config", true)
os.pullEvent("key")
test("factory.lua", false)
os.pullEvent("key")
test("basalt.lua", false)
os.pullEvent("key")
