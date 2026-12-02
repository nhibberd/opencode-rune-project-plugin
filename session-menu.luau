--!strict
local tree = require("./tree")

return function(ctx: WindowContext, changed: () -> ())
    local Menu = ctx:GetService("Menu")
    local Dialog = ctx:GetService("Dialog")
    local Server = ctx:GetService("Server")
    local Toast = ctx:GetService("Toast")
    local Store = ctx:GetService("Store")
    local unread: StoreValue<{ [string]: { [string]: boolean } }> = Store:Value("manual-unread", {})

    local function setUnread(server: string, id: string, value: boolean)
        local current = unread:Get()
        if (current[server] ~= nil and current[server][id] == true) == value then
            return
        end
        local nextUnread = table.clone(current)
        local sessions = table.clone(nextUnread[server] or {})
        if value then
            sessions[id] = true
        else
            sessions[id] = nil
        end
        nextUnread[server] = sessions
        unread:Set(nextUnread)
    end

    local function clearUnread(server: string, id: string)
        setUnread(server, id, false)
    end

    local function isUnread(server: string, id: string): boolean
        local sessions = unread:Get()[server]
        return sessions ~= nil and sessions[id] == true
    end

    local function menu(session: tree.SessionRow, event: UiEvent)
        local action = Menu:OpenAsync({
            x = event.x,
            y = event.y,
            label = session.title,
            items = {
                { id = "unread", title = "Mark unread" },
                { id = "archive", title = "Archive session" },
                { id = "delete", title = "Delete session…", danger = true },
            },
        })
        if action == "unread" then
            setUnread(session.serverId, session.id, true)
            return
        end
        if action ~= "archive" and action ~= "delete" then
            return
        end
        if action == "delete" and not Dialog:ConfirmAsync({
            title = "Delete session?",
            body = `Permanently delete “{session.title}” and its child sessions? This cannot be undone.`,
            confirmLabel = "Delete",
            destructive = true,
        }) then
            return
        end
        local ok, response = pcall(function()
            return Server:RequestAsync(
                if action == "archive" then "PATCH" else "DELETE",
                `/api/session/{Server:EncodeUri(session.id)}`,
                if action == "archive" then { archived = true } else nil,
                { server = session.serverId, directory = session.directory }
            )
        end)
        if not ok then
            Toast:Error("Session action failed", tostring(response))
        elseif not response.ok then
            Toast:Error("Session action failed", response.error or `Server returned HTTP {response.status}`)
        else
            clearUnread(session.serverId, session.id)
            changed()
            Toast:Success(if action == "archive" then "Session archived" else "Session deleted", session.title)
        end
    end
    return menu, clearUnread, isUnread
end
