#pragma once

#include "UnitTest.h"

class DispatchControllerTest : public UnitTest
{
    Q_OBJECT

public:
    DispatchControllerTest() = default;

private slots:
    void init() override;
    void cleanup() override;

    void _testValidDecimalPaste();
    void _testMissionReplacementRequiresConfirmation();
    void _testAutomaticLandedDeliveryRequiresContinueAfterLand();
    void _testRelayValidation();
};
