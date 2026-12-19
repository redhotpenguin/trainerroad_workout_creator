# Devices — discovery results (2026-12-16)

Read-only probes of the rider's equipment (no control writes). Scripts in
`tools/device_probes/`:

- `dircon_probe.py <ip> <port> [seconds]`: discovers services and listens over DIRCON.
- `ble_probe.swift`: scans for and probes Wahoo devices over Bluetooth.
- `hr_scan.swift`: finds heart-rate sensors, including ones already connected.
- `tickr.swift`: reads heart rate.

Build the Swift ones with `swiftc -O <file> -o <name>`.

The terminal app running them needs **Bluetooth** and **Local Network**
permission. Without Local Network, every connection to a LAN device fails
with "No route to host" (even ping), though the router still answers.

## KICKR BIKE 71A8

Firmware 2.2.22, hardware 22.

**DIRCON (Wi-Fi):** Bonjour `_wahoo-fitness-tnp._tcp`, instance `KICKR BIKE 71A8`,
host `KICKR-BIKE-71A8.local.`, **port 36866**. The TXT record lists
`ble-service-uuids=0xFC82,0x1818,0x1826,00000001-19CA-…,A026EE0D-…` and `mac-address`,
`serial-number`.

- **Framing confirmed:** a 6-byte header (version 1, message id, sequence, response code,
  big-endian body length). The message ids used were:
  - 0x01 discover services
  - 0x02 discover characteristics
  - 0x03 read
  - 0x05 enable notifications
  - 0x06 notification
- **Same over Wi-Fi and Bluetooth:** DIRCON returns the same 9 services and
  characteristics as Bluetooth.
- **Notification rate:** about 4 Hz for Indoor Bike Data and CP Measurement.
- **Wi-Fi sleeps when idle:** it came back after the bike was woken (the Bluetooth
  connection also woke it).

**Services (identical over DIRCON and BLE):**

| Service | Characteristics |
|---|---|
| 0x1826 FTMS | 2ACC Feature (read), 2AD9 Control Point (write, indicate), 2AD2 Indoor Bike Data (notify), 2ADA Status (notify), 2AD8 Supported Power Range (read) |
| 0x1818 Cycling Power | 2A63 Measurement (notify), 2A65 Feature (read), 2A5D Location (read), 2A66 Control Point (write, indicate) |
| 0x181C User Data | 2A98 Weight (read, write) |
| 0x180A Device Info | manufacturer, serial, hardware, firmware |
| Wahoo A026EE01 / EE0D / EE0B / EE06, 00000001-19CA-… | proprietary (gear shifting, etc.); not needed for ERG |

**Decoded reads:**

- **FTMS Feature** `0240000008600000`:
  - Machine features `0x00004002`: cadence and power measurement.
  - Target-setting features `0x00006008`: **power target (ERG)**, indoor bike
    simulation (grade/wind) and wheel circumference.
- **Supported Power Range** `0000 c409 0100`: 0–2500 W in 1 W steps.
- **CP Feature** `0x0000000E`: accumulated torque, wheel revolutions and crank revolutions.
- **Indoor Bike Data** sample `4400 0000 0000 0000`:
  - Flags `0x0044` mean speed, instantaneous cadence and instantaneous power are present.
  - All values were 0 (not pedaling).
- **CP Measurement** sample: flags `0x003C` mean accumulated torque, wheel revolutions
  and crank revolutions are present.

**Plan consequences:**
- Use FTMS for control: Request Control, then Set Target Power (0x05).
- Read power and cadence from Indoor Bike Data.
- Cycling Power is the fallback data source.
- DIRCON first, BLE as the fallback.

## TICKR FIT CB01

Firmware 1.0.13; battery 94%; body sensor location 2 (wrist/arm).

- **How it's found:** it was **already connected to the Mac**, so it doesn't advertise.
  `retrieveConnectedPeripherals(withServices: [180D])` finds it.
- **Heart Rate 0x180D:** 2A37 notifies about once per second.
  - Flags `0x06`: 8-bit HR, skin contact detected.
  - **No RR intervals**, as expected for an optical sensor, so no DFA α1 or HRV.
- **Other services:** Battery 0x180F; Nordic UART 6E400001; Wahoo 4512…, A026EE01.

## HEADWIND 0DD7

Firmware 2.0.43, hardware 2. Advertises no service UUIDs (find it by name).

- **Fan control:** Wahoo service **A026EE0C** with characteristic **A026E038**
  (read, write without response, notify). This is the fan control known from
  community reverse-engineering.
- **Other services:** A026EE01, A026EE06, Device Info.
- **Commands (confirmed on firmware 2.0.43, 17 Dec 2026):** write without
  response to A026E038.
  - `04 04`: manual mode; ack `fe 04 01 04`.
  - `02 <0..100>`: fan speed %; ack `fe 02 01 <speed>`.
  - Status notification about once a second: `fd 01 <speed %> <mode>`
    (mode `04` = manual).
  - Probe: `tools/device_probes/headwind.swift [speed …]`.
- **In the app:** Coach Says drives the speed itself (`FanAuto`), following
  power, heart rate or the higher of the two, rather than using the fan's
  own heart-rate mode, which needs a strap paired to the fan.
