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
import QtQuick.Layouts

import QGroundControl
import QGroundControl.FactSystem
import QGroundControl.FactControls
import QGroundControl.Controls
import QGroundControl.ScreenTools

SettingsPage {
    property var    _settingsManager:            QGroundControl.settingsManager
    property var    _videoManager:              QGroundControl.videoManager
    property var    _videoSettings:             _settingsManager.videoSettings
    property string _videoSource:               _videoSettings.videoSource.rawValue
    property bool   _isGST:                     _videoManager.gstreamerEnabled
    property bool   _isStreamSource:            _videoManager.isStreamSource
    property bool   _isUDP264:                  _isStreamSource && (_videoSource === _videoSettings.udp264VideoSource)
    property bool   _isUDP265:                  _isStreamSource && (_videoSource === _videoSettings.udp265VideoSource)
    property bool   _isRTSP:                    _isStreamSource && (_videoSource === _videoSettings.rtspVideoSource)
    property bool   _isTCP:                     _isStreamSource && (_videoSource === _videoSettings.tcpVideoSource)
    property bool   _isMPEGTS:                  _isStreamSource && (_videoSource === _videoSettings.mpegtsVideoSource)
    property bool   _videoAutoStreamConfig:     _videoManager.autoStreamConfigured
    property bool   _videoPausedByUser:         _videoManager.videoPausedByUser
    property bool   _videoSourceDisabled:       _videoSource === _videoSettings.disabledVideoSource
    property real   _urlFieldWidth:             ScreenTools.defaultFontPixelWidth * 40
    property bool   _requiresUDPUrl:            _isUDP264 || _isUDP265 || _isMPEGTS

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Video Source")
        headingDescription: _videoAutoStreamConfig ? qsTr("Mavlink camera stream is automatically configured") : ""
        enabled:            !_videoAutoStreamConfig

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Source")
            indexModel:         false
            fact:               _videoSettings.videoSource
            visible:            fact.visible
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Connection")
        visible:            !_videoSourceDisabled && !_videoAutoStreamConfig && (_isTCP || _isRTSP | _requiresUDPUrl)

        LabelledFactTextField {
            Layout.fillWidth:           true
            textFieldPreferredWidth:    _urlFieldWidth
            label:                      qsTr("RTSP URL")
            fact:                       _videoSettings.rtspUrl
            visible:                    _isRTSP && _videoSettings.rtspUrl.visible
        }

        LabelledFactTextField {
            Layout.fillWidth:           true
            label:                      qsTr("TCP URL")
            textFieldPreferredWidth:    _urlFieldWidth
            fact:                       _videoSettings.tcpUrl
            visible:                    _isTCP && _videoSettings.tcpUrl.visible
        }

        LabelledFactTextField {
            Layout.fillWidth:           true
            textFieldPreferredWidth:    _urlFieldWidth
            label:                      qsTr("UDP URL")
            fact:                       _videoSettings.udpUrl
            visible:                    _requiresUDPUrl && _videoSettings.udpUrl.visible
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Settings")
        visible:            !_videoSourceDisabled

        LabelledFactTextField {
            Layout.fillWidth:   true
            label:              qsTr("Aspect Ratio")
            fact:               _videoSettings.aspectRatio
            visible:            !_videoAutoStreamConfig && _isStreamSource && _videoSettings.aspectRatio.visible
        }

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Stop recording when disarmed")
            fact:               _videoSettings.disableWhenDisarmed
            visible:            !_videoAutoStreamConfig && _isStreamSource && fact.visible
        }

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Low Latency Mode")
            fact:               _videoSettings.lowLatencyMode
            // Applies to camera auto-configured streams too, so keep it reachable
            visible:            (_isStreamSource || _videoAutoStreamConfig) && fact.visible && _isGST
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("RTSP transport")
            fact:               _videoSettings.rtspTransport
            indexModel:         false
            visible:            _isGST && (_isRTSP || _videoAutoStreamConfig)
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Video decode priority")
            fact:               _videoSettings.forceVideoDecoder
            visible:            fact.visible
            indexModel:         false
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Secondary Video")
        headingDescription: qsTr("Show a second stream at the same time, e.g. the IR channel of an EO/IR gimbal. A MAVLink thermal stream, when the camera advertises one, takes priority.")
        visible:            _isGST && !_videoSourceDisabled

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Enable secondary video")
            fact:               _videoSettings.secondaryVideoEnabled
        }

        LabelledFactTextField {
            Layout.fillWidth:           true
            textFieldPreferredWidth:    _urlFieldWidth
            label:                      qsTr("Secondary URL")
            fact:                       _videoSettings.secondaryVideoUrl
            enabled:                    _videoSettings.secondaryVideoEnabled.rawValue
        }

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            font.pointSize:     ScreenTools.smallFontPointSize
            text:               qsTr("Use a full URL: rtsp://ip:port/path, udp://0.0.0.0:port (H.264), udp265://0.0.0.0:port, mpegts://0.0.0.0:port or tcp://ip:port. UDP ports must differ from the main stream.")
        }

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Layout")
            fact:               _videoSettings.secondaryVideoMode
            indexModel:         false
            enabled:            _videoSettings.secondaryVideoEnabled.rawValue
        }

        QGCLabel {
            Layout.fillWidth:   true
            visible:            _videoSettings.secondaryVideoEnabled.rawValue
            text:               _videoManager.secondaryVideoManual
                                ? (_videoManager.secondaryDecoding ? qsTr("Status: Streaming") : qsTr("Status: Waiting for stream"))
                                : (_videoManager.hasThermal ? qsTr("Status: Using MAVLink thermal stream instead")
                                                            : qsTr("Status: Enter a URL"))
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth:   true
        heading:            qsTr("Live Session")
        visible:            _videoManager.hasVideo

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            text:               _videoAutoStreamConfig
                                ? qsTr("The camera stream is auto-discovered. Use these controls to stop or restart the current session without changing the stream source.")
                                : qsTr("Use these controls to stop or restart the current video session.")
        }

        QGCLabel {
            Layout.fillWidth:   true
            text:               _videoPausedByUser
                                ? qsTr("Status: Stopped by user")
                                : (_videoManager.streaming
                                    ? qsTr("Status: Streaming")
                                    : qsTr("Status: Ready"))
        }

        RowLayout {
            Layout.fillWidth:   true

            QGCButton {
                text:               qsTr("Stop Video")
                enabled:            !_videoPausedByUser
                onClicked:          _videoManager.pauseVideo()
            }

            QGCButton {
                text:               _videoPausedByUser ? qsTr("Start Video") : qsTr("Restart Video")
                onClicked:          _videoManager.restartVideo()
            }
        }
    }

    SettingsGroupLayout {
        Layout.fillWidth: true
        heading:            qsTr("Local Video Storage")

        LabelledFactComboBox {
            Layout.fillWidth:   true
            label:              qsTr("Record File Format")
            fact:               _videoSettings.recordingFormat
            visible:            _videoSettings.recordingFormat.visible
        }

        FactCheckBoxSlider {
            Layout.fillWidth:   true
            text:               qsTr("Auto-Delete Saved Recordings")
            fact:               _videoSettings.enableStorageLimit
            visible:            fact.visible
        }

        LabelledFactTextField {
            Layout.fillWidth:   true
            label:              qsTr("Max Storage Usage")
            fact:               _videoSettings.maxVideoSize
            visible:            fact.visible
            enabled:            _videoSettings.enableStorageLimit.rawValue
        }
    }
}
