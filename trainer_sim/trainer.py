#!/usr/bin/env python3
"""
KICKR Bike trainer simulator — Phase 1 (FTMS MVP).

Registers an FTMS GATT server with BlueZ, advertises as a KICKR Bike, and runs a
telemetry loop that streams Indoor Bike Data while obeying ERG target-power commands
from TrainerRoad.

Run on a Raspberry Pi:  sudo python3 trainer.py
"""

import argparse
import sys

import dbus
import dbus.mainloop.glib
from gi.repository import GLib

from ble_lib import (
    Advertisement,
    Application,
    BLUEZ_SERVICE_NAME,
    DBUS_PROP_IFACE,
    GATT_MANAGER_IFACE,
    LE_ADVERTISING_MANAGER_IFACE,
    find_adapter,
)
from ftms_service import FTMS_SVC_UUID, FTMSService
from rider import Rider

TELEMETRY_HZ = 4.0  # Indoor Bike Data notification rate (real FTMS trainers run ~4 Hz)


class KickrAdvertisement(Advertisement):
    def __init__(self, bus, index, name):
        super().__init__(bus, index, "peripheral")
        self.add_service_uuid(FTMS_SVC_UUID)
        self.local_name = name
        self.includes = ["tx-power"]


def main():
    parser = argparse.ArgumentParser(description="KICKR Bike trainer simulator (Phase 1)")
    parser.add_argument("--name", default="KICKR BIKE 0001", help="advertised device name")
    parser.add_argument("--ftp", type=int, default=200, help="rider FTP in watts")
    parser.add_argument("--cadence", type=int, default=90, help="rider cadence setpoint (rpm)")
    parser.add_argument("--baseline", type=int, default=100,
                        help="watts ridden before any ERG target (keeps power flowing so TR "
                             "doesn't show '---' / auto-pause)")
    args = parser.parse_args()

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()

    adapter = find_adapter(bus)
    if not adapter:
        sys.exit("No Bluetooth adapter with GattManager1 + LEAdvertisingManager1 found.")
    print(f"Using adapter: {adapter}")

    adapter_obj = bus.get_object(BLUEZ_SERVICE_NAME, adapter)
    adapter_props = dbus.Interface(adapter_obj, DBUS_PROP_IFACE)
    adapter_props.Set("org.bluez.Adapter1", "Powered", dbus.Boolean(True))
    # BlueZ lets us set the GAP device name (macOS couldn't — it leaked the hostname).
    adapter_props.Set("org.bluez.Adapter1", "Alias", dbus.String(args.name))

    rider = Rider(ftp=args.ftp, cadence=args.cadence, baseline=args.baseline)

    app = Application(bus)
    ftms = FTMSService(bus, 0, rider)
    app.add_service(ftms)

    gatt_mgr = dbus.Interface(adapter_obj, GATT_MANAGER_IFACE)
    ad_mgr = dbus.Interface(adapter_obj, LE_ADVERTISING_MANAGER_IFACE)
    advert = KickrAdvertisement(bus, 0, args.name)

    mainloop = GLib.MainLoop()

    def on_registered(what):
        print(f"{what} registered")

    def on_error(what, error):
        print(f"Failed to register {what}: {error}")
        mainloop.quit()

    gatt_mgr.RegisterApplication(
        app.get_path(), {},
        reply_handler=lambda: on_registered("GATT application"),
        error_handler=lambda e: on_error("GATT application", e),
    )
    ad_mgr.RegisterAdvertisement(
        advert.get_path(), {},
        reply_handler=lambda: on_registered("advertisement"),
        error_handler=lambda e: on_error("advertisement", e),
    )

    dt = 1.0 / TELEMETRY_HZ
    state = {"ticks": 0}

    def tick():
        telem = rider.update(dt)
        ftms.push_telemetry(telem)
        state["ticks"] += 1
        if state["ticks"] % int(TELEMETRY_HZ * 2) == 0:  # ~every 2 s
            print(f"[telem] power={telem['power_w']}W cad={int(telem['cadence_rpm'])} "
                  f"running={rider.running}")
        return True  # keep the timer alive

    GLib.timeout_add(int(dt * 1000), tick)

    print(f"Advertising as '{args.name}'. Connect from TrainerRoad. Ctrl-C to stop.")
    try:
        mainloop.run()
    except KeyboardInterrupt:
        print("\nShutting down...")
    finally:
        try:
            ad_mgr.UnregisterAdvertisement(advert.get_path())
            gatt_mgr.UnregisterApplication(app.get_path())
        except dbus.exceptions.DBusException:
            pass


if __name__ == "__main__":
    main()
