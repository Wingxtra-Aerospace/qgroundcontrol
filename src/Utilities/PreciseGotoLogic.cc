#include "PreciseGotoLogic.h"

#include <QtCore/QtGlobal>

namespace PreciseGoto
{

GuardResult validateVehicleRequest(const QGeoCoordinate &vehicleCoordinate,
                                   const QGeoCoordinate &targetCoordinate,
                                   const QGeoCoordinate &homePosition,
                                   double maxDistanceMeters)
{
    GuardResult result;

    if (!vehicleCoordinate.isValid()) {
        result.failure = GuardFailure::InvalidVehiclePosition;
        return result;
    }

    if (!targetCoordinate.isValid()) {
        result.failure = GuardFailure::InvalidTargetCoordinate;
        return result;
    }

    if (!homePosition.isValid() || qIsNaN(homePosition.altitude())) {
        result.failure = GuardFailure::MissingHomeAltitude;
        return result;
    }

    result.distanceMeters = vehicleCoordinate.distanceTo(targetCoordinate);
    if (!qIsNaN(maxDistanceMeters) && maxDistanceMeters > 0.0 && result.distanceMeters > maxDistanceMeters) {
        result.failure = GuardFailure::TargetTooFar;
    }

    return result;
}

DispatchPlan buildDispatchPlan(double currentAltitudeRelativeMeters,
                               double targetAltitudeRelativeMeters,
                               double altitudeToleranceMeters)
{
    DispatchPlan plan;

    if (qIsNaN(currentAltitudeRelativeMeters) || qIsNaN(targetAltitudeRelativeMeters) || qIsNaN(altitudeToleranceMeters) || altitudeToleranceMeters < 0.0) {
        return plan;
    }

    plan.valid = true;
    if (currentAltitudeRelativeMeters + altitudeToleranceMeters < targetAltitudeRelativeMeters) {
        plan.mode = DispatchMode::ClimbBeforeTransit;
        plan.altitudeChangeMeters = targetAltitudeRelativeMeters - currentAltitudeRelativeMeters;
    }

    return plan;
}

double repositionTargetAmsl(const QGeoCoordinate &homePosition, double targetAltitudeRelativeMeters)
{
    return homePosition.altitude() + targetAltitudeRelativeMeters;
}

QGeoCoordinate fallbackMissionCoordinate(const QGeoCoordinate &targetCoordinate, double targetAltitudeRelativeMeters)
{
    QGeoCoordinate coordinateWithAltitude = targetCoordinate;
    coordinateWithAltitude.setAltitude(targetAltitudeRelativeMeters);
    return coordinateWithAltitude;
}

} // namespace PreciseGoto
