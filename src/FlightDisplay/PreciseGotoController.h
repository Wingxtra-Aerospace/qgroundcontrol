#pragma once

#include <limits>

#include <QtCore/QObject>
#include <QtPositioning/QGeoCoordinate>

class PreciseGotoController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool hasActiveVehicle READ hasActiveVehicle WRITE setHasActiveVehicle NOTIFY contextChanged)
    Q_PROPERTY(bool actionAvailable READ actionAvailable WRITE setActionAvailable NOTIFY contextChanged)
    Q_PROPERTY(QGeoCoordinate vehicleCoordinate READ vehicleCoordinate WRITE setVehicleCoordinate NOTIFY contextChanged)
    Q_PROPERTY(QGeoCoordinate homePosition READ homePosition WRITE setHomePosition NOTIFY contextChanged)
    Q_PROPERTY(double currentAltitudeMeters READ currentAltitudeMeters WRITE setCurrentAltitudeMeters NOTIFY contextChanged)
    Q_PROPERTY(double minAltitudeAppUnits READ minAltitudeAppUnits WRITE setMinAltitudeAppUnits NOTIFY contextChanged)
    Q_PROPERTY(double maxAltitudeAppUnits READ maxAltitudeAppUnits WRITE setMaxAltitudeAppUnits NOTIFY contextChanged)
    Q_PROPERTY(double maxDistanceMeters READ maxDistanceMeters WRITE setMaxDistanceMeters NOTIFY contextChanged)

    Q_PROPERTY(QString pasteCoordinateText READ pasteCoordinateText WRITE setPasteCoordinateText NOTIFY pasteCoordinateTextChanged)
    Q_PROPERTY(QString latitudeText READ latitudeText WRITE setLatitudeText NOTIFY latitudeTextChanged)
    Q_PROPERTY(QString longitudeText READ longitudeText WRITE setLongitudeText NOTIFY longitudeTextChanged)
    Q_PROPERTY(QString altitudeText READ altitudeText WRITE setAltitudeText NOTIFY altitudeTextChanged)

    Q_PROPERTY(bool vehicleCoordinateValid READ vehicleCoordinateValid NOTIFY stateChanged)
    Q_PROPERTY(bool homePositionValid READ homePositionValid NOTIFY stateChanged)
    Q_PROPERTY(bool currentAltitudeKnown READ currentAltitudeKnown NOTIFY stateChanged)
    Q_PROPERTY(bool coordinateValid READ coordinateValid NOTIFY stateChanged)
    Q_PROPERTY(bool altitudeValid READ altitudeValid NOTIFY stateChanged)
    Q_PROPERTY(QGeoCoordinate targetCoordinate READ targetCoordinate NOTIFY stateChanged)
    Q_PROPERTY(double targetAltitudeMeters READ targetAltitudeMeters NOTIFY stateChanged)
    Q_PROPERTY(double distanceMeters READ distanceMeters NOTIFY stateChanged)
    Q_PROPERTY(QString formattedDistance READ formattedDistance NOTIFY stateChanged)
    Q_PROPERTY(QString currentAltitudeDisplay READ currentAltitudeDisplay NOTIFY stateChanged)
    Q_PROPERTY(bool commandReady READ commandReady NOTIFY stateChanged)
    Q_PROPERTY(QString validationMessage READ validationMessage NOTIFY stateChanged)

public:
    explicit PreciseGotoController(QObject *parent = nullptr);

    bool hasActiveVehicle() const;
    void setHasActiveVehicle(bool hasActiveVehicle);

    bool actionAvailable() const;
    void setActionAvailable(bool actionAvailable);

    QGeoCoordinate vehicleCoordinate() const;
    void setVehicleCoordinate(const QGeoCoordinate &vehicleCoordinate);

    QGeoCoordinate homePosition() const;
    void setHomePosition(const QGeoCoordinate &homePosition);

    double currentAltitudeMeters() const;
    void setCurrentAltitudeMeters(double currentAltitudeMeters);

    double minAltitudeAppUnits() const;
    void setMinAltitudeAppUnits(double minAltitudeAppUnits);

    double maxAltitudeAppUnits() const;
    void setMaxAltitudeAppUnits(double maxAltitudeAppUnits);

    double maxDistanceMeters() const;
    void setMaxDistanceMeters(double maxDistanceMeters);

    QString pasteCoordinateText() const;
    void setPasteCoordinateText(const QString &pasteCoordinateText);

    QString latitudeText() const;
    void setLatitudeText(const QString &latitudeText);

    QString longitudeText() const;
    void setLongitudeText(const QString &longitudeText);

    QString altitudeText() const;
    void setAltitudeText(const QString &altitudeText);

    bool vehicleCoordinateValid() const;
    bool homePositionValid() const;
    bool currentAltitudeKnown() const;
    bool coordinateValid() const;
    bool altitudeValid() const;
    QGeoCoordinate targetCoordinate() const;
    double targetAltitudeMeters() const;
    double distanceMeters() const;
    QString formattedDistance() const;
    QString currentAltitudeDisplay() const;
    bool commandReady() const;
    QString validationMessage() const;

    Q_INVOKABLE void reset(const QGeoCoordinate &initialCoordinate, double defaultAltitudeMeters);
    Q_INVOKABLE void clear();

signals:
    void contextChanged();
    void pasteCoordinateTextChanged();
    void latitudeTextChanged();
    void longitudeTextChanged();
    void altitudeTextChanged();
    void stateChanged();

private:
    struct ParsedCoordinate
    {
        bool valid = false;
        double latitude = 0.0;
        double longitude = 0.0;
    };

    [[nodiscard]] static ParsedCoordinate _parseCoordinateText(const QString &text);
    [[nodiscard]] static double _parseNumber(const QString &text);
    [[nodiscard]] QString _formatHorizontalDistance(double distanceMeters) const;
    void _recalculate();
    void _setCoordinateText(const QString &latitudeText, const QString &longitudeText);

    bool _hasActiveVehicle = false;
    bool _actionAvailable = false;
    QGeoCoordinate _vehicleCoordinate;
    QGeoCoordinate _homePosition;
    double _currentAltitudeMeters = std::numeric_limits<double>::quiet_NaN();
    double _minAltitudeAppUnits = 0.0;
    double _maxAltitudeAppUnits = 0.0;
    double _maxDistanceMeters = 0.0;

    QString _pasteCoordinateText;
    QString _latitudeText;
    QString _longitudeText;
    QString _altitudeText;

    bool _vehicleCoordinateValid = false;
    bool _homePositionValid = false;
    bool _coordinateValid = false;
    bool _altitudeValid = false;
    QGeoCoordinate _targetCoordinate;
    double _targetAltitudeMeters = std::numeric_limits<double>::quiet_NaN();
    double _distanceMeters = std::numeric_limits<double>::quiet_NaN();
    QString _formattedDistance;
    QString _currentAltitudeDisplay;
    bool _commandReady = false;
    QString _validationMessage;
};
