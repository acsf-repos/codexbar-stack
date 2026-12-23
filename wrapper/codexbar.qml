import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

// CodexBar dashboard shell.
//   argv[1] = path to the 0600 dashboard token (preferred)
//   argv[2] = token value, optional fallback
// The token is written into the page's localStorage after the first load, then
// the page is reloaded so its own bootstrap finds it. Profile is off the record,
// so nothing persists on disk.
ApplicationWindow {
    id: win
    width: 960
    height: 680
    minimumWidth: 520
    minimumHeight: 360
    visible: true
    title: "CodexBar"
    color: palette.window

    property string token: ""
    property bool seeded: false
    readonly property string base: "http://127.0.0.1:8080/"

    // qml injects its own script path(s) into argv, so drop .qml entries and
    // use whatever remains: first the token path, then an optional value.
    function extraArgs() {
        return Qt.application.arguments.slice(1).filter(function(a) {
            return !a.endsWith(".qml")
        })
    }

    function readToken() {
        const extra = extraArgs()
        const p = extra.length > 0 ? extra[0] : ""
        if (p !== "" && p.indexOf("/") !== -1) {
            // Path form: try the file, fall through to a value argument.
            try {
                const xhr = new XMLHttpRequest()
                xhr.open("GET", "file://" + p, false)
                xhr.send()
                const body = (xhr.responseText || "").trim()
                if (body !== "")
                    return body
            } catch (e) {
                console.error("token read failed: " + e)
            }
            return extra.length > 1 ? extra[1] : ""
        }
        return p
    }

    Component.onCompleted: {
        win.token = readToken()
        win.orgsArg = Qt.application.arguments.length > 2
            ? Qt.application.arguments[Qt.application.arguments.length - 1] : ""
        view.url = win.base
        loadBalances()
        loadSpend()
    }

    WebEngineProfile {
        id: webProfile
        offTheRecord: true
    }

    property string orgsArg: ""
    property var balanceRows: []
    property var spendRows: []
    property bool spendOpen: true

    function loadSpend() {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            const rows = []
            try {
                const data = JSON.parse(xhr.responseText)
                for (const e of data) {
                    const c = (e.usage || {}).providerCost
                    if (!c || !c.currencyCode) continue
                    const bal = typeof c.balance === "number" ? c.balance : null
                    if (bal === null) continue
                    const names = { openai: "OpenAI", codex: "Codex", anthropic: "Anthropic",
                                    claudeplatform: "Claude Platform", venice: "Venice", mistral: "Mistral",
                                    grok: "Grok", perplexity: "Perplexity" }
                    const prov = names[e.provider] || (e.provider || "?")
                    rows.push({
                        who: prov + " · " + (e.account || "account"),
                        amount: bal.toFixed(2) + " " + c.currencyCode + " left",
                        period: ""
                    })
                }
            } catch (err) { console.error("spend: " + err) }
            win.spendRows = rows
        }
        xhr.open("GET", win.base + "usage")
        xhr.send()
    }

    function addRows(pairs) {
        const rows = win.balanceRows.slice()
        for (const p of pairs) rows.push({ who: p.who, amount: p.amount, period: "" })
        win.balanceRows = rows
    }

    function loadBalances() {
        win.balanceRows = []
        const feed = new XMLHttpRequest()
        feed.onreadystatechange = function() {
            if (feed.readyState !== XMLHttpRequest.DONE || feed.status !== 200) return
            try { win.addRows(JSON.parse(feed.responseText)) } catch (e) { console.error("feed: " + e) }
        }
        feed.open("GET", "http://127.0.0.1:8099/balances.json")
        feed.send()
        if (!win.orgsArg) return
        for (const rec of win.orgsArg.split(";")) {
            const f = rec.split("|")
            if (f.length < 3) continue
            const label = f[0], sess = f[1], org = f[2]
            const xhr = new XMLHttpRequest()
            xhr.onreadystatechange = function() {
                if (xhr.readyState !== XMLHttpRequest.DONE) return
                const row = { who: "OpenAI · " + label, amount: "", period: "" }
                if (xhr.status === 200) {
                    try {
                        const b = JSON.parse(xhr.responseText)
                        const avail = Number(b.total_available)
                        if (isFinite(avail))
                            row.amount = avail.toFixed(2) + " USD left"
                    } catch (e) { row.amount = "unreadable" }
                } else {
                    row.amount = "HTTP " + xhr.status
                }
                const rows = win.balanceRows.slice()
                rows.push(row)
                win.balanceRows = rows
            }
            xhr.open("GET", "https://api.openai.com/v1/dashboard/billing/credit_grants")
            xhr.setRequestHeader("Authorization", "Bearer " + sess)
            xhr.setRequestHeader("openai-organization", org)
            xhr.send()
        }
    }

    header: ColumnLayout {
        spacing: 0
        ToolBar {
            Layout.fillWidth: true
            RowLayout {
                anchors.fill: parent
                spacing: 4
                ToolButton {
                    text: "Reload"
                    onClicked: { view.reload(); if (win.spendOpen) win.loadSpend() }
                }
                ToolButton {
                    text: win.spendOpen ? "Hide spend" : "Spend"
                    checkable: true
                    checked: win.spendOpen
                    onClicked: {
                        win.spendOpen = !win.spendOpen
                        if (win.spendOpen) { win.loadBalances(); win.loadSpend() }
                    }
                }
            Item { Layout.fillWidth: true }
                BusyIndicator {
                    running: view.loading
                    visible: view.loading
                    implicitWidth: 28
                    implicitHeight: 28
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: win.spendOpen ? spendCol.implicitHeight + 12 : 0
            visible: win.spendOpen
            color: palette.alternateBase
            Column {
                id: spendCol
                x: 6
                y: 6
                width: parent.width - 12
                spacing: 2
                Text {
                    visible: win.spendRows.length === 0
                    text: "No spend data reported yet."
                    font.pixelSize: 12
                    opacity: 0.7
                }
                Repeater {
                    model: win.balanceRows
                    delegate: Text {
                        width: spendCol.width
                        elide: Text.ElideRight
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        text: modelData.who + " — " + modelData.amount
                              + (modelData.period ? " (" + modelData.period + ")" : "")
                    }
                }
                Repeater {
                    model: win.spendRows
                    delegate: Text {
                        width: spendCol.width
                        elide: Text.ElideRight
                        font.family: "monospace"
                        font.pixelSize: 12
                        text: modelData.who + " — " + modelData.amount
                              + (modelData.period ? " (" + modelData.period + ")" : "")
                    }
                }
            }
        }
    }

    WebEngineView {
        id: view
        anchors.fill: parent
        profile: webProfile
        onLoadingChanged: function(req) {
            if (req.status !== WebEngineView.LoadSucceededStatus)
                return
            if (win.seeded || win.token === "")
                return
            win.seeded = true
            const js = "try{localStorage.setItem('codexbar.dashboardToken',"
                       + JSON.stringify(win.token) + ")}catch(e){}"
            runJavaScript(js, function() { view.reload() })
        }
        onUrlChanged: {
            const s = url.toString()
            if (s !== "" && s.indexOf(win.base) !== 0) {
                Qt.openUrlExternally(s)
                view.url = win.base
        loadBalances()
        loadSpend()
            }
        }
    }
}
