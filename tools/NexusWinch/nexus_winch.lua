--[[
  nexus_winch.lua - Nexus serial winch bridge for ArduPilot (XD series winch, 115200 8N1)

  Wiring: winch serial TX/RX/GND to a spare flight controller UART.
  Setup:  SCR_ENABLE=1, SERIALx_PROTOCOL=28 (Scripting), SERIALx_BAUD=115, reboot,
          copy this file to APM/scripts/ on the SD card, reboot again.

  Nexus talks to this script with MAVLink TUNNEL messages:
    payload_type 0xA710  raw winch frame, exactly as on the serial wire (both directions)
    payload_type 0xA711  control, Nexus -> here:
                           0x01 keepalive [offset_cm u16][margin_cm u16][auto_raise u8][dwell_s u8]
                                          [clear_cm u16][rope_max_cm u16][speed_rpm u8][slow_rpm u8]
                                          (settings are optional)
                           0x02 delivery  [offset_cm u16][margin_cm u16][auto_raise u8][dwell_s u8]
                                          [clear_cm u16][rope_max_cm u16][speed_rpm u8][slow_rpm u8]
                                          (the last four optional)
                           0x03 abort
                           0x04 telemetry rate [hz u8]
                           0x05 pickup    [offset_cm u16][margin_cm u16][clear_cm u16][rope_max_cm u16]
                                          [speed_rpm u8][slow_rpm u8]   (speeds optional)
                           0x06 payload attached (pickup continues with the raise)
                         status, here -> Nexus, 1 Hz:
                           0x81 [ver][flags][seq][fs_act][rf_cm u16][target_cm u16]
                                flags bit0 winch seen, bit1 rangefinder ok, bit2 started by mission,
                                      bit3 the last sequence is a pickup

  Standard MAVLink, so missions and other ground stations can use the winch too:
    MAV_CMD_DO_WINCH (42600) in a mission or as COMMAND_LONG. Action (param2):
      0 relax / 3 lock / 5 hold: stop     1 relative length: lower (+) or raise (-) param3 metres
      2 rate: lower to touchdown (+), raise fully (-), stop (0)     4 deliver: delivery sequence
      6 retract: raise fully     8 abandon line: cut the rope     9 load payload: pickup sequence
      A DO command starts when the waypoint before it starts, so the delivery waits until the
      aircraft has stopped (up to 60 s) before lowering.
    MAV_CMD_NAV_SCRIPT_TIME (42702), "Winch delivery" in the Nexus plan view. The aircraft holds
      position until the sequence ends, then the mission continues.
      command 1 delivery (arg1 = wait before raising in s, 0 uses the Nexus setting)
      command 2 pickup   (arg1 = seconds at the ground before raising, 0 waits for Nexus to
                          confirm the payload is attached)
    WINCH_STATUS (9005) is sent at 1 Hz.

  On board, without Nexus:
    - Delivery: wait for the aircraft to hold position, check the rope reaches the ground,
      fast lower to (height - hook offset - margin), lower until touchdown, wait, raise the first
      part slowly so the hook clears the package, then raise fully. Keeps running if the link drops.
    - Pickup: lower to touchdown, wait for "payload attached", raise slowly, then fully.
    - Link loss failsafe for manual winch moves (NXW_FS_ACT).
    - Winch faults are reported as STATUSTEXT and logged.

  Parameters (NXW_*). The delivery settings are copied from Nexus whenever it is connected, so
  missions flown without a link use the last values set in Nexus.
    NXW_ENABLE   1     0 disables the script
    NXW_SER_IDX  0     which Scripting serial port (0 = first port with SERIALx_PROTOCOL=28)
    NXW_FS_ACT   1     link loss during a manual move: 0 nothing, 1 stop, 2 raise fully
    NXW_FS_TMO   5     seconds without Nexus before the failsafe acts
    NXW_TLM_HZ   5     winch telemetry frames forwarded to Nexus per second (winch sends 10)
    NXW_RF_ORNT  25    rangefinder orientation used for deliveries (25 = downward)
    NXW_HOOK_OFS 0.5   m, rangefinder to hook bottom when fully raised
    NXW_MARGIN   0.5   m, fast lowering stops this far above the ground
    NXW_DWELL    3     s, wait at touchdown before raising
    NXW_AUTO_RS  1     raise after a delivery touchdown
    NXW_CLR_LEN  1.0   m raised slowly after touchdown so the hook clears the package (0 off)
    NXW_ROPE_MAX 0     m of rope the winch may pay out; sequences are refused until it is set, refuse
                       ground further than this and stop lowering when it is reached
    NXW_RPM      0     winch motor speed 38-228 RPM, written to the winch (registers 50012/50013)
                       while it is stopped; 0 leaves the winch's own setting
    NXW_SLOW_RPM 0     slower speed for the final approach and the clear-hook raise, below NXW_RPM;
                       0 raises in short steps instead
  The winch keeps these values and cannot change them while it moves. The script reads them first
  and writes only a value that differs, only while the winch is stopped and not just after a move
  command, then reads it back. If the winch does not answer or does not take the value, speed
  control is turned off (STATUSTEXT warning) and sequences use the winch's own speed.
--]]

local VERSION = 2
local LOOP_MS = 20
local TUNNEL_ID = 385
local COMMAND_LONG_ID = 76
local WINCH_STATUS_ID = 9005
local PT_RAW = 0xA710
local PT_CTRL = 0xA711
local MAV_SEVERITY_CRITICAL, MAV_SEVERITY_WARNING, MAV_SEVERITY_INFO = 2, 4, 6
local MAV_CMD_DO_WINCH = 42600
local MAV_CMD_NAV_SCRIPT_TIME = 42702
local NST_DELIVERY, NST_PICKUP = 1, 2

-- winch registers
local REG_STOP = 10101
local REG_LOWER_BOTTOM = 10102
local REG_RAISE_FULL = 10104
local REG_COMM_MODE = 10109
local REG_ROPE_CUT = 10111
local REG_RAISE_LEN = 10113
local REG_LOWER_LEN = 10114
local REG_RISE_SPEED = 50012      -- int16 RPM, kept by the winch, cannot be changed while it moves
local REG_DESCENT_SPEED = 50013

