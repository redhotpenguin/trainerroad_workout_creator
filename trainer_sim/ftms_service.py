"""
Fitness Machine Service (FTMS, 0x1826) — the load-bearing control + telemetry path.

Phase 1 implements the subset TrainerRoad needs to pair as a controllable trainer and
run an ERG workout:

  - Fitness Machine Feature   0x2ACC  (read)    declare power-target support
  - Supported Power Range     0x2AD8  (read)
  - Indoor Bike Data          0x2AD2  (notify)  speed / cadence / power
  - Fitness Machine Control   0x2AD9  (write+indicate)  Request Control / Start / Set Target Power
  - Fitness Machine Status    0x2ADA  (notify)
"""

import struct

import dbus

from ble_lib import Characteristic, Service

BLUETOOTH_BASE = "0000{:04x}-0000-1000-8000-00805f9b34fb"


def uuid16(short):
    return BLUETOOTH_BASE.format(short)


FTMS_SVC_UUID = uuid16(0x1826)
FEATURE_UUID = uuid16(0x2ACC)
INDOOR_BIKE_DATA_UUID = uuid16(0x2AD2)
CONTROL_POINT_UUID = uuid16(0x2AD9)
STATUS_UUID = uuid16(0x2ADA)
POWER_RANGE_UUID = uuid16(0x2AD8)

# FTMS Control Point op codes
OP_REQUEST_CONTROL = 0x00
OP_RESET = 0x01
OP_SET_TARGET_POWER = 0x05
OP_START_RESUME = 0x07
OP_STOP_PAUSE = 0x08
OP_SET_SIM_PARAMS = 0x11
OP_RESPONSE = 0x80

# Control Point result codes
RESULT_SUCCESS = 0x01
RESULT_OP_NOT_SUPPORTED = 0x02
RESULT_INVALID_PARAMETER = 0x03
RESULT_OPERATION_FAILED = 0x04
RESULT_CONTROL_NOT_PERMITTED = 0x05


class FitnessMachineFeatureCharacteristic(Characteristic):
    def __init__(self, bus, index, service):
        super().__init__(bus, index, FEATURE_UUID, ["read"], service)

    def ReadValue(self, options):
        # Fitness Machine Features: Cadence (bit1) + Power Measurement (bit14)
        machine_features = (1 << 1) | (1 << 14)
        # Target Setting Features: Power Target Setting Supported (bit3)
        target_features = 1 << 3
        payload = struct.pack("<II", machine_features, target_features)
        return [dbus.Byte(b) for b in payload]


class SupportedPowerRangeCharacteristic(Characteristic):
    def __init__(self, bus, index, service):
        super().__init__(bus, index, POWER_RANGE_UUID, ["read"], service)

    def ReadValue(self, options):
        # min watts (sint16), max watts (sint16), step watts (uint16)
        payload = struct.pack("<hhH", 0, 2000, 1)
        return [dbus.Byte(b) for b in payload]


class IndoorBikeDataCharacteristic(Characteristic):
    def __init__(self, bus, index, service):
        super().__init__(bus, index, INDOOR_BIKE_DATA_UUID, ["notify"], service)

    def push(self, speed_kmh, cadence_rpm, power_w):
        # Flags: Instantaneous Cadence (bit2) + Instantaneous Power (bit6).
        # bit0 (More Data) cleared => Instantaneous Speed field is present.
        flags = (1 << 2) | (1 << 6)
        speed = int(round(speed_kmh * 100))          # 0.01 km/h
        cadence = int(round(cadence_rpm * 2))        # 0.5 rpm
        power = int(round(power_w))                  # watts, sint16
        payload = struct.pack("<HHHh", flags, speed, cadence, power)
        self.notify_value(payload)


class FitnessMachineStatusCharacteristic(Characteristic):
    def __init__(self, bus, index, service):
        super().__init__(bus, index, STATUS_UUID, ["notify"], service)

    def push(self, op_code, params=b""):
        self.notify_value(bytes([op_code]) + params)


class ControlPointCharacteristic(Characteristic):
    def __init__(self, bus, index, service, rider, status_chrc):
        super().__init__(
            bus, index, CONTROL_POINT_UUID, ["write", "indicate"], service
        )
        self.rider = rider
        self.status = status_chrc
        self.has_control = False

    def WriteValue(self, value, options):
        data = bytes(bytearray(value))
        if not data:
            return
        op = data[0]
        result = self._handle(op, data[1:])
        # Indicate the response: [0x80, requestOp, resultCode]
        self.notify_value(bytes([OP_RESPONSE, op, result]))

    def _handle(self, op, params):
        if op == OP_REQUEST_CONTROL:
            self.has_control = True
            return RESULT_SUCCESS

        if op == OP_RESET:
            self.has_control = False
            self.rider.stop()
            return RESULT_SUCCESS

        if not self.has_control:
            return RESULT_CONTROL_NOT_PERMITTED

        if op == OP_SET_TARGET_POWER:
            if len(params) < 2:
                return RESULT_INVALID_PARAMETER
            (watts,) = struct.unpack("<h", params[:2])
            self.rider.set_target_power(watts)
            # Status: Target Power Changed (0x08) + new target (sint16)
            self.status.push(0x08, struct.pack("<h", watts))
            print(f"[ctrl] set target power = {watts} W")
            return RESULT_SUCCESS

        if op == OP_START_RESUME:
            self.rider.start()
            self.status.push(0x04)  # Started or Resumed
            print("[ctrl] start/resume")
            return RESULT_SUCCESS

        if op == OP_STOP_PAUSE:
            self.rider.stop()
            self.status.push(0x02)  # Stopped or Paused
            print("[ctrl] stop/pause")
            return RESULT_SUCCESS

        if op == OP_SET_SIM_PARAMS:
            # Accepted but ignored in Phase 1 (TR uses ERG / target power).
            return RESULT_SUCCESS

        return RESULT_OP_NOT_SUPPORTED


class FTMSService(Service):
    def __init__(self, bus, index, rider):
        super().__init__(bus, index, FTMS_SVC_UUID, primary=True)
        self.rider = rider

        self.add_characteristic(FitnessMachineFeatureCharacteristic(bus, 0, self))
        self.add_characteristic(SupportedPowerRangeCharacteristic(bus, 1, self))

        self.bike_data = IndoorBikeDataCharacteristic(bus, 2, self)
        self.add_characteristic(self.bike_data)

        self.status = FitnessMachineStatusCharacteristic(bus, 4, self)
        self.control_point = ControlPointCharacteristic(
            bus, 3, self, rider, self.status
        )
        self.add_characteristic(self.control_point)
        self.add_characteristic(self.status)

    def push_telemetry(self, telem):
        self.bike_data.push(
            telem["speed_kmh"], telem["cadence_rpm"], telem["power_w"]
        )
