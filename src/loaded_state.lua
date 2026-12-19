local viewportHandler = require("viewport_handler")
local tasks = require("utils.tasks")
local mapcoder = require("mapcoder")
local sceneHandler = require("scene_handler")
local filesystem = require("utils.filesystem")
local fileLocations = require("file_locations")
local utils = require("utils")
local history = require("history")
local persistence = require("persistence")
local configs = require("configs")
local saveSanitizers = require("save_sanitizers")
local windowTitleUtils = require("window_title")
local modHandler = require("mods")
local logging = require("logging")

local sideStruct = require("structs.side")
local mapStruct = require("structs.map")

local state = {}

state.currentSaves = {}
state.pendingSaves = {}

-- Add to persistence most recent files
-- Ordered from most recently opened -> oldest, with no duplicates
local function addToRecentFiles(filename)
    if not filename or filename == "" then
        return
    end

    local maxEntries = configs.editor.recentFilesEntryLimit
    local recentFiles = persistence.recentFiles or {}

    for i = #recentFiles, 1, -1 do
        if recentFiles[i] == filename then
            table.remove(recentFiles, i)
        end
    end

    table.insert(recentFiles, 1, filename)

    for i = maxEntries + 1, #recentFiles do
        recentFiles[i] = nil
    end

    persistence.recentFiles = recentFiles
end

local function updateSideState(side, roomName, filename, eventName)
    -- Require late so triggers/entities can use state
    local celesteRender = require("celeste_render")

    eventName = eventName or "editorMapLoaded"

    modHandler.invalidateFilenamesCacheFromPath(filename)

    celesteRender.invalidateRoomCache()
    celesteRender.clearBatchingTasks()

    state.filename = filename
    state.side = side
    state.map = state.side.map
    state.subLayers = mapStruct.getSubLayers(state.side.map)

    celesteRender.loadCustomTilesetAutotiler(state)

    history.reset()

    local initialRoom = nil

    if configs.editor.openMapPosition == "extents" then
        initialRoom = state.map and state.map.rooms[1]

        state.selectItem(initialRoom)

        if state.map and #state.map.rooms > 0 then
            require("input_devices.viewport_device").zoomToExtents(state.map)
        end

    else
        local startLevel = state.side
            and state.side.meta
            and state.side.meta.mode
            and state.side.meta.mode.StartLevel

        if startLevel and startLevel ~= "" then
            initialRoom = state.getRoomByName(startLevel)
        end

        if not initialRoom then
            initialRoom = state.map and state.map.rooms[1]
        end

        state.selectItem(initialRoom)

        if initialRoom then
            viewportHandler.moveToPosition(
                initialRoom.x + initialRoom.width / 2,
                initialRoom.y + initialRoom.height / 2,
                nil,
                true
            )
        end
    end

    persistence.lastLoadedFilename = filename
    persistence.lastSelectedRoomName = state.selectedItem and state.selectedItem.name

    addToRecentFiles(filename)

    windowTitleUtils.updateWindowTitle(state)

    sceneHandler.changeScene("Editor")
    sceneHandler.sendEvent(eventName, filename)

    local missingDependencies = modHandler.checkForMissingMods(filename)

    if #missingDependencies > 0 then
        sceneHandler.sendEvent("editorMapMissingDependencies", missingDependencies)
    end
end

function state.getLayerName(layer)
    local side = state.side

    if side and side.editorInformation and side.editorInformation.layerNames then
        local name = state.side.editorInformation.layerNames[layer]

        if name then
            return utils.trim(name)
        end
    end
end

function state.setLayerName(layer, name)
    local side = state.side

    name = name and utils.trim(name)

    -- Clear data if empty string
    if name == "" then
        name = nil
    end

    if not side then
        return
    end

    if not side.editorInformation then
        side.editorInformation = {}
    end

    if not side.editorInformation.layerNames then
        side.editorInformation.layerNames = {}
    end

    if side.editorInformation.layerNames[layer] ~= name then
        side.editorInformation.layerNames[layer] = name
        history.madeChanges = true
    end
