/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQml

QtObject {
    property var guidedController

    property bool anyActionAvailable: guidedController.showStartMission || guidedController.showContinueMission || guidedController.showDispatch || guidedController.showPreciseGotoLocation || guidedController.showChangeAlt ||
                                      guidedController.showChangeLoiterRadius ||  guidedController.showLandAbort || guidedController.showChangeSpeed ||
                                      guidedController.showGripper || guidedController.showRebootVehicle
    property var model: [
        {
            title:      guidedController.startMissionTitle,
            text:       guidedController.startMissionMessage,
            action:     guidedController.actionStartMission,
            visible:    guidedController.showStartMission
        },
        {
            title:      guidedController.continueMissionTitle,
            text:       guidedController.continueMissionMessage,
            action:     guidedController.actionContinueMission,
            visible:    guidedController.showContinueMission
        },
        {
            title:      guidedController.dispatchTitle,
            text:       guidedController.dispatchMessage,
            action:     guidedController.actionDispatch,
            visible:    guidedController.showDispatch
        },
        {
            title:      guidedController.preciseGotoTitle,
            text:       guidedController.preciseGotoMessage,
            action:     guidedController.actionPreciseGoto,
            visible:    guidedController.showPreciseGotoLocation
        },
        {
            title:      guidedController.changeAltTitle,
            text:       guidedController.changeAltMessage,
            action:     guidedController.actionChangeAlt,
            visible:    guidedController.showChangeAlt
        },
        {
            title:      guidedController.changeLoiterRadiusTitle,
            text:       guidedController.changeLoiterRadiusMessage,
            action:     guidedController.actionChangeLoiterRadius,
            visible:    guidedController.showChangeLoiterRadius
        },
        {
            title:      guidedController.landAbortTitle,
            text:       guidedController.landAbortMessage,
            action:     guidedController.actionLandAbort,
            visible:    guidedController.showLandAbort
        },
        {
            title:      guidedController.changeSpeedTitle,
            text:       guidedController.changeSpeedMessage,
            action:     guidedController.actionChangeSpeed,
            visible:    guidedController.showChangeSpeed
        },
        {
            title:      guidedController.gripperTitle,
            text:       guidedController.gripperMessage,
            action:     guidedController.actionGripper,
            visible:    guidedController.showGripper
        },
        {
            title:      guidedController.rebootVehicleTitle,
            text:       guidedController.rebootVehicleMessage,
            action:     guidedController.actionRebootVehicle,
            visible:    guidedController.showRebootVehicle
        }
    ]
}
