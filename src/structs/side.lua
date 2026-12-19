local tasks = require("utils.tasks")
local utils = require("utils")
local mapStruct = require("structs.map")

local sideStruct = {}

local decoderBlacklist = {
    Filler = true,
    Style = true,
    levels = true
}

local encoderBlacklist = {
    map = true,
    _type = true
}

local function tableify(data, t)
    t = t or {}

    local name = data.__name
    local children = data.__children or {}

    t[name] = {}

    for k, v in pairs(data) do
        if k:sub(1, 1) ~= "_" then
            t[name][k] = v
        end
    end

    for i, child in ipairs(children) do
        tableify(child, t[name])
    end

    return t
end

local function binfileify(name, data)
    local res = {
        __name = name,
        __children = {}
    }

    for k, v in pairs(data) do
        if type(v) ~= "table" then
            res[k] = v
        end
    end

    local childNames = {}

    for k, v in pairs(data) do
        if type(v) == "table" then
            table.insert(childNames, k)
        end
    end

    table.sort(childNames)

    for _, k in ipairs(childNames) do
        table.insert(res.__children, binfileify(k, data[k]))
    end

    if #res.__children == 0 then
        res.__children = nil
    end

    return res
end

function sideStruct.getMapName(side)
    return mapStruct.getMapName(side.map)
end

function sideStruct.decode(data)
    local side = {
        _type = "side"
    }

    for i, v in ipairs(data.__children or {}) do
        local name = v.__name

        if not decoderBlacklist[name] then
            tableify(v, side)
        end
    end

    side.map = mapStruct.decode(data)

    tasks.update(side)

    return side
end

function sideStruct.decodeTaskable(data, tasksTarget)
    local sideTask = tasks.newTask(
        function(task)
            local side = {}
            local mapResult = mapStruct.decode(data)

            assert(type(mapResult) == "table" and type(mapResult.rooms) == "table", "Invalid decoded map")
            side.map = mapResult

            for i, v in ipairs(data.__children or {}) do
                local name = v.__name

                if not decoderBlacklist[name] then
                    tableify(v, side)
                end
            end

            tasks.update(side)
        end,
        nil,
        tasksTarget
    )

    tasks.waitFor(sideTask)
    assert(sideTask.success and sideTask.result and sideTask.result.map, "Side decoding failed")
    tasks.update(sideTask.result)
end

function sideStruct.encode(side, deferUpdate)
    -- Capture rooms, styles and side metadata in one coroutine slice.
    -- Only the detached binfile tree is read by the yielding binary writer.
    local res = mapStruct.encode(side.map, deferUpdate)

    local extraNames = {}

    for k in pairs(side) do
        if not encoderBlacklist[k] then
            table.insert(extraNames, k)
        end
    end

    table.sort(extraNames)

    for _, k in ipairs(extraNames) do
        table.insert(res.__children, binfileify(k, side[k]))
    end

    return res
end

function sideStruct.encodeTaskable(side, tasksTarget)
    local sideTask = tasks.newTask(
        function(task)
            tasks.update(sideStruct.encode(side, true))
        end,
        nil,
        tasksTarget
    )

    tasks.waitFor(sideTask)
    assert(sideTask.success and sideTask.result and sideTask.result.__name == "Map", "Side encoding failed")
    tasks.update(sideTask.result)
    return sideTask.result
end

return sideStruct