end

-- Calls before save functions
function state.defaultBeforeSaveCallback(filename, state)
    return saveSanitizers.beforeSave(filename, state)
end

-- Custom callbacks also delegate to the default handler with its original
-- two arguments. Scope the request to that synchronous callback.
local completingSave
local lastAppliedSave = 0

function state.defaultAfterSaveCallback(filename, state)
    local request = completingSave
    if request then
        if request.side ~= state.side or request.sequence < lastAppliedSave then
            return
        end
        lastAppliedSave = request.sequence
    end

    state.filename = filename
    if not request or request.revision == history.revision then
        history.madeChanges = false
    end

    return saveSanitizers.afterSave(filename, state)
end

function state.defaultVerifyErrorCallback(filename)
    sceneHandler.sendEvent("editorMapVerificationFailed", filename)

    filesystem.remove(filename)
end

local function decodeFile(filename, successCallback, errorCallback, verifying)
    tasks.newTask(function()
        local data = mapcoder.decodeFile(filename)
        assert(type(data) == "table" and data.__name, "Invalid map data")
        if verifying then
            assert(data.__name == "Map", "Invalid saved map root")
        end
        sideStruct.decodeTaskable(data)
    end, function(task)
        local side = task.result
        if task.success and type(side) == "table" and type(side.map) == "table" and type(side.map.rooms) == "table" then
            successCallback(side)
        else
            errorCallback(filename)
        end
    end)
end

function state.verifyFile(filename, successCallback, errorCallback)
    decodeFile(filename, function()
        successCallback()
    end, errorCallback or state.defaultVerifyErrorCallback, true)
end

function state.getTemporaryFilename(filename)
    return filename .. ".saving"
end

-- Native dialogs can complete out of order on platforms using NFD threads.
-- Manual file actions supersede older choices, automatic backups do not.
local fileAction = 0

local function beginFileAction()
    fileAction += 1
    return fileAction
end

-- A newer transition supersedes any older prompt or deferred action. Keep
-- editing enabled while writes drain and abandon the action on a newer edit.
local function resumeTransition()
    local transition = state.transition
    if not transition or not transition.ready or next(state.currentSaves) then
        return
    end

    state.transition = nil
    if transition.side == state.side and transition.revision == history.revision then
        transition.action()
    end
end

local function requestTransition(action, event, ...)
    beginFileAction()
    state.transition = {side = state.side, revision = history.revision, action = action}
    if history.madeChanges then
        sceneHandler.sendEvent(event, ...)
    else
        state.transition.ready = true
        resumeTransition()
    end
end

function state.confirmTransition(transition, choice)
    if not transition or transition ~= state.transition or transition.side ~= state.side then
        return
    end

    transition.revision = history.revision
    if choice == "save" then
        transition.saving = true
        state.saveCurrentMap(function(filename, owner)
            state.defaultAfterSaveCallback(filename, owner)
            if transition == state.transition then
                if history.madeChanges then
                    state.transition = nil
                else
                    transition.ready = true
                end
            end
        end)
    elseif choice == "discard" then
        transition.ready = true
        resumeTransition()
    else
        state.transition = nil
    end
end

function state.requestQuit(arg)
    if history.madeChanges or next(state.currentSaves) then
        requestTransition(function()
            history.madeChanges = false
            love.event.quit(arg)
        end, "editorQuitWithChanges", arg)
        return true
    end
end

local function loadFile(filename, roomName, afterLoad)
    local function failed()
        sceneHandler.changeScene("Editor")
        sceneHandler.sendEvent("editorMapLoadFailed", filename)
    end

    -- Transitions drain active writers before consulting recovery files.
    local temporaryFilename = state.getTemporaryFilename(filename)
    if filesystem.isFile(temporaryFilename) then
        if not filesystem.pathAttributes(filename) then
            if not filesystem.rename(temporaryFilename, filename) then
                failed()
                return
            end
        else
            filesystem.remove(temporaryFilename)
        end
    end

    sceneHandler.changeScene("Loading")
    require("trigger_text").clearCache()

    decodeFile(filename, function(side)
        updateSideState(side, roomName, filename, "editorMapLoaded")
        if afterLoad then
            afterLoad(filename)
        end
    end, failed)
