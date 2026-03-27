#include "PreFlightMotorSpoolController.h"

#include "QGCApplication.h"

#include <QtCore/QSettings>

namespace {

constexpr int kMotorSpinDurationMilliseconds = 2000;
constexpr int kNoticeDurationMilliseconds = 4200;
constexpr int kAbortSettleMilliseconds = 1000;
constexpr const char *kSpinPowerSettingsKey = "PreFlight/MotorSpoolPowerPercent";
constexpr const char *kLegacyDispatchSpinPowerSettingsKey = "Dispatch/SpinPowerPercent";

QString failureText(const QString &action, Vehicle::MavCmdResultFailureCode_t failureCode, int commandResult)
{
    if (failureCode == Vehicle::MavCmdResultFailureDuplicateCommand) {
        return QObject::tr("%1 could not start because the same command is already pending.").arg(action);
    }

    if (failureCode == Vehicle::MavCmdResultFailureNoResponseToCommand) {
        return QObject::tr("%1 failed because the vehicle did not respond.").arg(action);
    }

    switch (commandResult) {
    case MAV_RESULT_TEMPORARILY_REJECTED:
        return QObject::tr("%1 was temporarily rejected by the vehicle.").arg(action);
    case MAV_RESULT_DENIED:
        return QObject::tr("%1 was denied by the vehicle.").arg(action);
    case MAV_RESULT_UNSUPPORTED:
        return QObject::tr("%1 is not supported by the vehicle.").arg(action);
    case MAV_RESULT_FAILED:
    default:
        return QObject::tr("%1 failed on the vehicle.").arg(action);
    }
}

} // namespace

PreFlightMotorSpoolController::PreFlightMotorSpoolController(QObject *parent)
    : QObject(parent)
{
    _spinPowerPercent = _loadSpinPowerSetting();

    _motorAdvanceTimer.setSingleShot(true);
    connect(&_motorAdvanceTimer, &QTimer::timeout, this, [this]() {
        if (_phase == Phase::Aborting) {
            _finalizeAbort();
        } else if (_phase == Phase::Spinning) {
            _setCompleted();
        }
    });

    _clearOutcome();
}

PreFlightMotorSpoolController::~PreFlightMotorSpoolController()
{
    _stopTimers();

    if (_sequenceVehicle) {
        if ((_phase == Phase::Spinning || _phase == Phase::Aborting) && _motorCount > 0) {
            _sequenceVehicle->motorTest(1, 0, 0, false, MOTOR_TEST_ORDER_SEQUENCE, 1);
        }
    }

    _disconnectSequenceVehicleSignals();
}

QObject *PreFlightMotorSpoolController::activeVehicle() const
{
    return _activeVehicle;
}

void PreFlightMotorSpoolController::setActiveVehicle(QObject *activeVehicle)
{
    if (_activeVehicle == activeVehicle) {
        return;
    }

    if (_sequenceVehicle) {
        if ((_phase == Phase::Spinning || _phase == Phase::Aborting) && _motorCount > 0) {
            _sequenceVehicle->motorTest(1, 0, 0, false, MOTOR_TEST_ORDER_SEQUENCE, 1);
        }
    }

    _stopTimers();
    _disconnectSequenceVehicleSignals();
    _sequenceVehicle.clear();
    _activeVehicle = activeVehicle;
    _phase = Phase::Idle;
    _currentMotorIndex = 0;
    _motorCount = 0;
    _clearOutcome();
    emit activeVehicleChanged();
    emit stateChanged();
}

bool PreFlightMotorSpoolController::available() const
{
    return _isOperationalVehicle(_activeVehiclePtr());
}

int PreFlightMotorSpoolController::spinPowerPercent() const
{
    return _spinPowerPercent;
}

void PreFlightMotorSpoolController::setSpinPowerPercent(int spinPowerPercent)
{
    spinPowerPercent = qBound(5, spinPowerPercent, 15);
    if (_spinPowerPercent == spinPowerPercent) {
        return;
    }

    _spinPowerPercent = spinPowerPercent;
    _saveSpinPowerSetting();
    if (!running()) {
        _clearOutcome();
    }
    emit spinPowerPercentChanged();
    emit stateChanged();
}

bool PreFlightMotorSpoolController::running() const
{
    return _phase == Phase::Spinning || _phase == Phase::Aborting;
}

bool PreFlightMotorSpoolController::passed() const
{
    return _phase == Phase::Completed;
}

bool PreFlightMotorSpoolController::failed() const
{
    return _phase == Phase::Failed;
}

