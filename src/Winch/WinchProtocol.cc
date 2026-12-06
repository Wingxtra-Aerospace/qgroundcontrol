/****************************************************************************
 *
 * Nexus - serial protocol of the XD series winch. See WinchProtocol.h.
 *
 ****************************************************************************/

#include "WinchProtocol.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QtMath>

namespace WinchProtocol
{

namespace
{

uint16_t _be16(const QByteArray &d, int i)
{
    return static_cast<uint16_t>((static_cast<uint8_t>(d[i]) << 8) | static_cast<uint8_t>(d[i + 1]));
}

int16_t _sbe16(const QByteArray &d, int i)
{
    return static_cast<int16_t>(_be16(d, i));
}

quint32 _be32(const QByteArray &d, int i)
{
    return (static_cast<quint32>(_be16(d, i)) << 16) | _be16(d, i + 2);
}

void _appendBe16(QByteArray &d, uint16_t v)
{
    d.append(static_cast<char>(v >> 8));
    d.append(static_cast<char>(v & 0xFF));
}

QString _tr(const char *text)
{
    return QCoreApplication::translate("WinchProtocol", text);
}

} // namespace

uint16_t crc16(const uint8_t *data, int length)
{
    uint16_t crc = 0xFFFF;
    while (length-- > 0) {
        crc ^= *data++;
        for (int j = 0; j < 8; ++j) {
            crc = (crc & 0x01) ? static_cast<uint16_t>((crc >> 1) ^ 0xA001) : static_cast<uint16_t>(crc >> 1);
        }
    }
    return crc;
}

QByteArray finalizeFrame(const QByteArray &body)
{
    QByteArray unstuffed = body;
    const uint16_t crc = crc16(reinterpret_cast<const uint8_t *>(unstuffed.constData()), static_cast<int>(unstuffed.size()));
    // The winch puts the CRC high byte first (unlike standard Modbus), see the examples in its manual
    unstuffed.append(static_cast<char>(crc >> 8));
    unstuffed.append(static_cast<char>(crc & 0xFF));

    QByteArray wire;
    wire.reserve(unstuffed.size() + 4);
    wire.append(unstuffed[0]);
    for (int i = 1; i < unstuffed.size(); ++i) {
        wire.append(unstuffed[i]);
        if (static_cast<uint8_t>(unstuffed[i]) == kHeader) {
            wire.append('\0');
        }
    }
    return wire;
}

QByteArray buildByteCommand(uint16_t reg, uint8_t value)
{
    QByteArray body;
    body.append(static_cast<char>(kHeader));
    body.append(static_cast<char>(kFuncCommand));
    _appendBe16(body, reg);
    body.append(static_cast<char>(value));
    return finalizeFrame(body);
}

QByteArray buildLengthCommand(uint16_t reg, double meters)
{
    const int cm = qBound(0, qRound(meters * 100.0), 32767);
    QByteArray body;
    body.append(static_cast<char>(kHeader));
    body.append(static_cast<char>(kFuncCommand));
    _appendBe16(body, reg);
    _appendBe16(body, static_cast<uint16_t>(cm));
    return finalizeFrame(body);
}

QByteArray buildRead(uint16_t reg, uint8_t count)
{
    QByteArray body;
    body.append(static_cast<char>(kHeader));
    body.append(static_cast<char>(kFuncRead));
    body.append(static_cast<char>(kDeviceAddress));
    _appendBe16(body, reg);
    body.append(static_cast<char>(count));
    return finalizeFrame(body);
}

// ---------------------------------------------------------------------------

QList<QByteArray> FrameParser::push(const QByteArray &wire)
{
    QList<QByteArray> frames;
    for (const char c : wire) {
        const uint8_t byte = static_cast<uint8_t>(c);
        if (_pendingHeader) {
            _pendingHeader = false;
            if (byte == 0x00) {
                // Stuffed 0xEB inside a frame
                if (_inFrame) {
                    _append(kHeader, frames);
                }
                continue;
            }
            // Real header: start a new frame, then handle this byte as its second byte
            _frame.clear();
            _frame.append(static_cast<char>(kHeader));
            _inFrame = true;
        }
        if (byte == kHeader) {
            _pendingHeader = true;
            continue;
        }
        if (_inFrame) {
            _append(byte, frames);
        }
    }
    return frames;
}

int FrameParser::_expectedLength() const
{
    if (_frame.size() < 2) {
        return -1;
    }
    switch (static_cast<uint8_t>(_frame[1])) {
    case kFuncCommand:
        // EB 01 addr reg(2) data(1|2) crc(2)
        if (_frame.size() < 5) {
            return -1;
        }
        {
            const uint16_t reg = _be16(_frame, 3);
            const int dataLen = (reg == kRegRaiseByLength || reg == kRegLowerByLength) ? 2 : 1;
            return 5 + dataLen + 2;
        }
    case kFuncData:
        // EB 03 addr reg(2) count bytes data crc(2)
        if (_frame.size() < 7) {
            return -1;
        }
        return 7 + static_cast<uint8_t>(_frame[6]) + 2;
    case kFuncSet:
        // reply: EB 10 addr reg(2) count crc(2)
        return 8;
    default:
        return 0;   // unknown function: drop
    }
}

void FrameParser::_append(uint8_t byte, QList<QByteArray> &frames)
{
    _frame.append(static_cast<char>(byte));
    const int expected = _expectedLength();
    if (expected == 0 || _frame.size() > 200) {
        _inFrame = false;
        _frame.clear();
        return;
    }
    if (expected < 0 || _frame.size() < expected) {
        return;
    }

    const int bodyLen = expected - 2;
    const uint16_t crc = crc16(reinterpret_cast<const uint8_t *>(_frame.constData()), bodyLen);
    const uint16_t rxCrc = static_cast<uint16_t>((static_cast<uint8_t>(_frame[bodyLen]) << 8) | static_cast<uint8_t>(_frame[bodyLen + 1]));
    if (crc == rxCrc) {
        frames.append(_frame);
    } else {
        _crcErrors++;
    }
    _inFrame = false;
    _frame.clear();
}

// ---------------------------------------------------------------------------

uint16_t frameRegister(const QByteArray &frame)
{
    return (frame.size() >= 5) ? _be16(frame, 3) : 0;
}

bool parseTelemetry(const QByteArray &frame, Telemetry &t)
{
    // EB 03 01 75 30 15 2C [44 data bytes] crc crc
    constexpr int kData = 7;
    if (frame.size() < kData + 44 + 2 || static_cast<uint8_t>(frame[1]) != kFuncData ||
        frameRegister(frame) != kRegTelemetryStart || static_cast<uint8_t>(frame[6]) < 44) {
        return false;
    }

    int i = kData;
    t.uptimeSec = _be32(frame, i);              i += 4;
    t.totalRunSec = _be32(frame, i);            i += 4;
    t.totalRopeUsed = _be32(frame, i);          i += 4;
    t.winchStatus = static_cast<uint8_t>(frame[i]); i += 1;
    t.motorStatus = static_cast<uint8_t>(frame[i]); i += 1;
    i += 1;                                     // 30005 smart auto release status (not used)
    t.inputVoltage = _sbe16(frame, i) / 100.0;  i += 2;
    t.busCurrent = _sbe16(frame, i) / 100.0;    i += 2;
    t.phaseCurrent = _sbe16(frame, i) / 100.0;  i += 2;
    t.motorRpm = _sbe16(frame, i);              i += 2;
    t.ropeSpeed = _sbe16(frame, i);             i += 2;
    t.ropeLength = _sbe16(frame, i) / 100.0;    i += 2;
    {
        const uint16_t fuse = _be16(frame, i);  i += 2;
        t.cutterBatteryState = fuse >> 12;
        t.cutterBatteryVoltage = (fuse & 0x0FFF) / 100.0;
    }
    t.loadKg = _sbe16(frame, i) / 10.0;         i += 2;
    t.swingHeading = _sbe16(frame, i);          i += 2;
    t.swingMaxAngle = _sbe16(frame, i);         i += 2;
    t.swingMaxAngleReverse = _sbe16(frame, i);  i += 2;
    t.swingFrequency = _sbe16(frame, i);        i += 2;
    t.swingAngularRate = _sbe16(frame, i);      i += 2;
    // 30019 release module battery, 30020 delivery module status: smart auto release only, not used
    return true;
}

QString winchStatusText(int status)
{
    switch (status) {
    case 0:  return _tr("Holding");
    case 1:  return _tr("Rope cut");
    case 2:  return _tr("Fully raised");
    case 3:  return _tr("Touched down");
    case 4:  return _tr("Raising");
    case 5:  return _tr("Lowering");
    case 8:  return _tr("Too light to lower");
    case 9:  return _tr("Rope fully out");
    case 10: return _tr("Overcurrent while holding");
    case 11: return _tr("Overcurrent while raising");
    case 12: return _tr("Rope twisted");
    case 13: return _tr("Motor failure stop");
    default: return status < 0 ? _tr("No data") : _tr("Unknown status %1").arg(status);
    }
}

bool winchStatusIsFault(int status)
{
    return status == 1 || status >= 10;
}

QString motorStatusText(int model, int status)
{
    switch (status) {
    case 0: return _tr("Stopped");
    case 1: return _tr("Reversing");
    case 2: return _tr("Forward");
    default: break;
    }

    switch (model) {
    case ModelXD10:
        switch (status) {
        case 10: return _tr("Overload fault");
        case 11: return _tr("Phase A overcurrent");
        case 12: return _tr("Phase B overcurrent");
        case 13: return _tr("Phase C overcurrent");
        case 14: return _tr("Encoder not calibrated");
        case 15: return _tr("Overvoltage fault");
        case 16: return _tr("Undervoltage fault");
        case 17: return _tr("Driver chip fault");
        case 18: return _tr("Motor overtemperature fault");
        case 19: return _tr("Motor overtemperature warning");
        default: break;
        }
        break;
    case ModelXD15_25:
        switch (status) {
        case 11: return _tr("Motor not learned");
        case 12: return _tr("Stalled, stopped");
        case 13: return _tr("Hall sensor error");
        case 14: return _tr("Cannot reach target speed");
        case 16: return _tr("Overcurrent shutdown");
        case 17: return _tr("Overheating shutdown");
        case 18: return _tr("Overvoltage shutdown");
        case 19: return _tr("Undervoltage shutdown");
        case 20: return _tr("Short circuit shutdown");
        default: break;
        }
        break;
    case ModelXD50_80:
        switch (status) {
        case 8:  return _tr("Motor overload");
        case 10: return _tr("Low voltage protection");
        case 11: return _tr("Overtemperature protection");
        case 12: return _tr("Motor not connected");
        case 13: return _tr("Motor fault");
        default: break;
        }
        break;
    case ModelXD150_300:
        switch (status) {
        case 10: return _tr("Internal error");
        case 11: return _tr("Encoder ABZ connection alarm");
        case 12: return _tr("Encoder UVW connection alarm");
        case 13: return _tr("Encoder counting alarm");
        case 14: return _tr("Driver high temperature");
        case 15: return _tr("Driver high voltage");
        case 16: return _tr("Driver low voltage");
        case 17: return _tr("Driver overcurrent");
        case 18: return _tr("Brake resistor alarm");
        case 19: return _tr("Position error too large");
        case 20: return _tr("Logic low voltage");
        case 21: return _tr("Motor or driver I2t alarm");
        case 22: return _tr("Pulse frequency too high");
        case 23: return _tr("Motor high temperature");
        case 24: return _tr("Motor excitation alarm");
        case 25: return _tr("Memory alarm");
        default: break;
        }
        break;
    default:
        break;
    }
    return status < 0 ? _tr("No data") : _tr("Motor fault code %1").arg(status);
}

bool motorStatusIsFault(int status)
{
    return status >= 8;
}

QString cutterBatteryStateText(int state)
{
    switch (state) {
    case 0: return _tr("Charging");
    case 1: return _tr("Charged");
    case 2: return _tr("Not connected");
    case 3: return _tr("Fault");
    case 4: return _tr("Discharging");
    default: return _tr("Unknown");
    }
}

} // namespace WinchProtocol
