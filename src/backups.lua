local configs = require("configs")
local loadedState = require("loaded_state")
local fileLocations = require("file_locations")
local utils = require("utils")
local logging = require("logging")
local lfs = require("lib.lfs_ffi")
local history = require("history")

local backups = {}

backups.lastBackup = 0

local timestampFormat = "%Y-%m-%d %H-%M-%S"
local timestampPattern = "(%d%d%d%d)-(%d%d)-(%d%d) (%d%d)-(%d%d)-(%d%d)"

local inProgress = {}
local backedUpRevision = setmetatable({}, {__mode = "k"})

function backups.getBackupMapName(side)
    side = side or loadedState.side

    if side then
        local map = side.map
        local mapName = map.package
        local hasPackageName = mapName and #mapName > 0

        if not hasPackageName then
            if side == loadedState.side and loadedState.filename then
                mapName = utils.filename(utils.stripExtension(loadedState.filename))

            else
                mapName = "Unsaved"
            end
        end

        return mapName
    end
end

-- Folder to put the backup in
function backups.getBackupPath(side)
    local backupsPath = fileLocations.getBackupPath()
    local mapName = backups.getBackupMapName(side)

    if mapName then
        return utils.joinpath(backupsPath, mapName)
    end
end

local function findOldestBackup(fileInformations)
    local oldestTimestamp, oldestSequence = math.huge, math.huge
    local oldestFilename

    for filename, info in pairs(fileInformations) do
        if info.created < oldestTimestamp or (info.created == oldestTimestamp and info.sequence < oldestSequence) then
            oldestTimestamp, oldestSequence = info.created, info.sequence
            oldestFilename = filename
        end
    end

    return oldestFilename
end

-- TODO - Implement more modes, fallback to "oldest" for now
local function findBackupToPrune(fileInformations)
    local pruningMode = configs.backups.backupMode

    return findOldestBackup(fileInformations)
end

local function getTimeFromFilename(filename)
    local year, month, day, hour, minute, second = string.match(filename, timestampPattern)

    return os.time({year=year, month=month, day=day, hour=hour, min=minute, sec=second})
end

function backups.cleanupBackups(side, path)
    local backupFilenames = backups.getMapBackups(side, path)
    local backupCount = #backupFilenames
    local maximumBackups = configs.backups.maximumFiles

    if backupCount > maximumBackups then
        local fileInformations = {}

        for _, filename in ipairs(backupFilenames) do
            fileInformations[filename] = {
                filename = filename,
                created = getTimeFromFilename(filename),
                sequence = tonumber(filename:match("_(%d+)%.bin$")) or 0
            }
        end

        while backupCount > maximumBackups do
            local deleteFilename = findBackupToPrune(fileInformations)

            if not deleteFilename then
                break
            end

            local success = utils.remove(deleteFilename)

            if not success then
                break
            end

            fileInformations[deleteFilename] = nil
            backupCount -= 1
        end
    end
end

function backups.getMapBackups(side, path)
    local filenames = {}
    local backupPath = path or backups.getBackupPath(side)

    if backupPath then
        -- utils.getFilenames only works on mounted paths
        for filename in lfs.dir(backupPath) do
            -- Make sure the filename has the expected format
            if utils.fileExtension(filename) == "bin" then
                if string.match(filename, timestampPattern) then
                    local fullPath = utils.joinpath(backupPath, filename)

                    table.insert(filenames, fullPath)
                end
            end
        end
    end

    return filenames
end

-- Preserve the usual timestamp name. Additional successful writes in that
-- second are distinct retention entries, ordered by their numeric suffix.
local lastSecond
local sequences = {}

local function nextBackupFilename(path, timestamp)
    if timestamp ~= lastSecond then
        lastSecond, sequences = timestamp, {}
    end

    local sequence = sequences[path] or 0
    local filename
    repeat
        local suffix = sequence == 0 and "" or "_" .. sequence
        filename = utils.joinpath(path, timestamp .. suffix .. ".bin")
        sequence += 1
    until not lfs.symlinkattributes(filename) and not loadedState.currentSaves[filename]

    sequences[path] = sequence
    return filename
end

function backups.createBackup(side, lastChange)
    side = side or loadedState.side
    if not side or inProgress[side] then
        return
    end

    local backupPath = backups.getBackupPath(side)
    local timestamp = os.date(timestampFormat, os.time())
    local filename = nextBackupFilename(backupPath, timestamp)
    local revision = side == loadedState.side and history.revision
    local changed = lastChange or history.lastChange

    inProgress[side] = true
    loadedState.saveBackup(filename, side, function(success)
        inProgress[side] = nil
        if success then
            if revision then
                backedUpRevision[side] = revision
                if side == loadedState.side then
                    backups.lastBackup = changed
                end
            end
            logging.debug(string.format("Created map backup to '%s'", filename))
            backups.cleanupBackups(side, backupPath)
        end
    end)
end

function backups.createBackupDevice()
    local device = {
        _type = "device",
        _enabled = true
    }

    device.deltaTimeAcc = 0
    device.backupRate = configs.backups.backupRate

    -- Always keep the device running, but skip the backup step if backups are disabled
    -- Prevent hammering the config for values, update every time we would make a backup
    function device.update(dt)
        device.deltaTimeAcc += dt

        if device.deltaTimeAcc >= device.backupRate then
            device.deltaTimeAcc -= device.backupRate
            device.backupRate = configs.backups.backupRate

            if configs.backups.enabled then
                if history.lastChange > 0 and backedUpRevision[loadedState.side] ~= history.revision then
                    backups.createBackup(loadedState.side, history.lastChange)
                end
            end
        end
    end

    return device
end

return backups