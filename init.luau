--!strict
local plugin = require("@opencode/plugin")
local ui = require("@opencode/ui")
local tree = require("@self/tree")
local attachSidebar = require("@self/sidebar")

type Entry = tree.Entry

local COLORS: { DialogSelectOption } = {
    { value = "#22C55E", label = "Green" },
    { value = "#3B82F6", label = "Blue" },
    { value = "#A855F7", label = "Purple" },
    { value = "#F59E0B", label = "Amber" },
    { value = "#EC4899", label = "Pink" },
    { value = "#14B8A6", label = "Teal" },
}
local ICONS: { DialogSelectOption } = {
    { value = "folder", label = "Folder" },
    { value = "terminal", label = "Terminal" },
    { value = "code", label = "Code" },
    { value = "git-branch", label = "Branch" },
    { value = "star", label = "Star" },
    { value = "box", label = "Box" },
}

local function directoryKey(directory: string): string
    return if directory == "/" then directory else directory:gsub("/+$", "")
end

return plugin.defineWindow(function(ctx)
    local Store = ctx:GetService("Store")
    local Composer = ctx:GetService("Composer")
    local Servers = ctx:GetService("Servers")
    local Tabs = ctx:GetService("Tabs")
    local Workspace = ctx:GetService("Workspace")
    local Dialog = ctx:GetService("Dialog")
    local System = ctx:GetService("System")
    local Toast = ctx:GetService("Toast")
    local Theme = ctx:GetService("Theme")
    local seed: { Entry } = require("@self/seed")
    local entries: StoreValue<{ Entry }> = Store:Value("entries", seed)

    local function add(directory: string, server: string, projectDirectory: string?): Entry
        directory = directoryKey(directory)
        local nextEntries = table.clone(entries:Get())
        for _, entry in nextEntries do
            if entry.server == server and directoryKey(entry.directory) == directory then
                return entry
            end
        end
        local entry: Entry = {
            id = System:RandomId(),
            server = server,
            directory = directory,
            projectDirectory = projectDirectory or directory,
            name = directory:match("([^/]+)$") or directory,
            color = COLORS[(#nextEntries % #COLORS) + 1].value,
            icon = "folder",
        }
        table.insert(nextEntries, entry)
        entries:Set(nextEntries)
        return entry
    end

    local function open(entry: Entry)
        if not Tabs:Open({ server = entry.server, directory = entry.directory }) then
            Toast:Error("Checkout server is unavailable", entry.directory)
        end
    end

    local function addCurrent()
        local directory = Composer:Directory()
        if directory == "" then
            Toast:Info("Open a checkout first", "Or use Add folder in the Checkouts section.")
            return
        end
        open(add(directory, Servers:Current() or "local"))
    end

    local function addFolder(projectDirectory: string?)
        local serverKey = Servers:Current() or "local"
        local localServer = false
        for _, server in Servers:List() do
            if server.key == serverKey then
                localServer = server.isLocal
            end
        end
        local directory: string?
        if localServer then
            directory = Workspace:PickDirectoryAsync({ title = "Add independent checkout" })
        else
            directory = Dialog:PromptAsync({
                title = "Add checkout on this server",
                body = "Enter the full directory path on the active server.",
                placeholder = "/path/to/checkout",
            })
        end
        if not directory then
            return
        end
        if directory:sub(1, 1) ~= "/" then
            Toast:Error("Use an absolute directory path")
            return
        end
        open(add(directory, serverKey, projectDirectory))
    end

    local function update(id: string, field: "name" | "color" | "icon", value: string)
        local nextEntries = table.clone(entries:Get())
        for index, entry in nextEntries do
            if entry.id == id then
                local nextEntry = table.clone(entry)
                nextEntry[field] = value
                nextEntries[index] = nextEntry
                entries:Set(nextEntries)
                return
            end
        end
    end

    local function edit(entry: Entry)
        local action = Dialog:SelectAsync({
            title = `Edit {entry.name}`,
            options = {
                { value = "rename", label = "Rename checkout" },
                { value = "color", label = "Change color" },
                { value = "icon", label = "Change icon" },
                { value = "copy", label = "Copy directory" },
                { value = "remove", label = "Remove shortcut" },
            },
        })
        if action == "rename" then
            local name = Dialog:PromptAsync({ title = "Rename checkout", initial = entry.name })
            if name then
                name = name:match("^%s*(.-)%s*$") or ""
                if name == "" then
                    Toast:Error("Checkout name cannot be empty")
                else
                    update(entry.id, "name", name)
                end
            end
        elseif action == "color" then
            local color = Dialog:SelectAsync({ title = "Checkout color", options = COLORS, value = entry.color })
            if color then
                update(entry.id, "color", color)
            end
        elseif action == "icon" then
            local icon = Dialog:SelectAsync({ title = "Checkout icon", options = ICONS, value = entry.icon })
            if icon then
                update(entry.id, "icon", icon)
            end
        elseif action == "copy" then
            System:CopyText(entry.directory)
        elseif action == "remove" then
            local nextEntries: { Entry } = {}
            for _, item in entries:Get() do
                if item.id ~= entry.id then
                    table.insert(nextEntries, item)
                end
            end
            entries:Set(nextEntries)
        end
    end

    ctx:AddCommand({
        id = "add-current",
        title = "Checkouts: Pin current directory",
        run = addCurrent,
    })
    ctx:AddCommand({
        id = "add-folder",
        title = "Checkouts: Add folder",
        run = addFolder,
    })

    local function render(view: View, props: SlotProps): UiNode?
        local activeDirectory = directoryKey(Composer:Directory())
        local activeServer = Servers:Current() or "local"
        local projectDirectory = if props.directory then directoryKey(props.directory) else nil
        local version = `{entries:Version()}:{activeServer}:{activeDirectory}:{projectDirectory}:{Theme:Current().id}`
        return view:Memo("checkouts", version, function()
            local visibleEntries: { Entry } = {}
            for _, entry in entries:Get() do
                if entry.server == activeServer
                    and (projectDirectory == nil or directoryKey(entry.projectDirectory) == projectDirectory)
                then
                    table.insert(visibleEntries, entry)
                end
            end
            local children: { UiNode } = {
                ui.row({ w = "full", align = "center", gap = 8 }, {
                    ui.text("Checkouts", { weight = "semibold", grow = 1 }),
                    ui.button({
                        key = "checkout-add-folder",
                        text = "Add folder",
                        size = "small",
                        variant = "ghost",
                        onPress = view:Handler(function()
                            addFolder(projectDirectory)
                        end),
                    }),
                }),
            }
            for _, entry in visibleEntries do
                local entryKey = `checkout-{entry.id}`
                local rows: { UiNode } = {
                    ui.row({ w = "full", align = "center", gap = 4 }, {
                        ui.row({
                            key = entryKey,
                            role = "button",
                            label = `Open {entry.name}`,
                            help = entry.directory,
                            focusable = true,
                            grow = 1,
                            shrink = true,
                            minW = 0,
                            px = 8,
                            py = 6,
                            gap = 8,
                            radius = 4,
                            align = "center",
                            hover = "surface-hover",
                            selected = activeServer == entry.server and activeDirectory == entry.directory,
                            onPress = view:Handler(function()
                                open(entry)
                            end),
                        }, {
                            ui.icon(entry.icon, { color = ui.hex(entry.color), size = 16 }),
                            ui.text(entry.name, { truncate = true, grow = 1, minW = 0 }),
                        }),
                        ui.button({
                            key = `{entryKey}-edit`,
                            text = "…",
                            label = `Edit {entry.name}`,
                            help = "Rename, color, icon or remove",
                            size = "small",
                            variant = "ghost",
                            onPress = view:Handler(function()
                                edit(entry)
                            end),
                        }),
                    }),
                }
                table.insert(children, ui.col({ w = "full", gap = 2 }, rows))
            end
            if #visibleEntries == 0 then
                table.insert(children, ui.text(
                    "Add a folder to keep each checkout separate.",
                    { color = "text-weak", wrap = true }
                ))
            end
            return ui.col({ key = "checkout-entries", w = "full", gap = 6, px = 8, py = 8 }, children)
        end)
    end

    ctx:AddSlot({ id = "home", at = "home.main", order = 10, render = render })
    attachSidebar(ctx, entries, open)
end)
