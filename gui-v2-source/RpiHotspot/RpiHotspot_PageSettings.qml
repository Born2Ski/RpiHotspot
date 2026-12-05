/*
** RpiHotspot: Wi-Fi access point of a Raspberry Pi running Venus OS
** Settings / Integrations / UI Plugins / RpiHotspot
**
** The status comes from the RpiHotspot service (com.victronenergy.rpihotspot),
** the settings are in com.victronenergy.settings /Settings/RpiHotspot.
**
** The access point password is /Settings/Services/AccessPointPassword, like on
** the GX devices. It is set here, since the password field of gui-v2 v1.3.22
** (Settings / Connectivity / Wi-Fi) doesn't save it. venus-platform restarts
** the access point when it changes.
*/

import QtQuick
import Victron.VenusOS

Page {
	id: root

	readonly property string settingsUid: Global.systemSettings.serviceUid + "/Settings/RpiHotspot"
	readonly property string serviceUid: BackendConnection.serviceUidForType("rpihotspot")
	readonly property bool passwordValid: validPassword(apPassword.value || "")
	readonly property int fixedCount: fixedAddresses.value
			? fixedAddresses.value.split(";").filter(entry => entry.trim().length > 0).length
			: 0

	// WPA2 passphrase: 8 to 63 characters, as checked by hostapd-run
	function validPassword(text) {
		return text.length >= 8 && text.length <= 63
	}

	// number of bytes of a string in UTF-8: a network name can have at most 32
	function utf8Length(text) {
		let length = 0
		for (let i = 0; i < text.length; ++i) {
			const code = text.charCodeAt(i)
			if (code < 0x80) {
				length += 1
			} else if (code < 0x800) {
				length += 2
			} else if (code >= 0xd800 && code < 0xdc00) {
				length += 4 // surrogate pair
				++i
			} else {
				length += 3
			}
		}
		return length
	}

	VeQuickItem {
		id: accessPoint
		uid: Global.venusPlatform.serviceUid + "/Services/AccessPoint/Enabled"
	}
	VeQuickItem {
		id: apPassword
		uid: Global.systemSettings.serviceUid + "/Settings/Services/AccessPointPassword"
	}
	VeQuickItem {
		id: apState
		uid: root.serviceUid + "/State"
	}
	VeQuickItem {
		id: apSsid
		uid: root.serviceUid + "/Ssid"
	}
	VeQuickItem {
		id: apChannel
		uid: root.serviceUid + "/Channel"
	}
	VeQuickItem {
		id: defaultSsid
		uid: root.serviceUid + "/DefaultSsid"
	}
	VeQuickItem {
		id: clientCount
		uid: root.serviceUid + "/ClientCount"
	}
	VeQuickItem {
		id: uplink
		uid: root.serviceUid + "/Uplink"
	}
	VeQuickItem {
		id: fixedAddresses
		uid: root.settingsUid + "/FixedAddresses"
	}

	GradientListView {
		id: settingsListView

		model: VisibleItemModel {
			ListSwitch {
				text: "Access point"
				checked: accessPoint.value === 1
				preferredVisible: accessPoint.valid
				writeAccessLevel: VenusOS.User_AccessType_User
				onClicked: {
					if (checked) {
						Global.dialogLayer.open(confirmOffDialog)
					} else {
						accessPoint.setValue(1)
					}
				}
			}

			ListTextField {
				text: "Password"
				caption: "8 to 63 characters. Devices need it to connect to the access point."
				dataItem.uid: apPassword.uid
				placeholderText: "Enter password"
				maximumLength: 63
				writeAccessLevel: VenusOS.User_AccessType_User
				validateInput: function() {
					if (!root.validPassword(secondaryText)) {
						return Utils.validationResult(VenusOS.InputValidation_Result_Error,
							"The password must have 8 to 63 characters.")
					}
					return Utils.validationResult(VenusOS.InputValidation_Result_OK, "Password saved")
				}
			}

			ListText {
				text: "Status"
				secondaryText: {
					if (!apState.valid) {
						return "RpiHotspot service not running"
					} else if (accessPoint.value !== 1) {
						return "Off"
					} else if (apState.value !== 1 && !root.passwordValid) {
						return "Waiting for a password"
					} else if (apState.value !== 1) {
						return "Starting"
					}
					return "On, channel %1".arg(apChannel.value)
				}
			}

			ListText {
				text: "Network name"
				secondaryText: apSsid.value || ""
				preferredVisible: apState.value === 1
			}

			ListNavigation {
				text: "Connected devices"
				secondaryText: clientCount.valid ? clientCount.value : "--"
				onClicked: Global.pageManager.pushPage("qrc:/RpiHotspot/RpiHotspot_PageClients.qml", {
					title: text,
					serviceUid: root.serviceUid,
					settingsUid: root.settingsUid
				})
			}

			ListNavigation {
				text: "Fixed IP addresses"
				secondaryText: root.fixedCount
				onClicked: Global.pageManager.pushPage("qrc:/RpiHotspot/RpiHotspot_PageFixedAddresses.qml", {
					title: text,
					settingsUid: root.settingsUid
				})
			}

			SettingsListHeader {
				text: "Changing these settings restarts the access point"
			}

			ListTextField {
				text: "Network name"
				caption: "Leave empty for the default name."
				dataItem.uid: root.settingsUid + "/Ssid"
				placeholderText: defaultSsid.value || ""
				maximumLength: 32
				writeAccessLevel: VenusOS.User_AccessType_User
				validateInput: function() {
					const name = secondaryText.trim()
					if (root.utf8Length(name) > 32) {
						return Utils.validationResult(VenusOS.InputValidation_Result_Error,
							"The network name is too long.")
					}
					return Utils.validationResult(VenusOS.InputValidation_Result_OK, "", name)
				}
				saveInput: function() {
					dataItem.setValue(secondaryText.trim())
				}
			}

			ListRadioButtonGroup {
				text: "Channel"
				caption: "When this device is connected to a Wi-Fi network, the access point always uses the channel of that network."
				dataItem.uid: root.settingsUid + "/Channel"
				writeAccessLevel: VenusOS.User_AccessType_User
				optionModel: {
					const options = [ { display: "Automatic", value: 0 } ]
					for (let channel = 1; channel <= 13; ++channel) {
						options.push({ display: "" + channel, value: channel })
					}
					return options
				}
			}

			ListSwitch {
				text: "Share internet"
				caption: uplink.value
					? "Devices on the access point get internet access through %1.".arg(uplink.value)
					: "Devices on the access point get internet access through this device. It has no internet connection now."
				dataItem.uid: root.settingsUid + "/InternetSharing"
				writeAccessLevel: VenusOS.User_AccessType_User
			}
		}
	}

	Component {
		id: confirmOffDialog

		ModalWarningDialog {
			dialogDoneOptions: VenusOS.ModalDialog_DoneOptions_OkAndCancel
			title: "Switch off the access point?"
			description: "All devices connected to the access point lose their connection."
			onAccepted: accessPoint.setValue(0)
		}
	}
}
