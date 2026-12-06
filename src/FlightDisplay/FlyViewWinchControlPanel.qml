/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick
import QtQuick.Layouts
import QtCore

import QGroundControl
import QGroundControl.Controls
import QGroundControl.Palette
import QGroundControl.ScreenTools

ColumnLayout {
    id: root

    readonly property int _dispatchPayloadPwmWinch: 1
    readonly property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool _isDispatchWinchSelected: _dispatchPlannerSettings.payloadMode === _dispatchPayloadPwmWinch
    readonly property bool _vehicleSupportsDispatchWinch: _activeVehicle && _activeVehicle.apmFirmware && _activeVehicle.multiRotor
    readonly property bool _winchVisible: _isDispatchWinchSelected && _vehicleSupportsDispatchWinch
    readonly property bool _winchConfigured: _dispatchPlannerSettings.winchServoOutput > 0 &&
                                             _dispatchPlannerSettings.winchLowerPwm >= 500 && _dispatchPlannerSettings.winchLowerPwm <= 2500 &&
                                             _dispatchPlannerSettings.winchRetractPwm >= 500 && _dispatchPlannerSettings.winchRetractPwm <= 2500
    readonly property bool _pauseConfigured: _dispatchPlannerSettings.winchPausePwm >= 500 && _dispatchPlannerSettings.winchPausePwm <= 2500

    readonly property bool _holdMode:        _dispatchPlannerSettings.winchHoldToRunMode
    readonly property bool _holdControlsEnabled: _winchConfigured
    // Neutral used on release: configured Pause PWM, otherwise midpoint of Lower/Retract
    readonly property int  _holdNeutralPwm:  _pauseConfigured
                                             ? _dispatchPlannerSettings.winchPausePwm
                                             : Math.round((_dispatchPlannerSettings.winchLowerPwm + _dispatchPlannerSettings.winchRetractPwm) / 2)

    property string _statusText: qsTr("Send direct servo PWM commands to test the winch.")
    property bool   _holdActive: false

    Settings {
        id:         _dispatchPlannerSettings
        category:   "DispatchPlanner"

        property int payloadMode:        0
        property int winchServoOutput:   0
        property int winchLowerPwm:      0
        property int winchRetractPwm:    0
        property int winchPausePwm:      0
        property bool winchHoldToRunMode: false
    }

    // Hold-to-run: drive the winch while the button is held, return to pause (neutral) on release
    function _handleHoldPressedChanged(pressed, pwmValue, actionText) {
        if (!_holdMode) {
            return
        }
        if (pressed) {
            if (!_holdControlsEnabled) {
                return
            }
            _holdActive = true
            _sendWinchCommand(pwmValue, actionText)
        } else if (_holdActive) {
            _holdActive = false
            _sendWinchCommand(_holdNeutralPwm, qsTr("Pause"))
        }
    }

    Component.onDestruction: {
        // Never leave the winch running if the panel closes while a button is held
        if (_holdActive && _activeVehicle && _winchConfigured) {
            _activeVehicle.sendServoAction(_dispatchPlannerSettings.winchServoOutput, _holdNeutralPwm)
        }
    }

    function _sendWinchCommand(pwmValue, actionText) {
        if (!_activeVehicle || !_winchConfigured) {
            _statusText = qsTr("Configure the Dispatch winch output and PWM values first.")
            return
        }

        _activeVehicle.sendServoAction(_dispatchPlannerSettings.winchServoOutput, pwmValue)
        _statusText = qsTr("%1 command sent on output %2 at %3 PWM.")
            .arg(actionText)
            .arg(_dispatchPlannerSettings.winchServoOutput)
            .arg(pwmValue)
    }

    spacing: ScreenTools.defaultFontPixelHeight * 0.6

    QGCLabel {
        Layout.fillWidth:       true
        text:                   qsTr("Winch Test")
        font.pointSize:         ScreenTools.mediumFontPointSize
        horizontalAlignment:    Text.AlignHCenter
    }

    QGCLabel {
        Layout.fillWidth:       true
        wrapMode:               Text.WordWrap
        text:                   _statusText
        horizontalAlignment:    Text.AlignHCenter
    }

    QGCLabel {
        Layout.fillWidth:       true
        wrapMode:               Text.WordWrap
        visible:                !_winchConfigured
        color:                  QGroundControl.globalPalette.warningText
        text:                   qsTr("Set Dispatch payload to PWM Winch and configure servo output, lower PWM, and retract PWM in the Dispatch leaflet before using these controls.")
    }

    QGCLabel {
        Layout.fillWidth:       true
        wrapMode:               Text.WordWrap
        visible:                _winchConfigured && !_pauseConfigured
        color:                  QGroundControl.globalPalette.warningText
        text:                   _holdMode
                                ? qsTr("Pause Winch PWM is not set; releasing a button will send %1 PWM (midpoint of Lower and Retract) as neutral.").arg(_holdNeutralPwm)
                                : qsTr("Pause is disabled until Pause Winch PWM is configured in the Dispatch leaflet.")
    }

    QGCCheckBoxSlider {
        Layout.fillWidth:   true
        text:               qsTr("Hold-to-run mode")
        checked:            _dispatchPlannerSettings.winchHoldToRunMode
        onClicked:          _dispatchPlannerSettings.winchHoldToRunMode = checked
    }

    QGCLabel {
        Layout.fillWidth:       true
        wrapMode:               Text.WordWrap
        visible:                _holdMode
        text:                   qsTr("Press and hold Lower or Retract to run the winch. Releasing returns it to Pause.")
        horizontalAlignment:    Text.AlignHCenter
    }

    RowLayout {
        Layout.fillWidth:   true
        spacing:            ScreenTools.defaultFontPixelWidth

        QGCButton {
            Layout.fillWidth:   true
            text:               qsTr("Lower")
            enabled:            root._holdMode ? root._holdControlsEnabled : root._winchConfigured
            onClicked:          if (!root._holdMode) root._sendWinchCommand(_dispatchPlannerSettings.winchLowerPwm, qsTr("Lower"))
            onPressedChanged:   root._handleHoldPressedChanged(pressed, _dispatchPlannerSettings.winchLowerPwm, qsTr("Lower"))
        }

        QGCButton {
            Layout.fillWidth:   true
            text:               qsTr("Retract")
            enabled:            root._holdMode ? root._holdControlsEnabled : root._winchConfigured
            onClicked:          if (!root._holdMode) root._sendWinchCommand(_dispatchPlannerSettings.winchRetractPwm, qsTr("Retract"))
            onPressedChanged:   root._handleHoldPressedChanged(pressed, _dispatchPlannerSettings.winchRetractPwm, qsTr("Retract"))
        }

        QGCButton {
            Layout.fillWidth:   true
            text:               qsTr("Pause")
            visible:            !root._holdMode     // release already pauses in hold-to-run mode
            enabled:            root._winchConfigured && root._pauseConfigured
            onClicked:          root._sendWinchCommand(_dispatchPlannerSettings.winchPausePwm, qsTr("Pause"))
        }
    }

    QGCLabel {
        Layout.fillWidth:       true
        wrapMode:               Text.WordWrap
        visible:                _winchConfigured
        text:                   qsTr("Output %1 | Lower %2 | Retract %3%4")
                                    .arg(_dispatchPlannerSettings.winchServoOutput)
                                    .arg(_dispatchPlannerSettings.winchLowerPwm)
                                    .arg(_dispatchPlannerSettings.winchRetractPwm)
                                    .arg(_pauseConfigured ? qsTr(" | Pause %1").arg(_dispatchPlannerSettings.winchPausePwm) : "")
        horizontalAlignment:    Text.AlignHCenter
    }
}
