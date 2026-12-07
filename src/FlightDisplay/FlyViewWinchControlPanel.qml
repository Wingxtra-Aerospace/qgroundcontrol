/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore

import QGroundControl
import QGroundControl.Controls
import QGroundControl.Palette
import QGroundControl.ScreenTools

// Winch card. With the serial winch bridge connected it shows status and simple controls up front and
// keeps details, delivery settings, maintenance and the PWM fallback folded away. Without the bridge it
// shows the PWM test controls only.
ColumnLayout {
    id:         root
    spacing:    ScreenTools.defaultFontPixelHeight * 0.5

    // Fixed card width: wrapped text would otherwise ask for its full unwrapped width and stretch the card
    readonly property real _cardWidth: ScreenTools.defaultFontPixelWidth * 44
    Layout.preferredWidth: _cardWidth

    // ---------------------------------------------------------------- shared state
    readonly property int  _dispatchPayloadPwmWinch: 1
    readonly property var  _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property var  _pal: QGroundControl.globalPalette
    readonly property real _fw: ScreenTools.defaultFontPixelWidth
    readonly property real _fh: ScreenTools.defaultFontPixelHeight

    // ---------------------------------------------------------------- serial winch (through onboard bridge)
    readonly property var  _winch:          _activeVehicle ? _activeVehicle.winchController : null
    readonly property bool _serialWinch:    _winch ? _winch.bridgeConnected : false
    readonly property bool _winchData:      _winch ? _winch.winchConnected : false
    readonly property bool _busy:           _winchData && (_winch.status === 4 || _winch.status === 5)
    readonly property bool _fault:          _winchData && (_winch.statusFault || _winch.motorFault)

    // Problems worth showing without opening Details
    readonly property var _warnings: {
        var list = []
        if (!_serialWinch) {
            return list
        }
        if (!_winchData) {
            list.push(qsTr("No data from the winch. Check its serial cable."))
            return list
        }
        if (_winch.statusFault) {
            list.push(_winch.statusText)
        }
        if (_winch.motorFault) {
            list.push(qsTr("Motor: %1").arg(_winch.motorStatusText))
        }
        if (!_winch.cutterBatteryOk) {
            list.push(qsTr("Cutter battery: %1").arg(_winch.cutterBatteryText))
        }
        if (!_winch.rangefinderOk) {
            list.push(qsTr("No rangefinder reading: delivery lowers to touchdown only."))
        }
        if (_serialWinchSettings.ropeMax <= 0) {
            list.push(qsTr("Rope length not set: delivery and pickup are blocked. Set it in Delivery settings."))
        } else if (_winch.rangefinderOk && _winch.rangefinderDistance - _serialWinchSettings.hookOffset > _serialWinchSettings.ropeMax + 0.05) {
            list.push(qsTr("Too high to deliver: descend below %1 m above the ground.").arg(_maxHoverHeight.toFixed(1)))
        }
        return list
    }

    // Highest the rangefinder may read and still have the hook reach the ground
    readonly property real _maxHoverHeight: _serialWinchSettings.ropeMax + _serialWinchSettings.hookOffset

    // Motor speed (XD manual: 38-228 RPM for 0.1-0.6 m/s, about 0.16 m of rope per turn; the real
    // figure changes with how much rope is on the drum)
    readonly property int  _minRpm:         38
    readonly property int  _maxRpm:         228
    readonly property real _metersPerRev:   0.158
    function _cleanRpm(rpm) {
        if (isNaN(rpm) || rpm <= 0) {
            return 0
        }
        return Math.max(_minRpm, Math.min(_maxRpm, rpm))
    }
    function _rpmText(rpm) {
        return qsTr("%1 RPM (about %2 m/s)").arg(rpm).arg((rpm * _metersPerRev / 60).toFixed(2))
    }
    readonly property bool _slowSpeedOn:    _serialWinchSettings.speedRpm > 0 && _serialWinchSettings.slowRpm > 0
                                            && _serialWinchSettings.slowRpm < _serialWinchSettings.speedRpm
    readonly property bool _speedProblem:   _serialWinchSettings.speedRpm > 0 && _serialWinchSettings.slowRpm > 0 && !_slowSpeedOn
    readonly property string _speedText: {
        var s = _serialWinchSettings
        if (s.speedRpm <= 0) {
            return qsTr("Winch speed 0: the winch keeps its own speed setting and the slow raise is done in short steps. Set %1-%2 RPM to control it.").arg(_minRpm).arg(_maxRpm)
        }
        if (_speedProblem) {
            return qsTr("Slow speed must be lower than the winch speed; short steps are used instead.")
        }
        var t = qsTr("Lowering and raising at %1.").arg(_rpmText(s.speedRpm))
        if (_slowSpeedOn) {
            t += " " + qsTr("Final approach to the ground and the clear-hook raise at %1.").arg(_rpmText(s.slowRpm))
        } else {
            t += " " + qsTr("Slow speed 0: the clear-hook raise is done in short steps.")
        }
        return t + " " + qsTr("Speed is set while the winch is stopped and applies to the next move.")
    }

    // Manual lowering: refuse moves that would pay out more than the rope length set
    function _manualLowerOk(toGround) {
        var max = _serialWinchSettings.ropeMax
        if (max <= 0) {
            return true
        }
        var tooFar = toGround
            ? (_winch.rangefinderOk && _winch.rangefinderDistance - _serialWinchSettings.hookOffset > max + 0.05)
            : (_winch.ropeLength + _serialWinchSettings.stepMeters > max + 0.05)
        if (tooFar) {
            mainWindow.showMessageDialog(qsTr("Winch"),
                                         toGround ? qsTr("The ground is further below than the %1 m of rope. Descend first.").arg(max.toFixed(1))
                                                  : qsTr("That would pay out more than the %1 m of rope.").arg(max.toFixed(1)),
                                         Dialog.Ok)
            return false
        }
        return true
    }

    property bool _showDeliverySettings: false
    property bool _showMore:            false

    Settings {
        id:         _serialWinchSettings
        category:   "SerialWinch"

        property int    model:          1       // 0 XD-10, 1 XD-15/25, 2 XD-50/80, 3 XD-150/300
        property real   stepMeters:     1.0
        property real   hookOffset:     0.5     // rangefinder to hook bottom when fully raised
        property real   groundMargin:   0.5     // fast lowering stops this far above the ground
        property bool   autoRaise:      true
        property int    dwellSec:       3
        property real   clearMeters:    1.0     // raised slowly after touchdown so the hook clears the package
        property real   ropeMax:        0       // rope that may be paid out, 0 = not set (deliveries blocked)
        property int    speedRpm:       0       // winch motor speed (registers 50012/50013), 0 = leave the winch setting
        property int    slowRpm:        0       // final approach and clear-hook raise, 0 = raise in short steps instead
        // WinchController reads these keys too, and sends them to the bridge for mission deliveries
    }

    // Checks before a delivery or pickup. Hard problems refuse, soft ones ask to start anyway.
    function _startSequence(pickup) {
        var title = pickup ? qsTr("Pickup") : qsTr("Delivery")
        var v = _activeVehicle
        var refuse = []
        var ask = []
        var speed = v ? v.groundSpeed.rawValue : 0
        if (v && v.flying && speed > 1.0) {
            refuse.push(qsTr("The aircraft is moving at %1 m/s. Hold position over the drop point first.").arg(speed.toFixed(1)))
        }
        if (_serialWinchSettings.ropeMax <= 0) {
            refuse.push(qsTr("Set the rope length in Delivery settings first: it is the most rope the winch may pay out."))
        } else if (_winch.rangefinderOk) {
            var reach = _winch.rangefinderDistance - _serialWinchSettings.hookOffset
            if (reach > _serialWinchSettings.ropeMax + 0.05) {
                refuse.push(qsTr("The ground is %1 m below the hook, but the rope only reaches %2 m. Descend below %3 m above the ground first.")
                            .arg(reach.toFixed(1)).arg(_serialWinchSettings.ropeMax.toFixed(1)).arg(_maxHoverHeight.toFixed(1)))
            }
        }
        if (refuse.length > 0) {
            mainWindow.showMessageDialog(title, refuse.join("\n\n"), Dialog.Ok)
            return
        }
        if (v && !v.flying) {
            ask.push(qsTr("The aircraft is not flying."))
        }
        if (!_winch.rangefinderOk) {
            ask.push(qsTr("No rangefinder reading: the hook lowers at touchdown speed all the way and the rope reach is not checked."))
        }
        if (_winch.ropeLength > 0.3) {
            ask.push(qsTr("%1 m of rope is already out.").arg(_winch.ropeLength.toFixed(1)))
        }
        var start = function() {
            if (pickup) {
                _winch.pickup(_serialWinchSettings.hookOffset, _serialWinchSettings.groundMargin,
                              _serialWinchSettings.clearMeters, _serialWinchSettings.ropeMax)
            } else {
                _winch.smartLower(_serialWinchSettings.hookOffset, _serialWinchSettings.groundMargin,
                                  _serialWinchSettings.autoRaise, _serialWinchSettings.dwellSec,
                                  _serialWinchSettings.clearMeters, _serialWinchSettings.ropeMax)
            }
        }
        if (ask.length > 0) {
            mainWindow.showMessageDialog(title, ask.join("\n\n") + "\n\n" + qsTr("Start anyway?"), Dialog.Yes | Dialog.Cancel, start)
        } else {
            start()
        }
    }

    Binding {
        target:     root._winch
        property:   "model"
        value:      _serialWinchSettings.model
        when:       root._winch !== null
    }

    // ---------------------------------------------------------------- PWM winch
    readonly property bool _winchConfigured: _dispatchPlannerSettings.winchServoOutput > 0 &&
                                             _dispatchPlannerSettings.winchLowerPwm >= 500 && _dispatchPlannerSettings.winchLowerPwm <= 2500 &&
                                             _dispatchPlannerSettings.winchRetractPwm >= 500 && _dispatchPlannerSettings.winchRetractPwm <= 2500
    readonly property bool _pauseConfigured: _dispatchPlannerSettings.winchPausePwm >= 500 && _dispatchPlannerSettings.winchPausePwm <= 2500
    readonly property bool _holdMode:        _dispatchPlannerSettings.winchHoldToRunMode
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
            if (!_winchConfigured) {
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

    // ---------------------------------------------------------------- small building blocks
    component SectionToggle: Item {
        id:                     toggle
        property string text
        property bool   open:   false
        signal toggled()

        Layout.fillWidth:       true
        implicitHeight:         toggleLabel.implicitHeight + root._fh * 0.4

        Rectangle {
            anchors.left:       parent.left
            anchors.right:      parent.right
            anchors.top:        parent.top
            height:             1
            color:              root._pal.text
            opacity:            0.15
        }

        QGCLabel {
            id:                     toggleLabel
            anchors.left:           parent.left
            anchors.verticalCenter: parent.verticalCenter
            text:                   (toggle.open ? "▾  " : "▸  ") + toggle.text
            font.bold:              true
        }

        MouseArea {
            anchors.fill:   parent
            onClicked:      toggle.toggled()
        }
    }

    component InfoRow: RowLayout {
        property string label
        property string value
        property bool   warn: false

        Layout.fillWidth:   true
        spacing:            root._fw

        QGCLabel {
            text:                   label
            Layout.preferredWidth:  root._fw * 11
            opacity:                0.7
        }
        QGCLabel {
            Layout.fillWidth:   true
            text:               value
            elide:              Text.ElideRight
            color:              warn ? root._pal.warningText : root._pal.text
        }
    }

    // ================================================================ SERIAL WINCH
    ColumnLayout {
        Layout.fillWidth:   true
        spacing:            root._fh * 0.5
        visible:            root._serialWinch

        // ---- header: title and status pill
        RowLayout {
            Layout.fillWidth:   true

            QGCLabel {
                Layout.fillWidth:   true
                text:               qsTr("Winch")
                font.pointSize:     ScreenTools.mediumFontPointSize
                font.bold:          true
            }

            Rectangle {
                implicitWidth:  statusPill.implicitWidth + root._fw * 2
                implicitHeight: statusPill.implicitHeight + root._fh * 0.3
                radius:         height / 2
                color:          !root._winchData ? root._pal.colorGrey
                                : root._fault    ? root._pal.colorRed
                                : root._busy     ? root._pal.colorOrange
                                                 : root._pal.colorGreen

                QGCLabel {
                    id:                 statusPill
                    anchors.centerIn:   parent
                    text:               root._winchData ? root._winch.statusText : qsTr("No data")
                    color:              "white"
                    font.bold:          true
                }
            }
        }

        // ---- rope length, the number that matters
        ColumnLayout {
            Layout.fillWidth:   true
            spacing:            0

            QGCLabel {
                Layout.fillWidth:       true
                horizontalAlignment:    Text.AlignHCenter
                text:               root._winchData ? qsTr("%1 m").arg(root._winch.ropeLength.toFixed(2)) : "--"
                font.pointSize:     ScreenTools.largeFontPointSize * 1.3
                font.bold:          true
            }
            QGCLabel {
                Layout.fillWidth:       true
                horizontalAlignment:    Text.AlignHCenter
                text:               root._winch && root._winch.rangefinderOk
                                        ? qsTr("rope out  •  ground %1 m below").arg(root._winch.rangefinderDistance.toFixed(1))
                                        : qsTr("rope out")
                font.pointSize:     ScreenTools.smallFontPointSize
                opacity:            0.7
            }
        }

        // ---- live details, always visible at the top for quick reading
        ColumnLayout {
            Layout.fillWidth:   true
            visible:            root._winch !== null
            spacing:            0

            InfoRow {
                label:  qsTr("Motor")
                value:  root._winch ? root._winch.motorStatusText + (root._winch.motorRpm !== 0 ? qsTr(", %1 rpm").arg(root._winch.motorRpm) : "") : ""
                warn:   root._winch ? root._winch.motorFault : false
            }
            InfoRow {
                label:  qsTr("Power")
                value:  root._winch ? qsTr("%1 V, %2 A").arg(root._winch.inputVoltage.toFixed(1)).arg(root._winch.busCurrent.toFixed(1)) : ""
            }
            InfoRow {
                label:  qsTr("Cutter")
                value:  root._winch ? qsTr("%1, %2 V").arg(root._winch.cutterBatteryText).arg(root._winch.cutterBatteryVoltage.toFixed(2)) : ""
                warn:   root._winch ? !root._winch.cutterBatteryOk : false
            }
            InfoRow {
                label:  qsTr("Swing")
                value:  root._winch ? qsTr("max %1, heading %2").arg(root._winch.swingMaxAngle).arg(root._winch.swingHeading) : ""
            }
            InfoRow {
                label:  qsTr("Rangefinder")
                value:  root._winch ? (root._winch.rangefinderOk ? qsTr("%1 m").arg(root._winch.rangefinderDistance.toFixed(2)) : qsTr("No reading")) : ""
                warn:   root._winch ? !root._winch.rangefinderOk : false
            }
            InfoRow {
                label:  qsTr("Bridge")
                value:  root._winch ? qsTr("%1 v%2").arg(root._winch.bridgeOnFlightController ? qsTr("Flight controller") : qsTr("Companion computer")).arg(root._winch.bridgeVersion) : ""
            }
        }

        // ---- warnings, only when something needs attention
        Rectangle {
            Layout.fillWidth:   true
            visible:            root._warnings.length > 0
            implicitHeight:     warnColumn.implicitHeight + root._fh * 0.5
            radius:             ScreenTools.buttonBorderRadius
            color:              "transparent"
            border.color:       root._pal.warningText
            border.width:       1

            ColumnLayout {
                id:                 warnColumn
                anchors.left:       parent.left
                anchors.right:      parent.right
                anchors.margins:    root._fw
                anchors.verticalCenter: parent.verticalCenter
                spacing:            0

                Repeater {
                    model: root._warnings
                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        Layout.preferredWidth:  root._cardWidth
                        color:              root._pal.warningText
                        text:               "⚠  " + modelData
                    }
                }
            }
        }

        // ---- emergency row: STOP and CUT ROPE
        RowLayout {
            Layout.fillWidth:   true
            spacing:            root._fw * 0.5

            QGCButton {
                Layout.fillWidth:       true
                Layout.preferredWidth:  2
                text:               root._winch && root._winch.sequenceActive
                                        ? (root._winch.sequenceIsPickup ? qsTr("STOP PICKUP") : qsTr("STOP DELIVERY"))
                                        : qsTr("STOP")
                fontWeight:         Font.Bold
                pointSize:          ScreenTools.mediumFontPointSize
                heightFactor:       0.8
                backgroundColor:    root._pal.colorRed
                textColor:          "white"
                onClicked: {
                    if (root._winch.sequenceActive) {
                        root._winch.abortSequence()
                    } else {
                        root._winch.stop()
                    }
                }
            }

            // Emergency use (entanglement): no admin sign-in, just one confirmation against a stray tap
            QGCButton {
                Layout.fillWidth:       true
                Layout.preferredWidth:  1
                text:               qsTr("CUT ROPE")
                fontWeight:         Font.Bold
                pointSize:          ScreenTools.mediumFontPointSize
                heightFactor:       0.8
                backgroundColor:    "#5c0a0a"
                textColor:          "white"
                enabled:            root._winchData
                onClicked: {
                    mainWindow.showMessageDialog(qsTr("CUT ROPE"),
                                                 qsTr("Cut the winch rope now? The hook and anything on it will drop. This cannot be undone."),
                                                 Dialog.Yes | Dialog.Cancel,
                                                 function() { root._winch.cutRope() })
                }
            }
        }

        // ---- step moves: [Lower] [0.5 1 2 5] [Raise]
        RowLayout {
            Layout.fillWidth:   true
            spacing:            root._fw * 0.5

            QGCButton {
                text:       "▼ " + qsTr("Lower")
                enabled:    root._winchData
                onClicked:  if (root._manualLowerOk(false)) root._winch.lowerBy(_serialWinchSettings.stepMeters)
            }

            Repeater {
                model: [ 0.5, 1, 2, 5 ]
                QGCButton {
                    Layout.fillWidth:   true
                    text:               modelData + " m"
                    checkable:          true
                    checked:            Math.abs(_serialWinchSettings.stepMeters - modelData) < 0.001
                    onClicked:          _serialWinchSettings.stepMeters = modelData
                }
            }

            QGCButton {
                text:       "▲ " + qsTr("Raise")
                enabled:    root._winchData
                onClicked:  root._winch.raiseBy(_serialWinchSettings.stepMeters)
            }
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            root._fw * 0.5

            QGCButton {
                Layout.fillWidth:   true
                text:               qsTr("Lower to Ground")
                enabled:            root._winchData
                onClicked:          if (root._manualLowerOk(true)) root._winch.lowerToGround()
            }
            QGCButton {
                Layout.fillWidth:   true
                text:               qsTr("Raise Fully")
                enabled:            root._winchData
                onClicked:          root._winch.raiseFully()
            }
        }

        // ---- delivery and pickup
        RowLayout {
            Layout.fillWidth:   true
            spacing:            root._fw * 0.5
            visible:            !root._winch || !root._winch.sequenceActive

            QGCButton {
                Layout.fillWidth:       true
                Layout.preferredWidth:  2
                primary:                true
                text:                   qsTr("Start Delivery")
                enabled:                root._winchData
                onClicked:              root._startSequence(false)
            }
            QGCButton {
                Layout.fillWidth:       true
                Layout.preferredWidth:  1
                text:                   qsTr("Pickup")
                enabled:                root._winchData
                onClicked:              root._startSequence(true)
            }
        }

        // pickup: the ground crew has hooked the payload on
        QGCButton {
            Layout.fillWidth:   true
            visible:            root._winch !== null && root._winch.waitingForPayload
            primary:            true
            text:               qsTr("Payload Attached, Raise")
            onClicked:          root._winch.payloadAttached()
        }

        QGCButton {
            Layout.fillWidth:   true
            visible:            root._winch !== null && root._winch.sequenceActive
            text:               root._winch && root._winch.sequenceIsPickup ? qsTr("Abort Pickup") : qsTr("Abort Delivery")
            onClicked:          root._winch.abortSequence()
        }

        QGCLabel {
            Layout.fillWidth:       true
            horizontalAlignment:    Text.AlignHCenter
            wrapMode:               Text.WordWrap
            Layout.preferredWidth:  root._cardWidth
            visible:                text !== ""
            font.pointSize:         ScreenTools.smallFontPointSize
            opacity:                0.8
            text: {
                if (!root._winch) {
                    return ""
                }
                if (root._winch.sequenceState !== 0) {
                    return root._winch.sequenceStateText
                }
                return root._winch.lastCommandText
            }
        }

        // ---- folded sections
        SectionToggle {
            text:       qsTr("Delivery settings")
            open:       root._showDeliverySettings
            onToggled:  root._showDeliverySettings = !root._showDeliverySettings
        }

        ColumnLayout {
            Layout.fillWidth:   true
            visible:            root._showDeliverySettings
            spacing:            root._fh * 0.3

            GridLayout {
                Layout.fillWidth:   true
                columns:            2
                columnSpacing:      root._fw
                rowSpacing:         root._fh * 0.2

                QGCLabel { text: qsTr("Hook offset") }
                QGCTextField {
                    Layout.fillWidth:   true
                    text:               _serialWinchSettings.hookOffset.toFixed(2)
                    validator:          DoubleValidator { bottom: 0; top: 20; decimals: 2 }
                    showUnits:          true
                    unitsLabel:         "m"
                    onEditingFinished:  if (acceptableInput) _serialWinchSettings.hookOffset = parseFloat(text)
                }
                QGCLabel { text: qsTr("Slow down above ground") }
                QGCTextField {
                    Layout.fillWidth:   true
                    text:               _serialWinchSettings.groundMargin.toFixed(2)
                    validator:          DoubleValidator { bottom: 0; top: 20; decimals: 2 }
                    showUnits:          true
                    unitsLabel:         "m"
                    onEditingFinished:  if (acceptableInput) _serialWinchSettings.groundMargin = parseFloat(text)
                }
                QGCLabel { text: qsTr("Raise slowly after touchdown") }
                QGCTextField {
                    Layout.fillWidth:   true
                    text:               _serialWinchSettings.clearMeters.toFixed(2)
                    validator:          DoubleValidator { bottom: 0; top: 5; decimals: 2 }
                    showUnits:          true
                    unitsLabel:         "m"
                    onEditingFinished:  if (acceptableInput) _serialWinchSettings.clearMeters = parseFloat(text)
                }
                QGCLabel { text: qsTr("Rope length") }
                QGCTextField {
                    Layout.fillWidth:   true
                    text:               _serialWinchSettings.ropeMax.toFixed(1)
                    validator:          DoubleValidator { bottom: 0; top: 200; decimals: 1 }
                    showUnits:          true
                    unitsLabel:         "m"
                    onEditingFinished:  if (acceptableInput) _serialWinchSettings.ropeMax = parseFloat(text)
                }
                QGCLabel { text: qsTr("Winch speed") }
                QGCTextField {
                    Layout.fillWidth:   true
                    text:               _serialWinchSettings.speedRpm
                    validator:          IntValidator { bottom: 0; top: root._maxRpm }
                    showUnits:          true
                    unitsLabel:         "RPM"
                    onEditingFinished: {
                        if (acceptableInput) {
                            _serialWinchSettings.speedRpm = root._cleanRpm(parseInt(text))
                            text = _serialWinchSettings.speedRpm
                        }
                    }
                }
                QGCLabel { text: qsTr("Slow speed") }
                QGCTextField {
                    Layout.fillWidth:   true
                    enabled:            _serialWinchSettings.speedRpm > 0
                    text:               _serialWinchSettings.slowRpm
                    validator:          IntValidator { bottom: 0; top: root._maxRpm }
                    showUnits:          true
                    unitsLabel:         "RPM"
                    onEditingFinished: {
                        if (acceptableInput) {
                            _serialWinchSettings.slowRpm = root._cleanRpm(parseInt(text))
                            text = _serialWinchSettings.slowRpm
                        }
                    }
                }
            }

            QGCLabel {
                Layout.fillWidth:       true
                wrapMode:               Text.WordWrap
                Layout.preferredWidth:  root._cardWidth
                font.pointSize:         ScreenTools.smallFontPointSize
                color:                  root._speedProblem ? root._pal.warningText : root._pal.text
                text:                   root._speedText
            }

            QGCLabel {
                Layout.fillWidth:       true
                wrapMode:               Text.WordWrap
                Layout.preferredWidth:  root._cardWidth
                font.pointSize:         ScreenTools.smallFontPointSize
                color:                  _serialWinchSettings.ropeMax > 0 ? root._pal.text : root._pal.warningText
                text: _serialWinchSettings.ropeMax > 0
                      ? qsTr("Hover no higher than %1 m above the drop point (rope length + hook offset). In a mission, set the waypoint before the winch item to that height or lower.").arg(root._maxHoverHeight.toFixed(1))
                      : qsTr("Set the rope length: the most rope the winch may pay out. Delivery and pickup stay blocked until it is set.")
            }

            QGCCheckBoxSlider {
                Layout.fillWidth:   true
                text:               qsTr("Raise after touchdown")
                checked:            _serialWinchSettings.autoRaise
                onClicked:          _serialWinchSettings.autoRaise = checked
            }

            // Wait on the ground before raising, so the hook has time to release the payload
            RowLayout {
                Layout.fillWidth:   true
                spacing:            root._fw * 0.5
                enabled:            _serialWinchSettings.autoRaise
                opacity:            enabled ? 1 : 0.5

                QGCLabel {
                    Layout.fillWidth:   true
                    text:               qsTr("Wait before raising")
                }
                QGCButton {
                    text:       "−"
                    onClicked:  _serialWinchSettings.dwellSec = Math.max(0, _serialWinchSettings.dwellSec - 1)
                }
                QGCTextField {
                    Layout.preferredWidth:  root._fw * 9
                    text:                   _serialWinchSettings.dwellSec
                    validator:              IntValidator { bottom: 0; top: 120 }
                    showUnits:              true
                    unitsLabel:             "s"
                    horizontalAlignment:    Text.AlignHCenter
                    onEditingFinished:      if (acceptableInput) _serialWinchSettings.dwellSec = parseInt(text)
                }
                QGCButton {
                    text:       "+"
                    onClicked:  _serialWinchSettings.dwellSec = Math.min(120, _serialWinchSettings.dwellSec + 1)
                }
            }

            QGCLabel {
                Layout.fillWidth:   true
                wrapMode:           Text.WordWrap
                Layout.preferredWidth:  root._cardWidth
                font.pointSize:     ScreenTools.smallFontPointSize
                opacity:            0.7
                text:               qsTr("Hook offset is the distance from the rangefinder down to the bottom of the hook when fully raised. Delivery waits for the aircraft to hold position, lowers fast to just above the ground, then slowly to touchdown, and runs on the aircraft even if the link drops. Pickup lowers the empty hook and waits for Payload Attached. For missions, add a Winch delivery / pickup item in Plan; it uses these settings.")
            }
        }

        SectionToggle {
            text:       qsTr("Maintenance")
            open:       root._showMore
            onToggled:  root._showMore = !root._showMore
        }

        ColumnLayout {
            Layout.fillWidth:   true
            visible:            root._showMore
            spacing:            root._fh * 0.4

            RowLayout {
                Layout.fillWidth:   true
                spacing:            root._fw * 0.5

                QGCButton {
                    Layout.fillWidth:   true
                    text:               qsTr("Cutter Check")
                    enabled:            root._winchData
                    onClicked:          root._winch.cutterCheck()
                }
                QGCButton {
                    Layout.fillWidth:   true
                    text:               qsTr("Zero Length")
                    enabled:            root._winchData
                    onClicked:          mainWindow.showMessageDialog(qsTr("Zero Rope Length"),
                                                                     qsTr("Set the current rope position as zero? Only do this with the hook fully raised."),
                                                                     Dialog.Ok | Dialog.Cancel,
                                                                     function() { root._winch.zeroRopeLength() })
                }
            }

            RowLayout {
                Layout.fillWidth:   true
                spacing:            root._fw

                QGCLabel { text: qsTr("Model") }
                QGCComboBox {
                    Layout.fillWidth:   true
                    model:              [ "XD-10", "XD-15 / XD-25", "XD-50 / XD-80", "XD-150 / XD-300" ]
                    currentIndex:       _serialWinchSettings.model
                    onActivated:        (index) => _serialWinchSettings.model = index
                }
            }

            QGCLabel {
                Layout.fillWidth:   true
                text:               qsTr("PWM fallback")
                font.bold:          true
                visible:            root._winchConfigured
            }

            Loader {
                Layout.fillWidth:   true
                active:             root._showMore && root._winchConfigured
                sourceComponent:    pwmControls
            }
        }
    }

    // ================================================================ PWM ONLY (no serial bridge)
    ColumnLayout {
        Layout.fillWidth:   true
        spacing:            root._fh * 0.5
        visible:            !root._serialWinch

        QGCLabel {
            Layout.fillWidth:       true
            text:                   qsTr("Winch Test")
            font.pointSize:         ScreenTools.mediumFontPointSize
            horizontalAlignment:    Text.AlignHCenter
        }

        QGCLabel {
            Layout.fillWidth:       true
            wrapMode:               Text.WordWrap
            Layout.preferredWidth:  root._cardWidth
            visible:                !root._winchConfigured
            color:                  root._pal.warningText
            text:                   qsTr("Set Dispatch payload to PWM Winch and configure servo output, lower PWM, and retract PWM in the Dispatch leaflet before using these controls.")
        }

        Loader {
            Layout.fillWidth:   true
            active:             !root._serialWinch
            sourceComponent:    pwmControls
        }
    }

    // ---------------------------------------------------------------- PWM controls (used in both layouts)
    Component {
        id: pwmControls

        ColumnLayout {
            spacing: root._fh * 0.5

            QGCLabel {
                Layout.fillWidth:       true
                wrapMode:               Text.WordWrap
                Layout.preferredWidth:  root._cardWidth
                text:                   root._statusText
                horizontalAlignment:    Text.AlignHCenter
                font.pointSize:         ScreenTools.smallFontPointSize
            }

            QGCLabel {
                Layout.fillWidth:       true
                wrapMode:               Text.WordWrap
                Layout.preferredWidth:  root._cardWidth
                visible:                root._winchConfigured && !root._pauseConfigured
                color:                  root._pal.warningText
                text:                   root._holdMode
                                        ? qsTr("Pause Winch PWM is not set; releasing a button will send %1 PWM (midpoint of Lower and Retract) as neutral.").arg(root._holdNeutralPwm)
                                        : qsTr("Pause is disabled until Pause Winch PWM is configured in the Dispatch leaflet.")
            }

            QGCCheckBoxSlider {
                Layout.fillWidth:   true
                text:               qsTr("Hold-to-run mode")
                checked:            _dispatchPlannerSettings.winchHoldToRunMode
                onClicked:          _dispatchPlannerSettings.winchHoldToRunMode = checked
            }

            RowLayout {
                Layout.fillWidth:   true
                spacing:            root._fw * 0.5

                QGCButton {
                    Layout.fillWidth:   true
                    text:               qsTr("Lower")
                    enabled:            root._winchConfigured
                    onClicked:          if (!root._holdMode) root._sendWinchCommand(_dispatchPlannerSettings.winchLowerPwm, qsTr("Lower"))
                    onPressedChanged:   root._handleHoldPressedChanged(pressed, _dispatchPlannerSettings.winchLowerPwm, qsTr("Lower"))
                }

                QGCButton {
                    Layout.fillWidth:   true
                    text:               qsTr("Retract")
                    enabled:            root._winchConfigured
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
                Layout.preferredWidth:  root._cardWidth
                visible:                root._winchConfigured
                font.pointSize:         ScreenTools.smallFontPointSize
                opacity:                0.7
                text:                   qsTr("Output %1 | Lower %2 | Retract %3%4")
                                            .arg(_dispatchPlannerSettings.winchServoOutput)
                                            .arg(_dispatchPlannerSettings.winchLowerPwm)
                                            .arg(_dispatchPlannerSettings.winchRetractPwm)
                                            .arg(root._pauseConfigured ? qsTr(" | Pause %1").arg(_dispatchPlannerSettings.winchPausePwm) : "")
                horizontalAlignment:    Text.AlignHCenter
            }
        }
    }
}
