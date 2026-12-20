import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    readonly property string ctl: "@zapretCtl@"
    readonly property string pkexec: "/run/wrappers/bin/pkexec"
    readonly property string happBin: "/run/current-system/sw/bin/happ"
    readonly property string terminal: "kitty"

    property var st: ({})
    property var th: (st.theme && st.theme.colors) ? st.theme.colors : ({})
    property string busyText: ""
    property string errorText: ""
    property string infoText: ""
    property int mainTab: 0
    property int tab: 0
    property int vpnTab: 0
    property string vpnLogTarget: "sb"

    property string conflictPrompt: "" // "", "zapret", "sb", "happ"
    property var pendingNode: null
    property var actQueue: []
    property bool clearInputOnUserOk: false

    property string extIp: "—"
    property string extIpNote: "по запросу"
    property double prevRx: -1
    property double prevTx: -1
    property double prevTs: 0
    property double rxRate: 0
    property double txRate: 0

    // pending Zapret choices (applied with "Применить")
    property string selStrategy: ""
    property string selGame: "off"
    property string selWs: "ws-disorder"
    property bool selIpv6: false

    function c(name, fallback) { return th[name] || fallback }
    readonly property color cBase: c("base", "#11111b")
    readonly property color cMantle: c("mantle", "#181825")
    readonly property color cSurface0: c("surface0", "#313244")
    readonly property color cSurface1: c("surface1", "#45475a")
    readonly property color cSurface2: c("surface2", "#585b70")
    readonly property color cText: c("text", "#cdd6f4")
    readonly property color cSub: c("subtext0", "#a6adc8")
    readonly property color cAccent: c("blue", "#89b4fa")
    readonly property color cWarn: c("peach", "#fab387")
    readonly property string font: (st.theme && st.theme.fontFamily) ? st.theme.fontFamily : "Adwaita Mono"
    readonly property int radius: (st.theme && st.theme.borderRadius) ? st.theme.borderRadius : 12

    readonly property bool active: st.active === "active"
    readonly property bool happActive: st.happd === true || st.happdState === "active"
    readonly property bool sbActive: st.sbActive === true || st.sbState === "active"
    readonly property var sbRunning: st.sbRunning || ({})
    readonly property bool sbTunUp: sbActive && sbRunning.mode === "tun"
    readonly property var tunList: st.tun || []
    readonly property bool hasTun: tunList.length > 0
    readonly property bool tun0Up: tunList.indexOf("tun0") !== -1
    readonly property bool tun1Up: tunList.indexOf("tun1") !== -1
    readonly property bool anyTunActive: happActive || sbTunUp || hasTun
    readonly property string tunIface: (st.tunStats && st.tunStats.iface) ? st.tunStats.iface
                                     : (sbActive && tun1Up ? "tun1" : (tun0Up ? "tun0" : (hasTun ? tunList[0] : "")))
    readonly property double rxBytes: (st.tunStats && st.tunStats.rx) ? st.tunStats.rx : 0
    readonly property double txBytes: (st.tunStats && st.tunStats.tx) ? st.tunStats.tx : 0

    readonly property var vpn: st.vpn || ({ mode: "tun", ruDirect: true, selectedId: "", nodes: [], subs: [] })
    readonly property var vpnNodes: vpn.nodes || []
    readonly property var vpnSubs: vpn.subs || []
    readonly property string vpnMode: vpn.mode || "tun"
    readonly property bool vpnRuDirect: vpn.ruDirect !== false
    readonly property string selectedNodeId: vpn.selectedId || ""
    readonly property var selectedNode: {
        for (let i = 0; i < vpnNodes.length; i++) {
            if (vpnNodes[i].id === selectedNodeId) return vpnNodes[i]
        }
        return vpnNodes.length > 0 ? vpnNodes[0] : null
    }

    readonly property bool dirty: !!st.state && (selStrategy !== st.state.strategy || selGame !== st.state.gameFilter
                                                 || selWs !== st.state.youtubeWs || selIpv6 !== st.state.ipv6)

    function refresh() { if (!statusProc.running) statusProc.running = true }

    function runActQueue(label, cmds) {
        if (actProc.running || !cmds || cmds.length === 0) return
        conflictPrompt = ""
        errorText = ""
        infoText = ""
        busyText = label
        actQueue = cmds.slice(1)
        actProc.command = [pkexec, ctl].concat(cmds[0])
        actProc.running = true
    }

    function act(label, args) { runActQueue(label, [args]) }

    function runUser(label, args, clearInput) {
        if (userProc.running) return
        errorText = ""
        infoText = ""
        busyText = label
        clearInputOnUserOk = !!clearInput
        userProc.command = [ctl].concat(args)
        userProc.running = true
    }

    function startZapretAction(force) {
        if (!force && anyTunActive) { conflictPrompt = "zapret"; return }
        act("Запустить", ["start"])
    }

    function startZapretStopConflicts() {
        let q = []
        if (sbActive) q.push(["sb-stop"])
        if (happActive) q.push(["vpn-stop"])
        q.push(["start"])
        runActQueue("Переключение на Zapret", q)
    }

    function connectNode(node, force) {
        if (!node) { errorText = "Сначала добавьте ключ или подписку"; return }
        if (!force && vpnMode === "tun" && (active || happActive)) {
            pendingNode = node
            conflictPrompt = "sb"
            return
        }
        act("Подключение " + node.name, ["sb-start", vpnMode, vpnRuDirect ? "1" : "0", node.payload])
    }

    function connectNodeStopConflicts(node) {
        if (!node) return
        let q = []
        if (active) q.push(["stop"])
        if (happActive) q.push(["vpn-stop"])
        q.push(["sb-start", vpnMode, vpnRuDirect ? "1" : "0", node.payload])
        pendingNode = null
        runActQueue("Переключение на " + node.name, q)
    }

    function startHappAction(force) {
        if (!force && (active || sbTunUp)) { conflictPrompt = "happ"; return }
        act("Запустить Happ", ["vpn-start"])
    }

    function startHappStopConflicts() {
        let q = []
        if (active) q.push(["stop"])
        if (sbActive) q.push(["sb-stop"])
        q.push(["vpn-start"])
        runActQueue("Переключение на Happ", q)
    }

    function pickBestPing() {
        let best = null
        for (let i = 0; i < vpnNodes.length; i++) {
            const n = vpnNodes[i]
            if (typeof n.ping === "number" && n.ping > 0) {
                if (!best || n.ping < best.ping) best = n
            }
        }
        if (best) {
            runUser("Выбор ноды", ["vpn-select", best.id], false)
        } else if (vpnNodes.length > 0) {
            runUser("Проверка пинга", ["vpn-ping"], false)
        }
    }

    function fmtBytes(b) {
        if (!b || b < 0) b = 0
        if (b < 1024) return Math.round(b) + " Б"
        if (b < 1048576) return (b / 1024).toFixed(1) + " КБ"
        if (b < 1073741824) return (b / 1048576).toFixed(1) + " МБ"
        return (b / 1073741824).toFixed(2) + " ГБ"
    }

    function fmtRate(bps) { return fmtBytes(bps) + "/с" }

    function fmtPing(ms) {
        if (ms === null || ms === undefined) return "—"
        if (ms < 0) return "timeout"
        return ms + " ms"
    }

    function b64(s) { return Qt.btoa(unescape(encodeURIComponent(s))) }

    Timer { id: infoTimer; interval: 4500; onTriggered: root.infoText = "" }

    Process {
        id: statusProc
        command: [root.ctl, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const first = !root.st.state
                    const data = JSON.parse(text)
                    root.st = data
                    if (first || !root.dirty) {
                        root.selStrategy = root.st.state.strategy
                        root.selGame = root.st.state.gameFilter
                        root.selWs = root.st.state.youtubeWs
                        root.selIpv6 = root.st.state.ipv6
                    }
                    if (first) {
                        for (const k in root.st.lists) {
                            const idx = listNames.indexOf(k)
                            if (idx >= 0 && listEditors.itemAt(idx)) listEditors.itemAt(idx).load(root.st.lists[k])
                        }
                    }
                    const now = Date.now() / 1000.0
                    const hasT = data.tun && data.tun.length > 0
                    const rx = (data.tunStats && data.tunStats.rx) ? data.tunStats.rx : 0
                    const tx = (data.tunStats && data.tunStats.tx) ? data.tunStats.tx : 0
                    if (hasT) {
                        if (root.prevRx >= 0 && now > root.prevTs && rx >= root.prevRx && tx >= root.prevTx) {
                            const dt = now - root.prevTs
                            root.rxRate = (rx - root.prevRx) / dt
                            root.txRate = (tx - root.prevTx) / dt
                        }
                        root.prevRx = rx
                        root.prevTx = tx
                        root.prevTs = now
                    } else {
                        root.prevRx = -1
                        root.prevTx = -1
                        root.prevTs = 0
                        root.rxRate = 0
                        root.txRate = 0
                    }
                    const hAct = data.happd === true || data.happdState === "active"
                    const sAct = data.sbActive === true || data.sbState === "active"
                    const sTun = sAct && data.sbRunning && data.sbRunning.mode === "tun"
                    const zAct = data.active === "active"
                    if (root.conflictPrompt === "zapret" && !hAct && !sTun && !hasT) root.conflictPrompt = ""
                    if (root.conflictPrompt === "sb" && !zAct && !hAct) { root.conflictPrompt = ""; root.pendingNode = null }
                    if (root.conflictPrompt === "happ" && !zAct && !sTun) root.conflictPrompt = ""
                } catch (e) { root.errorText = "status: " + e }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.errorText = text.trim() }
    }

    Process {
        id: actProc
        stderr: StdioCollector { id: actErr }
        onExited: (code) => {
            if (code === 0 && root.actQueue.length > 0) {
                const nextCmd = root.actQueue[0]
                root.actQueue = root.actQueue.slice(1)
                actProc.command = [root.pkexec, root.ctl].concat(nextCmd)
                actProc.running = true
                return
            }
            root.actQueue = []
            if (code !== 0) root.errorText = (actErr.text.trim().split("\n").pop() || ("ошибка, код " + code))
            root.busyText = ""
            root.refresh()
            if (root.mainTab === 0 && root.tab === 2) logsProc.running = true
            if (root.mainTab === 1 && root.vpnTab === 2) vpnLogsProc.running = true
        }
    }

    Process {
        id: userProc
        stdout: StdioCollector { id: userOut }
        stderr: StdioCollector { id: userErr }
        onExited: (code) => {
            const outMsg = userOut.text.trim()
            const errMsg = userErr.text.trim()
            root.busyText = ""
            if (code !== 0) {
                root.errorText = errMsg.split("\n").pop() || ("ошибка, код " + code)
            } else {
                if (root.clearInputOnUserOk) keyInput.clear()
                if (outMsg) {
                    root.infoText = outMsg.split("\n").pop()
                    infoTimer.restart()
                }
            }
            root.clearInputOnUserOk = false
            root.refresh()
        }
    }

    Process {
        id: logsProc
        command: [root.ctl, "logs"]
        stdout: StdioCollector { onStreamFinished: logArea.text = text }
    }

    Process {
        id: vpnLogsProc
        command: [root.ctl, "vpn-logs", root.vpnLogTarget]
        stdout: StdioCollector { onStreamFinished: vpnLogArea.text = text }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.errorText = text.trim() }
    }

    Process {
        id: ipProc
        command: [root.ctl, "vpn-ip"]
        onRunningChanged: if (running) { root.extIp = "…"; root.extIpNote = "проверка…" }
        stdout: StdioCollector { id: ipOut }
        stderr: StdioCollector { id: ipErr }
        onExited: (code) => {
            if (code === 0 && ipOut.text.trim()) {
                root.extIp = ipOut.text.trim()
                const d = new Date()
                const hh = String(d.getHours()).padStart(2, "0")
                const mm = String(d.getMinutes()).padStart(2, "0")
                const ss = String(d.getSeconds()).padStart(2, "0")
                root.extIpNote = "в " + hh + ":" + mm + ":" + ss
            } else {
                root.extIp = "—"
                root.extIpNote = ipErr.text.trim().split("\n").pop() || ("код " + code)
            }
        }
    }

    Process { id: happGuiProc; command: [root.happBin] }
    Process { id: testProc; command: [root.terminal, "--hold", "-e", root.pkexec, "/run/current-system/sw/bin/zapret-test-strategies"] }

    Timer { interval: 3000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    readonly property var listNames: ["list-general-user.txt", "list-exclude-user.txt", "ipset-exclude-user.txt"]
    readonly property var listTitles: ["Свои домены (обходить)", "Исключения доменов", "Исключения IP/подсетей"]

    // ---------- reusable bits ----------
    component Btn: Rectangle {
        id: btn
        property string text
        property bool primary: false
        property bool enabledBtn: true
        signal clicked()
        implicitHeight: 34
        implicitWidth: label.implicitWidth + 24
        radius: root.radius / 1.5
        opacity: enabledBtn ? 1 : 0.4
        color: primary ? root.cAccent : (ma.containsMouse ? root.cSurface2 : root.cSurface1)
        Text {
            id: label
            anchors.centerIn: parent
            text: btn.text
            color: btn.primary ? root.cBase : root.cText
            font.family: root.font
            font.pixelSize: 12
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            enabled: btn.enabledBtn
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

    component Chips: Flow {
        id: chips
        property var options: []
        property string value
        signal picked(string v)
        spacing: 6
        Repeater {
            model: chips.options
            Rectangle {
                required property string modelData
                readonly property bool on: chips.value === modelData
                height: 28
                width: t.implicitWidth + 20
                radius: height / 2
                color: on ? root.cAccent : (m.containsMouse ? root.cSurface2 : root.cSurface1)
                Text {
                    id: t
                    anchors.centerIn: parent
                    text: modelData
                    color: parent.on ? root.cBase : root.cText
                    font.family: root.font
                    font.pixelSize: 12
                }
                MouseArea {
                    id: m
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: chips.picked(modelData)
                }
            }
        }
    }

    component Label2: Text {
        color: root.cSub
        font.family: root.font
        font.pixelSize: 12
    }

    component Card: Rectangle {
        color: root.cMantle
        radius: root.radius
        border.color: root.cSurface0
    }

    component MainTabBtn: Rectangle {
        id: mtab
        property string text
        property bool selected: false
        property bool svcActive: false
        signal clicked()
        implicitHeight: 32
        implicitWidth: mrow.implicitWidth + 28
        radius: root.radius / 1.8
        color: selected ? root.cAccent : (mma.containsMouse ? root.cSurface1 : "transparent")
        Row {
            id: mrow
            anchors.centerIn: parent
            spacing: 8
            Rectangle {
                width: 8; height: 8; radius: 4
                anchors.verticalCenter: parent.verticalCenter
                color: mtab.selected
                    ? (mtab.svcActive ? root.cBase : root.cSurface2)
                    : (mtab.svcActive ? root.cAccent : root.cSurface2)
                opacity: mtab.svcActive ? 1 : 0.6
            }
            Text {
                text: mtab.text
                color: mtab.selected ? root.cBase : root.cText
                font.family: root.font
                font.pixelSize: 13
                font.bold: mtab.selected
            }
        }
        MouseArea {
            id: mma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mtab.clicked()
        }
    }

    // ---------- window ----------
    FloatingWindow {
        id: win
        title: "Zapret · VPN"
        implicitWidth: 820
        implicitHeight: 680
        minimumSize: Qt.size(820, 680)
        maximumSize: Qt.size(820, 680)
        color: root.cBase

        Shortcut { sequence: "Escape"; onActivated: Qt.quit() }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // top main tabs + compact network status summary
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Card {
                    implicitHeight: 40
                    implicitWidth: mainTabsRow.implicitWidth + 8
                    Row {
                        id: mainTabsRow
                        anchors.centerIn: parent
                        spacing: 4
                        MainTabBtn {
                            text: "Zapret"
                            selected: root.mainTab === 0
                            svcActive: root.active
                            onClicked: root.mainTab = 0
                        }
                        MainTabBtn {
                            text: "VPN"
                            selected: root.mainTab === 1
                            svcActive: root.sbActive || root.happActive
                            onClicked: {
                                root.mainTab = 1
                                if (root.vpnTab === 2 && !vpnLogArea.text && !vpnLogsProc.running) vpnLogsProc.running = true
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                Card {
                    implicitHeight: 36
                    implicitWidth: Math.min(440, globalStatus.implicitWidth + 24)
                    Text {
                        id: globalStatus
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        elide: Text.ElideRight
                        font.family: root.font
                        font.pixelSize: 12
                        color: (root.active && root.anyTunActive) ? root.cWarn
                             : (root.sbActive || root.happActive || root.active) ? root.cText
                             : root.cSub
                        text: (root.active && root.anyTunActive) ? "⚠ Конфликт: Zapret + TUN"
                            : root.sbActive ? ("VPN · " + (root.sbRunning.name || "подключён") + " (" + (root.sbRunning.mode === "proxy" ? "Proxy" : "TUN") + ")")
                            : (root.happActive && root.tun0Up) ? "VPN · Happ (tun0)"
                            : root.happActive ? "VPN · Happ (без tun0)"
                            : root.active ? ("Zapret · " + (root.st.state ? root.st.state.strategy : ""))
                            : "Сеть: напрямую"
                    }
                }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: root.mainTab

                // ===================== ZAPRET =====================
                ColumnLayout {
                    spacing: 12

                    // header
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: 64
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10
                            Rectangle {
                                width: 12; height: 12; radius: 6
                                color: root.active ? root.cAccent : root.cSurface2
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: "Zapret · " + (root.active ? "работает" : root.st.active === "inactive" ? "остановлен" : (root.st.active || "…"))
                                    color: root.cText
                                    font.family: root.font
                                    font.pixelSize: 16
                                    font.bold: true
                                }
                                Label2 {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: root.st.state ? root.st.state.strategy : ""
                                }
                            }
                            Btn {
                                text: root.active ? "Остановить" : "Запустить"
                                primary: !root.active
                                enabledBtn: !actProc.running
                                onClicked: root.active ? root.act("Остановка", ["stop"]) : root.startZapretAction(false)
                            }
                            Btn {
                                text: "Перезапустить"
                                enabledBtn: root.active && !actProc.running
                                onClicked: root.act(text, ["restart"])
                            }
                            Btn {
                                text: root.st.autostart ? "Автозапуск: вкл" : "Автозапуск: выкл"
                                enabledBtn: !actProc.running
                                onClicked: root.act("Автозапуск", ["autostart", root.st.autostart ? "off" : "on"])
                            }
                        }
                    }

                    // warnings / conflict / status line
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.anyTunActive || root.errorText !== "" || root.busyText !== "" || root.infoText !== "" || root.conflictPrompt === "zapret"
                        implicitHeight: warnRow.implicitHeight + 16
                        radius: root.radius / 1.5
                        color: root.cSurface0
                        RowLayout {
                            id: warnRow
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 8
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font.family: root.font
                                font.pixelSize: 12
                                color: (root.errorText !== "" || root.conflictPrompt === "zapret") ? root.cWarn : root.cText
                                text: root.busyText !== "" ? ("⏳ " + root.busyText + "…")
                                    : root.errorText !== "" ? ("⚠ " + root.errorText)
                                    : root.conflictPrompt === "zapret" ? ("⚠ Активен VPN (" + (root.sbActive ? "sing-box" : (root.happActive ? "Happ" : root.tunList.join(", "))) + ") — может конфликтовать с Zapret")
                                    : root.infoText !== "" ? ("✓ " + root.infoText)
                                    : root.sbTunUp ? "⚠ Активен sing-box TUN (tun1) — может конфликтовать с Zapret"
                                    : root.hasTun ? ("⚠ Активен TUN (" + root.tunList.join(", ") + ") — может конфликтовать с Zapret")
                                    : "⚠ Запущен happd.service — Happ может конфликтовать с Zapret"
                            }
                            Btn {
                                visible: root.conflictPrompt === "zapret" && !actProc.running
                                text: "Остановить VPN и запустить"
                                primary: true
                                implicitHeight: 28
                                onClicked: root.startZapretStopConflicts()
                            }
                            Btn {
                                visible: root.conflictPrompt === "zapret" && !actProc.running
                                text: "Всё равно"
                                implicitHeight: 28
                                onClicked: root.startZapretAction(true)
                            }
                            Btn {
                                visible: root.conflictPrompt === "zapret" && !actProc.running
                                text: "Отмена"
                                implicitHeight: 28
                                onClicked: root.conflictPrompt = ""
                            }
                            Btn {
                                visible: root.conflictPrompt !== "zapret" && (root.sbActive || root.happActive) && root.errorText === "" && root.busyText === "" && !actProc.running
                                text: "Остановить VPN"
                                implicitHeight: 28
                                onClicked: {
                                    let q = []
                                    if (root.sbActive) q.push(["sb-stop"])
                                    if (root.happActive) q.push(["vpn-stop"])
                                    root.runActQueue("Остановка VPN", q)
                                }
                            }
                        }
                    }

                    // sub-tabs
                    Row {
                        spacing: 6
                        Repeater {
                            model: ["Стратегия", "Списки", "Логи"]
                            Btn {
                                required property int index
                                required property string modelData
                                text: modelData
                                primary: root.tab === index
                                onClicked: {
                                    root.tab = index
                                    if (index === 2) logsProc.running = true
                                }
                            }
                        }
                    }

                    StackLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        currentIndex: root.tab

                        // ---- strategy tab ----
                        RowLayout {
                            spacing: 12
                            Card {
                                Layout.fillHeight: true
                                Layout.preferredWidth: 330
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 32
                                        radius: root.radius / 1.5
                                        color: root.cSurface0
                                        TextInput {
                                            id: search
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            color: root.cText
                                            font.family: root.font
                                            font.pixelSize: 13
                                            clip: true
                                            Label2 { text: "Поиск стратегии…"; visible: !search.text && !search.activeFocus }
                                        }
                                    }
                                    ListView {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        spacing: 2
                                        model: (root.st.strategies || []).filter(s => s.toLowerCase().includes(search.text.toLowerCase()))
                                        delegate: Rectangle {
                                            required property string modelData
                                            readonly property bool sel: root.selStrategy === modelData
                                            readonly property bool cur: root.st.state && root.st.state.strategy === modelData
                                            width: ListView.view.width
                                            height: 32
                                            radius: root.radius / 2
                                            color: sel ? root.cSurface1 : (dm.containsMouse ? root.cSurface0 : "transparent")
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: 10
                                                text: (parent.cur ? "● " : "   ") + modelData
                                                color: parent.sel ? root.cAccent : root.cText
                                                font.family: root.font
                                                font.pixelSize: 13
                                            }
                                            MouseArea {
                                                id: dm
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.selStrategy = modelData
                                                onDoubleClicked: { root.selStrategy = modelData; applyBtn.clicked() }
                                            }
                                        }
                                    }
                                }
                            }

                            Card {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 10
                                    Label2 { text: "Game Filter (обход для игр)" }
                                    Chips { Layout.fillWidth: true; options: ["off", "all", "tcp", "udp"]; value: root.selGame; onPicked: v => root.selGame = v }
                                    Label2 { text: "YouTube WS" }
                                    Chips { Layout.fillWidth: true; options: ["ws-disorder", "ws-disorder2", "ws-fake", "disabled"]; value: root.selWs; onPicked: v => root.selWs = v }
                                    Label2 { text: "IPv6" }
                                    Chips { Layout.fillWidth: true; options: ["выкл", "вкл"]; value: root.selIpv6 ? "вкл" : "выкл"; onPicked: v => root.selIpv6 = (v === "вкл") }
                                    Item { Layout.fillHeight: true }
                                    Label2 {
                                        Layout.fillWidth: true
                                        wrapMode: Text.Wrap
                                        text: root.dirty ? "Есть непримененные изменения. Двойной клик по стратегии — применить сразу."
                                                         : "Двойной клик по стратегии — применить сразу."
                                    }
                                    RowLayout {
                                        Btn {
                                            id: applyBtn
                                            text: "Применить"
                                            primary: true
                                            enabledBtn: root.dirty && !actProc.running
                                            onClicked: root.act("Применение " + root.selStrategy,
                                                ["apply", root.selStrategy, root.selGame, root.selWs, root.selIpv6 ? "1" : "0"])
                                        }
                                        Btn {
                                            text: "Сбросить"
                                            enabledBtn: root.dirty
                                            onClicked: {
                                                root.selStrategy = root.st.state.strategy
                                                root.selGame = root.st.state.gameFilter
                                                root.selWs = root.st.state.youtubeWs
                                                root.selIpv6 = root.st.state.ipv6
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Btn { text: "Тест стратегий"; onClicked: testProc.startDetached() }
                                    }
                                }
                            }
                        }

                        // ---- lists tab ----
                        ColumnLayout {
                            spacing: 10
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 10
                                Repeater {
                                    id: listEditors
                                    model: 3
                                    Card {
                                        id: lc
                                        required property int index
                                        function load(t) { ed.text = t }
                                        function value() { return ed.text }
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            Label2 { text: root.listTitles[lc.index] }
                                            ScrollView {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                TextArea {
                                                    id: ed
                                                    color: root.cText
                                                    font.family: root.font
                                                    font.pixelSize: 12
                                                    background: null
                                                    placeholderText: "по одному в строке"
                                                    placeholderTextColor: root.cSurface2
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            RowLayout {
                                Label2 { Layout.fillWidth: true; wrapMode: Text.Wrap; text: "Сохранение применяет списки и перезапускает Zapret, если он запущен." }
                                Btn {
                                    text: "Сохранить списки"
                                    primary: true
                                    enabledBtn: !actProc.running
                                    onClicked: {
                                        let args = ["save-lists"]
                                        for (let n = 0; n < 3; n++) args.push(root.listNames[n], root.b64(listEditors.itemAt(n).value()))
                                        root.act("Сохранение списков", args)
                                    }
                                }
                            }
                        }

                        // ---- logs tab ----
                        Card {
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                ScrollView {
                                    id: logScroll
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    TextArea {
                                        id: logArea
                                        readOnly: true
                                        color: root.cText
                                        font.family: root.font
                                        font.pixelSize: 11
                                        background: null
                                        wrapMode: TextEdit.NoWrap
                                        onTextChanged: cursorPosition = length
                                    }
                                }
                                Btn { text: "Обновить"; onClicked: logsProc.running = true }
                            }
                        }
                    }
                }

                // ===================== VPN (VLESS/SING-BOX + HAPP) =====================
                ColumnLayout {
                    spacing: 12

                    // unified VPN header
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: 64
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10
                            Rectangle {
                                width: 12; height: 12; radius: 6
                                color: (root.sbActive || (root.happActive && root.tun0Up)) ? root.cAccent
                                     : root.happActive ? root.cWarn
                                     : root.cSurface2
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: root.sbActive ? ("VPN · " + (root.sbRunning.name || "подключён"))
                                        : root.happActive ? "Happ · работает"
                                        : "VPN · отключён"
                                    color: root.cText
                                    font.family: root.font
                                    font.pixelSize: 16
                                    font.bold: true
                                }
                                Label2 {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: root.sbActive
                                        ? ("sing-box · " + (root.sbRunning.mode === "proxy" ? "Proxy 127.0.0.1:2080" : "TUN tun1") + "  ·  ↓ " + root.fmtBytes(root.rxBytes) + "  ↑ " + root.fmtBytes(root.txBytes))
                                        : root.happActive
                                            ? ("happd.service · tun0: " + (root.tun0Up ? "активен" : "нет") + "  ·  ↓ " + root.fmtBytes(root.rxBytes) + "  ↑ " + root.fmtBytes(root.txBytes))
                                            : ("Серверов: " + root.vpnNodes.length + "  ·  подписок: " + root.vpnSubs.length + "  ·  " + (root.vpnMode === "proxy" ? "Proxy :2080" : "TUN"))
                                }
                            }
                            Btn {
                                text: (root.sbActive || root.happActive) ? "Отключить" : "Подключить"
                                primary: !(root.sbActive || root.happActive)
                                enabledBtn: !actProc.running && (root.sbActive || root.happActive || !!root.selectedNode)
                                onClicked: {
                                    if (root.sbActive) root.act("Отключение VPN", ["sb-stop"])
                                    else if (root.happActive) root.act("Остановка Happ", ["vpn-stop"])
                                    else root.connectNode(root.selectedNode, false)
                                }
                            }
                            Btn {
                                text: "Пинг"
                                enabledBtn: !userProc.running && root.vpnNodes.length > 0
                                onClicked: root.runUser("Проверка пинга", ["vpn-ping"], false)
                            }
                            Btn {
                                text: root.extIp === "—" ? "IP" : ("IP: " + root.extIp)
                                enabledBtn: !ipProc.running
                                onClicked: ipProc.running = true
                            }
                        }
                    }

                    // conflict / busy / error / info banner
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.active || root.errorText !== "" || root.busyText !== "" || root.infoText !== "" || root.conflictPrompt === "sb" || root.conflictPrompt === "happ"
                        implicitHeight: vpnWarnRow.implicitHeight + 16
                        radius: root.radius / 1.5
                        color: root.cSurface0
                        RowLayout {
                            id: vpnWarnRow
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 8
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font.family: root.font
                                font.pixelSize: 12
                                color: (root.errorText !== "" || root.conflictPrompt === "sb" || root.conflictPrompt === "happ") ? root.cWarn : root.cText
                                text: root.busyText !== "" ? ("⏳ " + root.busyText + "…")
                                    : root.errorText !== "" ? ("⚠ " + root.errorText)
                                    : root.conflictPrompt === "sb" ? ("⚠ Активен " + [root.active ? "Zapret" : "", root.happActive ? "Happ" : ""].filter(Boolean).join(" + ") + " — остановить перед запуском TUN?")
                                    : root.conflictPrompt === "happ" ? ("⚠ Активен " + [root.active ? "Zapret" : "", root.sbTunUp ? "sing-box TUN" : ""].filter(Boolean).join(" + ") + " — остановить перед запуском Happ?")
                                    : root.infoText !== "" ? ("✓ " + root.infoText)
                                    : "⚠ Запущен Zapret — может конфликтовать с VPN в TUN-режиме"
                            }
                            Btn {
                                visible: root.conflictPrompt === "sb" && !actProc.running
                                text: "Остановить и подключить"
                                primary: true
                                implicitHeight: 28
                                onClicked: root.connectNodeStopConflicts(root.pendingNode)
                            }
                            Btn {
                                visible: root.conflictPrompt === "sb" && !actProc.running
                                text: "Всё равно"
                                implicitHeight: 28
                                onClicked: root.connectNode(root.pendingNode, true)
                            }
                            Btn {
                                visible: root.conflictPrompt === "happ" && !actProc.running
                                text: "Остановить и запустить"
                                primary: true
                                implicitHeight: 28
                                onClicked: root.startHappStopConflicts()
                            }
                            Btn {
                                visible: root.conflictPrompt === "happ" && !actProc.running
                                text: "Всё равно"
                                implicitHeight: 28
                                onClicked: root.startHappAction(true)
                            }
                            Btn {
                                visible: (root.conflictPrompt === "sb" || root.conflictPrompt === "happ") && !actProc.running
                                text: "Отмена"
                                implicitHeight: 28
                                onClicked: { root.conflictPrompt = ""; root.pendingNode = null }
                            }
                            Btn {
                                visible: root.conflictPrompt !== "sb" && root.conflictPrompt !== "happ" && root.active && root.errorText === "" && root.busyText === "" && !actProc.running
                                text: "Остановить Zapret"
                                implicitHeight: 28
                                onClicked: root.act("Остановка Zapret", ["stop"])
                            }
                        }
                    }

                    // VPN sub-tabs
                    Row {
                        spacing: 6
                        Repeater {
                            model: ["Ключи и серверы", "Подписки и Happ", "Логи"]
                            Btn {
                                required property int index
                                required property string modelData
                                text: modelData
                                primary: root.vpnTab === index
                                onClicked: {
                                    root.vpnTab = index
                                    if (index === 2) vpnLogsProc.running = true
                                }
                            }
                        }
                    }

                    StackLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        currentIndex: root.vpnTab

                        // ---- VPN sub-tab 0: keys & servers ----
                        ColumnLayout {
                            spacing: 10

                            Card {
                                Layout.fillWidth: true
                                implicitHeight: 46
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    spacing: 8
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: root.radius / 1.8
                                        color: root.cSurface0
                                        TextInput {
                                            id: keyInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: TextInput.AlignVCenter
                                            color: root.cText
                                            font.family: root.font
                                            font.pixelSize: 12
                                            clip: true
                                            onAccepted: if (text.trim() && !userProc.running) root.runUser("Добавление ключа", ["vpn-add", root.b64(text.trim())], true)
                                            Label2 {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "vless://, vmess://, trojan://, ss://, hy2:// или https:// подписка…"
                                                visible: !keyInput.text && !keyInput.activeFocus
                                            }
                                        }
                                    }
                                    Btn {
                                        text: "Вставить"
                                        implicitHeight: 32
                                        onClicked: { keyInput.forceActiveFocus(); keyInput.paste() }
                                    }
                                    Btn {
                                        text: "Добавить"
                                        primary: true
                                        implicitHeight: 32
                                        enabledBtn: keyInput.text.trim() !== "" && !userProc.running
                                        onClicked: root.runUser("Добавление", ["vpn-add", root.b64(keyInput.text.trim())], true)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 12

                                // server list
                                Card {
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 380
                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 8
                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 32
                                            radius: root.radius / 1.5
                                            color: root.cSurface0
                                            TextInput {
                                                id: vpnSearch
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                color: root.cText
                                                font.family: root.font
                                                font.pixelSize: 12
                                                clip: true
                                                Label2 { text: "Поиск сервера…"; visible: !vpnSearch.text && !vpnSearch.activeFocus }
                                            }
                                        }
                                        ListView {
                                            id: nodeListView
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            clip: true
                                            spacing: 3
                                            model: root.vpnNodes.filter(n => (n.name + " " + n.proto + " " + n.host + " " + n.subName).toLowerCase().includes(vpnSearch.text.toLowerCase()))
                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property bool sel: root.selectedNode && root.selectedNode.id === modelData.id
                                                readonly property bool cur: root.sbActive && root.sbRunning.id === modelData.id
                                                width: ListView.view.width
                                                height: 36
                                                radius: root.radius / 2
                                                color: sel ? root.cSurface1 : (nma.containsMouse ? root.cSurface0 : "transparent")
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    spacing: 6
                                                    Text {
                                                        text: parent.parent.cur ? "●" : " "
                                                        color: root.cAccent
                                                        font.family: root.font
                                                        font.pixelSize: 12
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        elide: Text.ElideRight
                                                        text: modelData.name
                                                        color: parent.parent.sel ? root.cAccent : root.cText
                                                        font.family: root.font
                                                        font.pixelSize: 12
                                                    }
                                                    Rectangle {
                                                        height: 20
                                                        width: pLbl.implicitWidth + 10
                                                        radius: 4
                                                        color: root.cSurface0
                                                        border.color: root.cSurface2
                                                        Text {
                                                            id: pLbl
                                                            anchors.centerIn: parent
                                                            text: modelData.proto
                                                            color: root.cSub
                                                            font.family: root.font
                                                            font.pixelSize: 10
                                                        }
                                                    }
                                                    Text {
                                                        Layout.preferredWidth: 52
                                                        horizontalAlignment: Text.AlignRight
                                                        text: root.fmtPing(modelData.ping)
                                                        color: (modelData.ping !== null && modelData.ping < 0) ? root.cWarn : root.cSub
                                                        font.family: root.font
                                                        font.pixelSize: 11
                                                    }
                                                }
                                                MouseArea {
                                                    id: nma
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.runUser("Выбор", ["vpn-select", modelData.id], false)
                                                    onDoubleClicked: root.connectNode(modelData, false)
                                                }
                                            }
                                            Label2 {
                                                anchors.centerIn: parent
                                                width: parent.width - 24
                                                wrapMode: Text.Wrap
                                                horizontalAlignment: Text.AlignHCenter
                                                visible: root.vpnNodes.length === 0
                                                text: "Нет добавленных серверов.\nВставьте vless:// ключ или ссылку на подписку сверху."
                                            }
                                        }
                                    }
                                }

                                // selected node details & options
                                Card {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3
                                            Label2 { text: "Выбранный сервер" }
                                            Text {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: root.selectedNode ? root.selectedNode.name : "—"
                                                color: root.cText
                                                font.family: root.font
                                                font.pixelSize: 14
                                                font.bold: true
                                            }
                                            Label2 {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: root.selectedNode ? (root.selectedNode.proto + " · " + root.selectedNode.host + ":" + root.selectedNode.port + " · " + root.selectedNode.subName) : "добавьте ключ или подписку"
                                            }
                                        }

                                        Label2 { text: "Режим работы" }
                                        Chips {
                                            Layout.fillWidth: true
                                            options: ["TUN", "Proxy :2080"]
                                            value: root.vpnMode === "proxy" ? "Proxy :2080" : "TUN"
                                            onPicked: v => root.runUser("Режим", ["vpn-opts", v === "TUN" ? "tun" : "proxy", root.vpnRuDirect ? "1" : "0"], false)
                                        }

                                        Label2 { text: "Российские сайты (.ru / .su / .рф)" }
                                        Chips {
                                            Layout.fillWidth: true
                                            options: ["напрямую", "в VPN"]
                                            value: root.vpnRuDirect ? "напрямую" : "в VPN"
                                            onPicked: v => root.runUser("Маршрут", ["vpn-opts", root.vpnMode, v === "напрямую" ? "1" : "0"], false)
                                        }

                                        Label2 { text: "Автозапуск sing-box VPN" }
                                        Chips {
                                            Layout.fillWidth: true
                                            options: ["выкл", "вкл"]
                                            value: root.st.sbAutostart ? "вкл" : "выкл"
                                            onPicked: v => root.act("Автозапуск VPN", ["sb-autostart", v === "вкл" ? "on" : "off"])
                                        }

                                        Item { Layout.fillHeight: true }

                                        Label2 {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: "Скорость: ↓ " + root.fmtRate(root.rxRate) + " · ↑ " + root.fmtRate(root.txRate) + "  |  IP: " + root.extIp + " (" + root.extIpNote + ")"
                                        }

                                        Label2 {
                                            Layout.fillWidth: true
                                            wrapMode: Text.Wrap
                                            text: "Двойной клик по серверу — подключить сразу."
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Btn {
                                                text: (root.sbActive && root.selectedNode && root.sbRunning.id === root.selectedNode.id) ? "Переподключить" : "Подключить"
                                                primary: true
                                                enabledBtn: !!root.selectedNode && !actProc.running
                                                onClicked: root.connectNode(root.selectedNode, false)
                                            }
                                            Btn {
                                                text: "Лучший пинг"
                                                enabledBtn: root.vpnNodes.length > 0 && !userProc.running
                                                onClicked: root.pickBestPing()
                                            }
                                            Item { Layout.fillWidth: true }
                                            Btn {
                                                text: "Удалить"
                                                enabledBtn: !!root.selectedNode && !userProc.running
                                                onClicked: root.runUser("Удаление", ["vpn-del", root.selectedNode.id], false)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ---- VPN sub-tab 1: subscriptions & Happ ----
                        ColumnLayout {
                            spacing: 12

                            // Happ daemon card
                            Card {
                                Layout.fillWidth: true
                                implicitHeight: 82
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 10
                                    Rectangle {
                                        width: 12; height: 12; radius: 6
                                        color: (root.happActive && root.tun0Up) ? root.cAccent
                                             : root.happActive ? root.cWarn
                                             : root.cSurface2
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3
                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: "Happ · " + (root.happActive ? "работает" : (root.st.happdState === "inactive" ? "остановлен" : (root.st.happdState || "…")))
                                            color: root.cText
                                            font.family: root.font
                                            font.pixelSize: 15
                                            font.bold: true
                                        }
                                        Label2 {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: "happd.service: " + (root.st.happdState || "…") + "  ·  tun0: " + (root.tun0Up ? "активен" : "отключён")
                                        }
                                    }
                                    Btn {
                                        text: root.happActive ? "Остановить" : "Запустить"
                                        primary: !root.happActive
                                        enabledBtn: !actProc.running
                                        onClicked: root.happActive ? root.act("Остановка Happ", ["vpn-stop"]) : root.startHappAction(false)
                                    }
                                    Btn {
                                        text: "Перезапустить"
                                        enabledBtn: root.happActive && !actProc.running
                                        onClicked: root.act("Перезапуск Happ", ["vpn-restart"])
                                    }
                                    Btn {
                                        text: "Открыть Happ"
                                        onClicked: happGuiProc.startDetached()
                                    }
                                }
                            }

                            // Subscriptions card
                            Card {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label2 {
                                            text: "Подписки (" + root.vpnSubs.length + ")"
                                            font.bold: true
                                            color: root.cText
                                        }
                                        Item { Layout.fillWidth: true }
                                        Btn {
                                            text: "Обновить все"
                                            implicitHeight: 28
                                            enabledBtn: root.vpnSubs.length > 0 && !userProc.running
                                            onClicked: root.runUser("Обновление подписок", ["vpn-sub-refresh"], false)
                                        }
                                    }
                                    ListView {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        spacing: 8
                                        model: root.vpnSubs
                                        delegate: Rectangle {
                                            required property var modelData
                                            width: ListView.view.width
                                            height: 58
                                            radius: root.radius / 1.6
                                            color: root.cSurface0
                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        Layout.fillWidth: true
                                                        elide: Text.ElideRight
                                                        text: modelData.name
                                                        color: root.cText
                                                        font.family: root.font
                                                        font.pixelSize: 13
                                                        font.bold: true
                                                    }
                                                    Label2 {
                                                        Layout.fillWidth: true
                                                        elide: Text.ElideRight
                                                        text: modelData.displayUrl + "  ·  " + modelData.count + " серв.  ·  обновл. " + modelData.updated
                                                    }
                                                }
                                                Btn {
                                                    text: "Обновить"
                                                    implicitHeight: 28
                                                    enabledBtn: !userProc.running
                                                    onClicked: root.runUser("Обновление", ["vpn-sub-refresh", modelData.id], false)
                                                }
                                                Btn {
                                                    text: "Удалить"
                                                    implicitHeight: 28
                                                    enabledBtn: !userProc.running
                                                    onClicked: root.runUser("Удаление подписки", ["vpn-sub-del", modelData.id], false)
                                                }
                                            }
                                        }
                                        Label2 {
                                            anchors.centerIn: parent
                                            visible: root.vpnSubs.length === 0
                                            text: "Подписок нет. Вставьте https:// ссылку во вкладке «Ключи и серверы»."
                                        }
                                    }
                                }
                            }
                        }

                        // ---- VPN sub-tab 2: logs ----
                        Card {
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8
                                RowLayout {
                                    Layout.fillWidth: true
                                    Chips {
                                        options: ["sing-box", "Happ"]
                                        value: root.vpnLogTarget === "happ" ? "Happ" : "sing-box"
                                        onPicked: v => {
                                            root.vpnLogTarget = (v === "Happ") ? "happ" : "sb"
                                            vpnLogsProc.running = true
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                    Label2 { text: root.vpnLogTarget === "happ" ? "journalctl -u happd.service" : "journalctl -u zapret-vpn.service" }
                                }
                                ScrollView {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    TextArea {
                                        id: vpnLogArea
                                        readOnly: true
                                        color: root.cText
                                        font.family: root.font
                                        font.pixelSize: 11
                                        background: null
                                        wrapMode: TextEdit.NoWrap
                                        onTextChanged: cursorPosition = length
                                    }
                                }
                                Btn {
                                    text: "Обновить"
                                    enabledBtn: !vpnLogsProc.running
                                    onClicked: vpnLogsProc.running = true
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
