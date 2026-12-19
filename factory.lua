-- Factory main script. Handles the UI and the
-- main event loop for the Logistics library.
-- Author: NikkiOfTheValley

local version = "Factory v0.2.0"

local pretty = require("cc.pretty")
local basalt = require("basalt")

local theme = basalt.use("theme")
basalt.use("charts")
local dbg = basalt.use("debug")

local palette = theme.applyPreset("basalt")

-- The main frame, in the terminal where the program was started from
local mainFrame = basalt.getMainFrame()

-- The display frame, is either the main frame or a monitor frame
local frame = nil

local forwardedEvents = { "key", "key_up", "char", "paste" }

local isOnMonitor = false

-- Check if the monitor arg was passed
if arg[1] ~= nil then
  if type(arg[1]) ~= "string" then
    error("Monitor name must be a string!")
  end

  local monitor = peripheral.wrap(arg[1])
  if not monitor then
    error("Monitor " .. arg[1] .. " not found!")
  end

  -- Check if the scale arg was passed
  if arg[2] ~= nil then
    if type(tonumber(arg[2])) ~= "number" then
      error("Monitor scale must be a number!")
    end

    monitor.setTextScale(tonumber(arg[2]))
  else
    monitor.setTextScale(0.5)
  end

  local monitorRoot = basalt.createFrame(monitor, arg[1])
  monitorRoot.background = palette.bg
  frame = monitorRoot
  isOnMonitor = true
else
  frame = mainFrame
end

--* Domain model *--

local logistics = require("logistics")

-- Data owned by the application

local currentTextInputElem = basalt.state({})

local timeSinceStartup = basalt.state(0)
local powerDraw = basalt.state(0)

local logisticsPaused = basalt.state(false)

local editingRecipe = basalt.state(false)
local creatingRecipe = basalt.state(false)

-- Is the user editing the inputs of a recipe (true) or its result (false)?
local editingRecipeInputs = basalt.state(false)

local recipeEditorItemList = basalt.state({})
local isCraftingRecipe = basalt.state(false)

local currentRecipeInputIndices = basalt.state({})
local currentRecipeInputCounts = basalt.state({})
local currentRecipeResult = basalt.state({})
local currentRecipeAddressList = basalt.state({})
local selectedSlotIdx = basalt.state(0)

local gaugeItemSelectList = basalt.state({})

-- Data owned by the logistics library

local outstandingReqCount = basalt.state(0)
local outstandingRequests = basalt.state({})
local stock = basalt.state(logistics.stock)
local newestItems = basalt.state({})
local recipes = basalt.state({})
local stockLevelConfigs = basalt.state({})

-- Config

local refreshSeconds = basalt.state(2.5)
local validItems = basalt.state({})

--* Root overlays *--

local toast = frame:addToast({
  x = 1,
  y = "{self.parent.height}",
  duration = 2,
  maxWidth = 49,
})

local dialog = frame:addDialog({
  boxWidth = 34,
  titleBackground = palette.border,
  titleForeground = palette.text,
  boxBackground = palette.raised,
  boxForeground = palette.muted
})

