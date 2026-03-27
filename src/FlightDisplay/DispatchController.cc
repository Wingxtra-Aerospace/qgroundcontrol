#include "DispatchController.h"

#include "Fact.h"
#include "MissionItem.h"
#include "MissionManager.h"
#include "MultiVehicleManager.h"
#include "ParameterManager.h"
#include "QGCApplication.h"
#include "Vehicle.h"

#include <QtCore/QTimer>
#include <QtCore/QPointer>

constexpr int kDispatchNoticeDurationMs = 4200;
constexpr int kContinueAfterLandBit = 1 << 1;

class DispatchSession : public QObject
{
public:
    enum class Stage {
        UploadingMission,
        MissionActive,
        AwaitPayloadConfirmation,
        AwaitManualReturn,
    };

    DispatchSession(QObject *parent, Vehicle *sessionVehicle)
        : QObject(parent)
        , vehicle(sessionVehicle)
        , landedTimer(new QTimer(this))
    {
        landedTimer->setSingleShot(true);
    }

    QPointer<Vehicle> vehicle;
    DispatchWorkflow::Request request;
    DispatchWorkflow::GeneratedMission mission;
    DispatchWorkflow::GeneratedMission manualReturnMission;
    Stage stage = Stage::UploadingMission;
    bool manualReturnUpload = false;
    bool preferSmartRTL = false;
    bool supportsSmartRTL = false;
    QString title;
    QString message;
    QTimer *landedTimer = nullptr;
    QMetaObject::Connection sendCompleteConnection;
    QMetaObject::Connection missionErrorConnection;
    QMetaObject::Connection missionIndexConnection;
    QMetaObject::Connection flyingConnection;
    QMetaObject::Connection armedConnection;
};

DispatchController::DispatchController(QObject *parent)
    : QObject(parent)
{
    _recalculate();
}

DispatchController::~DispatchController()
{
    const QList<int> vehicleIds = _sessions.keys();
    for (const int vehicleId : vehicleIds) {
        _clearVehicleSession(vehicleId);
    }
}

QObject *DispatchController::activeVehicle() const { return _activeVehicle; }

void DispatchController::setActiveVehicle(QObject *activeVehicle)
{
    if (_activeVehicle == activeVehicle) {
        return;
    }

    _activeVehicle = activeVehicle;
    emit activeVehicleChanged();
    emit contextChanged();
    _recalculate();
    _refreshSessionState();
}

bool DispatchController::hasActiveVehicle() const { return _hasActiveVehicle; }
void DispatchController::setHasActiveVehicle(bool hasActiveVehicle)
{
    if (_hasActiveVehicle == hasActiveVehicle) {
        return;
    }

    _hasActiveVehicle = hasActiveVehicle;
    emit contextChanged();
    _recalculate();
}

bool DispatchController::actionAvailable() const { return _actionAvailable; }
void DispatchController::setActionAvailable(bool actionAvailable)
{
    if (_actionAvailable == actionAvailable) {
        return;
    }

    _actionAvailable = actionAvailable;
    emit contextChanged();
    _recalculate();
}

bool DispatchController::missionAvailable() const { return _missionAvailable; }
void DispatchController::setMissionAvailable(bool missionAvailable)
{
    if (_missionAvailable == missionAvailable) {
        return;
    }

    _missionAvailable = missionAvailable;
    emit contextChanged();
    _recalculate();
}

QGeoCoordinate DispatchController::vehicleCoordinate() const { return _vehicleCoordinate; }
void DispatchController::setVehicleCoordinate(const QGeoCoordinate &vehicleCoordinate)
{
    if (_vehicleCoordinate == vehicleCoordinate) {
        return;
    }

    _vehicleCoordinate = vehicleCoordinate;
    emit contextChanged();
    _recalculate();
}

QGeoCoordinate DispatchController::homePosition() const { return _homePosition; }
void DispatchController::setHomePosition(const QGeoCoordinate &homePosition)
{
    if (_homePosition == homePosition) {
        return;
    }

    _homePosition = homePosition;
    emit contextChanged();
    _recalculate();
}

double DispatchController::currentAltitudeMeters() const { return _currentAltitudeMeters; }
void DispatchController::setCurrentAltitudeMeters(double currentAltitudeMeters)
{
    if ((qIsNaN(_currentAltitudeMeters) && qIsNaN(currentAltitudeMeters)) ||
        (!qIsNaN(_currentAltitudeMeters) && !qIsNaN(currentAltitudeMeters) && qFuzzyCompare(_currentAltitudeMeters, currentAltitudeMeters))) {
        return;
    }

    _currentAltitudeMeters = currentAltitudeMeters;
    emit contextChanged();
    _recalculate();
}

