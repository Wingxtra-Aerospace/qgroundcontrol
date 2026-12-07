#!/usr/bin/env python3
"""
nexus_winch_bridge.py - Nexus serial winch bridge for a companion computer.

Same job and same Nexus protocol as nexus_winch.lua, for when the winch serial port is plugged
into the companion computer instead of the flight controller.

  winch serial  <->  this script  <->  MAVLink (mavlink-router / flight controller)  <->  Nexus

Needs:   pip install pymavlink pyserial
Example: python3 nexus_winch_bridge.py --serial /dev/ttyUSB0 --mavlink udpout:127.0.0.1:14560

The MAVLink endpoint must reach both the flight controller (for its system id, rangefinder, speed
and mission state) and Nexus (for the TUNNEL messages). With mavlink-router, add a UDP endpoint
for this script.

Standard MAVLink: the bridge is MAV_COMP_ID_WINCH (169). It answers MAV_CMD_DO_WINCH sent to that
component, runs DO_WINCH and NAV_SCRIPT_TIME (command 1 delivery, 2 pickup) mission items while
the vehicle flies a mission, and sends WINCH_STATUS at 1 Hz. See nexus_winch.lua for details.
"""

import argparse
import math
import os
import struct
import sys
import time

os.environ.setdefault("MAVLINK20", "1")     # TUNNEL is a MAVLink 2 message; must be set before importing pymavlink

import serial
from pymavlink import mavutil

VERSION = 2
PT_RAW = 0xA710
PT_CTRL = 0xA711
COMP_ID = 169                                 # MAV_COMP_ID_WINCH

MAV_CMD_DO_WINCH = 42600
MAV_CMD_NAV_SCRIPT_TIME = 42702
NST_DELIVERY, NST_PICKUP = 1, 2

REG_STOP = 10101
REG_LOWER_BOTTOM = 10102
REG_RAISE_FULL = 10104
REG_COMM_MODE = 10109
REG_ROPE_CUT = 10111
REG_RAISE_LEN = 10113
REG_LOWER_LEN = 10114
REG_RISE_SPEED = 50012          # int16 RPM, kept by the winch, cannot be changed while it moves
REG_DESCENT_SPEED = 50013

ST_HOLD, ST_CUT, ST_TOP, ST_BOTTOM, ST_RAISING, ST_LOWERING = 0, 1, 2, 3, 4, 5
ST_TOO_LIGHT, ST_ROPE_OUT = 8, 9

# sequence states, shared with Nexus (WinchController::sequenceStateText)
SEQ_IDLE, SEQ_FAST, SEQ_GROUND, SEQ_TOUCHED, SEQ_RAISING, SEQ_DONE = 0, 1, 2, 3, 4, 5
SEQ_CLEARING, SEQ_ATTACH, SEQ_RECOVER, SEQ_FAILED, SEQ_SETTLE = 6, 7, 8, 9, 10

SETTLE_SPEED = 0.5
SETTLE_HOLD_MS = 1500
SETTLE_TIMEOUT_MS = 20000
SETTLE_TIMEOUT_DO_MS = 60000
MOVING_SPEED = 2.0
CLR_STEP = 0.25
CLR_PAUSE_MS = 700
PICKUP_MAX_WAIT_MS = 600000
SPEED_READBACK_MS = 200         # after writing a speed register, before reading it back
SPEED_READ_TIMEOUT_MS = 500     # no answer to a speed read in this time counts as a miss
SPEED_MOTION_GUARD_MS = 500     # no speed writes this soon after a move command (telemetry lags)
SPEED_READ_MISSES = 3           # unanswered reads before speed control is turned off
SPEED_WRITE_TRIES = 2           # writes of one value that do not read back before it is turned off
REG_COMM_MODE_HI, REG_COMM_MODE_LO = REG_COMM_MODE >> 8, REG_COMM_MODE & 0xFF
RPM_MIN, RPM_MAX = 38, 228

SEV_CRITICAL, SEV_WARNING, SEV_INFO = 2, 4, 6


def now_ms():
    return int(time.monotonic() * 1000)


def is_nav_cmd(cmd):
    return cmd <= 95 or cmd in (MAV_CMD_NAV_SCRIPT_TIME, 42703, 213)


# --------------------------------------------------------------------------- winch protocol
def crc16(data: bytes) -> int:
    crc = 0xFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def stuff(frame: bytes) -> bytes:
    return frame[:1] + frame[1:].replace(b"\xEB", b"\xEB\x00")


def finalize(body: bytes) -> bytes:
    return stuff(body + struct.pack(">H", crc16(body)))  # CRC high byte first


def cmd_byte(reg: int, value: int) -> bytes:
    return finalize(struct.pack(">BBHB", 0xEB, 0x01, reg, value))


def cmd_len(reg: int, meters: float) -> bytes:
    cm = max(0, min(32767, int(round(meters * 100))))
    return finalize(struct.pack(">BBHH", 0xEB, 0x01, reg, cm))


def read_regs(reg: int, count: int) -> bytes:
    return finalize(struct.pack(">BBBHB", 0xEB, 0x04, 0x01, reg, count))


