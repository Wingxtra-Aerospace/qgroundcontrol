/****************************************************************************
 *
 * (c) 2009-2024 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#include "BatteryIndicatorSettings.h"

#include <QSettings>
#include <QtQml/QQmlEngine>

DECLARE_SETTINGGROUP(BatteryIndicator, "BatteryIndicator")
{
    qmlRegisterUncreatableType<BatteryIndicatorSettings>("QGroundControl.SettingsManager", 1, 0, "BatteryIndicatorSettings", "Reference only");
}

DECLARE_SETTINGSFACT(BatteryIndicatorSettings, valueDisplay)

DECLARE_SETTINGSFACT_NO_FUNC(BatteryIndicatorSettings, threshold1)
{
    if (!_threshold1Fact) {
        _threshold1Fact = _createSettingsFact(threshold1Name);
        connect(_threshold1Fact, &SettingsFact::rawValueChanged, this, &BatteryIndicatorSettings::_threshold1Changed);
    }
    return _threshold1Fact;
}

DECLARE_SETTINGSFACT_NO_FUNC(BatteryIndicatorSettings, threshold2)
{
    if (!_threshold2Fact) {
        _threshold2Fact = _createSettingsFact(threshold2Name);
        connect(_threshold2Fact, &SettingsFact::rawValueChanged, this, &BatteryIndicatorSettings::_threshold2Changed);
    }
    return _threshold2Fact;
}

DECLARE_SETTINGSFACT_NO_FUNC(BatteryIndicatorSettings, cellCountOverride)
{
    if (!_cellCountOverrideFact) {
        _cellCountOverrideFact = _createSettingsFact(cellCountOverrideName);
        connect(_cellCountOverrideFact, &SettingsFact::rawValueChanged, this, &BatteryIndicatorSettings::_cellCountOverrideChanged);
    }
    return _cellCountOverrideFact;
}

DECLARE_SETTINGSFACT_NO_FUNC(BatteryIndicatorSettings, fullCellVoltageOverride)
{
    if (!_fullCellVoltageOverrideFact) {
        _fullCellVoltageOverrideFact = _createSettingsFact(fullCellVoltageOverrideName);
        connect(_fullCellVoltageOverrideFact, &SettingsFact::rawValueChanged, this, &BatteryIndicatorSettings::_fullCellVoltageOverrideChanged);
    }
    return _fullCellVoltageOverrideFact;
}

DECLARE_SETTINGSFACT_NO_FUNC(BatteryIndicatorSettings, emptyCellVoltageOverride)
{
    if (!_emptyCellVoltageOverrideFact) {
        _emptyCellVoltageOverrideFact = _createSettingsFact(emptyCellVoltageOverrideName);
        connect(_emptyCellVoltageOverrideFact, &SettingsFact::rawValueChanged, this, &BatteryIndicatorSettings::_emptyCellVoltageOverrideChanged);
    }
    return _emptyCellVoltageOverrideFact;
}

// Change handlers for thresholds
void BatteryIndicatorSettings::_threshold1Changed() {
    validateThreshold1(); // Call validation when threshold1 value changes
}

void BatteryIndicatorSettings::_threshold2Changed() {
    validateThreshold2(); // Call validation when threshold2 value changes
}

void BatteryIndicatorSettings::_cellCountOverrideChanged() {
    validateCellCountOverride();
}

void BatteryIndicatorSettings::_fullCellVoltageOverrideChanged() {
    validateFullCellVoltageOverride();
}

void BatteryIndicatorSettings::_emptyCellVoltageOverrideChanged() {
    validateEmptyCellVoltageOverride();
}

// Validate threshold1 value
void BatteryIndicatorSettings::validateThreshold1() {
    int value = threshold1()->rawValue().toInt();
    setThreshold1(value); // Call the setter with the current value
}

// Validate threshold2 value
void BatteryIndicatorSettings::validateThreshold2() {
    int value = threshold2()->rawValue().toInt();
    setThreshold2(value); // Call the setter with the current value
}

void BatteryIndicatorSettings::validateCellCountOverride() {
    int value = cellCountOverride()->rawValue().toInt();
    setCellCountOverride(value);
}

void BatteryIndicatorSettings::validateFullCellVoltageOverride() {
    const double value = fullCellVoltageOverride()->rawValue().toDouble();
    setFullCellVoltageOverride(value);
}

void BatteryIndicatorSettings::validateEmptyCellVoltageOverride() {
    const double value = emptyCellVoltageOverride()->rawValue().toDouble();
    setEmptyCellVoltageOverride(value);
}

// Set threshold1 with validation
void BatteryIndicatorSettings::setThreshold1(int value) {
    // Ensure value is at least 16 and less than 100
    if (value < 16) {
        threshold1()->setRawValue(17); // Adjust to minimum valid value
    } else if (value > 99) {
        threshold1()->setRawValue(99); // Cap at maximum valid value
    } else {
        // Check if value is greater than threshold2
        if (value > threshold2()->rawValue().toInt()) {
            threshold1()->setRawValue(value);
        } else {
            // Ensure threshold1 is greater than threshold2
            threshold1()->setRawValue(threshold2()->rawValue().toInt() + 1);
        }
    }
}

// Set threshold2 with validation
void BatteryIndicatorSettings::setThreshold2(int value) {
    // Ensure value is greater than 15
    if (value <= 15) {
        threshold2()->setRawValue(16); // Adjust to the minimum valid value
        return;
    }

    // Check if value is less than threshold1
    if (value < threshold1()->rawValue().toInt()) {
        threshold2()->setRawValue(value);
    } else {
        // Ensure threshold2 is less than threshold1
        threshold2()->setRawValue(threshold1()->rawValue().toInt() - 1);
    }
}

void BatteryIndicatorSettings::setCellCountOverride(int value) {
    if (value < 0) {
        cellCountOverride()->setRawValue(0);
    } else if (value > 32) {
        cellCountOverride()->setRawValue(32);
    } else {
        cellCountOverride()->setRawValue(value);
    }
}

void BatteryIndicatorSettings::setFullCellVoltageOverride(double value) {
    if (value < 0.0) {
        value = 0.0;
    } else if (value > 10.0) {
        value = 10.0;
    }

    const double emptyValue = emptyCellVoltageOverride()->rawValue().toDouble();
    if ((value > 0.0) && (emptyValue > 0.0) && (value <= emptyValue)) {
        value = qMin(10.0, emptyValue + 0.01);
    }

    fullCellVoltageOverride()->setRawValue(value);
}

void BatteryIndicatorSettings::setEmptyCellVoltageOverride(double value) {
    if (value < 0.0) {
        value = 0.0;
    } else if (value > 10.0) {
        value = 10.0;
    }

    const double fullValue = fullCellVoltageOverride()->rawValue().toDouble();
    if ((value > 0.0) && (fullValue > 0.0) && (value >= fullValue)) {
        value = qMax(0.0, fullValue - 0.01);
    }

    emptyCellVoltageOverride()->setRawValue(value);
}
