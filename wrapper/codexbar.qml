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
        view.url = win.base
    }

    WebEngineProfile {
        id: webProfile
        offTheRecord: true
    }

    header: ToolBar {
        RowLayout {
            anchors.fill: parent
            spacing: 4
            ToolButton {
                text: "Reload"
                onClicked: view.reload()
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
