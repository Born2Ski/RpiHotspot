#!/usr/bin/env python3
#
# RpiHotspot service: status and settings of the access point for the
# RpiHotspot page in the GUI (Settings / Integrations / UI Plugins)
#
# - publishes the access point status and the connected devices on D-Bus as
#   com.victronenergy.rpihotspot
# - writes the fixed addresses setting to the dnsmasq hosts file and makes the
#   running dnsmasq read it again
# - restarts the access point when its network name, channel, internet sharing
#   or 2.4 GHz only setting changes (hostapd-run reads those settings when it
#   starts)
# - 2.4 GHz only: limits the wifi client connection to 2.4 GHz, so the access
#   point, which must use the same channel, is always on 2.4 GHz
# - hotspot only: keeps the built-in wifi off other networks, so that the access
#   point never has to make way for them (hostapd-run also takes its interface
#   down, so that nothing searches for networks)
#
# rpihotspot.py --restore-wifi: lets the Pi join its saved wifi networks again,
# used by setup when the package is removed

import json
import logging
import os
import re
import shutil
import signal
import subprocess
import sys
import time

import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

for path in ('/opt/victronenergy/dbus-systemcalc-py/ext/velib_python',
             '/data/SetupHelper/velib_python'):
    if os.path.exists(os.path.join(path, 'vedbus.py')):
        sys.path.insert(1, path)
        break
from vedbus import VeDbusService  # noqa: E402
from settingsdevice import SettingsDevice  # noqa: E402

VERSION = '1.8'

AP = 'ap0'
NET = '172.24.24.'
HOSTAPD_SERVICE = '/service/hostapd'
LEASES = '/run/dnsmasq.leases'
DNSMASQ_PID = '/run/dnsmasq.ap.pid'
HOSTS_FILE = '/run/rpihotspot/fixed-hosts'
NET_DIR = '/sys/class/net'
# fixed addresses file of v1.1, imported once
OLD_FIXED_FILE = '/data/setupOptions/RpiHotspot/fixedAddresses'
# only exists while this package is installed, see setup
TEMPLATE_CONF = '/opt/victronenergy/service-templates/conf/hostapd.conf'
# factory wifi password, used by hostapd-run if none is set
WPA_PSK = '/data/venus/wpa-psk'
# saved networks of connman: <id>/settings
CONNMAN_DIR = '/data/var/lib/connman'
# ids of the networks that hotspot only switched off, to switch them on again
BLOCKED_FILE = '/data/setupOptions/RpiHotspot/blockedNetworks'

SETTINGS = {
    'fixed': ['/Settings/RpiHotspot/FixedAddresses', '', 0, 0],
    'ssid': ['/Settings/RpiHotspot/Ssid', '', 0, 0],
    'channel': ['/Settings/RpiHotspot/Channel', 0, 0, 13],
    'sharing': ['/Settings/RpiHotspot/InternetSharing', 0, 0, 1],
    'only24': ['/Settings/RpiHotspot/Only24GHz', 0, 0, 1],
    'hotspot_only': ['/Settings/RpiHotspot/HotspotOnly', 0, 0, 1],
}
# settings that hostapd-run reads when it starts
RESTART_SETTINGS = ('ssid', 'channel', 'sharing', 'only24', 'hotspot_only')

# 2.4 GHz channels 1 - 13, in MHz
FREQS_24 = ' '.join(str(2407 + 5 * channel) for channel in range(1, 14))
# with 2.4 GHz only, how often to ask a wifi connection on 5 GHz to reconnect
REASSOCIATE_INTERVAL = 120

# states of a connman network that is connected or connecting
JOINED_STATES = ('association', 'configuration', 'ready', 'online')

