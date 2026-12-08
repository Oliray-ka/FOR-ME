import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support

// Route lock-screen requests through an OliOS bridge. It delegates to the real
// Caelestia IPC when the full shell exists, and provides empty data in standalone mode.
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
