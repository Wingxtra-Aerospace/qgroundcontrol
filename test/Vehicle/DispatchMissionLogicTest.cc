#include "DispatchMissionLogicTest.h"

#include "DispatchMissionLogic.h"

#include <QtPositioning/QGeoCoordinate>
#include <QtTest/QTest>

void DispatchMissionLogicTest::init()
{
    UnitTest::init();
}

void DispatchMissionLogicTest::cleanup()
{
    UnitTest::cleanup();
}

namespace
{

DispatchWorkflow::Request baseRequest()
{
    DispatchWorkflow::Request request;
    request.vehicleCoordinate = QGeoCoordinate(5.6000000, -0.8000000, 320.0);
    request.homePosition = QGeoCoordinate(5.6000000, -0.8000000, 300.0);
    request.targetCoordinate = QGeoCoordinate(5.6005000, -0.7994000, 0.0);
    request.currentAltitudeRelativeMeters = 0.0;
    request.transitAltitudeRelativeMeters = 40.0;
    request.deliveryAltitudeRelativeMeters = 15.0;
    request.maxDistanceMeters = 5000.0;
    request.minAltitudeAppUnits = 5.0;
    request.maxAltitudeAppUnits = 120.0;
    request.includeTakeoffItem = true;
    request.continueAfterLandEnabled = false;
    request.returnAfterDelivery = true;
    request.executionMode = DispatchWorkflow::ExecutionMode::Automatic;
    request.payloadAction.type = DispatchWorkflow::PayloadActionType::RelayOn;
    request.payloadAction.relayIndex = 1;
    return request;
}

}

void DispatchMissionLogicTest::_testHoverAutomaticMissionBuild()
{
    const DispatchWorkflow::GeneratedMission mission = DispatchWorkflow::buildMission(baseRequest());

    QVERIFY(mission.valid);
    QVERIFY(!mission.landedDelivery);
    QVERIFY(mission.automaticPayload);
    QCOMPARE(mission.items.first().command, MAV_CMD_NAV_TAKEOFF);
    QCOMPARE(mission.items.at(1).command, MAV_CMD_NAV_WAYPOINT);
    QCOMPARE(mission.items.at(2).command, MAV_CMD_NAV_WAYPOINT);
    QCOMPARE(mission.items.at(3).command, MAV_CMD_CONDITION_DELAY);
    QCOMPARE(mission.items.at(4).command, MAV_CMD_DO_SET_RELAY);
    QCOMPARE(mission.items.last().command, MAV_CMD_NAV_RETURN_TO_LAUNCH);
    QCOMPARE(mission.payloadSequence, 4);
    QCOMPARE(mission.completionSequence, mission.items.count() - 1);
}

void DispatchMissionLogicTest::_testHoverConfirmMissionBuild()
{
    DispatchWorkflow::Request request = baseRequest();
    request.executionMode = DispatchWorkflow::ExecutionMode::ConfirmAtDestination;
    request.returnAfterDelivery = false;

    const DispatchWorkflow::GeneratedMission mission = DispatchWorkflow::buildMission(request);

    QVERIFY(mission.valid);
    QVERIFY(!mission.landedDelivery);
    QVERIFY(mission.confirmationHoldSequence >= 0);
    QVERIFY(mission.payloadSequence > mission.confirmationHoldSequence);
    QCOMPARE(mission.items.at(mission.confirmationHoldSequence).command, MAV_CMD_NAV_LOITER_UNLIM);
    QCOMPARE(mission.items.at(mission.payloadSequence).command, MAV_CMD_DO_SET_RELAY);
    QCOMPARE(mission.items.last().command, MAV_CMD_NAV_LOITER_UNLIM);
}

void DispatchMissionLogicTest::_testLandedAutomaticMissionBuild()
{
    DispatchWorkflow::Request request = baseRequest();
    request.deliveryAltitudeRelativeMeters = 0.0;
    request.continueAfterLandEnabled = true;
    request.executionMode = DispatchWorkflow::ExecutionMode::Automatic;
    request.returnAfterDelivery = true;

    const DispatchWorkflow::GeneratedMission mission = DispatchWorkflow::buildMission(request);

    QVERIFY(mission.valid);
    QVERIFY(mission.landedDelivery);
    QVERIFY(mission.onboardPayloadAfterLand);
    QVERIFY(mission.requiresManualReturn);
    QCOMPARE(mission.items.at(mission.landSequence).command, MAV_CMD_NAV_LAND);
    QCOMPARE(mission.items.at(mission.payloadSequence).command, MAV_CMD_DO_SET_RELAY);
}

void DispatchMissionLogicTest::_testManualReturnMissionBuild()
{
    DispatchWorkflow::Request request = baseRequest();
    request.vehicleCoordinate = QGeoCoordinate(5.6010000, -0.7990000, 0.0);

    const DispatchWorkflow::GeneratedMission mission = DispatchWorkflow::buildManualReturnMission(request);

    QVERIFY(mission.valid);
    QCOMPARE(mission.items.count(), 2);
    QCOMPARE(mission.items.first().command, MAV_CMD_NAV_TAKEOFF);
    QCOMPARE(mission.items.last().command, MAV_CMD_NAV_RETURN_TO_LAUNCH);
}
