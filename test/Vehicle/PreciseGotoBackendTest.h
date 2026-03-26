#pragma once

#include "UnitTest.h"

class PreciseGotoBackendTest : public UnitTest
{
    Q_OBJECT

public:
    PreciseGotoBackendTest() = default;

private slots:
    void init() override;
    void cleanup() override;

    void _testMissingHomeAltitudeGuard();
    void _testMaxDistanceGuard();
    void _testDispatchPlanRequiresClimbFirst();
    void _testDispatchPlanAllowsDirectTransitAtOrAboveTarget();
    void _testRepositionUsesHomeAmslPlusRelativeAltitude();
    void _testFallbackMissionCoordinateUsesRelativeAltitude();
};
