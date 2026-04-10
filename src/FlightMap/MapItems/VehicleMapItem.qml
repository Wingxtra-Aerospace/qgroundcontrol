/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick
import QtQuick.Effects
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.ScreenTools
import QGroundControl.Vehicle
import QGroundControl.Controls

/// Marker for displaying a vehicle location on the map
MapQuickItem {
    id: _root

    property var    vehicle                                                         /// Vehicle object, undefined for ADSB vehicle
    property var    map
    property double altitude:       Number.NaN                                      ///< NAN to not show
    property string callsign:       ""                                              ///< Vehicle callsign
    property double heading:        vehicle ? vehicle.heading.value : Number.NaN    ///< Vehicle heading, NAN for none
    property real   size:           ScreenTools.defaultFontPixelHeight * 3          /// Default size for icon, most usage overrides this
    property bool   alert:          false                                           /// Collision alert
    property bool   showTelemetryOverlay: false

    anchorPoint.x:  vehicleItem.width  / 2
    anchorPoint.y:  vehicleItem.height / 2
    visible:        coordinate.isValid

    property var    _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property bool   _adsbVehicle:   vehicle ? false : true
    property var    _map:           map
    property bool   _multiVehicle:  QGroundControl.multiVehicleManager.vehicles.count > 1
    property var    _vehicleIconColorPalette: [
        "#F96442", // warm red-orange
        "#3CC1FE", // sky blue
        "#64DF72", // green
        "#FCC747", // amber
        "#C282FA", // violet
        "#26E0C9", // aqua
        "#FB86C3", // pink
        "#9CDF40"  // lime
    ]
    property var    _vehicleIconEdgeColorPalette: [
        "#A23D25", // warm red-orange edge
        "#1E7AA8", // sky blue edge
        "#2F8A49", // green edge
        "#A6852A", // amber edge
        "#7C48AE", // violet edge
        "#198F80", // aqua edge
        "#A44D7A", // pink edge
        "#6B922A"  // lime edge
    ]
    property string _vehicleOpaqueIconSource: (vehicle && vehicle.vehicleImageOpaque && vehicle.vehicleImageOpaque.length > 0)
        ? vehicle.vehicleImageOpaque
        : "/qmlimages/vehicleArrowOpaque.svg"
    property string _vehicleOutlineIconSource: (vehicle && vehicle.vehicleImageOutline && vehicle.vehicleImageOutline.length > 0)
        ? vehicle.vehicleImageOutline
        : "/qmlimages/vehicleArrowOutline.svg"
    property color  _vehicleIconColor: _adsbVehicle
        ? "white"
        : _vehicleIconColorForId(vehicle ? vehicle.id : 0)
    property color  _vehicleIconEdgeColor: _adsbVehicle
        ? Qt.rgba(1, 1, 1, 0.85)
        : _vehicleIconEdgeColorForId(vehicle ? vehicle.id : 0)

    function _vehicleIconPaletteIndexForId(vehicleId, palette) {
        const key = String(vehicleId === undefined || vehicleId === null ? "active" : vehicleId)
        let hash = 0
        for (let i = 0; i < key.length; i++) {
            hash = ((hash * 31) + key.charCodeAt(i)) >>> 0
        }
        if (!palette || palette.length === 0) {
            return 0
        }
        return hash % palette.length
    }

    function _vehicleIconColorForId(vehicleId) {
        const palette = _vehicleIconColorPalette
        if (!palette || palette.length === 0) {
            return "white"
        }
        return palette[_vehicleIconPaletteIndexForId(vehicleId, palette)]
    }

    function _vehicleIconEdgeColorForId(vehicleId) {
        const palette = _vehicleIconEdgeColorPalette
        if (!palette || palette.length === 0) {
            return Qt.rgba(0, 0, 0, 0.75)
        }
        return palette[_vehicleIconPaletteIndexForId(vehicleId, palette)]
    }

    function _formatTelemetryMeters(value) {
        const numericValue = Number(value)
        if (!isFinite(numericValue)) {
            return "--"
        }

        return numericValue.toFixed(1) + " m"
    }

    function _formatSignedTelemetryMeters(value) {
        const numericValue = Number(value)
        if (!isFinite(numericValue)) {
            return "--"
        }

        const absoluteText = Math.abs(numericValue).toFixed(1) + " m"
        if (numericValue > 0) {
            return "+" + absoluteText
        }
        if (numericValue < 0) {
            return "-" + absoluteText
        }
        return absoluteText
    }

    function _telemetryVehicleIdPrefix() {
        if (!vehicle || vehicle.id === undefined || vehicle.id === null) {
            return ""
        }

        return "#" + String(vehicle.id) + " "
    }

    function _telemetryHomeAmslMeters() {
        if (vehicle && vehicle.homePosition && vehicle.homePosition.isValid && isFinite(Number(vehicle.homePosition.altitude))) {
            return Number(vehicle.homePosition.altitude)
        }

        return Number.NaN
    }

    function _telemetryElevationEnabled() {
        return QGroundControl.loadBoolGlobalSetting("FlyView/ViewControls/ElevationEnabled", true)
    }

    function _telemetryAltitudeMetrics() {
        if (!vehicle) {
            return null
        }

        const altitudeAmslMeters = (vehicle.altitudeAMSL && isFinite(Number(vehicle.altitudeAMSL.rawValue)))
                ? Number(vehicle.altitudeAMSL.rawValue)
                : Number.NaN
        const altitudeRelativeMeters = (vehicle.altitudeRelative && isFinite(Number(vehicle.altitudeRelative.rawValue)))
                ? Number(vehicle.altitudeRelative.rawValue)
                : Number.NaN
        const altitudeAboveTerrainMeters = (vehicle.altitudeAboveTerr && isFinite(Number(vehicle.altitudeAboveTerr.rawValue)))
                ? Number(vehicle.altitudeAboveTerr.rawValue)
                : Number.NaN
        const homeAmslMeters = _telemetryHomeAmslMeters()
        const homeTerrainAmslMeters = (vehicle && isFinite(Number(vehicle.homeTerrainAltitudeAmsl)))
                ? Number(vehicle.homeTerrainAltitudeAmsl)
                : Number.NaN
        const elevationEnabled = _telemetryElevationEnabled()

        if (!elevationEnabled) {
            const flatRelativeMeters = isFinite(altitudeRelativeMeters)
                    ? altitudeRelativeMeters
                    : (isFinite(altitudeAboveTerrainMeters)
                        ? altitudeAboveTerrainMeters
                        : (isFinite(altitudeAmslMeters) && isFinite(homeAmslMeters)
                            ? (altitudeAmslMeters - homeAmslMeters)
                            : Number.NaN))
            const flatAmslMeters = isFinite(altitudeAmslMeters)
                    ? altitudeAmslMeters
                    : (isFinite(flatRelativeMeters) && isFinite(homeAmslMeters)
                        ? (homeAmslMeters + flatRelativeMeters)
                        : Number.NaN)

            return {
                aglMeters: isFinite(flatRelativeMeters) ? Math.max(0.0, flatRelativeMeters) : Number.NaN,
                amslMeters: flatAmslMeters,
                relativeMeters: flatRelativeMeters,
                homeAmslMeters: homeAmslMeters,
                terrainHomeDeltaMeters: 0.0
            }
        }

        const currentTerrainAmslMeters = (isFinite(altitudeAmslMeters) && isFinite(altitudeAboveTerrainMeters))
                ? (altitudeAmslMeters - altitudeAboveTerrainMeters)
                : Number.NaN
        let groundVsHomeMeters = Number.NaN
        if (isFinite(currentTerrainAmslMeters) && isFinite(homeTerrainAmslMeters)) {
            groundVsHomeMeters = currentTerrainAmslMeters - homeTerrainAmslMeters
        } else if (isFinite(altitudeRelativeMeters) && isFinite(altitudeAboveTerrainMeters)) {
            groundVsHomeMeters = altitudeRelativeMeters - altitudeAboveTerrainMeters
        } else if (isFinite(currentTerrainAmslMeters) && isFinite(homeAmslMeters)) {
            groundVsHomeMeters = currentTerrainAmslMeters - homeAmslMeters
        }

        const aglMeters = (isFinite(altitudeRelativeMeters) && isFinite(groundVsHomeMeters))
                ? Math.max(0.0, altitudeRelativeMeters - groundVsHomeMeters)
                : (isFinite(altitudeAboveTerrainMeters)
                    ? Math.max(0.0, altitudeAboveTerrainMeters)
                    : (isFinite(altitudeRelativeMeters)
                        ? Math.max(0.0, altitudeRelativeMeters)
                        : (isFinite(altitudeAmslMeters) && isFinite(homeAmslMeters)
                            ? Math.max(0.0, altitudeAmslMeters - homeAmslMeters)
                            : Number.NaN)))

        return {
            aglMeters: aglMeters,
            amslMeters: altitudeAmslMeters,
            relativeMeters: altitudeRelativeMeters,
            homeAmslMeters: homeAmslMeters,
            terrainHomeDeltaMeters: groundVsHomeMeters
        }
    }

    function _telemetryAglMeters() {
        const metrics = _telemetryAltitudeMetrics()
        return metrics && isFinite(Number(metrics.aglMeters))
                ? Number(metrics.aglMeters)
                : Number.NaN
    }

    function _telemetryGroundVsHomeMeters() {
        const metrics = _telemetryAltitudeMetrics()
        return metrics && isFinite(Number(metrics.terrainHomeDeltaMeters))
                ? Number(metrics.terrainHomeDeltaMeters)
                : Number.NaN
    }

    function _vehicleTelemetryText() {
        if (!showTelemetryOverlay || _adsbVehicle || !vehicle) {
            return ""
        }

        return _telemetryVehicleIdPrefix() +
                "AGL " + _formatTelemetryMeters(_telemetryAglMeters()) +
                " | GROUND VS HOME " + _formatSignedTelemetryMeters(_telemetryGroundVsHomeMeters()) +
                "\n" +
                "HOME AMSL " + _formatTelemetryMeters(_telemetryHomeAmslMeters())
    }

    sourceItem: Item {
        id:         vehicleItem
        width:      vehicleIcon.width
        height:     vehicleIcon.height
        opacity:    _adsbVehicle || vehicle === _activeVehicle ? 1.0 : 0.5

        MultiEffect {
            source: vehicleIcon
            shadowEnabled: vehicleIcon.visible && _adsbVehicle
            shadowColor: Qt.rgba(0.94,0.91,0,1.0)
            shadowVerticalOffset: 4
            shadowHorizontalOffset: 4
            shadowBlur: 1.0
            shadowOpacity: 0.5
            shadowScale: 1.3
            blurMax: 32
            blurMultiplier: .1
        }

        MultiEffect {
            source:                  vehicleIcon
            shadowEnabled:           vehicleIcon.visible && !_adsbVehicle
            shadowColor:             Qt.rgba(0, 0, 0, 0.62)
            shadowVerticalOffset:    2
            shadowHorizontalOffset:  1
            shadowBlur:              0.72
            shadowOpacity:           0.72
            shadowScale:             1.08
            blurMax:                 24
            blurMultiplier:          0.08
        }
            
        Repeater {
            model: vehicle ? vehicle.gimbalController.gimbals : [] 
            
            Item {
                id:                           canvasItem
                anchors.centerIn:             vehicleItem
                width:                        vehicleItem.width * 2
                height:                       vehicleItem.height * 2
                property var gimbalYaw:       object.absoluteYaw.rawValue
                rotation:                     gimbalYaw + 180
                onGimbalYawChanged:           canvas.requestPaint()
                visible:                      vehicle && !isNaN(gimbalYaw) && QGroundControl.settingsManager.gimbalControllerSettings.showAzimuthIndicatorOnMap.rawValue
                opacity:                      object === vehicle.gimbalController.activeGimbal ? 1.0 : 0.4

                Canvas {
                    id:                           canvas
                    anchors.centerIn:             canvasItem
                    anchors.verticalCenterOffset: vehicleItem.width
                    width:                        vehicleItem.width
                    height:                       vehicleItem.height

                    onPaint:                      paintHeading()

                    function paintHeading() {
                        var context = getContext("2d")
                        // console.log("painting heading " + object.param1Raw + " " + opacity + " " + visible + " " + _index)
                        context.clearRect(0, 0, vehicleIcon.width, vehicleIcon.height);

                        var centerX = canvas.width / 2;
                        var centerY = canvas.height / 2;
                        var length = canvas.height * 1.3
                        var width = canvas.width * 0.6

                        var point1 = [centerX - width , centerY + canvas.height * 0.6]
                        var point2 = [centerX, centerY - canvas.height * 0.5]
                        var point3 = [centerX + width , centerY + canvas.height * 0.6]
                        var point4 = [centerX, centerY + canvas.height * 0.2]

                        // Draw the arrow
                        context.save();
                        context.globalAlpha = 0.9;
                        context.beginPath();
                        context.moveTo(centerX, centerY + canvas.height * 0.2);
                        context.lineTo(point1[0], point1[1]);
                        context.lineTo(point2[0], point2[1]);
                        context.lineTo(point3[0], point3[1]);
                        context.lineTo(point4[0], point4[1]);
                        context.closePath();

                        const gradient = context.createLinearGradient(canvas.width / 2, canvas.height , canvas.width / 2, 0);
                        gradient.addColorStop(0.3, Qt.rgba(255,255,255,0));
                        gradient.addColorStop(0.5, Qt.rgba(255,255,255,0.5));
                        gradient.addColorStop(1, qgcPal.mapIndicator);

                        context.fillStyle = gradient;
                        context.fill();
                        context.restore();
                    }
                }
            }
        }

        Item {
            id:                 vehicleIcon
            width:              _root.size
            height:             _root.size
            transform: Rotation {
                origin.x:       vehicleIcon.width  / 2
                origin.y:       vehicleIcon.height / 2
                angle:          isNaN(heading) ? 0 : heading
            }

            Image {
                anchors.fill:       parent
                visible:            _adsbVehicle
                source:             alert ? "/qmlimages/AlertAircraft.svg" : "/qmlimages/AwarenessAircraft.svg"
                mipmap:             true
                sourceSize.width:   _root.size
                fillMode:           Image.PreserveAspectFit
            }

            QGCColoredImage {
                anchors.centerIn:   parent
                width:              parent.width
                height:             parent.height
                visible:            !_adsbVehicle
                source:             _root._vehicleOutlineIconSource
                mipmap:             true
                sourceSize.width:   _root.size
                fillMode:           Image.PreserveAspectFit
                color:              _root._vehicleIconEdgeColor
                scale:              1.08
                opacity:            0.96
            }

            QGCColoredImage {
                anchors.centerIn:   parent
                width:              parent.width
                height:             parent.height
                visible:            !_adsbVehicle
                source:             _root._vehicleOpaqueIconSource
                mipmap:             true
                sourceSize.width:   _root.size
                fillMode:           Image.PreserveAspectFit
                color:              _root._vehicleIconColor
                scale:              0.94
            }
        }

        QGCMapLabel {
            id:                         vehicleLabel
            anchors.top:                parent.bottom
            anchors.horizontalCenter:   parent.horizontalCenter
            map:                        _map
            text:                       vehicleLabelText
            font.pointSize:             _adsbVehicle ? ScreenTools.defaultFontPointSize : ScreenTools.smallFontPointSize
            visible:                    _adsbVehicle ? !isNaN(altitude) : _multiVehicle
            property string vehicleLabelText: visible ?
                                                  (_adsbVehicle ?
                                                       QGroundControl.unitsConversion.metersToAppSettingsVerticalDistanceUnits(altitude).toFixed(0) + " " + QGroundControl.unitsConversion.appSettingsHorizontalDistanceUnitsString + "\n" + callsign :
                                                       (_multiVehicle ? qsTr("Vehicle %1").arg(vehicle.id) : "")) :
                                                   ""

        }

        Rectangle {
            id:                         telemetryOverlayCard
            anchors.top:                vehicleLabel.visible ? vehicleLabel.bottom : parent.bottom
            anchors.topMargin:          ScreenTools.defaultFontPixelHeight * 0.28
            anchors.horizontalCenter:   parent.horizontalCenter
            visible:                    showTelemetryOverlay && !_adsbVehicle && telemetryOverlayText.text.length > 0
            radius:                     ScreenTools.defaultFontPixelWidth * 0.55
            color:                      Qt.rgba(0.05, 0.09, 0.15, 0.87)
            border.width:               1
            border.color:               Qt.rgba(0.66, 0.82, 0.98, 0.38)
            opacity:                    0.98
            implicitWidth:              telemetryOverlayText.implicitWidth + (ScreenTools.defaultFontPixelWidth * 1.35)
            implicitHeight:             telemetryOverlayText.implicitHeight + (ScreenTools.defaultFontPixelHeight * 0.65)

            Rectangle {
                anchors.fill:           parent
                anchors.margins:        -1
                radius:                 parent.radius + 1
                color:                  "transparent"
                border.width:           1
                border.color:           Qt.rgba(1, 1, 1, 0.08)
                opacity:                0.85
            }

            QGCLabel {
                id:                     telemetryOverlayText
                anchors.centerIn:       parent
                width:                  implicitWidth
                text:                   _vehicleTelemetryText()
                color:                  "#F4FBFF"
                style:                  Text.Outline
                styleColor:             Qt.rgba(0, 0, 0, 0.72)
                font.pointSize:         ScreenTools.smallFontPointSize * 0.95
                font.weight:            Font.DemiBold
                horizontalAlignment:    Text.AlignHCenter
                verticalAlignment:      Text.AlignVCenter
                lineHeightMode:         Text.FixedHeight
                lineHeight:             ScreenTools.defaultFontPixelHeight * 0.9
            }
        }
    }
}
