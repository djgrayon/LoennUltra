local matrix = require("utils.matrix")
local tilesStruct = require("structs.tiles")

local objectTilesStruct = {}

---@param tiles Tiles
---@param width integer
---@param height integer
---@param default integer|nil
---@return Tiles
function objectTilesStruct.resize(tiles, width, height, default)
    return tilesStruct.resize(tiles, width, height, default or -1)
end

---@param m Matrix
---@param raw table|nil
---@return Tiles
function objectTilesStruct.fromMatrix(m, raw)
    local tiles = {
        _type = "object_tiles",
        raw = raw
    }

    tiles.matrix = m

    return tiles
end

---@param tiles Tiles
---@param side "left"|"right"|"up"|"down"
---@param amount integer
---@param default integer|nil
---@return Tiles|false
function objectTilesStruct.directionalResize(tiles, side, amount, default)
    return tilesStruct.directionalResize(tiles, side, amount, default or -1)
end

---@param data table
---@return Tiles
function objectTilesStruct.decode(data)
    return objectTilesStruct.fromMatrix(tilesStruct.tileStringToMatrix(data.innerText or "", ",", -1))
end

---@param tiles Tiles
---@return table
function objectTilesStruct.encode(tiles)
    local res = {}

    res.innerText = tilesStruct.matrixToTileStringMinimized(tiles.matrix, ",", -1)

    return res
end

return objectTilesStruct