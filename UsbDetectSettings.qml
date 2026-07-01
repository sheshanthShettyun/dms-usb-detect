import Quickshell
import QtQuick
import qs.Common
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: "usbDetect"

    SliderSetting {
        settingKey: "pollInterval"
        label: I18n.tr("Poll Interval")
        description: I18n.tr("How often to check for USB drives (seconds)")
        defaultValue: 3
        minimum: 1
        maximum: 30
        unit: "s"
    }

}