double DispatchController::minAltitudeAppUnits() const { return _minAltitudeAppUnits; }
void DispatchController::setMinAltitudeAppUnits(double minAltitudeAppUnits)
{
    if (qFuzzyCompare(_minAltitudeAppUnits, minAltitudeAppUnits)) {
        return;
    }

    _minAltitudeAppUnits = minAltitudeAppUnits;
    emit contextChanged();
    _recalculate();
}

double DispatchController::maxAltitudeAppUnits() const { return _maxAltitudeAppUnits; }
void DispatchController::setMaxAltitudeAppUnits(double maxAltitudeAppUnits)
{
    if (qFuzzyCompare(_maxAltitudeAppUnits, maxAltitudeAppUnits)) {
        return;
    }

    _maxAltitudeAppUnits = maxAltitudeAppUnits;
    emit contextChanged();
    _recalculate();
}

double DispatchController::maxDistanceMeters() const { return _maxDistanceMeters; }
void DispatchController::setMaxDistanceMeters(double maxDistanceMeters)
{
    if (qFuzzyCompare(_maxDistanceMeters, maxDistanceMeters)) {
        return;
    }

    _maxDistanceMeters = maxDistanceMeters;
    emit contextChanged();
    _recalculate();
}

bool DispatchController::vehicleFlying() const { return _vehicleFlying; }
void DispatchController::setVehicleFlying(bool vehicleFlying)
{
    if (_vehicleFlying == vehicleFlying) {
        return;
    }

    _vehicleFlying = vehicleFlying;
    emit contextChanged();
    _recalculate();
}

bool DispatchController::supportsSmartRTL() const { return _supportsSmartRTL; }
void DispatchController::setSupportsSmartRTL(bool supportsSmartRTL)
{
    if (_supportsSmartRTL == supportsSmartRTL) {
        return;
    }

    _supportsSmartRTL = supportsSmartRTL;
    emit contextChanged();
    _recalculate();
}

bool DispatchController::hasGripper() const { return _hasGripper; }
void DispatchController::setHasGripper(bool hasGripper)
{
    if (_hasGripper == hasGripper) {
        return;
    }

    _hasGripper = hasGripper;
    emit contextChanged();
    _recalculate();
}

QString DispatchController::pasteCoordinateText() const { return _pasteCoordinateText; }
void DispatchController::setPasteCoordinateText(const QString &pasteCoordinateText)
{
    if (_pasteCoordinateText == pasteCoordinateText) {
        return;
    }

    _pasteCoordinateText = pasteCoordinateText;
    emit pasteCoordinateTextChanged();

    const ParsedCoordinate parsedCoordinate = _parseCoordinateText(_pasteCoordinateText);
    if (parsedCoordinate.valid) {
        _setCoordinateText(QString::number(parsedCoordinate.latitude, 'f', 7),
                           QString::number(parsedCoordinate.longitude, 'f', 7));
    }

    _recalculate();
}

QString DispatchController::latitudeText() const { return _latitudeText; }
void DispatchController::setLatitudeText(const QString &latitudeText)
{
    if (_latitudeText == latitudeText) {
        return;
    }

    _latitudeText = latitudeText;
    emit latitudeTextChanged();
    _recalculate();
}

QString DispatchController::longitudeText() const { return _longitudeText; }
void DispatchController::setLongitudeText(const QString &longitudeText)
{
    if (_longitudeText == longitudeText) {
        return;
    }

    _longitudeText = longitudeText;
    emit longitudeTextChanged();
    _recalculate();
}

QString DispatchController::transitAltitudeText() const { return _transitAltitudeText; }
void DispatchController::setTransitAltitudeText(const QString &transitAltitudeText)
{
    if (_transitAltitudeText == transitAltitudeText) {
        return;
    }

    _transitAltitudeText = transitAltitudeText;
    emit transitAltitudeTextChanged();
    _recalculate();
}

QString DispatchController::deliveryAltitudeText() const { return _deliveryAltitudeText; }
void DispatchController::setDeliveryAltitudeText(const QString &deliveryAltitudeText)
{
    if (_deliveryAltitudeText == deliveryAltitudeText) {
        return;
    }

    _deliveryAltitudeText = deliveryAltitudeText;
    emit deliveryAltitudeTextChanged();
    _recalculate();
}

int DispatchController::payloadAction() const { return _payloadAction; }
void DispatchController::setPayloadAction(int payloadAction)
{
    if (_payloadAction == payloadAction) {
        return;
    }

    _payloadAction = payloadAction;
    emit payloadActionChanged();
    _recalculate();
}

QString DispatchController::relayIndexText() const { return _relayIndexText; }
void DispatchController::setRelayIndexText(const QString &relayIndexText)
{
    if (_relayIndexText == relayIndexText) {
        return;
    }

    _relayIndexText = relayIndexText;
    emit relayIndexTextChanged();
    _recalculate();
}

