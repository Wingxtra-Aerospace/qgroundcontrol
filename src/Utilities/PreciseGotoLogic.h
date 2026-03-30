#pragma once

#include <limits>

#include <QtPositioning/QGeoCoordinate>

namespace PreciseGoto
{

enum class GuardFailure {
    None,
    InvalidVehiclePosition,
    InvalidTargetCoordinate,
    MissingHomeAltitude,
    TargetTooFar,
};

struct GuardResult
{
    GuardFailure failure = GuardFailure::None;
    double distanceMeters = std::numeric_limits<double>::quiet_NaN();

    [[nodiscard]] bool allowed() const
    {
        return failure == GuardFailure::None;
    }
};

enum class TransitMode {
    DirectToLocation,
    ClimbBeforeTransit,
};

struct TransitPlan
{
    bool valid = false;
    TransitMode mode = TransitMode::DirectToLocation;
    double altitudeChangeMeters = 0.0;
};

[[nodiscard]] GuardResult validateVehicleRequest(const QGeoCoordinate &vehicleCoordinate,
                                                 const QGeoCoordinate &targetCoordinate,
                                                 const QGeoCoordinate &homePosition,
                                                 double maxDistanceMeters);

[[nodiscard]] TransitPlan buildTransitPlan(double currentAltitudeRelativeMeters,
                                           double targetAltitudeRelativeMeters,
                                           double altitudeToleranceMeters);

[[nodiscard]] double repositionTargetAmsl(const QGeoCoordinate &homePosition, double targetAltitudeRelativeMeters);

[[nodiscard]] QGeoCoordinate fallbackMissionCoordinate(const QGeoCoordinate &targetCoordinate, double targetAltitudeRelativeMeters);

} // namespace PreciseGoto
