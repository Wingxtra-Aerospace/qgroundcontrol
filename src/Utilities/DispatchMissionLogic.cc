#include "DispatchMissionLogic.h"

#include <QtCore/QtGlobal>

namespace DispatchWorkflow
{

namespace
{

constexpr double kHoverSettleDelaySeconds = 2.0;
constexpr double kAltitudeToleranceMeters = 0.75;
constexpr int kContinueAfterLandBit = 1 << 1;

inline bool isHoverDelivery(const Request &request)
{
    return !qIsNaN(request.deliveryAltitudeRelativeMeters) && request.deliveryAltitudeRelativeMeters > 0.0;
}

inline bool isLandedDelivery(const Request &request)
{
    return !qIsNaN(request.deliveryAltitudeRelativeMeters) && request.deliveryAltitudeRelativeMeters <= 0.0;
}

MissionItemSpec makeNavItem(MAV_CMD command, const QGeoCoordinate &coordinate, bool autoContinue = true)
{
    MissionItemSpec item;
    item.command = command;
    item.frame = MAV_FRAME_GLOBAL_RELATIVE_ALT;
    item.param5 = coordinate.latitude();
    item.param6 = coordinate.longitude();
    item.param7 = coordinate.altitude();
    item.autoContinue = autoContinue;
    return item;
}

MissionItemSpec makeLoiterItem(const QGeoCoordinate &coordinate, bool autoContinue = true)
{
    MissionItemSpec item = makeNavItem(MAV_CMD_NAV_LOITER_UNLIM, coordinate, autoContinue);
    return item;
}

MissionItemSpec makeDelayItem(double seconds)
{
    MissionItemSpec item;
    item.command = MAV_CMD_CONDITION_DELAY;
    item.frame = MAV_FRAME_MISSION;
    item.param1 = seconds;
    item.autoContinue = true;
    return item;
}

MissionItemSpec makeRtlItem()
{
    MissionItemSpec item;
    item.command = MAV_CMD_NAV_RETURN_TO_LAUNCH;
    item.frame = MAV_FRAME_MISSION;
    item.autoContinue = true;
    return item;
}

MissionItemSpec makePayloadItem(const PayloadAction &payloadAction)
{
    MissionItemSpec item;
    item.frame = MAV_FRAME_MISSION;
    item.autoContinue = true;

    switch (payloadAction.type) {
    case PayloadActionType::None:
        break;
    case PayloadActionType::GripperRelease:
        item.command = MAV_CMD_DO_GRIPPER;
        item.param1 = 0.0;
        item.param2 = GRIPPER_ACTION_RELEASE;
        break;
    case PayloadActionType::GripperGrab:
        item.command = MAV_CMD_DO_GRIPPER;
        item.param1 = 0.0;
        item.param2 = GRIPPER_ACTION_GRAB;
        break;
    case PayloadActionType::RelayOn:
        item.command = MAV_CMD_DO_SET_RELAY;
        item.param1 = payloadAction.relayIndex;
        item.param2 = 1.0;
        break;
    case PayloadActionType::RelayOff:
        item.command = MAV_CMD_DO_SET_RELAY;
        item.param1 = payloadAction.relayIndex;
        item.param2 = 0.0;
        break;
    case PayloadActionType::RelayToggle:
        item.command = MAV_CMD_DO_SET_RELAY;
        item.param1 = payloadAction.relayIndex;
        item.param2 = 2.0;
        break;
    case PayloadActionType::ServoSetPwm:
        item.command = MAV_CMD_DO_SET_SERVO;
        item.param1 = payloadAction.servoNumber;
        item.param2 = payloadAction.servoPwm;
        break;
    }

    return item;
}

void appendItem(GeneratedMission &mission, const MissionItemSpec &item)
{
    mission.items.append(item);
}

int lastSequence(const GeneratedMission &mission)
{
    return mission.items.count() - 1;
}

}

ValidationResult validateRequest(const Request &request,
                                 bool hasActiveVehicle,
                                 bool actionAvailable,
                                 bool missionAvailable,
                                 bool replaceMissionConfirmed)
{
    ValidationResult result;

    if (!hasActiveVehicle) {
        result.failure = ValidationFailure::NoActiveVehicle;
        return result;
    }

    if (!actionAvailable) {
        result.failure = ValidationFailure::ActionUnavailable;
        return result;
    }

    if (!request.vehicleCoordinate.isValid()) {
        result.failure = ValidationFailure::InvalidVehicleCoordinate;
        return result;
    }

    if (!request.targetCoordinate.isValid()) {
        result.failure = ValidationFailure::InvalidTargetCoordinate;
        return result;
    }

    if (!request.homePosition.isValid() || qIsNaN(request.homePosition.altitude())) {
        result.failure = ValidationFailure::MissingHomeAltitude;
        return result;
    }

    if (qIsNaN(request.currentAltitudeRelativeMeters)) {
        result.failure = ValidationFailure::MissingCurrentAltitude;
        return result;
    }

    if (qIsNaN(request.transitAltitudeRelativeMeters) ||
        request.transitAltitudeRelativeMeters < request.minAltitudeAppUnits ||
        request.transitAltitudeRelativeMeters > request.maxAltitudeAppUnits) {
        result.failure = ValidationFailure::InvalidTransitAltitude;
        return result;
    }

    if (qIsNaN(request.deliveryAltitudeRelativeMeters) ||
        request.deliveryAltitudeRelativeMeters < 0.0 ||
        (request.deliveryAltitudeRelativeMeters > 0.0 &&
         (request.deliveryAltitudeRelativeMeters < request.minAltitudeAppUnits ||
          request.deliveryAltitudeRelativeMeters > request.maxAltitudeAppUnits))) {
        result.failure = ValidationFailure::InvalidDeliveryAltitude;
        return result;
    }

    result.distanceMeters = request.vehicleCoordinate.distanceTo(request.targetCoordinate);
    if (!qIsNaN(request.maxDistanceMeters) && request.maxDistanceMeters > 0.0 && result.distanceMeters > request.maxDistanceMeters) {
        result.failure = ValidationFailure::TargetTooFar;
        return result;
    }

    if (request.payloadAction.type == PayloadActionType::RelayOn ||
        request.payloadAction.type == PayloadActionType::RelayOff ||
        request.payloadAction.type == PayloadActionType::RelayToggle) {
        if (request.payloadAction.relayIndex < 0) {
            result.failure = ValidationFailure::RelayIndexRequired;
            return result;
        }
    }

    if (request.payloadAction.type == PayloadActionType::ServoSetPwm) {
        if (request.payloadAction.servoNumber <= 0) {
            result.failure = ValidationFailure::ServoNumberRequired;
            return result;
        }
        if (request.payloadAction.servoPwm <= 0) {
            result.failure = ValidationFailure::ServoPwmRequired;
            return result;
        }
    }

    if (missionAvailable && !replaceMissionConfirmed) {
        result.failure = ValidationFailure::MissionReplacementRequiresConfirmation;
        return result;
    }

    if (isLandedDelivery(request) &&
        request.executionMode == ExecutionMode::Automatic &&
        !request.continueAfterLandEnabled) {
        result.failure = ValidationFailure::AutomaticLandedActionUnavailable;
        return result;
    }

    return result;
}

GeneratedMission buildMission(const Request &request)
{
    GeneratedMission mission;

    const ValidationResult validation = validateRequest(request, true, true, false, true);
    if (!validation.allowed()) {
        mission.errorMessage = QStringLiteral("Dispatch request is invalid.");
        return mission;
    }

    mission.valid = true;
    mission.landedDelivery = isLandedDelivery(request);
    mission.automaticPayload = request.executionMode == ExecutionMode::Automatic;
    mission.requiresManualReturn = mission.landedDelivery && request.returnAfterDelivery;
    mission.onboardPayloadAfterLand = mission.landedDelivery && request.continueAfterLandEnabled && !request.payloadAction.isNone();

    auto targetTransitCoordinate = request.targetCoordinate;
    targetTransitCoordinate.setAltitude(request.transitAltitudeRelativeMeters);

    auto targetDeliveryCoordinate = request.targetCoordinate;
    targetDeliveryCoordinate.setAltitude(isHoverDelivery(request) ? request.deliveryAltitudeRelativeMeters : 0.0);

    if (request.includeTakeoffItem) {
        auto takeoffCoordinate = request.vehicleCoordinate;
        takeoffCoordinate.setAltitude(request.transitAltitudeRelativeMeters);
        appendItem(mission, makeNavItem(MAV_CMD_NAV_TAKEOFF, takeoffCoordinate));
    } else if (request.currentAltitudeRelativeMeters + kAltitudeToleranceMeters < request.transitAltitudeRelativeMeters) {
        auto climbCoordinate = request.vehicleCoordinate;
        climbCoordinate.setAltitude(request.transitAltitudeRelativeMeters);
        appendItem(mission, makeNavItem(MAV_CMD_NAV_WAYPOINT, climbCoordinate));
    }

    appendItem(mission, makeNavItem(MAV_CMD_NAV_WAYPOINT, targetTransitCoordinate));

    if (isHoverDelivery(request)) {
        if (qAbs(request.deliveryAltitudeRelativeMeters - request.transitAltitudeRelativeMeters) > 0.01) {
            appendItem(mission, makeNavItem(MAV_CMD_NAV_WAYPOINT, targetDeliveryCoordinate));
        }

        if (request.executionMode == ExecutionMode::Automatic) {
            if (!request.payloadAction.isNone()) {
                appendItem(mission, makeDelayItem(kHoverSettleDelaySeconds));
                mission.payloadSequence = mission.items.count();
                appendItem(mission, makePayloadItem(request.payloadAction));
            }

            if (request.returnAfterDelivery) {
                appendItem(mission, makeRtlItem());
            } else {
                appendItem(mission, makeLoiterItem(targetDeliveryCoordinate));
            }
        } else {
            mission.confirmationHoldSequence = mission.items.count();
            appendItem(mission, makeLoiterItem(targetDeliveryCoordinate));

            mission.payloadSequence = mission.items.count();
            if (!request.payloadAction.isNone()) {
                appendItem(mission, makePayloadItem(request.payloadAction));
            }

            if (request.returnAfterDelivery) {
                appendItem(mission, makeRtlItem());
            } else {
                appendItem(mission, makeLoiterItem(targetDeliveryCoordinate));
            }
        }
    } else {
        appendItem(mission, makeNavItem(MAV_CMD_NAV_LAND, request.targetCoordinate));
        mission.landSequence = lastSequence(mission);

        if (request.continueAfterLandEnabled && !request.payloadAction.isNone()) {
            mission.payloadSequence = mission.items.count();
            appendItem(mission, makePayloadItem(request.payloadAction));
        }
    }

    mission.completionSequence = lastSequence(mission);
    return mission;
}

GeneratedMission buildManualReturnMission(const Request &request)
{
    GeneratedMission mission;

    if (!request.vehicleCoordinate.isValid() || qIsNaN(request.transitAltitudeRelativeMeters)) {
        mission.errorMessage = QStringLiteral("Return mission request is invalid.");
        return mission;
    }

    mission.valid = true;

    auto takeoffCoordinate = request.vehicleCoordinate;
    takeoffCoordinate.setAltitude(request.transitAltitudeRelativeMeters);
    appendItem(mission, makeNavItem(MAV_CMD_NAV_TAKEOFF, takeoffCoordinate));
    appendItem(mission, makeRtlItem());
    mission.completionSequence = lastSequence(mission);

    return mission;
}

} // namespace DispatchWorkflow