QString DispatchController::servoNumberText() const { return _servoNumberText; }
void DispatchController::setServoNumberText(const QString &servoNumberText)
{
    if (_servoNumberText == servoNumberText) {
        return;
    }

    _servoNumberText = servoNumberText;
    emit servoNumberTextChanged();
    _recalculate();
}

QString DispatchController::servoPwmText() const { return _servoPwmText; }
void DispatchController::setServoPwmText(const QString &servoPwmText)
{
    if (_servoPwmText == servoPwmText) {
        return;
    }

    _servoPwmText = servoPwmText;
    emit servoPwmTextChanged();
    _recalculate();
}

bool DispatchController::automaticExecution() const { return _automaticExecution; }
void DispatchController::setAutomaticExecution(bool automaticExecution)
{
    if (_automaticExecution == automaticExecution) {
        return;
    }

    _automaticExecution = automaticExecution;
    emit automaticExecutionChanged();
    _recalculate();
}

bool DispatchController::returnAfterDelivery() const { return _returnAfterDelivery; }
void DispatchController::setReturnAfterDelivery(bool returnAfterDelivery)
{
    if (_returnAfterDelivery == returnAfterDelivery) {
        return;
    }

    _returnAfterDelivery = returnAfterDelivery;
    emit returnAfterDeliveryChanged();
    _recalculate();
}

bool DispatchController::preferSmartRTL() const { return _preferSmartRTL; }
void DispatchController::setPreferSmartRTL(bool preferSmartRTL)
{
    if (_preferSmartRTL == preferSmartRTL) {
        return;
    }

    _preferSmartRTL = preferSmartRTL;
    emit preferSmartRTLChanged();
    _recalculate();
}

bool DispatchController::replaceMissionConfirmed() const { return _replaceMissionConfirmed; }
void DispatchController::setReplaceMissionConfirmed(bool replaceMissionConfirmed)
{
    if (_replaceMissionConfirmed == replaceMissionConfirmed) {
        return;
    }

    _replaceMissionConfirmed = replaceMissionConfirmed;
    emit replaceMissionConfirmedChanged();
    _recalculate();
}

bool DispatchController::coordinateValid() const { return _coordinateValid; }
bool DispatchController::requestReady() const { return _requestReady; }
QGeoCoordinate DispatchController::targetCoordinate() const { return _targetCoordinate; }
double DispatchController::distanceMeters() const { return _distanceMeters; }
QString DispatchController::formattedDistance() const { return _formattedDistance; }
QString DispatchController::currentAltitudeDisplay() const { return _currentAltitudeDisplay; }
QString DispatchController::validationMessage() const { return _validationMessage; }
bool DispatchController::continueAfterLandEnabled() const { return _continueAfterLandEnabled; }
bool DispatchController::landedAutomaticAvailable() const { return _landedAutomaticAvailable; }
bool DispatchController::sessionActive() const { return _currentSession() != nullptr; }
QString DispatchController::sessionTitle() const { return _sessionTitle; }
QString DispatchController::sessionMessage() const { return _sessionMessage; }
bool DispatchController::awaitingPayloadConfirmation() const
{
    DispatchSession *session = _currentSession();
    return session && session->stage == DispatchSession::Stage::AwaitPayloadConfirmation;
}

bool DispatchController::awaitingManualReturn() const
{
    DispatchSession *session = _currentSession();
    return session && session->stage == DispatchSession::Stage::AwaitManualReturn;
}

bool DispatchController::canAbortSession() const
{
    DispatchSession *session = _currentSession();
    return session != nullptr;
}

void DispatchController::reset(const QGeoCoordinate &initialCoordinate, double defaultTransitAltitudeMeters, double defaultDeliveryAltitudeMeters)
{
    if (sessionActive()) {
        _refreshSessionState();
        return;
    }

    _pasteCoordinateText.clear();
    emit pasteCoordinateTextChanged();
    _setCoordinateText(QString::number(initialCoordinate.latitude(), 'f', 7),
                       QString::number(initialCoordinate.longitude(), 'f', 7));
    _transitAltitudeText = QString::number(defaultTransitAltitudeMeters, 'f', 1);
    emit transitAltitudeTextChanged();
    _deliveryAltitudeText = QString::number(defaultDeliveryAltitudeMeters, 'f', 1);
    emit deliveryAltitudeTextChanged();
    _payloadAction = PayloadNone;
    emit payloadActionChanged();
    _relayIndexText.clear();
    emit relayIndexTextChanged();
    _servoNumberText.clear();
    emit servoNumberTextChanged();
    _servoPwmText.clear();
    emit servoPwmTextChanged();
    _automaticExecution = false;
    emit automaticExecutionChanged();
    _returnAfterDelivery = true;
    emit returnAfterDeliveryChanged();
    _preferSmartRTL = false;
    emit preferSmartRTLChanged();
    _replaceMissionConfirmed = false;
    emit replaceMissionConfirmedChanged();
    _recalculate();
}

