/****************************************************************************
 *
 * Nexus - serial winch control through an onboard bridge. See WinchController.h.
 *
 ****************************************************************************/

#include "WinchController.h"
#include "MAVLinkProtocol.h"
#include "QGCApplication.h"
#include "QGCLoggingCategory.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

QGC_LOGGING_CATEGORY(WinchControllerLog, "qgc.winch.winchcontroller")

namespace
{
constexpr int kBridgeTimeoutMs = 3500;
constexpr int kTelemetryTimeoutMs = 2500;

quint16 _le16(const QByteArray &d, int i)
{
    return static_cast<quint16>(static_cast<uint8_t>(d[i]) | (static_cast<uint8_t>(d[i + 1]) << 8));
}

void _appendLe16(QByteArray &d, quint16 v)
{
    d.append(static_cast<char>(v & 0xFF));
    d.append(static_cast<char>(v >> 8));
}
} // namespace

WinchController::WinchController(Vehicle *vehicle)
    : QObject(vehicle)
    , _vehicle(vehicle)
{
    (void) connect(_vehicle, &Vehicle::mavlinkMessageReceived, this, &WinchController::_mavlinkMessageReceived);
    (void) connect(&_timer, &QTimer::timeout, this, &WinchController::_timerTick);
    _timer.start(1000);
}

WinchController::~WinchController()
{
}

void WinchController::setModel(int model)
{
    if (model != _model) {
        _model = model;
        emit modelChanged();
        emit telemetryChanged();
    }
}

QString WinchController::sequenceStateText() const
{
    switch (_sequenceState) {
    case 0: return tr("Idle");
    case 1: return tr("Lowering to %1 m").arg(_sequenceTarget, 0, 'f', 1);
    case 2: return tr("Lowering to touchdown");
    case 3: return tr("Touched down, waiting for release");
    case 4: return tr("Raising");
    case 5: return tr("Delivery complete");
    case 9: return tr("Stopped: sequence failed");
    default: return tr("State %1").arg(_sequenceState);
    }
}

void WinchController::_mavlinkMessageReceived(const mavlink_message_t &message)
{
    if (message.msgid != MAVLINK_MSG_ID_TUNNEL) {
        return;
    }

    mavlink_tunnel_t tunnel;
    mavlink_msg_tunnel_decode(&message, &tunnel);
    if (tunnel.target_system != 0 && tunnel.target_system != MAVLinkProtocol::instance()->getSystemId()) {
        return;
    }
    if (tunnel.payload_type != WinchTunnel::kPayloadRaw && tunnel.payload_type != WinchTunnel::kPayloadCtrl) {
        return;
    }

    const QByteArray payload(reinterpret_cast<const char *>(tunnel.payload), qMin<int>(tunnel.payload_length, sizeof(tunnel.payload)));
    _sinceBridge.start();
    _bridgeOnFlightController = (message.compid == MAV_COMP_ID_AUTOPILOT1);
    if (!_bridgeConnected) {
        _bridgeConnected = true;
        qCDebug(WinchControllerLog) << "Winch bridge found, compid" << message.compid;
        emit connectionChanged();
    }

    if (tunnel.payload_type == WinchTunnel::kPayloadRaw) {
        _handleRaw(payload);
    } else {
        _handleCtrl(payload);
    }
}

void WinchController::_handleRaw(const QByteArray &wire)
{
    const QList<QByteArray> frames = _parser.push(wire);
    for (const QByteArray &frame : frames) {
        WinchProtocol::Telemetry t;
        if (WinchProtocol::parseTelemetry(frame, t)) {
            _t = t;
            _sinceTelemetry.start();
            if (!_winchConnected) {
                _winchConnected = true;
                emit connectionChanged();
            }
            emit telemetryChanged();

            // Banner on new fault conditions
            if (_t.winchStatus != _lastNotifiedStatus) {
                if (WinchProtocol::winchStatusIsFault(_t.winchStatus)) {
                    qgcApp()->showTransientTopMessage(WinchProtocol::winchStatusText(_t.winchStatus), tr("Winch"), 8000, QStringLiteral("warning"));
                }
                _lastNotifiedStatus = _t.winchStatus;
            }
            if (_t.motorStatus != _lastNotifiedMotorStatus) {
                if (WinchProtocol::motorStatusIsFault(_t.motorStatus)) {
                    qgcApp()->showTransientTopMessage(WinchProtocol::motorStatusText(_model, _t.motorStatus), tr("Winch Motor"), 8000, QStringLiteral("warning"));
                }
                _lastNotifiedMotorStatus = _t.motorStatus;
            }
        } else if (static_cast<uint8_t>(frame[1]) == WinchProtocol::kFuncCommand) {
            qCDebug(WinchControllerLog) << "Winch acknowledged command register" << WinchProtocol::frameRegister(frame);
        }
    }
}

void WinchController::_handleCtrl(const QByteArray &payload)
{
    if (payload.isEmpty()) {
        return;
    }
    // STATUS: [0x81][version][flags][seq_state][fs_action][rangefinder_cm u16][target_cm u16]
    //   flags bit0 winch seen, bit1 rangefinder ok
    if (static_cast<uint8_t>(payload[0]) == WinchTunnel::kMsgStatus && payload.size() >= 9) {
        _bridgeVersion = static_cast<uint8_t>(payload[1]);
        const uint8_t flags = static_cast<uint8_t>(payload[2]);
        _sequenceState = static_cast<uint8_t>(payload[3]);
        _failsafeAction = static_cast<uint8_t>(payload[4]);
        _rangefinderOk = (flags & 0x02) != 0;
        _rangefinderDistance = _le16(payload, 5) / 100.0;
        _sequenceTarget = _le16(payload, 7) / 100.0;
        emit bridgeStatusChanged();
    }
}