QString PreFlightMotorSpoolController::statusText() const
{
    return _statusText;
}

QString PreFlightMotorSpoolController::buttonText() const
{
    return running() ? tr("Running motor spool sequence") : tr("Run spool sequence");
}

bool PreFlightMotorSpoolController::canStart() const
{
    return available() && !running();
}

bool PreFlightMotorSpoolController::canAbort() const
{
    return running();
}

void PreFlightMotorSpoolController::startSequence()
{
    if (running()) {
        return;
    }

    _clearOutcome();

    Vehicle *vehicle = _activeVehiclePtr();
    if (!_isOperationalVehicle(vehicle)) {
        _setFailure(tr("Motor spool check is only available for the active ArduPilot multirotor."));
        return;
    }

    const int motorCount = vehicle->motorCount();
    if (motorCount <= 0) {
        _setFailure(tr("Motor count is unavailable. The spool sequence cannot run yet."));
        return;
    }

    _stopTimers();
    _disconnectSequenceVehicleSignals();
    _sequenceVehicle = vehicle;
    _motorCount = motorCount;
    _currentMotorIndex = 0;
    _destroyedConnection = connect(vehicle, &QObject::destroyed, this, [this]() {
        _stopTimers();
        _disconnectSequenceVehicleSignals();
        _sequenceVehicle.clear();
        _setFailure(tr("Vehicle became unavailable during the motor spool sequence."));
    });

    if (vehicle->armed()) {
        _setFailure(tr("Disarm the vehicle before running the motor spool sequence."));
    } else {
        _beginMotorSequence();
    }
}

void PreFlightMotorSpoolController::abortSequence()
{
    if (!running()) {
        _clearOutcome();
        emit stateChanged();
        return;
    }

    _stopTimers();

    if (!_sequenceVehicle) {
        _finalizeAbort();
        return;
    }

    if (_phase == Phase::Spinning) {
        _phase = Phase::Aborting;
        _setStatus(tr("Stopping motor spool sequence."));
        _sequenceVehicle->motorTest(1, 0, 0, false, MOTOR_TEST_ORDER_SEQUENCE, 1);
        _motorAdvanceTimer.start(kAbortSettleMilliseconds);
        return;
    }

    _finalizeAbort();
}

void PreFlightMotorSpoolController::reset()
{
    if (running()) {
        abortSequence();
        return;
    }

    _clearOutcome();
    emit stateChanged();
}

Vehicle *PreFlightMotorSpoolController::_activeVehiclePtr() const
{
    return qobject_cast<Vehicle*>(_activeVehicle);
}

bool PreFlightMotorSpoolController::_isOperationalVehicle(const Vehicle *vehicle) const
{
    return vehicle && vehicle->apmFirmware() && vehicle->multiRotor() && !vehicle->vtol();
}

void PreFlightMotorSpoolController::_setStatus(const QString &statusText)
{
    _statusText = statusText;
    emit stateChanged();
}

void PreFlightMotorSpoolController::_setFailure(const QString &statusText, const QString &noticeText)
{
    _stopTimers();

    if (_sequenceVehicle && (_phase == Phase::Spinning || _phase == Phase::Aborting) && _motorCount > 0) {
        _sequenceVehicle->motorTest(1, 0, 0, false, MOTOR_TEST_ORDER_SEQUENCE, 1);
    }

    _disconnectSequenceVehicleSignals();
    _sequenceVehicle.clear();
    _phase = Phase::Failed;
    _statusText = statusText;
    _showNotice(noticeText.isEmpty() ? statusText : noticeText, QStringLiteral("error"));
    emit stateChanged();
}

void PreFlightMotorSpoolController::_setCompleted()
{
    _stopTimers();
    _disconnectSequenceVehicleSignals();
    _sequenceVehicle.clear();
    _phase = Phase::Completed;
    _statusText = tr("Motor spool sequence completed successfully.");
    _showNotice(tr("Motor spool sequence completed successfully."), QStringLiteral("success"));
    emit stateChanged();
}

void PreFlightMotorSpoolController::_clearOutcome()
{
    if (running()) {
        return;
    }

    _phase = Phase::Idle;
    _currentMotorIndex = 0;
    _motorCount = 0;
    _statusText = available()
        ? tr("Set spin power, then run the low-speed spool sequence before launch. The vehicle must be disarmed.")
        : tr("Operational motor spool check is available for the active ArduPilot multirotor.");
}

