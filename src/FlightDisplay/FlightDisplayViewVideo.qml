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
import QtCore

import QGroundControl
import QGroundControl.FlightDisplay
import QGroundControl.FlightMap
import QGroundControl.ScreenTools
import QGroundControl.Controls
import QGroundControl.Palette
import QGroundControl.Vehicle
import QGroundControl.Controllers

Item {
    id:     root
    clip:   true

    property bool useSmallFont: true

    property double _ar:                QGroundControl.videoManager.gstreamerEnabled
                                            ? QGroundControl.videoManager.videoSize.width / QGroundControl.videoManager.videoSize.height
                                            : QGroundControl.videoManager.aspectRatio
    property bool   _showGrid:          QGroundControl.settingsManager.videoSettings.gridLines.rawValue
    property var    _dynamicCameras:    globals.activeVehicle ? globals.activeVehicle.cameraManager : null
    property bool   _connected:         globals.activeVehicle ? !globals.activeVehicle.communicationLost : false
    property int    _curCameraIndex:    _dynamicCameras ? _dynamicCameras.currentCamera : 0
    property bool   _isCamera:          _dynamicCameras ? _dynamicCameras.cameras.count > 0 : false
    property var    _camera:            _isCamera ? _dynamicCameras.cameras.get(_curCameraIndex) : null
    property bool   _hasZoom:           _camera && _camera.hasZoom
    property int    _fitMode:           QGroundControl.settingsManager.videoSettings.videoFit.rawValue

    property bool   _isMode_FIT_WIDTH:  _fitMode === 0
    property bool   _isMode_FIT_HEIGHT: _fitMode === 1
    property bool   _isMode_FILL:       _fitMode === 2
    property bool   _isMode_NO_CROP:    _fitMode === 3

    function getWidth() {
        return videoBackground.getWidth()
    }
    function getHeight() {
        return videoBackground.getHeight()
    }

    property double _thermalHeightFactor: 0.85 //-- TODO

    // Second video stream (MAVLink thermal stream, or manual secondary URL such as the IR channel of an EO/IR gimbal)
    readonly property bool   _manualSecondary:        QGroundControl.videoManager.secondaryVideoManual
    readonly property int    _secondaryMode:          QGroundControl.settingsManager.videoSettings.secondaryVideoMode.rawValue // 0 PIP, 1 Swapped, 2 Side by side, 3 Hidden
    readonly property bool   _manualSecondaryVisible: _manualSecondary && _secondaryMode !== 3
    readonly property bool   _autoThermalVisible:     !_manualSecondary && QGroundControl.videoManager.hasThermal && !!_camera && _camera.thermalMode !== MavlinkCameraControl.THERMAL_OFF
    readonly property bool   _swapped:                _manualSecondaryVisible && _secondaryMode === 1
    readonly property bool   _sideBySide:             _manualSecondaryVisible && _secondaryMode === 2
    readonly property bool   _thermalAsPip:           _manualSecondary ? _secondaryMode === 0
                                                                       : (!!_camera && _camera.thermalMode === MavlinkCameraControl.THERMAL_PIP)
    readonly property double _arSafe:                 (_ar > 0 && isFinite(_ar)) ? _ar : 16 / 9
    readonly property double _secondaryAr:            QGroundControl.videoManager.thermalAspectRatio > 0 ? QGroundControl.videoManager.thermalAspectRatio : 16 / 9
    // useSmallFont is true when this video is shown in the small corner view instead of full screen
    readonly property real   _pipDefaultHeight:       Math.min(ScreenTools.defaultFontPixelHeight * 12, root.height * 0.35)
    readonly property real   _pipMinHeight:           ScreenTools.defaultFontPixelHeight * 5
    readonly property real   _pipMaxHeight:           root.height * 0.75
    // User-resized PIP height is stored as a fraction of the video area height; <= 0 means default size.
    // The small corner view (useSmallFont) always uses the default so the inset stays proportionate there.
    readonly property real   _pipHeight:              (useSmallFont || _pipSettings.heightFraction <= 0)
                                                        ? _pipDefaultHeight
                                                        : Math.max(_pipMinHeight, Math.min(_pipMaxHeight, _pipSettings.heightFraction * root.height))

    // Exposed for the resize grip in FlyViewVideo (which sits above the full-screen mouse area)
    readonly property bool   pipActive:               _manualSecondaryVisible ? (_secondaryMode === 0 || _secondaryMode === 1)
                                                                              : (_autoThermalVisible && _thermalAsPip)
    readonly property real   pipWidth:                _swapped ? mainVideoLoader.width : thermalItem.width

    function setPipHeight(h) {
        _pipSettings.heightFraction = Math.max(_pipMinHeight, Math.min(_pipMaxHeight, h)) / root.height
    }
    function resetPipSize() {
        _pipSettings.heightFraction = 0
    }
    function setPipPosition(x, y) {
        if (root.width <= 0 || root.height <= 0) {
            return
        }
        const cx = Math.max(0, Math.min(root.width - pipWidth, x))
        const cy = Math.max(_pipMinTop, Math.min(root.height - _pipHeight, y))
        _pipSettings.xFraction = cx / root.width
        _pipSettings.yFraction = cy / root.height
    }
    function resetPipPosition() {
        _pipSettings.xFraction = -1
        _pipSettings.yFraction = -1
    }

    Settings {
        id:         _pipSettings
        category:   "SecondaryVideoPip"
        property real heightFraction: 0
        property real xFraction:      -1
        property real yFraction:      -1
    }
    readonly property real   _pipDefaultTop:          useSmallFont ? ScreenTools.defaultFontPixelHeight * 0.25 : ScreenTools.toolbarHeight + ScreenTools.defaultFontPixelHeight * 0.5
    readonly property real   _pipDefaultLeft:         useSmallFont ? ScreenTools.defaultFontPixelWidth * 0.5 : ScreenTools.defaultFontPixelWidth * 12
    // Allowed area for a user-placed PIP: anywhere in the video area below the toolbar
    readonly property real   _pipMinTop:              ScreenTools.toolbarHeight
    // User-moved position is stored as fractions of the video area; < 0 means default position.
    // Clamped so the PIP always stays fully on screen (e.g. after a window resize or PIP resize).
    readonly property bool   _pipUserPlaced:          !useSmallFont && _pipSettings.xFraction >= 0 && _pipSettings.yFraction >= 0
    readonly property real   _pipLeft:                _pipUserPlaced ? Math.max(0, Math.min(root.width - pipWidth, _pipSettings.xFraction * root.width))
                                                                     : _pipDefaultLeft
    readonly property real   _pipTop:                 _pipUserPlaced ? Math.max(_pipMinTop, Math.min(root.height - _pipHeight, _pipSettings.yFraction * root.height))
                                                                     : _pipDefaultTop

    // Largest size with aspect ratio `ar` that fits in aw x ah without cropping
    function _fitSize(aw, ah, ar) {
        if (!(ar > 0) || !(ah > 0)) {
            return Qt.size(aw, ah)
        }
        return (aw / ah > ar) ? Qt.size(ah * ar, ah) : Qt.size(aw, aw / ar)
    }

    Rectangle {
        id:             noVideo
        anchors.fill:   parent
        visible:        !(QGroundControl.videoManager.decoding)
        color:          "#05070A"

        gradient: Gradient {
            GradientStop { position: 0.0; color: "#0D141D" }
            GradientStop { position: 0.45; color: "#070B10" }
            GradientStop { position: 1.0; color: "#020305" }
        }

        Rectangle {
            anchors.fill:       parent
            color:              "transparent"
            border.color:       "#1A2430"
            border.width:       1
            opacity:            0.45
        }

        Rectangle {
            width:              Math.min(parent.width * 0.44, ScreenTools.defaultFontPixelWidth * 34)
            height:             Math.min(parent.height * 0.24, ScreenTools.defaultFontPixelHeight * 8)
            anchors.centerIn:   parent
            radius:             ScreenTools.defaultFontPixelWidth
            color:              "#121A24"
            opacity:            0.9
            border.color:       "#2A3645"
            border.width:       1
        }

        Rectangle {
            width:              ScreenTools.defaultFontPixelWidth * 5
            height:             ScreenTools.defaultFontPixelWidth * 5
            radius:             width / 2
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter:   parent.verticalCenter
            anchors.verticalCenterOffset: -ScreenTools.defaultFontPixelHeight * 1.4
            color:              "#0E2632"
            border.color:       "#3C8DFF"
            border.width:       1
            opacity:            0.95

            Rectangle {
                width:          parent.width * 0.46
                height:         parent.height * 0.30
                radius:         ScreenTools.defaultFontPixelWidth * 0.3
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -ScreenTools.defaultFontPixelWidth * 0.1
                color:          "transparent"
                border.color:   "#D7E8FF"
                border.width:   1
            }

            Rectangle {
                width:          parent.width * 0.16
                height:         parent.height * 0.16
                radius:         ScreenTools.defaultFontPixelWidth * 0.08
                anchors.verticalCenter: parent.verticalCenter
                anchors.left:   parent.horizontalCenter
                anchors.leftMargin: ScreenTools.defaultFontPixelWidth * 0.35
                color:          "#D7E8FF"
            }
        }

        QGCLabel {
            id:                 noVideoLabel
            text:               QGroundControl.settingsManager.videoSettings.streamEnabled.rawValue ? qsTr("WAITING FOR VIDEO") : qsTr("VIDEO DISABLED")
            font.bold:          true
            color:              "#F3F7FB"
            font.pointSize:     useSmallFont ? ScreenTools.smallFontPointSize : ScreenTools.largeFontPointSize
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter:   parent.verticalCenter
            anchors.verticalCenterOffset: ScreenTools.defaultFontPixelHeight * 0.7
        }

        QGCLabel {
            text:               QGroundControl.settingsManager.videoSettings.streamEnabled.rawValue ? qsTr("Video stream is connected but no frames are available yet.") : qsTr("Enable video streaming to show the camera feed here.")
            color:              "#7F93A7"
            font.pointSize:     useSmallFont ? ScreenTools.smallFontPointSize * 0.92 : ScreenTools.defaultFontPointSize
            wrapMode:           Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            width:              Math.min(parent.width * 0.34, ScreenTools.defaultFontPixelWidth * 38)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top:        noVideoLabel.bottom
            anchors.topMargin:  ScreenTools.defaultFontPixelHeight * 0.35
        }
    }

    Rectangle {
        id:             videoBackground
        anchors.fill:   parent
        color:          "black"
        visible:        QGroundControl.videoManager.decoding || (_manualSecondaryVisible && QGroundControl.videoManager.secondaryDecoding)
        function getWidth() {
            if(_ar != 0.0){
                if(_isMode_FIT_HEIGHT 
                        || (_isMode_FILL && (root.width/root.height < _ar))
                        || (_isMode_NO_CROP && (root.width/root.height > _ar))){
                    // This return value has different implications depending on the mode
                    // For FIT_HEIGHT and FILL
                    //    makes so the video width will be larger than (or equal to) the screen width
                    // For NO_CROP Mode
                    //    makes so the video width will be smaller than (or equal to) the screen width
                    return root.height * _ar
                }
            }
            return root.width
        }
        function getHeight() {
            if(_ar != 0.0){
                if(_isMode_FIT_WIDTH 
                        || (_isMode_FILL && (root.width/root.height > _ar)) 
                        || (_isMode_NO_CROP && (root.width/root.height < _ar))){
                    // This return value has different implications depending on the mode
                    // For FIT_WIDTH and FILL
                    //    makes so the video height will be larger than (or equal to) the screen height
                    // For NO_CROP Mode
                    //    makes so the video height will be smaller than (or equal to) the screen height
                    return root.width * (1 / _ar)
                }
            }
            return root.height
        }
        Component {
            id: videoBackgroundComponent
            QGCVideoBackground {
                id:             videoContent
                objectName:     "videoContent"

                Connections {
                    target: QGroundControl.videoManager
                    function onImageFileChanged(filename) {
                        videoContent.grabToImage(function(result) {
                            if (!result.saveToFile(filename)) {
                                console.error('Error capturing video frame');
                            }
                        });
                    }
                }

                Rectangle {
                    color:  Qt.rgba(1,1,1,0.5)
                    height: parent.height
                    width:  1
                    x:      parent.width * 0.33
                    visible: _showGrid && !QGroundControl.videoManager.fullScreen
                }
                Rectangle {
                    color:  Qt.rgba(1,1,1,0.5)
                    height: parent.height
                    width:  1
                    x:      parent.width * 0.66
                    visible: _showGrid && !QGroundControl.videoManager.fullScreen
                }
                Rectangle {
                    color:  Qt.rgba(1,1,1,0.5)
                    width:  parent.width
                    height: 1
                    y:      parent.height * 0.33
                    visible: _showGrid && !QGroundControl.videoManager.fullScreen
                }
                Rectangle {
                    color:  Qt.rgba(1,1,1,0.5)
                    width:  parent.width
                    height: 1
                    y:      parent.height * 0.66
                    visible: _showGrid && !QGroundControl.videoManager.fullScreen
                }
            }
        }
        Loader {
            // GStreamer is causing crashes on Lenovo laptop OpenGL Intel drivers. In order to workaround this
            // we don't load a QGCVideoBackground object when video is disabled. This prevents any video rendering
            // code from running. Hence the Loader to completely remove it.
            id:                 mainVideoLoader
            width:              _sideBySide ? _fitSize(root.width / 2, root.height, _arSafe).width
                                            : (_swapped ? _pipHeight * _arSafe : parent.getWidth())
            height:             _sideBySide ? _fitSize(root.width / 2, root.height, _arSafe).height
                                            : (_swapped ? _pipHeight : parent.getHeight())
            x:                  _sideBySide ? (root.width / 2 - width) / 2 : (_swapped ? _pipLeft : (root.width - width) / 2)
            y:                  _swapped ? _pipTop : (root.height - height) / 2
            z:                  _swapped ? 2 : 0
            visible:            QGroundControl.videoManager.decoding
            sourceComponent:    videoBackgroundComponent

            property bool videoDisabled: QGroundControl.settingsManager.videoSettings.videoSource.rawValue === QGroundControl.settingsManager.videoSettings.disabledVideoSource

            Rectangle {
                anchors.fill:   parent
                color:          "transparent"
                border.color:   "#80FFFFFF"
                border.width:   1
                visible:        _swapped
            }
        }

        //-- Second stream: MAVLink thermal stream, or the manual "Secondary video" URL (e.g. IR of an EO/IR gimbal)
        Item {
            id:                 thermalItem
            width:              _manualSecondary
                                ? (_secondaryMode === 0 ? _pipHeight * _secondaryAr
                                                        : _fitSize(_sideBySide ? root.width / 2 : root.width, root.height, _secondaryAr).width)
                                : height * QGroundControl.videoManager.thermalAspectRatio
            height:             _manualSecondary
                                ? (_secondaryMode === 0 ? _pipHeight
                                                        : _fitSize(_sideBySide ? root.width / 2 : root.width, root.height, _secondaryAr).height)
                                : (_camera ? (_camera.thermalMode === MavlinkCameraControl.THERMAL_FULL ? parent.height : (_camera.thermalMode === MavlinkCameraControl.THERMAL_PIP ? _pipHeight : parent.height * _thermalHeightFactor)) : 0)
            x:                  _thermalAsPip ? _pipLeft
                                              : (_sideBySide ? root.width / 2 + (root.width / 2 - width) / 2 : (root.width - width) / 2)
            y:                  _thermalAsPip ? _pipTop : (root.height - height) / 2
            z:                  1
            visible:            _autoThermalVisible || _manualSecondaryVisible

            QGCVideoBackground {
                id:             thermalVideo
                objectName:     "thermalVideo"
                anchors.fill:   parent
                opacity:        _manualSecondary ? 1.0 : (_camera ? (_camera.thermalMode === MavlinkCameraControl.THERMAL_BLEND ? _camera.thermalOpacity / 100 : 1.0) : 0)
            }

            Rectangle {
                anchors.fill:   parent
                color:          "#E0070B10"
                visible:        _manualSecondary && !QGroundControl.videoManager.secondaryDecoding

                QGCLabel {
                    anchors.centerIn:       parent
                    width:                  parent.width * 0.9
                    horizontalAlignment:    Text.AlignHCenter
                    wrapMode:               Text.WordWrap
                    color:                  "#F3F7FB"
                    font.pointSize:         ScreenTools.smallFontPointSize
                    text:                   qsTr("WAITING FOR SECONDARY VIDEO")
                }
            }

            Rectangle {
                anchors.fill:   parent
                color:          "transparent"
                border.color:   "#80FFFFFF"
                border.width:   1
                visible:        _thermalAsPip
            }
        }
        //-- Zoom
        PinchArea {
            id:             pinchZoom
            enabled:        _hasZoom
            anchors.fill:   parent
            onPinchStarted: pinchZoom.zoom = 0
            onPinchUpdated: {
                if(_hasZoom) {
                    var z = 0
                    if(pinch.scale < 1) {
                        z = Math.round(pinch.scale * -10)
                    } else {
                        z = Math.round(pinch.scale)
                    }
                    if(pinchZoom.zoom != z) {
                        _camera.stepZoom(z)
                    }
                }
            }
            property int zoom: 0
        }
    }
}
