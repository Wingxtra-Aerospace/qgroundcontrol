#pragma once

#include "UnitTest.h"

class DispatchMissionLogicTest : public UnitTest
{
    Q_OBJECT

public:
    DispatchMissionLogicTest() = default;

private slots:
    void init() override;
    void cleanup() override;

    void _testHoverAutomaticMissionBuild();
    void _testHoverConfirmMissionBuild();
    void _testLandedAutomaticMissionBuild();
    void _testManualReturnMissionBuild();
};
