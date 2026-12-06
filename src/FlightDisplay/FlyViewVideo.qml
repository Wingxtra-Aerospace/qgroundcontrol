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
import QGroundControl.Controllers
import QGroundControl.ScreenTools

Item {
    id: _root

    property Item pipView
    property Item pipState: videoPipState

    property int    _track_rec_x:       0
    property int    _track_rec_y:       0

    PipState {
        id:         videoPipState
        pipView:    _root.pipView
        isDark:     true

        onWindowAboutToOpen: {
            QGroundControl.videoManager.stopVideo()
            videoStartDelay.start()
        }

        onWindowAboutToClose: {
            QGroundControl.videoManager.stopVideo()
            videoStartDelay.start()
        }

        onStateChanged: {
            if (pipState.state !== pipState.fullState) {
                QGroundControl.videoManager.fullScreen = false
            }
        }
    }

    Timer {
        id:           videoStartDelay
        interval:     2000;
        running:      false
        repeat:       false
        onTriggered:  QGroundControl.videoManager.startVideo()
    }

    //-- Video Streaming
    FlightDisplayViewVideo {
        id:             videoStreaming
        anchors.fill:   parent
        useSmallFont:   _root.pipState.state !== _root.pipState.fullState
        visible:        QGroundControl.videoManager.isStreamSource
    }
    //-- UVC Video (USB Camera or Video Device)
    Loader {
        id:             cameraLoader
        anchors.fill:   parent
        visible:        QGroundControl.videoManager.isUvc
        source:         QGroundControl.videoManager.uvcEnabled ? "qrc:/qml/QGroundControl/FlightDisplay/FlightDisplayViewUVC.qml" : "qrc:/qml/QGroundControl/FlightDisplay//FlightDisplayViewDummy.qml"
    }

    QGCLabel {
        text: qsTr("Double-click to exit full screen")
        font.pointSize: ScreenTools.largeFontPointSize
        visible: QGroundControl.videoManager.fullScreen && flyViewVideoMouseArea.containsMouse
        anchors.centerIn: parent

        onVisibleChanged: {
            if (visible) {
                labelAnimation.start()
            }
        }

        PropertyAnimation on opacity {
            id: labelAnimation
            duration: 10000
            from: 1.0
            to: 0.0
            easing.type: Easing.InExpo
        }
    }

    OnScreenGimbalController {
        id:                      onScreenGimbalController
        anchors.fill:            parent
        screenX:                 flyViewVideoMouseArea.mouseX
        screenY:                 flyViewVideoMouseArea.mouseY
        cameraTrackingEnabled:   videoStreaming._camera && videoStreaming._camera.trackingEnabled
    }

    MouseArea {
        id:                         flyViewVideoMouseArea
        anchors.fill:               parent
        enabled:                    pipState.state === pipState.fullState
        hoverEnabled:               true

        property double x0:         0
        property double x1:         0
        property double y0:         0
        property double y1:         0
        property double offset_x:   0
        property double offset_y:   0
        property double radius:     20
        property var trackingROI:   null
        property var trackingStatus: trackingStatusComponent.createObject(flyViewVideoMouseArea, {})

        onClicked:       onScreenGimbalController.clickControl()
        onDoubleClicked: QGroundControl.videoManager.fullScreen = !QGroundControl.videoManager.fullScreen

        onPressed:(mouse) => {
            onScreenGimbalController.pressControl()

            _track_rec_x = mouse.x
            _track_rec_y = mouse.y

            //create a new rectangle at the wanted position
            if(videoStreaming._camera) {
                if (videoStreaming._camera.trackingEnabled) {
                    trackingROI = trackingROIComponent.createObject(flyViewVideoMouseArea, {
                        "x": mouse.x,
                        "y": mouse.y
                    });
                }
            }
        }
        onPositionChanged: (mouse) => {
            //on move, update the width of rectangle
            if (trackingROI !== null) {
                if (mouse.x < trackingROI.x) {
                    trackingROI.x = mouse.x
                    trackingROI.width = Math.abs(mouse.x - _track_rec_x)
                } else {
                    trackingROI.width = Math.abs(mouse.x - trackingROI.x)
                }
                if (mouse.y < trackingROI.y) {
                    trackingROI.y = mouse.y
                    trackingROI.height = Math.abs(mouse.y - _track_rec_y)
                } else {
                    trackingROI.height = Math.abs(mouse.y - trackingROI.y)
                }
            }
        }
        onReleased: (mouse) => {
            onScreenGimbalController.releaseControl()
            
            //if there is already a selection, delete it
            if (trackingROI !== null) {
                trackingROI.destroy();
            }

            if(videoStreaming._camera) {
                if (videoStreaming._camera.trackingEnabled) {
                    // order coordinates --> top/left and bottom/right
                    x0 = Math.min(_track_rec_x, mouse.x)
                    x1 = Math.max(_track_rec_x, mouse.x)
                    y0 = Math.min(_track_rec_y, mouse.y)
                    y1 = Math.max(_track_rec_y, mouse.y)

                    //calculate offset between video stream rect and background (black stripes)
                    offset_x = (parent.width - videoStreaming.getWidth()) / 2
                    offset_y = (parent.height - videoStreaming.getHeight()) / 2

                    //convert absolute coords in background to absolute video stream coords
                    x0 = x0 - offset_x
                    x1 = x1 - offset_x
                    y0 = y0 - offset_y
                    y1 = y1 - offset_y

                    //convert absolute to relative coordinates and limit range to 0...1
                    x0 = Math.max(Math.min(x0 / videoStreaming.getWidth(), 1.0), 0.0)
                    x1 = Math.max(Math.min(x1 / videoStreaming.getWidth(), 1.0), 0.0)
                    y0 = Math.max(Math.min(y0 / videoStreaming.getHeight(), 1.0), 0.0)
                    y1 = Math.max(Math.min(y1 / videoStreaming.getHeight(), 1.0), 0.0)

                    //use point message if rectangle is very small
                    if (Math.abs(_track_rec_x - mouse.x) < 10 && Math.abs(_track_rec_y - mouse.y) < 10) {
                        var pt  = Qt.point(x0, y0)
                        videoStreaming._camera.startTracking(pt, radius / videoStreaming.getWidth())
                    } else {
                        var rec = Qt.rect(x0, y0, x1 - x0, y1 - y0)
                        videoStreaming._camera.startTracking(rec)
                    }
                    _track_rec_x = 0
                    _track_rec_y = 0
                }
            }
        }

        Component {
            id: trackingROIComponent

            Rectangle {
                color:              Qt.rgba(0.1,0.85,0.1,0.25)
                border.color:       "green"
                border.width:       1
            }
        }

        Component {
            id: trackingStatusComponent

            Rectangle {
                color:              "transparent"
                border.color:       "red"
                border.width:       5
                radius:             5
            }
        }

        Timer {
            id: trackingStatusTimer
            interval:               50
            repeat:                 true
            running:                true
            onTriggered: {
                if (videoStreaming._camera) {
                    if (videoStreaming._camera.trackingEnabled && videoStreaming._camera.trackingImageStatus) {
                        var margin_hor = (parent.parent.width - videoStreaming.getWidth()) / 2
                        var margin_ver = (parent.parent.height - videoStreaming.getHeight()) / 2
                        var left = margin_hor + videoStreaming.getWidth() * videoStreaming._camera.trackingImageRect.left
                        var top = margin_ver + videoStreaming.getHeight() * videoStreaming._camera.trackingImageRect.top
                        var right = margin_hor + videoStreaming.getWidth() * videoStreaming._camera.trackingImageRect.right
                        var bottom = margin_ver + !isNaN(videoStreaming._camera.trackingImageRect.bottom) ? videoStreaming.getHeight() * videoStreaming._camera.trackingImageRect.bottom : top + (right - left)
                        var width = right - left
                        var height = bottom - top

                        flyViewVideoMouseArea.trackingStatus.x = left
                        flyViewVideoMouseArea.trackingStatus.y = top
                        flyViewVideoMouseArea.trackingStatus.width = width
                        flyViewVideoMouseArea.trackingStatus.height = height
                    } else {
                        flyViewVideoMouseArea.trackingStatus.x = 0
                        flyViewVideoMouseArea.trackingStatus.y = 0
                        flyViewVideoMouseArea.trackingStatus.width = 0
                        flyViewVideoMouseArea.trackingStatus.height = 0
                    }
                }
            }
        }
    }

    ProximityRadarVideoView{
        anchors.fill:   parent
        vehicle:        QGroundControl.multiVehicleManager.activeVehicle
    }

    ObstacleDistanceOverlayVideo {
        id: obstacleDistance
        showText: pipState.state === pipState.fullState
    }

    //-- Secondary video layout switch (PIP -> Swapped -> Side by Side -> Hidden)
    QGCButton {
        id:                         secondaryLayoutButton
        // Follows the picture-in-picture: below it when there is room, otherwise above it
        x:                          Math.max(0, Math.min(_root.width - width, videoStreaming._pipLeft))
        y:                          (videoStreaming._pipTop + videoStreaming._pipHeight + _gap + height <= _root.height)
                                    ? videoStreaming._pipTop + videoStreaming._pipHeight + _gap
                                    : videoStreaming._pipTop - height - _gap

        property real _gap: ScreenTools.defaultFontPixelHeight * 0.5
        visible:                    QGroundControl.videoManager.secondaryVideoManual &&
                                    videoStreaming.visible &&
                                    pipState.state === pipState.fullState
        heightFactor:               0.3
        pointSize:                  ScreenTools.smallFontPointSize
        opacity:                    0.85
        text:                       qsTr("2nd video: %1").arg(_secondaryModeFact.enumStringValue)

        property var _secondaryModeFact: QGroundControl.settingsManager.videoSettings.secondaryVideoMode

        onClicked: _secondaryModeFact.rawValue = (_secondaryModeFact.rawValue + 1) % 4
    }

    //-- Picture-in-picture move area (drag the picture to move it, double-click to return it to the default position)
    MouseArea {
        id:                 pipMoveArea
        x:                  videoStreaming._pipLeft
        y:                  videoStreaming._pipTop
        width:              videoStreaming.pipWidth
        height:             videoStreaming._pipHeight
        visible:            pipResizeGrip.visible
        hoverEnabled:       true
        preventStealing:    true
        cursorShape:        pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

        property real _offsetX: 0
        property real _offsetY: 0

        onPressed: (mouse) => {
            const p = mapToItem(_root, mouse.x, mouse.y)
            _offsetX = p.x - videoStreaming._pipLeft
            _offsetY = p.y - videoStreaming._pipTop
        }
        onPositionChanged: (mouse) => {
            if (!pressed) {
                return
            }
            const p = mapToItem(_root, mouse.x, mouse.y)
            videoStreaming.setPipPosition(p.x - _offsetX, p.y - _offsetY)
        }
        onDoubleClicked: videoStreaming.resetPipPosition()

        // Subtle outline while hovering/dragging so it's clear the picture can be moved
        Rectangle {
            anchors.fill:   parent
            color:          "transparent"
            border.color:   "#B0FFFFFF"
            border.width:   pipMoveArea.containsMouse || pipMoveArea.pressed ? 2 : 0
        }
    }

    //-- Picture-in-picture resize grip (drag to resize, double-click to reset)
    Item {
        id:         pipResizeGrip
        width:      ScreenTools.defaultFontPixelHeight * 1.6
        height:     width
        x:          videoStreaming._pipLeft + videoStreaming.pipWidth - width
        y:          videoStreaming._pipTop + videoStreaming._pipHeight - height
        visible:    videoStreaming.visible && videoStreaming.pipActive &&
                    pipState.state === pipState.fullState && !videoStreaming.useSmallFont

        Rectangle {
            anchors.fill:   parent
            color:          Qt.rgba(0, 0, 0, gripMouseArea.containsMouse || gripMouseArea.pressed ? 0.6 : 0.35)
            radius:         ScreenTools.defaultFontPixelWidth * 0.3
        }

        // Diagonal grip lines in the bottom-right corner
        Canvas {
            anchors.fill:       parent
            anchors.margins:    parent.width * 0.2
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                ctx.strokeStyle = "white"
                ctx.lineWidth = Math.max(1, width * 0.09)
                for (var i = 1; i <= 3; i++) {
                    var o = width * i / 3
                    ctx.beginPath()
                    ctx.moveTo(width, height - o)
                    ctx.lineTo(width - o, height)
                    ctx.stroke()
                }
            }
        }

        MouseArea {
            id:                 gripMouseArea
            anchors.fill:       parent
            hoverEnabled:       true
            preventStealing:    true
            cursorShape:        Qt.SizeFDiagCursor

            property real _startX:      0
            property real _startY:      0
            property real _startHeight: 0
            property real _aspect:      1

            onPressed: (mouse) => {
                const p = mapToItem(_root, mouse.x, mouse.y)
                _startX = p.x
                _startY = p.y
                _startHeight = videoStreaming._pipHeight
                _aspect = videoStreaming._pipHeight > 0 ? videoStreaming.pipWidth / videoStreaming._pipHeight : 1
            }
            onPositionChanged: (mouse) => {
                if (!pressed) {
                    return
                }
                const p = mapToItem(_root, mouse.x, mouse.y)
                // Follow whichever drag direction grows/shrinks the box more, keeping aspect ratio
                const dh = Math.abs(p.y - _startY) > Math.abs((p.x - _startX) / _aspect) ? (p.y - _startY) : (p.x - _startX) / _aspect
                videoStreaming.setPipHeight(_startHeight + dh)
            }
            onDoubleClicked: videoStreaming.resetPipSize()
        }
    }
}
