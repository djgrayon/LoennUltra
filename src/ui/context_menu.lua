local ui = require("ui")
local uiElements = require("ui.elements")
local uiUtils = require("ui.utils")

local utils = require("utils")
local widgetUtils = require("ui.widgets.utils")
local configs = require("configs")

local targetElement
local contextMenuRoot

local contextMenuHandler = {}
local contextStack = {}

local function findContextMenu(contextMenu)
    for i = #contextStack, 1, -1 do
        if contextStack[i] == contextMenu then
            return i
        end
    end
end

local function closeContextMenu(contextMenu)
    if not contextMenu or contextMenu.__contextMenuClosed then
        return
    end

    local index = findContextMenu(contextMenu)

    if not index then
        return
    end

    contextMenu.__contextMenuClosed = true

    contextMenu:removed()
    contextMenu:removeSelf()

    for i = #contextStack, 1, -1 do
        if contextStack[i] == contextMenu then
            table.remove(contextStack, i)

            break
        end
    end
end

local function keyReleaseHook(orig, self, key, ...)
    if key == "escape" then
        -- Remove the menu spawned by the current target and every menu opened from it
        local openedMenus = {}

        for i = 1, #contextStack do
            openedMenus[i] = contextStack[i]
        end

        local found = false

        for _, contextMenu in ipairs(openedMenus) do
            local spawnedFrom = contextMenu.spawnedFrom

            if not found and targetElement == spawnedFrom then
                found = true
            end

            if found then
                closeContextMenu(contextMenu)
            end
        end

    else
        orig(self, key, ...)
    end
end

local function createContextMenu(spawnedFrom, widget, options)
    local x, y = love.mouse.getPosition()

    local window = uiElements.panel(widget):with({
        interactive = 2,
        updateHidden = true,

        x = -1024,
        y = -1024
    }):hook({
        update = contextMenuHandler.contextWindowUpdate,
        onKeyRelease = keyReleaseHook
    })

    window.spawnedFrom = spawnedFrom
    window.visibilityMode = options.mode or "hovered"
    window.removed = options.removed or function() end

    table.insert(contextStack, window)
    contextMenuRoot:layout()
    ui.root:recollect()

    ui.runLate(function()
        widgetUtils.moveWindow(window, x, y)
    end)

    return window
end

function contextMenuHandler.contextWindowUpdate(orig, self, dt)
    orig(self, dt)

    local hovering = ui.hovering
    local focusing = ui.focusing

    for i = #contextStack, 1, -1 do
        local contextMenu = contextStack[i]
        local target
        local spawnedFrom = contextStack[i + 1] or targetElement
        local visibilityMode = contextMenu.visibilityMode

        if visibilityMode == "hovered" then
            target = hovering

        elseif visibilityMode == "focused" then
            target = focusing or hovering
        end

        while target do
            if target == contextMenu or target == spawnedFrom then
                return
            end

            target = target._parentProxy or target.parent
        end

        closeContextMenu(contextMenu)
    end
end

function contextMenuHandler.showContextMenu(widget, options)
    targetElement = ui.hovering

    -- Menus opened from inside an open context menu are nested inside it; keep that chain
    local anchorIndex
    local target = targetElement

    while target do
        anchorIndex = findContextMenu(target)

        if anchorIndex then
            break
        end

        target = target._parentProxy or target.parent
    end

    local firstToClose = anchorIndex and anchorIndex + 1 or 1

    while #contextStack >= firstToClose do
        closeContextMenu(contextStack[#contextStack])
    end

    local windowContent = widgetUtils.getSimpleOverlayWidget(widget)

    if windowContent then
        local window = createContextMenu(targetElement, windowContent, options)

        ui.focusing = window

        return window
    end
end

function contextMenuHandler.getContextMenu()
    if not contextMenuRoot then
        contextMenuRoot = uiElements.group(contextStack)
    end

    return contextMenuRoot
end

local function defaultShowMenu(customButton)
    return function(self, x, y, button, istouch)
        local menuButton = customButton or configs.editor.contextMenuButton

        return button == menuButton
    end
end

-- True when the point is inside the element or one of its children. The context menu opens on
-- release, so releasing outside the item after dragging away must not open it.
local function isPointInside(element, x, y)
    local hovering = ui.root and ui.root:getChildAt(x, y)

    while hovering do
        if hovering == element then
            return true
        end

        hovering = hovering.parent
    end

    return false
end

function contextMenuHandler.addContextMenu(target, widget, options)
    options = options or {}

    local shouldShowMenu = options.shouldShowMenu or defaultShowMenu(options.contextButton)

    target:hook({
        onRelease = function(orig, self, x, y, button, istouch)
            if shouldShowMenu(self, x, y, button, istouch) and isPointInside(self, x, y) then
                contextMenuHandler.showContextMenu(widget, options)

            else
                orig(self, x, y, button, istouch)
            end
        end
    })

    return target
end

return contextMenuHandler