-- winch status codes
local ST_HOLD, ST_CUT, ST_TOP, ST_BOTTOM, ST_RAISING, ST_LOWERING = 0, 1, 2, 3, 4, 5
local ST_TOO_LIGHT, ST_ROPE_OUT = 8, 9

-- delivery / pickup tuning
local SETTLE_SPEED = 0.5         -- m/s, aircraft counts as holding below this
local SETTLE_HOLD_MS = 1500      -- for this long
local SETTLE_TIMEOUT_MS = 20000  -- Nexus or NAV_SCRIPT_TIME start: aircraft should already be holding
local SETTLE_TIMEOUT_DO_MS = 60000 -- DO_WINCH starts while flying to the waypoint
local MOVING_SPEED = 2.0         -- m/s with rope out: warn
local CLR_STEP = 0.25            -- m per slow raise step
local CLR_PAUSE_MS = 700         -- pause between slow raise steps
local PICKUP_MAX_WAIT_MS = 600000
local SPEED_READBACK_MS = 200    -- after writing a speed register, before reading it back
local SPEED_READ_TIMEOUT_MS = 500 -- no answer to a speed read in this time counts as a miss
local SPEED_MOTION_GUARD_MS = 500 -- no speed writes this soon after a move command (telemetry lags)
local SPEED_READ_MISSES = 3      -- unanswered reads before speed control is turned off
local SPEED_WRITE_TRIES = 2      -- writes of one value that do not read back before it is turned off
local RPM_MIN, RPM_MAX = 38, 228

-- ---------------------------------------------------------------- parameters
local PARAM_TABLE_KEY = 77
assert(param:add_table(PARAM_TABLE_KEY, "NXW_", 14), "nexus_winch: could not add param table")
param:add_param(PARAM_TABLE_KEY, 1, "ENABLE", 1)
param:add_param(PARAM_TABLE_KEY, 2, "SER_IDX", 0)
param:add_param(PARAM_TABLE_KEY, 3, "FS_ACT", 1)
param:add_param(PARAM_TABLE_KEY, 4, "FS_TMO", 5)
param:add_param(PARAM_TABLE_KEY, 5, "TLM_HZ", 5)
param:add_param(PARAM_TABLE_KEY, 6, "RF_ORNT", 25)
param:add_param(PARAM_TABLE_KEY, 7, "HOOK_OFS", 0.5)
param:add_param(PARAM_TABLE_KEY, 8, "MARGIN", 0.5)
param:add_param(PARAM_TABLE_KEY, 9, "DWELL", 3)
param:add_param(PARAM_TABLE_KEY, 10, "AUTO_RS", 1)
param:add_param(PARAM_TABLE_KEY, 11, "CLR_LEN", 1.0)
param:add_param(PARAM_TABLE_KEY, 12, "ROPE_MAX", 0)
param:add_param(PARAM_TABLE_KEY, 13, "RPM", 0)
param:add_param(PARAM_TABLE_KEY, 14, "SLOW_RPM", 0)

local NXW_ENABLE = Parameter("NXW_ENABLE")
local NXW_SER_IDX = Parameter("NXW_SER_IDX")
local NXW_FS_ACT = Parameter("NXW_FS_ACT")
local NXW_FS_TMO = Parameter("NXW_FS_TMO")
local NXW_TLM_HZ = Parameter("NXW_TLM_HZ")
local NXW_RF_ORNT = Parameter("NXW_RF_ORNT")
local NXW_HOOK_OFS = Parameter("NXW_HOOK_OFS")
local NXW_MARGIN = Parameter("NXW_MARGIN")
local NXW_DWELL = Parameter("NXW_DWELL")
local NXW_AUTO_RS = Parameter("NXW_AUTO_RS")
local NXW_CLR_LEN = Parameter("NXW_CLR_LEN")
local NXW_ROPE_MAX = Parameter("NXW_ROPE_MAX")
local NXW_RPM = Parameter("NXW_RPM")
local NXW_SLOW_RPM = Parameter("NXW_SLOW_RPM")

local function my_sysid()
  return param:get("MAV_SYSID") or param:get("SYSID_THISMAV") or 1
end

local function now_ms()
  return millis():toint()
end

local function say(sev, text)
  gcs:send_text(sev, "Winch: " .. text)
end

-- ---------------------------------------------------------------- serial
local port = serial:find_serial(NXW_SER_IDX:get())
if not port then
  say(MAV_SEVERITY_WARNING, "no Scripting serial port (set SERIALx_PROTOCOL=28)")
  return
end
port:begin(115200)
port:set_flow_control(0)

local function serial_write(s)
  if port.writestring then
    port:writestring(s)
  else
    for i = 1, #s do port:write(s:byte(i)) end
  end
end

