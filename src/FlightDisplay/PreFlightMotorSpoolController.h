#pragma once

#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QTimer>

#include "Vehicle.h"

class PreFlightMotorSpoolController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QObject* activeVehicle READ activeVehicle WRITE setActiveVehicle NOTIFY activeVehicleChanged)
    Q_PROPERTY(bool available READ available NOTIFY stateChanged)
    Q_PROPERTY(int spinPowerPercent READ spinPowerPercent WRITE setSpinPowerPercent NOTIFY spinPowerPercentChanged)
    Q_PROPERTY(bool running READ running NOTIFY stateChanged)
    Q_PROPERTY(bool passed READ passed NOTIFY stateChanged)
    Q_PROPERTY(bool failed READ failed NOTIFY stateChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY stateChanged)
    Q_PROPERTY(QString buttonText READ buttonText NOTIFY stateChanged)
    Q_PROPERTY(bool canStart READ canStart NOTIFY stateChanged)
    Q_PROPERTY(bool canAbort READ canAbort NOTIFY stateChanged)

public:
    explicit PreFlightMotorSpoolController(QObject *parent = nullptr);
    ~PreFlightMotorSpoolController() override;

    QObject* activeVehicle() const;
    void setActiveVehicle(QObject *activeVehicle);

    bool available() const;
    int spinPowerPercent() const;
    void setSpinPowerPercent(int spinPowerPercent);
    bool running() const;
    bool passed() const;
    bool failed() const;
    QString statusText() const;
    QString buttonText() const;
    bool canStart() const;
    bool canAbort() const;

    Q_INVOKABLE void startSequence();
    Q_INVOKABLE void abortSequence();
    Q_INVOKABLE void reset();

signals:
    void activeVehicleChanged();
    void spinPowerPercentChanged();
    void stateChanged();

private:
    enum class Phase {
        Idle,
        Spinning,
        Aborting,
        Completed,
        Failed,
    };

    [[nodiscard]] Vehicle* _activeVehiclePtr() const;
    [[nodiscard]] bool _isOperationalVehicle(const Vehicle *vehicle) const;
    void _setStatus(const QString &statusText);
    void _setFailure(const QString &statusText, const QString &noticeText = QString());
    void _setCompleted();
    void _clearOutcome();
    void _beginMotorSequence();
    void _finalizeAbort();
    void _handleMotorStartAck(int commandResult, Vehicle::MavCmdResultFailureCode_t failureCode);
    [[nodiscard]] int _sequenceDurationMilliseconds() const;
    void _stopTimers();
    void _disconnectSequenceVehicleSignals();
    void _showNotice(const QString &message, const QString &severity) const;
    [[nodiscard]] int _loadSpinPowerSetting() const;
    void _saveSpinPowerSetting() const;
    static void _motorStartAckHandler(void *resultHandlerData, int compId, const mavlink_command_ack_t &ack, Vehicle::MavCmdResultFailureCode_t failureCode);

    QObject *_activeVehicle = nullptr;
    QPointer<Vehicle> _sequenceVehicle;
    QTimer _motorAdvanceTimer;
    QMetaObject::Connection _destroyedConnection;
    Phase _phase = Phase::Idle;
    int _spinPowerPercent = 10;
    int _motorCount = 0;
    int _currentMotorIndex = 0;
    QString _statusText;
};