end

function state.loadFile(filename, roomName, afterLoad)
    if filename then
        requestTransition(function()
            loadFile(filename, roomName, afterLoad)
        end, "editorLoadWithChanges", state.filename, filename)
    end
end

local startSave
local saveSequence = 0

-- A task callback runs outside the scheduler's protected coroutine. Keep
-- plugin callbacks and event handlers from stranding a lock or a queue.
local function protectedCall(callback, ...)
    local ok, result = pcall(callback, ...)
    if not ok then
        logging.warning("Save failed: " .. tostring(result))
    end
    return ok, result
end

local function notifySaved(request)
    local filename = request.filename
    if request.side == state.side and filename == state.filename then
        addToRecentFiles(filename)
        sceneHandler.sendEvent("editorMapSaved", filename)
    end
end

local function finishSave(request, event)
    local filename = request.filename
    if state.currentSaves[filename] ~= request then
        return
    end

    if request.staging then
        local ok, removed = protectedCall(filesystem.remove, request.temporary)
        if not ok or not removed then
            logging.warning("Could not remove save stage: " .. request.temporary)
        end
    end

    if event == "editorMapSaved" and request.side == state.side and request.after then
        completingSave = request
        local ok = protectedCall(request.after, filename, state)
        completingSave = nil
        if not ok then
            event = "editorMapSaveFailed"
        end
    end

    -- Keep the slot reserved through callbacks. Reentrant saves join the
    -- same queue. Never replay queued work after a failure or interruption.
    local success = event == "editorMapSaved"
    if request.backupComplete then
        protectedCall(request.backupComplete, success)
    end
    if success and not request.backupComplete then
        protectedCall(notifySaved, request)
    elseif not success then
        if not request.backupComplete and state.transition and (state.transition.ready or state.transition.saving) then
            state.transition = nil
        end
        local path = event == "editorMapVerificationFailed" and state.getTemporaryFilename(filename) or filename
        protectedCall(sceneHandler.sendEvent, event, path)
    end

    local pending = state.pendingSaves[filename]
    state.pendingSaves[filename] = nil
    state.currentSaves[filename] = nil
    if success and pending then
        startSave(pending)
    end
    resumeTransition()
end

local function replaceSave(request)
    local ok, replaced, message = pcall(filesystem.replace, request.temporary, request.path)
    if not ok or not replaced then
        logging.warning("Save replacement failed: " .. tostring(message or replaced))
        finishSave(request, "editorMapSaveFailed")
        return
    end

    request.staging = false
    finishSave(request, "editorMapSaved")
end

local function runSave(request)
    local filename = request.filename
    local stale = not request.backupComplete and request.side ~= state.side
    if stale or (request.before and not request.before(filename, state)) then
        finishSave(request, "editorMapSaveInterrupted")
        return
    end

    local directory = filesystem.dirname(request.path)
    if directory then
        assert(filesystem.mkpath(directory))
    end
    request.temporary = state.getTemporaryFilename(request.path)

    tasks.newTask(function()
        local data = sideStruct.encodeTaskable(request.side)
        assert(data and data.__name == "Map", "Missing encoded map")

        -- Check ownership immediately before opening, after the binary
        -- encoder's yields. Only loadFile may recover an existing stage.
        assert(mapcoder.encodeFile(request.temporary, data, nil, function(path, mode)
            local existing = filesystem.linkAttributes(path)
            assert(not existing, "Save stage already exists: " .. path)
            local file, message = io.open(path, mode)
            request.staging = file ~= nil
            return file, message
        end))
    end, function(task)
        if not task.success then
            finishSave(request, "editorMapSaveFailed")
        elseif not request.verify then
            replaceSave(request)
        else
            local ok = protectedCall(state.verifyFile, request.temporary, function()
                replaceSave(request)
            end, function()
                finishSave(request, "editorMapVerificationFailed")
            end)
            if not ok then
                finishSave(request, "editorMapVerificationFailed")
            end
        end
    end)
