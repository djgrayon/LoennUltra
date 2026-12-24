-- Fake window that acts like a notification device

local ui = require("ui")
local uiElements = require("ui.elements")
local uiUtils = require("ui.utils")

local loadedState = require("loaded_state")
local languageRegistry = require("language_registry")
local mapItemUtils = require("map_item_utils")
local updater = require("updater")
local tasks = require("utils.tasks")

local dependencyEditor = require("ui.dependency_editor")
local notifications = require("ui.notification")

local eventNotifications = {}
local notificationHandlers = {}

function notificationHandlers:saveSanitizerDependenciesMissing(missingMods, usedMods, dependedOnMods)
    local language = languageRegistry.getLanguage()

    notifications.notify(
        function(popup)
            return uiElements.column({
                uiElements.label(tostring(language.ui.notifications.saveSanitizerDependenciesMissing)),
                uiElements.row({
                    uiElements.button(tostring(language.ui.button.yes), function()
                        dependencyEditor.editDependencies()
                        popup:close()
                    end),
                    uiElements.button(tostring(language.ui.button.no), function()
                        popup:close()
                    end),
                    uiElements.button(tostring(language.ui.notifications.saveSanitizerDependenciesRemindMeLater), function()
                        -- Might be reloaded, get latest
                        -- Use / instead of . since this is loaded based on filesystem paths
                        local dependencySaveSanitizer = require("save_sanitizers/check_dependencies")

                        if loadedState.filename then
                            dependencySaveSanitizer.disableEventFor(loadedState.filename)
                        end

                        popup:close()
                    end),
                })
            })
        end,
        -1,
        {clearSameTag = true, tag = "saveSanitizerDependenciesMissing"}
    )
end

function notificationHandlers:saveSanitizerDependenciesUnused(unusedMods, usedMods)
    local language = languageRegistry.getLanguage()

    notifications.notify(
        function(popup)
            return uiElements.column({
                uiElements.label(tostring(language.ui.notifications.saveSanitizerDependenciesUnused)),
                uiElements.row({
                    uiElements.button(tostring(language.ui.button.yes), function()
                        dependencyEditor.editDependencies()
                        popup:close()
                    end),
                    uiElements.button(tostring(language.ui.button.no), function()
                        popup:close()
                    end),
                    uiElements.button(tostring(language.ui.notifications.saveSanitizerDependenciesRemindMeLater), function()
                        local dependencySaveSanitizer = require("save_sanitizers/check_dependencies")

                        if loadedState.filename then
                            dependencySaveSanitizer.disableEventFor(loadedState.filename)
                        end

                        popup:close()
                    end),
                })
            })
        end,
        -1,
        {clearSameTag = true, tag = "saveSanitizerDependenciesUnused"}
    )
end

function notificationHandlers:saveSanitizerVanillaMapWarning(filename)
    local retry = loadedState.vanillaSaveRetry(filename)
    local language = languageRegistry.getLanguage()

    notifications.notify(
        function(popup)
            return uiElements.column({
                uiElements.label(tostring(language.ui.notifications.saveSanitizerVanillaMapWarning)),
                uiElements.row({
                    uiElements.button(tostring(language.ui.button.yes), function()
                        popup:close()
                        retry()
                    end),
                    uiElements.button(tostring(language.ui.button.no), function()
                        popup:close()
                    end),
                })
            })
        end,
        -1,
        {clearSameTag = true, tag = "saveSanitizerVanillaMap"}
    )
end

function notificationHandlers:editorMapSaved(filename)
    local language = languageRegistry.getLanguage()
    local fromBackup = filename ~= loadedState.filename

    -- Only display the notification if the user manually saved
    if not fromBackup then
        notifications.notify(
            string.format(tostring(language.ui.notifications.editorMapSaved), filename),
            nil,
            {clearSameTag = true, tag = "editorMapSaved", clickToClose = true}
        )
    end
end

function notificationHandlers:editorMapSaveFailed(filename)
    local language = languageRegistry.getLanguage()

    notifications.notify(string.format(tostring(language.ui.notifications.editorMapSaveFailed), filename))
end

function notificationHandlers:editorMapVerificationFailed(filename)
    local language = languageRegistry.getLanguage()

    notifications.notify(string.format(tostring(language.ui.notifications.editorMapVerificationFailed), filename))
end

function notificationHandlers:editorMapLoaded(filename)
    local language = languageRegistry.getLanguage()

    notifications.notify(
        string.format(tostring(language.ui.notifications.editorMapLoaded), filename),
        nil,
        {clickToClose = true}
    )
end

function notificationHandlers:editorMapNew(filename)
    local language = languageRegistry.getLanguage()

    notifications.notify(
        string.format(tostring(language.ui.notifications.editorMapNew), filename),
        nil,
        {clickToClose = true}
    )
end

