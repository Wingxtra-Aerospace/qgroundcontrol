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
4. The vehicle should report `Winch: bridge v2 started`.

Parameters created by the script:

| Param | Default | Meaning |
|---|---|---|
| `NXW_ENABLE` | 1 | 0 disables the bridge |
| `NXW_SER_IDX` | 0 | which Scripting port (0 = first port set to protocol 28) |
| `NXW_FS_ACT` | 1 | link loss during a manual move: 0 nothing, 1 stop, 2 raise fully |
| `NXW_FS_TMO` | 5 | seconds without Nexus before the failsafe acts |
| `NXW_TLM_HZ` | 5 | telemetry frames per second forwarded to Nexus (the winch sends 10) |
| `NXW_RF_ORNT` | 25 | rangefinder orientation used for deliveries (25 = down) |
| `NXW_HOOK_OFS` | 0.5 | m, rangefinder to hook bottom when fully raised |
| `NXW_MARGIN` | 0.5 | m, fast lowering stops this far above the ground |
| `NXW_DWELL` | 3 | s, wait at touchdown before raising |
| `NXW_AUTO_RS` | 1 | raise after a delivery touchdown |
| `NXW_CLR_LEN` | 1.0 | m raised slowly after touchdown so the hook clears the package (0 off) |
| `NXW_ROPE_MAX` | 0 | m of rope the winch may pay out. Required: sequences are refused until it is set. Ground further than this is refused and lowering stops when it is reached |
| `NXW_RPM` | 0 | winch motor speed, 38–228 RPM (0 = leave the winch's own setting) |
| `NXW_SLOW_RPM` | 0 | slower speed for the last part of lowering and the clear-hook raise, below `NXW_RPM` (0 = raise in short steps) |

The last eight are copied from the Nexus winch card whenever Nexus is connected, so missions flown
without a link use the values last set in Nexus.

## Companion computer (Python)

```
pip install pymavlink pyserial
python3 nexus_winch_bridge.py --serial /dev/ttyUSB0 --mavlink udpout:127.0.0.1:14560
```

With mavlink-router, add a UDP endpoint for the bridge so it sees the flight controller
(system id, `DISTANCE_SENSOR`) and Nexus. Options mirror the Lua parameters:
`--failsafe-action`, `--failsafe-timeout`, `--telemetry-hz`, `--rf-orientation`, and the delivery
defaults `--hook-offset`, `--margin`, `--dwell`, `--clear`, `--rope-max`, `--speed-rpm`, `--slow-rpm` (Nexus overrides these while
connected). The bridge uses component id 169 (`MAV_COMP_ID_WINCH`).

## Delivery and pickup

**Rope length** (winch card, Delivery settings) is the most rope the winch may pay out. Delivery
and pickup are blocked until it is set. The highest you can hover and still reach the ground is
`rope length + hook offset` above the drop point; the card shows it, and in a mission the waypoint
before the winch item must be at that height or lower (the aircraft holds at that waypoint's
altitude while the winch works).

**Start Delivery** in Nexus checks the aircraft is holding position (under 1 m/s) and that the rope
reaches the ground. Then the bridge runs on board:

1. Wait for the aircraft to hold position (below 0.5 m/s for 1.5 s, up to 20 s).
2. Refuse if the ground is further below the hook than the rope length. While lowering, stop at
   the rope length even without a rangefinder reading.
3. Lower fast to `rangefinder height − hook offset − margin`.
4. Lower until touchdown (winch status "touched down" / "too light to lower"), at the slow speed
   when one is set.
5. Wait (default 3 s) for the hook to release.
6. Raise the first metre slowly so the hook clears the package: in one move at the slow speed
   when one is set, otherwise in 0.25 m steps.
7. Raise fully at the normal speed (can be turned off; missions always raise).

**Winch speed** (winch card, Delivery settings). The XD winch sets the motor speed in RPM
(registers 50012 rise and 50013 descent; 38–228 RPM is about 0.1–0.6 m/s, roughly 0.16 m of rope
per turn, varying with how much rope is on the drum). It cannot change speed while it moves, so the
bridges write the speed only while the winch is stopped, at points where it stops anyway: before
lowering, at the fast-lowering target, at touchdown and after the slow raise, and never within
0.5 s of a move command (telemetry lags). The winch keeps the setting, so the bridges read the
registers first and write only a value that differs (a restart with unchanged settings writes
nothing), then read it back. With a slow speed each delivery changes the registers four times;
with only *Winch speed* set it is written once. The normal speed is restored whenever the winch is
idle, so manual moves from the card use it too. If the winch does not answer the read or does not
take a value, the bridge warns "speed control off" and the sequences carry on at the winch's own
speed with the step raise, until the speeds are changed in Nexus. With *Winch speed* 0 the bridges
never read or write these registers.

**Pickup** lowers the empty hook the same way and waits at the ground. When the ground crew has
attached the payload, press **Payload Attached, Raise**: the bridge lifts it slowly, then raises fully.

**Hook offset** is the distance from the rangefinder down to the bottom of the hook (or payload)
when fully raised. Any manual winch command from Nexus cancels a running sequence. If the
aircraft moves faster than 2 m/s with rope out, the bridge warns once.

## Missions and standard MAVLink

- **Winch delivery / pickup** (Plan view, `MAV_CMD_NAV_SCRIPT_TIME`, command 1 delivery, 2 pickup):
  the aircraft holds position while the sequence runs, then the mission continues. *Wait* is the
  time at touchdown for a delivery, or the time at the ground before raising for a pickup (0 = wait
  for **Payload Attached** in Nexus, up to 10 minutes). Keep *Time limit* longer than the
  sequence: if the item ends first, the bridge raises the hook and stops. With the Lua bridge the
  item ends as soon as the sequence is done; the companion bridge moves the mission on to the next
  item itself.
- **Winch** (`MAV_CMD_DO_WINCH`, in a mission or as a command): stop, lower/raise by length, lower
  to touchdown / raise fully (rate sign), deliver, pickup ("load payload"), raise fully, cut rope
  ("abandon line"). A DO command starts when the waypoint before it starts, so deliver and pickup
  wait up to 60 s for the aircraft to stop first; prefer the plan item above. With the Lua bridge
  the autopilot itself also answers the command (reporting that it has no winch).
- Both bridges send `WINCH_STATUS` at 1 Hz for other ground stations and logs.
- A failed mission sequence raises the hook before the mission continues.

## Things to confirm on the real winch

- Speed register write (function 0x10): confirmed against the manufacturer's examples; both
  bridges produce them byte for byte, e.g. 50012 = 114 RPM is `EB 10 01 C3 5C 01 02 00 72 EF 40`
  and 50013 = 40 RPM is `EB 10 01 C3 5D 01 02 00 28 14 FD`.
- Speed register read (function 0x04, `EB 04 01 C3 5C 02 [crc:2]`): not yet confirmed. The bridges
  read before writing and read back after; if the winch does not answer, they warn "speed control
  off" and never write the speed.
- The manufacturer has not used speed changes in a delivery like this and cannot rule out
  problems: bench test before flying (speed 0 keeps the old behaviour). On the bench, check there
  is no "speed control off" warning and that the speed visibly changes.
- Whether the winch stores the speed in flash on every write (four writes per delivery with a slow
  speed set).

- Whether "lower/raise by length" (10113/10114) moves *by* the length or *to* the length.
  The bridges assume *by* and subtract the rope already out.
- Units of rope speed and the rope swing values (not given in the manual); Nexus shows raw values.
- The manual's CRC examples put the high byte first; all three implementations follow that.