void DispatchController::clear()
{
    if (sessionActive()) {
        _refreshSessionState();
        return;
    }

    _pasteCoordinateText.clear();
    _latitudeText.clear();
    _longitudeText.clear();
    _transitAltitudeText.clear();
    _deliveryAltitudeText.clear();
    _relayIndexText.clear();
    _servoNumberText.clear();
    _servoPwmText.clear();
    _replaceMissionConfirmed = false;
    _payloadAction = PayloadNone;
    _automaticExecution = false;
    _returnAfterDelivery = true;
    _preferSmartRTL = false;
    emit pasteCoordinateTextChanged();
    emit latitudeTextChanged();
    emit longitudeTextChanged();
    emit transitAltitudeTextChanged();
    emit deliveryAltitudeTextChanged();
    emit relayIndexTextChanged();
    emit servoNumberTextChanged();
    emit servoPwmTextChanged();
    emit replaceMissionConfirmedChanged();
    emit payloadActionChanged();
    emit automaticExecutionChanged();
    emit returnAfterDeliveryChanged();
    emit preferSmartRTLChanged();
    _recalculate();
}

bool DispatchController::beginDispatch()
{
    Vehicle *vehicle = _activeVehiclePtr();
    if (!vehicle || sessionActive() || !_requestReady) {
        return false;
    }

    DispatchSession *session = new DispatchSession(this, vehicle);
    session->request = _requestForMissionBuild();
    session->mission = DispatchWorkflow::buildMission(session->request);
    session->preferSmartRTL = _preferSmartRTL;
    session->supportsSmartRTL = _supportsSmartRTL;
    if (!session->mission.valid) {
        delete session;
        return false;
    }

    const int vehicleId = vehicle->id();
    _clearVehicleSession(vehicleId);
    _sessions.insert(vehicleId, session);

    session->sendCompleteConnection = connect(vehicle->missionManager(), &MissionManager::sendComplete, this, [this, session](bool error) {
        if (!session->vehicle) {
            return;
        }

        if (error) {
            _failSession(session, tr("Dispatch mission upload failed."));
            return;
        }

        if (session->manualReturnUpload) {
            session->manualReturnUpload = false;
            _startUploadedMission(session);
            return;
        }

        _startUploadedMission(session);
    });

    session->missionErrorConnection = connect(vehicle->missionManager(), &MissionManager::error, this, [this, session](int, const QString &errorMsg) {
        _failSession(session, errorMsg.isEmpty() ? tr("Dispatch mission transfer failed.") : errorMsg);
    });

    session->missionIndexConnection = connect(vehicle->missionManager(), &MissionManager::currentIndexChanged, this, [this, session](int currentIndex) {
        if (!session->vehicle || session->stage != DispatchSession::Stage::MissionActive) {
            return;
        }

        if (session->mission.confirmationHoldSequence >= 0 && currentIndex == session->mission.confirmationHoldSequence) {
            _enterAwaitPayloadConfirmation(session);
            return;
        }

        if (!session->mission.landedDelivery && session->mission.completionSequence >= 0 && currentIndex >= session->mission.completionSequence) {
            _completeSession(session, session->request.returnAfterDelivery ? tr("Dispatch return started.") : tr("Dispatch is holding at the delivery point."));
        }
    });

    session->flyingConnection = connect(vehicle, &Vehicle::flyingChanged, this, [this, session](bool flying) {
        if (!session->vehicle) {
            return;
        }

        if (session->stage == DispatchSession::Stage::MissionActive && session->mission.landedDelivery && !flying) {
            if (session->request.executionMode == DispatchWorkflow::ExecutionMode::Automatic && session->request.continueAfterLandEnabled) {
                session->landedTimer->start(1500);
            } else {
                _enterAwaitPayloadConfirmation(session);
            }
        }
    });

    session->armedConnection = connect(vehicle, &Vehicle::armedChanged, this, [this, session](bool armed) {
        if (!armed && session->stage == DispatchSession::Stage::MissionActive && !session->mission.landedDelivery) {
            _failSession(session, tr("Dispatch ended because the vehicle disarmed before completion."));
        }
    });

    connect(session->landedTimer, &QTimer::timeout, this, [this, session]() {
        if (!session->vehicle) {
            return;
        }
        if (session->request.returnAfterDelivery) {
            session->stage = DispatchSession::Stage::AwaitManualReturn;
            _setSessionText(session, tr("Dispatch Ready"), tr("Payload action completed. Relaunch return when ready."));
            if (MultiVehicleManager::instance()->activeVehicle() != session->vehicle) {
                _showSessionNotice(session->vehicle->id(), tr("Dispatch"), tr("Vehicle %1 is ready for manual return.").arg(session->vehicle->id()), QStringLiteral("info"));
            }
            emit sessionChanged();
        } else {
            _completeSession(session, tr("Dispatch payload action completed on the vehicle."));
        }
    });

    session->stage = DispatchSession::Stage::UploadingMission;
    _setSessionText(session, tr("Dispatch"), tr("Uploading Dispatch mission to the vehicle."));
    emit sessionChanged();

    return _uploadMission(session, session->mission, false);
}

