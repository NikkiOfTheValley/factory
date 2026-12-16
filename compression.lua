local msgpack = require("msgpack")

-- 1. Count character frequencies
local function get_frequencies(text)
    local freq = {}
    for i = 1, #text do
        local char = text:sub(i, i)
        freq[char] = (freq[char] or 0) + 1
    end
    return freq
end

-- 2. Build the Huffman tree
local function build_huffman_tree(freq)
    local nodes = {}
    
    -- Create leaf nodes
    for char, count in pairs(freq) do
        table.insert(nodes, { char = char, freq = count })
    end

    -- Edge case: empty string or single unique character
    if #nodes == 0 then return nil end
    if #nodes == 1 then
        return { freq = nodes[1].freq, left = nodes[1] }
    end

    -- Repeatedly merge the two lowest-frequency nodes
    while #nodes > 1 do
        table.sort(nodes, function(a, b) return a.freq < b.freq end)

        local left = table.remove(nodes, 1)
        local right = table.remove(nodes, 1)

        local parent = {
            freq = left.freq + right.freq,
            left = left,
            right = right
        }
        table.insert(nodes, parent)
    end

    return nodes[1] -- Root node
end

-- 3. Traverse the tree to generate binary codes ('0' = left, '1' = right)
local function generate_codes(node, prefix, codes)
    prefix = prefix or ""
    codes = codes or {}

    if not node then return codes end

    if node.char then
        codes[node.char] = (prefix == "") and "0" or prefix
    else
        generate_codes(node.left, prefix .. "0", codes)
        generate_codes(node.right, prefix .. "1", codes)
    end

    return codes
end

-- 4. Encode and Decode functions
local function encode(text, codes)
    local encoded = {}
    for i = 1, #text do
        local char = text:sub(i, i)
        table.insert(encoded, codes[char])
    end
    return table.concat(encoded)
end

local function decode(bitstring, root)
    local decoded = {}
    local current = root

    for i = 1, #bitstring do
        local bit = bitstring:sub(i, i)
        current = (bit == "0") and current.left or current.right

        if current.char then
            table.insert(decoded, current.char)
            current = root
        end
    end

    return table.concat(decoded)
end

-- Helper: Pack/unpack 16-bit unsigned integer (Big-Endian) for Lua 5.1 - 5.4 & LuaJIT
local function pack_u16(n)
    return string.char(math.floor(n / 256) % 256, n % 256)
end

local function unpack_u16(str, pos)
    local b1, b2 = str:byte(pos, pos + 1)
    return b1 * 256 + b2, pos + 2
end

-- 1. Serialize the Huffman tree into a compact binary string
local function serialize_tree(node)
    if not node then return "" end
    local out = {}

    local function traverse(curr)
        if curr.char then
            -- Leaf node: marker '1' + 2-byte char length + raw char bytes
            table.insert(out, "\1")
            table.insert(out, pack_u16(#curr.char))
            table.insert(out, curr.char)
        else
            -- Internal node: marker '0', then left and right subtrees
            table.insert(out, "\0")
            traverse(curr.left)
            traverse(curr.right)
        end
    end

    traverse(node)
    return table.concat(out)
end

-- 2. Deserialize the binary header back into a Huffman tree
local function deserialize_tree(data, pos)
    pos = pos or 1
    if pos > #data then return nil, pos end

    local marker = data:sub(pos, pos)
    pos = pos + 1

    if marker == "\1" then
        local len
        len, pos = unpack_u16(data, pos)
        local char = data:sub(pos, pos + len - 1)
        return { char = char }, pos + len
    elseif marker == "\0" then
        local left, right
        left, pos = deserialize_tree(data, pos)
        right, pos = deserialize_tree(data, pos)
        return { left = left, right = right }, pos
    end

    error("Corrupted Huffman tree header at byte " .. (pos - 1))
end

local dataStr = io.open("valid_items", "r"):read("a")
local dataTable = textutils.unserialise(dataStr)
local text, res = msgpack.encode(dataTable)
if text == nil then
    error(res)
end
-- Example Usage
--local text = dataStr
local freq = get_frequencies(text)
local tree = build_huffman_tree(freq)
local codes = generate_codes(tree)

print("Character Codes:")
for char, code in pairs(codes) do
    print(string.format("  '%s': %s", char, code))
end

local compressed = encode(text, codes)
print("\nEncoded:", string.sub(compressed, 1, 10))
print("Decoded:", string.sub(decode(compressed, tree), 1, 10))

local encodedTree = serialize_tree(tree)
local len = #dataStr
local lenCompressed = #encodedTree + (#compressed/8)
print("Encoded tree size (bytes):", #encodedTree)
print("Compression ratio:", len, "->", tostring(lenCompressed) .. ", or", string.format("%.2f", len / lenCompressed))

