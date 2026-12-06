/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQml
import QtQml.Models
import QtCore

import QGroundControl
import QGroundControl.Controls

ToolStripActionList {
    id: _root

    signal displayPreFlightChecklist

    readonly property int _dispatchPayloadPwmWinch: 1
    readonly property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool _vehicleSupportsDispatchWinch: _activeVehicle && _activeVehicle.apmFirmware && _activeVehicle.multiRotor
    property var _dispatchPlannerSettings: Settings {
        category:   "DispatchPlanner"
        property int payloadMode: 0
    }
    property Component _winchDropPanel: Component {
        FlyViewWinchControlPanel { }
    }

    model: [
        ToolStripAction {
            property bool _is3DViewOpen:            viewer3DWindow.isOpen
            property bool   _viewer3DEnabled:       QGroundControl.settingsManager.viewer3DSettings.enabled.rawValue
            id: view3DIcon
            visible: _viewer3DEnabled
            checked: _is3DViewOpen
            useCheckedBackgroundColor: true
            checkedBackgroundColor: Qt.rgba(0.078, 0.196, 0.325, 1.0)
            text:           qsTr("3D View")
            iconSource:     "/qmlimages/Viewer3D/City3DMapIcon.svg"
            onTriggered:{
                if(_is3DViewOpen === false){
                    viewer3DWindow.open()
                }else{
                    viewer3DWindow.close()
                }
            }

            on_Is3DViewOpenChanged: {
                if(_is3DViewOpen === true){
                    view3DIcon.iconSource =     "/qmlimages/PaperPlane.svg"
                    text=           qsTr("2D View")
                }else{
                    iconSource =     "/qmlimages/Viewer3D/City3DMapIcon.svg"
                    text =           qsTr("3D View")
                }
            }
        },
        ToolStripAction {
            text:           qsTr("Plan Flight")
            iconSource:     "/qmlimages/Plan.svg"
            onTriggered: {
                if (mainWindow.allowViewSwitch()) {
                    mainWindow.showPlanView()
                }
            }
        },
        PreFlightCheckListShowAction { onTriggered: displayPreFlightChecklist() },
        GuidedActionTakeoff { },
        GuidedActionLand { },
        GuidedActionRTL { },
        GuidedActionPause { },
        ToolStripAction {
            property int _dispatchPayloadMode: _root._dispatchPlannerSettings ? _root._dispatchPlannerSettings.payloadMode : 0
            text:               qsTr("Winch")
            iconSource:         "/res/Gripper.svg"
            visible:            (_root._vehicleSupportsDispatchWinch && _dispatchPayloadMode === _root._dispatchPayloadPwmWinch) ||
                                (_root._activeVehicle && _root._activeVehicle.winchController && _root._activeVehicle.winchController.bridgeConnected)
            enabled:            visible
            dropPanelComponent: _root._winchDropPanel
        },
        FlyViewAdditionalActionsButton { },
        GuidedActionGripper { }
    ]
}
