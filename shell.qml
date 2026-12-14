//@ pragma IconTheme Papirus-Dark
// LUNA — Launchpad of Umbriel NoctAlia
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtCore
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    // ---------------------------------------------------------------- appearance
    // 0 = transparent, 1 = solid. Animation duration is in milliseconds.
    readonly property real backgroundOpacity: 0.88
    readonly property int animationMs: 150
    readonly property string mono: 'JetBrainsMono Nerd Font'

    // Fallbacks for when Umbriel is not available (six-digit hex = opaque RGB).
    readonly property color fallbackBackground: '#1a1b26'
    readonly property color fallbackInk: '#c0caf5'
    readonly property color fallbackMuted: '#a9b1d6'
    readonly property color fallbackAccent: '#7aa2f7'
    readonly property color fallbackDivider: '#414868'

    // Live palette from `umbriel subscribe theme` (RRGGBBAA) with independent
    // fallbacks, so a partial event cannot make the UI unreadable.
    property var palette: ({})
    readonly property color background: umbrielColor(palette.background, fallbackBackground)
    readonly property color ink: umbrielColor(palette.text_primary, fallbackInk)
    readonly property color muted: blend(background, umbrielColor(palette.text_muted, fallbackMuted), 0.78)
    readonly property color accent: umbrielColor(palette.accent_primary, fallbackAccent)
    readonly property color divider: umbrielColor(palette.border ? palette.border.unfocused : '', fallbackDivider)
    readonly property color selection: blend(background, accent, 0.24)
    readonly property color surface: Qt.rgba(background.r, background.g, background.b, backgroundOpacity)

    function umbrielColor(hex, fallback) {
        const value = String(hex || '').replace('#', '')
        if (!/^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(value)) return fallback
        return Qt.rgba(parseInt(value.slice(0, 2), 16) / 255,
                        parseInt(value.slice(2, 4), 16) / 255,
                        parseInt(value.slice(4, 6), 16) / 255,
                        value.length === 8 ? parseInt(value.slice(6, 8), 16) / 255 : 1)
    }
    function blend(from, to, amount) {
        return Qt.rgba(from.r + (to.r - from.r) * amount,
                        from.g + (to.g - from.g) * amount,
                        from.b + (to.b - from.b) * amount, 1)
    }
    function applyTheme(line) {
        try {
            const event = JSON.parse(line)
            if (event.event === 'theme' && event.data) root.palette = event.data
        } catch (_) {
            // Ignore non-JSON diagnostics on the subscription stream.
        }
    }
    Process {
        id: themeStream
        command: ['umbriel', 'subscribe', 'theme']
        running: true
        stdout: SplitParser { onRead: line => root.applyTheme(line) }
        onRunningChanged: if (!running) themeRetry.restart()
    }
    Timer { id: themeRetry; interval: 1500; onTriggered: themeStream.running = true }

    // ------------------------------------------------------------------- catalog
    readonly property var labels: ({AudioVideo:'影音', Audio:'影音', Video:'影音', Development:'开发',
        Education:'教育', Game:'游戏', Graphics:'图形', Network:'网络', Office:'办公', Science:'科学',
        Settings:'设置', System:'系统', Utility:'实用工具'})
    readonly property string catalogScript: localPath('lib/catalog.py')
    readonly property string desktopScript: localPath('lib/desktop.py')
    property var catalog: []
    property string lastSnapshot: ''

    function localPath(relative) {
        return decodeURIComponent(Qt.resolvedUrl(relative).toString().replace(/^file:\/\//, ''))
    }

    // Refresh when desktop files change, when opened, and every 2.5 s while visible
    // so an entry whose executable disappeared is removed as well.
    Process {
        id: scan
        command: ['/usr/bin/python3', root.catalogScript]
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() && text !== root.lastSnapshot) {
                const apps = JSON.parse(text)
                if (menu.visible && !apps.some(a => a.id === menu.appId)) menu.close()
                root.lastSnapshot = text
                root.catalog = apps
            }
        }
    }
    Timer { id: refreshCatalog; interval: 160; onTriggered: scan.running = true }
    Connections { target: DesktopEntries; function onApplicationsChanged() { refreshCatalog.restart() } }
    Timer { running: root.opened; repeat: true; interval: 2500; onTriggered: scan.running = true }
    Component.onCompleted: scan.running = true

    readonly property var entries: catalog.map(a => {
        const groups = a.categories.map(k => labels[k]).filter(Boolean)
        return {
            app: a,
            groups: groups.length ? groups : ['其他'],
            nameKey: a.name.toLowerCase(),
            idKey: a.id.toLowerCase(),
            terms: [a.genericName, ...a.keywords].join(' ').toLowerCase()
        }
    }).sort((a, b) => a.app.name.localeCompare(b.app.name))

    readonly property var groups: {
        const found = new Set()
        for (const entry of entries) for (const group of entry.groups) found.add(group)
        return ['全部', '已固定'].concat(Array.from(found).sort(), root.removed.length ? ['已移除'] : [])
    }

    // --------------------------------------------------------------------- state
    property bool opened: false
    property string group: '全部'
    property string query: ''
    Settings {
        id: prefs
        location: StandardPaths.writableLocation(StandardPaths.GenericStateLocation) + '/umbriel-launchpad.ini'
        property string pinnedIds: '[]'
        property string removedIds: '[]'
    }
    readonly property var pinned: JSON.parse(prefs.pinnedIds)
    readonly property var removed: JSON.parse(prefs.removedIds)
    readonly property var categoryEntries: entries.filter(e => {
        const id = e.app.id
        if (removed.includes(id) !== (group === '已移除')) return false
        return group === '全部' || group === '已移除' || (group === '已固定' ? pinned.includes(id) : e.groups.includes(group))
    })
    property var results: []
    property var positions: new Map()

    // ----------------------------------------------------------- search & ordering
    // Case-insensitive substring match ranks highest; otherwise characters must
    // appear in order (fuzzy subsequence), preferring shorter spans.
    function score(field, token) {
        const at = field.indexOf(token)
        if (at === 0) return field.length === token.length ? 120 : 100
        if (at > 0) return 85 - Math.min(at, 20)
        let first = -1, last = -1
        for (const ch of token) {
            last = field.indexOf(ch, last + 1)
            if (last < 0) return -1
            if (first < 0) first = last
        }
        return 50 - Math.min(40, last - first + 1 - token.length)
    }
    function refreshResults() {
        const tokens = query.toLowerCase().trim().split(/\s+/).filter(Boolean)
        let ordered = categoryEntries
        if (tokens.length) {
            const ranked = []
            for (const entry of ordered) {
                let total = 0
                for (const token of tokens) {
                    const best = Math.max(score(entry.nameKey, token), score(entry.idKey, token) - 6, score(entry.terms, token) - 9)
                    if (best < 0) { total = -1; break }
                    total += best
                }
                if (total >= 0) ranked.push({entry, total})
            }
            ranked.sort((a, b) => b.total - a.total)
            ordered = ranked.map(hit => hit.entry)
        }
        const slots = new Map()
        ordered.forEach((entry, i) => slots.set(entry.app.id, i))
        positions = slots
        results = ordered
        grid.currentIndex = ordered.length ? 0 : -1
        grid.positionViewAtBeginning()
    }
    onCategoryEntriesChanged: Qt.callLater(refreshResults)
    Timer { id: debounce; interval: 45; onTriggered: root.commitSearch() }
    function commitSearch() {
        debounce.stop()
        if (query === search.text) return
        query = search.text
        refreshResults()
    }

    // -------------------------------------------------------------- window actions
    onOpenedChanged: if (opened) scan.running = true; else menu.close()
    onGroupsChanged: if (!groups.includes(group)) group = '全部'
    function selectGroup(index) {
        group = groups[index]
        categories.positionViewAtIndex(index, ListView.Contain)
    }
    function stepGroup(delta) {
        selectGroup((groups.indexOf(group) + delta + groups.length) % groups.length)
    }
    function toggle() {
        if (!opened) {
            group = '全部'
            search.text = ''
            grid.positionViewAtBeginning()
            grid.currentIndex = 0
        }
        opened = !opened
        if (opened) search.forceActiveFocus()
    }
    function launch(index) {
        if (index < 0 || index >= results.length) return
        const id = results[index].app.id
        // GIO/DesktopAppInfo handles terminal entries and Exec field codes.
        Quickshell.execDetached(['/usr/bin/python3', root.desktopScript, 'launch', id])
        opened = false
    }
    IpcHandler { target: 'launcher'; function toggle(): void { root.toggle() } }

    // ---------------------------------------------------------------------- UI
    component MonoText: Text {
        color: root.ink
        font.family: root.mono
        font.pixelSize: 16
        textFormat: Text.PlainText
    }

    PanelWindow {
        id: panel
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: 'umbriel-launchpad'
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        color: 'transparent'
        visible: root.opened || surface.opacity > 0

        Rectangle {
            id: surface
            Shortcut { sequence: 'PgUp'; enabled: root.opened && !menu.visible; onActivated: root.stepGroup(-1) }
            Shortcut { sequence: 'PgDown'; enabled: root.opened && !menu.visible; onActivated: root.stepGroup(1) }
            anchors.fill: parent
            color: root.surface
            opacity: root.opened ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: root.animationMs; easing.type: Easing.OutCubic } }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Math.max(20, parent.width * 0.035)
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    MonoText { text: 'APPS / 启动器'; color: root.accent; font.bold: true }
                    Item { Layout.fillWidth: true }
                    MonoText {
                        text: '[ ESC 关闭 ]'
                        MouseArea { anchors.fill: parent; onClicked: root.opened = false }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: root.accent }

                RowLayout {
                    MonoText { text: '❯'; color: root.accent }
                    TextInput {
                        id: search
                        Layout.fillWidth: true
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 18
                        clip: true
                        onTextChanged: if (!text) root.commitSearch(); else debounce.restart()
                        MonoText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !search.text && !search.preeditText
                            text: ' 搜索应用…'
                            color: root.muted
                        }
                        Keys.onEscapePressed: root.opened = false
                        Keys.onReturnPressed: { root.commitSearch(); root.launch(grid.currentIndex) }
                        Keys.onDownPressed: { root.commitSearch(); grid.forceActiveFocus() }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Flickable {
                        id: grid
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: divider.left; rightMargin: 18 }
                        clip: true
                        readonly property int columns: Math.max(1, Math.floor(width / 150))
                        readonly property real cellWidth: width / columns
                        readonly property int cellHeight: 98
                        property int currentIndex: -1
                        contentHeight: Math.ceil(root.results.length / columns) * cellHeight
                        flickableDirection: Flickable.VerticalFlick
                        boundsBehavior: Flickable.StopAtBounds

                        function positionViewAtBeginning() { cancelFlick(); contentY = 0 }
                        function navigate(delta) {
                            if (!root.results.length) return
                            currentIndex = Math.max(0, Math.min(root.results.length - 1, currentIndex + delta))
                            const top = Math.floor(currentIndex / columns) * cellHeight
                            contentY = Math.max(0, Math.max(top + cellHeight - height, Math.min(top, contentY)))
                        }
                        Keys.onLeftPressed: navigate(-1)
                        Keys.onRightPressed: navigate(1)
                        Keys.onUpPressed: navigate(-columns)
                        Keys.onDownPressed: navigate(columns)
                        Keys.onEscapePressed: root.opened = false
                        Keys.onReturnPressed: root.launch(currentIndex)

                        // Keep one stable tile per application. Search only changes
                        // slots/opacity; icons are created lazily near the viewport.
                        Repeater {
                            model: root.entries
                            delegate: Item {
                                id: tile
                                required property var modelData
                                readonly property var application: modelData.app
                                readonly property int slot: root.positions.get(application.id) ?? -1
                                // A retiring tile fades where it was; it never borrows another app's icon.
                                property int lastSlot: 0
                                onSlotChanged: if (slot >= 0) lastSlot = slot
                                readonly property int row: Math.floor(lastSlot / grid.columns)
                                readonly property bool nearViewport: row * grid.cellHeight >= grid.contentY - 2 * grid.cellHeight && row * grid.cellHeight < grid.contentY + grid.height + grid.cellHeight
                                x: (lastSlot % grid.columns) * grid.cellWidth
                                y: row * grid.cellHeight
                                width: grid.cellWidth - 4
                                height: grid.cellHeight - 4
                                opacity: slot >= 0 ? 1 : 0
                                visible: nearViewport && opacity > 0
                                enabled: slot >= 0
                                Behavior on opacity { enabled: root.opened && tile.nearViewport; NumberAnimation { duration: root.animationMs } }
                                Behavior on x { enabled: root.opened && tile.visible; NumberAnimation { duration: root.animationMs; easing.type: Easing.OutCubic } }
                                Behavior on y { enabled: root.opened && tile.visible; NumberAnimation { duration: root.animationMs; easing.type: Easing.OutCubic } }

                                Loader {
                                    anchors.fill: parent
                                    active: false
                                    readonly property bool needed: tile.slot >= 0 && tile.nearViewport
                                    onNeededChanged: if (needed) active = true
                                    Component.onCompleted: if (needed) active = true
                                    sourceComponent: Rectangle {
                                        readonly property bool marked: mouse.containsMouse || ((grid.activeFocus || root.query.length > 0) && grid.currentIndex === tile.slot)
                                        color: marked ? root.selection : 'transparent'
                                        border.width: marked ? 1 : 0
                                        border.color: root.accent

                                        Image {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: 7
                                            width: 44
                                            height: 44
                                            sourceSize: Qt.size(52, 52)
                                            asynchronous: true
                                            fillMode: Image.PreserveAspectFit
                                            readonly property string iconName: application.icon.replace(/\.(png|svg|xpm)$/i, '')
                                            source: application.icon.startsWith('/')
                                                ? 'file://' + application.icon
                                                : Quickshell.iconPath(iconName, true) || 'file:///usr/share/icons/Adwaita/symbolic/mimetypes/application-x-executable-symbolic.svg'
                                        }
                                        MonoText {
                                            x: 4; y: 55
                                            width: parent.width - 8
                                            font.pixelSize: 14
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            text: application.name
                                        }
                                        MouseArea {
                                            id: mouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            onClicked: event => {
                                                if (event.button === Qt.RightButton) {
                                                    const pos = mapToItem(surface, event.x, event.y)
                                                    menu.show(application, pos)
                                                } else root.launch(tile.slot)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        MonoText { anchors.centerIn: parent; visible: !root.results.length; text: '无匹配应用' }
                    }

                    Rectangle {
                        id: divider
                        width: 1
                        color: root.divider
                        anchors { top: parent.top; bottom: parent.bottom; right: sidebar.left; rightMargin: 18 }
                    }

                    ColumnLayout {
                        id: sidebar
                        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                        width: Math.min(170, parent.width * 0.21)
                        MonoText { text: '分类 / FILTER'; color: root.accent }
                        ListView {
                            id: categories
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: root.groups
                            delegate: MonoText {
                                required property string modelData
                                required property int index
                                width: ListView.view.width
                                height: 36
                                verticalAlignment: Text.AlignVCenter
                                text: (root.group === modelData ? '[×] ' : '[ ] ') + modelData
                                color: root.group === modelData ? root.accent : root.ink
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: { root.selectGroup(index); search.forceActiveFocus() }
                                }
                            }
                        }
                        MonoText { text: 'PgUp/PgDn 切换分类'; font.pixelSize: 11; color: root.muted }
                        MonoText { text: root.results.length + ' 项'; color: root.accent }
                    }
                }
            }

            Controls.Popup {
                id: menu
                parent: surface
                width: 244
                padding: 8
                modal: true
                dim: false
                focus: true
                property var entry: null
                readonly property string appId: entry ? entry.id : ''
                readonly property bool removed: root.removed.includes(appId)
                readonly property bool pinned: root.pinned.includes(appId)

                function show(app, pos) {
                    entry = app
                    x = Math.max(0, Math.min(pos.x, surface.width - width))
                    y = Math.max(0, Math.min(pos.y, surface.height - implicitHeight))
                    open()
                }
                function act(action) {
                    const id = appId
                    close()
                    if (action === 'pin') {
                        prefs.pinnedIds = JSON.stringify(pinned ? root.pinned.filter(p => p !== id) : [...root.pinned, id])
                    } else if (action === 'remove') {
                        prefs.removedIds = JSON.stringify(removed ? root.removed.filter(p => p !== id) : [...root.removed, id])
                        if (root.group === '已移除' && !root.removed.length) root.group = '全部'
                    } else {
                        Quickshell.execDetached(['/usr/bin/python3', root.desktopScript, action, id])
                        root.opened = false
                    }
                }

                background: Rectangle { color: root.background; border.color: root.accent; border.width: 1 }
                contentItem: Column {
                    MonoText {
                        width: parent.width; height: 34; leftPadding: 6
                        color: root.accent
                        elide: Text.ElideRight
                        text: menu.entry ? menu.entry.name : ''
                    }
                    Repeater {
                        model: [
                            {key: 'pin', label: menu.pinned ? '取消固定' : '固定到「已固定」'},
                            {key: 'location', label: '打开文件位置'},
                            {key: 'edit', label: '编辑启动配置…'},
                            {key: 'remove', label: menu.removed ? '恢复到启动器' : '从启动器移除'}
                        ]
                        Controls.ItemDelegate {
                            required property var modelData
                            width: parent.width
                            height: 34
                            visible: !(menu.removed && modelData.key === 'pin')
                            contentItem: MonoText { text: modelData.label }
                            background: Rectangle { color: parent.hovered || parent.activeFocus ? root.selection : 'transparent' }
                            onClicked: menu.act(modelData.key)
                        }
                    }
                }
            }
        }
    }
}
