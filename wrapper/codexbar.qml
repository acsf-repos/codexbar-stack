import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

// CodexBar dashboard shell.
//   argv extras: token path, token value, orgs blob, labels blob (last two legacy)
// The token is seeded into the page once, then reloaded so the page's own
// bootstrap finds it. Profile is off the record: nothing persists on disk.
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
    property var sections: []
    property var lines: []
    property bool spendOpen: true
    property bool seeded: false
    readonly property string base: "http://127.0.0.1:8099/"
    readonly property string feed: "http://127.0.0.1:8099/balances.json"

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
        win.token = readToken()
        view.url = win.base
        loadBalances()
    }

    function loadBalances() {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            if (xhr.status !== 200) return
            try {
                win.sections = JSON.parse(xhr.responseText)
                const out = []
                for (const sec of win.sections) {
                    out.push({ text: sec.title, header: true })
                    for (const r of sec.rows || []) out.push({ text: r.who + " — " + r.amount, header: false })
                }
                win.lines = out
            } catch (e) { console.error("feed: " + e) }
        }
        xhr.open("GET", win.feed)
        xhr.send()
    }

    // Off the record: no cache, no cookies, no profile directory on disk.
    WebEngineProfile {
        id: webProfile
        offTheRecord: true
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
                    onClicked: { view.reload(); if (win.spendOpen) win.loadBalances() }
                }
                ToolButton {
                    text: win.spendOpen ? "Hide balances" : "Balances"
                    checkable: true
                    checked: win.spendOpen
                    onClicked: {
                        win.spendOpen = !win.spendOpen
                        if (win.spendOpen) win.loadBalances()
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
            Layout.preferredHeight: win.spendOpen ? stripCol.implicitHeight + 12 : 0
            visible: win.spendOpen
            color: palette.alternateBase
            Column {
                id: stripCol
                x: 6
                y: 6
                width: parent.width - 12
                spacing: 2
                Repeater {
                    model: win.lines
                    delegate: Text {
                        width: stripCol.width
                        text: modelData.text
                        elide: Text.ElideRight
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: modelData.header
                        font.underline: modelData.header
                        topPadding: modelData.header ? 4 : 0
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
            }
        }
    }
}
