import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support

// The standalone OliOS greeter has no Caelestia Quickshell process.
// This adapter keeps the upstream card API stable and routes requests to a
// harmless local responder that returns empty media/notification snapshots.
Plasma5Support.DataSource {
    id: root

    readonly property string ipcBin: "/usr/bin/olios-caelestia-shell-ipc"

    signal replied(string output)

    engine: "executable"
    connectedSources: []

    function send(request: string): void {
        connectSource(root.ipcBin + " call " + request);
    }

    onNewData: (source, data) => {
        disconnectSource(source);
        root.replied(data["stdout"] || "");
    }
}
