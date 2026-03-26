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
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.Controllers
import QGroundControl.Palette
import QGroundControl.ScreenTools

Rectangle {
    id:         _root
    width:      ScreenTools.defaultFontPixelWidth * 42
    height:     mainLayout.implicitHeight + (_margins * 2)
    radius:     ScreenTools.defaultFontPixelWidth / 2
    color:      qgcPal.window
    visible:    false

    property var guidedController
    property var mapIndicator

    property var _activeVehicle:         QGroundControl.multiVehicleManager.activeVehicle
    property var _flyViewSettings:       QGroundControl.settingsManager.flyViewSettings
    property var _unitsConversion:       QGroundControl.unitsConversion
    property real _margins:              ScreenTools.defaultFontPixelWidth / 2

    PreciseGotoController {
        id:                     preciseGotoController
        hasActiveVehicle:       !!_activeVehicle
        actionAvailable:        guidedController ? guidedController.showPreciseGotoLocation : false
        vehicleCoordinate:      (_activeVehicle && _activeVehicle.coordinate && _activeVehicle.coordinate.isValid) ? _activeVehicle.coordinate : QtPositioning.coordinate()
        homePosition:           _activeVehicle ? _activeVehicle.homePosition : QtPositioning.coordinate()
        currentAltitudeMeters:  (_activeVehicle && _activeVehicle.altitudeRelative && !isNaN(_activeVehicle.altitudeRelative.rawValue)) ? _activeVehicle.altitudeRelative.rawValue : NaN
        minAltitudeAppUnits:    _flyViewSettings.guidedMinimumAltitude.value
        maxAltitudeAppUnits:    _flyViewSettings.guidedMaximumAltitude.value
        maxDistanceMeters:      _flyViewSettings.maxGoToLocationDistance.rawValue
    }

    Component.onCompleted: {
        if (guidedController) {
            guidedController.preciseGotoDialog = _root
        }
    }

    onGuidedControllerChanged: {
        if (guidedController) {
            guidedController.preciseGotoDialog = _root
        }
    }

    onVisibleChanged: {
        if (visible) {
            confirmSlider.focus = true
            _syncMapIndicatorPreview()
        }
    }

    Connections {
        target: guidedController
        ignoreUnknownSignals: true

        function onShowPreciseGotoLocationChanged() {
            if (_root.visible && guidedController && !guidedController.showPreciseGotoLocation) {
                _root.closeDialog(false /* commitIndicator */)
            }
        }
    }

    Connections {
        target: QGroundControl.multiVehicleManager
        ignoreUnknownSignals: true

        function onActiveVehicleChanged() {
            if (_root.visible) {
                _root.closeDialog(false /* commitIndicator */)
            }
        }
    }

    function _defaultAltitudeMeters() {
        if (_activeVehicle && _activeVehicle.altitudeRelative && !isNaN(_activeVehicle.altitudeRelative.rawValue)) {
            return Number(_activeVehicle.altitudeRelative.rawValue)
        }

        return Number(_unitsConversion.appSettingsVerticalDistanceUnitsToMeters(_flyViewSettings.guidedMinimumAltitude.value))
    }

    function _syncMapIndicatorPreview() {
        if (mapIndicator && preciseGotoController.coordinateValid) {
            mapIndicator.show(preciseGotoController.targetCoordinate)
        }
    }

    function openDialog(initialCoordinate, indicator, initialTargetAltitudeMeters) {
        mapIndicator = indicator
        const defaultAltitudeMeters = isNaN(initialTargetAltitudeMeters) ? _defaultAltitudeMeters() : Number(initialTargetAltitudeMeters)
        preciseGotoController.reset(initialCoordinate, defaultAltitudeMeters)

        if (mapIndicator && preciseGotoController.coordinateValid) {
            mapIndicator.show(preciseGotoController.targetCoordinate)
        }

        visible = true
    }

    function closeDialog(commitIndicator) {
        if (mapIndicator) {
            if (commitIndicator) {
                mapIndicator.actionConfirmed()
            } else {
                mapIndicator.actionCancelled()
            }
            mapIndicator = undefined
        }
        preciseGotoController.clear()
        visible = false
    }

    Connections {
        target:                 preciseGotoController
        ignoreUnknownSignals:   true

        function onStateChanged() {
            if (_root.visible) {
                _syncMapIndicatorPreview()
            }
        }
    }

    QGCPalette {
        id: qgcPal
    }

    ColumnLayout {
        id:                 mainLayout
        anchors.centerIn:   parent
        width:              parent.width - (_margins * 2)
        spacing:            _margins

        QGCLabel {
            Layout.fillWidth:       true
            text:                   guidedController ? guidedController.preciseGotoTitle : qsTr("Go to Coordinate")
            horizontalAlignment:    Text.AlignHCenter
            font.pointSize:         ScreenTools.defaultFontPointSize
            font.bold:              true
        }

        QGCLabel {
            Layout.fillWidth:       true
            text:                   qsTr("Enter decimal latitude, longitude, and the target altitude relative to home. The vehicle will climb to the target altitude before proceeding if needed.")
            wrapMode:               Text.WordWrap
            horizontalAlignment:    Text.AlignHCenter
            font.pointSize:         ScreenTools.smallFontPointSize
            color:                  qgcPal.text
            opacity:                0.82
        }

        GridLayout {
            Layout.fillWidth:   true
            columns:            2
            columnSpacing:      ScreenTools.defaultFontPixelWidth * 0.6
            rowSpacing:         ScreenTools.defaultFontPixelHeight * 0.35

            QGCLabel { text: qsTr("Paste lat,lon") }
            QGCTextField {
                id:                 pasteField
                Layout.fillWidth:   true
                placeholderText:    qsTr("e.g. -1.292066,36.821946")
                text:               preciseGotoController.pasteCoordinateText
                onTextChanged:      preciseGotoController.pasteCoordinateText = text
            }

            QGCLabel { text: qsTr("Target Alt (rel)") }
            RowLayout {
                Layout.fillWidth:   true
                spacing:            ScreenTools.defaultFontPixelWidth * 0.4

                QGCTextField {
                    id:                 altitudeField
                    Layout.fillWidth:   true
                    inputMethodHints:   Qt.ImhFormattedNumbersOnly
                    text:               preciseGotoController.altitudeText
                    onTextChanged:      preciseGotoController.altitudeText = text
                }

                QGCLabel {
                    text: _unitsConversion.appSettingsVerticalDistanceUnitsString
                }
            }

            QGCLabel { text: qsTr("Latitude") }
            QGCTextField {
                id:                 latitudeField
                Layout.fillWidth:   true
                inputMethodHints:   Qt.ImhFormattedNumbersOnly
                text:               preciseGotoController.latitudeText
                onTextChanged:      preciseGotoController.latitudeText = text
            }

            QGCLabel { text: qsTr("Longitude") }
            QGCTextField {
                id:                 longitudeField
                Layout.fillWidth:   true
                inputMethodHints:   Qt.ImhFormattedNumbersOnly
                text:               preciseGotoController.longitudeText
                onTextChanged:      preciseGotoController.longitudeText = text
            }
        }

        Rectangle {
            Layout.fillWidth:   true
            radius:             ScreenTools.defaultFontPixelWidth * 0.35
            color:              Qt.rgba(1, 1, 1, 0.05)
            border.width:       1
            border.color:       Qt.rgba(1, 1, 1, 0.10)
            implicitHeight:     infoColumn.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.6

            ColumnLayout {
                id:                 infoColumn
                anchors.fill:       parent
                anchors.margins:    ScreenTools.defaultFontPixelHeight * 0.3
                spacing:            ScreenTools.defaultFontPixelHeight * 0.15

                QGCLabel {
                    Layout.fillWidth:       true
                    text:                   preciseGotoController.coordinateValid && preciseGotoController.vehicleCoordinateValid ? qsTr("Distance: %1").arg(preciseGotoController.formattedDistance) : qsTr("Distance: --")
                    font.pointSize:         ScreenTools.smallFontPointSize
                }

                QGCLabel {
                    Layout.fillWidth:       true
                    text:                   qsTr("Current Alt (rel): %1").arg(preciseGotoController.currentAltitudeDisplay)
                    font.pointSize:         ScreenTools.smallFontPointSize
                }

                QGCLabel {
                    Layout.fillWidth:       true
                    text:                   qsTr("Reference: altitude is relative to home.")
                    font.pointSize:         ScreenTools.smallFontPointSize
                    opacity:                0.8
                }
            }
        }

        QGCLabel {
            Layout.fillWidth:       true
            text:                   preciseGotoController.validationMessage.length ? preciseGotoController.validationMessage : qsTr("Ready to send.")
            wrapMode:               Text.WordWrap
            color:                  preciseGotoController.validationMessage.length ? qgcPal.warningText : qgcPal.text
            horizontalAlignment:    Text.AlignHCenter
            font.pointSize:         ScreenTools.smallFontPointSize
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth

            SliderSwitch {
                id:                 confirmSlider
                confirmText:        ScreenTools.isMobile ? qsTr("Slide to send") : qsTr("Slide or hold spacebar")
                Layout.fillWidth:   true
                enabled:            preciseGotoController.commandReady
                opacity:            enabled ? 1 : 0.55

                onAccept: {
                    if (guidedController && guidedController.executePreciseGoto(preciseGotoController.targetCoordinate, preciseGotoController.targetAltitudeMeters)) {
                        _root.closeDialog(true /* commitIndicator */)
                    }
                }
            }

            Rectangle {
                height: confirmSlider.height * 0.75
                width:  height
                radius: height / 2
                color:  qgcPal.primaryButton

                QGCColoredImage {
                    anchors.margins:    parent.height / 4
                    anchors.fill:       parent
                    source:             "/res/XDelete.svg"
                    fillMode:           Image.PreserveAspectFit
                    color:              qgcPal.text
                }

                QGCMouseArea {
                    fillItem:   parent
                    onClicked:  _root.closeDialog(false /* commitIndicator */)
                }
            }
        }
    }
}
