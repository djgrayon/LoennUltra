-- Completes the automatic dependency detection Clöver currently misses:
--   1) asset packs used through decals / tilesets / stylegrounds
--   2) PrismaticHelper cutscene commands used inside dialog text
-- Both hooks degrade silently: any failure keeps the original behaviour.

local logging = require("logging")
local utils = require("utils")

local plugin = {}

local function safeCall(func, ...)
    local success, result = pcall(func, ...)

    if not success then
        logging.warning("[deps-fix] " .. tostring(result))
        return nil
    end

    return result
end

----------------------------------------------------------------------
-- Hook 1: "@ModsCommon@/..." paths -> owning mod
--
-- Clöver sets mountSharedModView to false, so "@ModsCommon@/" is simulated by
-- virtual_fs rather than mounted. Everything downstream of the real path lookup
-- (decals, tilesets, stylegrounds) resolves the owning mod through
-- getModMetadataFromPath, and that lookup silently returns nil for asset packs.
--
-- Wrapping the lookup itself is what actually works: getRealDirectory still
-- returns a path (just not one the "_path" index recognizes), so a fallback
-- installed there never triggers.
----------------------------------------------------------------------

local function installModLookupHook()
    local mods = require("mods")
    local original = mods.getModMetadataFromPath

    if original == nil or mods.cloverDepsFixLookup then
        return
    end

    local commonPrefix = mods.commonModContent

    mods.getModMetadataFromPath = function(path)
        local metadata = original(path)

        if metadata then
            return metadata
        end

        if type(path) ~= "string" or commonPrefix == nil then
            return nil
        end

        if path:sub(1, #commonPrefix) ~= commonPrefix then
            return nil
        end

        return safeCall(function()
            local virtualFs = require("virtual_fs")
            local resolved = virtualFs.resolve and virtualFs.resolve(path)

            if not resolved then
                return nil
            end

            local folder = resolved:match("^%$(.-)%$/")

            if not folder then
                return nil
            end

            local info = mods.loadedMods and mods.loadedMods[folder]

            if info and info.metadata then
                return info.metadata
            end

            return nil
        end)
    end

    mods.cloverDepsFixLookup = true
end

----------------------------------------------------------------------
-- Hook 2: dialog commands -> mod dependencies
----------------------------------------------------------------------

-- FancyText trigger tag -> the mod that provides it.
-- Only tags that uniquely identify a mod belong here.
local dialogCommandMods = {
    ph_trigger = "PrismaticHelper",
    ph_on_skip = "PrismaticHelper",
    ph_highlight = "PrismaticHelper",
}

local dialogCache = {}      -- cacheKey -> { modName = ..., filename = ... } | false

local function readDialogFolder(folder)
    local filesystem = require("utils.filesystem")

    if not filesystem.isDirectory(folder) then
        return false
    end

    for entry, _ in filesystem.listDir(folder) do
        if entry ~= "." and entry ~= ".." and utils.fileExtension(entry) == "txt" then
            local filename = utils.joinpath(folder, entry)
            local content = safeCall(utils.readAll, filename, "rb")

            if content then
                content = utils.stripByteOrderMark(content)

                for command, modName in pairs(dialogCommandMods) do
                    -- FancyText writes triggers as {tag ...}; & and ~ are modifiers.
                    if content:find("{" .. command, 1, true)
                        or content:find("{&" .. command, 1, true)
                        or content:find("{~" .. command, 1, true) then
                        return { modName = modName, filename = entry }
                    end
                end
            end
        end
    end

    return false
end

-- Try the mount point first: it works for zip mods and folder mods alike.
-- The real path is only a fallback for folder mods.
local function scanDialogFolder(modPath, modName)
    local candidates = {}

    if modName then
        table.insert(candidates, "$" .. modName .. "$/Dialog")
    end

    if modPath then
        table.insert(candidates, utils.joinpath(modPath, "Dialog"))
    end

    for _, folder in ipairs(candidates) do
        local result = safeCall(readDialogFolder, folder)

        if result then
            return result
        end
    end

    return false
end

local function analyzeDialogs(modPath, modName, modNames)
    local key = modPath or modName

    if not key then
        return modNames
    end

    local cached = dialogCache[key]

    if cached == nil then
        cached = scanDialogFolder(modPath, modName) or false
        dialogCache[key] = cached
    end

    if cached then
        -- Keep the two level shape used by addAssociatedMods:
        -- modNames[modName][section] = { reason, ... }
        local target = modNames[cached.modName]

        if not target then
            target = {}
            modNames[cached.modName] = target
        end

        target["dialog"] = target["dialog"] or {}
        table.insert(target["dialog"], cached.filename)
    end

    return modNames
end

local function installAnalyzeSideHook()
    local dependencyFinder = require("dependencies")
    local original = dependencyFinder.analyzeSide

    if original == nil or dependencyFinder.cloverDepsFix then
        return
    end

    -- analyzeSide only takes (side). The caller never passes a mod path, so the
    -- currently open map has to provide it.
    dependencyFinder.analyzeSide = function(side)
        local modNames = original(side) or {}

        safeCall(function()
            local loadedState = require("loaded_state")
            local mods = require("mods")

            if not loadedState.filename then
                return
            end

            local modPath = mods.getFilenameModPath(loadedState.filename)
            local modName = mods.getFilenameModName(loadedState.filename)

            analyzeDialogs(modPath, modName, modNames)
        end)

        return modNames
    end

    dependencyFinder.cloverDepsFix = true
end

safeCall(installModLookupHook)
safeCall(installAnalyzeSideHook)

return plugin
