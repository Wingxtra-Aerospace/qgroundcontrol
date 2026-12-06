# Nexus serial winch bridge

Gives Nexus full control of the XD series winch over its serial port (115200 8N1), on top of
the existing PWM control. The winch has one serial port, so plug it into **one** of:

| Winch serial plugged into | Run | Notes |
|---|---|---|
| Flight controller UART | `nexus_winch.lua` (ArduPilot Lua script) | Keeps working if the companion computer is down |
| Companion computer | `nexus_winch_bridge.py` | Needs a MAVLink route to the flight controller and Nexus |

Nexus finds either bridge automatically: the **Winch** button in the fly view tool strip shows
live winch data and the serial controls as soon as a bridge is heard.

## Flight controller (Lua)

1. Wire winch TX → FC RX, winch RX → FC TX, GND → GND on a spare UART (check voltage levels).
2. Set `SCR_ENABLE = 1`, `SERIALx_PROTOCOL = 28` (Scripting), `SERIALx_BAUD = 115` on that port. Reboot.
3. Copy `nexus_winch.lua` to `APM/scripts/` on the SD card (or upload with MAVFTP). Reboot.
4. The vehicle should report `Winch: bridge v1 started`.

Parameters created by the script:

| Param | Default | Meaning |
|---|---|---|
| `NXW_ENABLE` | 1 | 0 disables the bridge |
| `NXW_SER_IDX` | 0 | which Scripting port (0 = first port set to protocol 28) |
| `NXW_FS_ACT` | 1 | link loss during a manual move: 0 nothing, 1 stop, 2 raise fully |
| `NXW_FS_TMO` | 5 | seconds without Nexus before the failsafe acts |
| `NXW_TLM_HZ` | 5 | telemetry frames per second forwarded to Nexus (the winch sends 10) |
| `NXW_RF_ORNT` | 25 | rangefinder orientation used for deliveries (25 = down) |

## Companion computer (Python)

```
pip install pymavlink pyserial
python3 nexus_winch_bridge.py --serial /dev/ttyUSB0 --mavlink udpout:127.0.0.1:14560
```

With mavlink-router, add a UDP endpoint for the bridge so it sees the flight controller
(system id, `DISTANCE_SENSOR`) and Nexus. Options mirror the Lua parameters:
`--failsafe-action`, `--failsafe-timeout`, `--telemetry-hz`, `--rf-orientation`.

## Delivery with the rangefinder

**Start Delivery** in Nexus sends the hook offset and margin to the bridge, which then runs on board:

1. Lower fast to `rangefinder height − hook offset − margin`.
2. Lower until touchdown (winch status "touched down" / "too light to lower").
3. Wait (default 3 s) for the hook to release, then raise fully (can be turned off).

**Hook offset** is the distance from the rangefinder down to the bottom of the hook (or payload)
when fully raised. Any manual winch command from Nexus cancels a running delivery.

## Things to confirm on the real winch

- Whether "lower/raise by length" (10113/10114) moves *by* the length or *to* the length.
  The bridges assume *by* and subtract the rope already out.
- Units of rope speed and the rope swing values (not given in the manual); Nexus shows raw values.
- The manual's CRC examples put the high byte first; all three implementations follow that.
