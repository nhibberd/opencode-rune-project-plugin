--!strict
local attach = require("./session-menu")
local tree = require("./tree")

return function()
    local choice: string? = nil
    local confirmed = false
    local result = { ok = true, status = 204, text = "" }
    local throws = false
    local requests = 0
    local confirmations = 0
    local changes = 0
    local successes = 0
    local errors = 0
    local expectedMethod = "PATCH"
    local saved: { [string]: { [string]: boolean } } = {}
    local session: tree.SessionRow = {
        id = "fixture/session", serverId = "remote", directory = "/fixture", title = "Test session",
    }
    local services: { [string]: unknown } = {
        Menu = {
            OpenAsync = function(_self: unknown, spec: MenuOpenSpec): string?
                assert(spec.x == 10 and spec.y == 20)
                assert(spec.items[1].id == "unread" and spec.items[2].id == "archive" and spec.items[3].danger == true)
                return choice
            end,
        },
        Dialog = {
            ConfirmAsync = function(_self: unknown, spec: DialogConfirmSpec): boolean
                confirmations += 1
                assert(spec.destructive and spec.body and string.find(spec.body, "child sessions"))
                return confirmed
            end,
        },
        Server = {
            EncodeUri = function(_self: unknown, id: string): string
                assert(id == session.id)
                return "fixture%2Fsession"
            end,
            RequestAsync = function(_self: unknown, method: HttpMethod, path: string, body: { archived: boolean }?, opts: ServerRequestOptions)
                requests += 1
                assert(method == expectedMethod and path == "/api/session/fixture%2Fsession")
                assert(opts.server == "remote" and opts.directory == "/fixture", "Never mutate the active server by default")
                assert(if method == "PATCH" then body ~= nil and body.archived else body == nil)
                if throws then error("Disconnected") end
                return result
            end,
        },
        Toast = {
            Success = function() successes += 1 end,
            Error = function() errors += 1 end,
        },
        Store = {
            Value = function(_self: unknown, name: string)
                assert(name == "manual-unread")
                return {
                    Get = function() return saved end,
                    Set = function(_store: unknown, value: { [string]: { [string]: boolean } }) saved = value end,
                }
            end,
        },
    }
    local ctx = ({
        GetService = function(_self: unknown, name: string): unknown
            return services[name]
        end,
    } :: unknown) :: WindowContext
    local menu, clearUnread, isUnread = attach(ctx, function() changes += 1 end)
    local event: UiEvent = { kind = "press", x = 10, y = 20 }
    menu(session, event)
    assert(requests == 0 and confirmations == 0, "Dismiss must not mutate")
    choice = "unread"
    menu(session, event)
    assert(isUnread("remote", session.id) and not isUnread("local", session.id), "Scope manual unread by server and session")
    assert(not isUnread("remote", "other") and requests == 0 and changes == 0, "Mark unread must not call the backend")
    local _, clearReloaded, isReloaded = attach(ctx, function() end)
    assert(isReloaded("remote", session.id), "A new attachment must load saved marks")
    clearReloaded("local", session.id)
    assert(isReloaded("remote", session.id), "Opening the same ID on another server must not clear it")
    clearUnread("remote", session.id)
    assert(not isUnread("remote", session.id), "Opening the session clears its manual mark")
    clearUnread("remote", session.id)
    assert(not isUnread("remote", session.id), "Clearing is idempotent")
    choice = "archive"
    menu(session, event)
    assert(requests == 1 and confirmations == 0 and changes == 1 and successes == 1)
    choice = "delete"
    menu(session, event)
    assert(requests == 1 and confirmations == 1, "Cancelled delete must not mutate")
    confirmed = true
    expectedMethod = "DELETE"
    menu(session, event)
    assert(requests == 2 and changes == 2 and successes == 2)
    result = { ok = false, status = 403, text = "" }
    menu(session, event)
    assert(errors == 1 and changes == 2 and successes == 2, "Failure must not claim success or hide a row")
    throws = true
    menu(session, event)
    assert(errors == 2 and changes == 2, "Connection failure must be shown")
end