local function serial_read()
  local n = port:available():toint()
  if n <= 0 then return nil end
  if port.readstring then return port:readstring(n) end
  local t = {}
  for i = 1, n do
    local b = port:read()
    if b < 0 then break end
    t[#t + 1] = string.char(b)
  end
  return table.concat(t)
end

-- ---------------------------------------------------------------- winch protocol
local function crc16(s)
  local crc = 0xFFFF
  for i = 1, #s do
    crc = crc ~ s:byte(i)
    for _ = 1, 8 do
      if (crc & 1) ~= 0 then crc = (crc >> 1) ~ 0xA001 else crc = crc >> 1 end
    end
  end
  return crc
end

-- adds 0x00 after every 0xEB except the header
local function stuff(s)
  return s:sub(1, 1) .. s:sub(2):gsub("\xEB", "\xEB\x00")
end

local function finalize(body)
  return stuff(body .. string.pack(">I2", crc16(body)))   -- CRC high byte first
end

local function cmd_byte(reg, value)
  return finalize(string.pack(">BBI2B", 0xEB, 0x01, reg, value))
end

local function cmd_len(reg, meters)
  local cm = math.floor(meters * 100 + 0.5)
  if cm < 0 then cm = 0 elseif cm > 32767 then cm = 32767 end
  return finalize(string.pack(">BBI2I2", 0xEB, 0x01, reg, cm))
end

-- read registers: EB 04 [addr] [reg:2] [count]
local function read_regs(reg, count)
  return finalize(string.pack(">BBBI2B", 0xEB, 0x04, 0x01, reg, count))
end

-- settings register: EB 10 [addr] [reg:2] [count] [bytes] [data...]
local function set_reg(reg, value)
  return finalize(string.pack(">BBBI2BBi2", 0xEB, 0x10, 0x01, reg, 1, 2, value))
end

local function clean_rpm(rpm)
  rpm = math.floor((rpm or 0) + 0.5)
  if rpm <= 0 then return 0 end
  if rpm < RPM_MIN then return RPM_MIN elseif rpm > RPM_MAX then return RPM_MAX end
  return rpm
end

local last_motion_ms = 0          -- last move command sent to the winch

local function send_winch(frame)
  if #frame >= 4 and frame:byte(2) == 0x01 and not (frame:byte(3) == (REG_COMM_MODE >> 8) and frame:byte(4) == (REG_COMM_MODE & 0xFF)) then
    last_motion_ms = now_ms()      -- a move (or stop): hold off speed writes until telemetry shows it
  end
  serial_write(frame)
end

-- streaming frame parser (unstuffs, checks length and CRC)
local frame = nil        -- table of bytes of the frame being collected
local pending_header = false

local function expected_len(f)
  local n = #f
  if n < 2 then return -1 end
  local fc = f[2]
  if fc == 0x01 then
    if n < 5 then return -1 end
    local reg = (f[4] << 8) | f[5]
    return (reg == REG_RAISE_LEN or reg == REG_LOWER_LEN) and 9 or 8
  elseif fc == 0x03 then
    if n < 7 then return -1 end
    return 7 + f[7] + 2
  elseif fc == 0x10 then
    return 8
  end
  return 0
end

local on_frame -- forward declaration

local function add_byte(b)
  frame[#frame + 1] = b
  local exp = expected_len(frame)
  if exp == 0 or #frame > 200 then frame = nil return end
  if exp < 0 or #frame < exp then return end
  local body = string.char(table.unpack(frame, 1, exp - 2))
  local rx = (frame[exp - 1] << 8) | frame[exp]
  local f = frame
  frame = nil
  if crc16(body) == rx then on_frame(f, body .. string.char(f[exp - 1], f[exp])) end
end

local function parse_bytes(s)
  for i = 1, #s do
    local b = s:byte(i)
    if pending_header then
      pending_header = false
      if b == 0x00 then
        if frame then add_byte(0xEB) end
        goto continue
      end
      frame = { 0xEB }
    end
    if b == 0xEB then
      pending_header = true
    elseif frame then
      add_byte(b)
    end
    ::continue::
  end
end

-- ---------------------------------------------------------------- state
local winch_status = -1
local winch_last_ms = 0
local rope_len = 0
local winch_vin = 0
local winch_amps = 0
local winch_load = 0
local last_fault_status = -1

local gcs_chan = nil
local gcs_sysid = 0
local last_keepalive_ms = 0
local failsafe_done = false

local last_tlm_fwd_ms = 0
local tlm_rate_override = nil
local last_status_ms = 0
local last_mode_req_ms = 0

-- sequence states, shared with Nexus (WinchController::sequenceStateText)
local SEQ_IDLE, SEQ_FAST, SEQ_GROUND, SEQ_TOUCHED, SEQ_RAISING, SEQ_DONE = 0, 1, 2, 3, 4, 5
local SEQ_CLEARING, SEQ_ATTACH, SEQ_RECOVER, SEQ_FAILED, SEQ_SETTLE = 6, 7, 8, 9, 10
local seq = SEQ_IDLE
local seq_t0 = 0
local seq_target = 0
local seq_pickup = false
local seq_mission = false         -- started by a mission item: on failure raise the hook back up
local seq_settle_timeout = SETTLE_TIMEOUT_MS
local seq_settled_since = nil
local seq_dwell_ms = 3000
local seq_auto_raise = true
local seq_attach_wait_ms = 0      -- pickup: 0 waits for Nexus, otherwise raise after this long
local seq_offset, seq_margin, seq_clear, seq_rope_max = 0.5, 0.5, 1.0, 0
local clr_start_len = 0
local clr_last_step_ms = 0
local clr_sent_ms = 0             -- slow speed: when the single slow raise was sent (0 = not yet)
local clr_done = false
local ground_sent = false         -- lower-to-touchdown sent in SEQ_GROUND
local ground_slow = false         -- SEQ_GROUND runs at the slow speed
local seq_rpm, seq_slow_rpm = 0, 0
-- winch speed registers as read back from the winch (nil = unknown, read before writing)
local spd_rise, spd_desc = nil, nil
local spd_read_ms = 0             -- time of the pending read (0 = none)
local spd_next_ms = 0             -- no speed traffic before this time
local spd_misses = 0
local spd_tries = {}
local spd_failed = false          -- speed control turned off (winch did not cooperate)
local spd_cfg = nil               -- last rpm settings from Nexus, to retry after a change
local moving_warned = false

-- NAV_SCRIPT_TIME bookkeeping
local nst_id = nil                -- id of the item we are running
local nst_finished_id = nil       -- id we already reported done (ArduPilot may still report it)

-- DO_WINCH in missions
local last_nav_index = -1

local function seq_running()
  return seq ~= SEQ_IDLE and seq ~= SEQ_DONE and seq ~= SEQ_FAILED
end

local function status_is_fault(s)
  return s == ST_CUT or s >= 10
end

local function horizontal_speed()
  local v = ahrs:get_velocity_NED()
  if not v then return 0 end
  return math.sqrt(v:x() * v:x() + v:y() * v:y())
end

-- settings from Nexus are kept in the NXW_ parameters so missions without a link use them
local function set_if_changed(p, value)
  if math.abs(p:get() - value) > 0.001 then p:set_and_save(value) end
end

local function store_settings(offset_m, margin_m, auto_raise, dwell_s, clear_m, rope_max_m, rpm, slow_rpm)
  set_if_changed(NXW_HOOK_OFS, offset_m)
  set_if_changed(NXW_MARGIN, margin_m)
  set_if_changed(NXW_AUTO_RS, auto_raise and 1 or 0)
  set_if_changed(NXW_DWELL, dwell_s)
  if clear_m then set_if_changed(NXW_CLR_LEN, clear_m) end
  if rope_max_m then set_if_changed(NXW_ROPE_MAX, rope_max_m) end
  if rpm then set_if_changed(NXW_RPM, rpm) end
  if slow_rpm then set_if_changed(NXW_SLOW_RPM, slow_rpm) end
end

-- ---------------------------------------------------------------- MAVLink
mavlink:init(10, 2)   -- queue length, number of message ids
mavlink:register_rx_msgid(TUNNEL_ID)
mavlink:register_rx_msgid(COMMAND_LONG_ID)

local function tunnel_payload(ptype, target, data)
  return string.pack("<I2BBB", ptype, target, 0, #data) .. data .. string.rep("\0", 128 - #data)
end

local function send_to_gcs(ptype, data)
  if gcs_chan == nil then return end
  mavlink:send_chan(gcs_chan, TUNNEL_ID, tunnel_payload(ptype, gcs_sysid, data))
end

local function send_all_chans(msgid, payload)
  for chan = 0, 7 do
    if mavlink:send_chan(chan, msgid, payload) == nil then break end
  end
end

local function rangefinder_ok()
  local o = NXW_RF_ORNT:get()
  return rangefinder:has_data_orient(o) and rangefinder:status_orient(o) == 4
end

local function send_status()
  local o = NXW_RF_ORNT:get()
  local rf_ok = rangefinder_ok()
  local rf_cm = rf_ok and math.floor(rangefinder:distance_orient(o) * 100) or 0
  if rf_cm > 65535 then rf_cm = 65535 end
  local flags = 0
  if now_ms() - winch_last_ms < 2000 then flags = flags | 1 end
  if rf_ok then flags = flags | 2 end
  if seq_mission and seq_running() then flags = flags | 4 end
  if seq_pickup then flags = flags | 8 end
  local target_cm = math.floor(seq_target * 100)
  if target_cm < 0 then target_cm = 0 elseif target_cm > 65535 then target_cm = 65535 end
  local data = string.pack("<BBBBBI2I2", 0x81, VERSION, flags, seq, NXW_FS_ACT:get(), rf_cm, target_cm)
  if gcs_chan ~= nil then
    send_to_gcs(PT_CTRL, data)
  else
    -- Nexus not known yet: announce on every channel so it can find us
    send_all_chans(TUNNEL_ID, tunnel_payload(PT_CTRL, 0, data))
  end
end

-- standard WINCH_STATUS so other ground stations and logs see the winch
local function send_winch_status()
  if now_ms() - winch_last_ms > 2000 then return end
  local flags = 0
  if not status_is_fault(winch_status) then flags = flags | 1 end       -- HEALTHY
  if winch_status == ST_TOP then flags = flags | 2 end                  -- FULLY_RETRACTED
  if winch_status == ST_RAISING or winch_status == ST_LOWERING then flags = flags | 4 end -- MOVING
  if winch_status == ST_HOLD then flags = flags | 16 end                -- LOCKED
  if winch_status == ST_LOWERING then flags = flags | 32 end            -- DROPPING
  if winch_status == ST_BOTTOM or winch_status == ST_TOO_LIGHT then flags = flags | 128 end -- GROUND_SENSE
  if winch_status == ST_RAISING then flags = flags | 256 end            -- RETRACTING
  if winch_status == ST_CUT then flags = flags | 1024 end               -- ABANDON_LINE
  if seq == SEQ_ATTACH then flags = flags | 8192 end                    -- LOAD_PAYLOAD
  local nan = 0 / 0
  local tension = winch_load > 0 and winch_load or nan
  -- fields in MAVLink wire order: time_usec, line_length, speed, tension, voltage, current, status, temperature
  local payload = string.pack("<I8fffffI4i2", millis():toint() * 1000, rope_len, nan, tension, winch_vin, winch_amps, flags, 32767)
  send_all_chans(WINCH_STATUS_ID, payload)
end

-- ---------------------------------------------------------------- winch speed
local function winch_moving()
  return winch_status == ST_RAISING or winch_status == ST_LOWERING
end

local function slow_on()
  return not spd_failed and seq_rpm > 0 and seq_slow_rpm > 0 and seq_slow_rpm < seq_rpm
end

local function speed_fail(reason)
  if not spd_failed then
    spd_failed = true
    say(MAV_SEVERITY_WARNING, "speed control off: " .. reason)
  end
end

-- rise and descent RPM the winch should be set to now, or nil to leave it alone
local function speed_targets()
  if spd_failed then return nil end
  local running = seq_running()
  local rpm, slow
  if running then rpm, slow = seq_rpm, seq_slow_rpm
  else rpm, slow = clean_rpm(NXW_RPM:get()), clean_rpm(NXW_SLOW_RPM:get()) end
  if rpm <= 0 then return nil end
  local rise, desc = rpm, rpm
  if running and slow > 0 and slow < rpm then
    if seq == SEQ_GROUND and ground_slow then desc = slow end
    if seq == SEQ_CLEARING and not clr_done then rise = slow end
  end
  return rise, desc
end

-- keeps the winch speed registers at the wanted values: read first, write only a value that
-- differs while the winch is stopped, then read it back
local function apply_speeds()
  local rise, desc = speed_targets()
  if not rise then return end
  local t = now_ms()
  if t < spd_next_ms or t - winch_last_ms > 2000 or winch_moving() or status_is_fault(winch_status) then return end
  if t - last_motion_ms < SPEED_MOTION_GUARD_MS then return end
  if spd_read_ms ~= 0 then
    if t - spd_read_ms < SPEED_READ_TIMEOUT_MS then return end
    spd_read_ms = 0
    spd_misses = spd_misses + 1
    if spd_misses >= SPEED_READ_MISSES then speed_fail("winch does not answer the speed read") return end
  end
  if spd_rise == nil or spd_desc == nil then
    send_winch(read_regs(REG_RISE_SPEED, 2))
    spd_read_ms = t
    return
  end
  for _, w in ipairs({ { REG_RISE_SPEED, rise, spd_rise }, { REG_DESCENT_SPEED, desc, spd_desc } }) do
    local reg, want, have = w[1], w[2], w[3]
    if have ~= want then
      local key = reg * 1000 + want
      local tries = spd_tries[key] or 0
      if tries >= SPEED_WRITE_TRIES then speed_fail(string.format("winch did not take %d RPM", want)) return end
      spd_tries[key] = tries + 1
      send_winch(set_reg(reg, want))
      spd_rise, spd_desc = nil, nil        -- read back before trusting it
      spd_next_ms = t + SPEED_READBACK_MS
      return
    end
  end
  spd_tries = {}
end

local function speeds_ready()
  local rise, desc = speed_targets()
  if not rise then return true end
  return spd_rise == rise and spd_desc == desc and spd_read_ms == 0 and now_ms() >= spd_next_ms
end

-- ---------------------------------------------------------------- sequence
local function nst_finish()
  if nst_id ~= nil then
    vehicle:nav_script_time_done(nst_id)
    nst_finished_id = nst_id
    nst_id = nil
  end
end

local function seq_finish(state)
  seq = state
  nst_finish()
end

local function seq_fail(reason)
  say(MAV_SEVERITY_WARNING, "sequence stopped: " .. reason)
  if seq_mission and winch_status ~= ST_CUT and now_ms() - winch_last_ms < 3000 and rope_len > 0.2 then
    -- flown by a mission: never let it continue with the hook hanging, bring it back up
    send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
    seq, seq_t0 = SEQ_RECOVER, now_ms()
    say(MAV_SEVERITY_WARNING, "raising the hook before the mission continues")
    return
  end
  send_winch(cmd_byte(REG_STOP, 0))
  seq_finish(SEQ_FAILED)
end

-- lower until touchdown; the command goes out once the speed registers are set
local function enter_ground(slow)
  ground_slow = slow
  ground_sent = false
  seq, seq_t0 = SEQ_GROUND, now_ms()
end

-- first step once the aircraft holds position
local function seq_begin_lower()
  seq_t0 = now_ms()
  if rangefinder_ok() then
    local height = rangefinder:distance_orient(NXW_RF_ORNT:get())
    local reach_needed = height - seq_offset
    if seq_rope_max > 0 and reach_needed > seq_rope_max + 0.05 then
      seq_fail(string.format("ground %.1fm below the hook, rope reaches %.1fm", reach_needed, seq_rope_max))
      return
    end
    seq_target = height - seq_offset - seq_margin
    if seq_target - rope_len > 0.3 then
      -- lower-by-length is relative to the current rope position
      send_winch(cmd_len(REG_LOWER_LEN, seq_target - rope_len))
      seq = SEQ_FAST
      say(MAV_SEVERITY_INFO, string.format("%s: height %.2fm, lowering to %.2fm", seq_pickup and "pickup" or "delivery", height, seq_target))
      return
    end
  else
    say(MAV_SEVERITY_WARNING, "rangefinder not healthy, lowering to touchdown only")
  end
  seq_target = 0
  enter_ground(false)
end

-- opts: pickup, mission, settle_timeout_ms, offset, margin, auto_raise, dwell_s, clear, rope_max, attach_wait_s,
--       rpm, slow_rpm
local function seq_start(opts)
  if now_ms() - winch_last_ms > 2000 then
    say(MAV_SEVERITY_WARNING, "no winch data, sequence not started")
    return false
  end
  if status_is_fault(winch_status) then
    say(MAV_SEVERITY_WARNING, "winch fault " .. winch_status .. ", sequence not started")
    return false
  end
  seq_pickup = opts.pickup or false
  seq_mission = opts.mission or false
  seq_settle_timeout = opts.settle_timeout_ms or SETTLE_TIMEOUT_MS
  seq_offset = opts.offset or NXW_HOOK_OFS:get()
  seq_margin = opts.margin or NXW_MARGIN:get()
  if opts.auto_raise == nil then seq_auto_raise = NXW_AUTO_RS:get() ~= 0 else seq_auto_raise = opts.auto_raise end
  seq_dwell_ms = math.floor((opts.dwell_s or NXW_DWELL:get()) * 1000)
  seq_clear = opts.clear or NXW_CLR_LEN:get()
  seq_rope_max = opts.rope_max or NXW_ROPE_MAX:get()
  seq_attach_wait_ms = math.floor((opts.attach_wait_s or 0) * 1000)
  seq_rpm = clean_rpm(opts.rpm or NXW_RPM:get())
  seq_slow_rpm = clean_rpm(opts.slow_rpm or NXW_SLOW_RPM:get())
  if seq_rope_max <= 0 then
    say(MAV_SEVERITY_WARNING, "rope length not set (Nexus winch card or NXW_ROPE_MAX), sequence not started")
    return false
  end
  seq_target = 0
  moving_warned = false
  seq_settled_since = nil
  seq, seq_t0 = SEQ_SETTLE, now_ms()
  if horizontal_speed() > SETTLE_SPEED then
    say(MAV_SEVERITY_INFO, "waiting for the aircraft to hold position")
  end
  return true
end

local function seq_start_clearing(t)
  if seq_clear > 0.05 and rope_len > 0.3 then
    clr_start_len = rope_len
    clr_last_step_ms = 0
    clr_sent_ms = 0
    clr_done = false
    seq, seq_t0 = SEQ_CLEARING, t
  else
    send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
    seq, seq_t0 = SEQ_RAISING, t
  end
end

local function seq_update()
  if not seq_running() then return end
  local t = now_ms()
  local elapsed = t - seq_t0

  if t - winch_last_ms > 3000 then
    winch_status = -1
    seq_fail("winch data lost")
    return
  end
  if winch_status == ST_CUT then
    say(MAV_SEVERITY_CRITICAL, "rope cut, sequence ended")
    seq_finish(SEQ_FAILED)
    return
  end
  if status_is_fault(winch_status) and seq ~= SEQ_RECOVER then seq_fail("winch fault " .. winch_status) return end

  -- warn once if the aircraft flies off with the rope out
  local speed = horizontal_speed()
  if rope_len > 0.5 and speed > MOVING_SPEED then
    if not moving_warned then
      moving_warned = true
      say(MAV_SEVERITY_WARNING, string.format("aircraft moving %.1fm/s with %.1fm of rope out", speed, rope_len))
    end
  elseif speed < SETTLE_SPEED then
    moving_warned = false
  end

  -- never pay out more rope than is available, whatever the rangefinder said
  local touched = winch_status == ST_BOTTOM or winch_status == ST_TOO_LIGHT
  if (seq == SEQ_FAST or seq == SEQ_GROUND) and not touched and seq_rope_max > 0 and rope_len >= seq_rope_max - 0.05 then
    seq_fail(string.format("rope limit %.1fm reached before touchdown", seq_rope_max))
    return
  end

  if seq == SEQ_SETTLE then
    if speed < SETTLE_SPEED then
      seq_settled_since = seq_settled_since or t
      if t - seq_settled_since >= SETTLE_HOLD_MS and speeds_ready() then seq_begin_lower() end
    else
      seq_settled_since = nil
      if elapsed > seq_settle_timeout then
        seq_fail(string.format("aircraft not holding position (%.1fm/s)", speed))
      end
    end
  elseif seq == SEQ_FAST then
    if winch_status == ST_BOTTOM or winch_status == ST_TOO_LIGHT then
      seq, seq_t0 = (seq_pickup and SEQ_ATTACH or SEQ_TOUCHED), t
    elseif rope_len >= seq_target - 0.15 or (winch_status == ST_HOLD and elapsed > 2000) then
      if not slow_on() then
        send_winch(cmd_byte(REG_LOWER_BOTTOM, 0xFF))
        seq, seq_t0 = SEQ_GROUND, t
        ground_slow, ground_sent = false, true
      elseif not winch_moving() then
        -- stopped at the fast target: switch to the slow speed for the last part
        enter_ground(true)
      end
    elseif elapsed > 120000 then
      seq_fail("timeout lowering")
    end
  elseif seq == SEQ_GROUND then
    if not ground_sent then
      if speeds_ready() then
        send_winch(cmd_byte(REG_LOWER_BOTTOM, 0xFF))
        ground_sent, seq_t0 = true, t
      elseif elapsed > 5000 then
        speed_fail("could not set the winch speed in time")
      end
      return
    end
    if winch_status == ST_BOTTOM or winch_status == ST_TOO_LIGHT then
      say(MAV_SEVERITY_INFO, string.format("touchdown at %.2fm", rope_len))
      if seq_pickup then
        seq, seq_t0 = SEQ_ATTACH, t
        say(MAV_SEVERITY_INFO, seq_attach_wait_ms > 0
            and string.format("hook at the ground, raising in %ds", seq_attach_wait_ms // 1000)
            or "hook at the ground, waiting for payload attached")
      else
        seq, seq_t0 = SEQ_TOUCHED, t
      end
    elseif winch_status == ST_ROPE_OUT then
      seq_fail("rope fully out before touchdown")
    elseif elapsed > 120000 then
      seq_fail("timeout waiting for touchdown")
    end
  elseif seq == SEQ_TOUCHED then
    if elapsed >= seq_dwell_ms then
      if seq_auto_raise or seq_mission then
        seq_start_clearing(t)
      else
        seq_finish(SEQ_DONE)
        say(MAV_SEVERITY_INFO, "touchdown, auto raise off")
      end
    end
  elseif seq == SEQ_ATTACH then
    if (seq_attach_wait_ms > 0 and elapsed >= seq_attach_wait_ms) or elapsed > PICKUP_MAX_WAIT_MS then
      if seq_attach_wait_ms == 0 then say(MAV_SEVERITY_WARNING, "no payload confirmation, raising") end
      seq_start_clearing(t)
    end
  elseif seq == SEQ_CLEARING and slow_on() then
    -- one move at the slow speed, then back to the normal speed for the full raise
    local raised = clr_start_len - rope_len
    if not clr_done then
      if clr_sent_ms == 0 then
        if speeds_ready() then
          send_winch(cmd_len(REG_RAISE_LEN, seq_clear))
          clr_sent_ms = t
        end
      elseif not winch_moving() and (raised >= seq_clear - 0.05 or rope_len < 0.3 or t - clr_sent_ms > 1500) then
        clr_done = true           -- the raise-by-length move has ended
      end
    elseif speeds_ready() and not winch_moving() then
      send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
      seq, seq_t0 = SEQ_RAISING, t
    end
    if seq == SEQ_CLEARING and elapsed > 90000 then seq_fail("timeout raising slowly") end
  elseif seq == SEQ_CLEARING then
    -- raise in short steps so the hook comes up slowly and does not snag the package
    local raised = clr_start_len - rope_len
    local moving = winch_status == ST_RAISING or winch_status == ST_LOWERING
    if raised >= seq_clear - 0.05 or rope_len < 0.3 then
      send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
      seq, seq_t0 = SEQ_RAISING, t
    elseif not moving and t - clr_last_step_ms >= CLR_PAUSE_MS + 300 then
      send_winch(cmd_len(REG_RAISE_LEN, math.min(CLR_STEP, seq_clear - raised)))
      clr_last_step_ms = t
    elseif elapsed > 60000 then
      seq_fail("timeout raising slowly")
    end
  elseif seq == SEQ_RAISING or seq == SEQ_RECOVER then
    if winch_status == ST_TOP then
      if seq == SEQ_RECOVER then
        say(MAV_SEVERITY_INFO, "hook raised after the failure")
        seq_finish(SEQ_FAILED)
      else
        say(MAV_SEVERITY_INFO, seq_pickup and "pickup complete, payload raised" or "delivery complete, hook raised")
        seq_finish(SEQ_DONE)
      end
    elseif elapsed > 180000 then
      send_winch(cmd_byte(REG_STOP, 0))
      say(MAV_SEVERITY_WARNING, "timeout raising")
      seq_finish(SEQ_FAILED)
    end
  end
end

local function seq_abort(reason)
  send_winch(cmd_byte(REG_STOP, 0))
  if seq_running() then
    seq = SEQ_IDLE
    say(MAV_SEVERITY_INFO, reason)
  end
  nst_finish()
end

-- ---------------------------------------------------------------- MAV_CMD_DO_WINCH
local function do_winch(action, length, rate, from_mission)
  action = math.floor(action + 0.5)
  if action == 4 or action == 9 then
    seq_start({ pickup = action == 9, mission = from_mission, settle_timeout_ms = from_mission and SETTLE_TIMEOUT_DO_MS or SETTLE_TIMEOUT_MS })
    return
  end
  if seq_running() then seq_abort("sequence cancelled by DO_WINCH") end
  if action == 0 or action == 3 or action == 5 then
    send_winch(cmd_byte(REG_STOP, 0))
  elseif action == 1 then
    if length > 0 then send_winch(cmd_len(REG_LOWER_LEN, length))
    elseif length < 0 then send_winch(cmd_len(REG_RAISE_LEN, -length)) end
  elseif action == 2 then
    if rate > 0 then send_winch(cmd_byte(REG_LOWER_BOTTOM, 0xFF))
    elseif rate < 0 then send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
    else send_winch(cmd_byte(REG_STOP, 0)) end
  elseif action == 6 then
    send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
  elseif action == 8 then
    say(MAV_SEVERITY_CRITICAL, "DO_WINCH abandon line: cutting rope")
    send_winch(cmd_byte(REG_ROPE_CUT, 0xFF))
  else
    say(MAV_SEVERITY_WARNING, "DO_WINCH action " .. action .. " not supported")
  end
end

local function is_nav_cmd(id)
  return id <= 95 or id == MAV_CMD_NAV_SCRIPT_TIME or id == 42703 or id == 213
end

-- DO commands after the active waypoint run when it starts: look for DO_WINCH there
local function check_mission_do_winch()
  if mission:state() ~= 1 then last_nav_index = -1 return end   -- 1 = running
  local idx = mission:get_current_nav_index()
  if idx == last_nav_index then return end
  last_nav_index = idx
  local n = mission:num_commands()
  for i = idx + 1, math.min(idx + 10, n - 1) do
    local item = mission:get_item(i)
    if not item then break end
    local id = item:command()
    if is_nav_cmd(id) then break end
    if id == MAV_CMD_DO_WINCH then
      do_winch(item:param2(), item:param3(), item:param4(), true)
      break
    end
  end
end

-- NAV_SCRIPT_TIME: the aircraft holds while we run, then the mission continues
local function check_nav_script_time()
  local id, cmd, arg1 = vehicle:nav_script_time()
  if id == nil then
    if nst_id ~= nil and seq_running() then
      -- the item ended (timeout, mode change) while we were still working: get the hook up
      say(MAV_SEVERITY_WARNING, "mission item ended during the sequence")
      nst_id = nil
      if seq ~= SEQ_RAISING and seq ~= SEQ_RECOVER then seq_fail("mission moved on") end
    end
    nst_id = nil
    return
  end
  if id == nst_id or id == nst_finished_id then return end
  if cmd ~= NST_DELIVERY and cmd ~= NST_PICKUP then return end      -- another script's command
  nst_id = id
  local opts = { pickup = cmd == NST_PICKUP, mission = true }
  if arg1 and arg1 > 0 then
    if cmd == NST_PICKUP then opts.attach_wait_s = arg1 else opts.dwell_s = arg1 end
  end
  if not seq_start(opts) then nst_finish() end
end

-- ---------------------------------------------------------------- Nexus control
local function handle_ctrl(data, chan, sysid)
  local cmd = data:byte(1)
  if cmd == 0x01 then
    gcs_chan, gcs_sysid = chan, sysid
    last_keepalive_ms = now_ms()
    if failsafe_done then
      failsafe_done = false
      say(MAV_SEVERITY_INFO, "Nexus link restored")
    end
    if #data >= 11 then
      local offset_cm, margin_cm, auto_raise, dwell, clear_cm, rope_cm = string.unpack("<I2I2BBI2I2", data, 2)
      local rpm, slow_rpm
      if #data >= 13 then
        rpm, slow_rpm = clean_rpm(data:byte(12)), clean_rpm(data:byte(13))
        local key = rpm * 1000 + slow_rpm
        if spd_cfg ~= nil and spd_cfg ~= key then
          spd_failed, spd_tries, spd_misses = false, {}, 0   -- new speeds from Nexus: try again
        end
        spd_cfg = key
      end
      store_settings(offset_cm / 100, margin_cm / 100, auto_raise ~= 0, dwell, clear_cm / 100, rope_cm / 100, rpm, slow_rpm)
    end
  elseif cmd == 0x02 and #data >= 7 then
    local offset_cm, margin_cm, auto_raise, dwell = string.unpack("<I2I2BB", data, 2)
    local opts = { offset = offset_cm / 100, margin = margin_cm / 100, auto_raise = auto_raise ~= 0, dwell_s = dwell }
    if #data >= 11 then
      local clear_cm, rope_cm = string.unpack("<I2I2", data, 8)
      opts.clear, opts.rope_max = clear_cm / 100, rope_cm / 100
    end
    if #data >= 13 then opts.rpm, opts.slow_rpm = data:byte(12), data:byte(13) end
    seq_start(opts)
  elseif cmd == 0x03 then
    seq_abort("sequence aborted")
  elseif cmd == 0x04 and #data >= 2 then
    tlm_rate_override = data:byte(2)
  elseif cmd == 0x05 and #data >= 9 then
    local offset_cm, margin_cm, clear_cm, rope_cm = string.unpack("<I2I2I2I2", data, 2)
    local opts = { pickup = true, offset = offset_cm / 100, margin = margin_cm / 100, clear = clear_cm / 100, rope_max = rope_cm / 100 }
    if #data >= 11 then opts.rpm, opts.slow_rpm = data:byte(10), data:byte(11) end
    seq_start(opts)
  elseif cmd == 0x06 then
    if seq == SEQ_ATTACH then
      say(MAV_SEVERITY_INFO, "payload attached, raising")
      seq_start_clearing(now_ms())
    end
  end
end

local function handle_mavlink()
  for _ = 1, 4 do
    local msg, chan = mavlink:receive_chan()
    if not msg then return end
    if msg:byte(1) == 0xFD and #msg >= 10 then
      local len = msg:byte(2)
      local sysid = msg:byte(6)
      local msgid = msg:byte(8) | (msg:byte(9) << 8) | (msg:byte(10) << 16)
      local payload = msg:sub(11, 10 + len)
      if msgid == TUNNEL_ID then
        payload = payload .. string.rep("\0", 133 - #payload)
        local ptype, tsys, _, plen = string.unpack("<I2BBB", payload)
        if (tsys == 0 or tsys == my_sysid()) and plen <= 128 then
          local data = payload:sub(6, 5 + plen)
          if ptype == PT_RAW then
            -- any manual command from Nexus overrides a running sequence
            if seq_running() then seq_abort("sequence cancelled by manual command") end
            send_winch(data)
          elseif ptype == PT_CTRL and plen >= 1 then
            handle_ctrl(data, chan, sysid)
          end
        end
      elseif msgid == COMMAND_LONG_ID then
        -- the autopilot answers this command itself (it has no winch of its own configured)
        payload = payload .. string.rep("\0", 33 - #payload)
        local _, p2, p3, p4, _, _, _, command, tsys = string.unpack("<fffffffI2B", payload)
        if command == MAV_CMD_DO_WINCH and tsys == my_sysid() then
          do_winch(p2, p3, p4, false)
        end
      end
    end
  end
end

-- ---------------------------------------------------------------- frames from the winch
local function s16(hi, lo)
  local v = (hi << 8) | lo
  if v >= 0x8000 then v = v - 0x10000 end
  return v
end

on_frame = function(f, unstuffed)
  local fwd = true
  if f[2] == 0x03 and #f >= 51 and ((f[4] << 8) | f[5]) == 30000 then
    -- data starts at f[8]: uptime(4) run(4) rope_used(4) status(1) motor(1) sar(1) vin(2) bus(2)
    -- phase(2) rpm(2) speed(2) length(2) cutter(2) load(2) ...
    winch_status = f[20]
    winch_vin = s16(f[23], f[24]) / 100
    winch_amps = s16(f[25], f[26]) / 100
    rope_len = s16(f[33], f[34]) / 100
    winch_load = s16(f[37], f[38]) / 10
    winch_last_ms = now_ms()

    if status_is_fault(winch_status) and winch_status ~= last_fault_status then
      say(MAV_SEVERITY_CRITICAL, "fault status " .. winch_status)
    end
    last_fault_status = winch_status

    local hz = tlm_rate_override or NXW_TLM_HZ:get()
    if hz <= 0 then
      fwd = false
    else
      local t = now_ms()
      if t - last_tlm_fwd_ms < math.floor(1000 / hz) - 10 then
        fwd = false
      else
        last_tlm_fwd_ms = t
      end
    end
  end
  if f[2] == 0x03 and #f >= 13 and ((f[4] << 8) | f[5]) == REG_RISE_SPEED and f[7] >= 4 then
    spd_rise, spd_desc = s16(f[8], f[9]), s16(f[10], f[11])
    spd_read_ms, spd_misses = 0, 0
  end
  if fwd then send_to_gcs(PT_RAW, stuff(unstuffed)) end
end

-- ---------------------------------------------------------------- main loop
local function check_failsafe()
  if gcs_chan == nil or failsafe_done then return end
  local t = now_ms()
  if t - last_keepalive_ms < NXW_FS_TMO:get() * 1000 then return end
  failsafe_done = true
  if seq_running() then
    say(MAV_SEVERITY_WARNING, "Nexus link lost, sequence continues on board")
    return
  end
  if winch_status == ST_LOWERING or winch_status == ST_RAISING then
    local act = NXW_FS_ACT:get()
    if act == 1 then
      send_winch(cmd_byte(REG_STOP, 0))
      say(MAV_SEVERITY_WARNING, "Nexus link lost, winch stopped")
    elseif act == 2 then
      send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
      say(MAV_SEVERITY_WARNING, "Nexus link lost, raising winch")
    end
  end
end

local function update()
  if NXW_ENABLE:get() == 0 then return update, 1000 end

  local s = serial_read()
  if s then parse_bytes(s) end

  local t = now_ms()
  -- ask the winch for 10 Hz telemetry until it streams
  if t - winch_last_ms > 2000 and t - last_mode_req_ms > 2000 then
    send_winch(cmd_byte(REG_COMM_MODE, 1))
    last_mode_req_ms = t
  end

  handle_mavlink()
  check_nav_script_time()
  check_mission_do_winch()
  seq_update()
  apply_speeds()
  check_failsafe()

  if t - last_status_ms >= 1000 then
    last_status_ms = t
    send_status()
    send_winch_status()
  end
  return update, LOOP_MS
end

say(MAV_SEVERITY_INFO, "bridge v" .. VERSION .. " started")
return update, 1000
