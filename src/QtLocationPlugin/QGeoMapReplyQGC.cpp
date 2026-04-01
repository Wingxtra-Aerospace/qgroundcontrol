/****************************************************************************
 *
 * (c) 2009-2024 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#include "QGeoMapReplyQGC.h"

#include "ElevationMapProvider.h"
#include "MapProvider.h"
#include "QGCMapEngine.h"
#include "QGCMapUrlEngine.h"
#include "QGeoFileTileCacheQGC.h"
#include "SettingsManager.h"
#include "FlightMapSettings.h"

#include <DeviceInfo.h>
#include <QGCFileDownload.h>
#include <QGCLoggingCategory.h>

#include <QtCore/QFile>
#include <QtLocation/private/qgeotilespec_p.h>
#include <QtNetwork/QNetworkAccessManager>
#include <QtNetwork/QSslError>

QGC_LOGGING_CATEGORY(QGeoTiledMapReplyQGCLog, "qgc.qtlocationplugin.qgeomapreplyqgc")

QByteArray QGeoTiledMapReplyQGC::_bingNoTileImage;
QByteArray QGeoTiledMapReplyQGC::_badTile;

namespace {

SharedMapProvider providerFromCurrentMapSettings()
{
    FlightMapSettings *const flightMapSettings = SettingsManager::instance()->flightMapSettings();
    if (!flightMapSettings) {
        return nullptr;
    }

    const QString providerName = flightMapSettings->mapProvider()->rawValue().toString().trimmed();
    const QString mapType = flightMapSettings->mapType()->rawValue().toString().trimmed();
    if (providerName.isEmpty() || mapType.isEmpty()) {
        return nullptr;
    }

    return UrlFactory::getMapProviderFromProviderType(QStringLiteral("%1 %2").arg(providerName, mapType));
}

SharedMapProvider resolveProvider(int mapId)
{
    SharedMapProvider provider = UrlFactory::getMapProviderFromQtMapId(mapId);
    if (provider) {
        return provider;
    }

    return providerFromCurrentMapSettings();
}

} // namespace

QGeoTiledMapReplyQGC::QGeoTiledMapReplyQGC(QNetworkAccessManager *networkManager, const QNetworkRequest &request, const QGeoTileSpec &spec, QObject *parent)
    : QGeoTiledMapReply(spec, parent)
    , _networkManager(networkManager)
    , _request(request)
{
    // qCDebug(QGeoTiledMapReplyQGCLog) << Q_FUNC_INFO << this;

    _initDataFromResources();

    (void) connect(this, &QGeoTiledMapReplyQGC::errorOccurred, this, [this](QGeoTiledMapReply::Error error, const QString &errorString) {
        qCWarning(QGeoTiledMapReplyQGCLog) << error << errorString;
        setMapImageData(_badTile);
        setMapImageFormat("png");
        setCached(false);
    }, Qt::AutoConnection);

    const SharedMapProvider mapProvider = resolveProvider(spec.mapId());
    if (mapProvider) {
        const QList<QUrl> candidateUrls = mapProvider->getTileURLs(spec.x(), spec.y(), spec.zoom());
        _requestSequence.reserve(candidateUrls.size());
        for (const QUrl &url : candidateUrls) {
            QNetworkRequest candidateRequest(_request);
            candidateRequest.setUrl(url);
            _requestSequence.append(candidateRequest);
        }
        if (!_requestSequence.isEmpty()) {
            _request = _requestSequence.first();
            _requestSequenceIndex = 0;
        }
    }

    const QString providerType = mapProvider ? mapProvider->getMapName() : UrlFactory::getProviderTypeFromQtMapId(spec.mapId());
    QGCFetchTileTask* const task = QGeoFileTileCacheQGC::createFetchTileTask(providerType, spec.x(), spec.y(), spec.zoom());
    (void) connect(task, &QGCFetchTileTask::tileFetched, this, &QGeoTiledMapReplyQGC::_cacheReply);
    (void) connect(task, &QGCMapTask::error, this, &QGeoTiledMapReplyQGC::_cacheError);
    getQGCMapEngine()->addTask(task);
}

QGeoTiledMapReplyQGC::~QGeoTiledMapReplyQGC()
{
    // qCDebug(QGeoTiledMapReplyQGCLog) << Q_FUNC_INFO << this;
}

void QGeoTiledMapReplyQGC::_initDataFromResources()
{
    if (_bingNoTileImage.isEmpty()) {
        QFile file(":/res/BingNoTileBytes.dat");
        if (file.open(QFile::ReadOnly)) {
            _bingNoTileImage = file.readAll();
            file.close();
        }
    }

    if (_badTile.isEmpty()) {
        QFile file(":/res/images/notile.png");
        if (file.open(QFile::ReadOnly)) {
            _badTile = file.readAll();
            file.close();
        }
    }
}

bool QGeoTiledMapReplyQGC::_issueNextRequest()
{
    if (_requestSequenceIndex >= _requestSequence.size()) {
        return false;
    }

    _request = _requestSequence[_requestSequenceIndex++];
    _request.setOriginatingObject(this);

    QNetworkReply* const reply = _networkManager->get(_request);
    reply->setParent(this);
    QGCFileDownload::setIgnoreSSLErrorsIfNeeded(*reply);

    (void) connect(reply, &QNetworkReply::finished, this, &QGeoTiledMapReplyQGC::_networkReplyFinished);
    (void) connect(reply, &QNetworkReply::errorOccurred, this, &QGeoTiledMapReplyQGC::_networkReplyError);
    (void) connect(reply, &QNetworkReply::sslErrors, this, &QGeoTiledMapReplyQGC::_networkReplySslErrors);
    (void) connect(this, &QGeoTiledMapReplyQGC::aborted, reply, &QNetworkReply::abort);
    return true;
}

void QGeoTiledMapReplyQGC::_networkReplyFinished()
{
    QNetworkReply* const reply = qobject_cast<QNetworkReply*>(sender());
    if (!reply) {
        setError(QGeoTiledMapReply::UnknownError, tr("Unexpected Error"));
        return;
    }
    reply->deleteLater();

    if (reply->error() != QNetworkReply::NoError) {
        if (_issueNextRequest()) {
            return;
        }
        setError(QGeoTiledMapReply::CommunicationError, reply->errorString());
        return;
    }

    if (!reply->isOpen()) {
        if (_issueNextRequest()) {
            return;
        }
        setError(QGeoTiledMapReply::ParseError, tr("Empty Reply"));
        return;
    }

    const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if ((statusCode < HTTP_Response::SUCCESS_OK) || (statusCode >= HTTP_Response::REDIRECTION_MULTIPLE_CHOICES)) {
        if (_issueNextRequest()) {
            return;
        }
        setError(QGeoTiledMapReply::CommunicationError, reply->attribute(QNetworkRequest::HttpReasonPhraseAttribute).toString());
        return;
    }

    QByteArray image = reply->readAll();
    if (image.isEmpty()) {
        if (_issueNextRequest()) {
            return;
        }
        setError(QGeoTiledMapReply::ParseError, tr("Image is Empty"));
        return;
    }

    const SharedMapProvider mapProvider = resolveProvider(tileSpec().mapId());
    Q_CHECK_PTR(mapProvider);

    if (mapProvider->isBingProvider() && (image == _bingNoTileImage)) {
        if (_issueNextRequest()) {
            return;
        }
        setError(QGeoTiledMapReply::CommunicationError, tr("Bing Tile Above Zoom Level"));
        return;
    }

    if (mapProvider->isElevationProvider()) {
        const SharedElevationProvider elevationProvider = std::dynamic_pointer_cast<const ElevationProvider>(mapProvider);
        image = elevationProvider->serialize(image);
        if (image.isEmpty()) {
            if (_issueNextRequest()) {
                return;
            }
            setError(QGeoTiledMapReply::ParseError, tr("Failed to Serialize Terrain Tile"));
            return;
        }
    }
    setMapImageData(image);

    const QString format = mapProvider->getImageFormat(image);
    if (format.isEmpty()) {
        setError(QGeoTiledMapReply::ParseError, tr("Unknown Format"));
        return;
    }
    setMapImageFormat(format);

    QGeoFileTileCacheQGC::cacheTile(mapProvider->getMapName(), tileSpec().x(), tileSpec().y(), tileSpec().zoom(), image, format);

    setFinished(true);
}

void QGeoTiledMapReplyQGC::_networkReplyError(QNetworkReply::NetworkError error)
{
    if (error != QNetworkReply::OperationCanceledError) {
        const QNetworkReply* const reply = qobject_cast<const QNetworkReply*>(sender());
        qCWarning(QGeoTiledMapReplyQGCLog) << "Tile request error" << error << (reply ? reply->url() : QUrl()) << (reply ? reply->errorString() : QStringLiteral("Invalid Reply"));
    } else {
        setFinished(true);
    }
}

void QGeoTiledMapReplyQGC::_networkReplySslErrors(const QList<QSslError> &errors)
{
    QString errorString;
    for (const QSslError &error : errors) {
        if (!errorString.isEmpty()) {
            (void) errorString.append('\n');
        }
        (void) errorString.append(error.errorString());
    }

    if (!errorString.isEmpty()) {
        setError(QGeoTiledMapReply::CommunicationError, errorString);
    }
}

void QGeoTiledMapReplyQGC::_cacheReply(QGCCacheTile *tile)
{
    if (tile) {
        setMapImageData(tile->img());
        setMapImageFormat(tile->format());
        setCached(true);
        setFinished(true);
        delete tile;
    } else {
        setError(QGeoTiledMapReply::UnknownError, tr("Invalid Cache Tile"));
    }
}

void QGeoTiledMapReplyQGC::_cacheError(QGCMapTask::TaskType type, QStringView errorString)
{
    Q_UNUSED(errorString);

    Q_ASSERT(type == QGCMapTask::taskFetchTile);

    if (!QGCDeviceInfo::isInternetAvailable()) {
        setError(QGeoTiledMapReply::CommunicationError, tr("Network Not Available"));
        return;
    }

    if (!_issueNextRequest()) {
        setError(QGeoTiledMapReply::CommunicationError, tr("Invalid Tile Request"));
    }
}

void QGeoTiledMapReplyQGC::abort()
{
    QGeoTiledMapReply::abort();
}
