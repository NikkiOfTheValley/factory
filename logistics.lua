-- Logistics library. A more flexible version
-- of Create's Factory Gauges, meant for
-- processes with more than 9 unique inputs.
-- Author: NikkiOfTheValley

local Logistics = {}
Logistics.version = "Logistics v0.2.0"

local pretty = require("cc.pretty")
Logistics.ticker = peripheral.find("Create_StockTicker")
Logistics.requester = peripheral.find("Create_RedstoneRequester")

if Logistics.ticker == nil then
  error("Couldn't find the Stock Ticker!")
end

if Logistics.requester == nil then
  error("Couldn't find the Redstone Requester!")
end


Logistics.defaultConfig = {
  -- Holds all the recipes that can be used,
  -- and the package address to send the items to
  recipes = {
    -- Mechanical crafter recipe example
    {
      -- Crafting requests can't have input NBT hash filtering
      craftingRequest = true,
      inputs = {
        [1] = { name = "minecraft:oak_planks", count = 1 },
        [2] = { name = "minecraft:oak_planks", count = 1 },
        [4] = { name = "minecraft:oak_planks", count = 1 },
        [5] = { name = "minecraft:oak_planks", count = 1 },
      },
      result = {
        name = "minecraft:crafting_table",
        count = 1
      },
      -- Address can either be a string, or a table of strings
      -- if there are multiple possible destinations
      address = "Mechanical Crafter"
    },
    -- Package recipe example
    {
      craftingRequest = false,
      inputs = {
        {
          -- Diamond pickaxe with 1 durability taken
          name = "minecraft:diamond_pickaxe",
          -- NBT hash, filters for a diamond pickaxe
          -- with 1 durability taken.

          -- When the `nbt` field isn't specified, NBT data
          -- is ignored.
          -- When the `nbt` field is "", then it is filtering
          -- for no NBT data instead of ignoring it.
          -- When the `nbt` field is set to an NBT hash,
          -- then it is filtering for a specific NBT hash.
          nbt = "da60e186df0aaee4f27cc129781d97e5",
          count = 1
        },
        {
          name = "minecraft:diamond_pickaxe",
          nbt = "da60e186df0aaee4f27cc129781d97e5",
          count = 1
        },
      },
      result = {
        name = "minecraft:diamond_pickaxe",
        count = 1
      },
      -- Obviously you can't automate an anvil
      -- like this, but it's just for demonstration
      address = "Anvil"
    }
  },
  stockLevelConfigs = {
    {
      name = "minecraft:crafting_table",
      -- Is either 'up to' (stock is requested up to count)
      -- or 'at least' (stock is requested to count or above)
      level = "at least",
      count = 16
    },
    {
      name = "minecraft:diamond_pickaxe",
      -- This excludes diamond pickaxes with NBT data
      -- from the total count of diamond pickaxes.

      -- When the `nbt` field isn't specified, NBT data
      -- is ignored.
      -- When the `nbt` field is "", then it is filtering
      -- for no NBT data instead of ignoring it.
      -- When the `nbt` field is set to an NBT hash,
      -- then it is filtering for a specific NBT hash.
      nbt = "",
      -- Is either 'up to' (stock is requested up to count)
      -- or 'at least' (stock is requested to count or above)
      level = "at least",
      count = 2
    }
  },
  -- Enables debug output. Is a mirror of Logistics.debug
  debugConfig = false
}

Logistics.debug = false

Logistics.config = {}

-- Called when Logistics.outstandingRequests is modified
Logistics.outstandingReqUpdateCallback = function() end

-- Called when Logistics.config is loaded
Logistics.configLoadCallback = function() end

-- Called when the stock is updated
Logistics.stockUpdateCallback = function() end

local function ldebug(...)
  if Logistics.debug == true then
    print(...)
  else
    local args = {}
    for i = 1, select("#", ...) do
      args[i] = tostring(select(i, ...))
    end
    local str = table.concat(args, " ") .. "\n"
    local f = io.open("log.txt", "a")
    if f == nil then
      error("couldn't open log.txt")
    end
    f:write(str)
    f:close()
  end
end