void PreFlightMotorSpoolController::_beginMotorSequence()
{
    if (!_sequenceVehicle) {
        _setFailure(tr("Vehicle became unavailable before the motor spool sequence could start."));
        return;
    }

    _phase = Phase::Spinning;
    _currentMotorIndex = 1;
    _setStatus(tr("Starting motor spool sequence across %1 motors at %2%.")
                   .arg(_motorCount)
                   .arg(_spinPowerPercent));

    Vehicle::MavCmdAckHandlerInfo_t handlerInfo = {};
    handlerInfo.resultHandler = &PreFlightMotorSpoolController::_motorStartAckHandler;
    handlerInfo.resultHandlerData = this;

    _sequenceVehicle->sendMavCommandWithHandler(&handlerInfo,
                                                _sequenceVehicle->defaultComponentId(),
                                                MAV_CMD_DO_MOTOR_TEST,
                                                1.0f,
                                                MOTOR_TEST_THROTTLE_PERCENT,
                                                static_cast<float>(_spinPowerPercent),
                                                static_cast<float>(kMotorSpinDurationMilliseconds / 1000),
                                                static_cast<float>(_motorCount),
                                                MOTOR_TEST_ORDER_SEQUENCE);
}

void PreFlightMotorSpoolController::_finalizeAbort()
{
    _stopTimers();
    _disconnectSequenceVehicleSignals();
    _sequenceVehicle.clear();
    _phase = Phase::Idle;
    _currentMotorIndex = 0;
    _motorCount = 0;
    _statusText = tr("Motor spool sequence aborted. Run it again when you are ready.");
    _showNotice(tr("Motor spool sequence aborted."), QStringLiteral("warning"));
    emit stateChanged();
}

void PreFlightMotorSpoolController::_handleMotorStartAck(int commandResult, Vehicle::MavCmdResultFailureCode_t failureCode)
{
    if (!_sequenceVehicle) {
        return;
    }

    if (_phase == Phase::Aborting) {
        return;
    }

    if (failureCode != Vehicle::MavCmdResultCommandResultOnly || commandResult != MAV_RESULT_ACCEPTED) {
        _setFailure(failureText(tr("Motor spool sequence"), failureCode, commandResult));
        return;
    }

    _setStatus(tr("Spinning %1 motors in sequence at %2%.")
                   .arg(_motorCount)
                   .arg(_spinPowerPercent));
    _motorAdvanceTimer.start(_sequenceDurationMilliseconds());
}

int PreFlightMotorSpoolController::_sequenceDurationMilliseconds() const
{
    if (_motorCount <= 0) {
        return kMotorSpinDurationMilliseconds;
    }

    // ArduPilot's internal sequenced motor test inserts a zero-output interval of 50% of the
    // per-motor timeout between motors. With a 2 second timeout this is a 1 second gap.
    return (_motorCount * kMotorSpinDurationMilliseconds) +
           ((_motorCount - 1) * (kMotorSpinDurationMilliseconds / 2)) +
           250;
}

void PreFlightMotorSpoolController::_stopTimers()
{
    _motorAdvanceTimer.stop();
}

void PreFlightMotorSpoolController::_disconnectSequenceVehicleSignals()
{
    if (_destroyedConnection) {
        disconnect(_destroyedConnection);
        _destroyedConnection = {};
    }
}

void PreFlightMotorSpoolController::_showNotice(const QString &message, const QString &severity) const
{
    qgcApp()->showTransientTopMessage(message, tr("Motor Spool Check"), kNoticeDurationMilliseconds, severity);
}

int PreFlightMotorSpoolController::_loadSpinPowerSetting() const
{
    QSettings settings;
    if (settings.contains(QLatin1String(kSpinPowerSettingsKey))) {
        return qBound(5, settings.value(QLatin1String(kSpinPowerSettingsKey), 10).toInt(), 15);
    }

    return qBound(5, settings.value(QLatin1String(kLegacyDispatchSpinPowerSettingsKey), 10).toInt(), 15);
}

void PreFlightMotorSpoolController::_saveSpinPowerSetting() const
{
    QSettings settings;
    settings.setValue(QLatin1String(kSpinPowerSettingsKey), _spinPowerPercent);
}

void PreFlightMotorSpoolController::_motorStartAckHandler(void *resultHandlerData, int /*compId*/, const mavlink_command_ack_t &ack, Vehicle::MavCmdResultFailureCode_t failureCode)
{
    auto *controller = static_cast<PreFlightMotorSpoolController*>(resultHandlerData);
    if (!controller) {
        return;
    }

    controller->_handleMotorStartAck(static_cast<int>(ack.result), failureCode);
}
