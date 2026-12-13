local matrixLib = require("utils.matrix")
local utils = require("utils")

---@class Tiles
---@field _type string
---@field raw table|nil
---@field matrix Matrix
local tilesStruct = {}

---@param matrix Matrix
---@param separator string|nil
---@param empty string|nil
---@return string
function tilesStruct.matrixToTileString(matrix, separator, empty)
    separator = separator or ""
    empty = empty or "0"

    local width, height = matrix:size()

    local lines = {}

    for y = 1, height do
        local row = {}

        local start = matrix:index(1, y)
        local stop = matrix:index(width, y)

        for i = start, stop do
            row[#row + 1] = matrix[i] or empty
        end

        table.insert(lines, table.concat(row, separator))
    end

    return table.concat(lines, "\n")
end

---@param matrix Matrix
---@param empty string
---@return integer[]
local function getRelevantCols(matrix, empty)
    empty = empty or "0"

    local width, height = matrix:size()
    local relevantCols = utils.newTable(height, 0)

    for y = 1, height do
        local matrixRowStart = matrix:index(0, y)
        local x = width

        -- Look for first non empty tile from right to left
        -- A nil cell is treated as empty: a damaged matrix must not widen the range below.
        while x > 0 do
            local value = matrix[matrixRowStart + x]

            if value ~= nil and value ~= empty then
                break
            end

            x = x - 1
        end

        relevantCols[y] = x
    end

    return relevantCols
end

---@param relevantCols integer[]
---@return integer
local function getRelevantRowCount(relevantCols)
    for y = #relevantCols, 1, -1 do
        if relevantCols[y] > 0 then
            return y
        end
    end

    return 0
end

---@param matrix Matrix
---@param separator string|nil
---@param empty string|nil
---@return string
function tilesStruct.matrixToTileStringMinimized(matrix, separator, empty)
    separator = separator or ""
    empty = empty or "0"

    local relevantCols = getRelevantCols(matrix, empty)
    local relevantRowsCount = getRelevantRowCount(relevantCols)
    local lines = {}

    for y = 1, relevantRowsCount do
        local start = matrix:index(1, y)
        local stop = matrix:index(relevantCols[y], y)
        local hasNil = false

        for i = start, stop do
            if matrix[i] == nil then
                hasNil = true

                break
            end
        end

        if hasNil then
            local row = {}

            for i = start, stop do
                row[#row + 1] = matrix[i] or empty
            end

            lines[y] = table.concat(row, separator)

        else
            lines[y] = table.concat(matrix, separator, start, stop)
        end
    end

    return table.concat(lines, "\n")
end

---@param tiles string
---@param separator string|integer|nil
---@param empty string|integer|nil
---@return Matrix
function tilesStruct.tileStringToMatrix(tiles, separator, empty)
    separator = separator or 1
    empty = empty or "0"
    tiles = tiles:gsub("\r\n", "\n")

    local lines = tiles:split("\n")()

    local cols = 0
    local rows = #lines

    for _, line in ipairs(lines) do
        cols = math.max(cols, #line)
    end

    local res = matrixLib.filled(empty, cols, rows)
    local parseNumber = type(empty) == "number"

    for y, line in ipairs(lines) do
        for x, char in ipairs(utils.splitUTF8(line, separator)) do
            if parseNumber then
                res:setInbounds(x, y, tonumber(char))

            else
                res:setInbounds(x, y, char)
            end
        end
    end

    return res
end

-- Returns nil if no resizing is needed
---@param tiles Tiles
---@param width integer
---@param height integer
---@param default string|integer
---@param offsetX integer|nil
---@param offsetY integer|nil
---@return Matrix|nil
function tilesStruct.resizeMatrix(tiles, width, height, default, offsetX, offsetY)
    offsetX = offsetX or 0
    offsetY = offsetY or 0

    local tilesMatrix = tiles.matrix
    local tilesWidth, tilesHeight = tilesMatrix:size()

    local offsetXPos = math.max(offsetX, 0)
    local offsetYPos = math.max(offsetY, 0)
    local offsetXNeg = math.min(offsetX, 0)
    local offsetYNeg = math.min(offsetY, 0)

    local hasOffset = offsetX ~= 0 or offsetY ~= 0
    local sameSize = tilesWidth == width and tilesHeight == height

    if not sameSize or hasOffset then
        local simpleResize = not hasOffset and tilesWidth <= width and tilesHeight <= height
        local newTilesMatrix = matrixLib.filled(default, width, height)

        if simpleResize then
            for x = 1, tilesWidth do
                for y = 1, tilesHeight do
                    newTilesMatrix:setInbounds(x, y, tilesMatrix:get(x, y, default))
                end
            end

        else
            for x = 1, width do
                for y = 1, height do
                    newTilesMatrix:set(x + offsetXPos, y + offsetYPos, tilesMatrix:get(x - offsetXNeg, y - offsetYNeg, default))
                end
            end
        end

        return newTilesMatrix
    end
end

---@param tiles Tiles
---@param width integer
---@param height integer
---@param default string|nil
---@return Tiles
function tilesStruct.resize(tiles, width, height, default)
    local newTilesMatrix = tilesStruct.resizeMatrix(tiles, width, height, default or "0")

    if newTilesMatrix then
        return tilesStruct.fromMatrix(newTilesMatrix)
    end

    return tiles
end

---@param m Matrix
---@param raw table|nil
---@return Tiles
function tilesStruct.fromMatrix(m, raw)
    local tiles = {
        _type = "tiles",
        raw = raw
    }

    tiles.matrix = m

    return tiles
end

-- Adds or removes amount rows/columns from the given side
---@param tiles Tiles
---@param side "left"|"right"|"up"|"down"
---@param amount integer
---@param default string|nil
---@return Tiles|false
function tilesStruct.directionalResize(tiles, side, amount, default)
    if not tiles then
        return false
    end

    local newTilesMatrix
    local width, height = tiles.matrix:size()

    if side == "left" then
        newTilesMatrix = tilesStruct.resizeMatrix(tiles, width + amount, height, default or "0", amount, 0)

    elseif side == "right" then
        newTilesMatrix = tilesStruct.resizeMatrix(tiles, width + amount, height, default or "0", 0, 0)

    elseif side == "up" then
        newTilesMatrix = tilesStruct.resizeMatrix(tiles, width, height + amount, default or "0", 0, amount)

    elseif side == "down" then
        newTilesMatrix = tilesStruct.resizeMatrix(tiles, width, height + amount, default or "0", 0, 0)
    end

    if newTilesMatrix then
        return tilesStruct.fromMatrix(newTilesMatrix)
    end

    return tiles
end

---@param data table
---@return Tiles
function tilesStruct.decode(data)
    return tilesStruct.fromMatrix(tilesStruct.tileStringToMatrix(data.innerText or ""), data)
end

---@param tiles Tiles
---@return table
function tilesStruct.encode(tiles)
    local res = {}

    res.innerText = tilesStruct.matrixToTileStringMinimized(tiles.matrix)

    return res
end

return tilesStruct