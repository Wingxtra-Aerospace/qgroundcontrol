/****************************************************************************
 *
 * Nexus - serial protocol of the XD series PWM/serial winch (115200 8N1).
 *
 * Frame layout on the wire (all multi-byte fields big endian, CRC high byte first too):
 *   command  (0x01): EB 01 [reg:2] [data:1|2] [crc:2]                 (reply adds address byte after 01)
 *   read     (0x04): EB 04 [addr] [reg:2] [count] [crc:2]
 *   data     (0x03): EB 03 [addr] [reg:2] [count] [bytes] [data...] [crc:2]
 *   set      (0x10): EB 10 [addr] [reg:2] [count] [bytes] [data...] [crc:2]  (reply: EB 10 [addr] [reg:2] [count] [crc:2])
 * CRC is CRC-16/MODBUS over the unstuffed frame. After the CRC is added, every 0xEB after the
 * header is followed by an inserted 0x00 on the wire.
 *
 ****************************************************************************/

#pragma once

#include <QtCore/QByteArray>
#include <QtCore/QList>
#include <QtCore/QString>

namespace WinchProtocol
{

constexpr uint8_t kHeader = 0xEB;
constexpr uint8_t kFuncCommand = 0x01;
constexpr uint8_t kFuncData = 0x03;
constexpr uint8_t kFuncRead = 0x04;
constexpr uint8_t kFuncSet = 0x10;
constexpr uint8_t kDeviceAddress = 0x01;

// Command registers (function 0x01)
constexpr uint16_t kRegStop = 10101;
constexpr uint16_t kRegLowerToBottom = 10102;        // lower until the load bottoms out
constexpr uint16_t kRegRaiseFully = 10104;
constexpr uint16_t kRegZeroRopeLength = 10105;
constexpr uint16_t kRegCommMode = 10109;             // 0 inquiry, 1 fixed frame (10 Hz telemetry)
constexpr uint16_t kRegRopeCut = 10111;
constexpr uint16_t kRegRaiseByLength = 10113;        // int16, 0.01 m
constexpr uint16_t kRegLowerByLength = 10114;        // int16, 0.01 m
constexpr uint16_t kRegFuseCheck = 10115;

// Register blocks
constexpr uint16_t kRegTelemetryStart = 30000;
constexpr uint8_t kTelemetryCount = 21;              // 30000..30020, 44 data bytes
constexpr uint16_t kRegDeviceInfoStart = 40001;
constexpr uint8_t kDeviceInfoCount = 6;
constexpr uint16_t kRegSettingsStart = 50001;
constexpr uint8_t kSettingsCount = 19;
// Settings registers (function 0x10, kept by the winch, cannot be changed while it moves).
// The bridges write these; Nexus only sends them the wanted values.
constexpr uint16_t kRegRiseSpeed = 50012;            // int16 RPM, factory 114
constexpr uint16_t kRegDescentSpeed = 50013;         // int16 RPM, factory 114

uint16_t crc16(const uint8_t *data, int length);

/// Adds CRC and byte stuffing to an unstuffed frame body (header included)
QByteArray finalizeFrame(const QByteArray &body);

QByteArray buildByteCommand(uint16_t reg, uint8_t value);
QByteArray buildLengthCommand(uint16_t reg, double meters);
QByteArray buildRead(uint16_t reg, uint8_t count);

/// Streaming parser: feed wire bytes, get back complete CRC-valid frames (unstuffed, CRC included)
class FrameParser
{
public:
    QList<QByteArray> push(const QByteArray &wire);
    int crcErrors() const { return _crcErrors; }

private:
    void _append(uint8_t byte, QList<QByteArray> &frames);
    int _expectedLength() const;

    QByteArray _frame;
    bool _inFrame = false;
    bool _pendingHeader = false;
    int _crcErrors = 0;
};

struct Telemetry
{
    quint32 uptimeSec = 0;
    quint32 totalRunSec = 0;
    quint32 totalRopeUsed = 0;
    int winchStatus = -1;
    int motorStatus = -1;
    double inputVoltage = 0;        // V
    double busCurrent = 0;          // A
    double phaseCurrent = 0;        // A
    int motorRpm = 0;
    int ropeSpeed = 0;              // raw, unit not specified by the manufacturer
    double ropeLength = 0;          // m paid out
    int cutterBatteryState = -1;    // 0 charging, 1 charged, 2 not connected, 3 fault, 4 discharging
    double cutterBatteryVoltage = 0;
    double loadKg = 0;              // XD-50 and larger only
    int swingHeading = 0;
    int swingMaxAngle = 0;
    int swingMaxAngleReverse = 0;
    int swingFrequency = 0;
    int swingAngularRate = 0;
};

/// Parses a 0x03 data frame starting at register 30000. Returns false if the frame is something else.
bool parseTelemetry(const QByteArray &frame, Telemetry &telemetry);

/// Register address in a reply frame (0 if the frame is too short)
uint16_t frameRegister(const QByteArray &frame);

enum Model {
    ModelXD10 = 0,
    ModelXD15_25 = 1,
    ModelXD50_80 = 2,
    ModelXD150_300 = 3,
};

QString winchStatusText(int status);
bool winchStatusIsFault(int status);
QString motorStatusText(int model, int status);
bool motorStatusIsFault(int status);
QString cutterBatteryStateText(int state);

} // namespace WinchProtocol