void DispatchController::abortCurrentStage()
{
    DispatchSession *session = _currentSession();
    if (!session) {
        return;
    }

    _abortSession(session);
}

void DispatchController::confirmPayloadAction()
{
    DispatchSession *session = _currentSession();
    if (!session || !session->vehicle || session->stage != DispatchSession::Stage::AwaitPayloadConfirmation) {
        return;
    }

    if (session->mission.landedDelivery) {
        if (session->request.continueAfterLandEnabled && session->mission.payloadSequence >= 0) {
            session->vehicle->setCurrentMissionSequence(session->mission.payloadSequence);
            session->vehicle->startMission();
            if (session->request.returnAfterDelivery) {
                session->stage = DispatchSession::Stage::AwaitManualReturn;
                _setSessionText(session, tr("Dispatch Ready"), tr("Payload action released. Relaunch return when ready."));
            } else {
                _completeSession(session, tr("Dispatch payload action released."));
                return;
            }
        } else {
            if (!_executePayloadAction(session->vehicle, session->request.payloadAction)) {
                _failSession(session, tr("Dispatch payload action failed."));
                return;
            }
            if (session->request.returnAfterDelivery) {
                session->stage = DispatchSession::Stage::AwaitManualReturn;
                _setSessionText(session, tr("Dispatch Ready"), tr("Payload action completed. Relaunch return when ready."));
            } else {
                _completeSession(session, tr("Dispatch payload action completed."));
                return;
            }
        }
        emit sessionChanged();
        return;
    }

    const int resumeSequence = session->mission.payloadSequence >= 0 ? session->mission.payloadSequence : session->mission.completionSequence;
    if (resumeSequence >= 0) {
        session->vehicle->setCurrentMissionSequence(resumeSequence);
        session->vehicle->startMission();
    }
    session->stage = DispatchSession::Stage::MissionActive;
    _setSessionText(session, tr("Dispatch"), tr("Payload confirmed. Mission continuing."));
    emit sessionChanged();
}

void DispatchController::startManualReturn()
{
    DispatchSession *session = _currentSession();
    if (!session || !session->vehicle || session->stage != DispatchSession::Stage::AwaitManualReturn) {
        return;
    }

    DispatchWorkflow::Request returnRequest = session->request;
    returnRequest.vehicleCoordinate = session->vehicle->coordinate();
    returnRequest.currentAltitudeRelativeMeters = session->vehicle->altitudeRelative()->rawValue().toDouble();
    session->manualReturnMission = DispatchWorkflow::buildManualReturnMission(returnRequest);
    if (!session->manualReturnMission.valid) {
        _failSession(session, tr("Unable to prepare the return mission."));
        return;
    }

    session->manualReturnUpload = true;
    session->stage = DispatchSession::Stage::UploadingMission;
    _setSessionText(session, tr("Dispatch Return"), tr("Uploading return mission to the vehicle."));
    emit sessionChanged();
    (void) _uploadMission(session, session->manualReturnMission, true);
}

void DispatchController::finishManualReturn()
{
    DispatchSession *session = _currentSession();
    if (!session || !session->vehicle || session->stage != DispatchSession::Stage::AwaitManualReturn) {
        return;
    }

    _completeSession(session, tr("Dispatch completed at the delivery point."));
}

Vehicle *DispatchController::_activeVehiclePtr() const
{
    return qobject_cast<Vehicle*>(_activeVehicle);
}

DispatchSession *DispatchController::_currentSession() const
{
    Vehicle *vehicle = _activeVehiclePtr();
    if (!vehicle) {
        return nullptr;
    }

    return _sessions.value(vehicle->id(), nullptr);
}

