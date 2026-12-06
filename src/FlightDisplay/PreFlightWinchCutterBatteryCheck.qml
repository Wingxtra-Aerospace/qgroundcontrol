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

// Emergency rope cutter battery. The cutter is the way out of an entanglement, so a missing or faulty
// cutter battery blocks the checklist. Hidden and passed when no serial winch is connected.
PreFlightCheckButton {
    name:                           qsTr("Cutter battery")
    visible:                        _bridge
    telemetryFailure:               _data && !_winch.cutterBatteryOk
    telemetryTextFailure:           _data ? qsTr("Cutter battery %1 (%2 V). The emergency cutter will not work.")
                                                .arg(_winch.cutterBatteryText.toLowerCase())
                                                .arg(_winch.cutterBatteryVoltage.toFixed(2))
                                          : ""
    allowTelemetryFailureOverride:  false

    property var  _winch:   globals.activeVehicle ? globals.activeVehicle.winchController : null
    property bool _bridge:  _winch ? _winch.bridgeConnected : false
    property bool _data:    _bridge && _winch.winchConnected
}
