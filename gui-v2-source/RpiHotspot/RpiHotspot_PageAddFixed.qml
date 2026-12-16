/*
** RpiHotspot: add or change the fixed IP address of a device
**
** An entry with the same MAC address is replaced. A plugin page can't close
** itself, so after saving it shows that the address is saved.
*/

import QtQuick
import Victron.GuiPlugins

PluginPage {
	id: root

	property string mac
	property string name

	readonly property var entries: fixedAddresses.value
			? fixedAddresses.value.split(";").filter(entry => entry.trim().length > 0)
			: []

	readonly property string newMac: normalizedMac(macField.secondaryText)
	readonly property string newIp: ipField.secondaryText.trim()
	readonly property string newName: nameField.secondaryText.trim()
	readonly property string newEntry: [newMac, newIp, newName].filter(field => field.length > 0).join(",")
	readonly property bool saved: entries.includes(newEntry)

	// what is wrong with the input, empty if it can be saved
	readonly property string problem: {
		if (!fixedAddresses.valid) {
			return "The settings are not available."
		} else if (newMac === "") {
			return "Enter the MAC address of the device."
		} else if (!/^([0-9a-f]{2}:){5}[0-9a-f]{2}$/.test(newMac)) {
			return "'%1' is not a valid MAC address.".arg(newMac)
		} else if (!/^172\.24\.24\.([2-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-4])$/.test(newIp)) {
			return "Use an IP address from 172.24.24.2 to 172.24.24.254."
		} else if (newName !== "" && !/^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(newName)) {
			return "'%1' is not a valid name. Use letters, digits and '-'.".arg(newName)
		}
		const usedBy = macUsing(newIp)
		if (usedBy !== "" && usedBy !== newMac) {
			return "%1 is already used by %2.".arg(newIp).arg(usedBy)
		}
		return ""
	}

	function normalizedMac(string) {
		return string.trim().toLowerCase().replace(/-/g, ":")
	}

	// MAC address of the entry that uses ip, empty if none
	function macUsing(ip) {
		for (const entry of entries) {
			const fields = entry.split(",").map(field => field.trim())
			if (fields[1] === ip) {
				return normalizedMac(fields[0])
			}
		}
		return ""
	}

	// first address outside the range for devices without a fixed address
	function freeAddress() {
		for (let i = 201; i !== 10; i = i === 254 ? 2 : i + 1) {
			if (macUsing("172.24.24." + i) === "") {
				return "172.24.24." + i
			}
		}
		return ""
	}

	// Once, when the fixed addresses are known. Not a binding: that would change
	// the address again after saving it.
	function suggestAddress() {
		if (fixedAddresses.valid && ipField.secondaryText === "") {
			ipField.secondaryText = freeAddress()
		}
	}

	function save() {
		const list = entries.filter(entry => normalizedMac(entry.split(",")[0]) !== newMac)
		list.push(newEntry)
		fixedAddresses.setValue(list.join(";"))
	}

	title: "Add fixed IP address"

	Component.onCompleted: suggestAddress()

	PluginDataItem {
		id: fixedAddresses
		serviceType: "settings"
		path: "/Settings/RpiHotspot/FixedAddresses"
		onValidChanged: root.suggestAddress()
	}

	PluginItemListView {
		PluginListTextField {
			id: macField

			text: "MAC address"
			secondaryText: root.mac
			placeholderText: "00:00:00:00:00:00"
			maximumLength: 17
			writeAccessLevel: PluginAccessLevel.User
		}

		PluginListTextField {
			id: ipField

			text: "IP address"
			caption: "Use 172.24.24.2 - 172.24.24.9 or 172.24.24.201 - 172.24.24.254. The other addresses are given to devices without a fixed address."
			secondaryText: ""
			maximumLength: 15
			writeAccessLevel: PluginAccessLevel.User
		}

		PluginListTextField {
			id: nameField

			text: "Name"
			caption: "Optional. Letters, digits and '-'."
			secondaryText: root.name
			placeholderText: "afterburner"
			maximumLength: 63
			writeAccessLevel: PluginAccessLevel.User
		}

		PluginListButton {
			text: root.saved ? "Saved" : "Fixed IP address"
			caption: root.saved ? "The device gets this address the next time it connects." : root.problem
			secondaryText: "Save"
			interactive: !root.saved && root.problem === ""
			writeAccessLevel: PluginAccessLevel.User
			onClicked: root.save()
		}
	}
}
