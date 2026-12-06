/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick

import QGroundControl
import QGroundControl.Controls
import QGroundControl.Vehicle

// Emergency rope cutter self-check. First click sends the winch's cutter check; second click confirms the
// winch reported it as passed. Hidden and passed when no serial winch is connected.
PreFlightCheckButton {
    name:                           qsTr("Cutter check")
    visible:                        _bridge
    manualText:                     _bridge ? qsTr("Check sent. Did the winch report the cutter as OK?") : ""
    telemetryFailure:               _bridge && !_sent
    telemetryTextFailure:           _data ? qsTr("Click to run the emergency cutter check.")
                                          : qsTr("No data from the winch, cannot run the cutter check.")
    allowTelemetryFailureOverride:  _data

    property var  _winch:   globals.activeVehicle ? globals.activeVehicle.winchController : null
    property bool _bridge:  _winch ? _winch.bridgeConnected : false
    property bool _data:    _bridge && _winch.winchConnected
    property bool _sent:    false

    onClicked: {
        if (_data && !_sent) {
            _winch.cutterCheck()
            // Let the base click handler finish first, so this click only starts the check
            Qt.callLater(function() { _sent = true })
        }
    }

    // Checklist reset (or un-confirming) means the check has to be run again
    on_ManualStateChanged: if (_manualState === _statePending) _sent = false

    onManualTextChanged: reset()
}