DispatchWorkflow::Request DispatchController::_requestForMissionBuild() const
{
    DispatchWorkflow::Request request;
    request.vehicleCoordinate = _vehicleCoordinate;
    request.homePosition = _homePosition;
    request.targetCoordinate = _targetCoordinate;
    request.currentAltitudeRelativeMeters = _currentAltitudeMeters;
    request.transitAltitudeRelativeMeters = _parseNumber(_transitAltitudeText);
    request.deliveryAltitudeRelativeMeters = _parseNumber(_deliveryAltitudeText);
    request.maxDistanceMeters = _maxDistanceMeters;
    request.minAltitudeAppUnits = _minAltitudeAppUnits;
    request.maxAltitudeAppUnits = _maxAltitudeAppUnits;
    request.includeTakeoffItem = !_vehicleFlying;
    request.continueAfterLandEnabled = _continueAfterLandEnabled;
    request.returnAfterDelivery = _returnAfterDelivery;
    request.executionMode = _automaticExecution ? DispatchWorkflow::ExecutionMode::Automatic : DispatchWorkflow::ExecutionMode::ConfirmAtDestination;
    request.payloadAction = _payloadActionForRequest();
    return request;
}

DispatchWorkflow::PayloadAction DispatchController::_payloadActionForRequest() const
{
    DispatchWorkflow::PayloadAction action;
    action.type = static_cast<DispatchWorkflow::PayloadActionType>(_payloadAction);
    action.relayIndex = static_cast<int>(_parseNumber(_relayIndexText));
    action.servoNumber = static_cast<int>(_parseNumber(_servoNumberText));
    action.servoPwm = static_cast<int>(_parseNumber(_servoPwmText));
    return action;
}

DispatchController::ParsedCoordinate DispatchController::_parseCoordinateText(const QString &text)
{
    ParsedCoordinate parsedCoordinate;

    const QStringList parts = text.split(',');
    if (parts.count() != 2) {
        return parsedCoordinate;
    }

    bool latitudeOk = false;
    bool longitudeOk = false;
    const double latitude = parts[0].trimmed().toDouble(&latitudeOk);
    const double longitude = parts[1].trimmed().toDouble(&longitudeOk);
    if (!latitudeOk || !longitudeOk) {
        return parsedCoordinate;
    }

    const QGeoCoordinate coordinate(latitude, longitude);
    if (!coordinate.isValid()) {
        return parsedCoordinate;
    }

    parsedCoordinate.valid = true;
    parsedCoordinate.latitude = latitude;
    parsedCoordinate.longitude = longitude;
    return parsedCoordinate;
}

double DispatchController::_parseNumber(const QString &text)
{
    bool ok = false;
    const double value = text.trimmed().toDouble(&ok);
    return ok ? value : std::numeric_limits<double>::quiet_NaN();
}

QString DispatchController::_formatDistance(double distanceMeters) const
{
    if (qIsNaN(distanceMeters)) {
        return QStringLiteral("--");
    }

    if (distanceMeters < 1000.0) {
        return tr("%1 m").arg(QString::number(distanceMeters, 'f', 0));
    }

    return tr("%1 km").arg(QString::number(distanceMeters / 1000.0, 'f', 2));
}

QString DispatchController::_validationMessageForFailure(DispatchWorkflow::ValidationFailure failure) const
{
    switch (failure) {
    case DispatchWorkflow::ValidationFailure::NoActiveVehicle:
        return tr("No active vehicle is available.");
    case DispatchWorkflow::ValidationFailure::ActionUnavailable:
        return tr("Dispatch is only available for ArduPilot multirotors.");
    case DispatchWorkflow::ValidationFailure::InvalidVehicleCoordinate:
        return tr("Vehicle position is not available.");
    case DispatchWorkflow::ValidationFailure::InvalidTargetCoordinate:
        return tr("Enter a valid destination latitude and longitude.");
    case DispatchWorkflow::ValidationFailure::MissingHomeAltitude:
        return tr("Home position altitude is required for Dispatch.");
    case DispatchWorkflow::ValidationFailure::MissingCurrentAltitude:
        return tr("Current relative altitude is required for Dispatch.");
    case DispatchWorkflow::ValidationFailure::InvalidTransitAltitude:
        return tr("Transit altitude must stay within the configured guided altitude limits.");
    case DispatchWorkflow::ValidationFailure::InvalidDeliveryAltitude:
        return tr("Delivery altitude must be 0 for land delivery, or stay within the configured guided altitude limits.");
    case DispatchWorkflow::ValidationFailure::TargetTooFar:
        return tr("Target is too far from the vehicle.");
    case DispatchWorkflow::ValidationFailure::RelayIndexRequired:
        return tr("Enter a relay index for the selected payload action.");
    case DispatchWorkflow::ValidationFailure::ServoNumberRequired:
        return tr("Enter a servo output number for the selected payload action.");
    case DispatchWorkflow::ValidationFailure::ServoPwmRequired:
        return tr("Enter a PWM value for the selected payload action.");
    case DispatchWorkflow::ValidationFailure::AutomaticLandedActionUnavailable:
        return tr("Automatic landed delivery requires the vehicle continue-after-land option to be enabled.");
    case DispatchWorkflow::ValidationFailure::MissionReplacementRequiresConfirmation:
        return tr("Confirm replacement of the current onboard mission before starting Dispatch.");
    case DispatchWorkflow::ValidationFailure::None:
    default:
        return QString();
    }
}

