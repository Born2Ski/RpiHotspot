# RpiHotspot

Adds the Wi-Fi access point of the GX devices to Venus OS on a Raspberry Pi,
using the Pi's built-in wifi. Like on a GX device it is switched on / off in
the GUI (Settings / Connectivity / Wi-Fi), clients get an address in
172.24.24.0/24 and the device is reachable at 172.24.24.1 / venus.local.

With gui-v2, the RpiHotspot page (Settings / Integrations / UI Plugins /
RpiHotspot) adds:

- the access point password
- the status of the access point and the devices connected to it
- fixed IP addresses for chosen devices
- the network name and channel
- 2.4 GHz only, for devices that can't use 5 GHz
- hotspot only: the access point is never interrupted for another wifi network
- internet sharing: devices on the access point get internet access through
  the Pi's own connection (ethernet or wifi)

Requires [SetupHelper](https://github.com/kwindrem/SetupHelper), which also
reinstalls the package after a Venus OS firmware update.

## Install

Copy this directory to `/data/RpiHotspot` on the Pi and run
`/data/RpiHotspot/setup`, or add the package in PackageManager.

Then set an access point password (8 to 63 characters): with gui-v2 on the
RpiHotspot page, with gui-v1 in Settings / Wi-Fi. The Pi has no factory wifi
password, so the access point doesn't start before that. Note that the
password field of gui-v2 (v1.3.22 in Venus OS v3.85 up to at least v1.4.6 in
v3.90~19) in Settings / Connectivity / Wi-Fi doesn't save the password.

The network is called `venus-<unique id>`, unless another name is set on the
RpiHotspot page.

Logs: `/var/log/hostapd/current` (access point) and
`/var/log/RpiHotspot/current` (RpiHotspot service)

## The RpiHotspot page

- **Access point**: switches it on / off, same as in Settings / Connectivity /
  Wi-Fi.
- **Hotspot only**: the Pi leaves its wifi network and doesn't connect to any
  other, also not when one is chosen in Settings / Connectivity / Wi-Fi. This
  also prevents that the wifi chip hangs, see Limitations. The
  access point starts at once, uses the channel set below and never makes way
  for another network (see Limitations). Without ethernet the Pi then has no
  internet connection (no VRM, no package updates) and can only be reached on
  the access point, at 172.24.24.1. The networks stay saved: when it is switched
  off, the Pi connects to them again. It has no effect while the access point is
  off or has no password, and doesn't apply to a USB wifi adapter.
- **Password**: the access point password, 8 to 63 characters
  (`/Settings/Services/AccessPointPassword`, like on the GX devices).
- **Connected devices**: name, IP address and MAC address of each device.
  Select one to give it a fixed IP address.
- **Fixed IP addresses**: the device with that MAC address always gets the
  same IP address. Use 172.24.24.2 - 172.24.24.9 or 172.24.24.201 -
  172.24.24.254: 172.24.24.10 - 172.24.24.200 are given to the other devices.
  The device stays on DHCP (automatic) and gets the new address the next time
  it connects. Select an address to remove it.
- **Network name**: empty for the default `venus-<unique id>`, at most 32
  bytes.
- **Channel**: Automatic is channel 1. When the Pi is also connected to a wifi
  network, or one of its saved networks is in range on 2.4 GHz, the access point
  always uses the channel of that network.
- **2.4 GHz only**: the Pi only connects to wifi networks on 2.4 GHz, so the
  access point is always on 2.4 GHz. If the Pi is connected on 5 GHz, it
  reconnects on 2.4 GHz. A network that is only on 5 GHz can't be used, and
  the access point waits while the Pi is still connected on 5 GHz.
- **Share internet**: the clients get internet access through the Pi's
  default route. DNS requests are forwarded to the DNS servers of the Pi.
  Connections from outside to the clients are blocked.

Changing the network name, channel, hotspot only, 2.4 GHz only or internet
sharing restarts the access point, so the devices on it reconnect.

Phones often use a private (random) MAC address per network. That address
normally stays the same for this network, so a fixed IP address works, unless
the phone is set to change it regularly. A new network name gives the phone a
new private address.

A device that only supports a static address can also be set up by hand, with
an address from the ranges above, netmask 255.255.255.0 and gateway / DNS
172.24.24.1.

The settings are in `com.victronenergy.settings`, `/Settings/RpiHotspot/...`.
Without gui-v2 they can be changed with `dbus-spy` or `dbus`, e.g.:

    dbus -y com.victronenergy.settings /Settings/RpiHotspot/FixedAddresses SetValue \
        '24:6f:28:12:34:56,172.24.24.201,afterburner;aa:bb:cc:dd:ee:ff,172.24.24.202'

## How it works

venus-platform and the GUI already support the access point. Once the hostapd
service template exists they show the settings and add / remove
`/service/hostapd`. Venus OS just doesn't ship hostapd for the Raspberry Pi, so
the setup script installs:

- `/opt/victronenergy/service-templates/conf/hostapd.conf`
- `/opt/victronenergy/service-templates/hostapd/` (`run` starts `hostapd-run`
  from this package)
- the settings in `DbusSettingsList`
- the RpiHotspot service (`services/RpiHotspot`, runs `rpihotspot.py`)
- the gui-v2 UI plugins: `/data/apps/available/RpiHotspot/gui-v2/*.json`
  and the link `/data/apps/enabled/RpiHotspot`

and restarts venus-platform.

`hostapd-run` adds the virtual interface `ap0` to the built-in wifi (brcmfmac),
runs dnsmasq for DHCP on it and starts hostapd (from the Venus OS v3.85
`cortexa7hf-neon-vfpv4` feed, see `bin/`). It reads the network name, channel
and internet sharing settings when it starts. Internet sharing adds a NAT
(masquerade) rule and switches on IP forwarding while the access point runs.

`rpihotspot.py` publishes the status and the connected devices on D-Bus
(`com.victronenergy.rpihotspot`), writes the fixed addresses to
`/run/rpihotspot/fixed-hosts` for dnsmasq and restarts the access point when
one of the other settings changes. For 2.4 GHz only it sets `freq_list` and
`scan_freq` of the wifi network in wpa_supplicant (with `wpa_cli`) to the
2.4 GHz channels. connman adds that network again for each connection, so this
is checked every 5 seconds. Only the running wpa_supplicant is changed, nothing
is written to its configuration, and switching it off removes the limit.

For hotspot only it switches off `AutoConnect` of the saved networks of the
built-in wifi in connman and disconnects them. Their names are kept in
`/data/setupOptions/RpiHotspot/blockedNetworks`, to switch them on again when
hotspot only or the access point is switched off, or the package is removed.
`hostapd-run` then also takes the interface of the wifi client down. To
do that by hand: `/data/RpiHotspot/rpihotspot.py --restore-wifi`

## Building the gui-v2 plugin

There are two plugins, gui-v2 only loads the one for its own version:

- `gui-v2-source/RpiHotspot`: gui-v2 v1.4.4 and later, uses the
  `Victron.GuiPlugins` types that gui-v2 keeps stable for plugins
- `gui-v2-source/RpiHotspot_GuiV13`: gui-v2 v1.3.22 to v1.4.2, which don't have
  those types. Later versions refuse these pages.

`gui-v2/*.json` is built from them with the gui-v2 plugin compiler of Victron
Energy (`tools/gui-v2-plugin-compiler.py` of gui-v2 v1.4.4 or later) and the
Qt 6 tools `rcc`, `lupdate` and `lrelease`:

    gui-v2-source/build.sh /path/to/gui-v2-plugin-compiler.py

## Limitations

- Raspberry Pi 2 / 3 / Zero 2 W (`raspberrypi2`) and Raspberry Pi 4
  (`raspberrypi4`) images only. The Pi 5 image is 64 bit and would need another
  hostapd binary.
- Venus OS v3.85 or later (the bundled hostapd is linked against its libraries).
- The built-in wifi can only use one channel at a time, see Channel above. The
  access point is restarted when the channel of the wifi connection changes.
  Stopping the access point also interrupts the wifi connection of the Pi, and
  the Pi can't connect while the access point is on another channel. So the
  access point waits up to 20 seconds for that connection when it starts, and
  then uses the channel of a saved network in range, so that the Pi can still
  connect. When a saved network comes in range later, the access point moves to
  its channel (a few seconds, at most every 10 minutes). For a network that is
  only on 5 GHz it stops for up to 60 seconds instead. Hotspot only avoids all of
  this.
- Searching for wifi networks while the access point is on can hang the wifi chip
  of the Pi (seen on a Pi 3B+): all devices lose their connection and can't
  connect again. Venus OS searches every 5 minutes while the Pi isn't connected
  to a wifi network. With hotspot only there are no searches. Otherwise, when
  all devices were gone for 3 minutes the access point is restarted, which makes
  the chip work again. If no device comes back, that is repeated after 6, 12,
  ... 60 minutes.
- On 5 GHz the access point often can't start, depending on the channel. Use
  2.4 GHz only if the Pi's own network is on 5 GHz too.
  With 2.4 GHz only, a 5 GHz network can't be used: use ethernet or a 2.4 GHz
  network for the Pi's own connection.
- The RpiHotspot page needs gui-v2 v1.3.22 or later, except v1.4.3, and is
  shown on the Pi's own display. gui-v2 UI plugins are still marked experimental by Victron
  Energy, and Remote Console in a browser may not show the page.
