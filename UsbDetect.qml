import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    ccWidgetIcon: "usb"
    ccWidgetPrimaryText: "USB Drives"
    ccWidgetSecondaryText: root.hasUsbDrives ? root.usbDrives.length + " connected" : "None"
    ccWidgetIsActive: root.hasUsbDrives
    ccDetailHeight: 400

    property var usbDrives: []
    property bool hasUsbDrives: usbDrives.length > 0

    property int pollInterval: (pluginData.pollInterval ?? 3) * 1000
    property bool refreshing: false
    property var ejectingDevice: null
    property int contentPadding: Theme.spacingL
    property int cardPadding: Theme.spacingM
    property int sectionSpacing: Theme.spacingM
    property int itemSpacing: Theme.spacingS
    property int heroPadding: Theme.spacingL
    property int tilePadding: Theme.spacingL
    property int metaSpacing: 6
    property color primaryTextColor: Theme.surfaceText || Theme.onSurface
    property color secondaryTextColor: Theme.surfaceVariantText || Theme.onSurfaceVariant
    property color outlineColor: Theme.outline || Theme.withAlpha(Theme.primary, 0.16)
    property color softPrimaryFill: Theme.withAlpha(Theme.primary, 0.14)
    property color softerPrimaryFill: Theme.withAlpha(Theme.primary, 0.08)
    property color elevatedSurface: Theme.surfaceContainerHighest || Theme.surfaceContainerHigh
    property color subtleErrorFill: Theme.withAlpha(Theme.error, 0.12)
    property bool ejectCompleted: false
    property bool hasLoadedOnce: false
    property bool showRefreshIndicator: false
    property string detectOutputBuffer: ""

    Timer {
        id: pollTimer
        interval: root.pollInterval
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: refreshDrives()
    }

    Timer {
        id: refreshIndicatorTimer
        interval: 180
        repeat: false
        onTriggered: {
            if (root.refreshing && root.hasLoadedOnce) {
                root.showRefreshIndicator = true;
            }
        }
    }

    Process {
        id: detectProcess
        command: ["/usr/bin/env", "bash", "-c", "python3 -c \"
import json, subprocess
try:
    l = json.loads(subprocess.run(['lsblk','-J','-o','NAME,SIZE,TYPE,MOUNTPOINT,LABEL,FSTYPE,TRAN','-p'], capture_output=True, text=True).stdout)
except:
    print('[]')
    exit(0)
d = {}
try:
    for x in subprocess.run(['df','-h'], capture_output=True, text=True).stdout.split(chr(10))[1:]:
        p = x.split()
        if len(p) >= 6: d[p[0]] = {'used': p[2], 'avail': p[3], 'usePct': p[4]}
except:
    pass
u = []
for b in l.get('blockdevices', []):
    if b.get('tran') != 'usb': continue
    c = []
    for k in b.get('children', []):
        ch = {'name': k['name'], 'parent': b['name'], 'size': k.get('size',''), 'mountpoint': k.get('mountpoint','') or '', 'label': k.get('label','') or '', 'fstype': k.get('fstype','') or ''}
        if k['name'] in d:
            ch['used'] = d[k['name']]['used']
            ch['avail'] = d[k['name']]['avail']
            ch['usePct'] = d[k['name']]['usePct']
        c.append(ch)
    u.append({'name': b['name'], 'size': b.get('size',''), 'children': c, 'count': len(c)})
print(json.dumps(u))
        \""]
        running: false
        stdout: SplitParser {
            onRead: data => {
                root.detectOutputBuffer += data;
            }
        }
        onExited: (code, status) => {
            if (code === 0) {
                const raw = root.detectOutputBuffer.trim();
                if (raw.length > 0) {
                    try {
                        const parsed = JSON.parse(raw);
                        const nextState = JSON.stringify(parsed);
                        const currentState = JSON.stringify(root.usbDrives);
                        if (nextState !== currentState) {
                            root.usbDrives = parsed;
                        }
                        root.hasLoadedOnce = true;
                    } catch (e) {
                    }
                }
            }
            root.detectOutputBuffer = "";
            root.refreshing = false;
            root.showRefreshIndicator = false;
        }
    }

    Process {
        id: ejectProcess
        command: []
        running: false
        stdout: SplitParser {
            onRead: data => {
                if (root.ejectCompleted) return;
                const msg = data.trim();
                if (msg.includes("__UNMOUNTED_ONLY__")) {
                    root.ejectCompleted = true;
                    ToastService.showInfo("Drive unmounted. Safe to remove.");
                    root.ejectingDevice = null;
                    refreshDrives();
                } else if (msg.includes("successfully") || msg.includes("unmounted") || msg.includes("powered off")) {
                    root.ejectCompleted = true;
                    ToastService.showSuccess("Drive ejected successfully");
                    root.ejectingDevice = null;
                    refreshDrives();
                } else if (msg.includes("not mounted")) {
                    root.ejectCompleted = true;
                    ToastService.showInfo("Drive already ejected");
                    root.ejectingDevice = null;
                    refreshDrives();
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0) {
                ToastService.showError("Failed to eject drive");
                root.ejectingDevice = null;
            } else if (!root.ejectCompleted) {
                ToastService.showSuccess("Drive ejected successfully");
                root.ejectingDevice = null;
                refreshDrives();
            }
            root.ejectCompleted = false;
        }
    }

    function refreshDrives() {
        if (root.refreshing) return;
        root.refreshing = true;
        root.showRefreshIndicator = false;
        root.detectOutputBuffer = "";
        refreshIndicatorTimer.restart();
        detectProcess.running = true;
    }

    function ejectDrive(partitionName, parentDevice) {
        root.ejectingDevice = partitionName;
        root.ejectCompleted = false;
        ejectProcess.command = ["/usr/bin/env", "bash", "-c", "python3 - \"$1\" \"$2\" <<'PY'\nimport json, subprocess, sys\npart = sys.argv[1]\ndisk = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else part\n\ndef run(cmd):\n    r = subprocess.run(cmd, capture_output=True, text=True)\n    out = ((r.stdout or '') + (r.stderr or '')).strip()\n    if out:\n        print(out)\n    return r.returncode, out.lower()\n\nmounted_parts = []\ntry:\n    info = json.loads(subprocess.run(['lsblk', '-J', '-o', 'NAME,MOUNTPOINT', '-p', disk], capture_output=True, text=True).stdout)\n    for dev in info.get('blockdevices', []):\n        for child in dev.get('children', []) or []:\n            if child.get('mountpoint'):\n                mounted_parts.append(child['name'])\nexcept Exception:\n    pass\n\nif not mounted_parts:\n    mounted_parts = [part]\n\nfor dev in mounted_parts:\n    code, out = run(['udisksctl', 'unmount', '-b', dev])\n    if code != 0 and 'not mounted' not in out:\n        sys.exit(code or 1)\n\npower_code, power_out = run(['udisksctl', 'power-off', '-b', disk])\nif power_code == 0:\n    sys.exit(0)\n\nprint('__UNMOUNTED_ONLY__')\nsys.exit(0)\nPY", "bash", partitionName, parentDevice || ""];
        ejectProcess.running = true;
    }

    horizontalBarPill: root.hasUsbDrives ? horizontalPillComponent : null
    verticalBarPill: root.hasUsbDrives ? verticalPillComponent : null

    Component {
        id: horizontalPillComponent

        Item {
            implicitWidth: 22
            implicitHeight: 22
            width: 22
            height: 22

            Behavior on width {
                NumberAnimation { duration: 200; easing.type: Easing.OutQuad }
            }

            Rectangle {
                anchors.centerIn: parent
                width: 20
                height: 20
                radius: 10
                color: root.softerPrimaryFill

                DankIcon {
                    name: "usb"
                    size: Theme.barIconSize(root.barThickness, -2)
                    color: Theme.widgetIconColor
                    anchors.centerIn: parent
                }
            }
        }
    }

    Component {
        id: verticalPillComponent

        Item {
            implicitWidth: 24
            implicitHeight: 24
            width: 24
            height: 24

            Behavior on width {
                NumberAnimation { duration: 200; easing.type: Easing.OutQuad }
            }

            DankIcon {
                name: "usb"
                size: Theme.barIconSize(root.barThickness, -2)
                color: Theme.widgetIconColor
                anchors.centerIn: parent
            }
        }
    }

    popoutContent: Component {
        PopoutComponent {
            id: popout
            headerText: "USB Drives"
            detailsText: root.hasUsbDrives ? root.usbDrives.length + " connected" : "No drives detected"
            showCloseButton: true

            Column {
                width: parent.width
                spacing: root.sectionSpacing
                leftPadding: root.contentPadding
                rightPadding: root.contentPadding
                topPadding: root.contentPadding
                bottomPadding: root.contentPadding

                Rectangle {
                    width: parent.width - root.contentPadding * 2
                    height: 84
                    radius: Theme.cornerRadius + 6
                    color: root.elevatedSurface

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: root.heroPadding
                        spacing: Theme.spacingL

                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 44
                            radius: 14
                            color: Theme.withAlpha(Theme.primary, 0.24)

                            DankIcon {
                                anchors.centerIn: parent
                                name: root.refreshing ? "refresh" : (root.hasUsbDrives ? "usb" : "usb_off")
                                size: 18
                                color: root.refreshing ? Theme.primary : root.primaryTextColor

                                NumberAnimation on rotation {
                                    from: 0; to: 360
                                    duration: 1000
                                    loops: Animation.Infinite
                                    running: root.refreshing
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: root.metaSpacing

                            Text {
                                text: root.refreshing
                                    ? "Scanning for USB drives"
                                    : (root.hasUsbDrives ? "USB storage available" : "No USB drives connected")
                                color: root.primaryTextColor
                                font.pixelSize: Math.round(Theme.fontSize + 1)
                                font.weight: Font.DemiBold
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }

                            Text {
                                text: root.refreshing
                                    ? "Checking connected devices and mount status."
                                    : (root.hasUsbDrives
                                        ? "Safely review, monitor, and eject connected storage."
                                        : "Insert a USB drive and it will show up here automatically.")
                                color: root.secondaryTextColor
                                font.pixelSize: Math.round(Theme.fontSize - 2)
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width - root.contentPadding * 2
                    height: 52
                    radius: Theme.cornerRadius
                    color: Theme.surfaceContainerHighest || Theme.surfaceContainerHigh
                    visible: root.showRefreshIndicator

                    Row {
                        spacing: Theme.spacingM
                        anchors.centerIn: parent

                        DankIcon {
                            name: "refresh"
                            size: 20
                            color: Theme.primary

                            NumberAnimation on rotation {
                                from: 0; to: 360
                                duration: 1000
                                loops: Animation.Infinite
                                running: root.refreshing
                            }
                        }

                        Text {
                            text: "Scanning..."
                            color: root.secondaryTextColor
                            font.pixelSize: Math.round(Theme.fontSize - 1)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }

                Repeater {
                    model: root.usbDrives

                    Column {
                        width: parent.width - root.contentPadding * 2
                        spacing: Theme.spacingS

                        RowLayout {
                            width: parent.width
                            spacing: Theme.spacingM

                            Text {
                                text: modelData.name.split('/').pop() || "USB Device"
                                color: root.primaryTextColor
                                font.pixelSize: Math.round(Theme.fontSize)
                                font.weight: Font.DemiBold
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: deviceCountLabel.implicitWidth + Theme.spacingM
                                implicitHeight: 26
                                radius: 13
                                color: root.softPrimaryFill

                                Text {
                                    id: deviceCountLabel
                                    anchors.centerIn: parent
                                    text: modelData.count === 1 ? "1 volume" : modelData.count + " volumes"
                                    color: Theme.primary
                                    font.pixelSize: Math.round(Theme.fontSize - 3)
                                    font.weight: Font.Medium
                                }
                            }
                        }

                        Repeater {
                            model: modelData.children

                            Rectangle {
                                width: parent.width
                                height: 104
                                radius: Theme.cornerRadius + 4
                                color: root.elevatedSurface

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: root.tilePadding
                                    spacing: Theme.spacingL

                                    Rectangle {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.preferredWidth: 42
                                        Layout.preferredHeight: 42
                                        radius: 13
                                        color: Theme.withAlpha(Theme.primary, 0.24)

                                        DankIcon {
                                            name: "storage"
                                            size: 20
                                            color: Theme.primary
                                            anchors.centerIn: parent
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: root.metaSpacing

                                        Text {
                                            text: modelData.label
                                                ? modelData.label
                                                : (modelData.name.split('/').pop() || "USB Drive")
                                            color: root.primaryTextColor
                                            font.pixelSize: Math.round(Theme.fontSize)
                                            font.weight: Font.Bold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: modelData.mountpoint
                                                ? "Mounted at " + modelData.mountpoint
                                                : "Not mounted"
                                            color: modelData.mountpoint
                                                ? root.secondaryTextColor
                                                : "#f3b2ac"
                                            font.pixelSize: Math.round(Theme.fontSize - 3)
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: modelData.fstype
                                                ? modelData.fstype.toUpperCase() + "  ·  " + modelData.size
                                                : modelData.size
                                            color: root.secondaryTextColor
                                            font.pixelSize: Math.round(Theme.fontSize - 3)
                                            Layout.fillWidth: true
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: root.metaSpacing
                                        visible: modelData.mountpoint && modelData.used

                                        Text {
                                            text: modelData.used ? modelData.used + " used · " + modelData.avail + " free" : ""
                                            color: root.secondaryTextColor
                                            font.pixelSize: Math.round(Theme.fontSize - 3)
                                            font.weight: Font.Medium
                                            horizontalAlignment: Text.AlignRight
                                            Layout.fillWidth: true
                                        }

                                        Rectangle {
                                            height: 6
                                            radius: 3
                                            color: Theme.surfaceContainerHigh
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 112

                                            Rectangle {
                                                height: parent.height
                                                radius: 3
                                                color: {
                                                    if (!modelData.usePct) return Theme.primary;
                                                    const pct = parseInt(modelData.usePct);
                                                    if (pct > 90) return Theme.error;
                                                    if (pct > 70) return "#ffdb72";
                                                    return Theme.primary;
                                                }
                                                width: {
                                                    if (!modelData.usePct) return 0;
                                                    return parent.width * (parseInt(modelData.usePct) / 100);
                                                }
                                            }
                                        }

                                        Text {
                                            text: modelData.usePct || ""
                                            color: root.secondaryTextColor
                                            font.pixelSize: Math.round(Theme.fontSize - 4)
                                            horizontalAlignment: Text.AlignRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Rectangle {
                                        width: 38
                                        height: 38
                                        radius: 12
                                        color: root.ejectingDevice === modelData.name
                                            ? Theme.withAlpha(Theme.primary, 0.24)
                                            : Theme.withAlpha(Theme.primary, 0.12)
                                        Layout.alignment: Qt.AlignVCenter

                                        DankIcon {
                                            name: root.ejectingDevice === modelData.name ? "refresh" : "eject"
                                            size: 16
                                            color: root.ejectingDevice === modelData.name
                                                ? Theme.primary
                                                : root.primaryTextColor
                                            anchors.centerIn: parent

                                            NumberAnimation on rotation {
                                                from: 0; to: 360
                                                duration: 1000
                                                loops: Animation.Infinite
                                                running: root.ejectingDevice === modelData.name
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            enabled: root.ejectingDevice === null
                                            onClicked: root.ejectDrive(modelData.name, modelData.parent)

                                            HoverHandler {
                                                cursorShape: Qt.PointingHandCursor
                                                onHoveredChanged: {
                                                    parent.color = hovered
                                                        ? Theme.withAlpha(Theme.primary, 0.2)
                                                        : (root.ejectingDevice === modelData.name
                                                            ? Theme.withAlpha(Theme.primary, 0.24)
                                                            : Theme.withAlpha(Theme.primary, 0.12));
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width - root.contentPadding * 2
                    height: 72
                    radius: Theme.cornerRadius + 2
                    color: Theme.surfaceContainerHigh
                    visible: !root.hasUsbDrives

                    Row {
                        spacing: Theme.spacingL
                        anchors.centerIn: parent

                        DankIcon {
                            name: "usb_off"
                            size: 20
                            color: root.secondaryTextColor
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: "No USB drives detected"
                            color: root.secondaryTextColor
                            font.pixelSize: Math.round(Theme.fontSize - 1)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }

                Item {
                    width: 1
                    height: Theme.spacingS
                }
            }
        }
    }

    ccDetailContent: Component {
        ScrollView {
            clip: true

            Column {
                width: parent.width
                spacing: root.sectionSpacing
                leftPadding: root.contentPadding
                rightPadding: root.contentPadding
                topPadding: root.contentPadding
                bottomPadding: root.contentPadding

                Rectangle {
                    width: parent.width - root.contentPadding * 2
                    radius: Theme.cornerRadius + 4
                    color: Theme.surfaceContainerHigh
                    border.color: root.outlineColor
                    border.width: 1
                    height: detailsColumn.implicitHeight + root.cardPadding * 2

                    Column {
                        id: detailsColumn
                        x: root.cardPadding
                        y: root.cardPadding
                        width: parent.width - root.cardPadding * 2
                        spacing: root.sectionSpacing

                        Column {
                            width: parent.width
                            spacing: 6

                            Text {
                                text: "USB Drive Detector"
                                color: root.primaryTextColor
                                font.pixelSize: Math.round(Theme.fontSize + 3)
                                font.weight: Font.Bold
                            }

                            Text {
                                text: "Connected drives appear automatically, with quick status and safe-eject actions."
                                color: root.secondaryTextColor
                                font.pixelSize: Math.round(Theme.fontSize - 1)
                                wrapMode: Text.WordWrap
                                width: parent.width
                            }
                        }

                        RowLayout {
                            width: parent.width
                            spacing: Theme.spacingM

                            Repeater {
                                model: [
                                    {
                                        label: "Poll interval",
                                        value: root.pollInterval / 1000 + "s",
                                        accent: root.primaryTextColor
                                    },
                                    {
                                        label: "Status",
                                        value: root.refreshing ? "Scanning" : "Idle",
                                        accent: root.refreshing ? Theme.primary : root.primaryTextColor
                                    },
                                    {
                                        label: "Drives found",
                                        value: String(root.usbDrives.length),
                                        accent: root.hasUsbDrives ? Theme.primary : root.primaryTextColor
                                    }
                                ]

                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 76
                                    radius: Theme.cornerRadius
                                    color: Theme.surfaceContainerHighest || Theme.surfaceContainerHigh
                                    border.width: 1
                                    border.color: Theme.withAlpha(root.outlineColor, 0.55)

                                    Column {
                                        anchors.fill: parent
                                        anchors.margins: root.cardPadding
                                        spacing: 6

                                        Text {
                                            text: modelData.label
                                            color: root.secondaryTextColor
                                            font.pixelSize: Math.round(Theme.fontSize - 3)
                                        }

                                        Text {
                                            text: modelData.value
                                            color: modelData.accent
                                            font.pixelSize: Math.round(Theme.fontSize + 1)
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
