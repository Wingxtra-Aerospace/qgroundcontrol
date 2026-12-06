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

// Serial winch status preflight check. Only shown (and only required) while the winch bridge is connected;
// otherwise it is hidden and counts as passed so it never blocks vehicles without a winch.
PreFlightCheckButton {
    name:                           qsTr("Winch status")
    visible:                        _bridge
    manualText:                     _bridge ? qsTr("Hook latched, rope clear of props and landing gear?") : ""
    telemetryFailure:               _problem !== ""
    telemetryTextFailure:           _problem
    allowTelemetryFailureOverride:  !_hardFailure

    property var  _winch:       globals.activeVehicle ? globals.activeVehicle.winchController : null
    property bool _bridge:      _winch ? _winch.bridgeConnected : false
    property bool _data:        _bridge && _winch.winchConnected

    // Faults that must be fixed before flight
    property string _hardProblem: {
        if (!_bridge) {
            return ""
        }
        if (!_data) {
            return qsTr("No data from the winch. Check its serial cable and power.")
        }
        if (_winch.statusFault) {
            return qsTr("Winch fault: %1.").arg(_winch.statusText)
        }
        if (_winch.motorFault) {
            return qsTr("Winch motor fault: %1.").arg(_winch.motorStatusText)
        }
        return ""
    }
    property bool _hardFailure: _hardProblem !== ""

    // Warnings the pilot may click past
    property string _softProblem: {
        if (!_data) {
            return ""
        }
        var list = []
        if (_winch.status !== 2 || _winch.ropeLength > 0.1) {
            list.push(qsTr("hook is not fully raised (%1 m out)").arg(_winch.ropeLength.toFixed(2)))
        }
        if (!_winch.rangefinderOk) {
            list.push(qsTr("no rangefinder reading"))
        }
        return list.length ? qsTr("Warning - %1. Click to continue anyway.").arg(list.join(", ")) : ""
    }

    property string _problem: _hardFailure ? _hardProblem : _softProblem

    // The bridge can connect or drop after the checklist is built: start the check over when it does
    onManualTextChanged: reset()
}