def set_reg(reg: int, value: int) -> bytes:
    # EB 10 [addr] [reg:2] [count] [bytes] [data...]
    return finalize(struct.pack(">BBBHBBh", 0xEB, 0x10, 0x01, reg, 1, 2, value))


def clean_rpm(rpm):
    rpm = int(rpm or 0)
    return 0 if rpm <= 0 else max(RPM_MIN, min(RPM_MAX, rpm))


class FrameParser:
    """Unstuffs the byte stream and returns complete CRC-valid frames (unstuffed, CRC included)."""

    def __init__(self):
        self.frame = None
        self.pending_header = False

    @staticmethod
    def _expected(f):
        if len(f) < 2:
            return -1
        fc = f[1]
        if fc == 0x01:
            if len(f) < 5:
                return -1
            reg = (f[3] << 8) | f[4]
            return 9 if reg in (REG_RAISE_LEN, REG_LOWER_LEN) else 8
        if fc == 0x03:
            return -1 if len(f) < 7 else 7 + f[6] + 2
        if fc == 0x10:
            return 8
        return 0

    def _add(self, b, out):
        self.frame.append(b)
        exp = self._expected(self.frame)
        if exp == 0 or len(self.frame) > 200:
            self.frame = None
            return
        if exp < 0 or len(self.frame) < exp:
            return
        f = bytes(self.frame)
        self.frame = None
        if crc16(f[:exp - 2]) == ((f[exp - 2] << 8) | f[exp - 1]):
            out.append(f)

    def push(self, data: bytes):
        out = []
        for b in data:
            if self.pending_header:
                self.pending_header = False
                if b == 0x00:
                    if self.frame is not None:
                        self._add(0xEB, out)
                    continue
                self.frame = bytearray([0xEB])
            if b == 0xEB:
                self.pending_header = True
            elif self.frame is not None:
                self._add(b, out)
        return out