end

-- Freeze relative paths at request time. Keep the caller's spelling for
-- callbacks, recent files and the public registry.
local windows = utils.getOS() == "Windows"

local function savePath(filename)
    if windows then
        filename = filename:gsub("/", "\\")
        if filename:match("^%a:") or filename:sub(1, 1) == "\\" then
            return filename
        end
    elseif filename:sub(1, 1) == "/" then
        return filename
    end

    return filesystem.joinpath(filesystem.currentDirectory(), filename)
end

local function sameDestination(a, b)
    if windows then
        return filesystem.windowsPathKey and filesystem.windowsPathKey(a) == filesystem.windowsPathKey(b)
    end

    -- The directory survives replacement, the destination inode does not.
    -- stat resolves dot components and parent links without changing cwd.
    local nameA, nameB = filesystem.filename(a), filesystem.filename(b)
    if nameA == nameB then
        local left = filesystem.pathAttributes(filesystem.dirname(a))
        local right = filesystem.pathAttributes(filesystem.dirname(b))
        return left and right and left.dev == right.dev and left.ino == right.ino
    elseif nameA and nameB and nameA:lower() == nameB:lower() then
        -- Case sensitivity depends on the volume. Check existing entries.
        local left, right = filesystem.linkAttributes(a), filesystem.linkAttributes(b)
        return left and right and left.dev == right.dev and left.ino == right.ino
    end

    return false
end

startSave = function(request)
    local filename = request.filename
    request.path = request.path or savePath(filename)
    for key, active in pairs(state.currentSaves) do
        if key == filename or sameDestination(active.path, request.path) then
            if request.backupComplete then
                request.backupComplete(false)
            else
                -- Coalesce aliases in the active writer's pending slot.
                state.pendingSaves[key] = request
            end
            return
        end
    end

    state.currentSaves[filename] = request
    if not protectedCall(runSave, request) then
        finishSave(request, "editorMapSaveFailed")
    end
end

-- Backups share persistence and verification, never editor save callbacks.
function state.saveBackup(filename, side, onComplete)
    startSave({filename = filename, side = side, verify = true, backupComplete = onComplete})
end

-- The warning is raised synchronously by the before-save sanitizer. The
-- interrupted attempt releases its slot as usual. Only Yes can resume it.
function state.vanillaSaveRetry(filename)
    local request = state.currentSaves[filename]
    local transition = state.transition

    return function()
        if not request or request.action ~= fileAction or request.side ~= state.side
            or request.revision ~= history.revision then
            return
        end

        beginFileAction()
        if transition and transition.saving then
            state.transition = transition
        end
        request.before = false
        startSave(request)
    end
end

function state.saveFile(filename, afterSaveCallback, beforeSaveCallback, addExtIfMissing, verifyMap)
    if not (filename and state.side) then
        return
    end

    if addExtIfMissing ~= false and filesystem.fileExtension(filename) ~= "bin" then
        filename ..= ".bin"
    end

    saveSequence += 1
    startSave({
        filename = filename,
        side = state.side,
        revision = history.revision,
        sequence = saveSequence,
        action = beginFileAction(),
        before = beforeSaveCallback == nil and state.defaultBeforeSaveCallback or beforeSaveCallback,
        after = afterSaveCallback == nil and state.defaultAfterSaveCallback or afterSaveCallback,
        verify = verifyMap ~= false
    })
end

