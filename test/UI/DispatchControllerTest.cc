#include "DispatchControllerTest.h"

#include "DispatchController.h"

#include <QtPositioning/QGeoCoordinate>
#include <QtTest/QTest>

void DispatchControllerTest::init()
{
    UnitTest::init();
}

void DispatchControllerTest::cleanup()
{
    UnitTest::cleanup();
}

namespace
{

void setupReadyController(DispatchController &controller)
{
    controller.setHasActiveVehicle(true);
    controller.setActionAvailable(true);
    controller.setMissionAvailable(false);
    controller.setVehicleCoordinate(QGeoCoordinate(5.6000000, -0.8000000, 320.0));
    controller.setHomePosition(QGeoCoordinate(5.6000000, -0.8000000, 300.0));
    controller.setCurrentAltitudeMeters(20.0);
    controller.setMinAltitudeAppUnits(10.0);
    controller.setMaxAltitudeAppUnits(120.0);
    controller.setMaxDistanceMeters(20000.0);
    controller.setVehicleFlying(false);
    controller.setSupportsSmartRTL(true);
    controller.setHasGripper(true);
    controller.reset(QGeoCoordinate(5.6001000, -0.7999000), 40.0, 30.0);
}

}

void DispatchControllerTest::_testValidDecimalPaste()
{
    DispatchController controller;
    setupReadyController(controller);

    controller.setPasteCoordinateText(QStringLiteral("6.565067205442227, -0.7755810558865047"));

    QVERIFY(controller.coordinateValid());
    QVERIFY(controller.requestReady());
    QCOMPARE(controller.latitudeText(), QStringLiteral("6.5650672"));
    QCOMPARE(controller.longitudeText(), QStringLiteral("-0.7755811"));
    QCOMPARE(controller.targetCoordinate().latitude(), 6.5650672);
    QCOMPARE(controller.targetCoordinate().longitude(), -0.7755811);
}

void DispatchControllerTest::_testMissionReplacementRequiresConfirmation()
{
    DispatchController controller;
    setupReadyController(controller);

    controller.setMissionAvailable(true);

    QVERIFY(!controller.requestReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("Replace"), Qt::CaseInsensitive));

    controller.setReplaceMissionConfirmed(true);

    QVERIFY(controller.requestReady());
}

void DispatchControllerTest::_testAutomaticLandedDeliveryRequiresContinueAfterLand()
{
    DispatchController controller;
    setupReadyController(controller);

    controller.setDeliveryAltitudeText(QStringLiteral("0"));
    controller.setAutomaticExecution(true);

    QVERIFY(!controller.requestReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("continue-after-land"), Qt::CaseInsensitive));
}

void DispatchControllerTest::_testRelayValidation()
{
    DispatchController controller;
    setupReadyController(controller);

    controller.setPayloadAction(DispatchController::PayloadRelayOn);
    controller.setRelayIndexText(QString());

    QVERIFY(!controller.requestReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("relay"), Qt::CaseInsensitive));

    controller.setRelayIndexText(QStringLiteral("2"));
    QVERIFY(controller.requestReady());
}
