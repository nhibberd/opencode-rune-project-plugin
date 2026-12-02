--!strict
local tree = require("./tree")

return function()
    local entries: { tree.Entry } = {
        { id = "code", server = "local", directory = "/code", projectDirectory = "/code", name = "code", color = "#14B8A6", icon = "folder" },
        { id = "factory", server = "local", directory = "/factory", projectDirectory = "/code", name = "Factory label", color = "#A855F7", icon = "terminal" },
        { id = "fin", server = "local", directory = "/fin", projectDirectory = "/fin", name = "fin", color = "#3B82F6", icon = "folder" },
        { id = "remote", server = "remote", directory = "/code", projectDirectory = "/code", name = "Remote code", color = "#3B82F6", icon = "folder" },
    }
    local sessions: { tree.SessionRow } = {
        { id = "same-id", serverId = "local", directory = "/factory/", title = "Older", projectId = "code", updated = 1 },
        { id = "new", serverId = "local", directory = "/factory", title = "Newer", projectId = "code", updated = 2 },
        { id = "same-id", serverId = "local", directory = "/factory", title = "Duplicate", projectId = "code" },
        { id = "child", serverId = "local", directory = "/factory", title = "Child", parentId = "new", projectId = "code" },
        { id = "fin-session", serverId = "local", directory = "/fin", title = "Fin", projectId = "fin" },
        { id = "same-id", serverId = "remote", directory = "/code", title = "Remote", projectId = "code" },
        { id = "extra", serverId = "local", directory = "/extra", title = "Unpinned checkout", projectId = "code" },
    }
    local projectPayload: { unknown } = { { id = "code", canonical = "/code" }, { id = "fin", canonical = "/fin" }, false, {} }
    local projects = tree.projects(projectPayload)
    assert(#projects == 2)
    local localGroups = tree.build("local", entries, sessions, projects)
    assert(#localGroups == 2, "Fin must stay separate from code")
    assert(localGroups[1].directory == "/code" and #localGroups[1].checkouts == 2)
    local factory = localGroups[1].checkouts[2]
    assert(factory.entry.name == "Factory label" and factory.entry.icon == "terminal")
    assert(#factory.sessions == 2, "No duplicates, remote sessions, or subagents")
    assert(factory.sessions[1].id == "new" and factory.sessions[2].id == "same-id")
    for _, checkout in localGroups[1].checkouts do
        assert(checkout.entry.directory ~= "/extra", "Session worktrees must not create checkouts")
    end
    assert(localGroups[2].checkouts[1].sessions[1].id == "fin-session")
    local remoteGroups = tree.build("remote", entries, sessions, projects)
    assert(remoteGroups[1].checkouts[1].sessions[1].title == "Remote", "Isolate identical paths and IDs across servers")
    local defaults = tree.build("remote", {}, {
        { id = "worktree", serverId = "remote", directory = "/code/worktrees/branch", title = "Worktree", projectId = "code" },
        { id = "root", serverId = "remote", directory = "/code", title = "Root", projectId = "code" },
    }, projects)
    assert(#defaults == 1, "Do not add unrelated historical catalog projects")
    assert(#defaults[1].checkouts == 1 and defaults[1].checkouts[1].entry.directory == "/code", "Default to the project root only")
    assert(#defaults[1].checkouts[1].sessions == 1 and defaults[1].checkouts[1].sessions[1].id == "root", "Do not move worktree sessions into the root")
    local duplicates = tree.build("remote", {}, {
        { id = "root", serverId = "remote", directory = "/code", title = "Root", projectId = "one" },
    }, {
        { id = "one", directory = "/code" }, { id = "two", directory = "/code/" }, { id = "global", directory = "/" },
    })
    assert(#duplicates == 1 and #duplicates[1].checkouts == 1, "Deduplicate roots and exclude the global pseudo-project")

    local arranged = tree.arrange(localGroups, {}, { "/fin", "/missing", "/fin" })
    assert(#arranged == 2 and arranged[1].directory == "/fin" and arranged[2].directory == "/code", "Honor saved order and ignore stale or duplicate paths")
    assert(localGroups[1].directory == "/code", "Ordering must not change the source list")
    local hidden = { ["/fin"] = "fin" }
    local withoutFin = tree.arrange(localGroups, hidden, { "/fin", "/code" })
    assert(#withoutFin == 1 and withoutFin[1].directory == "/code", "Removed projects stay hidden even when rediscovered or ordered")
    assert(#tree.arrange(localGroups, {}, { "/fin", "/code" }) == 2, "Restoring a project returns it to the list")
    local hiddenByServer = { localServer = { ["/code"] = "code" }, remote = {} }
    assert(#tree.arrange(localGroups, hiddenByServer.localServer, {}) == 1, "Hide the local root")
    assert(#tree.arrange(remoteGroups, hiddenByServer.remote, {}) == 1, "The same root on another server remains visible")
    local moved = tree.move(localGroups, "/fin", -1)
    assert(moved[1] == "/fin" and moved[2] == "/code", "Move a project up")
    moved = tree.move(localGroups, "/code", 1)
    assert(moved[1] == "/fin" and moved[2] == "/code", "Move a project down")
    moved = tree.move(localGroups, "/code", -1)
    assert(moved[1] == "/code" and #moved == 2, "Moving past the top must not lose a project")
    assert(#tree.arrange(localGroups, { ["/code"] = "code", ["/fin"] = "fin" }, {}) == 0, "Support hiding every project")

    local sessionPayload: { unknown } = {
        { id = "one", title = "Valid", location = { directory = "/factory/" }, time = { updated = 12 } },
        { id = "two", title = "Wrong checkout", location = { directory = "/factory/nested" } },
        { id = "three", title = "Child", location = { directory = "/factory" }, parentID = "one" },
        { id = "four", title = "Archived", location = { directory = "/factory" }, time = { archived = 4 } },
        { id = 5, title = "Malformed", location = { directory = "/factory" } },
        { id = "untitled", location = { directory = "/factory" } },
    }
    local fetched, cursor = tree.sessionPage({ data = sessionPayload, cursor = { next = "next-page" } }, "local", "/factory")
    assert(#fetched == 2 and fetched[1].id == "one" and fetched[1].updated == 12 and cursor == "next-page")
    assert(fetched[2].title == "Session", "Keep untitled sessions")
    local invalid = tree.sessionPage(false, "local", "/factory")
    assert(#invalid == 0)

    local marked: tree.SessionRow = { id = "status", serverId = "local", directory = "/factory", title = "Status", idle = 12 }
    assert(tree.marker(marked, false) == "unread", "A completed session with no viewed watermark is unread")
    assert(tree.marker(marked, true) == nil, "The active session is not unread")
    marked.viewed = 12
    assert(tree.marker(marked, false) == nil, "Viewing the latest completion clears unread")
    marked.idle = 13
    assert(tree.marker(marked, false) == "unread", "A later completion becomes unread again")
    marked.busy = true
    assert(tree.marker(marked, false) == "busy", "Busy takes priority over unread")
    marked.status = "waiting-permission"
    assert(tree.marker(marked, false) == "needs-input", "Permissions need input even while busy")
    marked.status = "waiting-question"
    assert(tree.marker(marked, false) == "needs-input", "Questions need input even while busy")
    marked.status = "idle"
    marked.busy = false
    marked.idle = nil
    assert(tree.marker(marked, false) == nil, "An unfinished session is not unread")
    assert(tree.marker(marked, true, true) == "unread", "Manual unread can mark the current session until opened again")
    marked.busy = true
    assert(tree.marker(marked, false, true) == "busy", "Manual unread does not hide busy status")
    marked.status = "waiting-question"
    assert(tree.marker(marked, false, true) == "needs-input", "Manual unread does not hide requests for input")
    local timestamps = tree.sessionPage({ data = {
        { id = "watermarks", location = { directory = "/factory" }, time = { idle = 15, viewed = 14 } },
    } }, "local", "/factory")
    assert(timestamps[1].idle == 15 and timestamps[1].viewed == 14 and tree.marker(timestamps[1], false) == "unread")
end
