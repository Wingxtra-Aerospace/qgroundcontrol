#pragma once

#include "UnitTest.h"

class PreciseGotoControllerTest : public UnitTest
{
    Q_OBJECT

public:
    PreciseGotoControllerTest() = default;

private slots:
    void init() override;
    void cleanup() override;

    void _testValidDecimalPaste();
    void _testMalformedPaste();
    void _testLatitudeLongitudeBounds();
    void _testRequiredAltitude();
    void _testAltitudeRange();
    void _testMaxDistanceViolation();
    void _testMissingHomeAltitude();
    void _testMissingCurrentAltitude();
    void _testManualEditsOverridePaste();
};