function Logistics.hashStrFlat(tbl)
  local keys = {}
  for k in pairs(tbl) do
    keys[#keys + 1] = k
  end

  -- Sort keys deterministically (handles mixed key types like numbers and strings)
  table.sort(keys, function(a, b)
    local ta, tb = type(a), type(b)
    if ta == tb then
      return a < b
    end
    return ta < tb
  end)

  -- Format key-value pairs with type prefixes to prevent collisions
  -- (e.g., distinguishing between 1 and "1")
  local parts = {}
  for i = 1, #keys do
    local k = keys[i]
    local v = tbl[k]
    parts[i] = string.format("%s:%s=%s:%s", type(k), tostring(k), type(v), tostring(v))
  end

  return table.concat(parts, ";")
end

local function checkEqual(a, b)
  if type(a) ~= "table" then
    if type(a) ~= type(b) then
      return false
    else
      return a == b
    end
  end

  if #a ~= #b then
    return false
  end

  for key, aVal in pairs(a) do
    local bVal = b[key]

    if not checkEqual(aVal, bVal) then
      return false
    end
  end

  return true
end

-- Computes the hashmap of input items for all recipes
function Logistics.recomputeInputHashMap()
  for _, recipe in ipairs(Logistics.config.recipes) do
    local map = {}

    for _, item in ipairs(recipe.inputs) do
      local hash = Logistics.hashStrFlat(item)
      map[hash] = item
    end

    recipe.inputHashMap = map;
  end
end

-- Saves the config to `logistics_config` and returns a success bool and a status message
function Logistics.saveConfig()
  ldebug("Saving config...")

  local success = nil
  local message = ""

  Logistics.config.debugConfig = Logistics.debug

  local file = io.open("logistics_config", "w")
  if file then
    local data = textutils.serialise(Logistics.config, { compact = true, allow_repetitions = true })
    local res, msg = file:write(data)
    file:close()

    if res then
      ldebug("Wrote", #data, "bytes")
      success = true
      message = "Saved config"
    else
      ldebug("Failed to write config:", msg)
      success = false
      message = "Failed to write config!"
    end
  end

  return success, message
end

-- Loads the config from `logistics_config` and returns a success bool and a status message
function Logistics.loadConfig()
  ldebug("Loading config...")

  local success = nil
  local message = ""

  local file = io.open("logistics_config", "r")
  if file then
    local data = file:read("a")
    file:close()
    Logistics.config = textutils.unserialize(data)
    ldebug("Read", #data, "bytes")

    success = true
    message = "Loaded config"
    if #data == 0 then
      ldebug("Config empty, using default")
      success = true
      message = "Config empty, using default"

      Logistics.config = Logistics.defaultConfig
    end
  else
    ldebug("No config file found, using default")
    success = true
    message = "No config file found, using default"

    Logistics.config = Logistics.defaultConfig
  end

  -- Compute recipe input hash map
  Logistics.recomputeInputHashMap()

  Logistics.debug = Logistics.config.debugConfig

  if success then
    Logistics.configLoadCallback()
  end

  return success, message
end

function Logistics.generateRequestFilter(input)
  local filter = {
    name = input.name,
    _requestCount = input.count
  }

  -- If the `nbt` field is specified
  if input.nbt ~= nil then
    -- If the `nbt` field isn't blank
    if input.nbt ~= "" then
      -- Filter against the NBT hash
      filter.nbt = input.nbt
    else
      -- Filter against the presence of NBT data
      filter.nbt = { _op = "not", value = { _op = "type", value = "nil" } }
    end
  end

  return filter
end

function Logistics.generateFilter(input)
  local filter = {
    name = input.name,
  }

  -- If the `nbt` field is specified
  if input.nbt ~= nil then
    -- If the `nbt` field isn't blank
    if input.nbt ~= "" then
      -- Filter against the NBT hash
      filter.nbt = input.nbt
    else
      -- Filter against the presence of NBT data
      filter.nbt = { _op = "not", value = { _op = "type", value = "nil" } }
    end
  end

  return filter
end

-- Returns true if the item matches the filter, false otherwise
function Logistics.applyFilter(item, filter)
  -- If the filter specifies a name
  if filter.name ~= nil then
    -- Check if the item name matches
    if filter.name ~= item.name then
      return false
    end
  end

  -- If the filter specifies the NBT hash
  if filter.nbt ~= nil then
    -- Check if the filter is for a specific
    -- hash, or just the presence of NBT data
    if filter.nbt._op ~= nil then
      -- Check if the item has NBT data
      if item.nbt ~= nil then
        return false
      end
    else
      -- Check if the item NBT hash matches
      if filter.nbt ~= item.nbt then
        return false
      end
    end
  end

  return true
end

Logistics.stock = {}

function Logistics.updateStock()
  local newStock = Logistics.ticker.stock(true)
  local stockChanged = false
  if not checkEqual(newStock, Logistics.stock) then
    stockChanged = true
  end

  if stockChanged then
    Logistics.stock = newStock
    Logistics.stockUpdateCallback()
  end
end

-- Applies any number of filters to an item list,
-- returning the items that match any of the filters
function Logistics.filterItemList(list, ...)
  local filteredList = {}

  -- Iterate over the items in the stock
  for _, item in ipairs(list) do
    local matchesAnyFilter = false

    -- Iterate over the filters
    local count = select("#", ...)
    for i = 1, count do
      local filter = select(i, ...)

      if Logistics.applyFilter(item, filter) then
        matchesAnyFilter = true
        break
      end
    end

    if matchesAnyFilter then
      table.insert(filteredList, item)
    end
  end

  return filteredList
end

-- Applies any number of filters to the stock,
-- returning the items that match any of the filters
function Logistics.filterStock(...)
  return Logistics.filterItemList(Logistics.stock, ...)
end

-- Gets the number of items in an item list that
-- match any of the given filters
function Logistics.getItemCount(list, ...)
  local items = Logistics.filterItemList(list, ...)

  local totalCount = 0
  if #items > 0 then
    for _, item in ipairs(items) do
      totalCount = totalCount + item.count
    end
  end

  return totalCount
end

-- Gets the number of items in the stock that match
-- any of the given filters
function Logistics.getStockItemCount(...)
  return Logistics.getItemCount(Logistics.stock, ...)
end

Logistics.outstandingRequests = {

}

-- Adds an outstanding request
function Logistics.addOutstandingRequest(recipe, stockLevelConfig, address)
  local count = Logistics.getStockItemCount(Logistics.generateFilter(stockLevelConfig))

  local request = {
    result = recipe.result,
    address = address,
    stockLevelConfig = stockLevelConfig,
    stockCountAtTimeOfRequest = count
  }
  table.insert(Logistics.outstandingRequests, request)
  Logistics.outstandingReqUpdateCallback()
end

function Logistics.sendRequest(recipe, stockLevelConfig, address)
  if recipe.craftingRequest then
    -- Crafting requests use the redstone
    -- requester, since the stock ticker
    -- can't do crafting requests
    local package = {}
    for i = 1, 9 do
      if recipe.inputs[i] ~= nil then
        package[i] = { name = recipe.inputs[i].name, count = recipe.inputs[i].count }
      else
        package[i] = nil
      end
    end
    Logistics.requester.setCraftingRequest(1, table.unpack(package))
    Logistics.requester.setAddress(address)
    Logistics.requester.request()
    Logistics.addOutstandingRequest(recipe, stockLevelConfig, address)
  else
    -- loop over every package in the inputs,
    -- which is every 9 items since a package is 9 slots
    for idx = 1, #recipe.inputs, 9 do
      local package = {}

      -- make sure to limit the index
      local maxIdx = math.min(#recipe.inputs, idx + 8)
      for i = idx, maxIdx do
        local input = recipe.inputs[i]
        table.insert(package, Logistics.generateRequestFilter(input))
      end

      Logistics.ticker.requestFiltered(address, table.unpack(package))
    end

    Logistics.addOutstandingRequest(recipe, stockLevelConfig, address)
  end
end

-- Returns true if the items for a package recipe are in the network, a table of which items are missing otherwise
function Logistics.checkHaveItemsForPackageRecipe(recipe)
  local recipeFilters = {}
  local totalItemCounts = {}
  for _, input in ipairs(recipe.inputs) do
    local filter = Logistics.generateFilter(input)
    table.insert(recipeFilters, filter)
    local hash = Logistics.hashStrFlat(input)

    if totalItemCounts[hash] ~= nil then
      totalItemCounts[hash] = totalItemCounts[hash] + input.count
    else
      totalItemCounts[hash] = input.count
    end
  end

  -- Filter for all the inputs to the recipe
  local filteredStock = Logistics.filterStock(table.unpack(recipeFilters))

  local missingItems = {}
  for hash, requiredCount in pairs(totalItemCounts) do
    local input = recipe.inputHashMap[hash]

    local count = Logistics.getItemCount(filteredStock, Logistics.generateFilter(input))

    -- Check if there's enough of the item
    if count - requiredCount < 0 then
      table.insert(missingItems, input)
    end
  end

  if #missingItems == 0 then
    return true
  else
    return missingItems
  end
end

-- Returns true if the items for a crafter recipe are in the network, false otherwise
function Logistics.checkHaveItemsForCrafterRecipe(recipe)
  local recipeFilters = {}
  local totalItemCounts = {}
  for i = 1, 9 do
    local input = recipe.inputs[i]
    if input ~= nil then
      local filter = Logistics.generateFilter(input)
      table.insert(recipeFilters, filter)
      local hash = Logistics.hashStrFlat(input)

      if totalItemCounts[hash] ~= nil then
        totalItemCounts[hash] = totalItemCounts[hash] + input.count
      else
        totalItemCounts[hash] = input.count
      end
    end
  end

  -- Filter for all the inputs to the recipe
  local filteredStock = Logistics.filterStock(table.unpack(recipeFilters))

  local missingItems = {}
  for hash, requiredCount in pairs(totalItemCounts) do
    local input = recipe.inputHashMap[hash]

    local count = Logistics.getItemCount(filteredStock, Logistics.generateFilter(input))

    -- Check if there's enough of the item
    if count - requiredCount < 0 then
      table.insert(missingItems, input)
    end
  end

  if #missingItems == 0 then
    return true
  else
    return missingItems
  end
end

-- Returns true if the items for a recipe are in the network, false otherwise
function Logistics.checkHaveItemsForRecipe(recipe)
  if recipe.craftingRequest then
    return Logistics.checkHaveItemsForCrafterRecipe(recipe)
  else
    return Logistics.checkHaveItemsForPackageRecipe(recipe)
  end
end

function Logistics.getRecipeIndexWithResult(filter)
  for idx, recipe in ipairs(Logistics.config.recipes) do
    if Logistics.applyFilter(recipe.result, filter) then
      return idx
    end
  end
  return nil
end

function Logistics.getRecipesWithResult(filter)
  local res = {}
  for idx, recipe in ipairs(Logistics.config.recipes) do
    if Logistics.applyFilter(recipe.result, filter) then
      table.insert(res, recipe)
    end
  end
  return res
end

-- Checks if an address has an outstanding request
function Logistics.addressHasOutstandingRequest(address)
  for _, request in pairs(Logistics.outstandingRequests) do
    if request.address == address then
      return true
    end
  end
  return false
end

function Logistics.updateOutstandingRequests()
  for idx, request in pairs(Logistics.outstandingRequests) do
    local filter = Logistics.generateFilter(request.stockLevelConfig)
    local count = Logistics.getStockItemCount(filter)
    local oldCount = request.stockCountAtTimeOfRequest

    if count >= oldCount + request.result.count then
      ldebug("request fulfilled:", idx)
      Logistics.outstandingRequests[idx] = nil
      Logistics.outstandingReqUpdateCallback()
    end
  end
end

function Logistics.updateStockLevels()
  for sIdx, stockLevelConfig in ipairs(Logistics.config.stockLevelConfigs) do
    -- Skip `stockLevelConfig`s that have an outstanding request
    local hasOutstandingRequest = false
    for _, req in pairs(Logistics.outstandingRequests) do
      if req.stockLevelConfig == stockLevelConfig then
        hasOutstandingRequest = true
      end
    end

    if not hasOutstandingRequest then
      local items = Logistics.filterStock(Logistics.generateFilter(stockLevelConfig))

      local count = 0
      if #items > 0 then
        for _, item in ipairs(items) do
          count = count + item.count
        end
      end

      if stockLevelConfig.level == "up to" then
        error("Not implemented!")
      elseif stockLevelConfig.level == "at least" then
        if count < stockLevelConfig.count then
          local filter = Logistics.generateFilter({
            name = stockLevelConfig.name,
            nbt = stockLevelConfig.nbt
          })

          local recipes = Logistics.getRecipesWithResult(filter)

          -- Iterate through all the Recipes that match this StockLevelConfig
          for idx, recipe in ipairs(recipes) do
            -- Select the first Recipe that we have the
            -- items for
            if Logistics.checkHaveItemsForRecipe(recipe) == true then
              -- Make sure the Recipe doesn't use an address
              -- that already has an outstanding request
              if type(recipe.address) == "string" then
                if not Logistics.addressHasOutstandingRequest(recipe.address) then
                  Logistics.sendRequest(recipe, stockLevelConfig, recipe.address)
                  ldebug("sent req:", idx, "->", recipe.address)
                  break
                end
              elseif type(recipe.address) == "table" then
                for _, address in pairs(recipe.address) do
                  if not Logistics.addressHasOutstandingRequest(address) then
                    Logistics.sendRequest(recipe, stockLevelConfig, address)
                    ldebug("sent req:", idx, "->", address)
                    break
                  end
                end
              else
                error("Invalid recipe address type! (was " .. type(recipe.address) .. ")")
              end
            end
          end
        end
      end
    end
  end
end

return Logistics
