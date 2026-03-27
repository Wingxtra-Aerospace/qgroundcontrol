#pragma once

#include <QtCore/QHash>
#include <QtCore/QObject>
#include <QtPositioning/QGeoCoordinate>

#include "DispatchMissionLogic.h"

class Vehicle;
class DispatchSession;

class DispatchController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QObject* activeVehicle READ activeVehicle WRITE setActiveVehicle NOTIFY activeVehicleChanged)
    Q_PROPERTY(bool hasActiveVehicle READ hasActiveVehicle WRITE setHasActiveVehicle NOTIFY contextChanged)
    Q_PROPERTY(bool actionAvailable READ actionAvailable WRITE setActionAvailable NOTIFY contextChanged)
    Q_PROPERTY(bool missionAvailable READ missionAvailable WRITE setMissionAvailable NOTIFY contextChanged)
    Q_PROPERTY(QGeoCoordinate vehicleCoordinate READ vehicleCoordinate WRITE setVehicleCoordinate NOTIFY contextChanged)
    Q_PROPERTY(QGeoCoordinate homePosition READ homePosition WRITE setHomePosition NOTIFY contextChanged)
    Q_PROPERTY(double currentAltitudeMeters READ currentAltitudeMeters WRITE setCurrentAltitudeMeters NOTIFY contextChanged)
    Q_PROPERTY(double minAltitudeAppUnits READ minAltitudeAppUnits WRITE setMinAltitudeAppUnits NOTIFY contextChanged)
    Q_PROPERTY(double maxAltitudeAppUnits READ maxAltitudeAppUnits WRITE setMaxAltitudeAppUnits NOTIFY contextChanged)
    Q_PROPERTY(double maxDistanceMeters READ maxDistanceMeters WRITE setMaxDistanceMeters NOTIFY contextChanged)
    Q_PROPERTY(bool vehicleFlying READ vehicleFlying WRITE setVehicleFlying NOTIFY contextChanged)
    Q_PROPERTY(bool supportsSmartRTL READ supportsSmartRTL WRITE setSupportsSmartRTL NOTIFY contextChanged)
    Q_PROPERTY(bool hasGripper READ hasGripper WRITE setHasGripper NOTIFY contextChanged)

    Q_PROPERTY(QString pasteCoordinateText READ pasteCoordinateText WRITE setPasteCoordinateText NOTIFY pasteCoordinateTextChanged)
    Q_PROPERTY(QString latitudeText READ latitudeText WRITE setLatitudeText NOTIFY latitudeTextChanged)
    Q_PROPERTY(QString longitudeText READ longitudeText WRITE setLongitudeText NOTIFY longitudeTextChanged)
    Q_PROPERTY(QString transitAltitudeText READ transitAltitudeText WRITE setTransitAltitudeText NOTIFY transitAltitudeTextChanged)
    Q_PROPERTY(QString deliveryAltitudeText READ deliveryAltitudeText WRITE setDeliveryAltitudeText NOTIFY deliveryAltitudeTextChanged)
    Q_PROPERTY(int payloadAction READ payloadAction WRITE setPayloadAction NOTIFY payloadActionChanged)
    Q_PROPERTY(QString relayIndexText READ relayIndexText WRITE setRelayIndexText NOTIFY relayIndexTextChanged)
    Q_PROPERTY(QString servoNumberText READ servoNumberText WRITE setServoNumberText NOTIFY servoNumberTextChanged)
    Q_PROPERTY(QString servoPwmText READ servoPwmText WRITE setServoPwmText NOTIFY servoPwmTextChanged)
    Q_PROPERTY(bool automaticExecution READ automaticExecution WRITE setAutomaticExecution NOTIFY automaticExecutionChanged)
    Q_PROPERTY(bool returnAfterDelivery READ returnAfterDelivery WRITE setReturnAfterDelivery NOTIFY returnAfterDeliveryChanged)
    Q_PROPERTY(bool preferSmartRTL READ preferSmartRTL WRITE setPreferSmartRTL NOTIFY preferSmartRTLChanged)
    Q_PROPERTY(bool replaceMissionConfirmed READ replaceMissionConfirmed WRITE setReplaceMissionConfirmed NOTIFY replaceMissionConfirmedChanged)
    Q_PROPERTY(bool coordinateValid READ coordinateValid NOTIFY stateChanged)
    Q_PROPERTY(bool requestReady READ requestReady NOTIFY stateChanged)
    Q_PROPERTY(QGeoCoordinate targetCoordinate READ targetCoordinate NOTIFY stateChanged)
    Q_PROPERTY(double distanceMeters READ distanceMeters NOTIFY stateChanged)
    Q_PROPERTY(QString formattedDistance READ formattedDistance NOTIFY stateChanged)
    Q_PROPERTY(QString currentAltitudeDisplay READ currentAltitudeDisplay NOTIFY stateChanged)
    Q_PROPERTY(QString validationMessage READ validationMessage NOTIFY stateChanged)
    Q_PROPERTY(bool continueAfterLandEnabled READ continueAfterLandEnabled NOTIFY stateChanged)
    Q_PROPERTY(bool landedAutomaticAvailable READ landedAutomaticAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool sessionActive READ sessionActive NOTIFY sessionChanged)
    Q_PROPERTY(QString sessionTitle READ sessionTitle NOTIFY sessionChanged)
    Q_PROPERTY(QString sessionMessage READ sessionMessage NOTIFY sessionChanged)
    Q_PROPERTY(bool awaitingPayloadConfirmation READ awaitingPayloadConfirmation NOTIFY sessionChanged)
    Q_PROPERTY(bool awaitingManualReturn READ awaitingManualReturn NOTIFY sessionChanged)
    Q_PROPERTY(bool canAbortSession READ canAbortSession NOTIFY sessionChanged)

