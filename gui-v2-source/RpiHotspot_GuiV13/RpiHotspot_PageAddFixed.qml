/*
** RpiHotspot: add or change the fixed IP address of a device
**
** An entry with the same MAC address is replaced.
*/

import QtQuick
import Victron.VenusOS

Page {
	id: root

	property string settingsUid
	property string mac
	property string name

	readonly property var entries: fixedAddresses.value
			? fixedAddresses.value.split(";").filter(entry => entry.trim().length > 0)
			: []

	function normalizedMac(text) {
		return text.trim().toLowerCase().replace(/-/g, ":")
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
		const candidates = []
		for (let i = 201; i <= 254; ++i) {
			candidates.push(i)
		}
		for (let i = 2; i <= 9; ++i) {
			candidates.push(i)
		}
		for (const i of candidates) {
			if (macUsing("172.24.24." + i) === "") {
				return "172.24.24." + i
			}
		}
		return ""
	}

	VeQuickItem {
		id: fixedAddresses
		uid: root.settingsUid + "/FixedAddresses"
	}

	GradientListView {
		model: VisibleItemModel {
			ListTextField {
				id: macField

				text: "MAC address"
				secondaryText: root.mac
				placeholderText: "00:00:00:00:00:00"
				writeAccessLevel: VenusOS.User_AccessType_User
				validateInput: function() {
					const mac = root.normalizedMac(secondaryText)
					if (!/^([0-9a-f]{2}:){5}[0-9a-f]{2}$/.test(mac)) {
						return Utils.validationResult(VenusOS.InputValidation_Result_Error,
							"'%1' is not a valid MAC address.".arg(secondaryText.trim()))
					}
					return Utils.validationResult(VenusOS.InputValidation_Result_OK, "", mac)
				}
				saveInput: function() {}
			}

			ListIpAddressField {
				id: ipField

				caption: "Use 172.24.24.2 - 172.24.24.9 or 172.24.24.201 - 172.24.24.254. The other addresses are given to devices without a fixed address."
				secondaryText: root.freeAddress()
				writeAccessLevel: VenusOS.User_AccessType_User
				validateInput: function() {
					const ip = secondaryText.trim()
					if (!/^172\.24\.24\.([2-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-4])$/.test(ip)) {
						return Utils.validationResult(VenusOS.InputValidation_Result_Error,
							"Use an address from 172.24.24.2 to 172.24.24.254.")
					}
					const usedBy = root.macUsing(ip)
					if (usedBy !== "" && usedBy !== root.normalizedMac(macField.secondaryText)) {
						return Utils.validationResult(VenusOS.InputValidation_Result_Error,
							"%1 is already used by %2.".arg(ip).arg(usedBy))
					}
					return Utils.validationResult(VenusOS.InputValidation_Result_OK, "", ip)
				}
				saveInput: function() {}
			}

			ListTextField {
				id: nameField

				text: "Name"
				caption: "Optional. Letters, digits and '-'."
				secondaryText: root.name
				placeholderText: "afterburner"
				maximumLength: 63
				writeAccessLevel: VenusOS.User_AccessType_User
				validateInput: function() {
					const name = secondaryText.trim()
					if (name.length > 0 && !/^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(name)) {
						return Utils.validationResult(VenusOS.InputValidation_Result_Error,
							"'%1' is not a valid name. Use letters, digits and '-'.".arg(name))
					}
					return Utils.validationResult(VenusOS.InputValidation_Result_OK, "", name)
				}
				saveInput: function() {}
			}

			ListButton {
				secondaryText: "Save"
				writeAccessLevel: VenusOS.User_AccessType_User
				onClicked: {
					const fields = [macField, ipField, nameField]
					for (let i = 0; i < fields.length; ++i) {
						if (fields[i].runValidation(VenusOS.InputValidation_ValidateAndSave) !== VenusOS.InputValidation_Result_OK) {
							return
						}
					}

					const mac = root.normalizedMac(macField.secondaryText)
					const entry = [mac, ipField.secondaryText.trim(), nameField.secondaryText.trim()]
							.filter(field => field.length > 0)
							.join(",")
					const list = root.entries.filter(e => root.normalizedMac(e.split(",")[0]) !== mac)
					list.push(entry)
					fixedAddresses.setValue(list.join(";"))

					Global.showToastNotification(VenusOS.Notification_Info,
						"The device gets this address the next time it connects.", 5000)
					Global.pageManager.popPage()
				}
			}
		}
	}
}
