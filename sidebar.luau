--!strict
local ui = require("@opencode/ui")
local tree = require("./tree")
local attachSessionMenu = require("./session-menu")

return function(ctx: WindowContext, entries: StoreValue<{ tree.Entry }>, open: (tree.Entry) -> ())
    local Store = ctx:GetService("Store")
    local Servers = ctx:GetService("Servers")
    local Server = ctx:GetService("Server")
    local Sessions = ctx:GetService("Sessions")
    local Composer = ctx:GetService("Composer")
    local Tabs = ctx:GetService("Tabs")
    local Toast = ctx:GetService("Toast")
    local Dialog = ctx:GetService("Dialog")
    local expanded: StoreValue<{ [string]: boolean }> = Store:Value("expanded", {})
    local pages: StoreValue<{ [string]: number }> = Store:Memory("session-pages", {})
    local refresh = Store:Memory("sidebar-refresh", 0)
    local hidden: StoreValue<{ [string]: { [string]: string } }> = Store:Value("hidden-projects", {})
    local order: StoreValue<{ [string]: { string } }> = Store:Value("project-order", {})
    local sessionMenu, clearUnread, isUnread = attachSessionMenu(ctx, function()
        refresh:Set(refresh:Get() + 1)
    end)
    Sessions.RoutedChanged:Connect(function(session)
        if session then
            clearUnread(session.serverId, session.id)
        end
    end)

    ctx:AddCommand({
        id = "restore-project",
        title = "Checkouts: Restore hidden project",
        run = function()
            local choices: { { server: string, directory: string, name: string } } = {}
            for server, projects in hidden:Get() do
                for directory, name in projects do
                    table.insert(choices, { server = server, directory = directory, name = name })
                end
            end
            table.sort(choices, function(a, b)
                if a.server ~= b.server then
                    return a.server < b.server
                end
                return if a.name == b.name then a.directory < b.directory else a.name < b.name
            end)
            if #choices == 0 then
                Toast:Info("No hidden projects")
                return
            end
            local options: { DialogSelectOption } = {}
            for index, choice in choices do
                table.insert(options, {
                    value = tostring(index),
                    label = choice.name,
                    description = `{choice.server} · {choice.directory}`,
                })
            end
            local selected = Dialog:SelectAsync({ title = "Restore hidden project", options = options })
            if selected then
                local choice = choices[tonumber(selected) :: number]
                local nextHidden = table.clone(hidden:Get())
                local serverHidden = table.clone(nextHidden[choice.server] or {})
                serverHidden[choice.directory] = nil
                nextHidden[choice.server] = serverHidden
                hidden:Set(nextHidden)
            end
        end,
    })

    local function projectMenu(server: string, group: tree.Group, groups: { tree.Group }, index: number)
        local options: { DialogSelectOption } = {}
        if index > 1 then
            table.insert(options, { value = "up", label = "Move up" })
        end
        if index < #groups then
            table.insert(options, { value = "down", label = "Move down" })
        end
        table.insert(options, {
            value = "remove",
            label = "Remove from explorer",
            description = "Only hides this entry. Folders, sessions, and the backend project stay unchanged.",
        })
        local action = Dialog:SelectAsync({
            title = group.name,
            body = group.directory,
            options = options,
        })
        if action == "remove" then
            local nextHidden = table.clone(hidden:Get())
            local serverHidden = table.clone(nextHidden[server] or {})
            serverHidden[group.directory] = group.name
            nextHidden[server] = serverHidden
            hidden:Set(nextHidden)
        elseif action == "up" or action == "down" then
            local nextOrder = table.clone(order:Get())
            nextOrder[server] = tree.move(groups, group.directory, if action == "up" then -1 else 1)
            order:Set(nextOrder)
        end
    end

    Server:OnEvent("session.", { server = "*" }):Connect(function(event)
        if event.type == "session.viewed" or event.type == "session.execution.succeeded"
            or event.type == "session.execution.failed" or event.type == "session.execution.interrupted"
            or event.type == "session.archived" or event.type == "session.unarchived"
            or event.type == "session.deleted" or event.type == "session.created"
            or event.type == "session.execution.started" or event.type == "session.renamed"
        then
            refresh:Set(refresh:Get() + 1)
        end
    end)

    local function toggle(key: string, current: boolean)
        local nextExpanded = table.clone(expanded:Get())
        nextExpanded[key] = not current
        expanded:Set(nextExpanded)
    end

    local function isExpanded(key: string, default: boolean): boolean
        local saved = expanded:Get()[key]
        return if saved == nil then default else saved
    end

    local function render(view: View, _props: SlotProps): UiNode?
        local currentServer = Servers:Current() or "local"
        local currentDirectory = tree.directory(Composer:Directory())
        local routed = Sessions:Routed()
        local known: { tree.SessionRow } = {}
        for _, session in Sessions:List({ server = "*" }) do
            table.insert(known, {
                id = session.id,
                serverId = session.serverId,
                directory = session.directory,
                title = session.title,
                projectId = session.projectId,
                parentId = session.parentId,
                updated = session.updated,
                busy = session.busy,
                status = session.status,
            })
        end
        local children: { UiNode } = {
            ui.row({ w = "full", align = "center", gap = 4 }, {
                ui.text("Session explorer", { grow = 1, weight = "semibold" }),
                ui.button({
                    key = "explorer-refresh",
                    text = "↻",
                    label = "Refresh session explorer",
                    size = "small",
                    variant = "ghost",
                    onPress = view:Handler(function()
                        refresh:Set(refresh:Get() + 1)
                        pages:Set({})
                    end),
                }),
            }),
        }

        local function disclosure(key: string, name: string, depth: number, shown: boolean, glyph: string, color: Color?, help: string?, active: boolean): UiNode
            local textColor: Color = if active then "text-strong" else "text-weak"
            return ui.row({
                key = key,
                role = "button",
                label = `{if shown then "Collapse" else "Expand"} {name}`,
                help = help,
                focusable = true,
                w = "full",
                minW = 0,
                pl = depth * 12 + 8,
                pr = 8,
                py = 6,
                gap = 6,
                radius = 6,
                align = "center",
                hover = "surface-hover",
                onPress = view:Handler(function()
                    toggle(key, shown)
                end),
            }, {
                ui.icon(if shown then "chevron-down" else "chevron-right", { size = 12, color = textColor }),
                ui.icon(glyph, { size = 14, color = color or textColor }),
                ui.text(name, { truncate = true, grow = 1, minW = 0, color = textColor }),
            })
        end

        local function newSessionButton(entry: tree.Entry, checkoutKey: string): UiNode
            return ui.button({
                key = `{checkoutKey}:new`,
                text = "+",
                label = `New session in {entry.name}`,
                help = entry.directory,
                variant = "ghost",
                size = "small",
                revealOnHover = true,
                onPress = view:Handler(function()
                    open(entry)
                end),
            })
        end

        for _, server in Servers:List() do
            local serverKey = `explorer-server:{server.key}`
            local serverExpanded = isExpanded(serverKey, true)
            table.insert(children, disclosure(serverKey, server.name, 0, serverExpanded, "server", nil, server.label, server.key == currentServer))
            if not serverExpanded then
                continue
            end
            local catalog = Server:Resource("/api/project", `{refresh:Get()}:{server.state}`, false, { server = server.key })
            local groups = tree.arrange(
                tree.build(server.key, entries:Get(), known, tree.projects(catalog.json)),
                hidden:Get()[server.key] or {},
                order:Get()[server.key] or {}
            )
            if catalog.status == "error" then
                table.insert(children, ui.text("Projects unavailable · Refresh to retry", { color = "text-weak", wrap = true }))
            elseif #groups == 0 then
                table.insert(children, ui.text(if catalog.status == "loading" then "Loading projects…" else "No visible projects · use Restore hidden project or add a checkout", {
                    color = "text-weak", wrap = true,
                }))
            end
            for index, group in groups do
                local activeProject = false
                for _, checkout in group.checkouts do
                    if server.key == currentServer and tree.directory(checkout.entry.directory) == currentDirectory then
                        activeProject = true
                    end
                end
                local projectKey = `explorer-project:{server.key}:{group.directory}`
                local projectExpanded = isExpanded(projectKey, activeProject)
                local single = #group.checkouts == 1
                local projectRow = {
                    ui.col({ grow = 1, shrink = true, minW = 0 }, {
                        disclosure(projectKey, group.name, 1, projectExpanded, "box", ui.hex(group.checkouts[1].entry.color), group.directory, activeProject),
                    }),
                }
                if single then
                    local entry = group.checkouts[1].entry
                    table.insert(projectRow, newSessionButton(entry, `explorer-checkout:{server.key}:{entry.directory}`))
                end
                table.insert(projectRow, ui.button({
                    key = `{projectKey}:menu`,
                    text = "…",
                    label = `Project options for {group.name}`,
                    help = group.directory,
                    size = "small",
                    variant = "ghost",
                    revealOnHover = true,
                    onPress = view:Handler(function()
                        projectMenu(server.key, group, groups, index)
                    end),
                }))
                table.insert(children, ui.row({ w = "full", gap = 2, hoverGroup = true }, projectRow))
                if not projectExpanded then
                    continue
                end
                for _, checkout in group.checkouts do
                    local entry = checkout.entry
                    local checkoutKey = `explorer-checkout:{server.key}:{entry.directory}`
                    local checkoutExpanded = single or isExpanded(checkoutKey, server.key == currentServer and tree.directory(entry.directory) == currentDirectory)
                    if not single then
                        table.insert(children, ui.row({ w = "full", gap = 2, hoverGroup = true }, {
                            ui.col({ grow = 1, shrink = true, minW = 0 }, {
                                disclosure(checkoutKey, entry.name, 2, checkoutExpanded, entry.icon, ui.hex(entry.color), entry.directory, server.key == currentServer and tree.directory(entry.directory) == currentDirectory),
                            }),
                            newSessionButton(entry, checkoutKey),
                        }))
                    end
                    if not checkoutExpanded then
                        continue
                    end
                    local rows: { tree.SessionRow } = {}
                    local knownById: { [string]: tree.SessionRow } = {}
                    for _, session in checkout.sessions do
                        knownById[session.id] = session
                    end
                    local seen: { [string]: tree.SessionRow } = {}
                    local cursor: string? = nil
                    local pending = false
                    local failed = false
                    for page = 1, pages:Get()[checkoutKey] or 1 do
                        local path = `/api/session?directory={Server:EncodeUri(entry.directory)}&parentID=null&archived=false&limit=50`
                        if cursor then
                            path ..= `&cursor={Server:EncodeUri(cursor)}`
                        end
                        local resource = Server:Resource(path, refresh:Get(), false, { server = server.key })
                        pending = resource.status == "loading"
                        failed = resource.status == "error"
                        local fetched
                        fetched, cursor = tree.sessionPage(resource.json, server.key, entry.directory)
                        for _, session in fetched do
                            local knownSession = knownById[session.id]
                            -- shortcut: Rune cannot hydrate unknown session metadata; remove this filter when its open API supports it.
                            if knownSession and not seen[session.id] then
                                session.busy = knownSession.busy
                                session.status = knownSession.status
                                table.insert(rows, session)
                                seen[session.id] = session
                            end
                        end
                        if pending or failed or cursor == nil then
                            break
                        end
                    end
                    tree.sortSessions(rows)
                    for _, session in rows do
                        local key = `explorer-session:{server.key}:{session.id}`
                        local active = routed ~= nil and routed.serverId == server.key and routed.id == session.id
                        local textColor: Color = if active then "text-strong" else "text-weak"
                        local marker = tree.marker(session, active, isUnread(server.key, session.id))
                        local label = if marker == "needs-input" then "Needs input" elseif marker == "unread" then "Unread" else nil
                        local content = {
                            ui.icon(if marker == "busy" then "loader" else "message-square", { size = 12, color = textColor }),
                            ui.text(session.title, { key = `{key}:title`, truncate = true, grow = 1, minW = 0, color = textColor }),
                        }
                        local indicators: { UiNode } = {}
                        if label then
                            table.insert(indicators, ui.col({
                                key = `{key}:{marker}`,
                                w = 6, h = 6, minW = 6, minH = 6, radius = 3,
                                fill = if marker == "needs-input" then "status-warning" else "text-strong",
                                label = label, help = label,
                            }, {}))
                        end
                        table.insert(content, ui.col({
                            key = `{key}:status`,
                            w = 20, minW = 20, maxW = 20, shrink = false, align = "end",
                        }, indicators))
                        table.insert(children, ui.row({
                            key = key,
                            role = "button",
                            label = if label then `{session.title} · {label}` else session.title,
                            help = entry.directory,
                            focusable = true,
                            w = "full",
                            minW = 0,
                            pl = if single then 36 else 48,
                            pr = 12,
                            py = 6,
                            gap = 6,
                            radius = 6,
                            align = "center",
                            hover = "surface-hover",
                            selected = active,
                            onContextMenu = view:Handler(function(event)
                                sessionMenu(session, event)
                            end),
                            onPress = view:Handler(function()
                                if not Tabs:Open({ server = server.key, sessionId = session.id }) then
                                    Toast:Error("Session server is unavailable", entry.directory)
                                else
                                    clearUnread(server.key, session.id)
                                end
                            end),
                        }, content))
                    end
                    if pending or failed or #rows == 0 then
                        table.insert(children, ui.text(
                            if failed then "Sessions unavailable · Refresh to retry" elseif pending then "Loading sessions…" elseif #rows == 0 then "No sessions · use + to start one" else "",
                            { color = "text-weak", wrap = true, pl = if single then 36 else 48 }
                        ))
                    end
                    if cursor and not pending and not failed then
                        table.insert(children, ui.button({
                            key = `{checkoutKey}:more`,
                            text = "Load older sessions",
                            size = "small",
                            variant = "ghost",
                            onPress = view:Handler(function()
                                local nextPages = table.clone(pages:Get())
                                nextPages[checkoutKey] = (nextPages[checkoutKey] or 1) + 1
                                pages:Set(nextPages)
                            end),
                        }))
                    end
                end
            end
        end
        return ui.col({ key = "checkout-session-explorer", w = "full", maxH = 420, scrollY = true, gap = 2 }, children)
    end

    ctx:AddSlot({ id = "explorer", at = "sidebar.section", order = 10, render = render })
end