public:
    enum PayloadAction {
        PayloadNone = 0,
        PayloadGripperRelease,
        PayloadGripperGrab,
        PayloadRelayOn,
        PayloadRelayOff,
        PayloadRelayToggle,
        PayloadServoSetPwm,
    };
    Q_ENUM(PayloadAction)

    explicit DispatchController(QObject *parent = nullptr);
    ~DispatchController() override;

    QObject* activeVehicle() const;
    void setActiveVehicle(QObject *activeVehicle);
    bool hasActiveVehicle() const;
    void setHasActiveVehicle(bool hasActiveVehicle);
    bool actionAvailable() const;
    void setActionAvailable(bool actionAvailable);
    bool missionAvailable() const;
    void setMissionAvailable(bool missionAvailable);
    QGeoCoordinate vehicleCoordinate() const;
    void setVehicleCoordinate(const QGeoCoordinate &vehicleCoordinate);
    QGeoCoordinate homePosition() const;
    void setHomePosition(const QGeoCoordinate &homePosition);
    double currentAltitudeMeters() const;
    void setCurrentAltitudeMeters(double currentAltitudeMeters);
    double minAltitudeAppUnits() const;
    void setMinAltitudeAppUnits(double minAltitudeAppUnits);
    double maxAltitudeAppUnits() const;
    void setMaxAltitudeAppUnits(double maxAltitudeAppUnits);
    double maxDistanceMeters() const;
    void setMaxDistanceMeters(double maxDistanceMeters);
    bool vehicleFlying() const;
    void setVehicleFlying(bool vehicleFlying);
    bool supportsSmartRTL() const;
    void setSupportsSmartRTL(bool supportsSmartRTL);
    bool hasGripper() const;
    void setHasGripper(bool hasGripper);

    QString pasteCoordinateText() const;
    void setPasteCoordinateText(const QString &pasteCoordinateText);
    QString latitudeText() const;
    void setLatitudeText(const QString &latitudeText);
    QString longitudeText() const;
    void setLongitudeText(const QString &longitudeText);
    QString transitAltitudeText() const;
    void setTransitAltitudeText(const QString &transitAltitudeText);
    QString deliveryAltitudeText() const;
    void setDeliveryAltitudeText(const QString &deliveryAltitudeText);
    int payloadAction() const;
    void setPayloadAction(int payloadAction);
    QString relayIndexText() const;
    void setRelayIndexText(const QString &relayIndexText);
    QString servoNumberText() const;
    void setServoNumberText(const QString &servoNumberText);
    QString servoPwmText() const;
    void setServoPwmText(const QString &servoPwmText);
    bool automaticExecution() const;
    void setAutomaticExecution(bool automaticExecution);
    bool returnAfterDelivery() const;
    void setReturnAfterDelivery(bool returnAfterDelivery);
    bool preferSmartRTL() const;
    void setPreferSmartRTL(bool preferSmartRTL);
    bool replaceMissionConfirmed() const;
    void setReplaceMissionConfirmed(bool replaceMissionConfirmed);
    bool coordinateValid() const;
    bool requestReady() const;
    QGeoCoordinate targetCoordinate() const;
    double distanceMeters() const;
    QString formattedDistance() const;
    QString currentAltitudeDisplay() const;
    QString validationMessage() const;
    bool continueAfterLandEnabled() const;
    bool landedAutomaticAvailable() const;
    bool sessionActive() const;
    QString sessionTitle() const;
    QString sessionMessage() const;
    bool awaitingPayloadConfirmation() const;
    bool awaitingManualReturn() const;
    bool canAbortSession() const;

    Q_INVOKABLE void reset(const QGeoCoordinate &initialCoordinate, double defaultTransitAltitudeMeters, double defaultDeliveryAltitudeMeters);
    Q_INVOKABLE void clear();
    Q_INVOKABLE bool beginDispatch();
    Q_INVOKABLE void abortCurrentStage();
    Q_INVOKABLE void confirmPayloadAction();
    Q_INVOKABLE void startManualReturn();
    Q_INVOKABLE void finishManualReturn();