void DispatchController::_recalculate()
{
    const double latitude = _parseNumber(_latitudeText);
    const double longitude = _parseNumber(_longitudeText);
    _targetCoordinate = QGeoCoordinate(latitude, longitude);
    _coordinateValid = _targetCoordinate.isValid();

    const double currentAltitudeForDisplay = _currentAltitudeMeters;
    _currentAltitudeDisplay = qIsNaN(currentAltitudeForDisplay) ? QStringLiteral("--") : QString::number(currentAltitudeForDisplay, 'f', 1);

    Vehicle *vehicle = _activeVehiclePtr();
    _continueAfterLandEnabled = _vehicleContinueAfterLandEnabled(vehicle);

    const DispatchWorkflow::Request request = _requestForMissionBuild();
    const DispatchWorkflow::ValidationResult validation = DispatchWorkflow::validateRequest(request,
                                                                                          _hasActiveVehicle,
                                                                                          _actionAvailable,
                                                                                          _missionAvailable,
                                                                                          _replaceMissionConfirmed);
    _distanceMeters = validation.distanceMeters;
    _formattedDistance = _formatDistance(_distanceMeters);
    _landedAutomaticAvailable = !qIsNaN(request.deliveryAltitudeRelativeMeters) &&
                                request.deliveryAltitudeRelativeMeters <= 0.0 &&
                                _continueAfterLandEnabled;

    _validationMessage = _validationMessageForFailure(validation.failure);
    if (!_validationMessage.isEmpty()) {
        _requestReady = false;
    } else if ((_payloadAction == PayloadGripperRelease || _payloadAction == PayloadGripperGrab) && !_hasGripper) {
        _requestReady = false;
        _validationMessage = tr("This vehicle does not report gripper support.");
    } else {
        _requestReady = validation.allowed();
        if (_requestReady) {
            _validationMessage = tr("Ready to upload the Dispatch mission.");
        }
    }

    emit stateChanged();
}

void DispatchController::_setCoordinateText(const QString &latitudeText, const QString &longitudeText)
{
    if (_latitudeText != latitudeText) {
        _latitudeText = latitudeText;
        emit latitudeTextChanged();
    }

    if (_longitudeText != longitudeText) {
        _longitudeText = longitudeText;
        emit longitudeTextChanged();
    }
}

void DispatchController::_clearVehicleSession(int vehicleId)
{
    DispatchSession *session = _sessions.take(vehicleId);
    if (!session) {
        return;
    }

    if (session->vehicle) {
        disconnect(session->sendCompleteConnection);
        disconnect(session->missionErrorConnection);
        disconnect(session->missionIndexConnection);
        disconnect(session->flyingConnection);
        disconnect(session->armedConnection);
    }

    session->deleteLater();
    _refreshSessionState();
}

void DispatchController::_refreshSessionBindings()
{
    _refreshSessionState();
}

bool DispatchController::_executePayloadAction(Vehicle *vehicle, const DispatchWorkflow::PayloadAction &payloadAction)
{
    if (!vehicle || payloadAction.isNone()) {
        return true;
    }

    switch (payloadAction.type) {
    case DispatchWorkflow::PayloadActionType::None:
        return true;
    case DispatchWorkflow::PayloadActionType::GripperRelease:
        vehicle->sendGripperAction(QGCMAVLink::Gripper_release);
        return true;
    case DispatchWorkflow::PayloadActionType::GripperGrab:
        vehicle->sendGripperAction(QGCMAVLink::Gripper_grab);
        return true;
    case DispatchWorkflow::PayloadActionType::RelayOn:
        vehicle->sendRelayAction(payloadAction.relayIndex, 1);
        return true;
    case DispatchWorkflow::PayloadActionType::RelayOff:
        vehicle->sendRelayAction(payloadAction.relayIndex, 0);
        return true;
    case DispatchWorkflow::PayloadActionType::RelayToggle:
        vehicle->sendRelayAction(payloadAction.relayIndex, 2);
        return true;
    case DispatchWorkflow::PayloadActionType::ServoSetPwm:
        vehicle->sendServoAction(payloadAction.servoNumber, payloadAction.servoPwm);
        return true;
    }

    return false;
}

void DispatchController::_showSessionNotice(int vehicleId, const QString &title, const QString &message, const QString &severity) const
{
    const Vehicle *activeVehicle = qobject_cast<Vehicle*>(MultiVehicleManager::instance()->activeVehicle());
    if (activeVehicle && activeVehicle->id() == vehicleId) {
        return;
    }

    qgcApp()->showTransientTopMessage(message, title, kDispatchNoticeDurationMs, severity);
}

