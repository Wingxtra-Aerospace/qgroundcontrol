/****************************************************************************
 *
 * Nexus - serial winch control through an onboard bridge.
 *
 * The winch's serial port is plugged into either the flight controller (Lua script
 * nexus_winch.lua) or the companion computer (nexus_winch_bridge.py). Both bridges speak the
 * same protocol to Nexus over MAVLink TUNNEL messages, so Nexus does not care which one is used:
 *
 *   payload_type 0xA710 RAW   - one complete winch frame exactly as on the serial wire, both ways
 *   payload_type 0xA711 CTRL  - [cmd][args] bridge control, see WinchTunnel below
 *
 * The bridge also runs the rangefinder based "smart lower" and the link loss failsafe on board.
 *
 ****************************************************************************/

#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QLoggingCategory>
#include <QtCore/QObject>
#include <QtCore/QTimer>

#include "MAVLinkLib.h"
#include "WinchProtocol.h"

Q_DECLARE_LOGGING_CATEGORY(WinchControllerLog)

class Vehicle;

namespace WinchTunnel
{
constexpr uint16_t kPayloadRaw = 0xA710;
constexpr uint16_t kPayloadCtrl = 0xA711;

// Nexus -> bridge
constexpr uint8_t kCmdKeepalive = 0x01;     // no args, 1 Hz while Nexus sees the bridge
constexpr uint8_t kCmdSmartLower = 0x02;    // [offset_cm u16 LE][margin_cm u16 LE][auto_retract u8][dwell_s u8]
constexpr uint8_t kCmdAbort = 0x03;         // stop winch, cancel sequence
constexpr uint8_t kCmdTelemRate = 0x04;     // [hz u8] telemetry forward rate

// bridge -> Nexus
constexpr uint8_t kMsgStatus = 0x81;        // see WinchController::_handleBridgeStatus
} // namespace WinchTunnel

class WinchController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool     bridgeConnected         READ bridgeConnected        NOTIFY connectionChanged)
    Q_PROPERTY(bool     winchConnected          READ winchConnected         NOTIFY connectionChanged)
    Q_PROPERTY(int      bridgeVersion           READ bridgeVersion          NOTIFY bridgeStatusChanged)
    Q_PROPERTY(bool     bridgeOnFlightController READ bridgeOnFlightController NOTIFY bridgeStatusChanged)
    Q_PROPERTY(int      model                   READ model                  WRITE setModel NOTIFY modelChanged)

    Q_PROPERTY(int      status                  READ status                 NOTIFY telemetryChanged)
    Q_PROPERTY(QString  statusText              READ statusText             NOTIFY telemetryChanged)
    Q_PROPERTY(bool     statusFault             READ statusFault            NOTIFY telemetryChanged)
    Q_PROPERTY(int      motorStatus             READ motorStatus            NOTIFY telemetryChanged)
    Q_PROPERTY(QString  motorStatusText         READ motorStatusText        NOTIFY telemetryChanged)
    Q_PROPERTY(bool     motorFault              READ motorFault             NOTIFY telemetryChanged)
    Q_PROPERTY(double   ropeLength              READ ropeLength             NOTIFY telemetryChanged)
    Q_PROPERTY(int      ropeSpeed               READ ropeSpeed              NOTIFY telemetryChanged)
    Q_PROPERTY(int      motorRpm                READ motorRpm               NOTIFY telemetryChanged)
    Q_PROPERTY(double   inputVoltage            READ inputVoltage           NOTIFY telemetryChanged)
    Q_PROPERTY(double   busCurrent              READ busCurrent             NOTIFY telemetryChanged)
    Q_PROPERTY(double   phaseCurrent            READ phaseCurrent           NOTIFY telemetryChanged)
    Q_PROPERTY(double   cutterBatteryVoltage    READ cutterBatteryVoltage   NOTIFY telemetryChanged)
    Q_PROPERTY(QString  cutterBatteryText       READ cutterBatteryText      NOTIFY telemetryChanged)
    Q_PROPERTY(bool     cutterBatteryOk         READ cutterBatteryOk        NOTIFY telemetryChanged)
    Q_PROPERTY(int      swingHeading            READ swingHeading           NOTIFY telemetryChanged)
    Q_PROPERTY(int      swingMaxAngle           READ swingMaxAngle          NOTIFY telemetryChanged)
    Q_PROPERTY(int      swingFrequency          READ swingFrequency         NOTIFY telemetryChanged)
    Q_PROPERTY(qint64   uptimeSec               READ uptimeSec              NOTIFY telemetryChanged)
    Q_PROPERTY(qint64   totalRunSec             READ totalRunSec            NOTIFY telemetryChanged)

    Q_PROPERTY(int      sequenceState           READ sequenceState          NOTIFY bridgeStatusChanged)
    Q_PROPERTY(QString  sequenceStateText       READ sequenceStateText      NOTIFY bridgeStatusChanged)
    Q_PROPERTY(bool     sequenceActive          READ sequenceActive         NOTIFY bridgeStatusChanged)
    Q_PROPERTY(bool     rangefinderOk           READ rangefinderOk          NOTIFY bridgeStatusChanged)
    Q_PROPERTY(double   rangefinderDistance     READ rangefinderDistance    NOTIFY bridgeStatusChanged)
    Q_PROPERTY(double   sequenceTarget          READ sequenceTarget         NOTIFY bridgeStatusChanged)
    Q_PROPERTY(int      failsafeAction          READ failsafeAction         NOTIFY bridgeStatusChanged)

    Q_PROPERTY(QString  lastCommandText         READ lastCommandText        NOTIFY lastCommandTextChanged)

