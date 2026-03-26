#include "PreciseGotoController.h"

#include "FactMetaData.h"
#include "PreciseGotoLogic.h"

#include <QtCore/QStringList>
#include <QtCore/QtGlobal>

PreciseGotoController::PreciseGotoController(QObject *parent)
    : QObject(parent)
{
    _recalculate();
}

bool PreciseGotoController::hasActiveVehicle() const
{
    return _hasActiveVehicle;
}

void PreciseGotoController::setHasActiveVehicle(bool hasActiveVehicle)
{
    if (_hasActiveVehicle == hasActiveVehicle) {
        return;
    }

    _hasActiveVehicle = hasActiveVehicle;
    emit contextChanged();
    _recalculate();
}

bool PreciseGotoController::actionAvailable() const
{
    return _actionAvailable;
}

void PreciseGotoController::setActionAvailable(bool actionAvailable)
{
    if (_actionAvailable == actionAvailable) {
        return;
    }

    _actionAvailable = actionAvailable;
    emit contextChanged();
    _recalculate();
}

QGeoCoordinate PreciseGotoController::vehicleCoordinate() const
{
    return _vehicleCoordinate;
}

void PreciseGotoController::setVehicleCoordinate(const QGeoCoordinate &vehicleCoordinate)
{
    if (_vehicleCoordinate == vehicleCoordinate) {
        return;
    }

    _vehicleCoordinate = vehicleCoordinate;
    emit contextChanged();
    _recalculate();
}

QGeoCoordinate PreciseGotoController::homePosition() const
{
    return _homePosition;
}

void PreciseGotoController::setHomePosition(const QGeoCoordinate &homePosition)
{
    if (_homePosition == homePosition) {
        return;
    }

    _homePosition = homePosition;
    emit contextChanged();
    _recalculate();
}

double PreciseGotoController::currentAltitudeMeters() const
{
    return _currentAltitudeMeters;
}

void PreciseGotoController::setCurrentAltitudeMeters(double currentAltitudeMeters)
{
    if ((qIsNaN(_currentAltitudeMeters) && qIsNaN(currentAltitudeMeters)) ||
        (!qIsNaN(_currentAltitudeMeters) && !qIsNaN(currentAltitudeMeters) && qFuzzyCompare(_currentAltitudeMeters, currentAltitudeMeters))) {
        return;
    }

    _currentAltitudeMeters = currentAltitudeMeters;
    emit contextChanged();
    _recalculate();
}

double PreciseGotoController::minAltitudeAppUnits() const
{
    return _minAltitudeAppUnits;
}

void PreciseGotoController::setMinAltitudeAppUnits(double minAltitudeAppUnits)
{
    if (qFuzzyCompare(_minAltitudeAppUnits, minAltitudeAppUnits)) {
        return;
    }

    _minAltitudeAppUnits = minAltitudeAppUnits;
    emit contextChanged();
    _recalculate();
}

double PreciseGotoController::maxAltitudeAppUnits() const
{
    return _maxAltitudeAppUnits;
}

void PreciseGotoController::setMaxAltitudeAppUnits(double maxAltitudeAppUnits)
{
    if (qFuzzyCompare(_maxAltitudeAppUnits, maxAltitudeAppUnits)) {
        return;
    }

    _maxAltitudeAppUnits = maxAltitudeAppUnits;
    emit contextChanged();
    _recalculate();
}

double PreciseGotoController::maxDistanceMeters() const
{
    return _maxDistanceMeters;
}

void PreciseGotoController::setMaxDistanceMeters(double maxDistanceMeters)
{
    if (qFuzzyCompare(_maxDistanceMeters, maxDistanceMeters)) {
        return;
    }

    _maxDistanceMeters = maxDistanceMeters;
    emit contextChanged();
    _recalculate();
}

QString PreciseGotoController::pasteCoordinateText() const
{
    return _pasteCoordinateText;
}

void PreciseGotoController::setPasteCoordinateText(const QString &pasteCoordinateText)
{
    if (_pasteCoordinateText == pasteCoordinateText) {
        return;
    }

    _pasteCoordinateText = pasteCoordinateText;
    emit pasteCoordinateTextChanged();

    const ParsedCoordinate parsedCoordinate = _parseCoordinateText(_pasteCoordinateText);
    if (parsedCoordinate.valid) {
        _setCoordinateText(QString::number(parsedCoordinate.latitude, 'f', 7),
                           QString::number(parsedCoordinate.longitude, 'f', 7));
    }

    _recalculate();
}

QString PreciseGotoController::latitudeText() const
{
    return _latitudeText;
}

void PreciseGotoController::setLatitudeText(const QString &latitudeText)
{
    if (_latitudeText == latitudeText) {
        return;
    }

    _latitudeText = latitudeText;
    emit latitudeTextChanged();
    _recalculate();
}

QString PreciseGotoController::longitudeText() const
{
    return _longitudeText;
}

