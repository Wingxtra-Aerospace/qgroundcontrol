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
import QtCore

import QGroundControl
import QGroundControl.Controls
import QGroundControl.Palette
import QGroundControl.ScreenTools

Item {
    id: dispatchStopRoot
    visible: false

    property var missionController

    readonly property var _activeVehicle:                    QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool _vehicleArmed:                    _activeVehicle ? _activeVehicle.armed : false
    readonly property bool _vehicleInMissionFlightMode:      _activeVehicle ? (_activeVehicle.flightMode === _activeVehicle.missionFlightMode) : false
    readonly property int _mavCmdWaypoint:                   16
    readonly property int _mavCmdLoiterUnlim:                17
    readonly property int _mavCmdLoiterToAlt:                31
    readonly property int _mavCmdRTL:                        20
    readonly property int _dispatchStopModeAuto:             0
    readonly property int _dispatchStopModeConfirm:          1
    readonly property int _dispatchPayloadNone:              0
    readonly property int _dispatchPayloadPwmWinch:          1
    readonly property int _manualWinchStageIdle:             0
    readonly property int _manualWinchStageLowered:          1
    readonly property int _manualWinchStageRetracted:        2
    readonly property int _autoWinchStateIdle:               0
    readonly property int _autoWinchStateLowering:           1
    readonly property int _autoWinchStateRetracting:         2
    readonly property int _autoWinchStateRetracted:          3
    readonly property int _abortStateIdle:                   0
    readonly property int _abortStateClimbing:               1
    readonly property int _abortStateRTL:                    2
    readonly property real _promptDistanceToleranceMeters:   10.0
    readonly property real _promptAltitudeToleranceMeters:   1.5
    readonly property real _promptGroundSpeedTolerance:      1.5
    readonly property real _promptClimbRateTolerance:        0.5

    property int _currentConfirmSequence:                    -1
    property string _currentPromptKey:                       ""
    property string _currentStopLabel:                       ""
    property string _currentStopRole:                        ""
    property bool _confirmPromptConsumed:                    false
    property var _dialogInstance:                            null
    property var _dismissedPromptKeys:                       ({})
    property int _manualWinchStage:                          _manualWinchStageIdle
    property bool _manualWinchHoldActive:                    false
    property int _autoWinchState:                            _autoWinchStateIdle
    property var _payloadSequenceVehicle:                    null
    property int _payloadContinueSequence:                   -1
    property var _abortSequenceVehicle:                      null
    property real _abortTargetAltitudeRel:                   NaN
    property int _abortState:                                _abortStateIdle
    property int _abortAltitudeStableSamples:                0
    readonly property real _abortAltitudeToleranceMeters:    1.0
    readonly property int _abortAltitudeStableSampleTarget:  3
    readonly property bool suppressContinueMissionPrompt:    _abortSequenceActive() ||
                                                             _autoWinchSequenceActive() ||
                                                             (_currentConfirmSequence >= 0 && !_confirmPromptConsumed)

    Settings {
        id:         _dispatchPlannerSettings
        category:   "DispatchPlanner"

        property int pickupStopMode:     dispatchStopRoot._dispatchStopModeConfirm
        property int deliveryStopMode:   dispatchStopRoot._dispatchStopModeConfirm
        property int payloadMode: dispatchStopRoot._dispatchPayloadNone
        property int winchServoOutput:   0
        property int winchLowerPwm:      0
        property int winchRetractPwm:    0
        property int winchPausePwm:      0
        property bool winchHoldToRunMode: false
        property real winchLowerTimeSecs:   3
        property real winchRetractTimeSecs: 3
    }

    Timer {
        id:             autoWinchLowerTimer
        repeat:         false
        onTriggered: {
            dispatchStopRoot._autoWinchState = dispatchStopRoot._autoWinchStateRetracting
            dispatchStopRoot._sendWinchServoAction(false)
            autoWinchRetractTimer.interval = Math.max(0, _dispatchPlannerSettings.winchRetractTimeSecs) * 1000
            autoWinchRetractTimer.start()
        }
    }

    Timer {
        id:             autoWinchRetractTimer
        repeat:         false
        onTriggered: {
            dispatchStopRoot._autoWinchState = dispatchStopRoot._autoWinchStateRetracted
            autoWinchCloseTimer.start()
        }
    }

    Timer {
        id:             autoWinchCloseTimer
        interval:       700
        repeat:         false
        onTriggered:    dispatchStopRoot._continueMissionAfterPayloadSequence()
    }

    Timer {
        id:             abortSequenceTimer
        interval:       400
        repeat:         true
        onTriggered:    dispatchStopRoot._checkAbortSequenceProgress()
    }

    function _coordinatesMatch(leftCoordinate, rightCoordinate) {
        if (!leftCoordinate || !rightCoordinate || !leftCoordinate.isValid || !rightCoordinate.isValid) {
            return false
        }

        return leftCoordinate.distanceTo(rightCoordinate) < 0.5
    }

    function _dispatchStopDescriptors() {
        const descriptors = []
        if (!missionController || !missionController.visualItems) {
            return descriptors
        }

        const visualItems = missionController.visualItems
        for (let index = 1; index < visualItems.count - 1; index++) {
            const loiterItem = visualItems.get(index)
            if (!loiterItem || !loiterItem.isSimpleItem || loiterItem.command !== _mavCmdLoiterToAlt) {
                continue
            }

            const transitItem = visualItems.get(index - 1)
            if (!transitItem || !transitItem.isSimpleItem || transitItem.command !== _mavCmdWaypoint) {
                continue
            }
            if (!_coordinatesMatch(transitItem.coordinate, loiterItem.coordinate)) {
                continue
            }

            let confirmIndex = -1
            let climbIndex = index + 1
            const candidateConfirmItem = visualItems.get(climbIndex)
            if (candidateConfirmItem &&
                    candidateConfirmItem.isSimpleItem &&
                    candidateConfirmItem.command === _mavCmdLoiterUnlim &&
                    _coordinatesMatch(candidateConfirmItem.coordinate, loiterItem.coordinate)) {
                confirmIndex = climbIndex
                climbIndex++
            }

            const climbItem = visualItems.get(climbIndex)
            if (!climbItem || !climbItem.isSimpleItem || climbItem.command !== _mavCmdWaypoint) {
                continue
            }
            if (!_coordinatesMatch(climbItem.coordinate, loiterItem.coordinate)) {
                continue
            }

            descriptors.push({
                loiterIndex:         index,
                confirmIndex:        confirmIndex,
                confirmSequence:     confirmIndex >= 0 ? visualItems.get(confirmIndex).sequenceNumber : -1,
                continueSequence:    climbItem.sequenceNumber,
                stopCoordinate:      loiterItem.coordinate,
                loiterAltitude:      loiterItem.specifiesAltitude ? loiterItem.altitude.rawValue : Number.NaN,
                loiterAltitudeMode:  loiterItem.altitudeMode,
            })
        }

        for (let stopIndex = 0; stopIndex < descriptors.length; stopIndex++) {
            if (descriptors.length === 1) {
                descriptors[stopIndex].stopLabel = qsTr("Delivery")
                descriptors[stopIndex].stopRole = "delivery"
            } else if (stopIndex === 0) {
                descriptors[stopIndex].stopLabel = qsTr("Pickup")
                descriptors[stopIndex].stopRole = "pickup"
            } else if (stopIndex === descriptors.length - 1) {
                descriptors[stopIndex].stopLabel = qsTr("Delivery")
                descriptors[stopIndex].stopRole = "delivery"
            } else {
                descriptors[stopIndex].stopLabel = qsTr("Dispatch Stop %1").arg(stopIndex + 1)
                descriptors[stopIndex].stopRole = "dispatch-stop"
            }
        }

        return descriptors
    }

    function _currentDispatchStopDescriptor() {
        if (!missionController || missionController.currentMissionIndex < 0) {
            return null
        }

        const currentSequence = missionController.currentMissionIndex
        const descriptors = _dispatchStopDescriptors()
        for (let index = 0; index < descriptors.length; index++) {
            if (descriptors[index].confirmSequence === currentSequence) {
                return descriptors[index]
            }
        }

        return null
    }

    function _promptKey(vehicle, descriptor) {
        if (!vehicle || !descriptor || descriptor.confirmSequence < 0) {
            return ""
        }

        return vehicle.id + ":" + descriptor.confirmSequence
    }

    function _isDeliveryWinchConfirmation() {
        return _dispatchPlannerSettings.payloadMode === _dispatchPayloadPwmWinch
    }

    function _activeVehicleGroundSpeed() {
        if (!_activeVehicle || !_activeVehicle.vehicle || !_activeVehicle.vehicle.groundSpeed) {
            return Number.NaN
        }

        const rawValue = _activeVehicle.vehicle.groundSpeed.rawValue
        return isNaN(rawValue) ? Number.NaN : rawValue
    }

    function _activeVehicleClimbRate() {
        if (!_activeVehicle || !_activeVehicle.vehicle || !_activeVehicle.vehicle.climbRate) {
            return Number.NaN
        }

        const rawValue = _activeVehicle.vehicle.climbRate.rawValue
        return isNaN(rawValue) ? Number.NaN : rawValue
    }

    function _descriptorReadyForPrompt(descriptor) {
        if (!_activeVehicle || !descriptor || !descriptor.stopCoordinate || !descriptor.stopCoordinate.isValid) {
            return false
        }
        if (!_activeVehicle.coordinate || !_activeVehicle.coordinate.isValid) {
            return false
        }

        if (_activeVehicle.coordinate.distanceTo(descriptor.stopCoordinate) > _promptDistanceToleranceMeters) {
            return false
        }

        const groundSpeed = _activeVehicleGroundSpeed()
        if (!isNaN(groundSpeed) && groundSpeed > _promptGroundSpeedTolerance) {
            return false
        }

        const climbRate = _activeVehicleClimbRate()
        if (!isNaN(climbRate) && Math.abs(climbRate) > _promptClimbRateTolerance) {
            return false
        }

        if (descriptor.loiterAltitudeMode === QGroundControl.AltitudeModeRelative) {
            const currentAltitude = _activeVehicle.altitudeRelative ? _activeVehicle.altitudeRelative.rawValue : Number.NaN
            if (isNaN(currentAltitude) || isNaN(descriptor.loiterAltitude)) {
                return false
            }
            if (Math.abs(currentAltitude - descriptor.loiterAltitude) > _promptAltitudeToleranceMeters) {
                return false
            }
        }

        return true
    }

    function _autoWinchSequenceActive() {
        return _autoWinchState !== _autoWinchStateIdle
    }

    function _abortSequenceActive() {
        return _abortState !== _abortStateIdle
    }

    function _winchServoConfigured() {
        return _dispatchPlannerSettings.winchServoOutput > 0 &&
                _dispatchPlannerSettings.winchLowerPwm >= 500 && _dispatchPlannerSettings.winchLowerPwm <= 2500 &&
                _dispatchPlannerSettings.winchRetractPwm >= 500 && _dispatchPlannerSettings.winchRetractPwm <= 2500
    }

    function _sendWinchServoAction(lowerWinch) {
        const targetVehicle = _payloadSequenceVehicle ? _payloadSequenceVehicle : _activeVehicle
        if (!targetVehicle || !_winchServoConfigured()) {
            return
        }

        targetVehicle.sendServoAction(
                    _dispatchPlannerSettings.winchServoOutput,
                    lowerWinch ? _dispatchPlannerSettings.winchLowerPwm : _dispatchPlannerSettings.winchRetractPwm)
    }

    function _winchPauseConfigured() {
        return _dispatchPlannerSettings.winchPausePwm >= 500 && _dispatchPlannerSettings.winchPausePwm <= 2500
    }

    function _winchHoldMode() {
        return _dispatchPlannerSettings.winchHoldToRunMode
    }

    function _winchHoldControlsEnabled() {
        return _winchServoConfigured()
    }

    // Neutral used on release: configured Pause PWM, otherwise midpoint of Lower/Retract
    function _winchHoldNeutralPwm() {
        return _winchPauseConfigured()
                ? _dispatchPlannerSettings.winchPausePwm
                : Math.round((_dispatchPlannerSettings.winchLowerPwm + _dispatchPlannerSettings.winchRetractPwm) / 2)
    }

    function _sendWinchPause() {
        const targetVehicle = _payloadSequenceVehicle ? _payloadSequenceVehicle : _activeVehicle
        if (!targetVehicle || !_winchHoldControlsEnabled()) {
            return
        }
        targetVehicle.sendServoAction(_dispatchPlannerSettings.winchServoOutput, _winchHoldNeutralPwm())
    }

    // Hold-to-run: run the winch while held, return to pause (neutral) on release
    function _handleManualHoldPressedChanged(pressed, lowerWinch) {
        if (!_winchHoldMode() || !_isManualWinchStop()) {
            return
        }
        if (pressed) {
            if (!_winchHoldControlsEnabled()) {
                return
            }
            _manualWinchHoldActive = true
            _sendWinchServoAction(lowerWinch)
            _manualWinchStage = lowerWinch ? _manualWinchStageLowered : _manualWinchStageRetracted
        } else if (_manualWinchHoldActive) {
            _manualWinchHoldActive = false
            _sendWinchPause()
        }
    }

    function _releaseManualWinchHold() {
        if (_manualWinchHoldActive) {
            _manualWinchHoldActive = false
            _sendWinchPause()
        }
    }

    function _stopModeForRole(stopRole) {
        if (stopRole === "pickup") {
            return _dispatchPlannerSettings.pickupStopMode === _dispatchStopModeAuto ? _dispatchStopModeAuto : _dispatchStopModeConfirm
        }
        return _dispatchPlannerSettings.deliveryStopMode === _dispatchStopModeAuto ? _dispatchStopModeAuto : _dispatchStopModeConfirm
    }

    function _currentStopMode() {
        return _stopModeForRole(_currentStopRole)
    }

    function _autoWinchConfigured() {
        return _winchServoConfigured() &&
                _dispatchPlannerSettings.winchLowerTimeSecs >= 0 &&
                _dispatchPlannerSettings.winchRetractTimeSecs >= 0
    }

    function _isManualWinchStop() {
        return _isDeliveryWinchConfirmation() && _currentStopMode() === 1
    }

    function _isAutoWinchStop() {
        return _isDeliveryWinchConfirmation() && _currentStopMode() === 0
    }

    function _sendManualLowerWinch() {
        if (!_isManualWinchStop() || _manualWinchStage !== _manualWinchStageIdle) {
            return
        }
        _sendWinchServoAction(true)
        _manualWinchStage = _manualWinchStageLowered
    }

    function _sendManualRetractWinch() {
        if (!_isManualWinchStop() || _manualWinchStage !== _manualWinchStageLowered) {
            return
        }
        _sendWinchServoAction(false)
        _manualWinchStage = _manualWinchStageRetracted
    }

    function _startAutoWinchSequence() {
        const descriptor = _currentDispatchStopDescriptor()
        if (!_isAutoWinchStop() || !_autoWinchConfigured() || !_activeVehicle || !descriptor) {
            return
        }

        _confirmPromptConsumed = true
        _payloadSequenceVehicle = _activeVehicle
        _payloadContinueSequence = descriptor.continueSequence
        _autoWinchState = _autoWinchStateLowering
        _sendWinchServoAction(true)
        autoWinchCloseTimer.stop()
        autoWinchRetractTimer.stop()
        autoWinchLowerTimer.interval = Math.max(0, _dispatchPlannerSettings.winchLowerTimeSecs) * 1000
        autoWinchLowerTimer.start()
    }

    function _continueMissionAfterPayloadSequence() {
        if (_payloadSequenceVehicle && _payloadContinueSequence >= 0) {
            _payloadSequenceVehicle.setCurrentMissionSequence(_payloadContinueSequence)
        }
        if (_dialogInstance) {
            _dialogInstance.closedByAction = true
        }
        _clearPromptState()
        _closeDispatchStopDialog()
    }

    function _clearPromptState() {
        _releaseManualWinchHold()
        autoWinchLowerTimer.stop()
        autoWinchRetractTimer.stop()
        autoWinchCloseTimer.stop()
        _manualWinchStage = _manualWinchStageIdle
        _autoWinchState = _autoWinchStateIdle
        _payloadSequenceVehicle = null
        _payloadContinueSequence = -1
    }

    function _dispatchItemForSequence(sequenceNumber) {
        if (!missionController || !missionController.visualItems || sequenceNumber < 0) {
            return null
        }

        const visualItems = missionController.visualItems
        for (let index = 0; index < visualItems.count; index++) {
            const item = visualItems.get(index)
            if (item && item.sequenceNumber === sequenceNumber) {
                return item
            }
        }

        return null
    }

    function _dispatchHomeAltitudeAMSL() {
        const vehicleHome = _activeVehicle ? _activeVehicle.homePosition : null
        if (vehicleHome && vehicleHome.isValid && !isNaN(vehicleHome.altitude)) {
            return vehicleHome.altitude
        }

        const plannedHome = missionController ? missionController.plannedHomePosition : null
        if (plannedHome && plannedHome.isValid && !isNaN(plannedHome.altitude)) {
            return plannedHome.altitude
        }

        return Number.NaN
    }

    function _relativeAltitudeForMissionItem(item) {
        if (!item || !item.specifiesAltitude) {
            return Number.NaN
        }

        const altitudeValue = item.altitude.rawValue
        if (isNaN(altitudeValue)) {
            return Number.NaN
        }

        if (item.altitudeMode === QGroundControl.AltitudeModeRelative) {
            return altitudeValue
        }

        const homeAltitudeAMSL = _dispatchHomeAltitudeAMSL()
        if (isNaN(homeAltitudeAMSL)) {
            return Number.NaN
        }

        if (item.altitudeMode === QGroundControl.AltitudeModeAbsolute) {
            return altitudeValue - homeAltitudeAMSL
        }

        if (item.altitudeMode === QGroundControl.AltitudeModeCalcAboveTerrain ||
                item.altitudeMode === QGroundControl.AltitudeModeTerrainFrame) {
            const targetAltitudeAMSL = item.amslAltAboveTerrain ? item.amslAltAboveTerrain.rawValue : Number.NaN
            if (!isNaN(targetAltitudeAMSL)) {
                return targetAltitudeAMSL - homeAltitudeAMSL
            }
        }

        return Number.NaN
    }

    function _targetAbortTransitAltitude(descriptor) {
        const continueItem = descriptor ? _dispatchItemForSequence(descriptor.continueSequence) : null
        const continueAltitude = _relativeAltitudeForMissionItem(continueItem)
        if (!isNaN(continueAltitude)) {
            return continueAltitude
        }

        const takeoffItem = missionController ? missionController.takeoffMissionItem : null
        const takeoffAltitude = _relativeAltitudeForMissionItem(takeoffItem)
        if (!isNaN(takeoffAltitude)) {
            return takeoffAltitude
        }

        return Number.NaN
    }

    function _clearAbortSequence() {
        abortSequenceTimer.stop()
        _abortSequenceVehicle = null
        _abortTargetAltitudeRel = Number.NaN
        _abortState = _abortStateIdle
        _abortAltitudeStableSamples = 0
    }

    function _beginAbortSequence(vehicle, targetAltitude) {
        _abortSequenceVehicle = vehicle
        _abortTargetAltitudeRel = targetAltitude
        _currentConfirmSequence = -1
        _currentPromptKey = ""
        _abortAltitudeStableSamples = 0

        const currentAltitude = vehicle.altitudeRelative ? vehicle.altitudeRelative.rawValue : Number.NaN
        if (!isNaN(targetAltitude) && !isNaN(currentAltitude) &&
                targetAltitude > currentAltitude + _abortAltitudeToleranceMeters) {
            _abortState = _abortStateClimbing
            vehicle.guidedModeGotoLocationWithRelativeAltitude(vehicle.coordinate, targetAltitude)
        } else {
            _abortState = _abortStateRTL
            vehicle.guidedModeRTL(false)
        }

        abortSequenceTimer.start()
    }

    function _checkAbortSequenceProgress() {
        if (!_abortSequenceVehicle || !_abortSequenceVehicle.armed) {
            _resetDispatchStopState()
            return
        }

        const currentAltitude = _abortSequenceVehicle.altitudeRelative ? _abortSequenceVehicle.altitudeRelative.rawValue : Number.NaN
        const climbRate = (_abortSequenceVehicle.vehicle && _abortSequenceVehicle.vehicle.climbRate) ? _abortSequenceVehicle.vehicle.climbRate.rawValue : Number.NaN

        if (_abortState === _abortStateClimbing) {
            if (isNaN(currentAltitude) || isNaN(_abortTargetAltitudeRel)) {
                return
            }

            if (currentAltitude >= (_abortTargetAltitudeRel - _abortAltitudeToleranceMeters) &&
                    (isNaN(climbRate) || Math.abs(climbRate) <= _promptClimbRateTolerance)) {
                _abortAltitudeStableSamples++
            } else {
                _abortAltitudeStableSamples = 0
            }

            if (_abortAltitudeStableSamples >= _abortAltitudeStableSampleTarget) {
                _abortAltitudeStableSamples = 0
                _abortState = _abortStateRTL
                _abortSequenceVehicle.guidedModeRTL(false)
            }
            return
        }

        if (_abortState === _abortStateRTL) {
            const inRTL = _abortSequenceVehicle.flightMode === _abortSequenceVehicle.rtlFlightMode ||
                    _abortSequenceVehicle.flightMode === _abortSequenceVehicle.smartRTLFlightMode
            if (!inRTL) {
                return
            }

            _resetDispatchStopState()
        }
    }

    function _startAbortSequence(descriptor) {
        if (!_activeVehicle || !descriptor) {
            return
        }

        _clearPromptState()
        _confirmPromptConsumed = true

        const targetAltitude = _targetAbortTransitAltitude(descriptor)
        _beginAbortSequence(_activeVehicle, targetAltitude)
    }

    function _closeDispatchStopDialog() {
        if (_dialogInstance) {
            _dialogInstance.close()
        }
    }

    function _resetDispatchStopState() {
        _clearPromptState()
        _clearAbortSequence()
        _closeDispatchStopDialog()
        _currentConfirmSequence = -1
        _currentPromptKey = ""
        _currentStopLabel = ""
        _currentStopRole = ""
        _confirmPromptConsumed = false
    }

    function _openDispatchStopDialog() {
        if (_dialogInstance || !_activeVehicle || _currentConfirmSequence < 0) {
            return
        }

        const dialog = dispatchStopConfirmDialogComponent.createObject(mainWindow)
        if (!dialog) {
            return
        }

        _dialogInstance = dialog
        dialog.closed.connect(function() {
            _releaseManualWinchHold()
            if (_dialogInstance === dialog) {
                if (!dialog.closedByAction && dialog.promptKey.length > 0) {
                    _dismissedPromptKeys[dialog.promptKey] = true
                }
                _dialogInstance = null
            }
            dialog.destroy()
        })
        dialog.open()
    }

    function reopenPendingConfirmation() {
        if (!_vehicleInMissionFlightMode) {
            return false
        }

        if (_abortSequenceActive()) {
            return false
        }

        const descriptor = _currentDispatchStopDescriptor()
        if (!_activeVehicle || !descriptor || descriptor.confirmSequence < 0) {
            return false
        }

        const promptKey = _promptKey(_activeVehicle, descriptor)
        if (!promptKey.length) {
            return false
        }

        delete _dismissedPromptKeys[promptKey]
        _currentConfirmSequence = descriptor.confirmSequence
        _currentPromptKey = promptKey
        _currentStopLabel = descriptor.stopLabel
        _currentStopRole = descriptor.stopRole
        if (_confirmPromptConsumed && !_autoWinchSequenceActive()) {
            return false
        }

        if (!_autoWinchSequenceActive() && !_abortSequenceActive()) {
            _confirmPromptConsumed = false
        }
        _openDispatchStopDialog()
        return true
    }

    function _evaluateDispatchStopPrompt() {
        if (!_activeVehicle ||
                !_activeVehicle.apmFirmware ||
                !_activeVehicle.multiRotor ||
                _activeVehicle.vtol ||
                !_vehicleArmed ||
                !missionController ||
                !missionController.containsItems) {
            _resetDispatchStopState()
            return
        }

        if (!_vehicleInMissionFlightMode) {
            if (_abortSequenceActive()) {
                return
            }
            _resetDispatchStopState()
            return
        }

        const descriptor = _currentDispatchStopDescriptor()
        if (!descriptor) {
            if (_autoWinchSequenceActive() || _abortSequenceActive()) {
                return
            }
            _resetDispatchStopState()
            return
        }

        const promptKey = _promptKey(_activeVehicle, descriptor)
        if (_currentConfirmSequence !== descriptor.confirmSequence || _currentPromptKey !== promptKey) {
            _closeDispatchStopDialog()
            _clearPromptState()
            _currentConfirmSequence = descriptor.confirmSequence
            _currentPromptKey = promptKey
            _currentStopLabel = descriptor.stopLabel
            _currentStopRole = descriptor.stopRole
            _confirmPromptConsumed = false
        }

        if (!_confirmPromptConsumed &&
                !_dialogInstance &&
                !_dismissedPromptKeys[promptKey] &&
                _descriptorReadyForPrompt(descriptor)) {
            _openDispatchStopDialog()
        }
    }

    function _continueDispatchMission() {
        if (_isAutoWinchStop()) {
            _startAutoWinchSequence()
            return
        }

        if (_isManualWinchStop() && _manualWinchStage !== _manualWinchStageRetracted) {
            return
        }

        const descriptor = _currentDispatchStopDescriptor()
        _confirmPromptConsumed = true
        if (_activeVehicle && descriptor) {
            _activeVehicle.setCurrentMissionSequence(descriptor.continueSequence)
        }
        if (_dialogInstance) {
            _dialogInstance.closedByAction = true
        }
        _clearPromptState()
        _closeDispatchStopDialog()
    }

    function _abortDispatchMission() {
        const descriptor = _currentDispatchStopDescriptor()
        _startAbortSequence(descriptor)
    }

    Component.onCompleted: {
        mainWindow._dispatchStopConfirmController = dispatchStopRoot
        _evaluateDispatchStopPrompt()
    }
    Component.onDestruction: {
        if (mainWindow._dispatchStopConfirmController === dispatchStopRoot) {
            mainWindow._dispatchStopConfirmController = null
        }
    }

    onMissionControllerChanged: _evaluateDispatchStopPrompt()

    on_ActiveVehicleChanged: {
        _closeDispatchStopDialog()
        if (_autoWinchSequenceActive() || _abortSequenceActive()) {
            return
        }
        _currentConfirmSequence = -1
        _currentPromptKey = ""
        _currentStopLabel = ""
        _currentStopRole = ""
        _confirmPromptConsumed = false
        _evaluateDispatchStopPrompt()
    }

    on_VehicleArmedChanged: {
        if (_vehicleArmed) {
            _evaluateDispatchStopPrompt()
        } else {
            _resetDispatchStopState()
        }
    }

    on_VehicleInMissionFlightModeChanged: {
        if (_vehicleInMissionFlightMode) {
            _evaluateDispatchStopPrompt()
        } else if (_abortSequenceActive()) {
            return
        } else {
            _resetDispatchStopState()
        }
    }

    Connections {
        target: missionController

        function onCurrentMissionIndexChanged() {
            _evaluateDispatchStopPrompt()
        }

        function onContainsItemsChanged() {
            _evaluateDispatchStopPrompt()
        }
    }

    Component {
        id: dispatchStopConfirmDialogComponent

        Popup {
            id:         dispatchStopConfirmDialog
            parent:     Overlay.overlay
            modal:      false
            focus:      true
            z:          QGroundControl.zOrderTopMost
            padding:    ScreenTools.defaultFontPixelHeight
            x:          Math.round((mainWindow.width - width) / 2)
            y:          ScreenTools.defaultFontPixelHeight * 2
            width:      Math.min(mainWindow.width * 0.46, ScreenTools.defaultFontPixelWidth * 52)
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

            property var activeVehicleCopy: dispatchStopRoot._activeVehicle
            property string promptKey: dispatchStopRoot._currentPromptKey
            property bool closedByAction: false
            onActiveVehicleCopyChanged: {
                if (!activeVehicleCopy) {
                    dispatchStopConfirmDialog.close()
                }
            }

            QGCPalette {
                id:                 popupPal
                colorGroupEnabled:  true
            }

            background: Rectangle {
                radius:         ScreenTools.defaultFontPixelWidth * 0.5
                color:          popupPal.window
                border.width:   1
                border.color:   popupPal.windowShadeDark
            }

            ColumnLayout {
                width:      dispatchStopConfirmDialog.width - dispatchStopConfirmDialog.padding * 2
                spacing:    ScreenTools.defaultFontPixelHeight

                QGCLabel {
                    Layout.fillWidth:       true
                    text:                   dispatchStopRoot._abortSequenceActive()
                                            ? qsTr("%1 Abort").arg(dispatchStopRoot._currentStopLabel.length ? dispatchStopRoot._currentStopLabel : qsTr("Dispatch"))
                                            : qsTr("%1 Confirmation").arg(dispatchStopRoot._currentStopLabel)
                    font.pointSize:         ScreenTools.mediumFontPointSize
                    horizontalAlignment:    Text.AlignHCenter
                }

                QGCLabel {
                    Layout.fillWidth:       true
                    wrapMode:               Text.WordWrap
                    text:                   dispatchStopRoot._abortSequenceActive()
                                            ? (dispatchStopRoot._abortState === dispatchStopRoot._abortStateClimbing
                                                 ? qsTr("Climbing back to the transit altitude before RTL.")
                                                 : qsTr("Transit altitude reached. Returning to launch."))
                                            : dispatchStopRoot._autoWinchSequenceActive()
                                              ? (dispatchStopRoot._autoWinchState === dispatchStopRoot._autoWinchStateLowering
                                                 ? qsTr("Lowering...")
                                                 : dispatchStopRoot._autoWinchState === dispatchStopRoot._autoWinchStateRetracting
                                                   ? qsTr("Lowered.\nRetracting...")
                                                   : qsTr("Lowered.\nRetracted.\nContinuing mission..."))
                                              : qsTr("Vehicle has reached the %1 stop altitude and is waiting for your confirmation before climb-out.").arg(dispatchStopRoot._currentStopLabel.toLowerCase())
                    horizontalAlignment:    Text.AlignHCenter
                }

                QGCLabel {
                    Layout.fillWidth:       true
                    wrapMode:               Text.WordWrap
                    visible:                dispatchStopRoot._isDeliveryWinchConfirmation() && !dispatchStopRoot._autoWinchSequenceActive() && !dispatchStopRoot._abortSequenceActive()
                    text:                   dispatchStopRoot._isAutoWinchStop()
                                            ? qsTr("Select Continue to run the configured winch lower and retract sequence automatically before climb-out.")
                                            : qsTr("Use the winch controls as needed. After retracting, Continue will appear so the mission can climb back out.")
                    horizontalAlignment:    Text.AlignHCenter
                }

                RowLayout {
                    Layout.fillWidth:   true
                    spacing:            ScreenTools.defaultFontPixelWidth
                    visible:            dispatchStopRoot._isManualWinchStop() && !dispatchStopRoot._abortSequenceActive()

                    QGCButton {
                        Layout.fillWidth:   true
                        text:               qsTr("Lower Winch")
                        enabled:            dispatchStopRoot._winchHoldMode()
                                            ? dispatchStopRoot._winchHoldControlsEnabled()
                                            : dispatchStopRoot._winchServoConfigured() && dispatchStopRoot._manualWinchStage === dispatchStopRoot._manualWinchStageIdle
                        onClicked:          if (!dispatchStopRoot._winchHoldMode()) dispatchStopRoot._sendManualLowerWinch()
                        onPressedChanged:   dispatchStopRoot._handleManualHoldPressedChanged(pressed, true)
                    }

                    QGCButton {
                        Layout.fillWidth:   true
                        text:               qsTr("Retract Winch")
                        enabled:            dispatchStopRoot._winchHoldMode()
                                            ? dispatchStopRoot._winchHoldControlsEnabled()
                                            : dispatchStopRoot._winchServoConfigured() && dispatchStopRoot._manualWinchStage === dispatchStopRoot._manualWinchStageLowered
                        onClicked:          if (!dispatchStopRoot._winchHoldMode()) dispatchStopRoot._sendManualRetractWinch()
                        onPressedChanged:   dispatchStopRoot._handleManualHoldPressedChanged(pressed, false)
                    }
                }

                QGCCheckBoxSlider {
                    Layout.fillWidth:   true
                    visible:            dispatchStopRoot._isManualWinchStop() && !dispatchStopRoot._abortSequenceActive()
                    enabled:            !dispatchStopRoot._manualWinchHoldActive
                    text:               qsTr("Hold-to-run mode")
                    checked:            _dispatchPlannerSettings.winchHoldToRunMode
                    onClicked:          _dispatchPlannerSettings.winchHoldToRunMode = checked
                }

                QGCLabel {
                    Layout.fillWidth:       true
                    wrapMode:               Text.WordWrap
                    visible:                dispatchStopRoot._isManualWinchStop() && dispatchStopRoot._winchHoldMode() && !dispatchStopRoot._abortSequenceActive()
                    color:                  dispatchStopRoot._winchPauseConfigured() ? popupPal.text : popupPal.warningText
                    text:                   dispatchStopRoot._winchPauseConfigured()
                                            ? qsTr("Press and hold Lower or Retract to run the winch. Releasing returns it to Pause.")
                                            : qsTr("Press and hold Lower or Retract to run the winch. Pause Winch PWM is not set; releasing sends %1 PWM (midpoint of Lower and Retract) as neutral.").arg(dispatchStopRoot._winchHoldNeutralPwm())
                }

                QGCLabel {
                    Layout.fillWidth:       true
                    wrapMode:               Text.WordWrap
                    visible:                dispatchStopRoot._isDeliveryWinchConfirmation() && (!dispatchStopRoot._winchServoConfigured() || (dispatchStopRoot._isAutoWinchStop() && !dispatchStopRoot._autoWinchConfigured()))
                    color:                  popupPal.warningText
                    text:                   qsTr("Winch actions are disabled until the Dispatch winch output, PWM values, and any required auto timings are configured.")
                }

                QGCLabel {
                    Layout.fillWidth:       true
                    wrapMode:               Text.WordWrap
                    visible:                dispatchStopRoot._isManualWinchStop() && dispatchStopRoot._manualWinchStage === dispatchStopRoot._manualWinchStageLowered
                    text:                   qsTr("Lower command sent. Retract the winch when pickup or drop is complete.")
                }

                QGCLabel {
                    Layout.fillWidth:       true
                    wrapMode:               Text.WordWrap
                    visible:                dispatchStopRoot._isManualWinchStop() && dispatchStopRoot._manualWinchStage === dispatchStopRoot._manualWinchStageRetracted
                    text:                   qsTr("Winch retract command sent. Continue the mission to climb back out and proceed.")
                }

                RowLayout {
                    Layout.fillWidth:   true
                    spacing:            ScreenTools.defaultFontPixelWidth
                    visible:            !dispatchStopRoot._autoWinchSequenceActive() && !dispatchStopRoot._abortSequenceActive()

                    QGCButton {
                        Layout.fillWidth:   true
                        text:               qsTr("Continue Mission")
                        visible:            !dispatchStopRoot._isManualWinchStop() || dispatchStopRoot._manualWinchStage === dispatchStopRoot._manualWinchStageRetracted
                        enabled:            !dispatchStopRoot._isAutoWinchStop() || dispatchStopRoot._autoWinchConfigured()
                        onClicked:          dispatchStopRoot._continueDispatchMission()
                    }

                    QGCButton {
                        Layout.fillWidth:   true
                        text:               qsTr("Abort / RTL")
                        visible:            !dispatchStopRoot._isManualWinchStop() || dispatchStopRoot._manualWinchStage !== dispatchStopRoot._manualWinchStageRetracted
                        onClicked:          dispatchStopRoot._abortDispatchMission()
                    }
                }
            }
        }
    }
}
