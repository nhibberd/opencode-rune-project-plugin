--!strict
local tree = {}

export type Entry = {
    id: string,
    server: string,
    directory: string,
    projectDirectory: string,
    name: string,
    color: string,
    icon: string,
}
export type SessionRow = {
    id: string,
    serverId: string,
    directory: string,
    title: string,
    projectId: string?,
    parentId: string?,
    updated: number?,
    busy: boolean?,
    status: SessionStatus?,
    idle: number?,
    viewed: number?,
}
export type Project = { id: string, directory: string, name: string? }
export type Checkout = { entry: Entry, sessions: { SessionRow } }
export type Group = { directory: string, name: string, checkouts: { Checkout } }

function tree.directory(path: string): string
    return if path == "/" then path else path:gsub("/+$", "")
end

function tree.basename(path: string): string
    return path:match("([^/]+)$") or path
end

function tree.projects(value: unknown): { Project }
    local result: { Project } = {}
    if type(value) ~= "table" then
        return result
    end
    for _, item in value :: { unknown } do
        if type(item) == "table" then
            local raw = item :: { [string]: unknown }
            if type(raw.id) ~= "string" then
                continue
            end
            local directory = raw.canonical or raw.worktree or raw.directory
            if type(directory) == "string" then
                table.insert(result, {
                    id = raw.id,
                    directory = tree.directory(directory),
                    name = if type(raw.name) == "string" then raw.name else nil,
                })
            end
        end
    end
    return result
end

function tree.sortSessions(sessions: { SessionRow })
    table.sort(sessions, function(a, b)
        if (a.updated or 0) == (b.updated or 0) then
            return a.id < b.id
        end
        return (a.updated or 0) > (b.updated or 0)
    end)
end

function tree.marker(session: SessionRow, active: boolean, manualUnread: boolean?): string?
    if session.status == "waiting-permission" or session.status == "waiting-question" then
        return "needs-input"
    end
    if session.busy or session.status == "busy" then
        return "busy"
    end
    if manualUnread or (not active and session.idle and (session.viewed == nil or session.idle > session.viewed)) then
        return "unread"
    end
    return nil
end

function tree.arrange(groups: { Group }, hidden: { [string]: string }, order: { string }): { Group }
    local visible: { [string]: Group } = {}
    local result: { Group } = {}
    for _, group in groups do
        if hidden[group.directory] == nil then
            visible[group.directory] = group
        end
    end
    for _, directory in order do
        local group = visible[directory]
        if group then
            table.insert(result, group)
            visible[directory] = nil
        end
    end
    for _, group in groups do
        if visible[group.directory] then
            table.insert(result, group)
            visible[group.directory] = nil
        end
    end
    return result
end

function tree.move(groups: { Group }, directory: string, offset: number): { string }
    local order: { string } = {}
    local index: number? = nil
    for position, group in groups do
        table.insert(order, group.directory)
        if group.directory == directory then
            index = position
        end
    end
    if index then
        local destination = math.clamp(index + offset, 1, #order)
        table.remove(order, index)
        table.insert(order, destination, directory)
    end
    return order
end

function tree.build(server: string, entries: { Entry }, sessions: { SessionRow }, projects: { Project }): { Group }
    local groups: { Group } = {}
    local byRoot: { [string]: Group? } = {}
    local byDirectory: { [string]: Checkout } = {}
    local function insert(entry: Entry): Checkout
        local root = tree.directory(entry.projectDirectory)
        local existing = byRoot[root]
        local group: Group
        if existing then
            group = existing
        else
            local name = tree.basename(root)
            for _, project in projects do
                if project.directory == root and project.name and project.name ~= "" then
                    name = project.name
                    break
                end
            end
            group = { directory = root, name = name, checkouts = {} }
            table.insert(groups, group)
            byRoot[root] = group
        end
        local checkout: Checkout = { entry = entry, sessions = {} }
        byDirectory[tree.directory(entry.directory)] = checkout
        table.insert(group.checkouts, checkout)
        return checkout
    end
    for _, entry in entries do
        if entry.server == server then
            insert(entry)
        end
    end
    local knownProjects: { [string]: boolean } = {}
    local knownDirectories: { [string]: boolean } = {}
    for _, session in sessions do
        if session.serverId == server and session.parentId == nil then
            if session.projectId then
                knownProjects[session.projectId] = true
            end
            knownDirectories[tree.directory(session.directory)] = true
        end
    end
    for _, project in projects do
        local root = tree.directory(project.directory)
        if root ~= "/" and not byRoot[root] and (knownProjects[project.id] or knownDirectories[root]) then
            insert({
                id = `root:{server}:{root}`,
                server = server,
                directory = root,
                projectDirectory = root,
                name = tree.basename(root),
                color = "#3B82F6",
                icon = "folder",
            })
        end
    end
    local seen: { [string]: boolean } = {}
    for _, session in sessions do
        if session.serverId ~= server or session.parentId ~= nil or seen[session.id] then
            continue
        end
        seen[session.id] = true
        local directory = tree.directory(session.directory)
        local checkout = byDirectory[directory]
        if not checkout then
            continue
        end
        table.insert(checkout.sessions, session)
    end
    table.sort(groups, function(a, b)
        return if a.name == b.name then a.directory < b.directory else a.name:lower() < b.name:lower()
    end)
    for _, group in groups do
        for _, checkout in group.checkouts do
            tree.sortSessions(checkout.sessions)
        end
    end
    return groups
end

function tree.sessionPage(value: unknown, server: string, directory: string): ({ SessionRow }, string?)
    local result: { SessionRow } = {}
    if type(value) ~= "table" then
        return result, nil
    end
    local page = value :: { [string]: unknown }
    if type(page.data) ~= "table" then
        return result, nil
    end
    for _, item in page.data :: { unknown } do
        if type(item) ~= "table" then
            continue
        end
        local raw = item :: { [string]: unknown }
        local location: { [string]: unknown } = if type(raw.location) == "table" then raw.location :: { [string]: unknown } else {}
        if type(raw.id) == "string" and (raw.title == nil or type(raw.title) == "string")
            and type(location.directory) == "string" and tree.directory(location.directory) == tree.directory(directory)
            and raw.parentID == nil
        then
            local time: { [string]: unknown } = if type(raw.time) == "table" then raw.time :: { [string]: unknown } else {}
            if time.archived == nil then
                table.insert(result, {
                    id = raw.id,
                    serverId = server,
                    directory = directory,
                    title = if type(raw.title) == "string" then raw.title else "Session",
                    updated = if type(time.updated) == "number" then time.updated else nil,
                    idle = if type(time.idle) == "number" then time.idle else nil,
                    viewed = if type(time.viewed) == "number" then time.viewed else nil,
                })
            end
        end
    end
    local cursor: { [string]: unknown } = if type(page.cursor) == "table" then page.cursor :: { [string]: unknown } else {}
    return result, if type(cursor.next) == "string" and cursor.next ~= "" then cursor.next else nil
end

return tree