void PreciseGotoController::setLongitudeText(const QString &longitudeText)
{
    if (_longitudeText == longitudeText) {
        return;
    }

    _longitudeText = longitudeText;
    emit longitudeTextChanged();
    _recalculate();
}

QString PreciseGotoController::altitudeText() const
{
    return _altitudeText;
}

void PreciseGotoController::setAltitudeText(const QString &altitudeText)
{
    if (_altitudeText == altitudeText) {
        return;
    }

    _altitudeText = altitudeText;
    emit altitudeTextChanged();
    _recalculate();
}

bool PreciseGotoController::vehicleCoordinateValid() const
{
    return _vehicleCoordinateValid;
}

bool PreciseGotoController::homePositionValid() const
{
    return _homePositionValid;
}

bool PreciseGotoController::currentAltitudeKnown() const
{
    return !qIsNaN(_currentAltitudeMeters);
}

bool PreciseGotoController::coordinateValid() const
{
    return _coordinateValid;
}

bool PreciseGotoController::altitudeValid() const
{
    return _altitudeValid;
}

QGeoCoordinate PreciseGotoController::targetCoordinate() const
{
    return _targetCoordinate;
}

double PreciseGotoController::targetAltitudeMeters() const
{
    return _targetAltitudeMeters;
}

double PreciseGotoController::distanceMeters() const
{
    return _distanceMeters;
}

QString PreciseGotoController::formattedDistance() const
{
    return _formattedDistance;
}

QString PreciseGotoController::currentAltitudeDisplay() const
{
    return _currentAltitudeDisplay;
}

bool PreciseGotoController::commandReady() const
{
    return _commandReady;
}

QString PreciseGotoController::validationMessage() const
{
    return _validationMessage;
}

void PreciseGotoController::reset(const QGeoCoordinate &initialCoordinate, double defaultAltitudeMeters)
{
    const QString altitudeText = QString::number(FactMetaData::metersToAppSettingsVerticalDistanceUnits(defaultAltitudeMeters).toDouble(), 'f', 1);

    bool latitudeChanged = _latitudeText != (initialCoordinate.isValid() ? QString::number(initialCoordinate.latitude(), 'f', 7) : QString());
    bool longitudeChanged = _longitudeText != (initialCoordinate.isValid() ? QString::number(initialCoordinate.longitude(), 'f', 7) : QString());
    bool altitudeChanged = _altitudeText != altitudeText;
    bool pasteChanged = !_pasteCoordinateText.isEmpty();

    _pasteCoordinateText.clear();
    _latitudeText = initialCoordinate.isValid() ? QString::number(initialCoordinate.latitude(), 'f', 7) : QString();
    _longitudeText = initialCoordinate.isValid() ? QString::number(initialCoordinate.longitude(), 'f', 7) : QString();
    _altitudeText = altitudeText;

    if (pasteChanged) {
        emit pasteCoordinateTextChanged();
    }
    if (latitudeChanged) {
        emit latitudeTextChanged();
    }
    if (longitudeChanged) {
        emit longitudeTextChanged();
    }
    if (altitudeChanged) {
        emit altitudeTextChanged();
    }

    _recalculate();
}

void PreciseGotoController::clear()
{
    const bool pasteChanged = !_pasteCoordinateText.isEmpty();
    const bool latitudeChanged = !_latitudeText.isEmpty();
    const bool longitudeChanged = !_longitudeText.isEmpty();
    const bool altitudeChanged = !_altitudeText.isEmpty();

    _pasteCoordinateText.clear();
    _latitudeText.clear();
    _longitudeText.clear();
    _altitudeText.clear();

    if (pasteChanged) {
        emit pasteCoordinateTextChanged();
    }
    if (latitudeChanged) {
        emit latitudeTextChanged();
    }
    if (longitudeChanged) {
        emit longitudeTextChanged();
    }
    if (altitudeChanged) {
        emit altitudeTextChanged();
    }

    _recalculate();
}

PreciseGotoController::ParsedCoordinate PreciseGotoController::_parseCoordinateText(const QString &text)
{
    ParsedCoordinate parsedCoordinate;

    const QString trimmedText = text.trimmed();
    if (trimmedText.isEmpty()) {
        return parsedCoordinate;
    }

    const QStringList parts = trimmedText.split(',');
    if (parts.count() != 2) {
        return parsedCoordinate;
    }

    bool latitudeOk = false;
    bool longitudeOk = false;
    const double latitude = parts.at(0).trimmed().toDouble(&latitudeOk);
    const double longitude = parts.at(1).trimmed().toDouble(&longitudeOk);

    if (!latitudeOk || !longitudeOk || latitude < -90.0 || latitude > 90.0 || longitude < -180.0 || longitude > 180.0) {
        return parsedCoordinate;
    }

    parsedCoordinate.valid = true;
    parsedCoordinate.latitude = latitude;
    parsedCoordinate.longitude = longitude;
    return parsedCoordinate;
}

