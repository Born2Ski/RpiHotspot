/*
** RpiHotspot: fixed IP addresses for chosen devices (DHCP reservations)
**
** /Settings/RpiHotspot/FixedAddresses: "mac,ip[,name];mac,ip[,name];..."
*/

import QtQuick
import Victron.GuiPlugins

PluginPage {
	id: root

	readonly property var entries: fixedAddresses.value
			? fixedAddresses.value.split(";").filter(entry => entry.trim().length > 0)
			: []

	title: "Fixed IP addresses"

	PluginDataItem {
		id: fixedAddresses
		serviceType: "settings"
		path: "/Settings/RpiHotspot/FixedAddresses"
	}

	PluginConfirmationDialog {
		id: removeDialog

		property string entry

		title: "Remove fixed IP address?"
		acceptText: PluginWords.remove
		onAccepted: fixedAddresses.setValue(root.entries.filter(e => e !== entry).join(";"))
	}

	PluginModelListView {
		model: root.entries

		header: PluginListNavigation {
			text: "Add fixed IP address"
			pageUrl: Qt.resolvedUrl("RpiHotspot_PageAddFixed.qml")
		}

		delegate: PluginListButton {
			required property string modelData
			readonly property var fields: modelData.split(",").map(field => field.trim())
			readonly property string ip: fields[1] || ""

			text: fields[2] || fields[0]
			caption: fields[2] ? ip + " - " + fields[0] : ip
			secondaryText: PluginWords.remove
			writeAccessLevel: PluginAccessLevel.User
			onClicked: {
				removeDialog.entry = modelData
				removeDialog.description = "%1 (%2)".arg(ip).arg(text)
				removeDialog.open()
			}
		}
	}
}