# --------------------------------------------------------------------------- bridge
class Bridge:
    def __init__(self, args):
        self.args = args
        self.port = serial.Serial(args.serial, 115200, timeout=0)
        self.mav = mavutil.mavlink_connection(args.mavlink, source_system=1, source_component=COMP_ID)
        self.parser = FrameParser()

        self.vehicle_sysid = None
        self.vehicle_auto = False
        self.winch_status = -1
        self.winch_last = 0
        self.rope_len = 0.0
        self.winch_vin = 0.0
        self.winch_amps = 0.0
        self.winch_load = 0.0
        self.last_fault = -1

        self.gcs_sysid = None
        self.last_keepalive = 0
        self.failsafe_done = False

        self.rf_distance = None
        self.rf_last = 0
        self.speed = 0.0

        self.last_tlm_fwd = 0
        self.tlm_hz = args.telemetry_hz
        self.last_status = 0
        self.last_mode_req = 0

        # delivery settings, updated from Nexus keepalives
        self.cfg = dict(offset=args.hook_offset, margin=args.margin, auto_raise=True, dwell=args.dwell,
                        clear=args.clear, rope_max=args.rope_max, rpm=clean_rpm(args.speed_rpm),
                        slow_rpm=clean_rpm(args.slow_rpm))

        self.seq = SEQ_IDLE
        self.seq_t0 = 0
        self.seq_target = 0.0
        self.seq_pickup = False
        self.seq_mission = False
        self.seq_settle_timeout = SETTLE_TIMEOUT_MS
        self.seq_settled_since = None
        self.seq_dwell_ms = 3000
        self.seq_auto_raise = True
        self.seq_attach_wait_ms = 0
        self.seq_offset = self.seq_margin = 0.5
        self.seq_clear = 1.0
        self.seq_rope_max = 0.0
        self.clr_start_len = 0.0
        self.clr_last_step = 0
        self.clr_sent = 0               # slow speed: time the single slow raise was sent (0 = not yet)
        self.clr_done = False
        self.ground_sent = False        # lower-to-touchdown sent in SEQ_GROUND
        self.ground_slow = False        # SEQ_GROUND runs at the slow speed
        self.seq_rpm = 0
        self.seq_slow_rpm = 0
        # winch speed registers as read back from the winch (None = unknown, read before writing)
        self.spd_rise = None
        self.spd_desc = None
        self.spd_read_t = 0             # time of the pending read (0 = none)
        self.spd_next_t = 0             # no speed traffic before this time
        self.spd_misses = 0
        self.spd_tries = {}
        self.spd_failed = False         # speed control turned off for this session (winch did not cooperate)
        self.last_motion_t = 0          # last move command sent to the winch
        self.moving_warned = False

        # mission tracking
        self.mission_seq = -1
        self.mission_scan = None        # next item index we asked the autopilot for
        self.mission_scan_end = -1
        self.nst_seq = None             # NAV_SCRIPT_TIME item we are running

    # ---- output helpers
    def say(self, sev, text):
        print(f"[winch] {text}", flush=True)
        if self.vehicle_sysid is not None:
            self.mav.mav.statustext_send(sev, ("Winch: " + text)[:50].encode())

    def send_winch(self, frame: bytes):
        if len(frame) >= 4 and frame[1] == 0x01 and (frame[2], frame[3]) != (REG_COMM_MODE_HI, REG_COMM_MODE_LO):
            self.last_motion_t = now_ms()       # a move (or stop): hold off speed writes until telemetry shows it
        self.port.write(frame)

    def send_tunnel(self, ptype, data: bytes, target=None):
        if self.vehicle_sysid is None:
            return
        if target is None:
            target = self.gcs_sysid if self.gcs_sysid is not None else 0
        payload = list(data) + [0] * (128 - len(data))
        self.mav.mav.tunnel_send(target, 0, ptype, len(data), payload)

    def rangefinder_ok(self):
        return self.rf_distance is not None and now_ms() - self.rf_last < 1000

    def running(self):
        return self.seq not in (SEQ_IDLE, SEQ_DONE, SEQ_FAILED)

    # ---- winch speed (registers 50012/50013)
    def speed_targets(self):
        """(rise_rpm, descent_rpm) the winch should be set to now, or None to leave it alone."""
        if self.spd_failed:
            return None
        if self.running():
            rpm, slow = self.seq_rpm, self.seq_slow_rpm
        else:
            rpm, slow = self.cfg["rpm"], self.cfg["slow_rpm"]
        if rpm <= 0:
            return None
        rise = desc = rpm
        if self.running() and 0 < slow < rpm:
            if self.seq == SEQ_GROUND and self.ground_slow:
                desc = slow
            if self.seq == SEQ_CLEARING and not self.clr_done:
                rise = slow
        return rise, desc

    def slow_on(self):
        return not self.spd_failed and self.seq_rpm > 0 and 0 < self.seq_slow_rpm < self.seq_rpm

    def speed_fail(self, reason):
        if not self.spd_failed:
            self.spd_failed = True
            self.say(SEV_WARNING, "speed control off: " + reason)

    def winch_moving(self):
        return self.winch_status in (ST_RAISING, ST_LOWERING)

    def apply_speeds(self):
        """Keeps the winch speed registers at the wanted values.

        The winch keeps the values and cannot change them while it moves, so: read them first and
        write only a value that differs, only while the winch is stopped and not just after a move
        command, then read it back. If the winch does not answer or does not take the value, speed
        control is turned off and the sequences fall back to the winch's own speed.
        """
        tg = self.speed_targets()
        t = now_ms()
        if tg is None or t < self.spd_next_t or t - self.winch_last > 2000 or self.winch_moving():
            return
        if self.winch_status == ST_CUT or self.winch_status >= 10 or t - self.last_motion_t < SPEED_MOTION_GUARD_MS:
            return
        if self.spd_read_t:
            if t - self.spd_read_t < SPEED_READ_TIMEOUT_MS:
                return
            self.spd_read_t = 0
            self.spd_misses += 1
            if self.spd_misses >= SPEED_READ_MISSES:
                return self.speed_fail("winch does not answer the speed read")
        if self.spd_rise is None or self.spd_desc is None:
            self.send_winch(read_regs(REG_RISE_SPEED, 2))
            self.spd_read_t = t
            return
        for reg, want, have in ((REG_RISE_SPEED, tg[0], self.spd_rise), (REG_DESCENT_SPEED, tg[1], self.spd_desc)):
            if have != want:
                tries = self.spd_tries.get((reg, want), 0)
                if tries >= SPEED_WRITE_TRIES:
                    return self.speed_fail(f"winch did not take {want} RPM")
                self.spd_tries[(reg, want)] = tries + 1
                self.send_winch(set_reg(reg, want))
                self.spd_rise = self.spd_desc = None        # read back before trusting it
                self.spd_next_t = t + SPEED_READBACK_MS
                return
        self.spd_tries.clear()

    def on_speed_reply(self, rise, desc):
        self.spd_rise, self.spd_desc = rise, desc
        self.spd_read_t = 0
        self.spd_misses = 0

    def speeds_ready(self):
        tg = self.speed_targets()
        if tg is None:
            return True
        return (self.spd_rise, self.spd_desc) == tg and not self.spd_read_t and now_ms() >= self.spd_next_t

    def send_status(self):
        flags = (1 if now_ms() - self.winch_last < 2000 else 0) | (2 if self.rangefinder_ok() else 0)
        if self.seq_mission and self.running():
            flags |= 4
        if self.seq_pickup:
            flags |= 8                      # the last sequence is a pickup
        rf_cm = min(65535, int(self.rf_distance * 100)) if self.rangefinder_ok() else 0
        target_cm = max(0, min(65535, int(self.seq_target * 100)))
        data = struct.pack("<BBBBBHH", 0x81, VERSION, flags, self.seq, self.args.failsafe_action, rf_cm, target_cm)
        self.send_tunnel(PT_CTRL, data)

    def send_winch_status(self):
        if self.vehicle_sysid is None or now_ms() - self.winch_last > 2000:
            return
        st = self.winch_status
        flags = 0
        if not (st == ST_CUT or st >= 10):
            flags |= 1                      # HEALTHY
        if st == ST_TOP:
            flags |= 2                      # FULLY_RETRACTED
        if st in (ST_RAISING, ST_LOWERING):
            flags |= 4                      # MOVING
        if st == ST_HOLD:
            flags |= 16                     # LOCKED
        if st == ST_LOWERING:
            flags |= 32                     # DROPPING
        if st in (ST_BOTTOM, ST_TOO_LIGHT):
            flags |= 128                    # GROUND_SENSE
        if st == ST_RAISING:
            flags |= 256                    # RETRACTING
        if st == ST_CUT:
            flags |= 1024                   # ABANDON_LINE
        if self.seq == SEQ_ATTACH:
            flags |= 8192                   # LOAD_PAYLOAD
        tension = self.winch_load if self.winch_load > 0 else math.nan
        self.mav.mav.winch_status_send(int(time.time() * 1e6), self.rope_len, math.nan, tension,
                                       self.winch_vin, self.winch_amps, 32767, flags)

    # ---- sequence
    def nst_finish(self):
        """Ends a NAV_SCRIPT_TIME item by moving the mission on to the next item."""
        if self.nst_seq is not None:
            if self.mission_seq == self.nst_seq and self.vehicle_auto:
                self.mav.mav.mission_set_current_send(self.vehicle_sysid, 1, self.nst_seq + 1)
            self.nst_seq = None

    def seq_finish(self, state):
        self.seq = state
        self.nst_finish()

    def seq_fail(self, reason):
        self.say(SEV_WARNING, "sequence stopped: " + reason)
        if self.seq_mission and self.winch_status != ST_CUT and now_ms() - self.winch_last < 3000 and self.rope_len > 0.2:
            # flown by a mission: never let it continue with the hook hanging, bring it back up
            self.send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
            self.seq, self.seq_t0 = SEQ_RECOVER, now_ms()
            self.say(SEV_WARNING, "raising the hook before the mission continues")
            return
        self.send_winch(cmd_byte(REG_STOP, 0))
        self.seq_finish(SEQ_FAILED)

    def seq_begin_lower(self):
        self.seq_t0 = now_ms()
        if self.rangefinder_ok():
            height = self.rf_distance
            reach = height - self.seq_offset
            if self.seq_rope_max > 0 and reach > self.seq_rope_max + 0.05:
                return self.seq_fail(f"ground {reach:.1f}m below the hook, rope reaches {self.seq_rope_max:.1f}m")
            self.seq_target = height - self.seq_offset - self.seq_margin
            if self.seq_target - self.rope_len > 0.3:
                self.send_winch(cmd_len(REG_LOWER_LEN, self.seq_target - self.rope_len))
                self.seq = SEQ_FAST
                kind = "pickup" if self.seq_pickup else "delivery"
                self.say(SEV_INFO, f"{kind}: height {height:.2f}m, lowering to {self.seq_target:.2f}m")
                return
        else:
            self.say(SEV_WARNING, "rangefinder not healthy, lowering to touchdown only")
        self.seq_target = 0.0
        self.enter_ground(False)

    def enter_ground(self, slow):
        """Lower until touchdown; the command goes out once the speed registers are set."""
        self.ground_slow = slow
        self.ground_sent = False
        self.seq, self.seq_t0 = SEQ_GROUND, now_ms()

    def seq_start(self, pickup=False, mission=False, settle_timeout_ms=SETTLE_TIMEOUT_MS, offset=None, margin=None,
                  auto_raise=None, dwell_s=None, clear=None, rope_max=None, attach_wait_s=0, rpm=None, slow_rpm=None):
        if now_ms() - self.winch_last > 2000:
            self.say(SEV_WARNING, "no winch data, sequence not started")
            return False
        if self.winch_status == ST_CUT or self.winch_status >= 10:
            self.say(SEV_WARNING, f"winch fault {self.winch_status}, sequence not started")
            return False
        c = self.cfg
        self.seq_pickup = pickup
        self.seq_mission = mission
        self.seq_settle_timeout = settle_timeout_ms
        self.seq_offset = c["offset"] if offset is None else offset
        self.seq_margin = c["margin"] if margin is None else margin
        self.seq_auto_raise = c["auto_raise"] if auto_raise is None else auto_raise
        self.seq_dwell_ms = int((c["dwell"] if dwell_s is None else dwell_s) * 1000)
        self.seq_clear = c["clear"] if clear is None else clear
        self.seq_rope_max = c["rope_max"] if rope_max is None else rope_max
        self.seq_attach_wait_ms = int(attach_wait_s * 1000)
        self.seq_rpm = clean_rpm(c["rpm"] if rpm is None else rpm)
        self.seq_slow_rpm = clean_rpm(c["slow_rpm"] if slow_rpm is None else slow_rpm)
        if self.seq_rope_max <= 0:
            self.say(SEV_WARNING, "rope length not set (Nexus winch card or --rope-max), sequence not started")
            return False
        self.seq_target = 0.0
        self.moving_warned = False
        self.seq_settled_since = None
        self.seq, self.seq_t0 = SEQ_SETTLE, now_ms()
        if self.speed > SETTLE_SPEED:
            self.say(SEV_INFO, "waiting for the aircraft to hold position")
        return True

    def seq_start_clearing(self, t):
        if self.seq_clear > 0.05 and self.rope_len > 0.3:
            self.clr_start_len = self.rope_len
            self.clr_last_step = 0
            self.clr_sent = 0
            self.clr_done = False
            self.seq, self.seq_t0 = SEQ_CLEARING, t
        else:
            self.send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
            self.seq, self.seq_t0 = SEQ_RAISING, t

    def seq_abort(self, reason):
        self.send_winch(cmd_byte(REG_STOP, 0))
        if self.running():
            self.seq = SEQ_IDLE
            self.say(SEV_INFO, reason)
        self.nst_finish()

    def seq_update(self):
        if not self.running():
            return
        t = now_ms()
        elapsed = t - self.seq_t0
        st = self.winch_status
        if t - self.winch_last > 3000:
            self.winch_status = -1
            return self.seq_fail("winch data lost")
        if st == ST_CUT:
            self.say(SEV_CRITICAL, "rope cut, sequence ended")
            return self.seq_finish(SEQ_FAILED)
        if st >= 10 and self.seq != SEQ_RECOVER:
            return self.seq_fail(f"winch fault {st}")

        if self.rope_len > 0.5 and self.speed > MOVING_SPEED:
            if not self.moving_warned:
                self.moving_warned = True
                self.say(SEV_WARNING, f"aircraft moving {self.speed:.1f}m/s with {self.rope_len:.1f}m of rope out")
        elif self.speed < SETTLE_SPEED:
            self.moving_warned = False

        # never pay out more rope than is available, whatever the rangefinder said
        touched = st in (ST_BOTTOM, ST_TOO_LIGHT)
        if self.seq in (SEQ_FAST, SEQ_GROUND) and not touched and self.seq_rope_max > 0 and                 self.rope_len >= self.seq_rope_max - 0.05:
            return self.seq_fail(f"rope limit {self.seq_rope_max:.1f}m reached before touchdown")

        if self.seq == SEQ_SETTLE:
            if self.speed < SETTLE_SPEED:
                if self.seq_settled_since is None:
                    self.seq_settled_since = t
                if t - self.seq_settled_since >= SETTLE_HOLD_MS and self.speeds_ready():
                    self.seq_begin_lower()
            else:
                self.seq_settled_since = None
                if elapsed > self.seq_settle_timeout:
                    self.seq_fail(f"aircraft not holding position ({self.speed:.1f}m/s)")
        elif self.seq == SEQ_FAST:
            if st in (ST_BOTTOM, ST_TOO_LIGHT):
                self.seq, self.seq_t0 = (SEQ_ATTACH if self.seq_pickup else SEQ_TOUCHED), t
            elif self.rope_len >= self.seq_target - 0.15 or (st == ST_HOLD and elapsed > 2000):
                if not self.slow_on():
                    self.send_winch(cmd_byte(REG_LOWER_BOTTOM, 0xFF))
                    self.seq, self.seq_t0 = SEQ_GROUND, t
                    self.ground_slow, self.ground_sent = False, True
                elif not self.winch_moving():
                    # stopped at the fast target: switch to the slow speed for the last part
                    self.enter_ground(True)
            elif elapsed > 120000:
                self.seq_fail("timeout lowering")
        elif self.seq == SEQ_GROUND:
            if not self.ground_sent:
                if self.speeds_ready():
                    self.send_winch(cmd_byte(REG_LOWER_BOTTOM, 0xFF))
                    self.ground_sent, self.seq_t0 = True, t
                elif elapsed > 5000:
                    self.speed_fail("could not set the winch speed in time")
                return
            if st in (ST_BOTTOM, ST_TOO_LIGHT):
                self.say(SEV_INFO, f"touchdown at {self.rope_len:.2f}m")
                if self.seq_pickup:
                    self.seq, self.seq_t0 = SEQ_ATTACH, t
                    if self.seq_attach_wait_ms > 0:
                        self.say(SEV_INFO, f"hook at the ground, raising in {self.seq_attach_wait_ms // 1000}s")
                    else:
                        self.say(SEV_INFO, "hook at the ground, waiting for payload attached")
                else:
                    self.seq, self.seq_t0 = SEQ_TOUCHED, t
            elif st == ST_ROPE_OUT:
                self.seq_fail("rope fully out before touchdown")
            elif elapsed > 120000:
                self.seq_fail("timeout waiting for touchdown")
        elif self.seq == SEQ_TOUCHED:
            if elapsed >= self.seq_dwell_ms:
                if self.seq_auto_raise or self.seq_mission:
                    self.seq_start_clearing(t)
                else:
                    self.seq_finish(SEQ_DONE)
                    self.say(SEV_INFO, "touchdown, auto raise off")
        elif self.seq == SEQ_ATTACH:
            if (self.seq_attach_wait_ms > 0 and elapsed >= self.seq_attach_wait_ms) or elapsed > PICKUP_MAX_WAIT_MS:
                if self.seq_attach_wait_ms == 0:
                    self.say(SEV_WARNING, "no payload confirmation, raising")
                self.seq_start_clearing(t)
        elif self.seq == SEQ_CLEARING and self.slow_on():
            # one move at the slow speed, then back to the normal speed for the full raise
            raised = self.clr_start_len - self.rope_len
            if not self.clr_done:
                if not self.clr_sent:
                    if self.speeds_ready():
                        self.send_winch(cmd_len(REG_RAISE_LEN, self.seq_clear))
                        self.clr_sent = t
                elif not self.winch_moving() and (raised >= self.seq_clear - 0.05 or self.rope_len < 0.3 or
                                                  t - self.clr_sent > 1500):
                    self.clr_done = True        # the raise-by-length move has ended
            elif self.speeds_ready() and not self.winch_moving():
                self.send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
                self.seq, self.seq_t0 = SEQ_RAISING, t
            if self.seq == SEQ_CLEARING and elapsed > 90000:
                self.seq_fail("timeout raising slowly")
        elif self.seq == SEQ_CLEARING:
            # raise in short steps so the hook comes up slowly and does not snag the package
            raised = self.clr_start_len - self.rope_len
            moving = st in (ST_RAISING, ST_LOWERING)
            if raised >= self.seq_clear - 0.05 or self.rope_len < 0.3:
                self.send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
                self.seq, self.seq_t0 = SEQ_RAISING, t
            elif not moving and t - self.clr_last_step >= CLR_PAUSE_MS + 300:
                self.send_winch(cmd_len(REG_RAISE_LEN, min(CLR_STEP, self.seq_clear - raised)))
                self.clr_last_step = t
            elif elapsed > 60000:
                self.seq_fail("timeout raising slowly")
        elif self.seq in (SEQ_RAISING, SEQ_RECOVER):
            if st == ST_TOP:
                if self.seq == SEQ_RECOVER:
                    self.say(SEV_INFO, "hook raised after the failure")
                    self.seq_finish(SEQ_FAILED)
                else:
                    self.say(SEV_INFO, "pickup complete, payload raised" if self.seq_pickup else "delivery complete, hook raised")
                    self.seq_finish(SEQ_DONE)
            elif elapsed > 180000:
                self.send_winch(cmd_byte(REG_STOP, 0))
                self.say(SEV_WARNING, "timeout raising")
                self.seq_finish(SEQ_FAILED)

    # ---- MAV_CMD_DO_WINCH
    def do_winch(self, action, length, rate, from_mission):
        action = int(round(action))
        if action in (4, 9):
            return self.seq_start(pickup=(action == 9), mission=from_mission,
                                  settle_timeout_ms=SETTLE_TIMEOUT_DO_MS if from_mission else SETTLE_TIMEOUT_MS)
        if self.running():
            self.seq_abort("sequence cancelled by DO_WINCH")
        if action in (0, 3, 5):
            self.send_winch(cmd_byte(REG_STOP, 0))
        elif action == 1:
            if length > 0:
                self.send_winch(cmd_len(REG_LOWER_LEN, length))
            elif length < 0:
                self.send_winch(cmd_len(REG_RAISE_LEN, -length))
        elif action == 2:
            if rate > 0:
                self.send_winch(cmd_byte(REG_LOWER_BOTTOM, 0xFF))
            elif rate < 0:
                self.send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
            else:
                self.send_winch(cmd_byte(REG_STOP, 0))
        elif action == 6:
            self.send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
        elif action == 8:
            self.say(SEV_CRITICAL, "DO_WINCH abandon line: cutting rope")
            self.send_winch(cmd_byte(REG_ROPE_CUT, 0xFF))
        else:
            self.say(SEV_WARNING, f"DO_WINCH action {action} not supported")
            return False
        return True

    # ---- missions: read the active item and the DO commands after it from the autopilot
    def on_mission_current(self, seq):
        if seq == self.mission_seq:
            return
        self.mission_seq = seq
        if self.nst_seq is not None and seq != self.nst_seq:
            # the NAV_SCRIPT_TIME item ended (timeout, mode change) while we were still working
            self.nst_seq = None
            if self.running():
                self.say(SEV_WARNING, "mission item ended during the sequence")
                if self.seq not in (SEQ_RAISING, SEQ_RECOVER):
                    self.seq_fail("mission moved on")
        if self.vehicle_auto and seq >= 1:          # item 0 is home
            self.mission_scan, self.mission_scan_end = seq, seq + 10
            self.request_mission_item(seq)

    def request_mission_item(self, seq):
        self.mav.mav.mission_request_int_send(self.vehicle_sysid, 1, seq, 0)

    def on_mission_item(self, msg):
        if self.mission_scan is None or msg.seq != self.mission_scan:
            return
        cmd = msg.command
        if msg.seq == self.mission_seq:
            if cmd == MAV_CMD_NAV_SCRIPT_TIME and int(msg.param1) in (NST_DELIVERY, NST_PICKUP):
                self.mission_scan = None
                pickup = int(msg.param1) == NST_PICKUP
                arg1 = msg.param3
                kwargs = dict(pickup=pickup, mission=True)
                if arg1 > 0:
                    kwargs["attach_wait_s" if pickup else "dwell_s"] = arg1
                if self.seq_start(**kwargs):
                    self.nst_seq = msg.seq
                else:
                    self.nst_seq = msg.seq
                    self.nst_finish()
                return
        elif is_nav_cmd(cmd):
            self.mission_scan = None
            return
        elif cmd == MAV_CMD_DO_WINCH:
            self.mission_scan = None
            self.do_winch(msg.param2, msg.param3, msg.param4, True)
            return
        if msg.seq + 1 > self.mission_scan_end:
            self.mission_scan = None
            return
        self.mission_scan = msg.seq + 1
        self.request_mission_item(self.mission_scan)

    # ---- inputs
    def on_frame(self, f: bytes):
        forward = True
        if f[1] == 0x03 and len(f) >= 53 and ((f[3] << 8) | f[4]) == 30000:
            # data starts at f[7]: uptime(4) run(4) rope_used(4) status(1) motor(1) sar(1) vin(2) bus(2)
            # phase(2) rpm(2) speed(2) length(2) cutter(2) load(2) ...
            self.winch_status = f[19]
            self.winch_vin = struct.unpack(">h", f[22:24])[0] / 100.0
            self.winch_amps = struct.unpack(">h", f[24:26])[0] / 100.0
            self.rope_len = struct.unpack(">h", f[32:34])[0] / 100.0
            self.winch_load = struct.unpack(">h", f[36:38])[0] / 10.0
            self.winch_last = now_ms()
            if (self.winch_status == ST_CUT or self.winch_status >= 10) and self.winch_status != self.last_fault:
                self.say(SEV_CRITICAL, f"fault status {self.winch_status}")
            self.last_fault = self.winch_status
            t = now_ms()
            if self.tlm_hz <= 0 or t - self.last_tlm_fwd < 1000 // self.tlm_hz - 10:
                forward = False
            else:
                self.last_tlm_fwd = t
        elif f[1] == 0x03 and len(f) >= 13 and ((f[3] << 8) | f[4]) == REG_RISE_SPEED and f[6] >= 4:
            self.on_speed_reply(*struct.unpack(">hh", f[7:11]))
        if forward:
            self.send_tunnel(PT_RAW, stuff(f))

    def on_ctrl(self, data: bytes, sysid: int):
        cmd = data[0]
        if cmd == 0x01:
            self.gcs_sysid = sysid
            self.last_keepalive = now_ms()
            if self.failsafe_done:
                self.failsafe_done = False
                self.say(SEV_INFO, "Nexus link restored")
            if len(data) >= 11:
                offset_cm, margin_cm, auto_raise, dwell, clear_cm, rope_cm = struct.unpack("<HHBBHH", data[1:11])
                self.cfg.update(offset=offset_cm / 100, margin=margin_cm / 100, auto_raise=auto_raise != 0,
                                dwell=dwell, clear=clear_cm / 100, rope_max=rope_cm / 100)
            if len(data) >= 13:
                rpm, slow = clean_rpm(data[11]), clean_rpm(data[12])
                if (rpm, slow) != (self.cfg["rpm"], self.cfg["slow_rpm"]):
                    self.spd_failed = False         # new speeds from Nexus: try again
                    self.spd_tries.clear()
                    self.spd_misses = 0
                self.cfg.update(rpm=rpm, slow_rpm=slow)
        elif cmd == 0x02 and len(data) >= 7:
            offset_cm, margin_cm, auto_raise, dwell = struct.unpack("<HHBB", data[1:7])
            kwargs = dict(offset=offset_cm / 100, margin=margin_cm / 100, auto_raise=auto_raise != 0, dwell_s=dwell)
            if len(data) >= 11:
                clear_cm, rope_cm = struct.unpack("<HH", data[7:11])
                kwargs.update(clear=clear_cm / 100, rope_max=rope_cm / 100)
            if len(data) >= 13:
                kwargs.update(rpm=data[11], slow_rpm=data[12])
            self.seq_start(**kwargs)
        elif cmd == 0x03:
            self.seq_abort("sequence aborted")
        elif cmd == 0x04 and len(data) >= 2:
            self.tlm_hz = data[1]
        elif cmd == 0x05 and len(data) >= 9:
            offset_cm, margin_cm, clear_cm, rope_cm = struct.unpack("<HHHH", data[1:9])
            speeds = dict(rpm=data[9], slow_rpm=data[10]) if len(data) >= 11 else {}
            self.seq_start(pickup=True, offset=offset_cm / 100, margin=margin_cm / 100, clear=clear_cm / 100,
                           rope_max=rope_cm / 100, **speeds)
        elif cmd == 0x06:
            if self.seq == SEQ_ATTACH:
                self.say(SEV_INFO, "payload attached, raising")
                self.seq_start_clearing(now_ms())

    def handle_mavlink(self):
        while True:
            try:
                msg = self.mav.recv_match(blocking=False)
            except OSError:
                return      # e.g. UDP socket not ready yet or peer gone; try again next loop
            if msg is None:
                return
            mtype = msg.get_type()
            src_sys, src_comp = msg.get_srcSystem(), msg.get_srcComponent()
            from_vehicle = src_sys == self.vehicle_sysid and src_comp == 1
            if mtype == "HEARTBEAT" and src_comp == 1 and msg.type != mavutil.mavlink.MAV_TYPE_GCS:
                if self.vehicle_sysid != src_sys:
                    self.vehicle_sysid = src_sys
                    self.mav.mav.srcSystem = src_sys      # appear as part of the vehicle to Nexus
                    self.say(SEV_INFO, f"bridge v{VERSION} started")
                # AUTO is custom mode 3 on copter, 10 on plane and rover
                auto_mode = 3 if msg.type in (2, 13, 14, 15, 4) else 10
                auto = msg.custom_mode == auto_mode
                if auto and not self.vehicle_auto:
                    self.mission_seq = -1               # re-read the active item on entering AUTO
                self.vehicle_auto = auto
            elif mtype == "DISTANCE_SENSOR" and src_sys == self.vehicle_sysid and msg.orientation == self.args.rf_orientation:
                if msg.min_distance <= msg.current_distance <= msg.max_distance:
                    self.rf_distance = msg.current_distance / 100.0
                    self.rf_last = now_ms()
            elif mtype == "VFR_HUD" and from_vehicle:
                self.speed = msg.groundspeed
            elif mtype == "MISSION_CURRENT" and from_vehicle:
                self.on_mission_current(msg.seq)
            elif mtype == "MISSION_ITEM_INT" and from_vehicle and msg.target_component == COMP_ID:
                self.on_mission_item(msg)
            elif mtype == "COMMAND_LONG" and msg.command == MAV_CMD_DO_WINCH and \
                    msg.target_system == self.vehicle_sysid and msg.target_component == COMP_ID:
                ok = self.do_winch(msg.param2, msg.param3, msg.param4, False)
                result = mavutil.mavlink.MAV_RESULT_ACCEPTED if ok else mavutil.mavlink.MAV_RESULT_DENIED
                self.mav.mav.command_ack_send(MAV_CMD_DO_WINCH, result, 0, 0, src_sys, src_comp)
            elif mtype == "TUNNEL" and msg.target_system in (0, self.vehicle_sysid):
                data = bytes(msg.payload[:msg.payload_length])
                if msg.payload_type == PT_RAW:
                    if self.running():
                        self.seq_abort("sequence cancelled by manual command")
                    self.send_winch(data)
                elif msg.payload_type == PT_CTRL and data:
                    self.on_ctrl(data, src_sys)

    def check_failsafe(self):
        if self.gcs_sysid is None or self.failsafe_done:
            return
        if now_ms() - self.last_keepalive < self.args.failsafe_timeout * 1000:
            return
        self.failsafe_done = True
        if self.running():
            self.say(SEV_WARNING, "Nexus link lost, sequence continues on board")
            return
        if self.winch_status in (ST_LOWERING, ST_RAISING):
            if self.args.failsafe_action == 1:
                self.send_winch(cmd_byte(REG_STOP, 0))
                self.say(SEV_WARNING, "Nexus link lost, winch stopped")
            elif self.args.failsafe_action == 2:
                self.send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
                self.say(SEV_WARNING, "Nexus link lost, raising winch")

    def run(self):
        print(f"Nexus winch bridge v{VERSION}: {self.args.serial} <-> {self.args.mavlink}", flush=True)
        while True:
            data = self.port.read(512)
            if data:
                for f in self.parser.push(data):
                    self.on_frame(f)
            t = now_ms()
            if t - self.winch_last > 2000 and t - self.last_mode_req > 2000:
                self.send_winch(cmd_byte(REG_COMM_MODE, 1))
                self.last_mode_req = t
            self.handle_mavlink()
            self.seq_update()
            self.apply_speeds()
            self.check_failsafe()
            if t - self.last_status >= 1000:
                self.last_status = t
                self.send_status()
                self.send_winch_status()
            time.sleep(0.01)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--serial", required=True, help="winch serial device, e.g. /dev/ttyUSB0")
    p.add_argument("--mavlink", required=True, help="pymavlink connection string, e.g. udpout:127.0.0.1:14560")
    p.add_argument("--failsafe-action", type=int, default=1, choices=(0, 1, 2), help="link loss during a manual move: 0 nothing, 1 stop, 2 raise")
    p.add_argument("--failsafe-timeout", type=float, default=5.0, help="seconds without Nexus before the failsafe acts")
    p.add_argument("--telemetry-hz", type=int, default=5, help="winch telemetry frames forwarded to Nexus per second")
    p.add_argument("--rf-orientation", type=int, default=25, help="rangefinder orientation for deliveries (25 = down)")
    p.add_argument("--hook-offset", type=float, default=0.5, help="m, rangefinder to hook bottom (Nexus overrides when connected)")
    p.add_argument("--margin", type=float, default=0.5, help="m, fast lowering stops this far above the ground")
    p.add_argument("--dwell", type=float, default=3, help="s, wait at touchdown before raising")
    p.add_argument("--clear", type=float, default=1.0, help="m raised slowly after touchdown so the hook clears the package (0 off)")
    p.add_argument("--speed-rpm", type=int, default=0, help="winch motor speed 38-228 RPM written to the winch while stopped (0 = leave the winch setting; Nexus sets it when connected)")
    p.add_argument("--slow-rpm", type=int, default=0, help="slower speed for the final approach and the clear-hook raise (0 = raise in short steps)")
    p.add_argument("--rope-max", type=float, default=0, help="m of rope the winch may pay out; sequences are refused until it is set (Nexus sets it when connected)")
    args = p.parse_args()
    try:
        Bridge(args).run()
    except KeyboardInterrupt:
        sys.exit(0)


if __name__ == "__main__":
    main()
