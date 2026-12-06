--[[
  nexus_winch.lua - Nexus serial winch bridge for ArduPilot (XD series winch, 115200 8N1)

  Wiring: winch serial TX/RX/GND to a spare flight controller UART.
  Setup:  SCR_ENABLE=1, SERIALx_PROTOCOL=28 (Scripting), SERIALx_BAUD=115, reboot,
          copy this file to APM/scripts/ on the SD card, reboot again.

  Nexus talks to this script with MAVLink TUNNEL messages:
    payload_type 0xA710  raw winch frame, exactly as on the serial wire (both directions)
    payload_type 0xA711  control: 0x01 keepalive, 0x02 smart lower, 0x03 abort, 0x04 telemetry rate
                         status from here: 0x81 [ver][flags][seq][fs_act][rf_cm u16][target_cm u16]

  On board, without Nexus:
    - Rangefinder "smart lower": fast lower to (height - hook offset - margin), then lower
      until touchdown, wait, raise. Keeps running if the link drops.
    - Link loss failsafe for manual winch moves (NXW_FS_ACT).
    - Winch faults are reported as STATUSTEXT and logged.

  Parameters (NXW_*):
    NXW_ENABLE   1     0 disables the script
    NXW_SER_IDX  0     which Scripting serial port (0 = first port with SERIALx_PROTOCOL=28)
    NXW_FS_ACT   1     link loss during a manual move: 0 nothing, 1 stop, 2 raise fully
    NXW_FS_TMO   5     seconds without Nexus before the failsafe acts
    NXW_TLM_HZ   5     winch telemetry frames forwarded to Nexus per second (winch sends 10)
    NXW_RF_ORNT  25    rangefinder orientation used for smart lower (25 = downward)
--]]

local VERSION = 1
local LOOP_MS = 20
local TUNNEL_ID = 385
local PT_RAW = 0xA710
local PT_CTRL = 0xA711
local MAV_SEVERITY_CRITICAL, MAV_SEVERITY_WARNING, MAV_SEVERITY_INFO = 2, 4, 6

-- winch registers
local REG_STOP = 10101
local REG_LOWER_BOTTOM = 10102
local REG_RAISE_FULL = 10104
local REG_COMM_MODE = 10109
local REG_RAISE_LEN = 10113
local REG_LOWER_LEN = 10114

-- winch status codes
local ST_HOLD, ST_CUT, ST_TOP, ST_BOTTOM, ST_RAISING, ST_LOWERING = 0, 1, 2, 3, 4, 5
local ST_TOO_LIGHT, ST_ROPE_OUT = 8, 9

-- ---------------------------------------------------------------- parameters
local PARAM_TABLE_KEY = 77
assert(param:add_table(PARAM_TABLE_KEY, "NXW_", 6), "nexus_winch: could not add param table")
param:add_param(PARAM_TABLE_KEY, 1, "ENABLE", 1)
param:add_param(PARAM_TABLE_KEY, 2, "SER_IDX", 0)
param:add_param(PARAM_TABLE_KEY, 3, "FS_ACT", 1)
param:add_param(PARAM_TABLE_KEY, 4, "FS_TMO", 5)
param:add_param(PARAM_TABLE_KEY, 5, "TLM_HZ", 5)
param:add_param(PARAM_TABLE_KEY, 6, "RF_ORNT", 25)

local NXW_ENABLE = Parameter("NXW_ENABLE")
local NXW_SER_IDX = Parameter("NXW_SER_IDX")
local NXW_FS_ACT = Parameter("NXW_FS_ACT")
local NXW_FS_TMO = Parameter("NXW_FS_TMO")
local NXW_TLM_HZ = Parameter("NXW_TLM_HZ")
local NXW_RF_ORNT = Parameter("NXW_RF_ORNT")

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

local function send_winch(frame)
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
local last_fault_status = -1

local gcs_chan = nil
local gcs_sysid = 0
local last_keepalive_ms = 0
local failsafe_done = false

local last_tlm_fwd_ms = 0
local tlm_rate_override = nil
local last_status_ms = 0
local last_mode_req_ms = 0

