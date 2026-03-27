/****************************************************************************
 *
 * (c) 2009-2024 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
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
    width:      ScreenTools.defaultFontPixelWidth * 54
    height:     Math.min(parent ? parent.height - (ScreenTools.defaultFontPixelHeight * 3) : implicitHeight,
                         contentLayout.implicitHeight + (_margins * 2))
    radius:     ScreenTools.defaultFontPixelWidth / 2
    color:      qgcPal.window
    visible:    false

    property var guidedController

    property var _activeVehicle:         QGroundControl.multiVehicleManager.activeVehicle
    property var _flyViewSettings:       QGroundControl.settingsManager.flyViewSettings
    property var _unitsConversion:       QGroundControl.unitsConversion
    property real _margins:              ScreenTools.defaultFontPixelWidth / 2
    readonly property real _deliveryAltitudeValue: parseFloat(dispatchController.deliveryAltitudeText)
    readonly property bool _isLandedDelivery: !isNaN(_deliveryAltitudeValue) && _deliveryAltitudeValue <= 0
    readonly property bool _automaticModeAvailable: !_isLandedDelivery || dispatchController.landedAutomaticAvailable
    readonly property var _payloadActionOptions: {
        const options = [
            { text: qsTr("None"), value: DispatchController.PayloadNone },
        ]
        if (dispatchController.hasGripper) {
            options.push({ text: qsTr("Gripper Release"), value: DispatchController.PayloadGripperRelease })
            options.push({ text: qsTr("Gripper Grab"), value: DispatchController.PayloadGripperGrab })
        }
        options.push({ text: qsTr("Relay On"), value: DispatchController.PayloadRelayOn })
        options.push({ text: qsTr("Relay Off"), value: DispatchController.PayloadRelayOff })
        options.push({ text: qsTr("Relay Toggle"), value: DispatchController.PayloadRelayToggle })
        options.push({ text: qsTr("Servo Set PWM"), value: DispatchController.PayloadServoSetPwm })
        return options
    }

    function _payloadActionIndex(actionValue) {
        for (let i = 0; i < _payloadActionOptions.length; i++) {
            if (_payloadActionOptions[i].value === actionValue) {
                return i
            }
        }
        return 0
    }

    function _executionButtonColor(selected, enabled) {
        if (!enabled) {
            return Qt.rgba(1, 1, 1, 0.08)
        }
        return selected ? qgcPal.primaryButton : Qt.rgba(1, 1, 1, 0.06)
    }

    function _executionTextColor(selected, enabled) {
        if (!enabled) {
            return qgcPal.text
        }
        return selected ? qgcPal.buttonHighlightText : qgcPal.text
    }

    function _syncAutomaticExecutionMode() {
        if (_isLandedDelivery && !_automaticModeAvailable && dispatchController.automaticExecution) {
            dispatchController.automaticExecution = false
        }
    }

    function _defaultAltitudeMeters() {
        const minimumAltitudeMeters = Number(_unitsConversion.appSettingsVerticalDistanceUnitsToMeters(_flyViewSettings.guidedMinimumAltitude.value))
        if (_activeVehicle && _activeVehicle.altitudeRelative && !isNaN(_activeVehicle.altitudeRelative.rawValue)) {
            return Math.max(Number(_activeVehicle.altitudeRelative.rawValue), minimumAltitudeMeters)
        }

        return minimumAltitudeMeters
    }

    function openDialog(initialCoordinate, defaultTransitAltitudeMeters, defaultDeliveryAltitudeMeters) {
        const transitAltitudeMeters = isNaN(defaultTransitAltitudeMeters) ? _defaultAltitudeMeters() : Number(defaultTransitAltitudeMeters)
        const deliveryAltitudeMeters = isNaN(defaultDeliveryAltitudeMeters) ? transitAltitudeMeters : Number(defaultDeliveryAltitudeMeters)
        dispatchController.reset(initialCoordinate, transitAltitudeMeters, deliveryAltitudeMeters)
        _syncAutomaticExecutionMode()
        visible = true
        confirmSlider.focus = !dispatchController.sessionActive
    }

    function closeDialog(keepSession) {
        visible = false
        if (!keepSession && !dispatchController.sessionActive) {
            dispatchController.clear()
        }
    }

    DispatchController {
        id:                     dispatchController
        activeVehicle:          _activeVehicle
        hasActiveVehicle:       !!_activeVehicle
        actionAvailable:        guidedController ? guidedController.showDispatch : false
        missionAvailable:       guidedController && guidedController.missionController ? guidedController.missionController.containsItems : false
        vehicleCoordinate:      (_activeVehicle && _activeVehicle.coordinate && _activeVehicle.coordinate.isValid) ? _activeVehicle.coordinate : QtPositioning.coordinate()
        homePosition:           _activeVehicle ? _activeVehicle.homePosition : QtPositioning.coordinate()
        currentAltitudeMeters:  (_activeVehicle && _activeVehicle.altitudeRelative && !isNaN(_activeVehicle.altitudeRelative.rawValue)) ? _activeVehicle.altitudeRelative.rawValue : NaN
        minAltitudeAppUnits:    _flyViewSettings.guidedMinimumAltitude.value
        maxAltitudeAppUnits:    _flyViewSettings.guidedMaximumAltitude.value
        maxDistanceMeters:      _flyViewSettings.maxGoToLocationDistance.rawValue
        vehicleFlying:          _activeVehicle ? _activeVehicle.flying : false
        supportsSmartRTL:       _activeVehicle ? _activeVehicle.supportsSmartRTL : false
        hasGripper:             _activeVehicle ? _activeVehicle.hasGripper : false
    }

    Component.onCompleted: {
        if (guidedController) {
            guidedController.dispatchDialog = _root
        }
    }

    onGuidedControllerChanged: {
        if (guidedController) {
            guidedController.dispatchDialog = _root
        }
    }

    Connections {
        target: guidedController
        ignoreUnknownSignals: true

        function onShowDispatchChanged() {
            if (_root.visible && guidedController && !guidedController.showDispatch) {
                _root.closeDialog(true /* keepSession */)
            }
        }
    }

    Connections {
        target: QGroundControl.multiVehicleManager
        ignoreUnknownSignals: true

        function onActiveVehicleChanged() {
            if (_root.visible) {
                _root.closeDialog(true /* keepSession */)
            }
        }
    }

    Connections {
        target: dispatchController
        ignoreUnknownSignals: true

        function onDeliveryAltitudeTextChanged() {
            _syncAutomaticExecutionMode()
        }

        function onStateChanged() {
            _syncAutomaticExecutionMode()
        }
    }

    QGCPalette {
        id: qgcPal
    }

    ColumnLayout {
        id:                 contentLayout
        anchors.fill:       parent
        anchors.margins:    _margins
        spacing:            _margins

        QGCLabel {
            Layout.fillWidth:       true
            text:                   guidedController ? guidedController.dispatchTitle : qsTr("Dispatch")
            horizontalAlignment:    Text.AlignHCenter
            font.pointSize:         ScreenTools.defaultFontPointSize
            font.bold:              true
        }

        QGCLabel {
            Layout.fillWidth:       true
            text:                   qsTr("Build a temporary onboard delivery mission so the aircraft keeps the movement sequence even if the GCS link drops.")
            wrapMode:               Text.WordWrap
            horizontalAlignment:    Text.AlignHCenter
            font.pointSize:         ScreenTools.smallFontPointSize
            opacity:                0.82
        }

        ScrollView {
            Layout.fillWidth:   true
            Layout.fillHeight:  true
            clip:               true

            ColumnLayout {
                width:          _root.width - (_margins * 3)
                spacing:        ScreenTools.defaultFontPixelHeight * 0.5

                ColumnLayout {
                    visible:            !dispatchController.sessionActive
                    Layout.fillWidth:   true
                    spacing:            ScreenTools.defaultFontPixelHeight * 0.5

                    GridLayout {
                        Layout.fillWidth:   true
                        columns:            2
                        columnSpacing:      ScreenTools.defaultFontPixelWidth * 0.6
                        rowSpacing:         ScreenTools.defaultFontPixelHeight * 0.35

                        QGCLabel { text: qsTr("Paste lat,lon") }
                        QGCTextField {
                            Layout.fillWidth:   true
                            placeholderText:    qsTr("e.g. -1.292066,36.821946")
                            text:               dispatchController.pasteCoordinateText
                            onTextChanged:      dispatchController.pasteCoordinateText = text
                        }

                        QGCLabel { text: qsTr("Transit Alt (rel)") }
                        RowLayout {
                            Layout.fillWidth:   true
                            spacing:            ScreenTools.defaultFontPixelWidth * 0.4

                            QGCTextField {
                                Layout.fillWidth:   true
                                inputMethodHints:   Qt.ImhFormattedNumbersOnly
                                text:               dispatchController.transitAltitudeText
                                onTextChanged:      dispatchController.transitAltitudeText = text
                            }

                            QGCLabel { text: _unitsConversion.appSettingsVerticalDistanceUnitsString }
                        }

                        QGCLabel { text: qsTr("Latitude") }
                        QGCTextField {
                            Layout.fillWidth:   true
                            inputMethodHints:   Qt.ImhFormattedNumbersOnly
                            text:               dispatchController.latitudeText
                            onTextChanged:      dispatchController.latitudeText = text
                        }

                        QGCLabel { text: qsTr("Longitude") }
                        QGCTextField {
                            Layout.fillWidth:   true
                            inputMethodHints:   Qt.ImhFormattedNumbersOnly
                            text:               dispatchController.longitudeText
                            onTextChanged:      dispatchController.longitudeText = text
                        }

                        QGCLabel { text: qsTr("Delivery Alt (rel)") }
                        RowLayout {
                            Layout.fillWidth:   true
                            spacing:            ScreenTools.defaultFontPixelWidth * 0.4

                            QGCTextField {
                                Layout.fillWidth:   true
                                inputMethodHints:   Qt.ImhFormattedNumbersOnly
                                text:               dispatchController.deliveryAltitudeText
                                onTextChanged:      dispatchController.deliveryAltitudeText = text
                            }

                            QGCLabel { text: _unitsConversion.appSettingsVerticalDistanceUnitsString }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth:   true
                        implicitHeight:     dispatchSummaryLayout.implicitHeight + (ScreenTools.defaultFontPixelHeight * 0.7)
                        radius:             ScreenTools.defaultFontPixelWidth * 0.35
                        color:              Qt.rgba(1, 1, 1, 0.05)
                        border.width:       1
                        border.color:       Qt.rgba(1, 1, 1, 0.10)

                        GridLayout {
                            id:                 dispatchSummaryLayout
                            anchors.fill:       parent
                            anchors.margins:    ScreenTools.defaultFontPixelHeight * 0.35
                            columns:            2
                            columnSpacing:      ScreenTools.defaultFontPixelWidth * 0.75
                            rowSpacing:         ScreenTools.defaultFontPixelHeight * 0.4

                            QGCLabel { text: qsTr("Distance") }
                            QGCLabel { text: dispatchController.formattedDistance }

                            QGCLabel { text: qsTr("Current Alt (rel)") }
                            QGCLabel { text: qsTr("%1 %2").arg(dispatchController.currentAltitudeDisplay).arg(_unitsConversion.appSettingsVerticalDistanceUnitsString) }

                            QGCLabel { text: qsTr("Reference") }
                            QGCLabel {
                                Layout.fillWidth:   true
                                wrapMode:           Text.WordWrap
                                text:               qsTr("Altitude values are relative to home.")
                            }
                        }
                    }

                    QGCLabel {
                        Layout.fillWidth:       true
                        text:                   qsTr("Payload Action")
                        font.bold:              true
                    }

                    QGCComboBox {
                        id:                 payloadActionCombo
                        Layout.fillWidth:   true
                        model:              _payloadActionOptions.map(function(option) { return option.text })
                        currentIndex:       _payloadActionIndex(dispatchController.payloadAction)
                        onActivated: (index) => dispatchController.payloadAction = _payloadActionOptions[index].value
                    }

                    GridLayout {
                        Layout.fillWidth:   true
                        columns:            2
                        visible:            dispatchController.payloadAction === DispatchController.PayloadRelayOn ||
                                            dispatchController.payloadAction === DispatchController.PayloadRelayOff ||
                                            dispatchController.payloadAction === DispatchController.PayloadRelayToggle ||
                                            dispatchController.payloadAction === DispatchController.PayloadServoSetPwm
                        columnSpacing:      ScreenTools.defaultFontPixelWidth * 0.6
                        rowSpacing:         ScreenTools.defaultFontPixelHeight * 0.35

                        QGCLabel {
                            visible:    dispatchController.payloadAction === DispatchController.PayloadRelayOn ||
                                        dispatchController.payloadAction === DispatchController.PayloadRelayOff ||
                                        dispatchController.payloadAction === DispatchController.PayloadRelayToggle
                            text:       qsTr("Relay Index")
                        }
                        QGCTextField {
                            visible:            dispatchController.payloadAction === DispatchController.PayloadRelayOn ||
                                                dispatchController.payloadAction === DispatchController.PayloadRelayOff ||
                                                dispatchController.payloadAction === DispatchController.PayloadRelayToggle
                            Layout.fillWidth:   true
                            inputMethodHints:   Qt.ImhDigitsOnly
                            text:               dispatchController.relayIndexText
                            onTextChanged:      dispatchController.relayIndexText = text
                        }

                        QGCLabel {
                            visible:    dispatchController.payloadAction === DispatchController.PayloadServoSetPwm
                            text:       qsTr("Servo Output")
                        }
                        QGCTextField {
                            visible:            dispatchController.payloadAction === DispatchController.PayloadServoSetPwm
                            Layout.fillWidth:   true
                            inputMethodHints:   Qt.ImhDigitsOnly
                            text:               dispatchController.servoNumberText
                            onTextChanged:      dispatchController.servoNumberText = text
                        }

                        QGCLabel {
                            visible:    dispatchController.payloadAction === DispatchController.PayloadServoSetPwm
                            text:       qsTr("PWM")
                        }
                        QGCTextField {
                            visible:            dispatchController.payloadAction === DispatchController.PayloadServoSetPwm
                            Layout.fillWidth:   true
                            inputMethodHints:   Qt.ImhDigitsOnly
                            text:               dispatchController.servoPwmText
                            onTextChanged:      dispatchController.servoPwmText = text
                        }
                    }

                    QGCLabel {
                        Layout.fillWidth:       true
                        text:                   qsTr("Execution Mode")
                        font.bold:              true
                    }

                    RowLayout {
                        Layout.fillWidth:   true
                        spacing:            ScreenTools.defaultFontPixelWidth * 0.5

                        Rectangle {
                            Layout.fillWidth:   true
                            implicitHeight:     ScreenTools.defaultFontPixelHeight * 2.2
                            radius:             ScreenTools.defaultFontPixelHeight * 0.35
                            color:              _executionButtonColor(!dispatchController.automaticExecution, true)
                            border.color:       Qt.rgba(1, 1, 1, 0.12)
                            border.width:       1

                            QGCLabel {
                                anchors.centerIn:   parent
                                text:               qsTr("Confirm at destination")
                                color:              _executionTextColor(!dispatchController.automaticExecution, true)
                                font.pointSize:     ScreenTools.smallFontPointSize
                            }

                            QGCMouseArea {
                                fillItem:   parent
                                onClicked:  dispatchController.automaticExecution = false
                            }
                        }

                        Rectangle {
                            Layout.fillWidth:   true
                            implicitHeight:     ScreenTools.defaultFontPixelHeight * 2.2
                            radius:             ScreenTools.defaultFontPixelHeight * 0.35
                            color:              _executionButtonColor(dispatchController.automaticExecution, _automaticModeAvailable)
                            border.color:       Qt.rgba(1, 1, 1, 0.12)
                            border.width:       1
                            opacity:            _automaticModeAvailable ? 1 : 0.55

                            QGCLabel {
                                anchors.centerIn:   parent
                                text:               qsTr("Automatic")
                                color:              _executionTextColor(dispatchController.automaticExecution, _automaticModeAvailable)
                                font.pointSize:     ScreenTools.smallFontPointSize
                            }

                            QGCMouseArea {
                                fillItem:   parent
                                enabled:    _automaticModeAvailable
                                onClicked:  dispatchController.automaticExecution = true
                            }
                        }
                    }

                    QGCLabel {
                        Layout.fillWidth:       true
                        visible:                _isLandedDelivery && !_automaticModeAvailable
                        wrapMode:               Text.WordWrap
                        color:                  qgcPal.warningText
                        text:                   qsTr("Automatic landed delivery is only available when continue-after-land is enabled on the vehicle.")
                        font.pointSize:         ScreenTools.smallFontPointSize
                    }

                    QGCLabel {
                        Layout.fillWidth:       true
                        text:                   qsTr("Return After Delivery")
                        font.bold:              true
                    }

                    RowLayout {
                        Layout.fillWidth:   true
                        spacing:            ScreenTools.defaultFontPixelWidth * 0.5

                        Rectangle {
                            Layout.fillWidth:   true
                            implicitHeight:     ScreenTools.defaultFontPixelHeight * 2.2
                            radius:             ScreenTools.defaultFontPixelHeight * 0.35
                            color:              _executionButtonColor(dispatchController.returnAfterDelivery, true)
                            border.color:       Qt.rgba(1, 1, 1, 0.12)
                            border.width:       1

                            QGCLabel {
                                anchors.centerIn:   parent
                                text:               qsTr("Return")
                                color:              _executionTextColor(dispatchController.returnAfterDelivery, true)
                            }

                            QGCMouseArea {
                                fillItem:   parent
                                onClicked:  dispatchController.returnAfterDelivery = true
                            }
                        }

                        Rectangle {
                            Layout.fillWidth:   true
                            implicitHeight:     ScreenTools.defaultFontPixelHeight * 2.2
                            radius:             ScreenTools.defaultFontPixelHeight * 0.35
                            color:              _executionButtonColor(!dispatchController.returnAfterDelivery, true)
                            border.color:       Qt.rgba(1, 1, 1, 0.12)
                            border.width:       1

                            QGCLabel {
                                anchors.centerIn:   parent
                                text:               qsTr("Stay")
                                color:              _executionTextColor(!dispatchController.returnAfterDelivery, true)
                            }

                            QGCMouseArea {
                                fillItem:   parent
                                onClicked:  dispatchController.returnAfterDelivery = false
                            }
                        }
                    }

                    QGCCheckBox {
                        Layout.fillWidth:   true
                        visible:            dispatchController.supportsSmartRTL
                        text:               qsTr("Prefer Smart RTL for manual abort/return")
                        checked:            dispatchController.preferSmartRTL
                        onClicked:          dispatchController.preferSmartRTL = checked
                    }

                    QGCCheckBox {
                        Layout.fillWidth:   true
                        visible:            dispatchController.missionAvailable
                        text:               qsTr("Replace the current onboard mission with this Dispatch plan")
                        checked:            dispatchController.replaceMissionConfirmed
                        onClicked:          dispatchController.replaceMissionConfirmed = checked
                    }

                    QGCLabel {
                        Layout.fillWidth:       true
                        text:                   dispatchController.validationMessage
                        wrapMode:               Text.WordWrap
                        color:                  dispatchController.requestReady ? qgcPal.text : qgcPal.warningText
                        font.pointSize:         ScreenTools.smallFontPointSize
                    }
                }

                ColumnLayout {
                    visible:            dispatchController.sessionActive
                    Layout.fillWidth:   true
                    spacing:            ScreenTools.defaultFontPixelHeight * 0.45
                    
                    Rectangle {
                        Layout.fillWidth:   true
                        implicitHeight:     sessionStatusLayout.implicitHeight + (ScreenTools.defaultFontPixelHeight * 0.9)
                        radius:             ScreenTools.defaultFontPixelWidth * 0.35
                        color:              Qt.rgba(1, 1, 1, 0.05)
                        border.width:       1
                        border.color:       Qt.rgba(1, 1, 1, 0.10)

                        ColumnLayout {
                            id:                 sessionStatusLayout
                            anchors.fill:       parent
                            anchors.margins:    ScreenTools.defaultFontPixelHeight * 0.45
                            spacing:            ScreenTools.defaultFontPixelHeight * 0.25

                            QGCLabel {
                                Layout.fillWidth:   true
                                text:               dispatchController.sessionTitle
                                font.bold:          true
                                horizontalAlignment: Text.AlignHCenter
                            }

                            QGCLabel {
                                Layout.fillWidth:   true
                                text:               dispatchController.sessionMessage
                                wrapMode:           Text.WordWrap
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }

                    QGCLabel {
                        Layout.fillWidth:       true
                        visible:                dispatchController.awaitingPayloadConfirmation
                        text:                   qsTr("Vehicle is holding for payload authorization at the destination.")
                        wrapMode:               Text.WordWrap
                        horizontalAlignment:    Text.AlignHCenter
                        font.pointSize:         ScreenTools.smallFontPointSize
                    }

                    QGCLabel {
                        Layout.fillWidth:       true
                        visible:                dispatchController.awaitingManualReturn
                        text:                   qsTr("Dispatch landed at destination. Start return when you are ready, or finish the session.")
                        wrapMode:               Text.WordWrap
                        horizontalAlignment:    Text.AlignHCenter
                        font.pointSize:         ScreenTools.smallFontPointSize
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth
            visible:            !dispatchController.sessionActive

            SliderSwitch {
                id:                 confirmSlider
                confirmText:        ScreenTools.isMobile ? qsTr("Slide to dispatch") : qsTr("Slide or hold spacebar")
                Layout.fillWidth:   true
                enabled:            dispatchController.requestReady
                opacity:            enabled ? 1 : 0.55

                onAccept: {
                    dispatchController.beginDispatch()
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
                    onClicked:  _root.closeDialog(false /* keepSession */)
                }
            }
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth * 0.6
            visible:            dispatchController.sessionActive

            QGCButton {
                Layout.fillWidth:   true
                visible:            dispatchController.awaitingPayloadConfirmation
                text:               qsTr("Confirm Payload")
                onClicked:          dispatchController.confirmPayloadAction()
            }

            QGCButton {
                Layout.fillWidth:   true
                visible:            dispatchController.awaitingManualReturn
                text:               qsTr("Start Return")
                onClicked:          dispatchController.startManualReturn()
            }

            QGCButton {
                Layout.fillWidth:   true
                visible:            !dispatchController.awaitingManualReturn && dispatchController.canAbortSession
                text:               dispatchController.awaitingPayloadConfirmation ? qsTr("Abort / Return") : qsTr("Abort")
                onClicked:          dispatchController.abortCurrentStage()
            }

            QGCButton {
                Layout.fillWidth:   true
                visible:            dispatchController.awaitingManualReturn
                text:               qsTr("Finish")
                onClicked: {
                    dispatchController.finishManualReturn()
                    _root.closeDialog(true /* keepSession */)
                }
            }
        }
    }
}
