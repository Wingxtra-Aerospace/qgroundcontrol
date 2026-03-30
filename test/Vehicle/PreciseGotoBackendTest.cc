#include "PreciseGotoBackendTest.h"

#include "PreciseGotoLogic.h"

#include <QtPositioning/QGeoCoordinate>
#include <QtTest/QTest>

void PreciseGotoBackendTest::init()
{
    UnitTest::init();
}

void PreciseGotoBackendTest::cleanup()
{
    UnitTest::cleanup();
}

void PreciseGotoBackendTest::_testMissingHomeAltitudeGuard()
{
    const PreciseGoto::GuardResult result = PreciseGoto::validateVehicleRequest(QGeoCoordinate(6.0, -1.0, 320.0),
                                                                                QGeoCoordinate(6.1, -1.1),
                                                                                QGeoCoordinate(6.0, -1.0),
                                                                                5000.0);

    QCOMPARE(result.failure, PreciseGoto::GuardFailure::MissingHomeAltitude);
}

void PreciseGotoBackendTest::_testMaxDistanceGuard()
{
    const PreciseGoto::GuardResult result = PreciseGoto::validateVehicleRequest(QGeoCoordinate(6.0, -1.0, 320.0),
                                                                                QGeoCoordinate(6.5, -1.5),
                                                                                QGeoCoordinate(6.0, -1.0, 300.0),
                                                                                100.0);

    QCOMPARE(result.failure, PreciseGoto::GuardFailure::TargetTooFar);
    QVERIFY(result.distanceMeters > 100.0);
}

void PreciseGotoBackendTest::_testTransitPlanRequiresClimbFirst()
{
    const PreciseGoto::TransitPlan plan = PreciseGoto::buildTransitPlan(5.0, 80.0, 1.0);

    QVERIFY(plan.valid);
    QCOMPARE(plan.mode, PreciseGoto::TransitMode::ClimbBeforeTransit);
    QCOMPARE(plan.altitudeChangeMeters, 75.0);
}

void PreciseGotoBackendTest::_testTransitPlanAllowsDirectTransitAtOrAboveTarget()
{
    const PreciseGoto::TransitPlan atTargetPlan = PreciseGoto::buildTransitPlan(79.4, 80.0, 1.0);
    QVERIFY(atTargetPlan.valid);
    QCOMPARE(atTargetPlan.mode, PreciseGoto::TransitMode::DirectToLocation);
    QCOMPARE(atTargetPlan.altitudeChangeMeters, 0.0);

    const PreciseGoto::TransitPlan aboveTargetPlan = PreciseGoto::buildTransitPlan(95.0, 80.0, 1.0);
    QVERIFY(aboveTargetPlan.valid);
    QCOMPARE(aboveTargetPlan.mode, PreciseGoto::TransitMode::DirectToLocation);
    QCOMPARE(aboveTargetPlan.altitudeChangeMeters, 0.0);
}

void PreciseGotoBackendTest::_testRepositionUsesHomeAmslPlusRelativeAltitude()
{
    QVERIFY(qFuzzyCompare(PreciseGoto::repositionTargetAmsl(QGeoCoordinate(6.0, -1.0, 612.4), 45.0), 657.4));
}

void PreciseGotoBackendTest::_testFallbackMissionCoordinateUsesRelativeAltitude()
{
    const QGeoCoordinate fallbackCoordinate = PreciseGoto::fallbackMissionCoordinate(QGeoCoordinate(6.5650672, -0.7755811), 55.0);

    QVERIFY(fallbackCoordinate.isValid());
    QCOMPARE(fallbackCoordinate.latitude(), 6.5650672);
    QCOMPARE(fallbackCoordinate.longitude(), -0.7755811);
    QCOMPARE(fallbackCoordinate.altitude(), 55.0);
}
