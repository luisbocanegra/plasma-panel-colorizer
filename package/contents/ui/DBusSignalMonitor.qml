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

    function start() {
        if (!enabled || shuttingDown || runCommand.connectedSources.includes(monitorCmd))
            return;

        runCommand.exec(monitorCmd, output => {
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
        root.enabledChanged.connect(() => root.start());
    }

    Connections {
        target: Qt.application
        function onAboutToQuit() {
            root.shuttingDown = true;
        }
    }
}