void WinchController::_timerTick()
{
    if (_bridgeConnected && (!_sinceBridge.isValid() || _sinceBridge.elapsed() > kBridgeTimeoutMs)) {
        _bridgeConnected = false;
        _winchConnected = false;
        emit connectionChanged();
        emit telemetryChanged();
        return;
    }
    if (_winchConnected && (!_sinceTelemetry.isValid() || _sinceTelemetry.elapsed() > kTelemetryTimeoutMs)) {
        _winchConnected = false;
        emit connectionChanged();
        emit telemetryChanged();
    }
    if (_bridgeConnected) {
        // Tells the bridge Nexus is still there; it runs its link loss failsafe when these stop
        _sendCtrl(WinchTunnel::kCmdKeepalive);
    }
}

void WinchController::_sendTunnel(uint16_t payloadType, const QByteArray &payload)
{
    SharedLinkInterfacePtr sharedLink = _vehicle->vehicleLinkManager()->primaryLink().lock();
    if (!sharedLink) {
        return;
    }

    mavlink_tunnel_t tunnel{};
    tunnel.target_system = static_cast<uint8_t>(_vehicle->id());
    tunnel.target_component = 0;
    tunnel.payload_type = payloadType;
    tunnel.payload_length = static_cast<uint8_t>(qMin<qsizetype>(payload.size(), sizeof(tunnel.payload)));
    memcpy(tunnel.payload, payload.constData(), tunnel.payload_length);

    mavlink_message_t msg;
    (void) mavlink_msg_tunnel_encode_chan(MAVLinkProtocol::instance()->getSystemId(), MAVLinkProtocol::getComponentId(),
                                          sharedLink->mavlinkChannel(), &msg, &tunnel);
    (void) _vehicle->sendMessageOnLinkThreadSafe(sharedLink.get(), msg);
}

bool WinchController::_canCommand()
{
    if (!_bridgeConnected) {
        _setLastCommandText(tr("Winch bridge not connected."));
        return false;
    }
    return true;
}

void WinchController::_sendRaw(const QByteArray &frame, const QString &description)
{
    if (!_canCommand()) {
        return;
    }
    _sendTunnel(WinchTunnel::kPayloadRaw, frame);
    _setLastCommandText(description);
}

void WinchController::_sendCtrl(uint8_t cmd, const QByteArray &args)
{
    QByteArray payload;
    payload.append(static_cast<char>(cmd));
    payload.append(args);
    _sendTunnel(WinchTunnel::kPayloadCtrl, payload);
}

void WinchController::_setLastCommandText(const QString &text)
{
    if (text != _lastCommandText) {
        _lastCommandText = text;
        emit lastCommandTextChanged();
    }
}

void WinchController::stop()
{
    // Always send, even if a sequence is running: the bridge cancels the sequence on a raw stop too
    _sendRaw(WinchProtocol::buildByteCommand(WinchProtocol::kRegStop, 0), tr("Stop sent."));
}

void WinchController::lowerToGround()
{
    _sendRaw(WinchProtocol::buildByteCommand(WinchProtocol::kRegLowerToBottom, 0xFF), tr("Lowering until touchdown."));
}

void WinchController::raiseFully()
{
    _sendRaw(WinchProtocol::buildByteCommand(WinchProtocol::kRegRaiseFully, 0xFF), tr("Raising fully."));
}

void WinchController::lowerBy(double meters)
{
    if (meters <= 0) {
        return;
    }
    _sendRaw(WinchProtocol::buildLengthCommand(WinchProtocol::kRegLowerByLength, meters), tr("Lowering %1 m.").arg(meters, 0, 'f', 2));
}

void WinchController::raiseBy(double meters)
{
    if (meters <= 0) {
        return;
    }
    _sendRaw(WinchProtocol::buildLengthCommand(WinchProtocol::kRegRaiseByLength, meters), tr("Raising %1 m.").arg(meters, 0, 'f', 2));
}

void WinchController::zeroRopeLength()
{
    _sendRaw(WinchProtocol::buildByteCommand(WinchProtocol::kRegZeroRopeLength, 0xFF), tr("Rope length reset to zero."));
}

void WinchController::cutterCheck()
{
    _sendRaw(WinchProtocol::buildByteCommand(WinchProtocol::kRegFuseCheck, 0xFF), tr("Cutter check sent."));
}

void WinchController::cutRope()
{
    qCWarning(WinchControllerLog) << "Rope cut commanded";
    _sendRaw(WinchProtocol::buildByteCommand(WinchProtocol::kRegRopeCut, 0xFF), tr("ROPE CUT sent."));
}

void WinchController::smartLower(double hookOffsetMeters, double marginMeters, bool autoRetract, int dwellSec)
{
    if (!_canCommand()) {
        return;
    }
    QByteArray args;
    _appendLe16(args, static_cast<quint16>(qBound(0, qRound(hookOffsetMeters * 100.0), 65535)));
    _appendLe16(args, static_cast<quint16>(qBound(0, qRound(marginMeters * 100.0), 65535)));
    args.append(static_cast<char>(autoRetract ? 1 : 0));
    args.append(static_cast<char>(qBound(0, dwellSec, 255)));
    _sendCtrl(WinchTunnel::kCmdSmartLower, args);
    _setLastCommandText(tr("Rangefinder delivery started on board."));
}

void WinchController::abortSequence()
{
    _sendCtrl(WinchTunnel::kCmdAbort);
    _setLastCommandText(tr("Delivery sequence stopped."));
}
