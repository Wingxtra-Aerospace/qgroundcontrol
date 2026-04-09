/****************************************************************************
 *
 * (c) 2009-2024 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#include "Viewer3DSettings.h"

#include <QtQml/QQmlEngine>

DECLARE_SETTINGGROUP(Viewer3D, "Viewer3D")
{
    qmlRegisterUncreatableType<Viewer3DSettings>("QGroundControl.SettingsManager", 1, 0, "Viewer3DSettings", "Reference only");
}

DECLARE_SETTINGSFACT(Viewer3DSettings, enabled)
DECLARE_SETTINGSFACT(Viewer3DSettings, streamingProviderToken)
DECLARE_SETTINGSFACT(Viewer3DSettings, vehicleAltitudeBias)
DECLARE_SETTINGSFACT(Viewer3DSettings, vehicleIconScale)
DECLARE_SETTINGSFACT(Viewer3DSettings, trailThicknessScale)
DECLARE_SETTINGSFACT(Viewer3DSettings, missionColorIntensity)
DECLARE_SETTINGSFACT(Viewer3DSettings, qualityMode)
DECLARE_SETTINGSFACT(Viewer3DSettings, baseStyleMode)