local function formatItemName(item, noNBT)
  local itemNameNoPrefix = string.match(item.name:gsub("_", " "), ":(.*)")
  local itemNameTextLowercase = itemNameNoPrefix:gsub("(%l)_", function(letter)
    return string.upper(letter) .. "_"
  end)
  local itemNameText = (itemNameTextLowercase:gsub("(%a)([%w_']*)", function(first, rest)
    return first:upper() .. rest:lower()
  end))

  if item.nbt and noNBT == nil then
    itemNameText = itemNameText .. " (" .. string.sub(item.nbt, #item.nbt - 3, #item.nbt) .. ")"
  end
  return itemNameText
end

local function saveFile(path, tbl)
  local file = io.open(path, "w")
  if file then
    local data = textutils.serialise(tbl, { compact = true, allow_repetitions = true })
    file:write(data)
    file:close()
  end
end

local function loadFile(path)
  local file = io.open(path, "r")
  if file then
    local data = file:read("a")
    if data == nil then
      return nil
    end
    return textutils.unserialise(data)
  end
end

local function saveConfig()
  toast:info("Saving settings and valid items database")
  saveFile("factory_settings", {
    refreshSeconds = refreshSeconds:get(),
  })
  saveFile("valid_items", validItems:get())
end

local function loadConfig()
  toast:info("Loading settings and valid items database")
  local settings = loadFile("factory_settings")
  local items = loadFile("valid_items")

  if settings ~= nil then
    refreshSeconds:set(settings.refreshSeconds)
  else
    toast:info("Failed to load settings, using default")
  end

  if items ~= nil then
    validItems:set(items)
  else
    toast:info("Failed to load valid items database")
  end
end

--* Application shell *--

frame:addLabel({
  x = 2,
  y = 1,
  text = version,
  foreground = palette.lava,
})

frame:addButton({
  x = "{self.parent.width - self.width}",
  y = 1,
  width = 6,
  height = 1,
  text = "Exit",
  foreground = palette.bg,
  background = palette.danger,
}):onClickUp(function()
  local success, msg = logistics.saveConfig()
  if success then
    toast:info(msg)
  else
    toast:error(msg)
  end

  basalt.schedule(function()
    sleep(0.5)
    saveConfig()
    basalt.schedule(function()
      sleep(0.5)
      basalt.stop()
    end)
  end)
end)

local tabs = frame:addTabControl({
  x = 1,
  y = 2,
  width = basalt.fill(),
  height = basalt.fill(),
})

local statusPage = tabs:addTab("Status")
local recipesPage = tabs:addTab("Recipes")
local gaugesPage = tabs:addTab("Gauges")
local stockPage = tabs:addTab("Stock")
local configPage = tabs:addTab("Config")
local creditsPage = tabs:addTab("Credits")

--* On-Screen Keyboard *--

local kbFrame = nil
local kbClickZone = nil

local clipboard = ""

if isOnMonitor then
  kbClickZone = frame:addFrame({
    x = 1,
    y = 1,
    width = basalt.fill(),
    height = basalt.fill(),
    background = false
  })

  kbClickZone.visible = false

  kbFrame = kbClickZone:addFrame({
    x = "{(parent.width / 2) - (self.width / 2)}",
    y = 4,
    width = 31,
    height = 11,
    background = palette.border
  })

  local rows = {
    { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" },
    { "q", "w", "e", "r", "t", "y", "u", "i", "o", "p" },
    { "a", "s", "d", "f", "g", "h", "j", "k", "l" },
    { "z", "x", "c", "v", "b", "n", "m", "<-" }
  }

  local rowsShift = {
    { "!", "@", "#", "$", "%", "^", "&", "*", "(", ")" },
    { "Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P" },
    { "A", "S", "D", "F", "G", "H", "J", "K", "L" },
    { "Z", "X", "C", "V", "B", "N", "M", "<-" }
  }

  local shiftState = false
  local buttons = {}

  for rIndex, row in ipairs(rows) do
    buttons[rIndex] = {}

    local xOffset = 2
    for idx, key in ipairs(row) do
      local btnWidth = (#key > 1) and 3 or 2

      buttons[rIndex][idx] = kbFrame:addButton({
        x = xOffset,
        y = (rIndex * 2),
        text = key,
        width = btnWidth,
        height = 1,
        background = palette.surface,
        foreground = palette.muted
      }):setStateStyle("focused", {
        background = palette.muted,
        foreground = palette.surface
      }):onClick(function()
        local elem = currentTextInputElem:get()
        local currentText = elem.text or ""
        local btnText = buttons[rIndex][idx].text
        if btnText == "<-" then
          elem.text = currentText:sub(1, -2)
        else
          elem.text = currentText .. btnText
        end
      end)

      xOffset = xOffset + btnWidth + 1
    end
  end

  local copyButton = kbFrame:addButton({
    x = 24,
    y = 10,
    text = "COPY",
    width = 7,
    height = 1,
    background = palette.surface,
    foreground = palette.muted,
  }):setStateStyle("focused", {
    background = palette.muted,
    foreground = palette.surface
  }):onClickUp(function()
    clipboard = currentTextInputElem:get().text
  end)

  local pasteButton = kbFrame:addButton({
    x = 24,
    y = 10,
    text = "PASTE",
    width = 7,
    height = 1,
    background = palette.surface,
    foreground = palette.muted,
    visible = false
  }):setStateStyle("focused", {
    background = palette.muted,
    foreground = palette.surface
  }):onClickUp(function()
    currentTextInputElem:get().text = clipboard
  end)

  kbFrame:addButton({
    x = 2,
    y = 10,
    text = "SHIFT",
    width = 7,
    height = 1,
    background = palette.surface,
    foreground = palette.muted,
  }):setStateStyle("focused", {
    background = palette.muted,
    foreground = palette.surface
  }):onClickUp(function()
    shiftState = not shiftState

    copyButton.visible = not shiftState
    pasteButton.visible = shiftState

    local kb = nil
    if shiftState == true then
      kb = rowsShift
    else
      kb = rows
    end

    for rIndex, row in ipairs(kb) do
      for idx, key in ipairs(row) do
        buttons[rIndex][idx].text = key
      end
    end
  end)

  kbFrame:addButton()
      :setText("SPACE")
      :setPosition(10, 10)
      :setSize(13, 1)
      :setBackground(palette.surface)
      :setForeground(palette.muted)
      :onClickUp(function()
        local elem = currentTextInputElem:get()
        local currentText = elem.text or ""
        elem.text = currentText .. " "
      end):setStateStyle("focused", {
    background = palette.muted,
    foreground = palette.surface
  })

  kbClickZone:onClickUp(function(button, x, y)
    kbClickZone.visible = false
  end)
end

--* Status page *--

local statusPageRow = statusPage:addRow({
  x = 1,
  y = 1,
  width = basalt.fill(),
  height = basalt.fill(),
  gap = 1,
  padding = 1,
})

local statusPageLeftFrame = statusPageRow:addFrame({
  width = basalt.fill(1),
  height = basalt.fill(),
  background = palette.surface
})

local statusPageRightFrame = statusPageRow:addFrame({
  width = basalt.fill(1),
  height = basalt.fill(),
  background = palette.surface
})

local statusPageLeftColumn = statusPageLeftFrame:addColumn({
  width = basalt.fill(),
  height = basalt.fill(),
  padding = 1,
})

local statusPageLeftHeader = statusPageLeftFrame:addFrame({
  x = 1,
  y = 1,
  width = basalt.fill(),
  height = 1,
  background = palette.raised
})

statusPageLeftHeader:addLabel({
  x = "{(self.parent.width / 2) - (self.width / 2) + 1}",
  y = 1,
  text = "FACTORY STATUS",
  foreground = palette.muted,
})

statusPageLeftColumn:addLabel({
  text = "",
})

statusPageLeftColumn:addLabel({
  width = 31,
  text = basalt.computed(function()
    local time = timeSinceStartup:get()

    local sec = math.floor(time % 60)
    local timeString = string.format("%is", sec)

    if time > 59 then
      local min = math.floor((time % 3600) / 60)
      timeString = string.format("%im:", min) .. timeString
    end

    if time > 3599 then
      local hours = math.floor(time / 3600)
      timeString = string.format("%ih:", hours) .. timeString
    end

    return timeString .. " since startup"
  end),
})

statusPageLeftColumn:addLabel({
  width = 31,
  text = basalt.computed(function()
    return outstandingReqCount:get() .. " outstanding requests"
  end),
})

statusPageLeftColumn:addLabel({
  width = 31,
  text = basalt.computed(function()
    return powerDraw:get() .. " watts of power draw"
  end),
})

local statusPageRightColumn = statusPageRightFrame:addColumn({
  width = basalt.fill(),
  height = basalt.fill(),
  padding = 1,
})

local statusPageRightHeader = statusPageRightFrame:addFrame({
  x = 1,
  y = 1,
  width = basalt.fill(),
  height = 1,
  background = palette.raised
})

statusPageRightHeader:addLabel({
  x = "{(self.parent.width / 2) - (self.width / 2) + 1}",
  y = 1,
  text = "OUTSTANDING REQUESTS",
  foreground = palette.muted,
})

statusPageRightColumn:addLabel({
  text = "",
})

statusPageRightColumn:addTable({
  width = function(self)
    local maxWidth = 0
    for _, row in ipairs(self.data) do
      local w = #row[1] + 1 + 4 + 1
      maxWidth = math.max(maxWidth, w)
    end
    return maxWidth
  end,
  height = 14,
  scrollbar = "auto",
  columns = {
    { title = "Item" },
    { title = "Cnt", width = 4 },
  },
  data = outstandingRequests:map(function(requests)
    local res = {}
    if #requests == 0 then
      local n = ((({ term.getSize() })[1] / 2)) / 2
      return { { string.rep(" ", n), "", "" } }
    end

    for i, item in ipairs(requests) do
      local itemCountText = tostring(item.count)
      if item.count > 1000 then
        itemCountText = tostring(item.count / 1000) .. "k"
      end

      res[i] = { formatItemName(item), itemCountText }
    end

    return res
  end),
})

--* Recipes page *--

local recipesPageFlexColumn = recipesPage:addColumn({
  x = 2,
  y = 2,
  width = basalt.fill(),
  height = basalt.fill(),
  gap = 1,
})

recipesTable = recipesPageFlexColumn:addTable({
  x = 2,
  y = 3,
  width = "{self.parent.width - 1}",
  height = basalt.fill(),
  scrollbar = "auto",
  columns = {
    { title = "Item",   width = 10 },
    { title = "Address" },
    { title = "NBT",    width = 8 },
  },
  data = recipes:map(function(r)
    local res = {}

    local maxNameStrLength = 10
    for i, recipe in ipairs(r) do
      local item = recipe.result

      local nbtStr = ""
      if item.nbt then
        nbtStr = "..." .. string.sub(item.nbt, #item.nbt - 3, #item.nbt)
      end

      local nameStr = formatItemName(item)
      maxNameStrLength = math.max(maxNameStrLength, #nameStr)

      local addressStr = ""
      if type(recipe.address) == "string" then
        addressStr = recipe.address
      elseif type(recipe.address) == "table" then
        addressStr = recipe.address[1]
      else
        addressStr = "Invalid"
        toast:warning("Recipe address type invalid! (" .. type(recipe.address) .. ")")
      end

      res[i] = { nameStr, addressStr, nbtStr }
    end
    recipesTable.columns[1].width = maxNameStrLength

    return res
  end),
})

local recipesPageButtonRow = recipesPageFlexColumn:addRow({
  width = basalt.fill(),
  height = basalt.auto(),
  gap = 1,
  padding = 1,
  justify = "start"
})

local newRecipeButton = recipesPageButtonRow:addButton({
  width = basalt.auto(),
  text = "New",
})

local duplicateRecipeButton = recipesPageButtonRow:addButton({
  width = basalt.auto(),
  text = "Duplicate",
})

local editRecipeButton = recipesPageButtonRow:addButton({
  width = basalt.auto(),
  text = "Edit",
})

local deleteRecipeButton = recipesPageButtonRow:addButton({
  width = basalt.auto(),
  text = "Delete",
})

--* Gauges page *--

local gaugesPageFlexColumn = gaugesPage:addColumn({
  x = 1,
  y = 1,
  width = basalt.fill(),
  height = basalt.fill(),
  gap = 1,
  padding = 1,
})

local gaugeTable = gaugesPageFlexColumn:addTable({
  width = "{self.parent.width - self.x}",
  height = 8,
  scrollbar = "auto",
  columns = {
    { title = "Cnt",        width = 5 },
    { title = "Item" },
    { title = "NBT Filter", width = 10 },
    { title = "Lvl",        width = 8 },
  },
  data = stockLevelConfigs:map(function(configs)
    local res = {}

    for i, config in ipairs(configs) do
      -- Generate a filter for the item specified by the
      -- config
      local itemFilter = logistics.generateFilter(config)
      -- Get the count of items that match the filter
      local itemCount = logistics.getStockItemCount(itemFilter)

      -- Format itemCount into a string
      local stockCountText = tostring(itemCount)
      if itemCount > 1000 then
        stockCountText = tostring(itemCount / 1000) .. "k"
      end

      -- Format the stockLevelConfig's count field
      -- into a string
      local levelCountText = tostring(config.count)
      if config.count > 1000 then
        levelCountText = tostring(config.count / 1000) .. "k"
      end

      -- NBT element in the item table passed to formatItemName()
      local formattedNBT = nil

      -- Displayed string in the NBT Filter column
      local nbtStr = ""
      if config.nbt then
        if #config.nbt > 0 then
          nbtStr = "NBT"
          -- The only time formattedNBT should have a value
          -- is when a specific NBT value is being filtered
          -- for, as the output of formatItemName won't make
          -- much sense otherwise.
          formattedNBT = config.nbt
        elseif #config.nbt == 0 then
          nbtStr = "No NBT"
        end
      else
        nbtStr = "Any NBT"
      end

      local lvlStr = ""
      if config.level == "up to" then
        lvlStr = "<= " .. levelCountText
      elseif config.level == "at least" then
        lvlStr = ">= " .. levelCountText
      else
        lvlStr = "??"
        toast:warning("Invalid gauge level condition!")
      end

      local nameStr = formatItemName({ name = config.name, nbt = formattedNBT })
      res[i] = { stockCountText, nameStr, nbtStr, lvlStr }
    end

    return res
  end),
})

local gaugesPageButtonRow = gaugesPageFlexColumn:addRow({
  width = basalt.fill(),
  height = basalt.auto(),
  name = "gaugesPageButtonRow",
  gap = 1,
  justify = "end"
})

local newGaugeButton = gaugesPageButtonRow:addButton({
  width = basalt.auto(),
  text = "New",
})

local deleteGaugeButton = gaugesPageButtonRow:addButton({
  width = basalt.auto(),
  text = "Delete",
})

local gaugeItemSelectDropdown = gaugesPage:addDropdown({
  x = 2,
  y = "{gaugesPageButtonRow.y}",
  name = "gaugeItemSelectDropdown",
  width = 10,
  text = "Item",
  dropHeight = 4,
  items = gaugeItemSelectList:map(function(value)
    return value
  end),
})

local gaugeLvlSelectDropdown = gaugesPage:addDropdown({
  x = "{gaugeItemSelectDropdown.x}",
  y = "{gaugeItemSelectDropdown.y + 2}",
  name = "gaugeLvlSelectDropdown",
  width = 10,
  text = "Level",
  dropHeight = 2,
  items = { "at least", "up to" },
})

local gaugeCountSelectInput = gaugesPage:addInput({
  x = "{gaugeLvlSelectDropdown.x + gaugeLvlSelectDropdown.width + 1}",
  y = "{gaugeLvlSelectDropdown.y}",
  name = "gaugeCountSelectInput",
  width = 10,
  placeholder = "Count"
})

local gaugeNBTFilterDropdown = gaugesPage:addDropdown({
  x = "{gaugeLvlSelectDropdown.x}",
  y = "{gaugeLvlSelectDropdown.y + 2}",
  name = "gaugeNBTFilterDropdown",
  width = 12,
  text = "NBT Filter",
  dropHeight = 2,
  items = { "No NBT", "Any NBT", "NBT" },
})

--* Stock page *--

local stockPageFlexRow = stockPage:addRow({
  x = 2,
  y = 2,
  width = basalt.fill(),
  height = basalt.auto(),
  gap = 1,
})

stockPageFlexRow:addTable({
  x = 2,
  y = 3,
  --width = 40,
  width = function(self)
    local maxWidth = 0
    for _, row in ipairs(self.data) do
      local w = #row[1] + 1 + 4 + 1 + 8 + 1
      maxWidth = math.max(maxWidth, w)
    end
    return maxWidth
  end,
  height = 14,
  scrollbar = "auto",
  columns = {
    { title = "Item" },
    { title = "Cnt", width = 4 },
    { title = "NBT", width = 8 },
  },
  data = stock:map(function(s)
    local res = {}

    for i, item in ipairs(s) do
      local itemText = tostring(item.count)
      if item.count > 1000 then
        itemText = tostring(item.count / 1000) .. "k"
      end

      local nbtStr = ""
      if item.nbt then
        nbtStr = "..." .. string.sub(item.nbt, #item.nbt - 3, #item.nbt)
      end

      res[i] = { item.displayName, itemText, nbtStr }
    end

    return res
  end),
})

stockPageFlexRow:addButton({
  width = basalt.auto(),
  text = "New",
})

--* Config page *--

configPage:addLabel({
  x = 2,
  y = 2,
  text = "CONFIGURATION",
  foreground = palette.muted,
})

--* Credits page *--

local creditsPageFrame = creditsPage:addFrame({
  x = 2,
  y = 1,
  width = "{parent.width - 2}",
  height = "{parent.height - 1}",
  background = false,
})

local creditsPageFlexRow = creditsPageFrame:addRow({
  x = 1,
  y = 1,
  width = basalt.fill(),
  height = basalt.auto(),
  gap = 1,
  justify = "center",
})

creditsPageFlexRow:addLabel({
  text = "CREDITS",
  foreground = palette.muted,
})

creditsPageFrame:addList({
  x = 1,
  y = 2,
  width = basalt.fill(),
  height = 8,
  items = {
    "NikkiOfTheValley - Developer",
    "Chara-kori - Artist",
    "NikkiOfTheValley - " .. logistics.version .. " - Developer",
    "Pyroxenium - Basalt 2.5 - UI Framework",
    "Rochet2 - lualzw - Compression",
    "Sebastian Steinhauer - msgpack.lua - Table Encoding",
  },
})

--* Recipe creation/editing frame *--

local recipeEditorFrame = frame:addFrame({
  x = 1,
  y = 2,
  width = basalt.fill(),
  height = basalt.fill(),
  background = palette.bg,
  visible = false
})

local recipeEditorHeader = recipeEditorFrame:addFrame({
  x = 1,
  y = 1,
  width = basalt.fill(),
  height = 1,
  background = palette.border
})

recipeEditorHeader:addLabel({
  x = "{(self.parent.width / 2) - (self.width / 2) + 1}",
  y = 1,
  text = "RECIPE EDITOR",
  foreground = palette.muted,
})

local recipeEditorInputEditorFrame = recipeEditorFrame:addFrame({
  x = 1,
  y = 1,
  name = "recipeEditorInputEditorFrame",
  width =
  "{math.max(recipeEditorNonCraftingItemList.x + recipeEditorNonCraftingItemList.width, recipeEditorCraftingFrame.x + recipeEditorCraftingFrame.width)}",
  height =
  "{math.max(recipeEditorNonCraftingItemList.y + recipeEditorNonCraftingItemList.height, recipeEditorCraftingFrame.y + recipeEditorCraftingFrame.height)}",
  background = false,
})

recipeEditorFrame:addFrame({
  x = 2,
  y = 2,
  width = "{self.parent.width / 2 - 2}",
  height = 1,
  background = palette.raised
}):addLabel({
  x = "{(self.parent.width / 2) - (self.width / 2) + 1}",
  y = 1,
  text = editingRecipeInputs:map(function(value)
    if value then
      return "INPUT EDITOR"
    else
      return "RESULT EDITOR"
    end
  end),
  foreground = palette.muted,
})

recipeEditorFrame:addFrame({
  x = "{self.parent.width / 2 + 1}",
  y = 2,
  width = "{self.parent.width / 2 - 2}",
  height = 1,
  background = palette.raised
}):addLabel({
  x = "{(self.parent.width / 2) - (self.width / 2) + 1}",
  y = 1,
  text = "SETTINGS",
  foreground = palette.muted,
})

local recipeEditorNonCraftingItemList = recipeEditorInputEditorFrame:addList({
  x = 2,
  y = 3,
  name = "recipeEditorNonCraftingItemList",
  width = "{recipeEditorItemSelect.width}",
  height = 7,
})

local recipeEditorCraftingFrame = recipeEditorInputEditorFrame:addFrame({
  x = 2,
  y = 3,
  name = "recipeEditorCraftingFrame",
  width = 11,
  height = 9,
  visible = false,
})

local recipeEditorCraftingButtons = {}

for i = 0, 8 do
  recipeEditorCraftingButtons[i + 1] = recipeEditorCraftingFrame:addButton({
    x = ((i % 3) * 3) + 2,
    y = (math.floor(i / 3) * 3) + 1,
    name = tostring(i),
    width = basalt.auto(),
    text = "+",
  })

  recipeEditorCraftingButtons[i + 1]:setStateStyle("currentSlot", {
    background = palette.lava,
  })

  recipeEditorCraftingButtons[i + 1]:setStateStyle("hasItem", {
    background = palette.danger
  })
end

local recipeEditorItemSelect = recipeEditorFrame:addDropdown({
  x = 2,
  y = basalt.computed(function()
    if editingRecipeInputs:get() then
      if isCraftingRecipe:get() then
        return recipeEditorCraftingFrame.y + recipeEditorCraftingFrame.height
      else
        return recipeEditorNonCraftingItemList.y + recipeEditorNonCraftingItemList.height
      end
    else
      return 10
    end
  end),
  name = "recipeEditorItemSelect",
  width = 10,
  text = "Item",
  dropHeight = 3,
  items = recipeEditorItemList:map(function(value)
    return value
  end),
})

local recipeEditorItemCountInput = recipeEditorFrame:addInput({
  x = "{recipeEditorItemSelect.x + recipeEditorItemSelect.width + 1}",
  y = "{recipeEditorItemSelect.y}",
  width = 7,
  placeholder = "Count",
})

local recipeEditorAddItemButton = recipeEditorFrame:addButton({
  x = "{recipeEditorNonCraftingItemList.x}",
  y = "{recipeEditorItemSelect.y + 2}",
  width = basalt.auto(),
  height = 1,
  text = "+",
  visible = "{recipeEditorNonCraftingItemList.visible and recipeEditorInputEditorFrame.visible}"
})

recipeEditorFrame:addSwitch({
  x = "{self.parent.width - craftingRecipeToggleLabel.width - self.width - 1}",
  y = 3,
  name = "craftingRecipeToggle"
}):bind("checked", isCraftingRecipe)

recipeEditorFrame:addLabel({
  x = "{self.parent.width - self.width}",
  y = 3,
  name = "craftingRecipeToggleLabel",
  text = "Crafting Request"
})

local recipeEditorAddressList = recipeEditorFrame:addList({
  x = "{self.parent.width - self.width - 1}",
  y = 4,
  name = "recipeEditorAddressList",
  width = 20,
  height = 3,
  items = currentRecipeAddressList:map(function(value)
    return value
  end)
})

local recipeEditorAddressInput = recipeEditorFrame:addInput({
  x = "{self.parent.width - self.width - 1}",
  y = "{recipeEditorAddressList.y + recipeEditorAddressList.height}",
  width = 20,
  placeholder = "Address",
})

local recipeEditorAddAddressButton = recipeEditorFrame:addButton({
  x = "{self.parent.width - self.width - 5}",
  y = "{recipeEditorAddressList.y + recipeEditorAddressList.height + 1}",
  width = basalt.auto(),
  height = 1,
  text = "+"
})

local recipeEditorRemoveAddressButton = recipeEditorFrame:addButton({
  x = "{self.parent.width - self.width - 1}",
  y = "{recipeEditorAddressList.y + recipeEditorAddressList.height + 1}",
  width = basalt.auto(),
  height = 1,
  text = "-"
})

local recipeEditorButtonRow = recipeEditorFrame:addRow({
  x = 1,
  y = "{self.parent.height - self.height}",
  name = "recipeEditorButtonRow",
  width = basalt.fill(),
  height = 4,
  gap = 1,
  padding = 1,
  justify = "end"
})

local recipeEditorEditInputsButton = recipeEditorButtonRow:addButton({
  width = basalt.auto(),
  text = "Edit Inputs",
})

local recipeEditorEditResultButton = recipeEditorButtonRow:addButton({
  width = basalt.auto(),
  text = "Edit Result",
})

local recipeEditorConfirmButton = recipeEditorButtonRow:addButton({
  width = basalt.auto(),
  text = "Confirm",
})

local recipeEditorExitButton = recipeEditorButtonRow:addButton({
  width = basalt.auto(),
  text = "Exit",
})

--* Application actions *--

local function pauseLogistics()
  if not logisticsPaused:get() then
    logisticsPaused:set(true)
    toast:info("Logistics paused", 1)
  end
end

local function resumeLogistics()
  if logisticsPaused:get() then
    logisticsPaused:set(false)
    toast:info("Logistics resumed", 1)
  end
end

local function getKeyIndex(tbl, key)
  local index = 0
  for k, _ in pairs(tbl) do
    index = index + 1
    if k == key then
      return index
    end
  end
  return nil -- Key not found
end

local function getIndexKey(tbl, idx)
  local i = 0
  for key, _ in pairs(tbl) do
    i = i + 1
    if i == idx then
      return key
    end
  end
  return nil -- Index not found
end

-- Recipe menu actions

newRecipeButton:onClickUp(function()
  creatingRecipe:set(true)
  editingRecipeInputs:set(true)
  -- Reset the selected crafting slot
  selectedSlotIdx:set(0)
  pauseLogistics()
  logistics.updateStock()

  isCraftingRecipe:set(false)
  recipeEditorAddressInput.text = ""
  currentRecipeAddressList:set({})
  currentRecipeInputIndices:set({})
  currentRecipeInputCounts:set({})
  currentRecipeResult:set({})

  -- Reset the crafting menu's buttons
  for i = 1, 9, 1 do
    recipeEditorCraftingButtons[i]:setState("hasItem", false)
  end

  recipeEditorFrame:focus()
  recipeEditorFrame.visible = true
  tabs.visible = false
end)

duplicateRecipeButton:onClickUp(function()
  local index = recipesTable.selected
  if not index then
    toast:warning("Select a recipe first!")
    return
  end

  local recipe = recipes:get()[index]

  -- Set all the non-table keys first,
  -- since they aren't copied by reference
  local newRecipe = { craftingRequest = recipe.craftingRequest }

  -- Copy the result
  local newRecipeResult = {}
  newRecipeResult.name = recipe.result.name
  newRecipeResult.count = recipe.result.count

  if recipe.result.nbt ~= nil then
    newRecipeResult.nbt = recipe.result.nbt
  end

  newRecipe.result = newRecipeResult

  -- Copy the address
  if type(recipe.address) == "string" then
    -- Directly set the address
    newRecipe.address = recipe.address
  elseif type(recipe.address) == "table" then
    -- Copy the address table
    newRecipe.address = {}
    for i, address in ipairs(recipe.address) do
      newRecipe.address[i] = address
    end
  else
    toast:error("Recipe address type invalid! (" .. type(recipe.address) .. ")")
  end

  -- Copy the inputs
  local newRecipeInputs = {}
  if newRecipe.craftingRequest then
    for i = 1, 9 do
      if recipe.inputs[i] ~= nil then
        newRecipeInputs[i] = { name = recipe.inputs[i].name, count = recipe.inputs[i].count }
      else
        newRecipeInputs[i] = nil
      end
    end
  else
    for i, input in ipairs(recipe.inputs) do
      newRecipeInputs[i] = {}
      for k, data in pairs(input) do
        newRecipeInputs[i][k] = data
      end
    end
  end

  newRecipe.inputs = newRecipeInputs

  table.insert(recipes:get(), newRecipe)
  recipes:touch()
end)

editRecipeButton:onClickUp(function()
  local index = recipesTable.selected
  if not index then
    toast:warning("Select a recipe first!")
    return
  end

  editingRecipe:set(true)
  editingRecipeInputs:set(true)
  -- Reset the selected slot
  selectedSlotIdx:set(0)
  pauseLogistics()
  logistics.updateStock()

  local recipe = recipes:get()[index]
  isCraftingRecipe:set(recipe.craftingRequest)


  currentRecipeAddressList:set({})
  currentRecipeInputIndices:set({})
  currentRecipeInputCounts:set({})
  currentRecipeResult:set({})
  local inputs = currentRecipeInputIndices:get()
  local inputCounts = currentRecipeInputCounts:get()
  local result = currentRecipeResult:get()

  result.name = recipe.result.name
  result.nbt = recipe.result.nbt
  result.count = recipe.result.count
  currentRecipeResult:touch()

  -- Set the address
  if type(recipe.address) == "string" then
    -- Directly set the address
    currentRecipeAddressList:get()[1] = recipe.address
    currentRecipeAddressList:touch()
  elseif type(recipe.address) == "table" then
    -- Copy the address table
    for i, address in ipairs(recipe.address) do
      currentRecipeAddressList:get()[i] = address
    end
    currentRecipeAddressList:touch()
  else
    toast:error("Recipe address type invalid! (" .. type(recipe.address) .. ")")
  end

  if recipe.craftingRequest then
    for i = 1, 9 do
      local input = recipe.inputs[i]
      if input ~= nil then
        local inputCopy = { name = input.name, nbt = input.nbt }
        local hash = logistics.hashStrFlat(inputCopy)
        local items = validItems:get()
        if items[hash] ~= nil then
          -- Note: This is safe here, because the validItems table
          -- will not be modified after this, since logistics updates
          -- are paused.
          --inputs[i] = getKeyIndex(items, hash)
          inputs[i] = hash
          inputCounts[i] = input.count
        end
      end
    end
  else
    for i, input in ipairs(recipe.inputs) do
      local inputCopy = { name = input.name, nbt = input.nbt }
      local hash = logistics.hashStrFlat(inputCopy)
      local items = validItems:get()
      if items[hash] ~= nil then
        -- Note: This is safe here, because the validItems table
        -- will not be modified after this, since logistics updates
        -- are paused.
        --inputs[i] = getKeyIndex(items, hash)
        inputs[i] = hash
        inputCounts[i] = input.count
      end
    end
  end

  currentRecipeInputIndices:touch()
  currentRecipeInputCounts:touch()

  recipeEditorFrame:focus()
  recipeEditorFrame.visible = true
  tabs.visible = false
end)

deleteRecipeButton:onClickUp(function()
  local index = recipesTable.selected
  if not index then
    toast:warning("Select a recipe first!")
    return
  end

  dialog:confirm("Delete recipe?", "This cannot be undone.", function(yes)
    if yes then
      table.remove(recipes:get(), index)
      recipes:touch()
    end
    tabs:focus()
  end)
  dialog:focus()
end)

-- Recipe editor actions

recipeEditorAddressList:onSelect(function(self, index, item)
  recipeEditorAddressInput.text = tostring(item)
end)

recipeEditorAddressInput:onChange(function(self, value, oldValue)
  if #currentRecipeAddressList:get() == 1 then
    -- Single address mode
    currentRecipeAddressList:get()[1] = value
    currentRecipeAddressList:touch()
    -- Make sure the selection is persistent
    recipeEditorAddressList:select(1)
  elseif #currentRecipeAddressList:get() > 1 then
    -- Multi-address mode
    if not recipeEditorAddressList.selected then
      self.text = oldValue
      toast:warning("Select an address first!")
    else
      local idx = recipeEditorAddressList.selected
      currentRecipeAddressList:get()[idx] = value
      currentRecipeAddressList:touch()
      -- Make sure the selection is persistent
      recipeEditorAddressList:select(idx)
    end
  end
end)

recipeEditorAddAddressButton:onClickUp(function()
  table.insert(currentRecipeAddressList:get(), "Address")
  currentRecipeAddressList:touch()
  -- Select the created item
  recipeEditorAddressList:select(#currentRecipeAddressList:get())
end)

recipeEditorRemoveAddressButton:onClickUp(function ()
  if not recipeEditorAddressList.selected then
    toast:warning("Select an address first!")
    return
  end
  local idx = recipeEditorAddressList.selected
  -- Remove the item
  table.remove(currentRecipeAddressList:get(), idx)
  currentRecipeAddressList:touch()
  -- Move the selection one item backwards
  recipeEditorAddressList:select(idx - 1)
end)

recipeEditorAddItemButton:onClickUp(function()
  -- Get the first item in the valid items list
  table.insert(currentRecipeInputIndices:get(), getIndexKey(validItems:get(), 1))
  -- Set its count to 1
  table.insert(currentRecipeInputCounts:get(), 1)
  -- Notify Basalt that the tables have been modified
  currentRecipeInputIndices:touch()
  currentRecipeInputCounts:touch()
end)

recipeEditorEditInputsButton:onClickUp(function()
  editingRecipeInputs:set(true)
end)

recipeEditorEditResultButton:onClickUp(function()
  editingRecipeInputs:set(false)
end)

editingRecipeInputs:subscribe(function(checked, _)
  recipeEditorInputEditorFrame.visible = checked

  if not checked then
    local itemCopy = { name = currentRecipeResult:get().name, nbt = currentRecipeResult:get().nbt }
    local hash = logistics.hashStrFlat(itemCopy)

    local idx = getKeyIndex(validItems:get(), hash)
    if idx ~= nil then
      recipeEditorItemSelect:selectItem(idx + 1)
      recipeEditorItemCountInput.text = tostring(currentRecipeResult:get().count)
    else
      toast:error("Result wasn't valid!")
      recipeEditorItemSelect:clearSelection()
      recipeEditorItemCountInput.text = ""
    end
  else
    -- Reset selection and input fields when going back to the input editor
    recipeEditorItemSelect:clearSelection()
    recipeEditorNonCraftingItemList:clearSelection()
    selectedSlotIdx:set(0)
    recipeEditorItemCountInput.text = ""
  end
end)

recipeEditorItemCountInput:onEnter(function(self)
  if editingRecipeInputs:get() then
    currentRecipeInputCounts:get()[selectedSlotIdx:get()] = tonumber(self.text)
    currentRecipeInputCounts:touch()
  else
    currentRecipeResult:get().count = tonumber(self.text)
    currentRecipeResult:touch()
  end
end)

isCraftingRecipe:subscribe(function(checked, _)
  if not checked then
    recipeEditorNonCraftingItemList:focus()
  end
  recipeEditorNonCraftingItemList.visible = not checked
  recipeEditorCraftingFrame.visible = checked
end)

recipeEditorItemSelect:onSelect(function(self, index, item)
  if editingRecipeInputs:get() then
    local slotIndex = selectedSlotIdx:get()
    if slotIndex ~= 0 then
      if index == 1 then
        -- Handle the "None" selection
        table.remove(currentRecipeInputIndices:get(), slotIndex)
        currentRecipeInputIndices:touch()

        if isCraftingRecipe:get() then
          -- Make sure the button's hasItem state is reset
          recipeEditorCraftingButtons[slotIndex]:setState("hasItem", false)
        end
      else
        -- Handle everything else
        local hash = getIndexKey(validItems:get(), index - 1)
        if hash ~= nil then
          currentRecipeInputIndices:get()[slotIndex] = hash
          currentRecipeInputIndices:touch()
        else
          toast:error("Selected item wasn't valid!")
          self:clearSelection()
        end
      end
    else
      toast:warning("Select a slot first!")
      self:clearSelection()
    end
  else
    if index == 1 then
      -- Handle the "None" selection
      currentRecipeResult:get().name = nil
      currentRecipeResult:get().nbt = nil
      currentRecipeResult:touch()
    else
      -- Handle everything else
      local hash = getIndexKey(validItems:get(), index - 1)
      local item = validItems:get()[hash]
      if item ~= nil then
        local result = currentRecipeResult:get()
        result.name = item.name
        result.nbt = item.nbt
      else
        toast:error("Selected item wasn't valid!")
        self:clearSelection()
      end
    end
  end
end)

stock:subscribe(function(value, _)
  for _, item in ipairs(value) do
    local itemCopy = { name = item.name, nbt = item.nbt }
    local hash = logistics.hashStrFlat(itemCopy)
    local items = validItems:get()
    if items[hash] == nil then
      items[hash] = item
      validItems:touch()
    end
  end
end)

validItems:subscribe(function(value, _)
  local list = recipeEditorItemList:get()

  local maxLength = 10
  list[1] = "None"
  local i = 2
  for _, item in pairs(value) do
    list[i] = formatItemName(item)

    maxLength = math.max(maxLength, #list[i])
    i = i + 1
  end
  recipeEditorItemSelect.width = maxLength + 2

  recipeEditorItemList:touch()
end)

for i = 1, 9 do
  recipeEditorCraftingButtons[i]:onClickUp(function()
    local input = getKeyIndex(validItems:get(), currentRecipeInputIndices:get()[i])

    if input ~= nil then
      recipeEditorItemSelect:selectItem(input + 1)
      recipeEditorItemCountInput.text = tostring(currentRecipeInputCounts:get()[i])
    else
      recipeEditorItemSelect:clearSelection()
      recipeEditorItemCountInput.text = ""
    end
    selectedSlotIdx:set(i)
  end)
end

isCraftingRecipe:subscribe(function(checked, _)
  recipeEditorNonCraftingItemList.visible = not checked
  recipeEditorCraftingFrame.visible = checked
end)

currentRecipeInputIndices:subscribe(function(value, _)
  if isCraftingRecipe:get() then
    for i, input in pairs(value) do
      if input ~= nil then
        recipeEditorCraftingButtons[i]:setState("hasItem", true)
      else
        recipeEditorCraftingButtons[i]:setState("hasItem", false)
      end
    end
  else
    local list = {}
    for _, hash in ipairs(currentRecipeInputIndices:get()) do
      table.insert(list, formatItemName(validItems:get()[hash]))
    end

    if #list == 0 then
      list = { "" }
    end

    recipeEditorNonCraftingItemList:setItems(list)
  end
end)

recipeEditorNonCraftingItemList:onSelect(function(self, index, item)
  local input = getKeyIndex(validItems:get(), currentRecipeInputIndices:get()[index])

  if input ~= nil then
    recipeEditorItemSelect:selectItem(input + 1)
    recipeEditorItemCountInput.text = tostring(currentRecipeInputCounts:get()[index])
  else
    recipeEditorItemSelect:clearSelection()
    recipeEditorItemCountInput.text = ""
  end

  selectedSlotIdx:set(index)
end
)

selectedSlotIdx:subscribe(function(value, _)
  if isCraftingRecipe:get() then
    for i = 1, 9 do
      if i == value then
        recipeEditorCraftingButtons[i]:setState("currentSlot", true)
      else
        recipeEditorCraftingButtons[i]:setState("currentSlot", false)
      end
    end
  end
end)

recipeEditorAddressInput:onFocus(function()
  if isOnMonitor and kbClickZone ~= nil then
    kbClickZone.visible = true
    kbClickZone.z = 100
    currentTextInputElem:set(recipeEditorAddressInput)
  end
end)

recipeEditorConfirmButton:onClickUp(function()
  local recipe = nil
  if creatingRecipe:get() then
    -- If the user is creating a recipe, initialize with a blank table
    recipe = {}
  else
    -- If the user is editing a recipe, initialize with the logistic's recipe instance
    recipe = recipes:get()[recipesTable.selected]
  end

  local result = currentRecipeResult:get()

  recipe.craftingRequest = isCraftingRecipe:get()

  -- Set the address
  if #currentRecipeAddressList:get() == 0 then
    recipe.address = "Address"
    toast:warning("No address set, setting to default!")
  elseif #currentRecipeAddressList:get() == 1 then
    -- Set the address to a string
    recipe.address = currentRecipeAddressList:get()[1]
  else
    -- Copy the address table
    recipe.address = {}
    for i, address in ipairs(currentRecipeAddressList:get()) do
      recipe.address[i] = address
    end
  end

  recipe.result = {
    name = result.name,
    nbt = result.nbt,
    count = result.count
  }
  recipe.inputs = {}

  if isCraftingRecipe:get() then
    for i = 1, 9 do
      local hash = currentRecipeInputIndices:get()[i]
      if hash ~= nil then
        local item = validItems:get()[hash]
        if item ~= nil then
          --error(pretty.render(pretty.pretty(item)))
          local res = {
            name = item.name,
            nbt = item.nbt,
            count = currentRecipeInputCounts:get()[i],
          }
          table.insert(recipe.inputs, i, res)
        end
      end
    end
  else
    for i, hash in ipairs(currentRecipeInputIndices:get()) do
      local item = validItems:get()[hash]
      if item ~= nil then
        local res = {
          name = item.name,
          nbt = item.nbt,
          count = currentRecipeInputCounts:get()[i],
        }
        table.insert(recipe.inputs, i, res)
      end
    end
  end

  if creatingRecipe:get() then
    table.insert(recipes:get(), recipe)
  end

  -- Make sure the recipe input hash maps are updated
  -- before resuming logistics
  logistics.recomputeInputHashMap()

  -- We wait to call touch() until here because
  -- recomputeInputHashMap() also modifies `recipes`,
  -- so if we were to call it before here, then we'd
  -- still need to call it again anyhow.
  recipes:touch()

  tabs:focus()
  recipeEditorFrame.visible = false
  tabs.visible = true
  creatingRecipe:set(false)
  editingRecipe:set(false)
  resumeLogistics()
end)

recipeEditorExitButton:onClickUp(function()
  tabs:focus()
  recipeEditorFrame.visible = false
  tabs.visible = true
  creatingRecipe:set(false)
  editingRecipe:set(false)
  resumeLogistics()
end)

-- Gauges menu actions

-- Pauses logistics if the user is in the gauges menu,
-- since editing Logistics.config.stockLevelConfigs
-- while the logistics update loop is running could
-- easily lead to race conditions and invalid states.
tabs:onChange(function(self, index, title)
  -- We use the literal title of the gauges tabs
  -- instead of its index to allow for future tab
  -- reordering
  if title == "Gauges" then
    pauseLogistics()
  else
    resumeLogistics()
  end
end)

-- Handles updating gaugeItemSelectList
recipes:subscribe(function(value, _)
  -- Clear the list first, since iterating over the
  -- recipes will miss removed recipes
  gaugeItemSelectList:set({})

  local maxLength = 10
  local list = gaugeItemSelectList:get()
  for i, recipe in ipairs(value) do
    local str = formatItemName(recipe.result)
    list[i] = str
    maxLength = math.max(maxLength, #str)
  end
  gaugeItemSelectList:touch()
  gaugeItemSelectDropdown.width = maxLength + 2
end)

newGaugeButton:onClickUp(function()
  if not gaugeTable.selected then
    toast:warning("Select a gauge first!")
    return
  end

  local gauge = stockLevelConfigs:get()[gaugeTable.selected]
  local newGauge = {
    name = gauge.name,
    nbt = gauge.nbt,
    level = gauge.level,
    count = gauge.count
  }
  table.insert(stockLevelConfigs:get(), newGauge)
  stockLevelConfigs:touch()
end)

deleteGaugeButton:onClickUp(function()
  if not gaugeTable.selected then
    toast:warning("Select a gauge first!")
    return
  end

  table.remove(stockLevelConfigs:get(), gaugeTable.selected)
end)

-- Used to make sure the gaugeItemSelectDropdown doesn't try
-- to set gaugeTable's data when gaugeTable:onSelect is called
local selectionFromProgram = false

-- Checks if the current selection is from the user
-- Returns 2 values:
-- 1. true if the selection is from the user
-- 2. true if the selection should be cleared
local function checkIsUserSelection()
  if selectionFromProgram == true then
    -- Reset selectionFromProgram
    selectionFromProgram = false
    return false, false
  end

  if not gaugeTable.selected then
    toast:warning("Select a gauge first!")
    return false, true
  end

  return true, false
end

gaugeTable:onSelect(function(self, index, row)
  -- Get the selected config
  local config = stockLevelConfigs:get()[index]

  if config == nil then
    toast:error("Invalid gauge selection!")
    gaugeTable:select(false)
    return
  end

  -- Set the count
  gaugeCountSelectInput.text = tostring(config.count)

  -- Generate a filter using the config
  local filter = logistics.generateFilter({
    name = config.name,
    nbt = config.nbt
  })

  local numRecipes = #logistics.getRecipesWithResult(filter)

  -- Warn the user if the selected gauge has
  -- multiple matching recipes.
  -- Of course, this could be intentional,
  -- but a spurious warning is better than
  -- a messed up logistics network.
  if numRecipes > 1 then
    toast:warning("Selected gauge has multiple matching recipes!")
  end

  -- Get the first recipe that matches the filter
  local recipeIdx = logistics.getRecipeIndexWithResult(filter)

  -- Make sure gaugeItemSelectDropdown doesn't try
  -- to modify gaugeTable's data on the next line
  selectionFromProgram = true
  -- Select the recipe in the item select dropdown
  gaugeItemSelectDropdown:selectItem(recipeIdx)

  -- Set selectionFromProgram again so we can select
  -- the level
  selectionFromProgram = true
  -- Select the level
  if config.level == "at least" then
    gaugeLvlSelectDropdown:selectItem(1)
  elseif config.level == "up to" then
    gaugeLvlSelectDropdown:selectItem(2)
  else
    toast:warning("Selected gauge has an invalid level!")
    gaugeLvlSelectDropdown:clearSelection()
  end

  -- Set selectionFromProgram again so we can select
  -- the NBT filter
  selectionFromProgram = true
  -- Select the NBT filter
  if config.nbt == "" then
    gaugeNBTFilterDropdown:selectItem(1)
  elseif config.nbt == nil then
    gaugeNBTFilterDropdown:selectItem(2)
  else
    gaugeNBTFilterDropdown:selectItem(3)
  end

  -- Reset selectionFromProgram
  selectionFromProgram = false
end)

gaugeItemSelectDropdown:onSelect(function(self, index, item)
  -- Check if the selection is from the user
  local valid, clear = checkIsUserSelection()
  if not valid then
    if clear then
      self:clearSelection()
      return
    end
  end

  -- Get the selected config
  local config = stockLevelConfigs:get()[gaugeTable.selected]
  -- Get the selected recipe's result
  local result = recipes:get()[index].result
  -- Set its name to the selected recipe's name field
  config.name = result.name

  if result.nbt ~= nil then
    -- If the recipe has NBT, set the config's
    -- NBT field to the recipe's NBT field
    config.nbt = result.nbt
    gaugeNBTFilterDropdown:selectItem(3)
  else
    -- Otherwise, set the config's NBT field
    -- to nil, meaning no NBT filtering
    config.nbt = nil
  end

  stockLevelConfigs:touch()
end)

gaugeLvlSelectDropdown:onSelect(function(self, index, item)
  -- Check if the selection is from the user
  local valid, clear = checkIsUserSelection()
  if not valid then
    if clear then
      self:clearSelection()
      return
    end
  end

  -- Get the selected config
  local config = stockLevelConfigs:get()[gaugeTable.selected]

  if index == 1 then
    config.level = "at least"
    stockLevelConfigs:touch()
  elseif index == 2 then
    -- "up to" isn't implemented, so
    -- warn the user about that and
    -- force select "at least"
    toast:warning("'up to' is not implemented!")
    self:selectItem(1)
    return
    --config.level = "up to"
    --stockLevelConfigs:touch()
  else
    toast:warning("Invalid level selection!")
    self:clearSelection()
    return
  end
end)

gaugeCountSelectInput:onEnter(function(self)
  if not gaugeTable.selected then
    toast:warning("Select a gauge first!")
    self.text = ""
    return
  end

  -- Get the selected config
  local config = stockLevelConfigs:get()[gaugeTable.selected]

  -- Convert the input text into a number
  local num = tonumber(self.text)
  -- Make sure the input text was convertible
  if num == nil then
    toast:warning("Invalid input!")
    return
  end

  -- Set the count
  config.count = num
  stockLevelConfigs:touch()
end)

gaugeNBTFilterDropdown:onSelect(function(self, index, item)
  -- Check if the selection is from the user
  local valid, clear = checkIsUserSelection()
  if not valid then
    if clear then
      self:clearSelection()
      return
    end
  end

  -- Get the selected config
  local config = stockLevelConfigs:get()[gaugeTable.selected]

  if index == 1 then
    -- no NBT
    config.nbt = ""
    stockLevelConfigs:touch()
  elseif index == 2 then
    -- any NBT
    config.nbt = nil
    stockLevelConfigs:touch()
  elseif index == 3 then
    -- NBT

    -- It isn't allowed to select NBT
    -- using this dropdown, since trying
    -- to fit every NBT value into the
    -- dropdown would make it difficult
    -- to navigate.

    -- Warn the user and clear the
    -- selection
    toast:warning("NBT can't be set here! Use the item dropdown!")
    self:clearSelection()
    return
  else
    toast:warning("Invalid NBT filter selection!")
    self:clearSelection()
    return
  end
end)

-- Update logistics logic
basalt.schedule(function()
  -- Startup delay, so the startup
  -- messages are displayed long enough
  -- to read them
  sleep(2)

  while true do
    if not logisticsPaused:get() then
      logistics.updateStock()
      logistics.updateOutstandingRequests()
      logistics.updateStockLevels()
    end
    sleep(refreshSeconds:get())
  end
end)

-- Callbacks from the logistics library

logistics.outstandingReqUpdateCallback = function()
  outstandingRequests:set({})
  local data = outstandingRequests:get()
  for idx, req in pairs(logistics.outstandingRequests) do
    data[idx] = req.result
  end
  outstandingRequests:touch()
  outstandingReqCount:set(#logistics.outstandingRequests)
end

logistics.configLoadCallback = function()
  recipes:set(logistics.config.recipes)
  stockLevelConfigs:set(logistics.config.stockLevelConfigs)
end

logistics.stockUpdateCallback = function()
  stock:set(logistics.stock)
  toast:info("Stock updated", 1)
end

-- Update time in status page
basalt.schedule(function()
  while true do
    timeSinceStartup:set(os.clock())
    sleep(1)
  end
end)

local success, msg = logistics.loadConfig()
if success then
  toast:info(msg)
else
  toast:error(msg)
end

loadConfig()

local _, res = pcall(basalt.run)

saveConfig()
logistics.saveConfig()



-- local exitingProgram = false

-- local function updateLogistics()
--   while true do
--     logistics.updateStock()
--     logistics.updateOutstandingRequests()
--     logistics.updateStockLevels()
--     sleep(2.5)
--   end
-- end

-- logistics.loadConfig()

-- local _, res = pcall(updateLogistics)
-- if res == "Terminated" or exitingProgram then
--   print("Exiting...")
--   logistics.saveConfig()
-- end
