/****************************************************************************
 *
 * (c) 2009-2024 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#include "TerrainTileArduPilotSRTM.h"
#include "QGCLoggingCategory.h"

#include <QtCore/QBuffer>
#include <QtCore/QFileInfo>
#include <QtCore/QRegularExpression>
#include <QtCore/QtEndian>
#include <QtCore/private/qzipreader_p.h>

#include <limits>

QGC_LOGGING_CATEGORY(TerrainTileArduPilotSRTMLog, "qgc.terrain.terraintileardupilotsrtm")

namespace {

constexpr int kSrtm1SampleCount = 3601;
constexpr int kSrtm3SampleCount = 1201;
constexpr qint16 kInvalidElevationThreshold = -1000;

int sampleCountForByteCount(qsizetype byteCount)
{
    if (byteCount == (kSrtm1SampleCount * kSrtm1SampleCount * static_cast<qsizetype>(sizeof(qint16)))) {
        return kSrtm1SampleCount;
    }

    if (byteCount == (kSrtm3SampleCount * kSrtm3SampleCount * static_cast<qsizetype>(sizeof(qint16)))) {
        return kSrtm3SampleCount;
    }

    return 0;
}

qint16 sampleAt(const QByteArray &data, int sampleCount, int rowFromNorth, int column)
{
    const qsizetype sampleIndex = (static_cast<qsizetype>(rowFromNorth) * sampleCount) + column;
    const qsizetype byteOffset = sampleIndex * static_cast<qsizetype>(sizeof(qint16));
    return qFromBigEndian<qint16>(reinterpret_cast<const uchar *>(data.constData()) + byteOffset);
}

qint16 averagedCellValue(const QByteArray &data, int sampleCount, int southRowFromNorth, int northRowFromNorth, int westColumn, int eastColumn)
{
    const qint16 samples[] = {
        sampleAt(data, sampleCount, southRowFromNorth, westColumn),
        sampleAt(data, sampleCount, southRowFromNorth, eastColumn),
        sampleAt(data, sampleCount, northRowFromNorth, westColumn),
        sampleAt(data, sampleCount, northRowFromNorth, eastColumn),
    };

    qint64 sum = 0;
    int validCount = 0;
    for (const qint16 sample : samples) {
        if (sample > kInvalidElevationThreshold) {
            sum += sample;
            validCount++;
        }
    }

    if (validCount == 0) {
        return 0;
    }

    return static_cast<qint16>(qRound(static_cast<double>(sum) / static_cast<double>(validCount)));
}

} // namespace

TerrainTileArduPilotSRTM::TerrainTileArduPilotSRTM(const QByteArray &byteArray)
    : TerrainTile(byteArray)
{
}

TerrainTileArduPilotSRTM::~TerrainTileArduPilotSRTM() = default;

bool TerrainTileArduPilotSRTM::_boundsFromFileName(const QString &fileName, double &swLat, double &swLon)
{
    static const QRegularExpression tileRegex(QStringLiteral("^([NS])(\\d{2})([EW])(\\d{3})\\.hgt$"), QRegularExpression::CaseInsensitiveOption);

    const QString baseName = QFileInfo(fileName).fileName();
    const QRegularExpressionMatch match = tileRegex.match(baseName);
    if (!match.hasMatch()) {
        return false;
    }

    const int latDegrees = match.captured(2).toInt();
    const int lonDegrees = match.captured(4).toInt();

    swLat = (match.captured(1).compare(QStringLiteral("S"), Qt::CaseInsensitive) == 0) ? -latDegrees : latDegrees;
    swLon = (match.captured(3).compare(QStringLiteral("W"), Qt::CaseInsensitive) == 0) ? -lonDegrees : lonDegrees;

    return true;
}

QByteArray TerrainTileArduPilotSRTM::serializeFromData(const QByteArray &input)
{
    QBuffer zipBuffer;
    zipBuffer.setData(input);
    if (!zipBuffer.open(QIODevice::ReadOnly)) {
        qCWarning(TerrainTileArduPilotSRTMLog) << Q_FUNC_INFO << "Could not open zip buffer";
        return QByteArray();
    }

    QZipReader zipReader(&zipBuffer);
    if (!zipReader.isReadable()) {
        qCWarning(TerrainTileArduPilotSRTMLog) << Q_FUNC_INFO << "Unreadable SRTM zip payload";
        return QByteArray();
    }

    QByteArray hgtData;
    QString hgtFileName;
    const QList<QZipReader::FileInfo> files = zipReader.fileInfoList();
    for (const QZipReader::FileInfo &fileInfo : files) {
        if (fileInfo.isDir) {
            continue;
        }

        const QString fileName = QFileInfo(fileInfo.filePath).fileName();
        if (!fileName.endsWith(QStringLiteral(".hgt"), Qt::CaseInsensitive)) {
            continue;
        }

        hgtData = zipReader.fileData(fileInfo.filePath);
        hgtFileName = fileName;
        break;
    }
    zipReader.close();

    if (hgtData.isEmpty() || hgtFileName.isEmpty()) {
        qCWarning(TerrainTileArduPilotSRTMLog) << Q_FUNC_INFO << "No .hgt file found in SRTM zip";
        return QByteArray();
    }

    const int sampleCount = sampleCountForByteCount(hgtData.size());
    if (sampleCount == 0) {
        qCWarning(TerrainTileArduPilotSRTMLog) << Q_FUNC_INFO << "Unexpected HGT payload size" << hgtData.size();
        return QByteArray();
    }

    double swLat = qQNaN();
    double swLon = qQNaN();
    if (!_boundsFromFileName(hgtFileName, swLat, swLon)) {
        qCWarning(TerrainTileArduPilotSRTMLog) << Q_FUNC_INFO << "Could not parse bounds from" << hgtFileName;
        return QByteArray();
    }

    const int cellCountLat = sampleCount - 1;
    const int cellCountLon = sampleCount - 1;
    const qsizetype tileHeaderBytes = static_cast<qsizetype>(sizeof(TileInfo_t));
    const qsizetype tileDataBytes = static_cast<qsizetype>(sizeof(qint16)) * cellCountLat * cellCountLon;
    QByteArray serialized(tileHeaderBytes + tileDataBytes, Qt::Uninitialized);

    TileInfo_t tileInfo{};
    tileInfo.swLat = swLat;
    tileInfo.swLon = swLon;
    tileInfo.neLat = swLat + 1.0;
    tileInfo.neLon = swLon + 1.0;
    tileInfo.gridSizeLat = static_cast<qint16>(cellCountLat);
    tileInfo.gridSizeLon = static_cast<qint16>(cellCountLon);

    auto *tileInfoPtr = reinterpret_cast<TileInfo_t *>(serialized.data());
    auto *tileDataPtr = reinterpret_cast<qint16 *>(serialized.data() + tileHeaderBytes);

    qint64 sum = 0;
    qint16 minElevation = std::numeric_limits<qint16>::max();
    qint16 maxElevation = std::numeric_limits<qint16>::min();

    qsizetype valueIndex = 0;
    for (int cellRow = 0; cellRow < cellCountLat; cellRow++) {
        const int southRowFromNorth = sampleCount - 1 - cellRow;
        const int northRowFromNorth = southRowFromNorth - 1;

        for (int cellColumn = 0; cellColumn < cellCountLon; cellColumn++) {
            const qint16 elevation = averagedCellValue(hgtData, sampleCount, southRowFromNorth, northRowFromNorth, cellColumn, cellColumn + 1);
            tileDataPtr[valueIndex++] = elevation;
            minElevation = qMin(minElevation, elevation);
            maxElevation = qMax(maxElevation, elevation);
            sum += elevation;
        }
    }

    tileInfo.minElevation = minElevation;
    tileInfo.maxElevation = maxElevation;
    tileInfo.avgElevation = static_cast<double>(sum) / static_cast<double>(cellCountLat * cellCountLon);

    *tileInfoPtr = tileInfo;
    return serialized;
}
