/*
** RpiHotspot: fixed IP addresses of the access point clients
**
** /Settings/RpiHotspot/FixedAddresses: "mac,ip[,name];mac,ip[,name];..."
*/

import QtQuick
import Victron.VenusOS

Page {
	id: root

	property string settingsUid

	readonly property var entries: fixedAddresses.value
			? fixedAddresses.value.split(";").filter(entry => entry.trim().length > 0)
			: []

	VeQuickItem {
		id: fixedAddresses
		uid: root.settingsUid + "/FixedAddresses"
	}

	GradientListView {
		header: SettingsColumn {
			width: parent?.width ?? 0

			ListNavigation {
				text: "Add fixed IP address"
				iconSource: "qrc:/images/icon_plus_32.svg"
				iconColor: Theme.color_brand ?? Theme.color_ok // gui-v2 v1.4 ?? v1.3
				hasSubMenu: false
				onClicked: Global.pageManager.pushPage("qrc:/RpiHotspot/RpiHotspot_PageAddFixed.qml", {
					title: text,
					settingsUid: root.settingsUid
				})
			}

			SettingsListHeader {
				text: "Select an address to remove it"
				preferredVisible: root.entries.length > 0
			}
		}

		model: root.entries

		delegate: ListNavigation {
			readonly property var fields: modelData.split(",").map(field => field.trim())

			// name and MAC address on two lines
			text: fields[2] ? fields[2] + "\n" + fields[0] : fields[0]
			secondaryText: fields[1] || ""
			iconSource: "qrc:/images/icon_minus_32.svg"
			iconColor: Theme.color_brand ?? Theme.color_ok // gui-v2 v1.4 ?? v1.3
			hasSubMenu: false
			onClicked: Global.dialogLayer.open(removeDialog, {
				entry: modelData,
				description: "%1 (%2)".arg(fields[1] || "").arg(fields[2] || fields[0])
			})
		}
	}

	Component {
		id: removeDialog

		ModalWarningDialog {
			property string entry

			title: "Remove fixed IP address?"
			dialogDoneOptions: VenusOS.ModalDialog_DoneOptions_OkAndCancel
			icon.color: Theme.color_orange
			acceptText: CommonWords.remove

			onAccepted: fixedAddresses.setValue(root.entries.filter(e => e !== entry).join(";"))
		}
	}
}
