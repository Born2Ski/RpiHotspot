/*
** RpiHotspot: devices connected to the access point
*/

import QtQuick
import Victron.VenusOS

Page {
	id: root

	property string serviceUid
	property string settingsUid

	// [ { "mac", "ip", "name", "fixed" }, ... ]
	readonly property var clients: {
		try {
			return JSON.parse(clientsItem.value || "[]")
		} catch (e) {
			return []
		}
	}

	VeQuickItem {
		id: clientsItem
		uid: root.serviceUid + "/Clients"
	}

	GradientListView {
		header: SettingsColumn {
			width: parent?.width ?? 0

			ListText {
				text: "No devices connected"
				preferredVisible: root.clients.length === 0
			}

			SettingsListHeader {
				text: "Select a device to give it a fixed IP address"
				preferredVisible: root.clients.length > 0
			}
		}

		model: root.clients

		delegate: ListNavigation {
			text: modelData.name || modelData.mac
			secondaryText: modelData.ip || "--"
			caption: modelData.fixed ? modelData.mac + " (fixed address)" : modelData.mac
			interactive: !modelData.fixed
			onClicked: Global.pageManager.pushPage("qrc:/RpiHotspot_GuiV13/RpiHotspot_PageAddFixed.qml", {
				title: "Fixed IP address",
				settingsUid: root.settingsUid,
				mac: modelData.mac,
				name: modelData.name
			})
		}
	}
}