function notificationHandlers:editorMapLoadFailed(filename)
    local language = languageRegistry.getLanguage()

    notifications.notify(string.format(tostring(language.ui.notifications.editorMapLoadFailed), filename))
end

function notificationHandlers:editorHistoryUndoEmpty()
    local language = languageRegistry.getLanguage()

    notifications.notify(
        tostring(language.ui.notifications.editorHistoryUndoEmpty),
        nil,
        {clearSameTag = true, tag = "editorHistoryUndoEmpty", clickToClose = true}
    )
end

function notificationHandlers:editorHistoryRedoEmpty()
    local language = languageRegistry.getLanguage()

    notifications.notify(
        tostring(language.ui.notifications.editorHistoryRedoEmpty),
        nil,
        {clearSameTag = true, tag = "editorHistoryRedoEmpty", clickToClose = true}
    )
end

function notificationHandlers:editorMenuActionUnavailable(messageKey)
    local language = languageRegistry.getLanguage()
    local template = language.ui.notifications[messageKey]

    if not template then
        return
    end

    notifications.notify(
        tostring(template),
        nil,
        {clearSameTag = true, tag = "editorMenuActionUnavailable", clickToClose = true}
    )
end

function notificationHandlers:editorMapMissingDependencies(missing)
    local language = languageRegistry.getLanguage()
    local missingString = table.concat(missing, ", ")
    local message = string.format(tostring(language.ui.notifications.editorMapMissingDependencies), missingString)

    notifications.notify(message, -1)
end

local function confirmTransition(message, saveLabel, discardLabel)
    local transition = loadedState.transition
    local language = languageRegistry.getLanguage()

    notifications.notify(function(popup)
        local function button(label, choice)
            return uiElements.button(tostring(label), function()
                popup:close()
                loadedState.confirmTransition(transition, choice)
            end)
        end

        return uiElements.column({
            uiElements.label(tostring(message)),
            uiElements.row({
                button(saveLabel, "save"),
                button(discardLabel, "discard"),
                button(language.ui.button.cancel, "cancel")
            })
        })
    end, -1, {clearSameTag = true, tag = "documentTransition"})
end

function notificationHandlers:editorQuitWithChanges(quitArg)
    local ui = languageRegistry.getLanguage().ui
    local closing = type(quitArg) == "table" and quitArg.closeMap

    confirmTransition(
        closing and ui.notifications.editorCloseMapWithChanges or ui.notifications.editorQuitWithChanges,
        closing and ui.notifications.editorSaveAndClose or ui.notifications.editorSaveAndQuit,
        closing and ui.button.close or ui.button.quit
    )
end

function notificationHandlers:editorLoadWithChanges(currentFile, filename)
    local labels = languageRegistry.getLanguage().ui.notifications
    confirmTransition(labels.editorLoadWithChanges, labels.editorSaveFirst, labels.editorDiscardChanges)
end

function notificationHandlers:editorNewMapWithChanges()
    local labels = languageRegistry.getLanguage().ui.notifications
    confirmTransition(labels.editorNewWithChanges, labels.editorSaveFirst, labels.editorDiscardChanges)
end

-- TODO - Move over to modal when those are implemented
function notificationHandlers:editorRoomDelete(map, item)
    local language = languageRegistry.getLanguage()

    notifications.notify(function(popup)
        return uiElements.column({
            uiElements.label(tostring(language.ui.notifications.editorDeleteRoom)),
            uiElements.row({
                uiElements.button(tostring(language.ui.button.confirm), function()
                    mapItemUtils.deleteItem(map, item)

                    popup:close()
                end),
                uiElements.button(tostring(language.ui.button.cancel), function()
                    popup:close()
                end),
            })
        })
    end, -1)
end

-- TODO - Move over to modal when those are implemented
function notificationHandlers:updaterUpdateAvailable(latestVersion, currentVersion, shouldNotify)
    local language = languageRegistry.getLanguage()

    local updateTitle = string.format(tostring(language.ui.notifications.updaterUpdateFound), currentVersion, latestVersion)

    if shouldNotify then
        notifications.notify(function(popup)
            return uiElements.column({
                uiElements.label(updateTitle),
                uiElements.row({
                    uiElements.button(tostring(language.ui.notifications.updaterUpdateYes), function()
                        updater.update(latestVersion)
                        popup:close()
                    end),
                    uiElements.button(tostring(language.ui.notifications.updaterUpdateNo), function()
                        popup:close()
                    end),
                    uiElements.button(tostring(language.ui.notifications.updaterRemindMeLater), function()
                        updater.remindMeLater(latestVersion)
                        popup:close()
                    end),
                    uiElements.button(tostring(language.ui.notifications.updaterDontRemindMeAgain), function()
                        updater.dontAskAgain(latestVersion)
                        popup:close()
                    end),
                })
            })
        end, -1)
    end
end

function eventNotifications.getWindow()
    local handler = uiElements.group()

    handler:with(notificationHandlers)

    return handler
end

return eventNotifications