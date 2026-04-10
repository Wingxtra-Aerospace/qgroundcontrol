(function (root, factory) {
    if (typeof module === "object" && typeof module.exports === "object") {
        module.exports = factory();
        return;
    }

    root.__qgcAltitudeResolver = factory();
})(typeof globalThis !== "undefined" ? globalThis : this, function () {
    const AltitudeSources = Object.freeze({
        unknown: "unknown",
        reportedAgl: "reported_agl",
        relative: "relative",
        amslHome: "amsl_home",
        fallbackZero: "fallback_zero"
    });

    function toFiniteNumber(value) {
        const numericValue = Number(value);
        return Number.isFinite(numericValue) ? numericValue : Number.NaN;
    }

    function resolveAltitudeMetrics(input) {
        const sourceInput = input || {};
        const altitudeAmsl = toFiniteNumber(sourceInput.altitudeAmsl);
        const altitudeRelative = toFiniteNumber(sourceInput.altitudeRelative);
        const altitudeAboveTerrain = toFiniteNumber(sourceInput.altitudeAboveTerrain);
        const homeAltitudeAmsl = toFiniteNumber(sourceInput.homeAltitudeAmsl);
        const elevationEnabled = sourceInput.elevationEnabled !== false;

        const hasAmsl = Number.isFinite(altitudeAmsl);
        const hasRelative = Number.isFinite(altitudeRelative);
        const hasReportedAgl = Number.isFinite(altitudeAboveTerrain);
        const hasHome = Number.isFinite(homeAltitudeAmsl);

        const amslFromRelative = (hasRelative && hasHome)
            ? (homeAltitudeAmsl + altitudeRelative)
            : Number.NaN;
        const resolvedAmsl = hasAmsl
            ? altitudeAmsl
            : amslFromRelative;
        const resolvedRelative = hasRelative
            ? altitudeRelative
            : (Number.isFinite(resolvedAmsl) && hasHome
                ? (resolvedAmsl - homeAltitudeAmsl)
                : Number.NaN);

        if (elevationEnabled !== true) {
            const flatRelativeMeters = Number.isFinite(resolvedRelative)
                ? resolvedRelative
                : (hasReportedAgl ? altitudeAboveTerrain : 0.0);
            const flatAmslMeters = Number.isFinite(resolvedAmsl)
                ? resolvedAmsl
                : (hasHome && Number.isFinite(flatRelativeMeters)
                    ? (homeAltitudeAmsl + flatRelativeMeters)
                    : Number.NaN);

            return {
                aglMeters: Math.max(0.0, flatRelativeMeters),
                amslMeters: Number.isFinite(flatAmslMeters) ? flatAmslMeters : Number.NaN,
                relativeMeters: Number.isFinite(flatRelativeMeters) ? flatRelativeMeters : Number.NaN,
                homeAmslMeters: hasHome ? homeAltitudeAmsl : Number.NaN,
                terrainAmslMeters: hasHome ? homeAltitudeAmsl : Number.NaN,
                terrainHomeDeltaMeters: 0.0,
                source: "flat_relative_home"
            };
        }

        let aglMeters = Number.NaN;
        let source = AltitudeSources.unknown;

        if (hasReportedAgl) {
            aglMeters = altitudeAboveTerrain;
            source = AltitudeSources.reportedAgl;
        } else {
            if (hasRelative) {
                aglMeters = altitudeRelative;
                source = AltitudeSources.relative;
            } else if (hasAmsl && hasHome) {
                aglMeters = altitudeAmsl - homeAltitudeAmsl;
                source = AltitudeSources.amslHome;
            } else {
                aglMeters = 0.0;
                source = AltitudeSources.fallbackZero;
            }
        }

        aglMeters = Math.max(0.0, aglMeters);

        const terrainAmslMeters = Number.isFinite(resolvedAmsl) && Number.isFinite(aglMeters)
            ? (resolvedAmsl - aglMeters)
            : (hasHome && Number.isFinite(resolvedRelative) && Number.isFinite(aglMeters)
                ? ((homeAltitudeAmsl + resolvedRelative) - aglMeters)
                : Number.NaN);
        const terrainHomeDeltaMeters = Number.isFinite(terrainAmslMeters) && hasHome
            ? (terrainAmslMeters - homeAltitudeAmsl)
            : Number.NaN;

        return {
            aglMeters: aglMeters,
            amslMeters: Number.isFinite(resolvedAmsl) ? resolvedAmsl : Number.NaN,
            relativeMeters: Number.isFinite(resolvedRelative) ? resolvedRelative : Number.NaN,
            homeAmslMeters: hasHome ? homeAltitudeAmsl : Number.NaN,
            terrainAmslMeters: terrainAmslMeters,
            terrainHomeDeltaMeters: terrainHomeDeltaMeters,
            source: source
        };
    }

    return {
        AltitudeSources: AltitudeSources,
        toFiniteNumber: toFiniteNumber,
        resolveAltitudeMetrics: resolveAltitudeMetrics
    };
});