function state.selectItem(item, add)
    local itemType = utils.typeof(item)
    local previousItem = state.selectedItem
    local previousItemType = state.selectedItemType

    if itemType == "room" then
        persistence.lastSelectedRoomName = item.name
    end

    if add and state.selectedItem then
        if state.selectedItemType ~= "table" then
            state.selectedItem = {
                [state.selectedItem] = state.selectedItemType
            }

            state.selectedItemType = "table"
        end

        if not state.selectedItem[item] then
            state.selectedItem[item] = itemType

            sceneHandler.sendEvent("editorMapTargetChanged", state.selectedItem, state.selectedItemType, previousItem, previousItemType, add)
        end

    else
        state.selectedItem = item
        state.selectedItemType = itemType

        sceneHandler.sendEvent("editorMapTargetChanged", state.selectedItem, state.selectedItemType, previousItem, previousItemType, add)
    end
end

function state.getSelectedRoom()
    return state.selectedItemType == "room" and state.selectedItem or false
end

function state.getSelectedFiller()
    return state.selectedItemType == "filler" and state.selectedItem or false
end

function state.getSelectedItem()
    return state.selectedItem, state.selectedItemType
end

function state.isItemSelected(item)
    if state.selectedItem == item then
        return true

    elseif state.selectedItemType == "table" then
        return not not state.selectedItem[item]
    end

    return false
end

function state.openMap()
    local targetDirectory = fileLocations.getCelesteDir()

    if state.filename and filesystem.isFile(state.filename) then
        targetDirectory = filesystem.dirname(state.filename)
    end

    local side = state.side
    local action = beginFileAction()
    filesystem.openDialog(targetDirectory, "bin", function(filename)
        if action == fileAction and side == state.side then
            state.loadFile(filename)
        end
    end)
end

function state.newMap()
    requestTransition(function()
        updateSideState(sideStruct.decode({}), nil, nil, "editorMapNew")
    end, "editorNewMapWithChanges")
end

function state.saveAsCurrentMap(afterSaveCallback, beforeSaveCallback, addExtIfMissing)
    if state.side then
        local side = state.side
        local action = beginFileAction()
        filesystem.saveDialog(state.filename, "bin", function(filename)
            if action == fileAction and side == state.side then
                state.saveFile(filename, afterSaveCallback, beforeSaveCallback, addExtIfMissing)
            end
        end)
    end
end

function state.saveCurrentMap(afterSaveCallback, beforeSaveCallback, addExtIfMissing)
    if state.side then
        if state.filename then
            state.saveFile(state.filename, afterSaveCallback, beforeSaveCallback, addExtIfMissing)

        else
            state.saveAsCurrentMap(afterSaveCallback, beforeSaveCallback, addExtIfMissing)
        end
    end
end

function state.getRoomByName(name)
    local rooms = state.map and state.map.rooms or {}
    local nameWithLvl = "lvl_" .. name

    for i, room in ipairs(rooms) do
        if room.name == name or room.name == nameWithLvl then
            return room, i
        end
    end
end

function state.initFromPersistence()
    local persistenceType = type(persistence.onlyShowDependedOnMods)

    if persistenceType == "table" then
        state.onlyShowDependedOnMods = persistence.onlyShowDependedOnMods
    end
end

function state.getLayerInformation(layer, key, default)
    local info = state.layerInformation[layer]

    if info then
        if info[key] == nil then
            return default
        end

        return info[key]
    end

    return default
end

function state.initLayerInformation(layer)
    local info = state.layerInformation[layer]

    if not info then
        info = {}
        state.layerInformation[layer] = info

        return info, true
    end

    return info, false
end

function state.setLayerInformation(layer, key, value, onlyIfMissing)
    local info = state.initLayerInformation(layer)

    if info[key] and onlyIfMissing then
        return false
    end

    local changed = info[key] ~= value

    info[key] = value

    if changed then
        sceneHandler.sendEvent("editorLayerInformationChanged", key, value)
    end

    return changed
end

function state.clearRoomRenderCache()
    -- Require late so triggers/entities can use state
    local celesteRender = require("celeste_render")
    local rooms = state.map and state.map.rooms or {}

    -- Clear target canvas and complete cache for all rooms
    celesteRender.invalidateRoomCache(nil, {"canvas", "complete"})

    -- Redraw any visible rooms
    local selectedItem, selectedItemType = state.getSelectedItem()

    celesteRender.clearBatchingTasks()
    celesteRender.forceRedrawVisibleRooms(rooms, state, selectedItem, selectedItemType)
