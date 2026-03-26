#include "PreciseGotoControllerTest.h"

#include "PreciseGotoController.h"

#include <QtPositioning/QGeoCoordinate>
#include <QtTest/QTest>

void PreciseGotoControllerTest::init()
{
    UnitTest::init();
}

void PreciseGotoControllerTest::cleanup()
{
    UnitTest::cleanup();
}

namespace
{

void setupReadyController(PreciseGotoController &controller)
{
    controller.setHasActiveVehicle(true);
    controller.setActionAvailable(true);
    controller.setVehicleCoordinate(QGeoCoordinate(5.6000000, -0.8000000, 320.0));
    controller.setHomePosition(QGeoCoordinate(5.6000000, -0.8000000, 300.0));
    controller.setCurrentAltitudeMeters(40.0);
    controller.setMinAltitudeAppUnits(10.0);
    controller.setMaxAltitudeAppUnits(120.0);
    controller.setMaxDistanceMeters(20000.0);
    controller.reset(QGeoCoordinate(5.6001000, -0.7999000), 40.0);
}

}

void PreciseGotoControllerTest::_testValidDecimalPaste()
{
    PreciseGotoController controller;
    setupReadyController(controller);

    controller.setPasteCoordinateText(QStringLiteral("6.565067205442227, -0.7755810558865047"));

    QVERIFY(controller.commandReady());
    QCOMPARE(controller.latitudeText(), QStringLiteral("6.5650672"));
    QCOMPARE(controller.longitudeText(), QStringLiteral("-0.7755811"));
    QVERIFY(controller.coordinateValid());
    QCOMPARE(controller.targetCoordinate().latitude(), 6.5650672);
    QCOMPARE(controller.targetCoordinate().longitude(), -0.7755811);
}

void PreciseGotoControllerTest::_testMalformedPaste()
{
    PreciseGotoController controller;
    setupReadyController(controller);

    controller.setPasteCoordinateText(QStringLiteral("invalid-text"));

    QVERIFY(!controller.commandReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("Paste coordinates")));
}

void PreciseGotoControllerTest::_testLatitudeLongitudeBounds()
{
    PreciseGotoController controller;
    setupReadyController(controller);

    controller.setLatitudeText(QStringLiteral("95.0"));
    controller.setLongitudeText(QStringLiteral("-0.5000000"));

    QVERIFY(!controller.commandReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("latitude and longitude")));
}

void PreciseGotoControllerTest::_testRequiredAltitude()
{
    PreciseGotoController controller;
    setupReadyController(controller);

    controller.setAltitudeText(QString());

    QVERIFY(!controller.commandReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("Target altitude")));
}

void PreciseGotoControllerTest::_testAltitudeRange()
{
    PreciseGotoController controller;
    setupReadyController(controller);

    controller.setAltitudeText(QStringLiteral("5.0"));
    QVERIFY(!controller.commandReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("Target altitude")));

    controller.setAltitudeText(QStringLiteral("150.0"));
    QVERIFY(!controller.commandReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("Target altitude")));
}

void PreciseGotoControllerTest::_testMaxDistanceViolation()
{
    PreciseGotoController controller;
    setupReadyController(controller);
    controller.setMaxDistanceMeters(100.0);
    controller.setLatitudeText(QStringLiteral("5.7000000"));
    controller.setLongitudeText(QStringLiteral("-0.7000000"));

    QVERIFY(!controller.commandReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("Target is too far")));
}

void PreciseGotoControllerTest::_testMissingHomeAltitude()
{
    PreciseGotoController controller;
    setupReadyController(controller);
    controller.setHomePosition(QGeoCoordinate(5.6000000, -0.8000000));

    QVERIFY(!controller.commandReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("Home position altitude")));
}

void PreciseGotoControllerTest::_testMissingCurrentAltitude()
{
    PreciseGotoController controller;
    setupReadyController(controller);
    controller.setCurrentAltitudeMeters(qQNaN());

    QVERIFY(!controller.commandReady());
    QVERIFY(controller.validationMessage().contains(QStringLiteral("Current vehicle altitude")));
}

void PreciseGotoControllerTest::_testManualEditsOverridePaste()
{
    PreciseGotoController controller;
    setupReadyController(controller);

    controller.setPasteCoordinateText(QStringLiteral("6.565067205442227, -0.7755810558865047"));
    controller.setLatitudeText(QStringLiteral("6.1111111"));
    controller.setLongitudeText(QStringLiteral("-0.2222222"));

    QVERIFY(controller.commandReady());
    QCOMPARE(controller.targetCoordinate().latitude(), 6.1111111);
    QCOMPARE(controller.targetCoordinate().longitude(), -0.2222222);
}
