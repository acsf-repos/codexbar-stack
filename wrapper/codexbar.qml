import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

// CodexBar dashboard shell.
//   argv extras (order): token path, token value, orgs blob, labels blob
// The token is seeded into the page once, then reloaded so the page's own
// bootstrap finds it. Profile is off the record: nothing persists on disk.
ApplicationWindow {
    id: win
    width: 960
    height: 680
    minimumWidth: 520
    minimumHeight: 360
    visible: true
    title: view.title !== "" ? "[" + view.title + "]" : "CodexBar"
    color: palette.window

    property string token: ""
    property string orgsArg: ""
    property string labelsArg: ""
    property bool seeded: false
    property int relabelRuns: 0
    property var spendRows: []
    property var balanceRows: []
    property bool spendOpen: true
    readonly property string base: "http://127.0.0.1:8099/"

    // qml injects its own script path(s) into argv, so drop .qml entries.
    function extraArgs() {
        return Qt.application.arguments.slice(1).filter(function(a) {
            return !a.endsWith(".qml")
        })
    }

    function readToken() {
        const extra = extraArgs()
        const p = extra.length > 0 ? extra[0] : ""
        if (p !== "" && p.indexOf("/") === -1)
            return p
        if (p !== "") {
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
        return ""
    }

    Component.onCompleted: {
        const extra = extraArgs()
        win.token = readToken()
        win.orgsArg = extra.length > 2 ? extra[2] : ""
        win.labelsArg = extra.length > 3 ? extra[3] : ""
        view.url = win.base
        loadBalances()
        loadSpend()
    }

    // Provider and account titles are fixed by the binary; rewrite the text of
    // matching headings. Runs a few times while the page settles.
    function applyLabels() {
        if (!win.labelsArg) return
        const pairs = win.labelsArg.split(";").filter(function(r) { return r.indexOf("|") > 0 })
        if (pairs.length === 0) return
        const map = {}
        for (let i = 0; i < pairs.length; i++) {
            const p = pairs[i].indexOf("|")
            map[pairs[i].slice(0, p)] = pairs[i].slice(p + 1)
        }
        const js = "(function(){var m=" + JSON.stringify(map) +
            ";var els=document.querySelectorAll('*'),n=0,c=0;" +
            "for(;n<els.length;n++){var e=els[n];if(e.children.length)continue;" +
            "var t=(e.textContent||'').trim();if(m[t]){e.textContent=m[t];c++}}return c;})()"
        runJavaScript(js)
        runJavaScript("document.title='n'+document.querySelectorAll('*').length")
    }

    Timer {
        interval: 1200
        repeat: true
        running: win.relabelRuns < 4
        onTriggered: { win.relabelRuns++; win.applyLabels() }
    }

    // Off the record: no cache, no cookies, no profile directory on disk.
    WebEngineProfile {
        id: webProfile
        offTheRecord: true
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
                const row = { who: label, amount: "", period: "" }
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

    function loadSpend() {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            const rows = []
            try {
                for (const e of JSON.parse(xhr.responseText)) {
                    const c = (e.usage || {}).providerCost
                    if (!c || !c.currencyCode) continue
                    const bal = typeof c.balance === "number" ? c.balance : null
                    if (bal === null) continue
                    const names = { openai: "OpenAI", codex: "Codex", claudeplatform: "Claude Platform",
                                    venice: "Venice", mistral: "Mistral", grok: "Grok", perplexity: "Perplexity" }
                    const pname = names[e.provider] || e.provider || "?"
                    const acct = e.account || "account"
                    rows.push({ who: acct.indexOf(pname) === 0 ? acct : pname + " · " + acct,
                                amount: bal.toFixed(2) + " " + c.currencyCode + " left",
                                period: "" })
                }
            } catch (err) { console.error("spend: " + err) }
            win.spendRows = rows
        }
        xhr.open("GET", win.base + "usage")
        xhr.send()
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
                    onClicked: { view.reload(); if (win.spendOpen) { win.loadBalances(); win.loadSpend() } }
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
                    visible: win.balanceRows.length + win.spendRows.length === 0
                    text: "No balances reported yet."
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
            if (!win.seeded && win.token !== "") {
                win.seeded = true
                const js = "try{localStorage.setItem('codexbar.dashboardToken',"
                           + JSON.stringify(win.token) + ")}catch(e){}"
                runJavaScript(js, function() { view.reload() })
                return
            }
            win.relabelRuns = 0
            applyLabels()
        }
        onUrlChanged: {
            const s = url.toString()
            if (s !== "" && s.indexOf(win.base) !== 0) {
                Qt.openUrlExternally(s)
                view.url = win.base
            }
        }
    }
}
