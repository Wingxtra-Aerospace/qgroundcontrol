#pragma once

#include "UnitTest.h"

class PreFlightMotorSpoolControllerTest : public UnitTest
{
    Q_OBJECT

public:
    PreFlightMotorSpoolControllerTest() = default;

private slots:
    void init() override;
    void cleanup() override;

    void _testSpinPowerClampsAndPersists();
    void _testStartWithoutVehicleFailsCleanly();
};
