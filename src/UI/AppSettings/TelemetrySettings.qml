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
import QtQuick.Dialogs
import QtQuick.Layouts

import QGroundControl
import QGroundControl.FactSystem
import QGroundControl.FactControls
import QGroundControl.Controls
import QGroundControl.ScreenTools
import QGroundControl.MultiVehicleManager
import QGroundControl.Palette

SettingsPage {
    property var    _settingsManager:           QGroundControl.settingsManager
    property var    _mavlinkSettings:           _settingsManager.mavlinkSettings
    property var    _appSettings:               _settingsManager.appSettings
    property bool   _disableAllDataPersistence: _appSettings.disableAllPersistence.rawValue
    property var    _activeVehicle:             QGroundControl.multiVehicleManager.activeVehicle
    property string _notConnectedStr:           qsTr("Not Connected")
    property bool   _isAPM:                     _activeVehicle ? _activeVehicle.apmFirmware : true
    property bool   _showAPMStreamRates:        QGroundControl.apmFirmwareSupported && _settingsManager.apmMavlinkStreamRateSettings.visible && _isAPM
    property var    _apmStartMavlinkStreams:    _mavlinkSettings.apmStartMavlinkStreams

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Ground Station")

        LabelledFactTextField {
            Layout.fillWidth:   true
            label:              qsTr("MAVLink System ID")
            fact:               _mavlinkSettings.gcsMavlinkSystemID
        }

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Emit heartbeat")
            fact:               _mavlinkSettings.sendGCSHeartbeat
        }
    }

    SettingsGroupLayout {
        id:                 mavlink2SigningGroup
        Layout.fillWidth:   true
        heading:            qsTr("MAVLink 2 Signing")
        headingDescription: qsTr("Signing stops other radios and computers from commanding the vehicle. Nexus and the vehicle must use the same key.")
        visible:            _mavlink2SigningKey.visible

        property Fact   _mavlink2SigningKey:    _mavlinkSettings.mavlink2SigningKey
        property bool   _keySet:                _mavlink2SigningKey.rawValue !== ""
        property bool   _vehicleSigning:        _activeVehicle ? _activeVehicle.mavlinkSigning : false
        property bool   _adminUnlocked:         QGroundControl.adminUnlocked
        property string _newKey:                signingKeyField.text.trim()
        property bool   _newKeyValid:           _newKey.length >= 8 && _newKey !== _mavlink2SigningKey.rawValue
        property bool   _expectVehicleSigning:  false

        QGCPalette { id: signingPal; colorGroupEnabled: true }

        function _setError(text) {
            signingError.text = text
        }

        // Sends the change to the vehicle (signed with the current key), then switches Nexus over.
        function _applyKey(newKey, sendToVehicle) {
            _setError("")
            if (sendToVehicle) {
                if (!_activeVehicle) {
                    _setError(qsTr("The vehicle is not connected."))
                    return
                }
                var error = _activeVehicle.sendSigningKey(newKey)
                if (error !== "") {
                    _setError(error)
                    return
                }
                _expectVehicleSigning = newKey !== ""
                signingVerifyTimer.restart()
            }
            _mavlink2SigningKey.rawValue = newKey
            signingKeyField.text = ""
            if (!sendToVehicle) {
                mainWindow._showTransientTopMessage(qsTr("MAVLink Signing"),
                                                    newKey === "" ? qsTr("Signing turned off in Nexus.") : qsTr("New signing key saved in Nexus."),
                                                    4000, "success")
            }
        }

        // There is no acknowledgement for SETUP_SIGNING, so check the vehicle's heartbeats afterwards
        Timer {
            id:         signingVerifyTimer
            interval:   4000
            onTriggered: {
                var g = mavlink2SigningGroup
                if (_activeVehicle && g._vehicleSigning === g._expectVehicleSigning) {
                    mainWindow._showTransientTopMessage(qsTr("MAVLink Signing"),
                                                        g._expectVehicleSigning ? qsTr("Vehicle is now signing with the new key.") : qsTr("Signing turned off on the vehicle and in Nexus."),
                                                        5000, "success")
                } else {
                    mainWindow._showTransientTopMessage(qsTr("MAVLink Signing"),
                                                        qsTr("Could not confirm the change on the vehicle. Check the vehicle is connected and its signing status below; if it no longer responds, connect over USB and send the key again."),
                                                        10000, "warning")
                }
            }
        }

        LabelledLabel {
            Layout.fillWidth:   true
            label:              qsTr("Nexus")
            labelText:          mavlink2SigningGroup._keySet ? qsTr("Key set, signing on") : qsTr("No key, signing off")
        }

        LabelledLabel {
            Layout.fillWidth:   true
            label:              qsTr("Vehicle")
            labelText:          _activeVehicle ? (mavlink2SigningGroup._vehicleSigning ? qsTr("Signing on") : qsTr("Signing off")) : _notConnectedStr
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth
            visible:            !mavlink2SigningGroup._adminUnlocked

            QGCLabel {
                Layout.fillWidth:   true
                wrapMode:           Text.WordWrap
                text:               qsTr("Sign in as admin to view or change the signing key.")
            }

            QGCButton {
                text:       qsTr("Admin Sign In")
                onClicked:  mainWindow.requireAdmin(function() {})
            }
        }

        ColumnLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelHeight / 2
            visible:            mavlink2SigningGroup._adminUnlocked

            // Don't leave a typed or revealed key behind when admin access is locked
            onVisibleChanged: {
                if (!visible) {
                    signingKeyField.text = ""
                    showKeyCheck.checked = false
                }
            }

            LabelledLabel {
                Layout.fillWidth:   true
                visible:            mavlink2SigningGroup._keySet
                label:              qsTr("Current key")
                labelText:          showKeyCheck.checked ? mavlink2SigningGroup._mavlink2SigningKey.rawValue : "•".repeat(12)
            }

            RowLayout {
                Layout.fillWidth:   true
                spacing:            ScreenTools.defaultFontPixelWidth

                QGCTextField {
                    id:                     signingKeyField
                    Layout.fillWidth:       true
                    Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 34
                    echoMode:               showKeyCheck.checked ? TextInput.Normal : TextInput.Password
                    placeholderText:        mavlink2SigningGroup._keySet ? qsTr("New key") : qsTr("Enter or generate a key")
                    onTextChanged:          mavlink2SigningGroup._setError("")
                }

                QGCButton {
                    text:       qsTr("Generate")
                    onClicked: {
                        signingKeyField.text = QGroundControl.generateSigningKey()
                        showKeyCheck.checked = true
                    }
                }
            }

            QGCCheckBox {
                id:     showKeyCheck
                text:   qsTr("Show key")
            }

            QGCLabel {
                Layout.fillWidth:   true
                wrapMode:           Text.WordWrap
                font.pointSize:     ScreenTools.smallFontPointSize
                text:               qsTr("Write the key down and keep it safe: any Nexus that flies this vehicle needs the same key. The key travels to the vehicle unencrypted, so send it over USB when you can. Keys must be at least 8 characters.")
            }

            Flow {
                Layout.fillWidth:   true
                spacing:            ScreenTools.defaultFontPixelWidth

                QGCButton {
                    text:       _activeVehicle ? qsTr("Send to Vehicle and Use") : qsTr("Save Key")
                    enabled:    mavlink2SigningGroup._newKeyValid
                    onClicked: {
                        var newKey = mavlink2SigningGroup._newKey
                        if (_activeVehicle) {
                            mainWindow.showMessageDialog(qsTr("Send Signing Key"),
                                                         qsTr("Send the new key to vehicle %1 and start using it in Nexus?\n\nAfter this the vehicle ignores any ground station without this key. Make sure you have written the key down.").arg(_activeVehicle.id),
                                                         Dialog.Ok | Dialog.Cancel,
                                                         function() { mavlink2SigningGroup._applyKey(newKey, true) })
                        } else {
                            mainWindow.showMessageDialog(qsTr("Save Signing Key"),
                                                         qsTr("No vehicle is connected, so the key is only saved in Nexus. Nexus will ignore vehicles that are not signing with this key, except over USB."),
                                                         Dialog.Ok | Dialog.Cancel,
                                                         function() { mavlink2SigningGroup._applyKey(newKey, false) })
                        }
                    }
                }

                QGCButton {
                    text:       qsTr("Use in Nexus Only")
                    visible:    _activeVehicle
                    enabled:    mavlink2SigningGroup._newKeyValid
                    onClicked: {
                        var newKey = mavlink2SigningGroup._newKey
                        mainWindow.showMessageDialog(qsTr("Use Key in Nexus Only"),
                                                     qsTr("Use this key in Nexus without sending it to the vehicle? Only do this if the vehicle already has this key."),
                                                     Dialog.Ok | Dialog.Cancel,
                                                     function() { mavlink2SigningGroup._applyKey(newKey, false) })
                    }
                }

                QGCButton {
                    text:       qsTr("Turn Signing Off")
                    enabled:    mavlink2SigningGroup._keySet || mavlink2SigningGroup._vehicleSigning
                    onClicked: {
                        if (_activeVehicle) {
                            mainWindow.showMessageDialog(qsTr("Turn Signing Off"),
                                                         qsTr("Turn signing off on vehicle %1 and in Nexus? Any ground station will then be able to command the vehicle.").arg(_activeVehicle.id),
                                                         Dialog.Ok | Dialog.Cancel,
                                                         function() { mavlink2SigningGroup._applyKey("", true) })
                        } else {
                            mainWindow.showMessageDialog(qsTr("Turn Signing Off"),
                                                         qsTr("No vehicle is connected, so signing is only turned off in Nexus. A vehicle that still has a key may ignore commands from Nexus except over USB."),
                                                         Dialog.Ok | Dialog.Cancel,
                                                         function() { mavlink2SigningGroup._applyKey("", false) })
                        }
                    }
                }
            }

            QGCLabel {
                id:                 signingError
                Layout.fillWidth:   true
                wrapMode:           Text.WordWrap
                color:              signingPal.warningText
                visible:            text !== ""
            }
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("MAVLink Forwarding")

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Enable")
            fact:               _mavlinkSettings.forwardMavlink
            visible:            fact.visible
        }

        LabelledFactTextField {
            Layout.fillWidth:           true
            textFieldPreferredWidth:    ScreenTools.defaultFontPixelWidth * 20
            label:                      qsTr("Host name")
            fact:                       _mavlinkSettings.forwardMavlinkHostName
            visible:                    fact.visible
            enabled:                    _mavlinkSettings.forwardMavlink.rawValue
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Logging")
        visible:            !_disableAllDataPersistence

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Save log after each flight")
            fact:               _telemetrySave
            visible:            fact.visible
            property Fact _telemetrySave: _mavlinkSettings.telemetrySave
        }

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Save logs even if vehicle was not armed")
            fact:               _telemetrySaveNotArmed
            visible:            fact.visible
            enabled:            _mavlinkSettings.telemetrySave.rawValue
            property Fact _telemetrySaveNotArmed: _mavlinkSettings.telemetrySaveNotArmed
        }

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Save CSV log of telemetry data")
            fact:               _saveCsvTelemetry
            visible:            fact.visible
            property Fact _saveCsvTelemetry: _mavlinkSettings.saveCsvTelemetry
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Stream Rates (ArduPilot Only)")
        visible:            _showAPMStreamRates

        QGCCheckBoxSlider {
            id:                 controllerByVehicleCheckBox
            Layout.fillWidth:   true
            text:               qsTr("Controlled By vehicle")
            checked:            !_apmStartMavlinkStreams.rawValue
            onClicked:          _apmStartMavlinkStreams.rawValue = !checked
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Raw Sensors")
            fact:               _settingsManager.apmMavlinkStreamRateSettings.streamRateRawSensors
            indexModel:         false
            enabled:            !controllerByVehicleCheckBox.checked
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Extended Status")
            fact:               _settingsManager.apmMavlinkStreamRateSettings.streamRateExtendedStatus
            indexModel:         false
            enabled:            !controllerByVehicleCheckBox.checked
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("RC Channels")
            fact:               _settingsManager.apmMavlinkStreamRateSettings.streamRateRCChannels
            indexModel:         false
            enabled:            !controllerByVehicleCheckBox.checked
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Position")
            fact:               _settingsManager.apmMavlinkStreamRateSettings.streamRatePosition
            indexModel:         false
            enabled:            !controllerByVehicleCheckBox.checked
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Extra 1")
            fact:               _settingsManager.apmMavlinkStreamRateSettings.streamRateExtra1
            indexModel:         false
            enabled:            !controllerByVehicleCheckBox.checked
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Extra 2")
            fact:               _settingsManager.apmMavlinkStreamRateSettings.streamRateExtra2
            indexModel:         false
            enabled:            !controllerByVehicleCheckBox.checked
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Extra 3")
            fact:               _settingsManager.apmMavlinkStreamRateSettings.streamRateExtra3
            indexModel:         false
            enabled:            !controllerByVehicleCheckBox.checked
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Link Status (Current Vehicle))")

        LabelledLabel {
            Layout.fillWidth:   true
            label:              qsTr("Total messages sent (computed)")
            labelText:          _activeVehicle ? _activeVehicle.mavlinkSentCount : _notConnectedStr
        }

        LabelledLabel {
            Layout.fillWidth:   true
            label:              qsTr("Total messages received")
            labelText:          _activeVehicle ? _activeVehicle.mavlinkReceivedCount : _notConnectedStr
        }

        LabelledLabel {
            Layout.fillWidth:   true
            label:              qsTr("Total message loss")
            labelText:          _activeVehicle ? _activeVehicle.mavlinkLossCount : _notConnectedStr
        }

        LabelledLabel {
            Layout.fillWidth:   true
            label:              qsTr("Loss rate:")
            labelText:          _activeVehicle ? _activeVehicle.mavlinkLossPercent.toFixed(0) + '%' : _notConnectedStr
        }

        LabelledLabel {
            Layout.fillWidth:   true
            label:              qsTr("Signing:")
            labelText:          _activeVehicle ? (_activeVehicle.mavlinkSigning ? "On" : "Off") : _notConnectedStr
        }
    }
}