-- smart lower sequence
local SEQ_IDLE, SEQ_FAST, SEQ_GROUND, SEQ_TOUCHED, SEQ_RAISING, SEQ_DONE, SEQ_FAILED = 0, 1, 2, 3, 4, 5, 9
local seq = SEQ_IDLE
local seq_t0 = 0
local seq_target = 0
local seq_auto_raise = true
local seq_dwell_ms = 3000

local function status_is_fault(s)
  return s == ST_CUT or s >= 10
end

-- ---------------------------------------------------------------- MAVLink
mavlink:init(4, 1)
mavlink:register_rx_msgid(TUNNEL_ID)

local function tunnel_payload(ptype, target, data)
  return string.pack("<I2BBB", ptype, target, 0, #data) .. data .. string.rep("\0", 128 - #data)
end

local function send_to_gcs(ptype, data)
  if gcs_chan == nil then return end
  mavlink:send_chan(gcs_chan, TUNNEL_ID, tunnel_payload(ptype, gcs_sysid, data))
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
  local target_cm = math.floor(seq_target * 100)
  if target_cm < 0 then target_cm = 0 elseif target_cm > 65535 then target_cm = 65535 end
  local data = string.pack("<BBBBBI2I2", 0x81, VERSION, flags, seq, NXW_FS_ACT:get(), rf_cm, target_cm)
  if gcs_chan ~= nil then
    send_to_gcs(PT_CTRL, data)
  else
    -- Nexus not known yet: announce on every channel so it can find us
    local payload = tunnel_payload(PT_CTRL, 0, data)
    for chan = 0, 7 do
      if mavlink:send_chan(chan, TUNNEL_ID, payload) == nil then break end
    end
  end
end

local function seq_fail(reason)
  send_winch(cmd_byte(REG_STOP, 0))
  seq = SEQ_FAILED
  say(MAV_SEVERITY_WARNING, "delivery stopped: " .. reason)
end

local function seq_start(offset_m, margin_m, auto_raise, dwell_s)
  if now_ms() - winch_last_ms > 2000 then
    say(MAV_SEVERITY_WARNING, "no winch data, delivery not started")
    return
  end
  seq_auto_raise = auto_raise
  seq_dwell_ms = dwell_s * 1000
  seq_t0 = now_ms()
  if rangefinder_ok() then
    local height = rangefinder:distance_orient(NXW_RF_ORNT:get())
    seq_target = height - offset_m - margin_m
    if seq_target - rope_len > 0.3 then
      -- lower-by-length is relative to the current rope position
      send_winch(cmd_len(REG_LOWER_LEN, seq_target - rope_len))
      seq = SEQ_FAST
      say(MAV_SEVERITY_INFO, string.format("delivery: height %.2fm, lowering to %.2fm", height, seq_target))
      return
    end
  else
    say(MAV_SEVERITY_WARNING, "rangefinder not healthy, lowering to touchdown only")
  end
  seq_target = 0
  send_winch(cmd_byte(REG_LOWER_BOTTOM, 0xFF))
  seq = SEQ_GROUND
end

local function seq_update()
  if seq == SEQ_IDLE or seq == SEQ_DONE or seq == SEQ_FAILED then return end
  local t = now_ms()
  local elapsed = t - seq_t0

  if t - winch_last_ms > 3000 then seq_fail("winch data lost") return end
  if status_is_fault(winch_status) then seq_fail("winch fault " .. winch_status) return end

  if seq == SEQ_FAST then
    if winch_status == ST_BOTTOM or winch_status == ST_TOO_LIGHT then
      seq, seq_t0 = SEQ_TOUCHED, t
    elseif rope_len >= seq_target - 0.15 or (winch_status == ST_HOLD and elapsed > 2000) then
      send_winch(cmd_byte(REG_LOWER_BOTTOM, 0xFF))
      seq, seq_t0 = SEQ_GROUND, t
    elseif elapsed > 120000 then
      seq_fail("timeout lowering")
    end
  elseif seq == SEQ_GROUND then
    if winch_status == ST_BOTTOM or winch_status == ST_TOO_LIGHT then
      seq, seq_t0 = SEQ_TOUCHED, t
      say(MAV_SEVERITY_INFO, string.format("touchdown at %.2fm", rope_len))
    elseif winch_status == ST_ROPE_OUT then
      seq_fail("rope fully out before touchdown")
    elseif elapsed > 120000 then
      seq_fail("timeout waiting for touchdown")
    end
  elseif seq == SEQ_TOUCHED then
    if elapsed >= seq_dwell_ms then
      if seq_auto_raise then
        send_winch(cmd_byte(REG_RAISE_FULL, 0xFF))
        seq, seq_t0 = SEQ_RAISING, t
      else
        seq = SEQ_DONE
        say(MAV_SEVERITY_INFO, "touchdown, auto raise off")
      end
    end
  elseif seq == SEQ_RAISING then
    if winch_status == ST_TOP then
      seq = SEQ_DONE
      say(MAV_SEVERITY_INFO, "delivery complete, hook raised")
    elseif elapsed > 180000 then
      seq_fail("timeout raising")
    end
  end
end

local function handle_ctrl(data, chan, sysid)
  local cmd = data:byte(1)
  if cmd == 0x01 then
    gcs_chan, gcs_sysid = chan, sysid
    last_keepalive_ms = now_ms()
    if failsafe_done then
      failsafe_done = false
      say(MAV_SEVERITY_INFO, "Nexus link restored")
    end
  elseif cmd == 0x02 and #data >= 6 then
    local offset_cm, margin_cm, auto_raise, dwell = string.unpack("<I2I2BB", data, 2)
    seq_start(offset_cm / 100, margin_cm / 100, auto_raise ~= 0, dwell)
  elseif cmd == 0x03 then
    send_winch(cmd_byte(REG_STOP, 0))
    if seq ~= SEQ_IDLE then seq = SEQ_IDLE say(MAV_SEVERITY_INFO, "delivery aborted") end
  elseif cmd == 0x04 and #data >= 2 then
    tlm_rate_override = data:byte(2)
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
      if msgid == TUNNEL_ID then
        local payload = msg:sub(11, 10 + len)
        payload = payload .. string.rep("\0", 133 - #payload)
        local ptype, tsys, _, plen = string.unpack("<I2BBB", payload)
        if (tsys == 0 or tsys == my_sysid()) and plen <= 128 then
          local data = payload:sub(6, 5 + plen)
          if ptype == PT_RAW then
            -- any manual command from Nexus overrides a running delivery
            if seq ~= SEQ_IDLE and seq ~= SEQ_DONE and seq ~= SEQ_FAILED then
              seq = SEQ_IDLE
              say(MAV_SEVERITY_INFO, "delivery cancelled by manual command")
            end
            send_winch(data)
          elseif ptype == PT_CTRL and plen >= 1 then
            handle_ctrl(data, chan, sysid)
          end
        end
      end
    end
  end
end

-- ---------------------------------------------------------------- frames from the winch
on_frame = function(f, unstuffed)
  local fwd = true
  if f[2] == 0x03 and #f >= 51 and ((f[4] << 8) | f[5]) == 30000 then
    -- data starts at f[8]: uptime(4) run(4) rope_used(4) status(1) motor(1) sar(1) vin(2) bus(2) phase(2) rpm(2) speed(2) length(2)
    winch_status = f[20]
    local len_raw = (f[33] << 8) | f[34]
    if len_raw >= 0x8000 then len_raw = len_raw - 0x10000 end
    rope_len = len_raw / 100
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
  if fwd then send_to_gcs(PT_RAW, stuff(unstuffed)) end
end

-- ---------------------------------------------------------------- main loop
local function check_failsafe()
  if gcs_chan == nil or failsafe_done then return end
  local t = now_ms()
  if t - last_keepalive_ms < NXW_FS_TMO:get() * 1000 then return end
  failsafe_done = true
  if seq ~= SEQ_IDLE and seq ~= SEQ_DONE and seq ~= SEQ_FAILED then
    say(MAV_SEVERITY_WARNING, "Nexus link lost, delivery continues on board")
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
  seq_update()
  check_failsafe()

  if t - last_status_ms >= 1000 then
    last_status_ms = t
    send_status()
  end
  return update, LOOP_MS
end

say(MAV_SEVERITY_INFO, "bridge v" .. VERSION .. " started")
return update, 1000
