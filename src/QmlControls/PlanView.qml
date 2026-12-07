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
import QtLocation
import QtPositioning
import QtQuick.Layouts
import QtQuick.Window
import QtCore

import QGroundControl
import QGroundControl.FlightMap
import QGroundControl.ScreenTools
import QGroundControl.Controls
import QGroundControl.FactSystem
import QGroundControl.FactControls
import QGroundControl.Palette
import QGroundControl.Controllers
import QGroundControl.ShapeFileHelper
import QGroundControl.FlightDisplay
import QGroundControl.UTMSP


Item {
    id: _root

    property bool planControlColapsed: false
    readonly property int planEntryModeStandard: 0
    readonly property int planEntryModeDispatch: 1
    property int planEntryMode: planEntryModeStandard
    readonly property bool isDispatchEntry: planEntryMode === planEntryModeDispatch
    readonly property real _dispatchDefaultHoverSpeed: 10
    readonly property real _dispatchDefaultTakeoffAltitude: 80

    readonly property int   _decimalPlaces:             8
    readonly property real  _margin:                    ScreenTools.defaultFontPixelHeight * 0.5
    readonly property real  _toolsMargin:               ScreenTools.defaultFontPixelWidth * 0.75
    readonly property real  _radius:                    ScreenTools.defaultFontPixelWidth  * 0.5
    readonly property real  _rightPanelWidth:           Math.min(width / 3, ScreenTools.defaultFontPixelWidth * 30)
    readonly property real  _dispatchLeafletWidth:      Math.min(width * 0.36, ScreenTools.defaultFontPixelWidth * 42)
    readonly property var   _defaultVehicleCoordinate:  QtPositioning.coordinate(37.803784, -122.462276)
    readonly property bool  _waypointsOnlyMode:         QGroundControl.corePlugin.options.missionWaypointsOnly

    property var    _planMasterController:              planMasterController
    property var    _missionController:                 _planMasterController.missionController
    property var    _geoFenceController:                _planMasterController.geoFenceController
    property var    _rallyPointController:              _planMasterController.rallyPointController
    property var    _visualItems:                       _missionController.visualItems
    property bool   _lightWidgetBorders:                editorMap.isSatelliteMap
    property bool   _addROIOnClick:                     false
    property bool   _singleComplexItem:                 _missionController.complexMissionItemNames.length === 1
     property int    _editingLayer:                      {if(!_utmspEnabled){layerTabBar.currentIndex ? _layers[layerTabBar.currentIndex] : _layerMission}else{layerTabBarUTMSP.currentIndex ? _layersUTMSP[layerTabBarUTMSP.currentIndex] : _layerMission}}
    property int    _toolStripBottom:                   toolStrip.height + toolStrip.y
    property var    _appSettings:                       QGroundControl.settingsManager.appSettings
    property var    _planViewSettings:                  QGroundControl.settingsManager.planViewSettings
    property bool   _promptForPlanUsageShowing:         false
    property bool   _utmspEnabled:                      QGroundControl.utmspSupported
    property bool   _resetGeofencePolygon:              false   //Reset the Geofence Polygon
    property var    _vehicleID
    property bool   _triggerSubmit
    property bool   _resetRegisterFlightPlan
    readonly property int _uploadUiHidden:              0
    readonly property int _uploadUiUploading:           1
    readonly property int _uploadUiSuccess:             2
    readonly property int _uploadUiFailed:              3
    property int _uploadUiState:                        _uploadUiHidden
    property bool _uploadSessionActive:                 false
    property real _normalizedUploadProgressPct:         _missionController ? Math.max(0.0, Math.min(1.0, _missionController.progressPct)) : 0
    readonly property int _mavCmdWaypoint:              16
    readonly property int _mavCmdLoiterUnlim:           17
    readonly property int _mavCmdRTL:                   20
    readonly property int _mavCmdLoiterToAlt:           31
    readonly property int _dispatchStopModeAuto:        0
    readonly property int _dispatchStopModeConfirm:     1
    readonly property int _dispatchPayloadNone:         0
    readonly property int _dispatchPayloadPwmWinch:     1

    property string _dispatchTransitAltitudeText:       "80"
    property int _dispatchAltitudeMode:                 _dispatchPlannerSettings.altitudeMode
    property bool _dispatchPickupEnabled:               true
    property string _dispatchPickupCoordinateText:      ""
    property string _dispatchPickupAltitudeText:        "15"
    property int _dispatchPickupStopMode:               _dispatchStopModeConfirm
    property string _dispatchDeliveryCoordinateText:    ""
    property string _dispatchDeliveryAltitudeText:      "15"
    property int _dispatchDeliveryStopMode:             _dispatchStopModeConfirm
    property int _dispatchPayloadMode:                  _dispatchPayloadNone
    property string _dispatchWinchServoOutputText:      ""
    property string _dispatchWinchLowerPwmText:         ""
    property string _dispatchWinchRetractPwmText:       ""
    property string _dispatchWinchPausePwmText:         ""
    property string _dispatchWinchLowerTimeText:        "3"
    property string _dispatchWinchRetractTimeText:      "3"

    property var _dispatchTakeoffItem:                  null
    property var _dispatchPickupTransitItem:            null
    property var _dispatchPickupLoiterItem:             null
    property var _dispatchPickupConfirmItem:            null
    property var _dispatchPickupClimbItem:              null
    property var _dispatchDeliveryTransitItem:          null
    property var _dispatchDeliveryLoiterItem:           null
    property var _dispatchDeliveryConfirmItem:          null
    property var _dispatchDeliveryClimbItem:            null
    property var _dispatchRTLItem:                      null
    property var  _dispatchTrackedVehicle:              QGroundControl.multiVehicleManager.activeVehicle
    property bool _dispatchVehicleArmed:                _dispatchTrackedVehicle ? _dispatchTrackedVehicle.armed : true
    property bool _dispatchVehicleInMissionMode:        _dispatchTrackedVehicle ? (_dispatchTrackedVehicle.flightMode === _dispatchTrackedVehicle.missionFlightMode) : false
    property bool _dispatchVehicleWasArmed:             false
    property bool _dispatchVehicleWasInMissionMode:     false

    readonly property var       _layers:                    [_layerMission, _layerGeoFence, _layerRallyPoints]
    readonly property var       _layersUTMSP:               [_layerMission, _layerRallyPoints, _layerUTMSP] //Adds additional UTMSP layer

    readonly property int       _layerMission:              1
    readonly property int       _layerGeoFence:             2
    readonly property int       _layerRallyPoints:          3
    readonly property int       _layerUTMSP:                4 // Additional Tab button when UTMSP is enabled
    readonly property string    _armedVehicleUploadPrompt:  qsTr("Vehicle is currently armed. Do you want to upload the mission to the vehicle?")

    readonly property var _dispatchAltitudeModeOptions: {
        const options = [
            { text: QGroundControl.altitudeModeShortDescription(QGroundControl.AltitudeModeCalcAboveTerrain), value: QGroundControl.AltitudeModeCalcAboveTerrain },
            { text: QGroundControl.altitudeModeShortDescription(QGroundControl.AltitudeModeRelative), value: QGroundControl.AltitudeModeRelative }
        ]

        if (_planMasterController && _planMasterController.controllerVehicle && _planMasterController.controllerVehicle.supportsTerrainFrame) {
            options.push({ text: QGroundControl.altitudeModeShortDescription(QGroundControl.AltitudeModeTerrainFrame), value: QGroundControl.AltitudeModeTerrainFrame })
        }

        if (QGroundControl.corePlugin.options.showMissionAbsoluteAltitude) {
            options.push({ text: QGroundControl.altitudeModeShortDescription(QGroundControl.AltitudeModeAbsolute), value: QGroundControl.AltitudeModeAbsolute })
        }

        return options
    }

    readonly property var _dispatchStopModeOptions: [
        { text: qsTr("Auto"), value: _dispatchStopModeAuto },
        { text: qsTr("Confirm"), value: _dispatchStopModeConfirm }
    ]

    readonly property var _dispatchPayloadOptions: [
        { text: qsTr("None"), value: _dispatchPayloadNone },
        { text: qsTr("PWM Winch"), value: _dispatchPayloadPwmWinch }
    ]

    Settings {
        id:         _dispatchPlannerSettings
        category:   "DispatchPlanner"

        property int altitudeMode:       QGroundControl.AltitudeModeCalcAboveTerrain
        property int pickupStopMode:     _root._dispatchStopModeConfirm
        property int deliveryStopMode:   _root._dispatchStopModeConfirm
        property int payloadMode:        _root._dispatchPayloadNone
        property int winchServoOutput:   0
        property int winchLowerPwm:      0
        property int winchRetractPwm:    0
        property int winchPausePwm:      0
        property real winchLowerTimeSecs:   3
        property real winchRetractTimeSecs: 3
    }


    function mapCenter() {
        var coordinate = editorMap.center
        coordinate.latitude  = coordinate.latitude.toFixed(_decimalPlaces)
        coordinate.longitude = coordinate.longitude.toFixed(_decimalPlaces)
        coordinate.altitude  = coordinate.altitude.toFixed(_decimalPlaces)
        return coordinate
    }

    function _dispatchParseNumber(text) {
        var value = parseFloat(String(text).trim())
        return isNaN(value) ? Number.NaN : value
    }

    function _dispatchParseInteger(text) {
        var value = parseInt(String(text).trim())
        return isNaN(value) ? Number.NaN : value
    }

    function _dispatchResolvedAltitudeMode(altitudeMode) {
        if (altitudeMode === QGroundControl.AltitudeModeTerrainFrame &&
                (!_planMasterController ||
                 !_planMasterController.controllerVehicle ||
                 !_planMasterController.controllerVehicle.supportsTerrainFrame)) {
            return QGroundControl.AltitudeModeCalcAboveTerrain
        }

        if (altitudeMode === QGroundControl.AltitudeModeAbsolute &&
                !QGroundControl.corePlugin.options.showMissionAbsoluteAltitude) {
            return QGroundControl.AltitudeModeCalcAboveTerrain
        }

        return altitudeMode
    }

    function _dispatchSetAltitudeMode(altitudeMode) {
        var resolvedAltitudeMode = _dispatchResolvedAltitudeMode(altitudeMode)
        if (_dispatchAltitudeMode !== resolvedAltitudeMode) {
            _dispatchAltitudeMode = resolvedAltitudeMode
        }
        if (_dispatchPlannerSettings.altitudeMode !== resolvedAltitudeMode) {
            _dispatchPlannerSettings.altitudeMode = resolvedAltitudeMode
        }
        _syncDispatchMissionTemplate()
    }

    function _dispatchAltitudeModeOptionIndex(altitudeMode) {
        var resolvedAltitudeMode = _dispatchResolvedAltitudeMode(altitudeMode)
        for (var i = 0; i < _dispatchAltitudeModeOptions.length; i++) {
            if (_dispatchAltitudeModeOptions[i].value === resolvedAltitudeMode) {
                return i
            }
        }

        return 0
    }

    function _dispatchPayloadOptionIndex(payloadMode) {
        for (var i = 0; i < _dispatchPayloadOptions.length; i++) {
            if (_dispatchPayloadOptions[i].value === payloadMode) {
                return i
            }
        }

        return 0
    }

    function _dispatchSetDeliveryPayloadMode(payloadMode) {
        var normalizedPayloadMode = payloadMode === _dispatchPayloadPwmWinch ? _dispatchPayloadPwmWinch : _dispatchPayloadNone
        _dispatchPayloadMode = normalizedPayloadMode
        _dispatchPlannerSettings.payloadMode = normalizedPayloadMode
        _syncDispatchMissionTemplate()
    }

    function _dispatchPersistWinchConfig() {
        var servoOutput = _dispatchParseInteger(_dispatchWinchServoOutputText)
        var lowerPwm = _dispatchParseInteger(_dispatchWinchLowerPwmText)
        var retractPwm = _dispatchParseInteger(_dispatchWinchRetractPwmText)
        var pausePwm = _dispatchParseInteger(_dispatchWinchPausePwmText)
        var lowerTime = _dispatchParseNumber(_dispatchWinchLowerTimeText)
        var retractTime = _dispatchParseNumber(_dispatchWinchRetractTimeText)
        _dispatchPlannerSettings.winchServoOutput = isNaN(servoOutput) ? 0 : servoOutput
        _dispatchPlannerSettings.winchLowerPwm = isNaN(lowerPwm) ? 0 : lowerPwm
        _dispatchPlannerSettings.winchRetractPwm = isNaN(retractPwm) ? 0 : retractPwm
        _dispatchPlannerSettings.winchPausePwm = isNaN(pausePwm) ? 0 : pausePwm
        _dispatchPlannerSettings.winchLowerTimeSecs = isNaN(lowerTime) || lowerTime < 0 ? 0 : lowerTime
        _dispatchPlannerSettings.winchRetractTimeSecs = isNaN(retractTime) || retractTime < 0 ? 0 : retractTime
    }

    function _dispatchDeliveryWinchConfigured() {
        var servoOutput = _dispatchParseInteger(_dispatchWinchServoOutputText)
        var lowerPwm = _dispatchParseInteger(_dispatchWinchLowerPwmText)
        var retractPwm = _dispatchParseInteger(_dispatchWinchRetractPwmText)
        return !isNaN(servoOutput) && servoOutput > 0 &&
                !isNaN(lowerPwm) && lowerPwm >= 500 && lowerPwm <= 2500 &&
                !isNaN(retractPwm) && retractPwm >= 500 && retractPwm <= 2500
    }

    function _dispatchWinchTimingsConfigured() {
        var lowerTime = _dispatchParseNumber(_dispatchWinchLowerTimeText)
        var retractTime = _dispatchParseNumber(_dispatchWinchRetractTimeText)
        return !isNaN(lowerTime) && lowerTime >= 0 && !isNaN(retractTime) && retractTime >= 0
    }

    function _dispatchStopRequiresPayloadHold(stopMode) {
        return stopMode === _dispatchStopModeConfirm || _dispatchPayloadMode === _dispatchPayloadPwmWinch
    }

    function _dispatchCoordinateIsValid(latitude, longitude) {
        return !isNaN(latitude) && !isNaN(longitude) &&
                latitude >= -90 && latitude <= 90 &&
                longitude >= -180 && longitude <= 180
    }

    function _dispatchCoordinateFromText(text) {
        return _dispatchParseCoordinateText(text)
    }

    function _dispatchParseCoordinateText(text) {
        var tokens = String(text).trim().split(",")
        if (tokens.length !== 2) {
            return undefined
        }

        var latitude = parseFloat(tokens[0].trim())
        var longitude = parseFloat(tokens[1].trim())
        return _dispatchCoordinateIsValid(latitude, longitude)
            ? QtPositioning.coordinate(latitude, longitude)
            : undefined
    }

    function _dispatchApplyCoordinateText(pickupField) {
        var sourceText = pickupField ? _dispatchPickupCoordinateText : _dispatchDeliveryCoordinateText
        var parsedCoordinate = _dispatchParseCoordinateText(sourceText)
        if (!parsedCoordinate) {
            _syncDispatchMissionTemplate()
            return
        }

        var normalizedText = parsedCoordinate.latitude.toFixed(_decimalPlaces) + ", " + parsedCoordinate.longitude.toFixed(_decimalPlaces)
        if (pickupField) {
            _dispatchPickupCoordinateText = normalizedText
        } else {
            _dispatchDeliveryCoordinateText = normalizedText
        }

        _syncDispatchMissionTemplate()
    }

    function _clearDispatchManagedItemRefs() {
        _dispatchTakeoffItem = null
        _dispatchPickupTransitItem = null
        _dispatchPickupLoiterItem = null
        _dispatchPickupConfirmItem = null
        _dispatchPickupClimbItem = null
        _dispatchDeliveryTransitItem = null
        _dispatchDeliveryLoiterItem = null
        _dispatchDeliveryConfirmItem = null
        _dispatchDeliveryClimbItem = null
        _dispatchRTLItem = null
    }

    function _resetDispatchFieldValues() {
        _dispatchAltitudeMode = _dispatchResolvedAltitudeMode(_dispatchPlannerSettings.altitudeMode)
        _dispatchTransitAltitudeText = _dispatchDefaultTakeoffAltitude.toFixed(0)
        _dispatchPickupEnabled = true
        _dispatchPickupCoordinateText = ""
        _dispatchPickupAltitudeText = "15"
        _dispatchPickupStopMode = (_dispatchPlannerSettings.pickupStopMode === _dispatchStopModeAuto) ? _dispatchStopModeAuto : _dispatchStopModeConfirm
        _dispatchDeliveryCoordinateText = ""
        _dispatchDeliveryAltitudeText = "15"
        _dispatchDeliveryStopMode = (_dispatchPlannerSettings.deliveryStopMode === _dispatchStopModeAuto) ? _dispatchStopModeAuto : _dispatchStopModeConfirm
        _dispatchPayloadMode = (_dispatchPlannerSettings.payloadMode === _dispatchPayloadPwmWinch) ? _dispatchPayloadPwmWinch : _dispatchPayloadNone
        _dispatchWinchServoOutputText = _dispatchPlannerSettings.winchServoOutput > 0 ? _dispatchPlannerSettings.winchServoOutput.toString() : ""
        _dispatchWinchLowerPwmText = _dispatchPlannerSettings.winchLowerPwm > 0 ? _dispatchPlannerSettings.winchLowerPwm.toString() : ""
        _dispatchWinchRetractPwmText = _dispatchPlannerSettings.winchRetractPwm > 0 ? _dispatchPlannerSettings.winchRetractPwm.toString() : ""
        _dispatchWinchPausePwmText = _dispatchPlannerSettings.winchPausePwm > 0 ? _dispatchPlannerSettings.winchPausePwm.toString() : ""
        _dispatchWinchLowerTimeText = _dispatchPlannerSettings.winchLowerTimeSecs > 0 ? _dispatchPlannerSettings.winchLowerTimeSecs.toString() : "3"
        _dispatchWinchRetractTimeText = _dispatchPlannerSettings.winchRetractTimeSecs > 0 ? _dispatchPlannerSettings.winchRetractTimeSecs.toString() : "3"
    }

    function _resetDispatchPlannerState() {
        _clearDispatchManagedItemRefs()
        _resetDispatchFieldValues()
    }

    function _resetDispatchMissionCycleState() {
        _dispatchVehicleWasArmed = false
        _dispatchVehicleWasInMissionMode = false
    }

    function _dispatchMissionItemIndex(item) {
        if (!item) {
            return -1
        }

        for (var i = 0; i < _missionController.visualItems.count; i++) {
            if (_missionController.visualItems.get(i) === item) {
                return i
            }
        }

        return -1
    }

    function _dispatchRemoveManagedItem(propertyName) {
        var item = _root[propertyName]
        var itemIndex = _dispatchMissionItemIndex(item)
        if (itemIndex !== -1) {
            _missionController.removeVisualItem(itemIndex)
        }
        _root[propertyName] = null
    }

    function _dispatchConfigureItem(item, command, coordinate, altitude) {
        if (!item) {
            return
        }

        item.command = command
        if (coordinate) {
            item.coordinate = coordinate
        }
        if (item.specifiesAltitude && !isNaN(altitude)) {
            item.altitudeMode = _dispatchResolvedAltitudeMode(_dispatchAltitudeMode)
            item.altitude.rawValue = altitude
        }
    }

    function _dispatchEnsureTakeoffItem() {
        var takeoffItem = _missionController.takeoffMissionItem
        if (!takeoffItem) {
            takeoffItem = _missionController.insertTakeoffItem(QtPositioning.coordinate(), 1, false)
        }

        _dispatchTakeoffItem = takeoffItem

        var transitAltitude = _dispatchParseNumber(_dispatchTransitAltitudeText)
        if (takeoffItem && takeoffItem.specifiesAltitude && !isNaN(transitAltitude)) {
            takeoffItem.altitudeMode = QGroundControl.AltitudeModeRelative
            takeoffItem.altitude.rawValue = transitAltitude
        }

        return takeoffItem
    }

    function _dispatchInsertManagedItem(propertyName, insertIndex, command, coordinate, altitude) {
        var item = _missionController.insertSimpleMissionItem(coordinate || QtPositioning.coordinate(), insertIndex, false)
        _root[propertyName] = item
        _dispatchConfigureItem(item, command, coordinate, altitude)
        return item
    }

    function _dispatchEnsureRTLAtMissionEnd() {
        var lastItem = _missionController.visualItems.count > 1 ? _missionController.visualItems.get(_missionController.visualItems.count - 1) : null
        if (lastItem && lastItem.command === _mavCmdRTL) {
            _dispatchRTLItem = lastItem
            return lastItem
        }

        _dispatchRTLItem = _missionController.insertLandItem(QtPositioning.coordinate(), -1, false)
        return _dispatchRTLItem
    }

    function _syncDispatchMissionTemplate() {
        if (!isDispatchEntry || !_missionController) {
            return
        }

        _missionController.globalAltitudeMode = _dispatchResolvedAltitudeMode(_dispatchAltitudeMode)
        _appSettings.offlineEditingHoverSpeed.rawValue = _dispatchDefaultHoverSpeed

        var takeoffItem = _dispatchEnsureTakeoffItem()
        var transitAltitude = _dispatchParseNumber(_dispatchTransitAltitudeText)
        var pickupCoordinate = _dispatchPickupEnabled ? _dispatchCoordinateFromText(_dispatchPickupCoordinateText) : undefined
        var pickupAltitude = _dispatchParseNumber(_dispatchPickupAltitudeText)
        var deliveryCoordinate = _dispatchCoordinateFromText(_dispatchDeliveryCoordinateText)
        var deliveryAltitude = _dispatchParseNumber(_dispatchDeliveryAltitudeText)

        _dispatchRemoveManagedItem("_dispatchPickupTransitItem")
        _dispatchRemoveManagedItem("_dispatchPickupLoiterItem")
        _dispatchRemoveManagedItem("_dispatchPickupConfirmItem")
        _dispatchRemoveManagedItem("_dispatchPickupClimbItem")
        _dispatchRemoveManagedItem("_dispatchDeliveryTransitItem")
        _dispatchRemoveManagedItem("_dispatchDeliveryLoiterItem")
        _dispatchRemoveManagedItem("_dispatchDeliveryConfirmItem")
        _dispatchRemoveManagedItem("_dispatchDeliveryClimbItem")
        _dispatchRemoveManagedItem("_dispatchRTLItem")

        var insertIndex = Math.max(_dispatchMissionItemIndex(takeoffItem), 0) + 1

        if (_dispatchPickupEnabled && pickupCoordinate) {
            _dispatchInsertManagedItem("_dispatchPickupTransitItem", insertIndex++, _mavCmdWaypoint, pickupCoordinate, transitAltitude)
            _dispatchInsertManagedItem("_dispatchPickupLoiterItem", insertIndex++, _mavCmdLoiterToAlt, pickupCoordinate, pickupAltitude)
            if (_dispatchStopRequiresPayloadHold(_dispatchPickupStopMode)) {
                _dispatchInsertManagedItem("_dispatchPickupConfirmItem", insertIndex++, _mavCmdLoiterUnlim, pickupCoordinate, pickupAltitude)
            }
            _dispatchInsertManagedItem("_dispatchPickupClimbItem", insertIndex++, _mavCmdWaypoint, pickupCoordinate, transitAltitude)
        }

        if (deliveryCoordinate) {
            _dispatchInsertManagedItem("_dispatchDeliveryTransitItem", insertIndex++, _mavCmdWaypoint, deliveryCoordinate, transitAltitude)
            _dispatchInsertManagedItem("_dispatchDeliveryLoiterItem", insertIndex++, _mavCmdLoiterToAlt, deliveryCoordinate, deliveryAltitude)
            if (_dispatchStopRequiresPayloadHold(_dispatchDeliveryStopMode)) {
                _dispatchInsertManagedItem("_dispatchDeliveryConfirmItem", insertIndex++, _mavCmdLoiterUnlim, deliveryCoordinate, deliveryAltitude)
            }
            _dispatchInsertManagedItem("_dispatchDeliveryClimbItem", insertIndex++, _mavCmdWaypoint, deliveryCoordinate, transitAltitude)
            _dispatchEnsureRTLAtMissionEnd()
        }
    }

    function _showFilePlannerPanel() {
        if (!toolStrip) {
            return
        }

        if (toolStrip._dropPanel.visible) {
            toolStrip._dropPanel.hide()
        }

        toolStrip.simulateClick(toolStrip.fileButtonIndex)
    }

    function _shouldReloadPlanFromVehicle() {
        if (!_planMasterController || _planMasterController.offline || _planMasterController.syncInProgress) {
            return false
        }

        if (_planMasterController.dirty) {
            return false
        }

        return !_planMasterController.containsItems
    }

    function _restorePlanFromVehicleIfNeeded() {
        if (_shouldReloadPlanFromVehicle()) {
            _planMasterController.showPlanFromManagerVehicle()
            return true
        }

        return false
    }

    property bool _firstMissionLoadComplete:    false
    property bool _firstFenceLoadComplete:      false
    property bool _firstRallyLoadComplete:      false
    property bool _firstLoadComplete:           false

    MapFitFunctions {
        id:                         mapFitFunctions  // The name for this id cannot be changed without breaking references outside of this code. Beware!
        map:                        editorMap
        usePlannedHomePosition:     true
        planMasterController:       _planMasterController
    }

    onVisibleChanged: {
        if(visible) {
            editorMap.zoomLevel = QGroundControl.flightMapZoom
            editorMap.center    = QGroundControl.flightMapPosition
            if (isDispatchEntry) {
                _resetDispatchPlannerState()
                _restorePlanFromVehicleIfNeeded()
                _showFilePlannerPanel()
            } else if (!_restorePlanFromVehicleIfNeeded() && !_planMasterController.containsItems) {
                toolStrip.simulateClick(toolStrip.fileButtonIndex)
            }
        }
    }

    onPlanEntryModeChanged: {
        if (visible && isDispatchEntry) {
            _resetDispatchPlannerState()
            _restorePlanFromVehicleIfNeeded()
            _showFilePlannerPanel()
        } else if (visible) {
            _restorePlanFromVehicleIfNeeded()
        }
    }

    on_DispatchTrackedVehicleChanged: _resetDispatchMissionCycleState()

    on_DispatchVehicleArmedChanged: {
        if (_dispatchVehicleArmed) {
            _dispatchVehicleWasArmed = true
            _dispatchVehicleWasInMissionMode = _dispatchVehicleInMissionMode
        } else {
            if (_dispatchVehicleWasArmed && _dispatchVehicleWasInMissionMode) {
                _resetDispatchPlannerState()
            }
            _resetDispatchMissionCycleState()
        }
    }

    on_DispatchVehicleInMissionModeChanged: {
        if (_dispatchVehicleArmed && _dispatchVehicleInMissionMode) {
            _dispatchVehicleWasInMissionMode = true
        }
    }

    Connections {
        target: _appSettings ? _appSettings.defaultMissionItemAltitude : null
        function onRawValueChanged() {
            if (_visualItems.count > 1) {
                mainWindow.showMessageDialog(qsTr("Apply new altitude"),
                                             qsTr("You have changed the default altitude for mission items. Would you like to apply that altitude to all the items in the current mission?"),
                                             Dialog.Yes | Dialog.No,
                                             function() { _missionController.applyDefaultMissionAltitude() })
            }
        }
    }

    Component {
        id: promptForPlanUsageOnVehicleChangePopupComponent
        QGCPopupDialog {
            title:      _planMasterController.managerVehicle.isOfflineEditingVehicle ? qsTr("Plan View - Vehicle Disconnected") : qsTr("Plan View - Vehicle Changed")
            buttons:    Dialog.NoButton

            ColumnLayout {
                QGCLabel {
                    Layout.maximumWidth:    parent.width
                    wrapMode:               QGCLabel.WordWrap
                    text:                   _planMasterController.managerVehicle.isOfflineEditingVehicle ?
                                                qsTr("The vehicle associated with the plan in the Plan View is no longer available. What would you like to do with that plan?") :
                                                qsTr("The plan being worked on in the Plan View is not from the current vehicle. What would you like to do with that plan?")
                }

                QGCButton {
                    Layout.fillWidth:   true
                    text:               _planMasterController.dirty ?
                                            (_planMasterController.managerVehicle.isOfflineEditingVehicle ?
                                                 qsTr("Discard Unsaved Changes") :
                                                 qsTr("Discard Unsaved Changes, Load New Plan From Vehicle")) :
                                            qsTr("Load New Plan From Vehicle")
                    onClicked: {
                        _planMasterController.showPlanFromManagerVehicle()
                        _promptForPlanUsageShowing = false
                        close();
                    }
                }

                QGCButton {
                    Layout.fillWidth:   true
                    text:               _planMasterController.managerVehicle.isOfflineEditingVehicle ?
                                            qsTr("Keep Current Plan") :
                                            qsTr("Keep Current Plan, Don't Update From Vehicle")
                    onClicked: {
                        if (!_planMasterController.managerVehicle.isOfflineEditingVehicle) {
                            _planMasterController.dirty = true
                        }
                        _promptForPlanUsageShowing = false
                        close()
                    }
                }
            }
        }
    }

    PlanMasterController {
        id:         planMasterController
        flyView:    false

        Component.onCompleted: {
            _planMasterController.start()
            _missionController.setCurrentPlanViewSeqNum(0, true)
        }

        onPromptForPlanUsageOnVehicleChange: {
            if (!_promptForPlanUsageShowing) {
                _promptForPlanUsageShowing = true
                promptForPlanUsageOnVehicleChangePopupComponent.createObject(mainWindow).open()
            }
        }

        function waitingOnIncompleteDataMessage(save) {
            var saveOrUpload = save ? qsTr("Save") : qsTr("Upload")
            mainWindow.showMessageDialog(qsTr("Unable to %1").arg(saveOrUpload), qsTr("Plan has incomplete items. Complete all items and %1 again.").arg(saveOrUpload))
        }

        function waitingOnTerrainDataMessage(save) {
            var saveOrUpload = save ? qsTr("Save") : qsTr("Upload")
            mainWindow.showMessageDialog(qsTr("Unable to %1").arg(saveOrUpload), qsTr("Plan is waiting on terrain data from server for correct altitude values."))
        }

        function checkReadyForSaveUpload(save) {
            if (readyForSaveState() == VisualMissionItem.NotReadyForSaveData) {
                waitingOnIncompleteDataMessage(save)
                return false
            } else if (readyForSaveState() == VisualMissionItem.NotReadyForSaveTerrain) {
                waitingOnTerrainDataMessage(save)
                return false
            }
            return true
        }

        function upload() {
            if (!checkReadyForSaveUpload(false /* save */)) {
                return
            }
            // Nexus serial winch: catch drops the rope cannot reach before they go to the aircraft
            var winchProblems = _missionController.winchAltitudeProblems()
            if (winchProblems.length > 0) {
                mainWindow.showMessageDialog(qsTr("Winch Delivery Height"),
                                             winchProblems.join("

") + "

" + qsTr("Upload anyway?"),
                                             Dialog.Yes | Dialog.Cancel,
                                             function() { uploadAfterChecks() })
                return
            }
            uploadAfterChecks()
        }

        function uploadAfterChecks() {
            switch (_missionController.sendToVehiclePreCheck()) {
                case MissionController.SendToVehiclePreCheckStateOk:
                    sendToVehicle()
                    break
                case MissionController.SendToVehiclePreCheckStateActiveMission:
                    mainWindow.showMessageDialog(qsTr("Send To Vehicle"), qsTr("Current mission must be paused prior to uploading a new Plan"))
                    break
                case MissionController.SendToVehiclePreCheckStateFirwmareVehicleMismatch:
                    mainWindow.showMessageDialog(qsTr("Plan Upload"),
                                                 qsTr("This Plan was created for a different firmware or vehicle type than the firmware/vehicle type of vehicle you are uploading to. " +
                                                      "This can lead to errors or incorrect behavior. " +
                                                      "It is recommended to recreate the Plan for the correct firmware/vehicle type.\n\n" +
                                                      "Click 'Ok' to upload the Plan anyway."),
                                                 Dialog.Ok | Dialog.Cancel,
                                                 function() { _planMasterController.sendToVehicle() })
                    break
            }
        }

        function loadFromSelectedFile() {
            fileDialog.title =          qsTr("Select Plan File")
            fileDialog.planFiles =      true
            fileDialog.nameFilters =    _planMasterController.loadNameFilters
            fileDialog.openForLoad()
        }

        function saveToSelectedFile() {
            if (!checkReadyForSaveUpload(true /* save */)) {
                return
            }
            fileDialog.title =          qsTr("Save Plan")
            fileDialog.planFiles =      true
            fileDialog.nameFilters =    _planMasterController.saveNameFilters
            fileDialog.openForSave()
        }

        function fitViewportToItems() {
            mapFitFunctions.fitMapViewportToMissionItems()
        }

        function saveKmlToSelectedFile() {
            if (!checkReadyForSaveUpload(true /* save */)) {
                return
            }
            fileDialog.title =          qsTr("Save KML")
            fileDialog.planFiles =      false
            fileDialog.nameFilters =    ShapeFileHelper.fileDialogKMLFilters
            fileDialog.openForSave()
        }
    }

    Connections {
        target: _missionController

        function onNewItemsFromVehicle() {
            if (_visualItems && _visualItems.count !== 1) {
                mapFitFunctions.fitMapViewportToMissionItems()
            }
            _missionController.setCurrentPlanViewSeqNum(0, true)
        }
    }

    function insertSimpleItemAfterCurrent(coordinate) {
        var nextIndex = _missionController.currentPlanViewVIIndex + 1
        _missionController.insertSimpleMissionItem(coordinate, nextIndex, true /* makeCurrentItem */)
    }

    function insertROIAfterCurrent(coordinate) {
        var nextIndex = _missionController.currentPlanViewVIIndex + 1
        _missionController.insertROIMissionItem(coordinate, nextIndex, true /* makeCurrentItem */)
    }

    function insertCancelROIAfterCurrent() {
        var nextIndex = _missionController.currentPlanViewVIIndex + 1
        _missionController.insertCancelROIMissionItem(nextIndex, true /* makeCurrentItem */)
    }

    function insertComplexItemAfterCurrent(complexItemName) {
        var nextIndex = _missionController.currentPlanViewVIIndex + 1
        _missionController.insertComplexMissionItem(complexItemName, mapCenter(), nextIndex, true /* makeCurrentItem */)
    }

    function insertTakeoffItemAfterCurrent() {
        var nextIndex = _missionController.currentPlanViewVIIndex + 1
        _missionController.insertTakeoffItem(mapCenter(), nextIndex, true /* makeCurrentItem */)
    }

    function insertLandItemAfterCurrent() {
        var nextIndex = _missionController.currentPlanViewVIIndex + 1
        _missionController.insertLandItem(mapCenter(), nextIndex, true /* makeCurrentItem */)
    }


    function selectNextNotReady() {
        var foundCurrent = false
        for (var i=0; i<_missionController.visualItems.count; i++) {
            var vmi = _missionController.visualItems.get(i)
            if (vmi.readyForSaveState === VisualMissionItem.NotReadyForSaveData) {
                _missionController.setCurrentPlanViewSeqNum(vmi.sequenceNumber, true)
                break
            }
        }
    }

    QGCFileDialog {
        id:             fileDialog
        folder:         _appSettings ? _appSettings.missionSavePath : ""

        property bool planFiles: true    ///< true: working with plan files, false: working with kml file

        onAcceptedForSave: (file) => {
            if (planFiles) {
                _planMasterController.saveToFile(file)
            } else {
                _planMasterController.saveToKml(file)
            }
            close()
        }

        onAcceptedForLoad: (file) => {
            _planMasterController.loadFromFile(file)
            _planMasterController.fitViewportToItems()
            _missionController.setCurrentPlanViewSeqNum(0, true)
            close()
        }
    }

    PlanViewToolBar {
        id:                     planToolBar
        planMasterController:   _planMasterController
        z:                      QGroundControl.zOrderWidgets + 1
    }

    QGCPalette {
        id: uploadBarPal
    }

    Rectangle {
        id:                     missionUploadBar
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top:            planToolBar.bottom
        anchors.topMargin:      ScreenTools.defaultFontPixelHeight * 0.22
        width:                  Math.min(parent.width * 0.42, ScreenTools.defaultFontPixelWidth * 54)
        height:                 ScreenTools.defaultFontPixelHeight * 1.15
        radius:                 height * 0.5
        color:                  Qt.rgba(0, 0, 0, 0.34)
        border.width:           1
        border.color:           Qt.rgba(1, 1, 1, 0.20)
        visible:                _uploadUiState !== _uploadUiHidden
        opacity:                visible ? 1 : 0
        clip:                   true
        z:                      QGroundControl.zOrderWidgets + 2

        property color _stateColor: _uploadUiState === _uploadUiUploading
            ? uploadBarPal.colorBlue
            : (_uploadUiState === _uploadUiFailed ? uploadBarPal.colorRed : uploadBarPal.colorGreen)
        property string _statusText: _uploadUiState === _uploadUiUploading
            ? qsTr("Uploading mission %1%").arg(Math.round(_normalizedUploadProgressPct * 100))
            : (_uploadUiState === _uploadUiSuccess ? qsTr("Mission upload successful") : qsTr("Mission upload failed"))

        Behavior on opacity {
            NumberAnimation {
                duration: 180
                easing.type: Easing.InOutQuad
            }
        }

        Rectangle {
            anchors.left:       parent.left
            anchors.top:        parent.top
            anchors.bottom:     parent.bottom
            radius:             missionUploadBar.radius
            color:              missionUploadBar._stateColor
            opacity:            _uploadUiState === _uploadUiUploading ? 0.68 : 0.92
            width:              _uploadUiState === _uploadUiUploading
                                    ? Math.max(0, missionUploadBar.width * _normalizedUploadProgressPct)
                                    : (_uploadUiState === _uploadUiHidden ? 0 : missionUploadBar.width)

            Behavior on width {
                NumberAnimation {
                    duration: 130
                    easing.type: Easing.OutCubic
                }
            }
        }

        QGCLabel {
            anchors.centerIn:   parent
            text:               missionUploadBar._statusText
            font.pointSize:     ScreenTools.smallFontPointSize * 1.05
            font.weight:        Font.DemiBold
            color:              uploadBarPal.buttonHighlightText
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment:  Text.AlignVCenter
        }
    }

    function _applyMissionUploadUiStatus(status) {
        if (status === _uploadUiUploading) {
            _uploadSessionActive = true
            _uploadUiState = _uploadUiUploading
            uploadStatusHideTimer.stop()
        } else if (status === _uploadUiSuccess && _uploadSessionActive) {
            _uploadUiState = _uploadUiSuccess
            uploadStatusHideTimer.restart()
        } else if (status === _uploadUiFailed && _uploadSessionActive) {
            _uploadUiState = _uploadUiFailed
            uploadStatusHideTimer.restart()
        }
    }

    Connections {
        target: _missionController

        function onUploadStatusChanged() {
            _applyMissionUploadUiStatus(_missionController.uploadStatus)
        }
    }

    Timer {
        id:             uploadStatusHideTimer
        interval:       3200
        onTriggered: {
            _uploadUiState = _uploadUiHidden
            _uploadSessionActive = false
        }
    }

    on_MissionControllerChanged: {
        _uploadUiState = _uploadUiHidden
        _uploadSessionActive = false
        uploadStatusHideTimer.stop()
        if (_missionController) {
            _applyMissionUploadUiStatus(_missionController.uploadStatus)
        }
    }

    Item {
        id:             panel
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    planToolBar.bottom
        anchors.bottom: parent.bottom

        FlightMap {
            id:                         editorMap
            anchors.fill:               parent
            mapName:                    "MissionEditor"
            allowGCSLocationCenter:     true
            allowVehicleLocationCenter: true
            planView:                   true

            zoomLevel:                  QGroundControl.flightMapZoom
            center:                     QGroundControl.flightMapPosition

            // This is the center rectangle of the map which is not obscured by tools
            property rect centerViewport:   Qt.rect(_leftToolWidth + _margin,  _margin, editorMap.width - _leftToolWidth - _rightToolWidth - (_margin * 2), (terrainStatus.visible ? terrainStatus.y : height - _margin) - _margin)

            property real _leftToolWidth:       toolStrip.x + toolStrip.width
            property real _rightToolWidth:      rightPanel.width + rightPanel.anchors.rightMargin
            property real _nonInteractiveOpacity:  0.5

            // Initial map position duplicates Fly view position
            Component.onCompleted: editorMap.center = QGroundControl.flightMapPosition

            QGCMapPalette { id: mapPal; lightColors: editorMap.isSatelliteMap }

            onZoomLevelChanged: {
                QGroundControl.flightMapZoom = editorMap.zoomLevel
            }
            onCenterChanged: {
                QGroundControl.flightMapPosition = editorMap.center
            }

            onMapClicked: (mouse) => {
                // Take focus to close any previous editing
                editorMap.focus = true
                if (!mainWindow.allowViewSwitch()) {
                    return
                }
                var coordinate = editorMap.toCoordinate(Qt.point(mouse.x, mouse.y), false /* clipToViewPort */)
                coordinate.latitude = coordinate.latitude.toFixed(_decimalPlaces)
                coordinate.longitude = coordinate.longitude.toFixed(_decimalPlaces)
                coordinate.altitude = coordinate.altitude.toFixed(_decimalPlaces)
				if(_utmspEnabled){
                	QGroundControl.utmspManager.utmspVehicle.updateLastCoordinates(coordinate.latitude, coordinate.longitude)
                }
                
                switch (_editingLayer) {
                case _layerMission:
                    if (addWaypointRallyPointAction.checked) {
                        insertSimpleItemAfterCurrent(coordinate)
                    } else if (_addROIOnClick) {
                        insertROIAfterCurrent(coordinate)
                        _addROIOnClick = false
                    }

                    break
                case _layerRallyPoints:
                    if (_rallyPointController.supported && addWaypointRallyPointAction.checked) {
                        _rallyPointController.addPoint(coordinate)
                    }
                    break

                case _layerUTMSP:
                    if (addWaypointRallyPointAction.checked) {
                    	insertSimpleItemAfterCurrent(coordinate)
                    } else if (_addROIOnClick) {
                    	insertROIAfterCurrent(coordinate)
                        _addROIOnClick = false
                    }
                    break
                }
            }

            // Add the mission item visuals to the map
            Repeater {
                model: _missionController.visualItems
                delegate: MissionItemMapVisual {
                    map:         editorMap
                    opacity:     _editingLayer == _layerMission || _editingLayer == _layerUTMSP ? 1 : editorMap._nonInteractiveOpacity
                    interactive: _editingLayer == _layerMission || _editingLayer == _layerUTMSP
                    vehicle:     _planMasterController.controllerVehicle
                    onClicked:   (sequenceNumber) => { _missionController.setCurrentPlanViewSeqNum(sequenceNumber, false) }
                }
            }

            // Add lines between waypoints
            MissionLineView {
                showSpecialVisual:  _missionController.isROIBeginCurrentItem
                model:              _missionController.simpleFlightPathSegments
                opacity:            _editingLayer == _layerMission ||  _editingLayer == _layerUTMSP  ? 1 : editorMap._nonInteractiveOpacity
            }

            // Direction arrows in waypoint lines
            MapItemView {
                model: _editingLayer == _layerMission ||_editingLayer == _layerUTMSP ? _missionController.directionArrows : undefined

                delegate: MapLineArrow {
                    fromCoord:      object ? object.coordinate1 : undefined
                    toCoord:        object ? object.coordinate2 : undefined
                    arrowPosition:  3
                    z:              QGroundControl.zOrderWaypointLines + 1
                }
            }

            // Incomplete segment lines
            MapItemView {
                model: _missionController.incompleteComplexItemLines

                delegate: MapPolyline {
                    path:       [ object.coordinate1, object.coordinate2 ]
                    line.width: 1
                    line.color: "red"
                    z:          QGroundControl.zOrderWaypointLines
                    opacity:    _editingLayer == _layerMission ? 1 : editorMap._nonInteractiveOpacity
                }
            }

            // UI for splitting the current segment
            MapQuickItem {
                id:             splitSegmentItem
                anchorPoint.x:  sourceItem.width / 2
                anchorPoint.y:  sourceItem.height / 2
                z:              QGroundControl.zOrderWaypointLines + 1
                visible:        _editingLayer == _layerMission ||  _editingLayer == _layerUTMSP

                sourceItem: SplitIndicator {
                    onClicked:  _missionController.insertSimpleMissionItem(splitSegmentItem.coordinate,
                                                                           _missionController.currentPlanViewVIIndex,
                                                                           true /* makeCurrentItem */)
                }

                function _updateSplitCoord() {
                    if (_missionController.splitSegment) {
                        var distance = _missionController.splitSegment.coordinate1.distanceTo(_missionController.splitSegment.coordinate2)
                        var azimuth = _missionController.splitSegment.coordinate1.azimuthTo(_missionController.splitSegment.coordinate2)
                        splitSegmentItem.coordinate = _missionController.splitSegment.coordinate1.atDistanceAndAzimuth(distance / 2, azimuth)
                    } else {
                        coordinate = QtPositioning.coordinate()
                    }
                }

                Connections {
                    target:                 _missionController
                    function onSplitSegmentChanged()  { splitSegmentItem._updateSplitCoord() }
                }

                Connections {
                    target:                 _missionController.splitSegment
                    function onCoordinate1Changed()   { splitSegmentItem._updateSplitCoord() }
                    function onCoordinate2Changed()   { splitSegmentItem._updateSplitCoord() }
                }
            }

            // Add the vehicles to the map
            MapItemView {
                model: QGroundControl.multiVehicleManager.vehicles
                delegate: VehicleMapItem {
                    vehicle:        object
                    coordinate:     object.coordinate
                    map:            editorMap
                    size:           ScreenTools.defaultFontPixelHeight * 3
                    z:              QGroundControl.zOrderMapItems - 1
                }
            }

            GeoFenceMapVisuals {
                map:                    editorMap
                myGeoFenceController:   _geoFenceController
                interactive:            _editingLayer == _layerGeoFence
                homePosition:           _missionController.plannedHomePosition
                planView:               true
                opacity:                _editingLayer != _layerGeoFence ? editorMap._nonInteractiveOpacity : 1
            }

            RallyPointMapVisuals {
                map:                    editorMap
                myRallyPointController: _rallyPointController
                interactive:            _editingLayer == _layerRallyPoints
                planView:               true
                opacity:                _editingLayer != _layerRallyPoints ? editorMap._nonInteractiveOpacity : 1
            }

            UTMSPMapVisuals {
                id: utmspvisual
                enabled:                _utmspEnabled
                map:                    editorMap
                currentMissionItems:    _visualItems
                myGeoFenceController:   _geoFenceController
                interactive:            _editingLayer == _layerUTMSP
                homePosition:           _missionController.plannedHomePosition
                planView:               true
                opacity:                _editingLayer != _layerUTMSP ? editorMap._nonInteractiveOpacity : 1
                resetCheck:             _resetGeofencePolygon
            }

            Connections {
                target: utmspEditor
                function onResetGeofencePolygonTriggered() {
                    resetTimer.start()
                }
            }
            Timer {
                id: resetTimer
                interval: 2500
                running: false
                repeat: false
                onTriggered: {
                    _resetGeofencePolygon = true
                }
            }
        }

        //-----------------------------------------------------------
        // Left tool strip
        ToolStrip {
            id:                 toolStrip
            anchors.margins:    _toolsMargin
            anchors.left:       parent.left
            anchors.top:        parent.top
            z:                  QGroundControl.zOrderWidgets
            maxHeight:          parent.height - toolStrip.y

            readonly property int fileButtonIndex:      0
            readonly property int takeoffButtonIndex:   1
            readonly property int waypointButtonIndex:  2
            readonly property int roiButtonIndex:       3
            readonly property int patternButtonIndex:   4
            readonly property int landButtonIndex:      5
            readonly property int centerButtonIndex:    6

            property bool _isRallyLayer:    _editingLayer == _layerRallyPoints
            property bool _isMissionLayer:  _editingLayer == _layerMission
            property bool _isUtmspLayer:     _editingLayer == _layerUTMSP

            ToolStripActionList {
                id: toolStripActionList
                model: [
                    ToolStripAction {
                        text:                   qsTr("File")
                        enabled:                !_planMasterController.syncInProgress
                        visible:                true
                        showAlternateIcon:      _planMasterController.dirty
                        iconSource:             "/qmlimages/MapSync.svg"
                        alternateIconSource:    "/qmlimages/MapSyncChanged.svg"
                        dropPanelComponent:     syncDropPanel
                    },
                    ToolStripAction {
                        text:       qsTr("Takeoff")
                        iconSource: "/res/takeoff.svg"
                        enabled:    _missionController.isInsertTakeoffValid
                        visible:    (toolStrip._isMissionLayer || toolStrip._isUtmspLayer) && !_planMasterController.controllerVehicle.rover
                        onTriggered: {
                            toolStrip.allAddClickBoolsOff()
                            insertTakeoffItemAfterCurrent()
                            _triggerSubmit = true
                        }
                    },
                    ToolStripAction {
                        id:                 addWaypointRallyPointAction
                        text:               _editingLayer == _layerRallyPoints ? qsTr("Rally Point") : qsTr("Waypoint")
                        iconSource:         "/qmlimages/MapAddMission.svg"
                        enabled:            toolStrip._isRallyLayer ? true : _missionController.flyThroughCommandsAllowed
                        visible:            toolStrip._isRallyLayer || toolStrip._isMissionLayer || toolStrip._isUtmspLayer
                        checkable:          true
                    },
                    ToolStripAction {
                        text:               _missionController.isROIActive ? qsTr("Cancel ROI") : qsTr("ROI")
                        iconSource:         "/qmlimages/MapAddMission.svg"
                        enabled:            !_missionController.onlyInsertTakeoffValid
                        visible:            toolStrip._isMissionLayer && !_root.isDispatchEntry && _planMasterController.controllerVehicle.roiModeSupported
                        checkable:          !_missionController.isROIActive
                        onCheckedChanged:   _addROIOnClick = checked
                        onTriggered: {
                            if (_missionController.isROIActive) {
                                toolStrip.allAddClickBoolsOff()
                                insertCancelROIAfterCurrent()
                            }
                        }
                        property bool myAddROIOnClick: _addROIOnClick
                        onMyAddROIOnClickChanged: checked = _addROIOnClick
                    },
                    ToolStripAction {
                        text:               _singleComplexItem ? _missionController.complexMissionItemNames[0] : qsTr("Pattern")
                        iconSource:         "/qmlimages/MapDrawShape.svg"
                        enabled:            _missionController.flyThroughCommandsAllowed
                        visible:            toolStrip._isMissionLayer && !_root.isDispatchEntry
                        dropPanelComponent: _singleComplexItem ? undefined : patternDropPanel
                        onTriggered: {
                            toolStrip.allAddClickBoolsOff()
                            if (_singleComplexItem) {
                                insertComplexItemAfterCurrent(_missionController.complexMissionItemNames[0])
                            }
                        }
                    },
                    ToolStripAction {
                        text:       _planMasterController.controllerVehicle.multiRotor
                                    ? qsTr("Return")
                                    : _missionController.isInsertLandValid && _missionController.hasLandItem
                                      ? qsTr("Alt Land")
                                      : qsTr("Land")
                        iconSource: "/res/rtl.svg"
                        enabled:    _missionController.isInsertLandValid
                        visible:    toolStrip._isMissionLayer || toolStrip._isUtmspLayer
                        onTriggered: {
                            toolStrip.allAddClickBoolsOff()
                            insertLandItemAfterCurrent()
                        }
                    },
                    ToolStripAction {
                        text:               qsTr("Center")
                        iconSource:         "/qmlimages/MapCenter.svg"
                        enabled:            true
                        visible:            true
                        dropPanelComponent: centerMapDropPanel
                    }
                ]
            }

            model: toolStripActionList.model

            function allAddClickBoolsOff() {
                _addROIOnClick =        false
                addWaypointRallyPointAction.checked = false
            }

            onDropped: allAddClickBoolsOff()
        }

        //-----------------------------------------------------------
        // Right pane for mission editing controls
        Rectangle {
            id:                 rightPanel
            height:             parent.height
            width:{
                 if(_utmspEnabled){
                     _rightPanelWidth + ScreenTools.defaultFontPixelWidth * 21.667
                 }
                 else{
                     _rightPanelWidth
                 }
             }
            color:              qgcPal.window
            opacity:            layerTabBar.visible ? 0.2 : 0
            anchors.bottom:     parent.bottom
            anchors.right:      parent.right
            anchors.rightMargin: _toolsMargin
        }
        //-------------------------------------------------------
        // Right Panel Controls
        Item {
            anchors.fill:           rightPanel
            anchors.topMargin:      _toolsMargin
            DeadMouseArea {
                anchors.fill:   parent
            }
            Column {
                id:                 rightControls
                spacing:            ScreenTools.defaultFontPixelHeight * 0.5
                anchors.left:       parent.left
                anchors.right:      parent.right
                anchors.top:        parent.top
                //-------------------------------------------------------
                // Mission Controls (Expanded)
                QGCTabBar {
                    id:         layerTabBar
                    width:      parent.width
                    visible:    QGroundControl.corePlugin.options.enablePlanViewSelector  && !_utmspEnabled
                    Component.onCompleted: currentIndex = 0
                    QGCTabButton {
                        text:       qsTr("Mission")
                    }
                    QGCTabButton {
                        text:       qsTr("Fence")
                        enabled:    _geoFenceController.supported
                    }
                    QGCTabButton {
                        text:       qsTr("Rally")
                        enabled:    _rallyPointController.supported
                    }
                }

                QGCTabBar {
                    id:         layerTabBarUTMSP
                    width:      parent.width
                    visible:    QGroundControl.corePlugin.options.enablePlanViewSelector && _utmspEnabled
                    QGCTabButton {
                        text:       qsTr("Mission")
                    }
                    QGCTabButton {
                        text:       qsTr("Rally")
                        enabled:    _rallyPointController.supported
                    }
                    QGCTabButton {
                        id: utmspbutton
                        text:       qsTr("UTM-Adapter")
                        visible: _utmspEnabled
                    }
                }
            }
            //-------------------------------------------------------
            // Mission Item Editor
            Item {
                id:                     missionItemEditor
                anchors.left:           parent.left
                anchors.right:          parent.right
                anchors.top:            rightControls.bottom
                anchors.topMargin:      ScreenTools.defaultFontPixelHeight * 0.25
                anchors.bottom:         parent.bottom
                anchors.bottomMargin:   ScreenTools.defaultFontPixelHeight * 0.25
                visible:                _editingLayer == _layerMission && !planControlColapsed
                QGCListView {
                    id:                 missionItemEditorListView
                    anchors.fill:       parent
                    spacing:            ScreenTools.defaultFontPixelHeight / 4
                    orientation:        ListView.Vertical
                    model:              _missionController.visualItems
                    cacheBuffer:        Math.max(height * 2, 0)
                    clip:               true
                    currentIndex:       _missionController.currentPlanViewSeqNum
                    highlightMoveDuration: 250
                    visible:            _editingLayer == _layerMission && !planControlColapsed
                    //-- List Elements
                    delegate: MissionItemEditor {
                        map:            editorMap
                        masterController:  _planMasterController
                        missionItem:    object
                        width:          missionItemEditorListView.width
                        readOnly:       false
                        onClicked: (sequenceNumber) => { _missionController.setCurrentPlanViewSeqNum(object.sequenceNumber, false) }
                        onRemove: {
                            var removeVIIndex = index
                            _missionController.removeVisualItem(removeVIIndex)
                            if (removeVIIndex >= _missionController.visualItems.count) {
                                removeVIIndex--
                            }
                        }
                        onSelectNextNotReadyItem:   selectNextNotReady()
                    }
                }
            }
            // GeoFence Editor
            GeoFenceEditor {
                anchors.top:            rightControls.bottom
                anchors.topMargin:      ScreenTools.defaultFontPixelHeight * 0.25
                anchors.bottom:         parent.bottom
                anchors.left:           parent.left
                anchors.right:          parent.right
                myGeoFenceController:   _geoFenceController
                flightMap:              editorMap
                visible:                _editingLayer == _layerGeoFence
            }

            // Rally Point Editor
            RallyPointEditorHeader {
                id:                     rallyPointHeader
                anchors.top:            rightControls.bottom
                anchors.topMargin:      ScreenTools.defaultFontPixelHeight * 0.25
                anchors.left:           parent.left
                anchors.right:          parent.right
                visible:                _editingLayer == _layerRallyPoints
                controller:             _rallyPointController
            }
            RallyPointItemEditor {
                id:                     rallyPointEditor
                anchors.top:            rallyPointHeader.bottom
                anchors.topMargin:      ScreenTools.defaultFontPixelHeight * 0.25
                anchors.left:           parent.left
                anchors.right:          parent.right
                visible:                _editingLayer == _layerRallyPoints && _rallyPointController.points.count
                rallyPoint:             _rallyPointController.currentRallyPoint
                controller:             _rallyPointController
            }
            UTMSPAdapterEditor{
                id: utmspEditor
                enabled:                 _utmspEnabled
                anchors.top:             rightControls.bottom
                anchors.topMargin:       ScreenTools.defaultFontPixelHeight * 0.25
                anchors.bottom:          parent.bottom
                anchors.left:            parent.left
                anchors.right:           parent.right
                currentMissionItems:     _visualItems
                myGeoFenceController:    _geoFenceController
                flightMap:               editorMap
                visible:                 _editingLayer == _layerUTMSP
                triggerSubmitButton:     _triggerSubmit
                resetRegisterFlightPlan: _resetRegisterFlightPlan
            }
        }

        QGCLabel {
            // Elevation provider notice on top of terrain plot
            readonly property string _licenseString: QGroundControl.elevationProviderNotice

            id:                         licenseLabel
            visible:                    terrainStatus.visible && _licenseString !== ""
            anchors.bottom:             terrainStatus.top
            anchors.horizontalCenter:   terrainStatus.horizontalCenter
            anchors.bottomMargin:       ScreenTools.defaultFontPixelWidth * 0.5
            font.pointSize:             ScreenTools.smallFontPointSize
            text:                       qsTr("Powered by %1").arg(_licenseString)
        }

        TerrainStatus {
            id:                 terrainStatus
            anchors.margins:    _toolsMargin
            anchors.leftMargin: 0
            anchors.left:       mapScale.left
            anchors.right:      rightPanel.left
            anchors.bottom:     parent.bottom
            height:             ScreenTools.defaultFontPixelHeight * 7
            missionController:  _missionController
            visible:            _internalVisible && _editingLayer === _layerMission && QGroundControl.corePlugin.options.showMissionStatus

            onSetCurrentSeqNum: _missionController.setCurrentPlanViewSeqNum(seqNum, true)

            property bool _internalVisible: _planViewSettings.showMissionItemStatus.rawValue

            function toggleVisible() {
                _internalVisible = !_internalVisible
                _planViewSettings.showMissionItemStatus.rawValue = _internalVisible
            }
        }

        MapScale {
            id:                     mapScale
            anchors.margins:        _toolsMargin
            anchors.bottom:         terrainStatus.visible ? terrainStatus.top : parent.bottom
            anchors.left:           toolStrip.y + toolStrip.height + _toolsMargin > mapScale.y ? toolStrip.right: parent.left
            mapControl:             editorMap
            buttonsOnLeft:          true
            terrainButtonVisible:   _editingLayer === _layerMission
            terrainButtonChecked:   terrainStatus.visible
            onTerrainButtonClicked: terrainStatus.toggleVisible()
        }
    }

    function showLoadFromFileOverwritePrompt(title) {
        mainWindow.showMessageDialog(title,
                                     qsTr("You have unsaved/unsent changes. Loading from a file will lose these changes. Are you sure you want to load from a file?"),
                                     Dialog.Yes | Dialog.Cancel,
                                     function() { _planMasterController.loadFromSelectedFile() } )
    }

    Component {
        id: createPlanRemoveAllPromptDialog

        QGCSimpleMessageDialog {
            title:      qsTr("Create Plan")
            text:       qsTr("Are you sure you want to remove current plan and create a new plan? ")
            buttons:    Dialog.Yes | Dialog.No

            property var mapCenter
            property var planCreator

            onAccepted: planCreator.createPlan(mapCenter)
        }
    }

    function clearButtonClicked() {
        mainWindow.showMessageDialog(qsTr("Clear"),
                                     qsTr("Are you sure you want to remove all mission items and clear the mission from the vehicle?"),
                                     Dialog.Yes | Dialog.Cancel,
                                     function() { _planMasterController.removeAllFromVehicle();
                                                  _missionController.setCurrentPlanViewSeqNum(0, true);
                                                  if(_utmspEnabled)
                                                    {_resetRegisterFlightPlan = true;
                                                      QGroundControl.utmspManager.utmspVehicle.triggerActivationStatusBar(false);
                                                      UTMSPStateStorage.startTimeStamp = "";
                                                      UTMSPStateStorage.showActivationTab = false;
                                                      UTMSPStateStorage.flightID = "";
                                                      UTMSPStateStorage.enableMissionUploadButton = false;
                                                      UTMSPStateStorage.indicatorPendingStatus = true;
                                                      UTMSPStateStorage.indicatorApprovedStatus = false;
                                                      UTMSPStateStorage.indicatorActivatedStatus = false;
                                                      UTMSPStateStorage.currentStateIndex = 0}})
    }

    //- ToolStrip ToolStripDropPanel Components

    Component {
        id: centerMapDropPanel

        CenterMapDropPanel {
            map:            editorMap
            fitFunctions:   mapFitFunctions
        }
    }

    Component {
        id: patternDropPanel

        ColumnLayout {
            spacing:    ScreenTools.defaultFontPixelWidth * 0.5

            QGCLabel { text: qsTr("Create complex pattern:") }

            Repeater {
                model: _missionController.complexMissionItemNames

                QGCButton {
                    text:               modelData
                    Layout.fillWidth:   true

                    onClicked: {
                        insertComplexItemAfterCurrent(modelData)
                        dropPanel.hide()
                    }
                }
            }
        } // Column
    }

    function downloadClicked(title) {
        if (_planMasterController.dirty) {
            mainWindow.showMessageDialog(title,
                                         qsTr("You have unsaved/unsent changes. Loading from the Vehicle will lose these changes. Are you sure you want to load from the Vehicle?"),
                                         Dialog.Yes | Dialog.Cancel,
                                         function() { _planMasterController.loadFromVehicle() })
        } else {
            _planMasterController.loadFromVehicle()
        }
    }

    Component {
        id: syncDropPanel

        ColumnLayout {
            id:         columnHolder
            width:      _root.isDispatchEntry ? Math.max(ScreenTools.defaultFontPixelWidth * 28, _root._dispatchLeafletWidth) : implicitWidth
            spacing:    _margin

            property string _overwriteText: qsTr("Plan overwrite")

            QGCLabel {
                id:                 unsavedChangedLabel
                Layout.fillWidth:   true
                wrapMode:           Text.WordWrap
                text:               globals.activeVehicle ?
                                        qsTr("You have unsaved changes. You should upload to your vehicle, or save to a file.") :
                                        qsTr("You have unsaved changes.")
                visible:            _planMasterController.dirty
            }

            SectionHeader {
                id:                 createSection
                Layout.fillWidth:   true
                text:               qsTr("Create Plan")
                showSpacer:         false
                visible:            !_root.isDispatchEntry
            }

            GridLayout {
                columns:            2
                columnSpacing:      _margin
                rowSpacing:         _margin
                Layout.fillWidth:   true
                visible:            createSection.visible && createSection.checked

                Repeater {
                    model: _planMasterController.planCreators

                    Rectangle {
                        id:     button
                        width:  ScreenTools.defaultFontPixelHeight * 7
                        height: planCreatorNameLabel.y + planCreatorNameLabel.height
                        color:  button.pressed || button.highlighted ? qgcPal.buttonHighlight : qgcPal.button

                        property bool highlighted: mouseArea.containsMouse
                        property bool pressed:     mouseArea.pressed

                        Image {
                            id:                 planCreatorImage
                            anchors.left:       parent.left
                            anchors.right:      parent.right
                            source:             object.imageResource
                            sourceSize.width:   width
                            fillMode:           Image.PreserveAspectFit
                            mipmap:             true
                        }

                        QGCLabel {
                            id:                     planCreatorNameLabel
                            anchors.top:            planCreatorImage.bottom
                            anchors.left:           parent.left
                            anchors.right:          parent.right
                            horizontalAlignment:    Text.AlignHCenter
                            text:                   object.name
                            color:                  button.pressed || button.highlighted ? qgcPal.buttonHighlightText : qgcPal.buttonText
                        }

                        QGCMouseArea {
                            id:                 mouseArea
                            anchors.fill:       parent
                            hoverEnabled:       true
                            preventStealing:    true
                            onClicked:          {
                                if (_planMasterController.containsItems) {
                                    createPlanRemoveAllPromptDialog.createObject(mainWindow, { mapCenter: _mapCenter(), planCreator: object }).open()
                                } else {
                                    object.createPlan(_mapCenter())
                                }
                                dropPanel.hide()
                            }

                            function _mapCenter() {
                                var centerPoint = Qt.point(editorMap.centerViewport.left + (editorMap.centerViewport.width / 2), editorMap.centerViewport.top + (editorMap.centerViewport.height / 2))
                                return editorMap.toCoordinate(centerPoint, false /* clipToViewPort */)
                            }
                        }
                    }
                }
            }

            SectionHeader {
                id:                 dispatchSection
                Layout.fillWidth:   true
                text:               qsTr("Dispatch Route")
                visible:            _root.isDispatchEntry
                checked:            true
            }

            ColumnLayout {
                Layout.fillWidth:   true
                spacing:            _margin
                visible:            dispatchSection.visible && dispatchSection.checked

                QGCLabel {
                    Layout.fillWidth:   true
                    wrapMode:           Text.WordWrap
                    text:               qsTr("Transit altitude is used for takeoff, route legs, climb-out after pickup or delivery, and the climb before RTL.")
                }

                GridLayout {
                    Layout.fillWidth:   true
                    columns:            2
                    columnSpacing:      _margin
                    rowSpacing:         _margin

                    QGCLabel { text: qsTr("Transit Altitude") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchTransitAltitudeText
                        inputMethodHints:   Qt.ImhFormattedNumbersOnly
                        onEditingFinished: {
                            _root._dispatchTransitAltitudeText = text.trim()
                            _root._syncDispatchMissionTemplate()
                        }
                    }

                    QGCLabel { text: qsTr("Altitude Reference") }
                    QGCComboBox {
                        Layout.fillWidth:   true
                        model:              _root._dispatchAltitudeModeOptions
                        textRole:           "text"
                        currentIndex:       _root._dispatchAltitudeModeOptionIndex(_root._dispatchAltitudeMode)
                        onActivated: (index) => _root._dispatchSetAltitudeMode(_root._dispatchAltitudeModeOptions[index].value)
                    }
                }

                QGCCheckBox {
                    text:       qsTr("Pickup from separate location")
                    checked:    _root._dispatchPickupEnabled
                    onClicked: {
                        _root._dispatchPickupEnabled = checked
                        _root._syncDispatchMissionTemplate()
                    }
                }

                QGCLabel {
                    Layout.fillWidth:   true
                    wrapMode:           Text.WordWrap
                    text:               qsTr("If unchecked, pickup is assumed to be from base.")
                }

                GridLayout {
                    Layout.fillWidth:   true
                    columns:            2
                    columnSpacing:      _margin
                    rowSpacing:         _margin
                    visible:            _root._dispatchPickupEnabled

                    QGCLabel { text: qsTr("Pickup lat,lon") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchPickupCoordinateText
                        placeholderText:    qsTr("latitude, longitude")
                        onEditingFinished: {
                            _root._dispatchPickupCoordinateText = text.trim()
                            _root._dispatchApplyCoordinateText(true)
                        }
                    }

                    QGCLabel { text: qsTr("Pickup Alt (loiter)") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchPickupAltitudeText
                        inputMethodHints:   Qt.ImhFormattedNumbersOnly
                        onEditingFinished: {
                            _root._dispatchPickupAltitudeText = text.trim()
                            _root._syncDispatchMissionTemplate()
                        }
                    }

                    QGCLabel { text: qsTr("Pickup Continue") }
                    QGCComboBox {
                        Layout.fillWidth:   true
                        model:              _root._dispatchStopModeOptions
                        textRole:           "text"
                        currentIndex:       _root._dispatchPickupStopMode
                        onActivated: (index) => {
                            _root._dispatchPickupStopMode = _root._dispatchStopModeOptions[index].value
                            _dispatchPlannerSettings.pickupStopMode = _root._dispatchPickupStopMode
                            _root._syncDispatchMissionTemplate()
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth:   true
                    columns:            2
                    columnSpacing:      _margin
                    rowSpacing:         _margin

                    QGCLabel { text: qsTr("Delivery lat,lon") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchDeliveryCoordinateText
                        placeholderText:    qsTr("latitude, longitude")
                        onEditingFinished: {
                            _root._dispatchDeliveryCoordinateText = text.trim()
                            _root._dispatchApplyCoordinateText(false)
                        }
                    }

                    QGCLabel { text: qsTr("Delivery Alt (loiter)") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchDeliveryAltitudeText
                        inputMethodHints:   Qt.ImhFormattedNumbersOnly
                        onEditingFinished: {
                            _root._dispatchDeliveryAltitudeText = text.trim()
                            _root._syncDispatchMissionTemplate()
                        }
                    }

                    QGCLabel { text: qsTr("Delivery Continue") }
                    QGCComboBox {
                        Layout.fillWidth:   true
                        model:              _root._dispatchStopModeOptions
                        textRole:           "text"
                        currentIndex:       _root._dispatchDeliveryStopMode
                        onActivated: (index) => {
                            _root._dispatchDeliveryStopMode = _root._dispatchStopModeOptions[index].value
                            _dispatchPlannerSettings.deliveryStopMode = _root._dispatchDeliveryStopMode
                            _root._syncDispatchMissionTemplate()
                        }
                    }

                    QGCLabel { text: qsTr("Payload Operation") }
                    QGCComboBox {
                        Layout.fillWidth:   true
                        model:              _root._dispatchPayloadOptions
                        textRole:           "text"
                        currentIndex:       _root._dispatchPayloadOptionIndex(_root._dispatchPayloadMode)
                        onActivated: (index) => _root._dispatchSetDeliveryPayloadMode(_root._dispatchPayloadOptions[index].value)
                    }
                }

                QGCLabel {
                    Layout.fillWidth:   true
                    wrapMode:           Text.WordWrap
                    visible:            _root._dispatchPayloadMode === _root._dispatchPayloadPwmWinch
                    text:               qsTr("PWM winch settings apply to pickup and delivery. Nexus sends raw servo output and PWM values using ArduPilot servo commands.")
                }

                GridLayout {
                    Layout.fillWidth:   true
                    columns:            2
                    columnSpacing:      _margin
                    rowSpacing:         _margin
                    visible:            _root._dispatchPayloadMode === _root._dispatchPayloadPwmWinch

                    QGCLabel { text: qsTr("Winch Servo Output") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchWinchServoOutputText
                        inputMethodHints:   Qt.ImhDigitsOnly
                        placeholderText:    qsTr("e.g. 8")
                        onEditingFinished: {
                            _root._dispatchWinchServoOutputText = text.trim()
                            _root._dispatchPersistWinchConfig()
                        }
                    }

                    QGCLabel { text: qsTr("Lower Winch PWM") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchWinchLowerPwmText
                        inputMethodHints:   Qt.ImhDigitsOnly
                        placeholderText:    qsTr("e.g. 1900")
                        onEditingFinished: {
                            _root._dispatchWinchLowerPwmText = text.trim()
                            _root._dispatchPersistWinchConfig()
                        }
                    }

                    QGCLabel { text: qsTr("Retract Winch PWM") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchWinchRetractPwmText
                        inputMethodHints:   Qt.ImhDigitsOnly
                        placeholderText:    qsTr("e.g. 1100")
                        onEditingFinished: {
                            _root._dispatchWinchRetractPwmText = text.trim()
                            _root._dispatchPersistWinchConfig()
                        }
                    }

                    QGCLabel { text: qsTr("Pause Winch PWM") }
                    QGCTextField {
                        Layout.fillWidth:   true
                        text:               _root._dispatchWinchPausePwmText
                        inputMethodHints:   Qt.ImhDigitsOnly
                        placeholderText:    qsTr("Optional neutral PWM")
                        onEditingFinished: {
                            _root._dispatchWinchPausePwmText = text.trim()
                            _root._dispatchPersistWinchConfig()
                        }
                    }

                    QGCLabel {
                        visible:    _root._dispatchPickupStopMode === _root._dispatchStopModeAuto || _root._dispatchDeliveryStopMode === _root._dispatchStopModeAuto
                        text:       qsTr("Lower Time (s)")
                    }
                    QGCTextField {
                        visible:            _root._dispatchPickupStopMode === _root._dispatchStopModeAuto || _root._dispatchDeliveryStopMode === _root._dispatchStopModeAuto
                        Layout.fillWidth:   true
                        text:               _root._dispatchWinchLowerTimeText
                        inputMethodHints:   Qt.ImhFormattedNumbersOnly
                        placeholderText:    qsTr("e.g. 3")
                        onEditingFinished: {
                            _root._dispatchWinchLowerTimeText = text.trim()
                            _root._dispatchPersistWinchConfig()
                        }
                    }

                    QGCLabel {
                        visible:    _root._dispatchPickupStopMode === _root._dispatchStopModeAuto || _root._dispatchDeliveryStopMode === _root._dispatchStopModeAuto
                        text:       qsTr("Retract Time (s)")
                    }
                    QGCTextField {
                        visible:            _root._dispatchPickupStopMode === _root._dispatchStopModeAuto || _root._dispatchDeliveryStopMode === _root._dispatchStopModeAuto
                        Layout.fillWidth:   true
                        text:               _root._dispatchWinchRetractTimeText
                        inputMethodHints:   Qt.ImhFormattedNumbersOnly
                        placeholderText:    qsTr("e.g. 3")
                        onEditingFinished: {
                            _root._dispatchWinchRetractTimeText = text.trim()
                            _root._dispatchPersistWinchConfig()
                        }
                    }
                }

                QGCLabel {
                    Layout.fillWidth:   true
                    wrapMode:           Text.WordWrap
                    color:              qgcPal.warningText
                    visible:            _root._dispatchPayloadMode === _root._dispatchPayloadPwmWinch && (!_root._dispatchDeliveryWinchConfigured() || ((_root._dispatchPickupStopMode === _root._dispatchStopModeAuto || _root._dispatchDeliveryStopMode === _root._dispatchStopModeAuto) && !_root._dispatchWinchTimingsConfigured()))
                    text:               qsTr("Set the winch output and PWM values before flight. If any stop is Auto, also set lower and retract times. ArduPilot executes the raw PWM you send.")
                }
            }

            SectionHeader {
                id:                 storageSection
                Layout.fillWidth:   true
                text:               qsTr("Storage")
            }

            GridLayout {
                columns:            3
                rowSpacing:         _margin
                columnSpacing:      ScreenTools.defaultFontPixelWidth
                visible:            storageSection.checked

                QGCButton {
                    text:               qsTr("Open...")
                    Layout.fillWidth:   true
                    enabled:            !_planMasterController.syncInProgress
                    onClicked: {
                        dropPanel.hide()
                        if (_planMasterController.dirty) {
                            showLoadFromFileOverwritePrompt(columnHolder._overwriteText)
                        } else {
                            _planMasterController.loadFromSelectedFile()
                        }
                    }
                }

                QGCButton {
                    text:               qsTr("Save")
                    Layout.fillWidth:   true
                    enabled:            !_planMasterController.syncInProgress && _planMasterController.currentPlanFile !== ""
                    onClicked: {
                        dropPanel.hide()
                        if(_planMasterController.currentPlanFile !== "") {
                            _planMasterController.saveToCurrent()
                        } else {
                            _planMasterController.saveToSelectedFile()
                        }
                    }
                }

                QGCButton {
                    text:               qsTr("Save As...")
                    Layout.fillWidth:   true
                    enabled:            !_planMasterController.syncInProgress && _planMasterController.containsItems
                    onClicked: {
                        dropPanel.hide()
                        _planMasterController.saveToSelectedFile()
                    }
                }

                QGCButton {
                    Layout.columnSpan:  3
                    Layout.fillWidth:   true
                    text:               qsTr("Save Mission Waypoints As KML...")
                    enabled:            !_planMasterController.syncInProgress && _visualItems.count > 1
                    onClicked: {
                        // First point does not count
                        if (_visualItems.count < 2) {
                            mainWindow.showMessageDialog(qsTr("KML"), qsTr("You need at least one item to create a KML."))
                            return
                        }
                        dropPanel.hide()
                        _planMasterController.saveKmlToSelectedFile()
                    }
                }
            }

            SectionHeader {
                id:                 vehicleSection
                Layout.fillWidth:   true
                text:               qsTr("Vehicle")
            }

            RowLayout {
                Layout.fillWidth:   true
                spacing:            _margin
                visible:            vehicleSection.checked

                QGCButton {
                    text:               qsTr("Upload")
                    Layout.fillWidth:   true
                    enabled:            !_planMasterController.offline && !_planMasterController.syncInProgress && _planMasterController.containsItems
                    visible:            !QGroundControl.corePlugin.options.disableVehicleConnection
                    onClicked: {
                        dropPanel.hide()
                        _planMasterController.upload()
                    }
                }

                QGCButton {
                    text:               qsTr("Download")
                    Layout.fillWidth:   true
                    enabled:            !_planMasterController.offline && !_planMasterController.syncInProgress
                    visible:            !QGroundControl.corePlugin.options.disableVehicleConnection

                    onClicked: {
                        dropPanel.hide()
                        downloadClicked(columnHolder._overwriteText)
                    }
                }

                QGCButton {
                    text:               qsTr("Clear")
                    Layout.fillWidth:   true
                    Layout.columnSpan:  2
                    enabled:            !_planMasterController.offline && !_planMasterController.syncInProgress
                    visible:            !QGroundControl.corePlugin.options.disableVehicleConnection
                    onClicked: {
                        dropPanel.hide()
                        clearButtonClicked()
                    }
                }
            }
        }
    }

    Connections {
        target: utmspEditor
        function onVehicleIDSent(id) {
            _vehicleID = id
        }
    }
    Connections {
        target: utmspEditor
        function onRemoveFlightPlanTriggered() {
            _planMasterController.removeAllFromVehicle();
            _missionController.setCurrentPlanViewSeqNum(0, true);
            if(_utmspEnabled){_resetRegisterFlightPlan = true}
        }
    }
}
