#include "PreFlightMotorSpoolControllerTest.h"

#include "PreFlightMotorSpoolController.h"

#include <QtCore/QSettings>
#include <QtTest/QTest>

namespace {

constexpr const char *kSpinPowerSettingsKey = "PreFlight/MotorSpoolPowerPercent";
constexpr const char *kLegacyDispatchSpinPowerSettingsKey = "Dispatch/SpinPowerPercent";

}

void PreFlightMotorSpoolControllerTest::init()
{
    UnitTest::init();

    QSettings settings;
    settings.remove(QLatin1String(kSpinPowerSettingsKey));
    settings.remove(QLatin1String(kLegacyDispatchSpinPowerSettingsKey));
}

void PreFlightMotorSpoolControllerTest::cleanup()
{
    QSettings settings;
    settings.remove(QLatin1String(kSpinPowerSettingsKey));
    settings.remove(QLatin1String(kLegacyDispatchSpinPowerSettingsKey));

    UnitTest::cleanup();
}

void PreFlightMotorSpoolControllerTest::_testSpinPowerClampsAndPersists()
{
    PreFlightMotorSpoolController writerController;

    writerController.setSpinPowerPercent(3);
    QCOMPARE(writerController.spinPowerPercent(), 5);

    writerController.setSpinPowerPercent(18);
    QCOMPARE(writerController.spinPowerPercent(), 15);

    writerController.setSpinPowerPercent(12);

    PreFlightMotorSpoolController readerController;
    QCOMPARE(readerController.spinPowerPercent(), 12);
}

void PreFlightMotorSpoolControllerTest::_testStartWithoutVehicleFailsCleanly()
{
    PreFlightMotorSpoolController controller;

    QVERIFY(!controller.available());
    QVERIFY(!controller.running());

    controller.startSequence();

    QVERIFY(!controller.passed());
    QVERIFY(controller.failed());
    QVERIFY(!controller.running());
    QVERIFY(controller.statusText().contains(QStringLiteral("ArduPilot multirotor"), Qt::CaseInsensitive));
}
