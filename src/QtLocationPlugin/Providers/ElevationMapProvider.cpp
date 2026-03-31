/****************************************************************************
 *
 * (c) 2009-2024 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 * License for the COPERNICUS dataset hosted on https://terrain-ce.suite.auterion.com/:
 *
 * © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under
 * COPERNICUS by the European Union and ESA; all rights reserved.
 *
 ****************************************************************************/

#include "ElevationMapProvider.h"
#include "TerrainTileArduPilotSRTM.h"
#include "TerrainTileCopernicus.h"

#include <QtCore/QDir>
#include <QtCore/QTemporaryFile>

int CopernicusElevationProvider::long2tileX(double lon, int z) const
{
    Q_UNUSED(z)
    return static_cast<int>(floor((lon + 180.0) / TerrainTileCopernicus::kTileSizeDegrees));
}

int CopernicusElevationProvider::lat2tileY(double lat, int z) const
{
    Q_UNUSED(z)
    return static_cast<int>(floor((lat + 90.0) / TerrainTileCopernicus::kTileSizeDegrees));
}

QString CopernicusElevationProvider::_getURL(int x, int y, int zoom) const
{
    Q_UNUSED(zoom)
    const double lat1 = (static_cast<double>(y) * TerrainTileCopernicus::kTileSizeDegrees) - 90.0;
    const double lon1 = (static_cast<double>(x) * TerrainTileCopernicus::kTileSizeDegrees) - 180.0;
    const double lat2 = (static_cast<double>(y + 1) * TerrainTileCopernicus::kTileSizeDegrees) - 90.0;
    const double lon2 = (static_cast<double>(x + 1) * TerrainTileCopernicus::kTileSizeDegrees) - 180.0;
    const QString url = _mapUrl.arg(lat1).arg(lon1).arg(lat2).arg(lon2);
    return url;
}

QGCTileSet CopernicusElevationProvider::getTileCount(int zoom, double topleftLon,
                                                     double topleftLat, double bottomRightLon,
                                                     double bottomRightLat) const
{
    QGCTileSet set;
    set.tileX0 = long2tileX(topleftLon, zoom);
    set.tileY0 = lat2tileY(bottomRightLat, zoom);
    set.tileX1 = long2tileX(bottomRightLon, zoom);
    set.tileY1 = lat2tileY(topleftLat, zoom);

    set.tileCount = (static_cast<quint64>(set.tileX1) -
                     static_cast<quint64>(set.tileX0) + 1) *
                    (static_cast<quint64>(set.tileY1) -
                     static_cast<quint64>(set.tileY0) + 1);

    set.tileSize = getAverageSize() * set.tileCount;

    return set;
}

QByteArray CopernicusElevationProvider::serialize(const QByteArray &image) const
{
    return TerrainTileCopernicus::serializeFromData(image);
}

int ArduPilotSRTMElevationProvider::long2tileX(double lon, int z) const
{
    Q_UNUSED(z)
    return static_cast<int>(floor(lon + 180.0));
}

int ArduPilotSRTMElevationProvider::lat2tileY(double lat, int z) const
{
    Q_UNUSED(z)
    return static_cast<int>(floor(lat + 90.0));
}

QString ArduPilotSRTMElevationProvider::_tileFileName(int x, int y) const
{
    const int swLon = x - 180;
    const int swLat = y - 90;

    return QStringLiteral("%1%2%3%4.hgt.zip")
        .arg(swLat >= 0 ? QStringLiteral("N") : QStringLiteral("S"))
        .arg(qAbs(swLat), 2, 10, QLatin1Char('0'))
        .arg(swLon >= 0 ? QStringLiteral("E") : QStringLiteral("W"))
        .arg(qAbs(swLon), 3, 10, QLatin1Char('0'));
}

QList<QUrl> ArduPilotSRTMElevationProvider::_srtm3TileURLs(const QString &tileFileName) const
{
    static const QStringList srtm3Regions = {
        QStringLiteral("Africa"),
        QStringLiteral("Antarctic"),
        QStringLiteral("Arctic"),
        QStringLiteral("Australia"),
        QStringLiteral("Eurasia"),
        QStringLiteral("Islands"),
        QStringLiteral("Misc"),
        QStringLiteral("North_America"),
        QStringLiteral("South_America"),
    };

    QList<QUrl> urls;
    urls.reserve(srtm3Regions.size());
    for (const QString &region : srtm3Regions) {
        urls.append(QUrl(QStringLiteral("https://terrain.ardupilot.org/SRTM3/%1/%2").arg(region, tileFileName)));
    }

    return urls;
}

QString ArduPilotSRTMElevationProvider::_getURL(int x, int y, int zoom) const
{
    Q_UNUSED(zoom)
    return QStringLiteral("%1/%2").arg(QString::fromLatin1(kProviderURL), _tileFileName(x, y));
}

QList<QUrl> ArduPilotSRTMElevationProvider::getTileURLs(int x, int y, int zoom) const
{
    Q_UNUSED(zoom)
    const QString tileFileName = _tileFileName(x, y);

    QList<QUrl> urls;
    urls.reserve(10);
    urls.append(QUrl(QStringLiteral("%1/%2").arg(QString::fromLatin1(kProviderURL), tileFileName)));
    urls.append(_srtm3TileURLs(tileFileName));
    return urls;
}

QGCTileSet ArduPilotSRTMElevationProvider::getTileCount(int zoom, double topleftLon,
                                                        double topleftLat, double bottomRightLon,
                                                        double bottomRightLat) const
{
    QGCTileSet set;
    set.tileX0 = long2tileX(topleftLon, zoom);
    set.tileY0 = lat2tileY(bottomRightLat, zoom);
    set.tileX1 = long2tileX(bottomRightLon, zoom);
    set.tileY1 = lat2tileY(topleftLat, zoom);

    set.tileCount = (static_cast<quint64>(set.tileX1) -
                     static_cast<quint64>(set.tileX0) + 1) *
                    (static_cast<quint64>(set.tileY1) -
                     static_cast<quint64>(set.tileY0) + 1);

    set.tileSize = getAverageSize() * set.tileCount;

    return set;
}

QByteArray ArduPilotSRTMElevationProvider::serialize(const QByteArray &image) const
{
    return TerrainTileArduPilotSRTM::serializeFromData(image);
}
