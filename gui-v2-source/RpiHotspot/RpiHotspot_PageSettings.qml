/*
** RpiHotspot: Wi-Fi access point of a Raspberry Pi running Venus OS
** Settings / Integrations / UI Plugins / RpiHotspot
**
** The status comes from the RpiHotspot service (com.victronenergy.rpihotspot),
** the settings are in com.victronenergy.settings /Settings/RpiHotspot.
**
** The access point password is /Settings/Services/AccessPointPassword, like on
** the GX devices. It is set here, since the password field of gui-v2 v1.3.22
** to v1.4.6 (Settings / Connectivity / Wi-Fi) doesn't save it. venus-platform
** restarts the access point when it changes.
**
** 2.4 GHz only: the access point must use the channel of the wifi client
** connection, so the RpiHotspot service limits that connection to 2.4 GHz.
**
** Hotspot only: the RpiHotspot service keeps the built-in wifi off other
** networks, so the access point never makes way for them.
**
** These are the pages for gui-v2 v1.4.4 and later, they only use
** Victron.GuiPlugins. See ../RpiHotspot_GuiV13 for the older versions.
*/

import QtQuick
import Victron.GuiPlugins

PluginPage {
	id: root

	readonly property string savedPassword: apPassword.value || ""
	readonly property int fixedCount: fixedAddresses.value
			? fixedAddresses.value.split(";").filter(entry => entry.trim().length > 0).length
			: 0

	// WPA2 passphrase: 8 to 63 characters, as checked by hostapd-run
	function validPassword(password) {
		return password.length >= 8 && password.length <= 63
	}

	// number of bytes of a string in UTF-8: a network name can have at most 32
	function utf8Length(string) {
		return encodeURIComponent(string).replace(/%[0-9A-F]{2}/g, "x").length
	}

	title: "RpiHotspot"

	PluginDataItem {
		id: apPassword
		serviceType: "settings"
		path: "/Settings/Services/AccessPointPassword"
	}
	PluginDataItem {
		id: apState
		serviceType: "rpihotspot"
		path: "/State"
	}
	PluginDataItem {
		id: apSsid
		serviceType: "rpihotspot"
		path: "/Ssid"
	}
	PluginDataItem {
		id: apChannel
		serviceType: "rpihotspot"
		path: "/Channel"
	}
	PluginDataItem {
		id: defaultSsid
		serviceType: "rpihotspot"
		path: "/DefaultSsid"
	}
	PluginDataItem {
		id: clientCount
		serviceType: "rpihotspot"
		path: "/ClientCount"
	}
	PluginDataItem {
		id: uplink
		serviceType: "rpihotspot"
		path: "/Uplink"
	}
	PluginDataItem {
		id: uplinkChannel
		serviceType: "rpihotspot"
		path: "/UplinkChannel"
	}
	PluginDataItem {
		id: fixedAddresses
		serviceType: "settings"
		path: "/Settings/RpiHotspot/FixedAddresses"
	}

	PluginConfirmationDialog {
		id: offDialog

		title: "Switch off the access point?"
		description: "All devices connected to the access point lose their connection."
		onAccepted: accessPointSwitch.dataItem.setValue(0)
	}

	PluginConfirmationDialog {
		id: only24Dialog

		title: "Use 2.4 GHz only?"
		description: "If this device is connected to a Wi-Fi network on 5 GHz, it reconnects on 2.4 GHz. If the network isn't available on 2.4 GHz, this device loses its Wi-Fi connection."
		onAccepted: only24Switch.dataItem.setValue(1)
	}

	PluginConfirmationDialog {
		id: hotspotOnlyDialog

		title: "Use the hotspot only?"
		description: "This device disconnects from its Wi-Fi network and doesn't connect to other networks. Without Ethernet it has no internet connection, and it can only be reached through the access point, at 172.24.24.1."
		onAccepted: hotspotOnlySwitch.dataItem.setValue(1)
	}

	PluginItemListView {
		PluginListSwitch {
			id: accessPointSwitch

			text: "Access point"
			dataItem.serviceType: "platform"
			dataItem.path: "/Services/AccessPoint/Enabled"
			preferredVisible: dataItem.valid
			writeAccessLevel: PluginAccessLevel.User
			updateDataOnClick: false
			onClicked: {
				// 'checked' is still the value from before the click
				if (checked) {
					offDialog.open()
				} else {
					dataItem.setValue(1)
				}
			}
		}

		PluginListSwitch {
			id: hotspotOnlySwitch

			text: "Hotspot only"
			caption: checked && (accessPointSwitch.dataItem.value !== 1 || !root.validPassword(root.savedPassword))
				? "No effect now: the access point must be on and have a password."
				: "The hotspot stays on. This device doesn't connect to other Wi-Fi networks."
			dataItem.serviceType: "settings"
			dataItem.path: "/Settings/RpiHotspot/HotspotOnly"
			preferredVisible: dataItem.valid
			writeAccessLevel: PluginAccessLevel.User
			updateDataOnClick: false
			onClicked: {
				if (checked) {
					dataItem.setValue(0)
				} else {
					hotspotOnlyDialog.open()
				}
			}
		}

		PluginListTextField {
			id: passwordField

			text: "Password"
			caption: "8 to 63 characters. Devices need it to connect to the access point."
			secondaryText: root.savedPassword
			placeholderText: "Enter password"
			maximumLength: 63
			writeAccessLevel: PluginAccessLevel.User
		}

		// The password is only saved with this button: a text field would also
		// save one that is too short, which stops the access point.
		PluginListButton {
			text: "New password"
			caption: interactive
				? "Not saved yet. Saving it restarts the access point."
				: "Not saved: the password must have 8 to 63 characters."
			secondaryText: "Save"
			preferredVisible: passwordField.secondaryText !== root.savedPassword
			interactive: root.validPassword(passwordField.secondaryText)
			writeAccessLevel: PluginAccessLevel.User
			onClicked: apPassword.setValue(passwordField.secondaryText)
		}

		PluginListText {
			text: PluginWords.status
			secondaryText: {
				if (!apState.valid) {
					return "RpiHotspot service not running"
				} else if (accessPointSwitch.dataItem.value !== 1) {
					return "Off"
				} else if (apState.value === 1) {
					return (hotspotOnlySwitch.dataItem.value === 1 ? "On, channel %1 (hotspot only)" : "On, channel %1").arg(apChannel.value)
				} else if (!root.validPassword(root.savedPassword)) {
					return "Waiting for a password"
				} else if (hotspotOnlySwitch.dataItem.value !== 1 && only24Switch.dataItem.value === 1 && uplinkChannel.value > 14) {
					return "Waiting for a 2.4 GHz Wi-Fi connection"
				}
				return "Starting"
			}
		}

		PluginListText {
			text: "Network name"
			secondaryText: apSsid.value || ""
			preferredVisible: apState.value === 1
		}

		PluginListNavigation {
			text: "Connected devices"
			secondaryText: clientCount.valid ? clientCount.value : "--"
			pageUrl: Qt.resolvedUrl("RpiHotspot_PageClients.qml")
		}

		PluginListNavigation {
			text: "Fixed IP addresses"
			secondaryText: root.fixedCount
			pageUrl: Qt.resolvedUrl("RpiHotspot_PageFixedAddresses.qml")
		}

		PluginSettingsListHeader {
			text: "Changing these settings restarts the access point"
		}

		PluginListTextField {
			text: "Network name"
			caption: root.utf8Length(secondaryText.trim()) > 32
				? "This name is too long, the default name is used."
				: "Leave empty for the default name."
			dataItem.serviceType: "settings"
			dataItem.path: "/Settings/RpiHotspot/Ssid"
			placeholderText: defaultSsid.value || ""
			maximumLength: 32
			writeAccessLevel: PluginAccessLevel.User
		}

		PluginListRadioButtonGroup {
			text: "Channel"
			caption: "When this device is connected to a Wi-Fi network, the access point always uses the channel of that network."
			dataItem.serviceType: "settings"
			dataItem.path: "/Settings/RpiHotspot/Channel"
			writeAccessLevel: PluginAccessLevel.User
			optionModel: {
				const options = [ { display: "Automatic", value: 0 } ]
				for (let channel = 1; channel <= 13; ++channel) {
					options.push({ display: "" + channel, value: channel })
				}
				return options
			}
		}

		PluginListSwitch {
			id: only24Switch

			text: "2.4 GHz only"
			caption: "This device only connects to Wi-Fi networks on 2.4 GHz, so the access point is always on 2.4 GHz. A Wi-Fi network that is only on 5 GHz can't be used."
			dataItem.serviceType: "settings"
			dataItem.path: "/Settings/RpiHotspot/Only24GHz"
			preferredVisible: dataItem.valid
			writeAccessLevel: PluginAccessLevel.User
			updateDataOnClick: false
			onClicked: {
				if (checked) {
					dataItem.setValue(0)
				} else {
					only24Dialog.open()
				}
			}
		}

		PluginListSwitch {
			text: "Share internet"
			caption: uplink.value
				? "Devices on the access point get internet access through %1.".arg(uplink.value)
				: "Devices on the access point get internet access through this device. It has no internet connection now."
			dataItem.serviceType: "settings"
			dataItem.path: "/Settings/RpiHotspot/InternetSharing"
			writeAccessLevel: PluginAccessLevel.User
		}
	}
}
