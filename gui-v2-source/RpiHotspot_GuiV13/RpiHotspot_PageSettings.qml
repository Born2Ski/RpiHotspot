/*
** RpiHotspot: Wi-Fi access point of a Raspberry Pi running Venus OS
** Settings / Integrations / UI Plugins / RpiHotspot
**
** The status comes from the RpiHotspot service (com.victronenergy.rpihotspot),
** the settings are in com.victronenergy.settings /Settings/RpiHotspot.
**
** The access point password is /Settings/Services/AccessPointPassword, like on
** the GX devices. It is set here, since the password field of gui-v2 v1.3.22
** to v1.4.6 (Settings / Connectivity / Wi-Fi) doesn't save it. venus-platform restarts
** the access point when it changes.
**
** 2.4 GHz only: the access point must use the channel of the wifi client
** connection, so the RpiHotspot service limits that connection to 2.4 GHz.
**
** These are the pages for gui-v2 v1.3.22 to v1.4.2. Later versions only accept
** plugin pages that use Victron.GuiPlugins, see ../RpiHotspot.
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
	VeQuickItem {
		id: only24
		uid: root.settingsUid + "/Only24GHz"
	}
	VeQuickItem {
		id: hotspotOnly
		uid: root.settingsUid + "/HotspotOnly"
	}
	VeQuickItem {
		id: uplinkChannel
		uid: root.serviceUid + "/UplinkChannel"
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

			ListSwitch {
				text: "Hotspot only"
				caption: hotspotOnly.value === 1 && (accessPoint.value !== 1 || !root.passwordValid)
					? "No effect now: the access point must be on and have a password."
					: "The hotspot stays on. This device doesn't connect to other Wi-Fi networks."
				checked: hotspotOnly.value === 1
				preferredVisible: hotspotOnly.valid
				writeAccessLevel: VenusOS.User_AccessType_User
				onClicked: {
					if (checked) {
						hotspotOnly.setValue(0)
					} else {
						Global.dialogLayer.open(confirmHotspotOnlyDialog)
					}
				}
			}

			ListTextField {
				text: "Password"
				dataItem.uid: apPassword.uid
				caption: "8 to 63 characters. Devices need it to connect to the access point."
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
					} else if (apState.value !== 1 && hotspotOnly.value !== 1 && only24.value === 1 && uplinkChannel.value > 14) {
						return "Waiting for a 2.4 GHz Wi-Fi connection"
					} else if (apState.value !== 1) {
						return "Starting"
					}
					return (hotspotOnly.value === 1 ? "On, channel %1 (hotspot only)" : "On, channel %1").arg(apChannel.value)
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
				onClicked: Global.pageManager.pushPage("qrc:/RpiHotspot_GuiV13/RpiHotspot_PageClients.qml", {
					title: text,
					serviceUid: root.serviceUid,
					settingsUid: root.settingsUid
				})
			}

			ListNavigation {
				text: "Fixed IP addresses"
				secondaryText: root.fixedCount
				onClicked: Global.pageManager.pushPage("qrc:/RpiHotspot_GuiV13/RpiHotspot_PageFixedAddresses.qml", {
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
				text: "2.4 GHz only"
				caption: "This device only connects to Wi-Fi networks on 2.4 GHz, so the access point is always on 2.4 GHz. A Wi-Fi network that is only on 5 GHz can't be used."
				checked: only24.value === 1
				preferredVisible: only24.valid
				writeAccessLevel: VenusOS.User_AccessType_User
				onClicked: {
					if (checked) {
						only24.setValue(0)
					} else {
						Global.dialogLayer.open(confirmOnly24Dialog)
					}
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
		id: confirmOnly24Dialog

		ModalWarningDialog {
			dialogDoneOptions: VenusOS.ModalDialog_DoneOptions_OkAndCancel
			title: "Use 2.4 GHz only?"
			description: "If this device is connected to a Wi-Fi network on 5 GHz, it reconnects on 2.4 GHz. If the network isn't available on 2.4 GHz, this device loses its Wi-Fi connection."
			onAccepted: only24.setValue(1)
		}
	}

	Component {
		id: confirmHotspotOnlyDialog

		ModalWarningDialog {
			dialogDoneOptions: VenusOS.ModalDialog_DoneOptions_OkAndCancel
			title: "Use the hotspot only?"
			description: "This device disconnects from its Wi-Fi network and doesn't connect to other networks. Without Ethernet it has no internet connection, and it can only be reached through the access point, at 172.24.24.1."
			onAccepted: hotspotOnly.setValue(1)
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
