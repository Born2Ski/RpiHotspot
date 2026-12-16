/*
** RpiHotspot: devices connected to the access point
**
** Selecting a device without a fixed address opens the page to give it one.
*/

import QtQuick
import Victron.GuiPlugins

PluginPage {
	id: root

	// [{ mac, ip, name, fixed }]
	readonly property var clients: {
		try {
			return JSON.parse(clientsItem.value || "[]")
		} catch (e) {
			return []
		}
	}

	title: "Connected devices"

	PluginDataItem {
		id: clientsItem
		serviceType: "rpihotspot"
		path: "/Clients"
	}

	PluginModelListView {
		model: root.clients

		header: PluginPrimaryListLabel {
			text: "No devices connected"
			preferredVisible: root.clients.length === 0
		}

		delegate: PluginListNavigation {
			required property var modelData

			text: modelData.name || modelData.mac
			secondaryText: modelData.ip || "--"
			caption: modelData.fixed ? modelData.mac + " (fixed address)" : modelData.mac
			interactive: !modelData.fixed
			pageUrl: Qt.resolvedUrl("RpiHotspot_PageAddFixed.qml")
			pageProperties: ({ mac: modelData.mac, name: modelData.name })
		}
	}
}