MAC_RE = re.compile(r'^([0-9a-f]{2}:){5}[0-9a-f]{2}$')
NAME_RE = re.compile(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$', re.IGNORECASE)

log = logging.getLogger('rpihotspot')


def valid_ip(ip):
    """172.24.24.2 - 172.24.24.254, without leading zeros"""
    if not ip.startswith(NET):
        return False
    last = ip[len(NET):]
    return last.isdigit() and str(int(last)) == last and 2 <= int(last) <= 254


def parse_fixed(value):
    """Parses the fixed addresses setting "mac,ip[,name];..." into a list of
    (mac, ip, name), skipping invalid entries and duplicate MAC / IP addresses."""
    entries = []
    macs = set()
    ips = set()
    for item in (value or '').split(';'):
        item = item.strip()
        if not item:
            continue
        fields = [f.strip() for f in item.split(',')]
        mac = fields[0].lower().replace('-', ':')
        ip = fields[1] if len(fields) > 1 else ''
        name = fields[2] if len(fields) > 2 else ''
        if (len(fields) > 3 or not MAC_RE.match(mac) or not valid_ip(ip)
                or (name and not NAME_RE.match(name))):
            log.warning('ignoring invalid fixed address "%s"', item)
            continue
        if mac in macs or ip in ips:
            log.warning('ignoring duplicate fixed address "%s"', item)
            continue
        macs.add(mac)
        ips.add(ip)
        entries.append((mac, ip, name))
    return entries


def run(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError) as e:
        log.warning('%s failed: %s', cmd[0], e)
        return ''


def read_file(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ''


def default_ssid():
    """network name used by hostapd-run when none is set"""
    uid = read_file('/data/venus/unique-id')
    serial = read_file('/data/venus/serial-number')
    if not uid:
        return ''
    return 'venus-%s-%s' % (serial, uid[-3:]) if serial else 'venus-' + uid


def find_sta():
    """the built-in wifi in station mode: the brcmfmac interface that isn't ap0,
    empty if there is none"""
    try:
        names = sorted(os.listdir(NET_DIR))
    except OSError:
        return ''
    for name in names:
        if name == AP:
            continue
        try:
            driver = os.readlink(os.path.join(NET_DIR, name, 'device', 'driver'))
        except OSError:
            continue
        if os.path.basename(driver) == 'brcmfmac':
            return name
    return ''


def freq_to_channel(freq):
    if freq == 2484:
        return 14
    if freq < 3000:
        return (freq - 2407) // 5
    return (freq - 5000) // 5


def sta_channel(sta):
    """channel of the wifi client connection, 0 if not connected"""
    for line in run(['iw', 'dev', sta, 'link']).splitlines():
        words = line.split()
        if len(words) >= 2 and words[0] == 'freq:':
            try:
                return freq_to_channel(int(float(words[1])))
            except ValueError:
                return 0
    return 0


def wpa_cli(sta, *args):
    return run(['wpa_cli', '-i', sta] + list(args)).strip()


def network_ids(sta):
    """ids of the networks in wpa_supplicant (added by connman)"""
    return [line.split()[0] for line in wpa_cli(sta, 'list_networks').splitlines()[1:]
            if line.split() and line.split()[0].isdigit()]


def ap_info():
    """(network name, channel) of the running access point, ('', 0) if it isn't running"""
    ssid = ''
    channel = 0
    for line in run(['iw', 'dev', AP, 'info']).splitlines():
        words = line.split(None, 1)
        if len(words) == 2 and words[0] == 'ssid':
            ssid = words[1]
        elif len(words) == 2 and words[0] == 'channel':
            channel = int(words[1].split()[0])
    return ssid, channel


def stations():
    """MAC addresses of the devices connected to the access point"""
    return [line.split()[1].lower() for line in run(['iw', 'dev', AP, 'station', 'dump']).splitlines()
            if line.startswith('Station ')]


def leases():
    """mac -> (ip, host name) from the dnsmasq leases file"""
    result = {}
    for line in read_file(LEASES).splitlines():
        fields = line.split()
        if len(fields) >= 4:
            result[fields[1].lower()] = (fields[2], '' if fields[3] == '*' else fields[3])
    return result


def uplink():
    """interface of the default route, empty if there is none"""
    for line in run(['ip', 'route', 'show', 'default']).splitlines():
        words = line.split()
        if 'dev' in words:
            return words[words.index('dev') + 1]
    return ''


def get_setting(bus, path):
    """value of a setting of another service, raises DBusException"""
    return bus.call_blocking('com.victronenergy.settings', path, 'com.victronenergy.BusItem',
                             'GetValue', '', (), 5)


def wifi_services(bus):
    """id -> properties of the wifi networks that connman knows now: the ones in
    range. Raises DBusException."""
    services = bus.call_blocking('net.connman', '/', 'net.connman.Manager', 'GetServices', '', (), 5)
    return {str(path).rsplit('/', 1)[1]: props for path, props in services
            if props.get('Type') == 'wifi'}


def connman_call(bus, network, method, signature='', args=()):
    """calls a method of a connman network, True if that worked"""
    try:
        bus.call_blocking('net.connman', '/net/connman/service/' + network,
                          'net.connman.Service', method, signature, args, 5)
        return True
    except dbus.DBusException as e:
        log.warning('%s of %s failed: %s', method, network, e)
        return False


def set_autoconnect(bus, network, value):
    return connman_call(bus, network, 'SetProperty', 'sv', ('AutoConnect', dbus.Boolean(value)))


def saved_autoconnect(network):
    """AutoConnect in the settings file of a saved network, None if the network
    isn't saved (anymore). connman joins a network without that line."""
    lines = read_file(os.path.join(CONNMAN_DIR, network, 'settings')).splitlines()
    if 'Favorite=true' not in lines:
        return None
    return 'AutoConnect=false' not in lines


def save_autoconnect(network, value):
    """Changes AutoConnect in the settings file of a network. Only for networks
    that are out of range: connman reads the file when it sees the network again."""
    path = os.path.join(CONNMAN_DIR, network, 'settings')
    tmp = path + '.tmp'
    try:
        with open(path) as f:
            lines = [line for line in f.read().splitlines() if not line.startswith('AutoConnect=')]
        lines.insert(lines.index('Favorite=true'), 'AutoConnect=' + ('true' if value else 'false'))
        with open(tmp, 'w') as f:
            os.chmod(tmp, 0o600)  # it contains the wifi password
            f.write('\n'.join(lines) + '\n')
        os.replace(tmp, path)
        return True
    except (OSError, ValueError) as e:
        log.warning('could not change %s: %s', path, e)
        return False


def blocked_networks():
    return read_file(BLOCKED_FILE).split()


def save_blocked(networks):
    if not networks:
        if os.path.exists(BLOCKED_FILE):
            os.remove(BLOCKED_FILE)
        return
    os.makedirs(os.path.dirname(BLOCKED_FILE), exist_ok=True)
    with open(BLOCKED_FILE + '.tmp', 'w') as f:
        f.write('\n'.join(networks) + '\n')
    os.replace(BLOCKED_FILE + '.tmp', BLOCKED_FILE)


def block_networks(bus, mac):
    """Hotspot only: the wifi with this MAC address leaves its network, and
    connman doesn't join the saved networks by itself. They stay saved. Raises
    DBusException."""
    prefix = 'wifi_%s_' % mac.replace(':', '').lower()
    services = {network: props for network, props in wifi_services(bus).items()
                if network.startswith(prefix)}
    in_range = [network for network, props in services.items()
                if props.get('Favorite') and props.get('AutoConnect')]
    try:
        saved = os.listdir(CONNMAN_DIR)
    except OSError:
        saved = []
    out_of_range = sorted(network for network in saved
                          if network.startswith(prefix) and network not in services
                          and saved_autoconnect(network))
    # remember them first, they must never stay off when something fails
    blocked = blocked_networks()
    new = [network for network in in_range + out_of_range if network not in blocked]
    if new:
        save_blocked(blocked + new)
    for network in in_range:
        set_autoconnect(bus, network, False)
    for network in out_of_range:
        save_autoconnect(network, False)
    if new:
        log.info('hotspot only: %d saved wifi networks switched off', len(blocked + new))
    for network, props in services.items():
        if props.get('State') in JOINED_STATES:
            log.info('hotspot only: disconnecting from %s', props.get('Name', network))
            connman_call(bus, network, 'Disconnect')


def restore_networks(bus):
    """Switches the networks of block_networks on again and connects to one that
    is in range. Raises DBusException."""
    blocked = blocked_networks()
    if not blocked:
        return
    services = wifi_services(bus)
    failed = []
    for network in blocked:
        if network in services:
            props = services[network]
            if props.get('Favorite') and not props.get('AutoConnect'):
                if not set_autoconnect(bus, network, True):
                    failed.append(network)
        elif saved_autoconnect(network) is False and not save_autoconnect(network, True):
            failed.append(network)
    save_blocked(failed)
    log.info('%d saved wifi networks switched on again', len(blocked) - len(failed))

    # connman doesn't join a network by itself after it was told to disconnect.
    # It lists the preferred network first. The reply only comes when it is
    # connected, so don't wait for it.
    mine = [network for network in services
            if network in blocked and network not in failed and services[network].get('Favorite')]
    if mine and not any(services[network].get('State') in JOINED_STATES for network in mine):
        bus.call_async('net.connman', '/net/connman/service/' + mine[0],
                       'net.connman.Service', 'Connect', '', (), None, None)
        bus.flush()
    elif not mine:
        # its interface was down, so connman doesn't know yet what is in range. It
        # joins a saved network by itself when it is found.
        sta = find_sta()
        if sta:
            run(['iw', 'dev', sta, 'scan', 'trigger'])


def ip_key(ip):
    try:
        return int(ip.rsplit('.', 1)[1])
    except (IndexError, ValueError):
        return 999


class RpiHotspot:
    def __init__(self):
        bus = dbus.SystemBus()
        self.bus = bus

        self.service = VeDbusService('com.victronenergy.rpihotspot', bus, register=False)
        self.service.add_path('/Mgmt/ProcessName', __file__)
        self.service.add_path('/Mgmt/ProcessVersion', VERSION)
        self.service.add_path('/Mgmt/Connection', 'Access point ' + AP)
        self.service.add_path('/DeviceInstance', 0)
        # 0: off, 1: running
        self.service.add_path('/State', 0)
        self.service.add_path('/Ssid', '')
        self.service.add_path('/DefaultSsid', default_ssid())
        self.service.add_path('/Channel', 0)
        # interface used for internet sharing, empty if there is no internet connection
        self.service.add_path('/Uplink', '')
        # channel of the wifi client connection of the built-in wifi, 0 if not connected
        self.service.add_path('/UplinkChannel', 0)
        # JSON array of { "mac", "ip", "name", "fixed" }
        self.service.add_path('/Clients', '[]')
        self.service.add_path('/ClientCount', 0)
        self.service.register()

        self.settings = SettingsDevice(bus, SETTINGS, self.setting_changed)
        self.fixed = []
        # (wifi interface, 2.4 GHz only) last applied to wpa_supplicant
        self.band = None
        self.reassociated = None
        self.has_wpa_cli = shutil.which('wpa_cli') is not None
        if not self.has_wpa_cli:
            log.warning('wpa_cli not found, 2.4 GHz only is not available')

        self.import_old_fixed_file()
        self.apply_fixed()
        self.update()
        bus.add_signal_receiver(self.connman_changed, signal_name='PropertyChanged',
                                dbus_interface='net.connman.Service', bus_name='net.connman')
        GLib.timeout_add_seconds(5, self.update)

    def import_old_fixed_file(self):
        if not os.path.exists(OLD_FIXED_FILE):
            return
        lines = [line.strip() for line in read_file(OLD_FIXED_FILE).splitlines()
                 if line.strip() and not line.strip().startswith('#')]
        if lines and not self.settings['fixed']:
            log.info('importing %d fixed addresses from %s', len(lines), OLD_FIXED_FILE)
            self.settings['fixed'] = ';'.join(lines)
        os.rename(OLD_FIXED_FILE, OLD_FIXED_FILE + '.imported')

    def setting_changed(self, name, old, new):
        log.info('setting %s changed to "%s"', name, new)
        if name == 'fixed':
            self.apply_fixed()
        # also applies 2.4 GHz only and hotspot only to the wifi client connection
        self.update()
        if name in RESTART_SETTINGS and os.path.exists(HOSTAPD_SERVICE):
            log.info('restarting the access point')
            subprocess.call(['svc', '-t', HOSTAPD_SERVICE])

    def apply_band(self, sta, channel):
        """2.4 GHz only: limits the wifi client connection (wpa_supplicant) to
        2.4 GHz channels. connman adds its network to wpa_supplicant again for
        each connection, so this is checked on every update while it is on."""
        only24 = self.settings['only24'] == 1
        if not only24 and self.band == (sta, False):
            return
        want = FREQS_24 if only24 else ''
        changed = False
        for net in network_ids(sta):
            # freq_list: BSS selection, scan_freq: scans for this network (bgscan)
            for name in ('freq_list', 'scan_freq'):
                current = wpa_cli(sta, 'get_network', net, name)
                current = '' if current == 'FAIL' else ' '.join(current.split())
                # when switched off, only remove the lists set here
                if current != want and (only24 or current == FREQS_24):
                    wpa_cli(sta, 'set_network', net, name, want)
                    changed = True
        # the global list limits the other scans of wpa_supplicant. It can't be
        # read back, so it is set again when a network list was set (connman
        # added the network again, wpa_supplicant may have restarted).
        if changed or self.band != (sta, only24):
            wpa_cli(sta, 'set', 'freq_list', want)
            if self.band is not None or only24:
                log.info('wifi connection on %s: %s', sta, '2.4 GHz only' if only24 else 'all bands')
            self.band = (sta, only24)
        if not only24 or channel <= 14:
            # not connected or on 2.4 GHz: a next connection on 5 GHz is a new one
            self.reassociated = None
        elif (self.reassociated is None
                               or time.monotonic() - self.reassociated > REASSOCIATE_INTERVAL):
            log.info('the wifi connection is on channel %d (5 GHz), reconnecting on 2.4 GHz', channel)
            wpa_cli(sta, 'reassociate')
            self.reassociated = time.monotonic()

    def hotspot_only_active(self):
        """Hotspot only is on, and the access point can run: without one, the Pi
        would have no wifi at all. None if that isn't known (yet)."""
        if self.settings['hotspot_only'] != 1 or not os.path.exists(TEMPLATE_CONF):
            return False
        try:
            if get_setting(self.bus, '/Settings/Services/AccessPoint') != 1:
                return False
            password = get_setting(self.bus, '/Settings/Services/AccessPointPassword')
        except dbus.DBusException as e:
            log.warning('could not read the access point settings: %s', e)
            return None
        # same passwords as hostapd-run
        return (isinstance(password, str) and 8 <= len(password) <= 63) or bool(read_file(WPA_PSK))

    def apply_hotspot_only(self, sta):
        """Hotspot only: keeps the built-in wifi off other networks, also when
        one is chosen in the GUI. Checked on every update: a saved network can
        come in range, and the access point can be switched on / off."""
        active = self.hotspot_only_active()
        try:
            if active and sta:
                block_networks(self.bus, read_file(os.path.join(NET_DIR, sta, 'address')))
            elif active is False:
                restore_networks(self.bus)
        except (dbus.DBusException, OSError) as e:
            log.warning('could not change the wifi networks: %s', e)

    def connman_changed(self, name, value):
        """a network is connecting: with hotspot only or 2.4 GHz only, don't wait
        for the next update, to keep the interruption of the access point short"""
        if name != 'State' or value not in JOINED_STATES:
            return
        if self.settings['hotspot_only'] == 1:
            self.apply_hotspot_only(find_sta())
        elif self.settings['only24'] == 1 and self.has_wpa_cli:
            sta = find_sta()
            if sta:
                self.apply_band(sta, sta_channel(sta))

    def apply_fixed(self):
        self.fixed = parse_fixed(self.settings['fixed'])
        os.makedirs(os.path.dirname(HOSTS_FILE), exist_ok=True)
        tmp = HOSTS_FILE + '.tmp'
        with open(tmp, 'w') as f:
            for entry in self.fixed:
                f.write(','.join(field for field in entry if field) + '\n')
        os.replace(tmp, HOSTS_FILE)
        log.info('%d fixed addresses', len(self.fixed))

        # the running dnsmasq of the access point reads its hosts file again on SIGHUP
        try:
            os.kill(int(read_file(DNSMASQ_PID)), signal.SIGHUP)
        except (ValueError, OSError):
            pass

    def update(self):
        ssid, channel = ap_info()
        clients = []
        if ssid:
            fixed = {mac: (ip, name) for mac, ip, name in self.fixed}
            current = leases()
            for mac in stations():
                ip, name = current.get(mac, ('', ''))
                if mac in fixed:
                    ip = ip or fixed[mac][0]
                    name = fixed[mac][1] or name
                clients.append({'mac': mac, 'ip': ip, 'name': name, 'fixed': mac in fixed})
            clients.sort(key=lambda c: (ip_key(c['ip']), c['mac']))

        self.service['/State'] = 1 if ssid else 0
        self.service['/Ssid'] = ssid
        self.service['/Channel'] = channel
        self.service['/Uplink'] = uplink()

        sta = find_sta()
        self.apply_hotspot_only(sta)
        channel = sta_channel(sta) if sta else 0
        self.service['/UplinkChannel'] = channel
        if sta and self.has_wpa_cli:
            self.apply_band(sta, channel)
        self.service['/Clients'] = json.dumps(clients, separators=(',', ':'))
        self.service['/ClientCount'] = len(clients)
        return True


def main():
    logging.basicConfig(level=logging.INFO, format='%(levelname)s %(message)s')
    if sys.argv[1:] == ['--restore-wifi']:
        restore_networks(dbus.SystemBus())
        return
    DBusGMainLoop(set_as_default=True)
    RpiHotspot()
    log.info('started')
    GLib.MainLoop().run()


if __name__ == '__main__':
    main()
