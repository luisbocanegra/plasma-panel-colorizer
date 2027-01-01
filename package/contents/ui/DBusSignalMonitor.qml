pragma ComponentBehavior: Bound
pragma ValueTypeBehavior: Addressable

import QtQuick
import "code/utils.js" as Utils

Item {
    id: root
    property bool enabled: false
    property string busType: "session"
    property string service: ""
    property string path: ""
    property string iface: service
    property string method: ""
    property bool shuttingDown: false
    property string controlId: ""

    readonly property string toolsDir: Qt.resolvedUrl("./tools").toString().substring(7) + "/"
    readonly property string dbusMessageTool: toolsDir + "gdbus_get_signal.sh"
    readonly property string monitorCmd: `"${dbusMessageTool}" ${busType} ${service} ${iface} ${path} ${method}`

    signal signalReceived(message: string)

    function getMessage(rawOutput) {
        let [path, interfaceAndMember, ...message] = rawOutput.split(" ");

        return message.join(" ").replace(/^\([']?/, "") // starting ( or ('
        .replace(/[']?,\)$/, ""); // ending ,) or ',)
    }

    RunCommand {
        id: runCommand
    }

    RunCommand {
        id: stopCommand
    }

    Timer {
        // Give the service a chance to release its name first.
        interval: 250
        running: !root.enabled && !root.shuttingDown && runCommand.connectedSources.length > 0
        onTriggered: {
            if (root.enabled || root.shuttingDown)
                return;

            if (root.controlId) {
                const idToStop = root.controlId;
                stopCommand.exec(`"${root.dbusMessageTool}" --stop ${idToStop}`, output => {
                    if (output.exitCode !== 0 && !root.enabled && root.controlId === idToStop)
                        root.disconnectMonitor();
                });
                return;
            }
            root.disconnectMonitor();
        }
    }

    function disconnectMonitor() {
        const commands = [...runCommand.connectedSources];
        for (const command of commands)
            runCommand.exit(command);
    }

    // Older Plasma versions can still use gdbus without the QML D-Bus module.
    Loader {
        id: watcher
        active: root.enabled && !root.shuttingDown
        source: "DBusNameWatcher.qml"
        onLoaded: {
            item.systemBus = Qt.binding(() => root.busType === "system");
            item.watchedService = Qt.binding(() => root.service);
        }
    }

    readonly property bool canMonitor: enabled && !shuttingDown && (watcher.status === Loader.Error || watcher.item?.registered === true)

    function start() {
        if (!canMonitor || runCommand.connectedSources.length > 0)
            return;

        controlId = watcher.status === Loader.Error ? Date.now().toString(36) + Math.random().toString(36).slice(2) : "";
        const command = controlId ? `${monitorCmd} --control ${controlId}` : `${monitorCmd} --require-owner`;
        runCommand.exec(command, output => {
            if (!root.enabled || root.shuttingDown)
                return;

            if (output.exitCode === 0)
                root.signalReceived(root.getMessage(output.stdout.trim()));

            // Let RunCommand disconnect the previous source before restarting.
            if (output.exitCode === 0 || output.exitCode === 2)
                Utils.delay(50, () => root.start(), root);
        });
    }

    Component.onCompleted: {
        start();
        root.canMonitorChanged.connect(() => root.start());
    }

    Connections {
        target: Qt.application
        function onAboutToQuit() {
            root.shuttingDown = true;
        }
    }
}