double PreciseGotoController::_parseNumber(const QString &text)
{
    const QString trimmedText = text.trimmed();
    if (trimmedText.isEmpty()) {
        return qQNaN();
    }

    bool ok = false;
    const double value = trimmedText.toDouble(&ok);
    return ok ? value : qQNaN();
}

QString PreciseGotoController::_formatHorizontalDistance(double distanceMeters) const
{
    const double distance = FactMetaData::metersToAppSettingsHorizontalDistanceUnits(distanceMeters).toDouble();
    const int decimals = distance < 100.0 ? 1 : 0;
    return QStringLiteral("%1 %2")
        .arg(QString::number(distance, 'f', decimals))
        .arg(FactMetaData::appSettingsHorizontalDistanceUnitsString());
}

void PreciseGotoController::_recalculate()
{
    const ParsedCoordinate parsedPaste = _parseCoordinateText(_pasteCoordinateText);
    const double latitudeValue = _parseNumber(_latitudeText);
    const double longitudeValue = _parseNumber(_longitudeText);
    const double altitudeAppUnits = _parseNumber(_altitudeText);

    _vehicleCoordinateValid = _vehicleCoordinate.isValid();
    _homePositionValid = _homePosition.isValid() && !qIsNaN(_homePosition.altitude());
    const bool latitudeValid = !qIsNaN(latitudeValue) && latitudeValue >= -90.0 && latitudeValue <= 90.0;
    const bool longitudeValid = !qIsNaN(longitudeValue) && longitudeValue >= -180.0 && longitudeValue <= 180.0;
    _coordinateValid = latitudeValid && longitudeValid;
    _targetCoordinate = _coordinateValid ? QGeoCoordinate(latitudeValue, longitudeValue) : QGeoCoordinate();
    _altitudeValid = !qIsNaN(altitudeAppUnits) && altitudeAppUnits >= _minAltitudeAppUnits && altitudeAppUnits <= _maxAltitudeAppUnits;
    _targetAltitudeMeters = _altitudeValid ? FactMetaData::appSettingsVerticalDistanceUnitsToMeters(altitudeAppUnits).toDouble() : qQNaN();
    _currentAltitudeDisplay = currentAltitudeKnown()
        ? QStringLiteral("%1 %2")
              .arg(QString::number(FactMetaData::metersToAppSettingsVerticalDistanceUnits(_currentAltitudeMeters).toDouble(), 'f', 1))
              .arg(FactMetaData::appSettingsVerticalDistanceUnitsString())
        : tr("--");

    const PreciseGoto::GuardResult guardResult = PreciseGoto::validateVehicleRequest(_vehicleCoordinate,
                                                                                     _targetCoordinate,
                                                                                     _homePosition,
                                                                                     _maxDistanceMeters);
    _distanceMeters = guardResult.distanceMeters;
    _formattedDistance = !qIsNaN(_distanceMeters) ? _formatHorizontalDistance(_distanceMeters) : QString();

    if (!_hasActiveVehicle) {
        _validationMessage = tr("No active vehicle.");
    } else if (!_actionAvailable) {
        _validationMessage = tr("Coordinate go-to is only available for a flying ArduPilot copter.");
    } else if (!_vehicleCoordinateValid) {
        _validationMessage = tr("Vehicle position is not known yet.");
    } else if (!currentAltitudeKnown()) {
        _validationMessage = tr("Current vehicle altitude is not known yet.");
    } else if (!_homePositionValid) {
        _validationMessage = tr("Home position altitude is required for relative-altitude go-to.");
    } else if (!_pasteCoordinateText.trimmed().isEmpty() && !parsedPaste.valid) {
        _validationMessage = tr("Paste coordinates as decimal latitude,longitude.");
    } else if (!_coordinateValid) {
        _validationMessage = tr("Enter a valid latitude and longitude.");
    } else if (!_altitudeValid) {
        _validationMessage = tr("Target altitude must be between %1 and %2 %3.")
            .arg(QString::number(_minAltitudeAppUnits, 'f', 1))
            .arg(QString::number(_maxAltitudeAppUnits, 'f', 1))
            .arg(FactMetaData::appSettingsVerticalDistanceUnitsString());
    } else if (guardResult.failure == PreciseGoto::GuardFailure::TargetTooFar) {
        _validationMessage = tr("Target is too far. Limit is %1.").arg(_formatHorizontalDistance(_maxDistanceMeters));
    } else {
        _validationMessage.clear();
    }

    _commandReady = _validationMessage.isEmpty();
    emit stateChanged();
}

void PreciseGotoController::_setCoordinateText(const QString &latitudeText, const QString &longitudeText)
{
    const bool latitudeChanged = _latitudeText != latitudeText;
    const bool longitudeChanged = _longitudeText != longitudeText;

    _latitudeText = latitudeText;
    _longitudeText = longitudeText;

    if (latitudeChanged) {
        emit latitudeTextChanged();
    }
    if (longitudeChanged) {
        emit longitudeTextChanged();
    }
}
