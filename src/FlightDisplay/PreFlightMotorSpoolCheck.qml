/****************************************************************************
 *
 * (c) 2009-2026 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.Controllers
import QGroundControl.Palette
import QGroundControl.ScreenTools

Item {
    id:                     _root
    width:                  40 * ScreenTools.defaultFontPixelWidth
    implicitHeight:         _contentLayout.implicitHeight + (ScreenTools.defaultFontPixelHeight * 0.9)

    property bool   passed: motorSpoolController.passed
    property bool   failed: motorSpoolController.failed

    readonly property color _passedColor:   "#86cc6a"
    readonly property color _pendingColor:  "#f7a81f"
    readonly property color _failedColor:   "#c31818"
    readonly property real  _flagWidth:     ScreenTools.defaultFontPixelWidth * 4
    readonly property color _stateColor:    failed ? _failedColor : (passed ? _passedColor : _pendingColor)

    function reset() {
        motorSpoolController.reset()
    }

    function callButtonPassedChanged() {
        if (typeof parent.buttonPassedChanged === "function") {
            parent.buttonPassedChanged()
        }
    }

    onPassedChanged: callButtonPassedChanged()
    onFailedChanged: callButtonPassedChanged()
    onParentChanged: callButtonPassedChanged()

    QGCPalette {
        id: qgcPal
    }

    PreFlightMotorSpoolController {
        id:             motorSpoolController
        activeVehicle:  globals.activeVehicle
    }

    Rectangle {
        anchors.fill:    parent
        color:           qgcPal.button
        border.color:    qgcPal.button

        Rectangle {
            anchors.left:    parent.left
            anchors.top:     parent.top
            anchors.bottom:  parent.bottom
            width:           _flagWidth
            color:           _stateColor
        }
    }

    ColumnLayout {
        id:                     _contentLayout
        anchors.fill:           parent
        anchors.leftMargin:     _flagWidth + (ScreenTools.defaultFontPixelWidth * 2)
        anchors.rightMargin:    ScreenTools.defaultFontPixelWidth
        anchors.topMargin:      ScreenTools.defaultFontPixelHeight * 0.45
        anchors.bottomMargin:   ScreenTools.defaultFontPixelHeight * 0.45
        spacing:                ScreenTools.defaultFontPixelHeight * 0.4

        QGCLabel {
            Layout.fillWidth:   true
            text:               qsTr("<b>Motors</b>: %1").arg(motorSpoolController.statusText)
            wrapMode:           Text.WordWrap
            color:              qgcPal.buttonText
        }

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            font.pointSize:     ScreenTools.smallFontPointSize
            color:              qgcPal.buttonText
            opacity:            0.8
            text:               qsTr("Verify the aircraft area is clear, keep the vehicle disarmed, then run the low-speed motor spool sequence before launch.")
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth * 0.5

            QGCLabel {
                text:           qsTr("Spin Power (%)")
                color:          qgcPal.buttonText
            }

            QGCSlider {
                Layout.fillWidth:   true
                from:               5
                to:                 15
                stepSize:           1
                enabled:            !motorSpoolController.running
                value:              motorSpoolController.spinPowerPercent
                onMoved:            motorSpoolController.spinPowerPercent = Math.round(value)
                onValueChanged: {
                    if (pressed) {
                        motorSpoolController.spinPowerPercent = Math.round(value)
                    }
                }
            }

            QGCLabel {
                text:           qsTr("%1%").arg(motorSpoolController.spinPowerPercent)
                color:          qgcPal.buttonText
            }
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth * 0.6

            QGCButton {
                Layout.fillWidth:   true
                enabled:            motorSpoolController.canStart
                text:               motorSpoolController.buttonText
                onClicked:          motorSpoolController.startSequence()
            }

            QGCButton {
                visible:            motorSpoolController.canAbort
                text:               qsTr("Abort")
                onClicked:          motorSpoolController.abortSequence()
            }
        }
    }
}
