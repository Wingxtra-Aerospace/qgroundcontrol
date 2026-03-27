#pragma once

#include <limits>

#include <QtCore/QList>
#include <QtCore/QString>
#include <QtPositioning/QGeoCoordinate>

#include "QGCMAVLink.h"

namespace DispatchWorkflow
{

enum class PayloadActionType {
    None = 0,
    GripperRelease,
    GripperGrab,
    RelayOn,
    RelayOff,
    RelayToggle,
    ServoSetPwm,
};

enum class ExecutionMode {
    ConfirmAtDestination = 0,
    Automatic,
};

struct PayloadAction
{
    PayloadActionType type = PayloadActionType::None;
    int relayIndex = -1;
    int servoNumber = -1;
    int servoPwm = -1;

    [[nodiscard]] bool isNone() const { return type == PayloadActionType::None; }
};

struct MissionItemSpec
{
    MAV_CMD command = MAV_CMD_NAV_WAYPOINT;
    MAV_FRAME frame = MAV_FRAME_GLOBAL_RELATIVE_ALT;
    double param1 = 0.0;
    double param2 = 0.0;
    double param3 = 0.0;
    double param4 = 0.0;
    double param5 = 0.0;
    double param6 = 0.0;
    double param7 = 0.0;
    bool autoContinue = true;
};

struct Request
{
    QGeoCoordinate vehicleCoordinate;
    QGeoCoordinate homePosition;
    QGeoCoordinate targetCoordinate;
    double currentAltitudeRelativeMeters = std::numeric_limits<double>::quiet_NaN();
    double transitAltitudeRelativeMeters = std::numeric_limits<double>::quiet_NaN();
    double deliveryAltitudeRelativeMeters = std::numeric_limits<double>::quiet_NaN();
    double maxDistanceMeters = std::numeric_limits<double>::quiet_NaN();
    double minAltitudeAppUnits = 0.0;
    double maxAltitudeAppUnits = 0.0;
    bool includeTakeoffItem = false;
    bool continueAfterLandEnabled = false;
    bool returnAfterDelivery = false;
    ExecutionMode executionMode = ExecutionMode::ConfirmAtDestination;
    PayloadAction payloadAction;
};

enum class ValidationFailure {
    None,
    NoActiveVehicle,
    ActionUnavailable,
    InvalidVehicleCoordinate,
    InvalidTargetCoordinate,
    MissingHomeAltitude,
    MissingCurrentAltitude,
    InvalidTransitAltitude,
    InvalidDeliveryAltitude,
    TargetTooFar,
    RelayIndexRequired,
    ServoNumberRequired,
    ServoPwmRequired,
    AutomaticLandedActionUnavailable,
    MissionReplacementRequiresConfirmation,
};

struct ValidationResult
{
    ValidationFailure failure = ValidationFailure::None;
    double distanceMeters = std::numeric_limits<double>::quiet_NaN();

    [[nodiscard]] bool allowed() const { return failure == ValidationFailure::None; }
};

struct GeneratedMission
{
    bool valid = false;
    QString errorMessage;
    QList<MissionItemSpec> items;

    int confirmationHoldSequence = -1;
    int payloadSequence = -1;
    int landSequence = -1;
    int completionSequence = -1;

    bool landedDelivery = false;
    bool automaticPayload = false;
    bool requiresManualReturn = false;
    bool onboardPayloadAfterLand = false;
};

[[nodiscard]] ValidationResult validateRequest(const Request &request,
                                               bool hasActiveVehicle,
                                               bool actionAvailable,
                                               bool missionAvailable,
                                               bool replaceMissionConfirmed);

[[nodiscard]] GeneratedMission buildMission(const Request &request);
[[nodiscard]] GeneratedMission buildManualReturnMission(const Request &request);

} // namespace DispatchWorkflow