end

-- Check if layer is the same as target, or target is one of layers
local function layerNameCheck(target, layers)
    if target == layers then
        return true
    end

    if type(layers) == "table" then
        return utils.contains(target, layers)
    end

    return false
end

function state.getLayerForceRendered(layer)
    return state.getLayerInformation(layer, "forceRender", false)
end

function state.getLayerShouldRender(layer)
    return state.getLayerInformation(layer, "visible", true)
        or state.getLayerInformation(layer, "forceRender", false)
end

function state.setLayerForceRender(baseLayer, layer, currentValue, otherValue, silent)
    otherValue = otherValue or false

    local changesVisibility = false
    local baseLayerVisible = state.getLayerVisible(baseLayer)

    utils.callIterateFirstIfTable(state.initLayerInformation, layer)

    for target in pairs(state.layerInformation) do
        local layerVisibleBefore = state.getLayerShouldRender(target)
        local targetValue = otherValue or false

        if layerNameCheck(target, layer) then
            targetValue = currentValue
        end

        local infoChanged = state.setLayerInformation(target, "forceRender", targetValue)
        local layerVisibleAfter = state.getLayerShouldRender(target)

        if layerVisibleBefore ~= layerVisibleAfter or not baseLayerVisible and infoChanged then
            changesVisibility = true
        end
    end

    if changesVisibility and silent ~= false then
        state.clearRoomRenderCache()
    end

end

function state.getLayerVisible(layer)
    return state.getLayerInformation(layer, "visible", true)
end

function state.setLayerVisible(layer, visible, silent)
    local changed = state.setLayerInformation(layer, "visible", visible)
    local cleared = changed and silent ~= false

    if cleared then
        state.clearRoomRenderCache()
    end

end

function state.setShowDependendedOnMods(layer, value)
    if type(persistence.onlyShowDependedOnMods) ~= "table" then
        persistence.onlyShowDependedOnMods = {}
    end

    state.onlyShowDependedOnMods[layer] = value
    persistence.onlyShowDependedOnMods[layer] = value

    -- Send event to notify changes in shown dependencies
    sceneHandler.sendEvent("editorShownDependenciesChanged", layer, value)
end

function state.getShowDependedOnMods(layer)
    return state.onlyShowDependedOnMods[layer] or false
end

-- The currently loaded map
state.map = nil

-- The currently selected item (room or filler)
state.selectedItem = nil
state.selectedItemType = nil

-- The viewport for the map renderer
state.viewport = viewportHandler.viewport

-- Rendering information about layers
state.layerInformation = {}

-- Hide content that is not in Everest.yaml
state.onlyShowDependedOnMods = {}

-- Map rendering
state.showRoomBorders = true
state.showRoomBackground = true

function state.doCloseMap()
    beginFileAction()
    state.transition = nil
    local celesteRender = require("celeste_render")

    celesteRender.invalidateRoomCache()
    celesteRender.clearBatchingTasks()

    history.reset()
    if not state.closeMapHistoryGuard then
        state.closeMapHistoryGuard = true

        local realUndo = history.undo
        local realRedo = history.redo

        history.undo = function()
            if state.map then
                realUndo()
            end
        end

        history.redo = function()
            if state.map then
                realRedo()
            end
        end
    end

    state.filename = nil
    state.side = nil
    state.map = nil
    state.subLayers = nil
    state.selectedItem = nil
    state.selectedItemType = nil

    windowTitleUtils.updateWindowTitle(state)
    sceneHandler.changeScene("Editor")
    sceneHandler.sendEvent("editorMapClosed")
end

function state.closeMap()
    if not state.side then
        return
    end

    requestTransition(state.doCloseMap, "editorQuitWithChanges", {closeMap = true})
end

return state