bool DispatchController::_vehicleContinueAfterLandEnabled(Vehicle *vehicle) const
{
    if (!vehicle || !vehicle->parameterManager()->parameterExists(ParameterManager::defaultComponentId, QStringLiteral("MIS_OPTIONS"))) {
        return false;
    }

    Fact *misOptionsFact = vehicle->parameterManager()->getParameter(ParameterManager::defaultComponentId, QStringLiteral("MIS_OPTIONS"));
    return misOptionsFact && ((misOptionsFact->rawValue().toInt() & kContinueAfterLandBit) != 0);
}

void DispatchController::_setSessionText(DispatchSession *session, const QString &title, const QString &message)
{
    if (!session) {
        return;
    }

    session->title = title;
    session->message = message;
    DispatchSession *currentSession = _currentSession();
    if (!currentSession || currentSession != session) {
        return;
    }

    _sessionTitle = title;
    _sessionMessage = message;
    emit sessionChanged();
}

void DispatchController::_startUploadedMission(DispatchSession *session)
{
    if (!session || !session->vehicle) {
        return;
    }

    session->stage = DispatchSession::Stage::MissionActive;
    _setSessionText(session, tr("Dispatch"), tr("Dispatch mission is active on the vehicle."));
    session->vehicle->startMission();
    emit sessionChanged();
}

void DispatchController::_enterAwaitPayloadConfirmation(DispatchSession *session)
{
    if (!session || !session->vehicle) {
        return;
    }

    session->stage = DispatchSession::Stage::AwaitPayloadConfirmation;
    _setSessionText(session, tr("Dispatch"), tr("Vehicle has reached the delivery point and is waiting for payload confirmation."));
    _showSessionNotice(session->vehicle->id(), tr("Dispatch"), tr("Vehicle %1 is waiting for payload confirmation.").arg(session->vehicle->id()), QStringLiteral("warning"));
    emit sessionChanged();
}

void DispatchController::_completeSession(DispatchSession *session, const QString &message)
{
    if (!session || !session->vehicle) {
        return;
    }

    _showSessionNotice(session->vehicle->id(), tr("Dispatch"), tr("Vehicle %1: %2").arg(session->vehicle->id()).arg(message), QStringLiteral("success"));
    const int vehicleId = session->vehicle->id();
    _clearVehicleSession(vehicleId);
}

void DispatchController::_failSession(DispatchSession *session, const QString &message)
{
    if (!session || !session->vehicle) {
        return;
    }

    _showSessionNotice(session->vehicle->id(), tr("Dispatch"), tr("Vehicle %1: %2").arg(session->vehicle->id()).arg(message), QStringLiteral("error"));
    const int vehicleId = session->vehicle->id();
    _clearVehicleSession(vehicleId);
}

void DispatchController::_abortSession(DispatchSession *session)
{
    if (!session || !session->vehicle) {
        return;
    }

    if (session->stage == DispatchSession::Stage::AwaitPayloadConfirmation ||
        session->stage == DispatchSession::Stage::MissionActive) {
        if (session->vehicle->flying()) {
            session->vehicle->guidedModeRTL(session->preferSmartRTL && session->supportsSmartRTL);
        }
    }

    _showSessionNotice(session->vehicle->id(), tr("Dispatch"), tr("Vehicle %1 Dispatch aborted.").arg(session->vehicle->id()), QStringLiteral("warning"));
    const int vehicleId = session->vehicle->id();
    _clearVehicleSession(vehicleId);
}

bool DispatchController::_uploadMission(DispatchSession *session, const DispatchWorkflow::GeneratedMission &mission, bool manualReturnMission)
{
    if (!session || !session->vehicle || !mission.valid) {
        return false;
    }

    QList<MissionItem*> missionItems;
    missionItems.reserve(mission.items.count());
    for (int index = 0; index < mission.items.count(); ++index) {
        const DispatchWorkflow::MissionItemSpec &item = mission.items[index];
        missionItems.append(new MissionItem(index,
                                            item.command,
                                            item.frame,
                                            item.param1,
                                            item.param2,
                                            item.param3,
                                            item.param4,
                                            item.param5,
                                            item.param6,
                                            item.param7,
                                            item.autoContinue,
                                            index == 0));
    }

    session->manualReturnUpload = manualReturnMission;
    session->vehicle->missionManager()->writeMissionItems(missionItems);
    return true;
}

void DispatchController::_refreshSessionState()
{
    DispatchSession *session = _currentSession();
    if (!session) {
        _sessionTitle.clear();
        _sessionMessage.clear();
    } else {
        _sessionTitle = session->title;
        _sessionMessage = session->message;
    }
    emit sessionChanged();
}
