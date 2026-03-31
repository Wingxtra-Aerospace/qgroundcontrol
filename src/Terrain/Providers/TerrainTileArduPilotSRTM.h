/****************************************************************************
 *
 * (c) 2009-2024 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#pragma once

#include "TerrainTile.h"

#include <QtCore/QLoggingCategory>

Q_DECLARE_LOGGING_CATEGORY(TerrainTileArduPilotSRTMLog)

class TerrainTileArduPilotSRTM : public TerrainTile
{
public:
    explicit TerrainTileArduPilotSRTM(const QByteArray &byteArray);
    ~TerrainTileArduPilotSRTM();

    static QByteArray serializeFromData(const QByteArray &input);

private:
    static bool _boundsFromFileName(const QString &fileName, double &swLat, double &swLon);
};