signals:
    void activeVehicleChanged();
    void contextChanged();
    void pasteCoordinateTextChanged();
    void latitudeTextChanged();
    void longitudeTextChanged();
    void transitAltitudeTextChanged();
    void deliveryAltitudeTextChanged();
    void payloadActionChanged();
    void relayIndexTextChanged();
    void servoNumberTextChanged();
    void servoPwmTextChanged();
    void automaticExecutionChanged();
    void returnAfterDeliveryChanged();
    void preferSmartRTLChanged();
    void replaceMissionConfirmedChanged();
    void stateChanged();
    void sessionChanged();

private:
    struct ParsedCoordinate
    {
        bool valid = false;
        double latitude = 0.0;
        double longitude = 0.0;
    };

    [[nodiscard]] Vehicle* _activeVehiclePtr() const;
    [[nodiscard]] DispatchSession* _currentSession() const;
    [[nodiscard]] DispatchWorkflow::Request _requestForMissionBuild() const;
    [[nodiscard]] DispatchWorkflow::PayloadAction _payloadActionForRequest() const;
    [[nodiscard]] static ParsedCoordinate _parseCoordinateText(const QString &text);
    [[nodiscard]] static double _parseNumber(const QString &text);
    [[nodiscard]] QString _formatDistance(double distanceMeters) const;
    [[nodiscard]] QString _validationMessageForFailure(DispatchWorkflow::ValidationFailure failure) const;
    void _recalculate();
    void _setCoordinateText(const QString &latitudeText, const QString &longitudeText);
    void _clearVehicleSession(int vehicleId);
    void _refreshSessionBindings();
    bool _executePayloadAction(Vehicle *vehicle, const DispatchWorkflow::PayloadAction &payloadAction);
    void _showSessionNotice(int vehicleId, const QString &title, const QString &message, const QString &severity) const;
    bool _vehicleContinueAfterLandEnabled(Vehicle *vehicle) const;
    void _setSessionText(DispatchSession *session, const QString &title, const QString &message);
    void _startUploadedMission(DispatchSession *session);
    void _enterAwaitPayloadConfirmation(DispatchSession *session);
    void _completeSession(DispatchSession *session, const QString &message);
    void _failSession(DispatchSession *session, const QString &message);
    void _abortSession(DispatchSession *session);
    bool _uploadMission(DispatchSession *session, const DispatchWorkflow::GeneratedMission &mission, bool manualReturnMission);
    void _refreshSessionState();

    QObject *_activeVehicle = nullptr;
    bool _hasActiveVehicle = false;
    bool _actionAvailable = false;
    bool _missionAvailable = false;
    QGeoCoordinate _vehicleCoordinate;
    QGeoCoordinate _homePosition;
    double _currentAltitudeMeters = std::numeric_limits<double>::quiet_NaN();
    double _minAltitudeAppUnits = 0.0;
    double _maxAltitudeAppUnits = 0.0;
    double _maxDistanceMeters = 0.0;
    bool _vehicleFlying = false;
    bool _supportsSmartRTL = false;
    bool _hasGripper = false;

    QString _pasteCoordinateText;
    QString _latitudeText;
    QString _longitudeText;
    QString _transitAltitudeText;
    QString _deliveryAltitudeText;
    int _payloadAction = PayloadNone;
    QString _relayIndexText;
    QString _servoNumberText;
    QString _servoPwmText;
    bool _automaticExecution = false;
    bool _returnAfterDelivery = true;
    bool _preferSmartRTL = false;
    bool _replaceMissionConfirmed = false;
    bool _coordinateValid = false;
    bool _requestReady = false;
    QGeoCoordinate _targetCoordinate;
    double _distanceMeters = std::numeric_limits<double>::quiet_NaN();
    QString _formattedDistance;
    QString _currentAltitudeDisplay;
    QString _validationMessage;
    bool _continueAfterLandEnabled = false;
    bool _landedAutomaticAvailable = false;
    QString _sessionTitle;
    QString _sessionMessage;

    QHash<int, DispatchSession*> _sessions;
};
