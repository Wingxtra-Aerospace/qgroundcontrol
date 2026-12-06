/****************************************************************************
 *
 * (c) 2009-2024 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#include "LinkInterface.h"
#include "LinkManager.h"
#include "QGCApplication.h"
#include "QGCLoggingCategory.h"
#include "MAVLinkSigning.h"
#include "SettingsManager.h"
#include "MavlinkSettings.h"

#include <QtCore/QDateTime>
#include <QtCore/QTimer>
#include <QtQml/QQmlEngine>

QGC_LOGGING_CATEGORY(LinkInterfaceLog, "qgc.comms.linkinterface")

LinkInterface::LinkInterface(SharedLinkConfigurationPtr &config, QObject *parent)
    : QObject(parent)
    , _config(config)
{
    QQmlEngine::setObjectOwnership(this, QQmlEngine::CppOwnership);
}

LinkInterface::~LinkInterface()
{
    if (_vehicleReferenceCount != 0) {
        qCWarning(LinkInterfaceLog) << Q_FUNC_INFO << "still have vehicle references:" << _vehicleReferenceCount;
    }

    _config.reset();
}

uint8_t LinkInterface::mavlinkChannel() const
{
    if (!mavlinkChannelIsSet()) {
        qCWarning(LinkInterfaceLog) << Q_FUNC_INFO << "mavlinkChannelIsSet() == false";
    }

    return _mavlinkChannel;
}

bool LinkInterface::mavlinkChannelIsSet() const
{
    return (LinkManager::invalidMavlinkChannel() != _mavlinkChannel);
}

bool LinkInterface::initMavlinkSigning()
{
    // Outgoing messages are signed on every link when a key is set, otherwise a vehicle that requires
    // signing ignores our commands. Secure links (direct USB) still accept unsigned incoming messages so
    // a vehicle that has no key yet can be set up over USB.
    auto mavlinkSettings = SettingsManager::instance()->mavlinkSettings();
    const QByteArray signingKeyBytes = mavlinkSettings->mavlink2SigningKey()->rawValue().toByteArray();
    const mavlink_accept_unsigned_t acceptUnsigned = isSecureConnection()
        ? MAVLinkSigning::secureConnectionAccceptUnsignedCallback
        : MAVLinkSigning::insecureConnectionAccceptUnsignedCallback;

    _signingRejectCount = 0;
    _signingRejectWindowStartMs = 0;
    _signingLastNoticeMs = 0;
    _signingNoKeyNoticeShown = false;

    if (!MAVLinkSigning::initSigning(static_cast<mavlink_channel_t>(_mavlinkChannel), signingKeyBytes, acceptUnsigned)) {
        qCWarning(LinkInterfaceLog) << Q_FUNC_INFO << "Failed To enable Signing on channel" << _mavlinkChannel;
        return false;
    }

    qCDebug(LinkInterfaceLog) << "Signing" << (signingKeyBytes.isEmpty() ? "disabled" : "enabled") << "on channel" << _mavlinkChannel
                              << (isSecureConnection() ? "(secure link)" : "");
    return true;
}

bool LinkInterface::_allocateMavlinkChannel()
{
    Q_ASSERT(!mavlinkChannelIsSet());

    if (mavlinkChannelIsSet()) {
        qCWarning(LinkInterfaceLog) << Q_FUNC_INFO << "already have" << _mavlinkChannel;
        return true;
    }

    _mavlinkChannel = LinkManager::instance()->allocateMavlinkChannel();

    if (!mavlinkChannelIsSet()) {
        qCWarning(LinkInterfaceLog) << Q_FUNC_INFO << "failed";
        return false;
    }

    qCDebug(LinkInterfaceLog) << "_allocateMavlinkChannel" << _mavlinkChannel;

    initMavlinkSigning();

    return true;
}

void LinkInterface::_freeMavlinkChannel()
{
    qCDebug(LinkInterfaceLog) << Q_FUNC_INFO << _mavlinkChannel;

    if (!mavlinkChannelIsSet()) {
        return;
    }

    LinkManager::instance()->freeMavlinkChannel(_mavlinkChannel);
    _mavlinkChannel = LinkManager::invalidMavlinkChannel();
}

void LinkInterface::writeBytesThreadSafe(const char *bytes, int length)
{
    const QByteArray data(bytes, length);
    (void) QMetaObject::invokeMethod(this, "_writeBytes", Qt::AutoConnection, data);
}

void LinkInterface::removeVehicleReference()
{
    if (_vehicleReferenceCount != 0) {
        _vehicleReferenceCount--;
        _connectionRemoved();
    } else {
        qCWarning(LinkInterfaceLog) << Q_FUNC_INFO << "called with no vehicle references";
    }
}

void LinkInterface::_connectionRemoved()
{
    if (_vehicleReferenceCount == 0) {
        // Since there are no vehicles on the link we can disconnect it right now
        disconnect();
    } else {
        // If there are still vehicles on this link we allow communication lost to trigger and don't automatically disconect until all the vehicles go away
    }
}

void LinkInterface::reportSigningRx(SigningRx event)
{
    static constexpr int kRejectThreshold = 5;          // rejected messages ...
    static constexpr qint64 kRejectWindowMs = 5000;     // ... within this window before warning
    static constexpr qint64 kNoticeRepeatMs = 30000;    // don't repeat the warning more often than this

    const qint64 now = QDateTime::currentMSecsSinceEpoch();

    switch (event) {
    case SigningRx::Accepted:
        _signingRejectCount = 0;
        _signingRejectWindowStartMs = 0;
        return;

    case SigningRx::SignedWithoutLocalKey:
        if (_signingNoKeyNoticeShown) {
            return;
        }
        _signingNoKeyNoticeShown = true;
        _showSigningNotice(tr("The vehicle is signing its MAVLink messages but Nexus has no signing key, so the vehicle may ignore commands from Nexus on this link. An admin can set the key in Application Settings > Telemetry."));
        return;

    case SigningRx::RejectedWrongKey:
    case SigningRx::RejectedUnsigned:
        break;
    }

    if ((_signingRejectWindowStartMs == 0) || ((now - _signingRejectWindowStartMs) > kRejectWindowMs)) {
        _signingRejectWindowStartMs = now;
        _signingRejectCount = 0;
    }
    if (++_signingRejectCount < kRejectThreshold) {
        return;
    }
    if ((_signingLastNoticeMs != 0) && ((now - _signingLastNoticeMs) < kNoticeRepeatMs)) {
        return;
    }
    _signingLastNoticeMs = now;

    if (event == SigningRx::RejectedWrongKey) {
        _showSigningNotice(tr("Messages from the vehicle are signed with a different key and are being ignored. Make sure Nexus and the vehicle use the same signing key."));
    } else {
        _showSigningNotice(tr("Nexus has a signing key but the vehicle is not signing, so its messages are being ignored. Send the key to the vehicle over USB, or turn signing off in Nexus."));
    }
}

void LinkInterface::_showSigningNotice(const QString &message)
{
    const QString linkName = _config ? _config->name() : QString();
    qCWarning(LinkInterfaceLog) << "MAVLink signing:" << linkName << message;
    const QString title = linkName.isEmpty() ? tr("MAVLink Signing") : tr("MAVLink Signing (%1)").arg(linkName);
    QTimer::singleShot(0, qgcApp(), [message, title]() {
        qgcApp()->showTransientTopMessage(message, title, 10000, QStringLiteral("warning"));
    });
}