public:
    explicit WinchController(Vehicle *vehicle);
    ~WinchController() override;

    bool bridgeConnected() const { return _bridgeConnected; }
    bool winchConnected() const { return _winchConnected; }
    int bridgeVersion() const { return _bridgeVersion; }
    bool bridgeOnFlightController() const { return _bridgeOnFlightController; }
    int model() const { return _model; }
    void setModel(int model);

    int status() const { return _t.winchStatus; }
    QString statusText() const { return WinchProtocol::winchStatusText(_winchConnected ? _t.winchStatus : -1); }
    bool statusFault() const { return _winchConnected && WinchProtocol::winchStatusIsFault(_t.winchStatus); }
    int motorStatus() const { return _t.motorStatus; }
    QString motorStatusText() const { return WinchProtocol::motorStatusText(_model, _winchConnected ? _t.motorStatus : -1); }
    bool motorFault() const { return _winchConnected && WinchProtocol::motorStatusIsFault(_t.motorStatus); }
    double ropeLength() const { return _t.ropeLength; }
    int ropeSpeed() const { return _t.ropeSpeed; }
    int motorRpm() const { return _t.motorRpm; }
    double inputVoltage() const { return _t.inputVoltage; }
    double busCurrent() const { return _t.busCurrent; }
    double phaseCurrent() const { return _t.phaseCurrent; }
    double cutterBatteryVoltage() const { return _t.cutterBatteryVoltage; }
    QString cutterBatteryText() const { return WinchProtocol::cutterBatteryStateText(_t.cutterBatteryState); }
    bool cutterBatteryOk() const { return _t.cutterBatteryState == 1 || _t.cutterBatteryState == 4 || _t.cutterBatteryState == 0; }
    int swingHeading() const { return _t.swingHeading; }
    int swingMaxAngle() const { return qMax(_t.swingMaxAngle, _t.swingMaxAngleReverse); }
    int swingFrequency() const { return _t.swingFrequency; }
    qint64 uptimeSec() const { return _t.uptimeSec; }
    qint64 totalRunSec() const { return _t.totalRunSec; }

    int sequenceState() const { return _sequenceState; }
    QString sequenceStateText() const;
    bool sequenceActive() const { return _sequenceState >= 1 && _sequenceState <= 4; }
    bool rangefinderOk() const { return _rangefinderOk; }
    double rangefinderDistance() const { return _rangefinderDistance; }
    double sequenceTarget() const { return _sequenceTarget; }
    int failsafeAction() const { return _failsafeAction; }

    QString lastCommandText() const { return _lastCommandText; }

    Q_INVOKABLE void stop();
    Q_INVOKABLE void lowerToGround();
    Q_INVOKABLE void raiseFully();
    Q_INVOKABLE void lowerBy(double meters);
    Q_INVOKABLE void raiseBy(double meters);
    Q_INVOKABLE void zeroRopeLength();
    Q_INVOKABLE void cutterCheck();
    Q_INVOKABLE void cutRope();
    /// Rangefinder delivery run by the onboard bridge: fast lower to (height - hookOffset - margin), then lower to touchdown
    Q_INVOKABLE void smartLower(double hookOffsetMeters, double marginMeters, bool autoRetract, int dwellSec);
    Q_INVOKABLE void abortSequence();

signals:
    void connectionChanged();
    void bridgeStatusChanged();
    void telemetryChanged();
    void modelChanged();
    void lastCommandTextChanged();

private slots:
    void _mavlinkMessageReceived(const mavlink_message_t &message);
    void _timerTick();

private:
    void _handleRaw(const QByteArray &wire);
    void _handleCtrl(const QByteArray &payload);
    void _sendTunnel(uint16_t payloadType, const QByteArray &payload);
    void _sendRaw(const QByteArray &frame, const QString &description);
    void _sendCtrl(uint8_t cmd, const QByteArray &args = QByteArray());
    void _setLastCommandText(const QString &text);
    bool _canCommand();

    Vehicle *_vehicle = nullptr;
    QTimer _timer;
    QElapsedTimer _sinceBridge;
    QElapsedTimer _sinceTelemetry;
    WinchProtocol::FrameParser _parser;
    WinchProtocol::Telemetry _t;

    bool _bridgeConnected = false;
    bool _winchConnected = false;
    int _bridgeVersion = 0;
    bool _bridgeOnFlightController = false;
    int _model = WinchProtocol::ModelXD15_25;
    int _sequenceState = 0;
    bool _rangefinderOk = false;
    double _rangefinderDistance = 0;
    double _sequenceTarget = 0;
    int _failsafeAction = 0;
    int _lastNotifiedStatus = -1;
    int _lastNotifiedMotorStatus = -1;
    QString _lastCommandText;
};
