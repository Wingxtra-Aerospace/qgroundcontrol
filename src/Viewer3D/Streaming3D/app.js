(function () {
    const statusElement = document.getElementById("status");
    const homeButton = document.getElementById("home-button");

    function safeStringify(value) {
        const seen = new WeakSet();
        return JSON.stringify(value, function (key, nestedValue) {
            if (nestedValue instanceof Error) {
                return {
                    name: nestedValue.name,
                    message: nestedValue.message,
                    stack: nestedValue.stack
                };
            }
            if (nestedValue && typeof nestedValue === "object") {
                if (seen.has(nestedValue)) {
                    return "[Circular]";
                }
                seen.add(nestedValue);
            }
            return nestedValue;
        });
    }

    function formatConsoleArg(arg) {
        if (arg instanceof Error) {
            return arg.stack || arg.message || String(arg);
        }
        if (arg && typeof arg === "object") {
            try {
                const serialized = safeStringify(arg);
                if (serialized && serialized !== "{}") {
                    return serialized;
                }
            } catch (jsonError) {
                // Fall through.
            }
            return Object.prototype.toString.call(arg);
        }
        return String(arg);
    }

    let map = null;
    let mapLoaded = false;
    let mapInitializing = false;
    let streamingConfig = {
        token: "",
        qualityMode: 1,
        baseStyleMode: 0,
        vehicleIconScale: 1.0,
        trailThicknessScale: 1.0,
        missionColorIntensity: 1.0
    };
    let activeStatusType = "";
    let pendingMapViewState = null;
    let pendingVehicleState = null;
    let pendingMissionData = null;
    let pendingCenterOnVehicleRequest = null;
    let followVehicleEnabled = false;
    let autoPanEnabled = false;
    let followVehicleId = "";
    let followTrackingSuppressUntilMs = 0;
    let autoPanTrackingSuppressUntilMs = 0;
    let interactionTrackingSuppressUntilMs = 0;
    let declutterEnabled = false;
    let vehicleTelemetryOverlayEnabled = false;
    let buildingsEnabled = true;
    let elevationEnabled = true;
    let defaultMapViewState = {
        latitude: 0.0,
        longitude: 0.0,
        zoom: 3.0
    };
    let hasUserInteractedSinceExternalSync = false;
    let isApplyingExternalMapView = false;
    let hasReceivedExternalConfig = false;
    let hasReceivedExternalMapView = false;
    let vehicleMarkers = new Map();
    let vehicleNumberMarkers = new Map();
    let vehicleTelemetryMarkers = new Map();
    let mission3DLayer = null;
    let missionLayerNeedsUpload = false;
    let missionLayerState = null;
    let missionDebugMarkers = [];
    let missionDebugMarkerStates = [];
    let missionDirectionMarkers = [];
    let vehicleTrailHistories = new Map();
    let latestVehicleTelemetryStates = new Map();
    let vehicleStableRenderStates = new Map();
    let vehicleMarkerAltitudeCache = new Map();
    let mapDeclutterLayerVisibilityCache = new Map();
    let lastTrailGeometryRefreshMs = 0;
    let lastFrameTimestampMs = 0;
    let smoothedFrameIntervalMs = 1000 / 42.0;
    let lastMissionLabelLayoutMs = 0;
    let repaintScheduled = false;
    let lastFollowCameraUpdateMs = 0;
    let lastAutoPanCameraUpdateMs = 0;
    let buildingLayersVisible = null;
    let lastVehicleDomOverlayUpdateMs = 0;
    let customWheelZoomHandlerInstalled = false;
    let customWheelZoomHandlerTeardown = null;
    let pendingWheelZoomTarget = Number.NaN;
    let wheelZoomFrameScheduled = false;
    let customRotateHandlerInstalled = false;
    let customRotateHandlerTeardown = null;
    let rightDragRotateActive = false;
    let rightDragRotateLastClientX = Number.NaN;
    let rightDragRotateLastClientY = Number.NaN;
    let pendingBearingDeltaDegrees = 0.0;
    let pendingPitchDeltaDegrees = 0.0;
    let rotateFrameScheduled = false;
    let appliedBaseStyleUrl = "";
    let appliedTerrainProfileKey = "";
    let appliedMapFadeDurationMs = 120;
    let appliedCrossSourceCollisions = true;
    let pendingVehicleSymbolImages = new Set();

    const MIN_MAP_ZOOM = 2.0;
    const MAX_MAP_ZOOM = 20.0;
    const DEFAULT_PITCH_DEGREES = 65.0;
    const DEFAULT_BEARING_DEGREES = 0.0;
    const HYBRID_STYLE_URL = "mapbox://styles/mapbox/standard-satellite?optimize=true";
    const SATELLITE_STYLE_URL = "mapbox://styles/mapbox/satellite-v9?optimize=true";
    const DARK_STYLE_URL = "mapbox://styles/mapbox/dark-v11?optimize=true";
    const OUTDOORS_STYLE_URL = "mapbox://styles/mapbox/outdoors-v12?optimize=true";
    const WHEEL_ZOOM_RATE = 1 / 2350;
    const TRACKPAD_ZOOM_RATE = 1 / 440;
    const CUSTOM_WHEEL_ZOOM_RATE = 1 / 900;
    const CUSTOM_TRACKPAD_ZOOM_RATE = 1 / 520;
    const CUSTOM_WHEEL_ZOOM_STEP_MAX = 0.45;
    const CUSTOM_WHEEL_ZOOM_FRAME_STEP_MAX = 0.14;
    const CUSTOM_ROTATE_DEGREES_PER_PIXEL = 0.20;
    const CUSTOM_PITCH_DEGREES_PER_PIXEL = 0.10;
    const CUSTOM_ROTATE_FRAME_STEP_MAX_DEGREES = 4.2;
    const CUSTOM_PITCH_FRAME_STEP_MAX_DEGREES = 2.4;
    const CUSTOM_ROTATE_MIN_PITCH = 6.0;
    const CUSTOM_ROTATE_MAX_PITCH = 84.0;
    // Delay before follow mode re-centers after the last manual camera interaction.
    // Keep this short so manual override feels responsive without a long dead period.
    const FOLLOW_USER_PAN_HOLDOFF_MS = 2000;
    // Delay before auto-pan re-engages after manual interaction.
    const AUTO_PAN_USER_HOLDOFF_MS = 1200;
    // Vehicle should remain inside this inset in auto-pan mode.
    const AUTO_PAN_VIEWPORT_MARGIN_PX = 48;
    const AUTO_PAN_CENTER_DEADBAND_X_RATIO = 0.14;
    const AUTO_PAN_CENTER_DEADBAND_Y_RATIO = 0.12;
    const FOLLOW_CAMERA_UPDATE_INTERVAL_MS = 220;
    const AUTO_PAN_CAMERA_UPDATE_INTERVAL_MS = 280;
    const FOLLOW_VIEWPORT_MARGIN_PX = 20;
    // Ignore move/moveend events caused by programmatic recenter operations.
    const PROGRAMMATIC_MOVE_EVENT_SUPPRESS_MS = 180;
    const PROGRAMMATIC_EASE_MOVE_EVENT_SUPPRESS_MS = 620;
    const PAN_MAX_SPEED = 500;
    const PAN_DECELERATION = 14200;
    const ROTATE_MAX_SPEED = 82;
    const ROTATE_DECELERATION = 13600;
    const EXPLICIT_ZOOM_EASE_DURATION_MS = 260;
    // Keep terrain scale physically correct so mission altitude geometry remains true-to-meters.
    const TERRAIN_EXAGGERATION = 1.0;
    const ENABLE_ATMOSPHERIC_FOG = false;
    // Keep buildings translucent but easier to read against satellite imagery.
    const BUILDING_LAYER_OPACITY = 0.72;
    const BUILDING_LAYER_COLOR = "#8fa5bd";
    const BUILDING_VECTOR_SOURCE_ID = "qgc-buildings-source";
    const BUILDING_VECTOR_SOURCE_URL = "mapbox://mapbox.mapbox-streets-v8";
    const BUILDING_BASE_OUTLINE_LAYER_ID = "qgc-3d-building-base-outline";
    const BUILDING_BASE_OUTLINE_COLOR = "#FFFFFF";
    const BUILDING_BASE_OUTLINE_OPACITY = 0.90;
    const BUILDING_GROWTH_START_ZOOM = 14.6;
    const BUILDING_GROWTH_END_ZOOM = 16.0;
    const BUILDING_GROWTH_CURVE = 1.6;
    const QUALITY_MODE_PERFORMANCE = 0;
    const QUALITY_MODE_BALANCED = 1;
    const QUALITY_MODE_QUALITY = 2;
    const BASE_STYLE_MODE_AUTOMATIC = 0;
    const BASE_STYLE_MODE_DARK = 1;
    const BASE_STYLE_MODE_SATELLITE = 2;
    const BASE_STYLE_MODE_HYBRID = 3;
    const BASE_STYLE_MODE_OUTDOORS = 4;
    const TERRAIN_SOURCE_ID = "mapbox-dem";
    const MISSING_TOKEN_MESSAGE = "Mapbox token is required for streamed 3D mode.";
    const DEFAULT_VEHICLE_ICON_SOURCE = "/qmlimages/vehicleArrowOpaque.svg";
    const DEFAULT_VEHICLE_ICON_COLOR = "#FFFFFF";
    const VEHICLE_MARKER_SIZE_PX = 56;
    const VEHICLE_MARKER_SIZE_MIN_PX = 42;
    const VEHICLE_MARKER_SIZE_MAX_PX = 92;
    const VEHICLE_NUMBER_VERTICAL_OFFSET_PX = 28;
    const VEHICLE_TELEMETRY_VERTICAL_OFFSET_PX = 52;
    const VEHICLE_ALTITUDE_MISMATCH_TOLERANCE_METERS = 20.0;
    const MISSION_3D_LAYER_ID = "qgc-mission-3d";
    const MISSION_LABEL_SOURCE_ID = "qgc-mission-labels";
    const MISSION_LABEL_LAYER_ID = "qgc-mission-labels-layer";
    const MISSION_DIRECTION_SOURCE_ID = "qgc-mission-direction";
    const MISSION_DIRECTION_LAYER_ID = "qgc-mission-direction-layer";
    const VEHICLE_SYMBOL_SOURCE_ID = "qgc-vehicle-symbols";
    const VEHICLE_SYMBOL_LAYER_ID = "qgc-vehicle-symbols-layer";
    const VEHICLE_NUMBER_SOURCE_ID = "qgc-vehicle-numbers";
    const VEHICLE_NUMBER_LAYER_ID = "qgc-vehicle-numbers-layer";
    const VEHICLE_TELEMETRY_SOURCE_ID = "qgc-vehicle-telemetry";
    const VEHICLE_TELEMETRY_LAYER_ID = "qgc-vehicle-telemetry-layer";
    // Route and marker palette tuned for higher legibility and cleaner depth cues.
    const MISSION_ROUTE_COLOR = [0.9569, 0.6784, 0.2431, 0.97];
    const MISSION_ALTITUDE_COLOR = [0.9373, 0.9608, 1.0, 0.95];
    const MISSION_ALTITUDE_FALLBACK_COLOR = [0.6902, 0.7686, 0.8980, 0.58];
    const MISSION_WAYPOINT_HALO_COLOR = [0.0431, 0.0784, 0.1294, 0.82];
    const MISSION_WAYPOINT_CORE_COLOR = [0.9804, 0.9961, 1.0, 0.98];
    const MISSION_TUBE_RADIAL_SEGMENTS = 12;
    const MISSION_POINT_SIZE_PX = 11.8;
    const MISSION_POINT_HALO_SIZE_PX = 16.6;
    const MISSION_POINT_SIZE_MIN_PX = 8.2;
    const MISSION_POINT_SIZE_MAX_PX = 18.4;
    const MISSION_POINT_HALO_SCALE = 1.42;
    // Keep cylindrical mission lines at fixed world size (not zoom-dependent).
    const MISSION_LINE_DIAMETER_METERS = 1.224;
    const MISSION_LABEL_OFFSET_X_PX = 10;
    const MISSION_DIRECTION_ARROW_COLOR = "#ffffff";
    const ENABLE_MISSION_WAYPOINT_LABELS = true;
    const ENABLE_MISSION_WAYPOINT_LABEL_LOD = false;
    const MISSION_DIRECTION_ARROW_FRACTION = 0.75;
    const MISSION_ARROW_ROUTE_MATCH_TOLERANCE_METERS = 120.0;
    const MISSION_DIRECTION_CONE_LENGTH_METERS = 7.28;
    const MISSION_DIRECTION_CONE_RADIUS_METERS = 2.21;
    const MISSION_DIRECTION_CONE_RADIAL_SEGMENTS = 12;
    const MISSION_RTL_DASH_LENGTH_METERS = 6.0;
    const MISSION_RTL_DASH_GAP_METERS = 4.0;
    const FIXED_WING_LANDING_HELIX_SEGMENTS_PER_TURN = 40;
    const FIXED_WING_LANDING_HELIX_MIN_SEGMENTS = 24;
    const VEHICLE_TRAIL_LINE_DIAMETER_METERS = 1.35;
    const VEHICLE_TRAIL_LINE_DIAMETER_MIN_METERS = 0.8;
    const VEHICLE_TRAIL_LINE_DIAMETER_MAX_METERS = 3.2;
    const MISSION_LINE_DIAMETER_MIN_METERS = 0.82;
    const MISSION_LINE_DIAMETER_MAX_METERS = 2.8;
    const VEHICLE_TRAIL_MAX_AGE_MS = 85000;
    const VEHICLE_TRAIL_MAX_POINTS = 300;
    const VEHICLE_TRAIL_MIN_HORIZONTAL_STEP_METERS = 0.7;
    const VEHICLE_TRAIL_MIN_VERTICAL_STEP_METERS = 0.45;
    const VEHICLE_TRAIL_GEOMETRY_REFRESH_INTERVAL_MS = 160;
    const VEHICLE_TRAIL_GEOMETRY_REFRESH_INTERVAL_MIN_MS = 100;
    const VEHICLE_TRAIL_GEOMETRY_REFRESH_INTERVAL_MAX_MS = 420;
    const FIXED_WING_TAKEOFF_TRAIL_DISTANCE_WINDOW_METERS = 240.0;
    const FIXED_WING_TAKEOFF_TRAIL_ALTITUDE_WINDOW_METERS = 55.0;
    const FIXED_WING_TAKEOFF_TRAIL_MIN_HORIZONTAL_STEP_METERS = 6.0;
    const FIXED_WING_TAKEOFF_TRAIL_MIN_VERTICAL_STEP_METERS = 1.2;
    const DISARMED_POSITION_DEADBAND_METERS = 7.0;
    const DISARMED_ALTITUDE_DEADBAND_METERS = 2.0;
    const VEHICLE_INTERPOLATION_SNAP_DISTANCE_METERS = 120.0;
    const VEHICLE_INTERPOLATION_MIN_ALPHA = 0.2;
    const VEHICLE_INTERPOLATION_MAX_WINDOW_MS = 240;
    const VEHICLE_INTERPOLATION_MIN_WINDOW_MS = 90;
    const FRAME_INTERVAL_SMOOTHING_FACTOR = 0.12;
    const MISSION_LABEL_LAYOUT_INTERVAL_MS = 130;
    const MISSION_LABEL_OVERLAP_PADDING_PX = 6;
    const VEHICLE_TRAIL_COLOR_PALETTE = [
        [0.976, 0.392, 0.259, 0.95], // warm red-orange
        [0.235, 0.757, 0.996, 0.95], // sky blue
        [0.392, 0.875, 0.447, 0.95], // green
        [0.988, 0.780, 0.278, 0.95], // amber
        [0.761, 0.510, 0.980, 0.95], // violet
        [0.149, 0.878, 0.788, 0.95], // aqua
        [0.984, 0.525, 0.765, 0.95], // pink
        [0.612, 0.875, 0.251, 0.95]  // lime
    ];
    const VEHICLE_ICON_COLOR_PALETTE = [
        "#F96442", // warm red-orange
        "#3CC1FE", // sky blue
        "#64DF72", // green
        "#FCC747", // amber
        "#C282FA", // violet
        "#26E0C9", // aqua
        "#FB86C3", // pink
        "#9CDF40"  // lime
    ];
    const VEHICLE_ICON_EDGE_COLOR_PALETTE = [
        "#A23D25", // warm red-orange edge
        "#1E7AA8", // sky blue edge
        "#2F8A49", // green edge
        "#A6852A", // amber edge
        "#7C48AE", // violet edge
        "#198F80", // aqua edge
        "#A44D7A", // pink edge
        "#6B922A"  // lime edge
    ];
    const EARTH_CIRCUMFERENCE_METERS = 40075016.686;
    const GROUND_ATTACH_EPSILON_METERS = 0.12;

    function isNoisyWebGLWarning(message) {
        if (!message) {
            return false;
        }

        return message.indexOf("PERFORMANCE WARNING: Attribute 0 is disabled") !== -1 ||
            message.indexOf("WebGL: too many errors, no more errors will be reported") !== -1;
    }

    const originalConsoleError = console.error.bind(console);
    const originalConsoleWarn = console.warn.bind(console);
    console.error = function (...args) {
        originalConsoleError(args.map(formatConsoleArg).join(" | "));
    };
    console.warn = function (...args) {
        const line = args.map(formatConsoleArg).join(" | ");
        if (isNoisyWebGLWarning(line)) {
            return;
        }
        originalConsoleWarn(line);
    };

    function clampValue(value, minValue, maxValue) {
        return Math.max(minValue, Math.min(maxValue, value));
    }

    function monotonicNowMs() {
        if (typeof performance !== "undefined" && performance && typeof performance.now === "function") {
            return performance.now();
        }
        return Date.now();
    }

    function requestSceneRepaint() {
        if (!map || !mapLoaded || typeof map.triggerRepaint !== "function") {
            return false;
        }
        if (repaintScheduled) {
            return false;
        }

        repaintScheduled = true;
        const flushRepaint = function () {
            repaintScheduled = false;
            if (map && mapLoaded && typeof map.triggerRepaint === "function") {
                map.triggerRepaint();
            }
        };

        if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
            window.requestAnimationFrame(flushRepaint);
        } else {
            setTimeout(flushRepaint, 0);
        }
        return true;
    }

    function updateFrameTimingSample(sampleTimestampMs) {
        const sampleMs = Number(sampleTimestampMs);
        if (!Number.isFinite(sampleMs)) {
            return;
        }

        if (Number.isFinite(lastFrameTimestampMs) && lastFrameTimestampMs > 0) {
            const deltaMs = sampleMs - lastFrameTimestampMs;
            if (Number.isFinite(deltaMs) && deltaMs > 1.0 && deltaMs < 2500.0) {
                smoothedFrameIntervalMs =
                    (smoothedFrameIntervalMs * (1.0 - FRAME_INTERVAL_SMOOTHING_FACTOR)) +
                    (deltaMs * FRAME_INTERVAL_SMOOTHING_FACTOR);
            }
        }
        lastFrameTimestampMs = sampleMs;
    }

    function estimatedRenderFps() {
        const intervalMs = Number(smoothedFrameIntervalMs);
        if (!Number.isFinite(intervalMs) || intervalMs <= 0) {
            return 60.0;
        }
        return clampValue(1000.0 / intervalMs, 1.0, 120.0);
    }

    function currentMapZoomLevel() {
        if (!map || !mapLoaded || typeof map.getZoom !== "function") {
            return defaultMapViewState.zoom;
        }
        const zoom = Number(map.getZoom());
        return Number.isFinite(zoom) ? clampZoomLevel(zoom) : defaultMapViewState.zoom;
    }

    function normalizeWheelZoomDelta(event) {
        const deltaY = event ? Number(event.deltaY) : Number.NaN;
        if (!Number.isFinite(deltaY) || deltaY === 0) {
            return 0.0;
        }

        const deltaMode = event && Number.isFinite(Number(event.deltaMode))
            ? Number(event.deltaMode)
            : 0;
        const pixelDeltaY =
            deltaMode === 1
                ? deltaY * 16.0
                : (deltaMode === 2 ? deltaY * 120.0 : deltaY);
        const isTrackpadGesture =
            deltaMode === 0 && Math.abs(pixelDeltaY) < 80.0;
        const zoomRate = isTrackpadGesture
            ? CUSTOM_TRACKPAD_ZOOM_RATE
            : CUSTOM_WHEEL_ZOOM_RATE;
        const rawZoomDelta = -pixelDeltaY * zoomRate;
        return clampValue(rawZoomDelta, -CUSTOM_WHEEL_ZOOM_STEP_MAX, CUSTOM_WHEEL_ZOOM_STEP_MAX);
    }

    function flushPendingWheelZoomTarget() {
        wheelZoomFrameScheduled = false;

        if (!map || !mapLoaded || !Number.isFinite(pendingWheelZoomTarget)) {
            pendingWheelZoomTarget = Number.NaN;
            return;
        }

        const center = map.getCenter();
        if (!center || !Number.isFinite(Number(center.lat)) || !Number.isFinite(Number(center.lng))) {
            pendingWheelZoomTarget = Number.NaN;
            return;
        }

        const targetZoom = clampZoomLevel(pendingWheelZoomTarget);
        const currentZoom = currentMapZoomLevel();
        const zoomError = Number.isFinite(currentZoom) ? (targetZoom - currentZoom) : 0.0;
        const nextZoom = Number.isFinite(currentZoom)
            ? clampZoomLevel(currentZoom + clampValue(zoomError, -CUSTOM_WHEEL_ZOOM_FRAME_STEP_MAX, CUSTOM_WHEEL_ZOOM_FRAME_STEP_MAX))
            : targetZoom;
        if (Math.abs(targetZoom - nextZoom) <= 0.002) {
            pendingWheelZoomTarget = Number.NaN;
        } else {
            pendingWheelZoomTarget = targetZoom;
        }
        const nextMaxPitch = currentMaxPitch(nextZoom);
        const pitch = clampValue(
            Number.isFinite(map.getPitch()) ? map.getPitch() : DEFAULT_PITCH_DEGREES,
            CUSTOM_ROTATE_MIN_PITCH,
            Math.min(CUSTOM_ROTATE_MAX_PITCH, nextMaxPitch)
        );
        const bearing = Number.isFinite(map.getBearing()) ? map.getBearing() : DEFAULT_BEARING_DEGREES;

        suppressInteractionTrackingTemporarily(PROGRAMMATIC_MOVE_EVENT_SUPPRESS_MS);
        isApplyingExternalMapView = true;
        try {
            if (typeof map.stop === "function") {
                map.stop();
            }
            syncMapPitchBudgetForZoom(nextZoom);
            if (typeof map.jumpTo === "function") {
                map.jumpTo({
                    center: [Number(center.lng), Number(center.lat)],
                    zoom: nextZoom,
                    pitch: pitch,
                    bearing: bearing
                });
            } else if (typeof map.easeTo === "function") {
                map.easeTo({
                    center: [Number(center.lng), Number(center.lat)],
                    zoom: nextZoom,
                    pitch: pitch,
                    bearing: bearing,
                    duration: 0,
                    essential: true
                });
            }
        } finally {
            isApplyingExternalMapView = false;
        }

        requestSceneRepaint();
        if (Number.isFinite(pendingWheelZoomTarget)) {
            schedulePendingWheelZoomUpdate();
        }
    }

    function schedulePendingWheelZoomUpdate() {
        if (wheelZoomFrameScheduled) {
            return;
        }

        wheelZoomFrameScheduled = true;
        if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
            window.requestAnimationFrame(flushPendingWheelZoomTarget);
        } else {
            setTimeout(flushPendingWheelZoomTarget, 0);
        }
    }

    function installCustomWheelZoomHandler() {
        if (!map || customWheelZoomHandlerInstalled === true) {
            return;
        }

        const canvasContainer = (typeof map.getCanvasContainer === "function")
            ? map.getCanvasContainer()
            : null;
        if (!canvasContainer || typeof canvasContainer.addEventListener !== "function") {
            return;
        }

        const onWheel = function (event) {
            if (!map || !mapLoaded) {
                return;
            }

            const zoomDelta = normalizeWheelZoomDelta(event);
            if (!Number.isFinite(zoomDelta) || Math.abs(zoomDelta) < 1e-4) {
                return;
            }

            event.preventDefault();
            markUserInteraction(true);
            const baseZoom = Number.isFinite(pendingWheelZoomTarget)
                ? pendingWheelZoomTarget
                : currentMapZoomLevel();
            pendingWheelZoomTarget = clampZoomLevel(baseZoom + zoomDelta);
            schedulePendingWheelZoomUpdate();
        };

        canvasContainer.addEventListener("wheel", onWheel, { passive: false });

        customWheelZoomHandlerTeardown = function () {
            try {
                canvasContainer.removeEventListener("wheel", onWheel, { passive: false });
            } catch (_error) {
                // Ignore teardown failures.
            }
            customWheelZoomHandlerInstalled = false;
            customWheelZoomHandlerTeardown = null;
            pendingWheelZoomTarget = Number.NaN;
            wheelZoomFrameScheduled = false;
        };
        customWheelZoomHandlerInstalled = true;
    }

    function flushPendingRotateDelta() {
        rotateFrameScheduled = false;

        if (!map || !mapLoaded) {
            pendingBearingDeltaDegrees = 0.0;
            pendingPitchDeltaDegrees = 0.0;
            return;
        }

        const bearingDelta = pendingBearingDeltaDegrees;
        const pitchDelta = pendingPitchDeltaDegrees;

        if ((!Number.isFinite(bearingDelta) || Math.abs(bearingDelta) < 0.01) &&
                (!Number.isFinite(pitchDelta) || Math.abs(pitchDelta) < 0.01)) {
            pendingBearingDeltaDegrees = 0.0;
            pendingPitchDeltaDegrees = 0.0;
            return;
        }

        const applyBearingDelta = clampValue(
            bearingDelta,
            -CUSTOM_ROTATE_FRAME_STEP_MAX_DEGREES,
            CUSTOM_ROTATE_FRAME_STEP_MAX_DEGREES
        );
        const applyPitchDelta = clampValue(
            pitchDelta,
            -CUSTOM_PITCH_FRAME_STEP_MAX_DEGREES,
            CUSTOM_PITCH_FRAME_STEP_MAX_DEGREES
        );

        const currentBearing = Number.isFinite(map.getBearing()) ? map.getBearing() : DEFAULT_BEARING_DEGREES;
        const currentPitch = Number.isFinite(map.getPitch()) ? map.getPitch() : DEFAULT_PITCH_DEGREES;
        const nextBearing = currentBearing + applyBearingDelta;
        const nextPitch = clampValue(
            currentPitch + applyPitchDelta,
            CUSTOM_ROTATE_MIN_PITCH,
            Math.min(CUSTOM_ROTATE_MAX_PITCH, currentMaxPitch(currentMapZoomLevel()))
        );
        const appliedPitchDelta = nextPitch - currentPitch;
        pendingBearingDeltaDegrees -= applyBearingDelta;
        pendingPitchDeltaDegrees -= appliedPitchDelta;

        suppressInteractionTrackingTemporarily(PROGRAMMATIC_MOVE_EVENT_SUPPRESS_MS);
        isApplyingExternalMapView = true;
        try {
            if (typeof map.stop === "function") {
                map.stop();
            }
            if (typeof map.jumpTo === "function") {
                map.jumpTo({
                    bearing: nextBearing,
                    pitch: nextPitch
                });
            } else {
                if (typeof map.setBearing === "function") {
                    map.setBearing(nextBearing);
                }
                if (typeof map.setPitch === "function") {
                    map.setPitch(nextPitch);
                }
            }
        } finally {
            isApplyingExternalMapView = false;
        }

        requestSceneRepaint();
        if ((Math.abs(pendingBearingDeltaDegrees) > 0.01 || Math.abs(pendingPitchDeltaDegrees) > 0.01) &&
                rightDragRotateActive) {
            schedulePendingRotateUpdate();
        }
    }

    function schedulePendingRotateUpdate() {
        if (rotateFrameScheduled) {
            return;
        }

        rotateFrameScheduled = true;
        if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
            window.requestAnimationFrame(flushPendingRotateDelta);
        } else {
            setTimeout(flushPendingRotateDelta, 0);
        }
    }

    function installCustomRotateHandler() {
        if (!map || customRotateHandlerInstalled === true) {
            return;
        }

        const canvasContainer = (typeof map.getCanvasContainer === "function")
            ? map.getCanvasContainer()
            : null;
        if (!canvasContainer || typeof canvasContainer.addEventListener !== "function") {
            return;
        }

        const finishRotate = function () {
            rightDragRotateActive = false;
            rightDragRotateLastClientX = Number.NaN;
            rightDragRotateLastClientY = Number.NaN;
            pendingBearingDeltaDegrees = 0.0;
            pendingPitchDeltaDegrees = 0.0;
        };

        const onMouseMove = function (event) {
            if (!rightDragRotateActive || !map || !mapLoaded) {
                return;
            }

            if ((Number(event.buttons) & 2) !== 2) {
                finishRotate();
                return;
            }

            const clientX = Number(event.clientX);
            const clientY = Number(event.clientY);
            if (!Number.isFinite(clientX) || !Number.isFinite(clientY)) {
                return;
            }

            if (!Number.isFinite(rightDragRotateLastClientX) || !Number.isFinite(rightDragRotateLastClientY)) {
                rightDragRotateLastClientX = clientX;
                rightDragRotateLastClientY = clientY;
                return;
            }

            const deltaX = clientX - rightDragRotateLastClientX;
            const deltaY = clientY - rightDragRotateLastClientY;
            rightDragRotateLastClientX = clientX;
            rightDragRotateLastClientY = clientY;
            if ((!Number.isFinite(deltaX) || Math.abs(deltaX) < 0.01) &&
                    (!Number.isFinite(deltaY) || Math.abs(deltaY) < 0.01)) {
                return;
            }

            event.preventDefault();
            markUserInteraction(true);
            pendingBearingDeltaDegrees += deltaX * CUSTOM_ROTATE_DEGREES_PER_PIXEL;
            pendingPitchDeltaDegrees += -deltaY * CUSTOM_PITCH_DEGREES_PER_PIXEL;
            schedulePendingRotateUpdate();
        };

        const onContextMenu = function (event) {
            event.preventDefault();
        };

        const onMouseDown = function (event) {
            if (Number(event.button) !== 2 || !map || !mapLoaded) {
                return;
            }

            event.preventDefault();
            rightDragRotateActive = true;
            rightDragRotateLastClientX = Number(event.clientX);
            rightDragRotateLastClientY = Number(event.clientY);
            pendingBearingDeltaDegrees = 0.0;
            pendingPitchDeltaDegrees = 0.0;
            markUserInteraction(true);
            if (typeof map.stop === "function") {
                map.stop();
            }
        };

        const onMouseUp = function (event) {
            if (Number(event.button) === 2) {
                finishRotate();
            }
        };

        canvasContainer.addEventListener("contextmenu", onContextMenu);
        canvasContainer.addEventListener("mousedown", onMouseDown);
        window.addEventListener("mousemove", onMouseMove, true);
        window.addEventListener("mouseup", onMouseUp, true);
        window.addEventListener("blur", finishRotate, true);

        customRotateHandlerTeardown = function () {
            try {
                canvasContainer.removeEventListener("contextmenu", onContextMenu);
                canvasContainer.removeEventListener("mousedown", onMouseDown);
            } catch (_error) {
                // Ignore teardown failures.
            }
            try {
                window.removeEventListener("mousemove", onMouseMove, true);
                window.removeEventListener("mouseup", onMouseUp, true);
                window.removeEventListener("blur", finishRotate, true);
            } catch (_error) {
                // Ignore teardown failures.
            }
            finishRotate();
            customRotateHandlerInstalled = false;
            customRotateHandlerTeardown = null;
            rotateFrameScheduled = false;
        };
        customRotateHandlerInstalled = true;
    }

    function adaptiveMarkerSmoothingWindowMs() {
        const fps = estimatedRenderFps();
        if (fps >= 55.0) {
            return VEHICLE_INTERPOLATION_MIN_WINDOW_MS;
        }
        if (fps >= 35.0) {
            return 130.0;
        }
        if (fps >= 24.0) {
            return 170.0;
        }
        return VEHICLE_INTERPOLATION_MAX_WINDOW_MS;
    }

    function adaptiveTrailSamplingConfig() {
        const fps = estimatedRenderFps();
        const zoom = currentMapZoomLevel();
        const qualityProfile = currentQualityProfile();

        let horizontalStepMeters = VEHICLE_TRAIL_MIN_HORIZONTAL_STEP_METERS;
        let verticalStepMeters = VEHICLE_TRAIL_MIN_VERTICAL_STEP_METERS;
        let maxPoints = VEHICLE_TRAIL_MAX_POINTS;

        if (fps < 32.0) {
            horizontalStepMeters *= 1.35;
            verticalStepMeters *= 1.20;
            maxPoints = Math.round(maxPoints * 0.82);
        }
        if (fps < 24.0) {
            horizontalStepMeters *= 1.55;
            verticalStepMeters *= 1.30;
            maxPoints = Math.round(maxPoints * 0.72);
        }
        if (fps < 18.0) {
            horizontalStepMeters *= 1.75;
            verticalStepMeters *= 1.40;
            maxPoints = Math.round(maxPoints * 0.62);
        }

        if (zoom < 12.0) {
            horizontalStepMeters *= 1.35;
            maxPoints = Math.round(maxPoints * 0.84);
        }
        if (zoom < 9.0) {
            horizontalStepMeters *= 1.55;
            maxPoints = Math.round(maxPoints * 0.72);
        }

        const pointDensityScale = isSceneInMotion()
            ? qualityProfile.trailPointDensityScaleMoving
            : qualityProfile.trailPointDensityScaleStatic;
        horizontalStepMeters *= pointDensityScale;
        verticalStepMeters *= Math.max(1.0, pointDensityScale * 0.92);
        maxPoints = Math.round(maxPoints / Math.max(0.75, pointDensityScale));

        return {
            horizontalStepMeters: Math.max(VEHICLE_TRAIL_MIN_HORIZONTAL_STEP_METERS, horizontalStepMeters),
            verticalStepMeters: Math.max(VEHICLE_TRAIL_MIN_VERTICAL_STEP_METERS, verticalStepMeters),
            maxPoints: Math.max(80, Math.min(VEHICLE_TRAIL_MAX_POINTS, maxPoints))
        };
    }

    function adaptiveTrailRefreshIntervalMs() {
        const fps = estimatedRenderFps();
        const zoom = currentMapZoomLevel();
        const qualityProfile = currentQualityProfile();
        let refreshIntervalMs = VEHICLE_TRAIL_GEOMETRY_REFRESH_INTERVAL_MS;

        if (fps < 30.0) {
            refreshIntervalMs *= 1.25;
        }
        if (fps < 24.0) {
            refreshIntervalMs *= 1.30;
        }
        if (fps < 18.0) {
            refreshIntervalMs *= 1.35;
        }

        if (zoom < 11.0) {
            refreshIntervalMs *= 1.2;
        } else if (zoom > 15.0 && fps >= 28.0) {
            refreshIntervalMs *= 0.9;
        }

        refreshIntervalMs *= isSceneInMotion()
            ? qualityProfile.trailRefreshScaleMoving
            : qualityProfile.trailRefreshScaleStatic;

        return clampValue(
            Math.round(refreshIntervalMs),
            VEHICLE_TRAIL_GEOMETRY_REFRESH_INTERVAL_MIN_MS,
            VEHICLE_TRAIL_GEOMETRY_REFRESH_INTERVAL_MAX_MS
        );
    }

    function normalizeLongitude(longitude) {
        if (!Number.isFinite(longitude)) {
            return 0.0;
        }
        return (((longitude + 180.0) % 360.0) + 360.0) % 360.0 - 180.0;
    }

    function normalizeDeltaLongitude(longitudeDelta) {
        if (!Number.isFinite(longitudeDelta)) {
            return 0.0;
        }
        return (((longitudeDelta + 180.0) % 360.0) + 360.0) % 360.0 - 180.0;
    }

    function clampLatitude(latitude) {
        if (!Number.isFinite(latitude)) {
            return 0.0;
        }
        return clampValue(latitude, -85.0, 85.0);
    }

    function clampZoomLevel(zoom) {
        if (!Number.isFinite(zoom)) {
            return MIN_MAP_ZOOM;
        }
        return clampValue(zoom, MIN_MAP_ZOOM, MAX_MAP_ZOOM);
    }

    function metersToMercatorUnits(meters, latitude) {
        const clampedLatitude = clampValue(Number(latitude), -85.0, 85.0);
        const cosLatitude = Math.max(Math.cos((clampedLatitude * Math.PI) / 180.0), 1e-6);
        return Number(meters) / (EARTH_CIRCUMFERENCE_METERS * cosLatitude);
    }

    function matrixWithTranslation(matrix, tx, ty, tz) {
        const out = new Float32Array(16);
        out[0] = matrix[0];
        out[1] = matrix[1];
        out[2] = matrix[2];
        out[3] = matrix[3];
        out[4] = matrix[4];
        out[5] = matrix[5];
        out[6] = matrix[6];
        out[7] = matrix[7];
        out[8] = matrix[8];
        out[9] = matrix[9];
        out[10] = matrix[10];
        out[11] = matrix[11];
        out[12] = (matrix[0] * tx) + (matrix[4] * ty) + (matrix[8] * tz) + matrix[12];
        out[13] = (matrix[1] * tx) + (matrix[5] * ty) + (matrix[9] * tz) + matrix[13];
        out[14] = (matrix[2] * tx) + (matrix[6] * ty) + (matrix[10] * tz) + matrix[14];
        out[15] = (matrix[3] * tx) + (matrix[7] * ty) + (matrix[11] * tz) + matrix[15];
        return out;
    }

    function resolveWaypointPointSizePx() {
        if (!map || !mapLoaded) {
            return MISSION_POINT_SIZE_PX;
        }

        const zoom = clampZoomLevel(
            typeof map.getZoom === "function" ? Number(map.getZoom()) : Number.NaN
        );
        const normalizedZoom = clampValue((zoom - 11.5) / 7.0, 0.0, 1.0);
        // Smooth cubic easing so growth looks natural while zooming.
        const easedZoom = normalizedZoom * normalizedZoom * (3.0 - (2.0 * normalizedZoom));

        const pitch = clampValue(
            typeof map.getPitch === "function" ? Number(map.getPitch()) : DEFAULT_PITCH_DEGREES,
            0.0,
            85.0
        );
        const pitchBoost = 1.0 + (pitch / 85.0) * 0.12;

        return (
            MISSION_POINT_SIZE_MIN_PX +
            ((MISSION_POINT_SIZE_MAX_PX - MISSION_POINT_SIZE_MIN_PX) * easedZoom)
        ) * pitchBoost;
    }

    function bearingDegrees(fromLatitude, fromLongitude, toLatitude, toLongitude) {
        const fromLatRad = (clampLatitude(fromLatitude) * Math.PI) / 180.0;
        const toLatRad = (clampLatitude(toLatitude) * Math.PI) / 180.0;
        const deltaLonRad = (normalizeDeltaLongitude(toLongitude - fromLongitude) * Math.PI) / 180.0;
        const y = Math.sin(deltaLonRad) * Math.cos(toLatRad);
        const x =
            Math.cos(fromLatRad) * Math.sin(toLatRad) -
            Math.sin(fromLatRad) * Math.cos(toLatRad) * Math.cos(deltaLonRad);
        if (!Number.isFinite(x) || !Number.isFinite(y) || (Math.abs(x) < 1e-10 && Math.abs(y) < 1e-10)) {
            return 0.0;
        }
        const brng = (Math.atan2(y, x) * 180.0) / Math.PI;
        return ((brng % 360.0) + 360.0) % 360.0;
    }

    function midpointLongitude(fromLongitude, toLongitude) {
        const start = normalizeLongitude(fromLongitude);
        const delta = normalizeDeltaLongitude(toLongitude - start);
        return normalizeLongitude(start + (delta * 0.5));
    }

    function interpolateGreatCircle(fromLatitude, fromLongitude, toLatitude, toLongitude, fraction) {
        const f = clampValue(Number(fraction), 0.0, 1.0);
        const lat1 = (clampLatitude(fromLatitude) * Math.PI) / 180.0;
        const lon1 = (normalizeLongitude(fromLongitude) * Math.PI) / 180.0;
        const lat2 = (clampLatitude(toLatitude) * Math.PI) / 180.0;
        const lon2 = (normalizeLongitude(toLongitude) * Math.PI) / 180.0;

        const sinHalfDeltaLat = Math.sin((lat2 - lat1) * 0.5);
        const sinHalfDeltaLon = Math.sin((lon2 - lon1) * 0.5);
        const haversine =
            sinHalfDeltaLat * sinHalfDeltaLat +
            Math.cos(lat1) * Math.cos(lat2) * sinHalfDeltaLon * sinHalfDeltaLon;
        const angularDistance = 2.0 * Math.asin(Math.min(1.0, Math.sqrt(Math.max(0.0, haversine))));

        if (!Number.isFinite(angularDistance) || angularDistance < 1e-9) {
            return {
                latitude: clampLatitude((fromLatitude + toLatitude) * 0.5),
                longitude: midpointLongitude(fromLongitude, toLongitude)
            };
        }

        const sinAngularDistance = Math.sin(angularDistance);
        if (Math.abs(sinAngularDistance) < 1e-12) {
            return {
                latitude: clampLatitude((fromLatitude + toLatitude) * 0.5),
                longitude: midpointLongitude(fromLongitude, toLongitude)
            };
        }

        const a = Math.sin((1.0 - f) * angularDistance) / sinAngularDistance;
        const b = Math.sin(f * angularDistance) / sinAngularDistance;

        const x = a * Math.cos(lat1) * Math.cos(lon1) + b * Math.cos(lat2) * Math.cos(lon2);
        const y = a * Math.cos(lat1) * Math.sin(lon1) + b * Math.cos(lat2) * Math.sin(lon2);
        const z = a * Math.sin(lat1) + b * Math.sin(lat2);

        const latitude = (Math.atan2(z, Math.sqrt((x * x) + (y * y))) * 180.0) / Math.PI;
        const longitude = (Math.atan2(y, x) * 180.0) / Math.PI;

        return {
            latitude: clampLatitude(latitude),
            longitude: normalizeLongitude(longitude)
        };
    }

    function greatCircleDistanceMeters(fromLatitude, fromLongitude, toLatitude, toLongitude) {
        const lat1 = (clampLatitude(fromLatitude) * Math.PI) / 180.0;
        const lat2 = (clampLatitude(toLatitude) * Math.PI) / 180.0;
        const dLat = lat2 - lat1;
        const dLon = (normalizeDeltaLongitude(toLongitude - fromLongitude) * Math.PI) / 180.0;
        const sinHalfLat = Math.sin(dLat * 0.5);
        const sinHalfLon = Math.sin(dLon * 0.5);
        const haversine =
            (sinHalfLat * sinHalfLat) +
            (Math.cos(lat1) * Math.cos(lat2) * sinHalfLon * sinHalfLon);
        const centralAngle = 2.0 * Math.asin(Math.min(1.0, Math.sqrt(Math.max(0.0, haversine))));
        const EARTH_RADIUS_METERS = 6371008.8;
        return EARTH_RADIUS_METERS * centralAngle;
    }

    function degreesToRadians(degrees) {
        return Number(degrees) * Math.PI / 180.0;
    }

    function radiansToDegrees(radians) {
        return Number(radians) * 180.0 / Math.PI;
    }

    function geoToLocalMeters(originLatitude, originLongitude, latitude, longitude) {
        const clampedOriginLatitude = clampLatitude(originLatitude);
        const latScale = EARTH_CIRCUMFERENCE_METERS / 360.0;
        const lonScale = latScale * Math.max(Math.cos(degreesToRadians(clampedOriginLatitude)), 1e-6);
        return {
            x: normalizeDeltaLongitude(longitude - originLongitude) * lonScale,
            y: (clampLatitude(latitude) - clampedOriginLatitude) * latScale
        };
    }

    function localMetersToGeo(originLatitude, originLongitude, xMeters, yMeters) {
        const clampedOriginLatitude = clampLatitude(originLatitude);
        const latScale = EARTH_CIRCUMFERENCE_METERS / 360.0;
        const lonScale = latScale * Math.max(Math.cos(degreesToRadians(clampedOriginLatitude)), 1e-6);
        return {
            latitude: clampLatitude(clampedOriginLatitude + (Number(yMeters) / latScale)),
            longitude: normalizeLongitude(originLongitude + (Number(xMeters) / lonScale))
        };
    }

    function normalizeAngleRadians(angleRadians) {
        let normalized = Number(angleRadians) % (Math.PI * 2.0);
        if (normalized < 0.0) {
            normalized += Math.PI * 2.0;
        }
        return normalized;
    }

    function angularDistanceAlongRotation(startAngleRadians, endAngleRadians, clockwise) {
        const start = normalizeAngleRadians(startAngleRadians);
        const end = normalizeAngleRadians(endAngleRadians);
        if (clockwise === true) {
            return normalizeAngleRadians(start - end);
        }
        return normalizeAngleRadians(end - start);
    }

    function tangentDirectionForRotation(angleRadians, clockwise) {
        if (clockwise === true) {
            return {
                x: Math.sin(angleRadians),
                y: -Math.cos(angleRadians)
            };
        }

        return {
            x: -Math.sin(angleRadians),
            y: Math.cos(angleRadians)
        };
    }

    function chooseCircleEntryPoint(centerLatitude, centerLongitude, radiusMeters, externalLatitude, externalLongitude) {
        const externalPoint = geoToLocalMeters(centerLatitude, centerLongitude, externalLatitude, externalLongitude);
        const distanceMeters = Math.hypot(externalPoint.x, externalPoint.y);
        if (!Number.isFinite(distanceMeters) || distanceMeters <= radiusMeters + 1e-6) {
            return null;
        }

        const entryAngleRadians = Math.atan2(externalPoint.y, externalPoint.x);
        const entryPoint = {
            xMeters: radiusMeters * Math.cos(entryAngleRadians),
            yMeters: radiusMeters * Math.sin(entryAngleRadians)
        };

        const coordinate = localMetersToGeo(
            centerLatitude,
            centerLongitude,
            entryPoint.xMeters,
            entryPoint.yMeters
        );
        return {
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            angleRadians: normalizeAngleRadians(entryAngleRadians)
        };
    }

    function buildRouteSegmentObject(startLatitude, startLongitude, startAltitudeAmsl, endLatitude, endLongitude, endAltitudeAmsl, homeAltitudeAmsl) {
        const startRenderAltitudeMeters = sceneRenderAltitudeMeters(startAltitudeAmsl, homeAltitudeAmsl);
        const endRenderAltitudeMeters = sceneRenderAltitudeMeters(endAltitudeAmsl, homeAltitudeAmsl);
        const startMercator = mapboxgl.MercatorCoordinate.fromLngLat(
            { lng: normalizeLongitude(startLongitude), lat: clampLatitude(startLatitude) },
            startRenderAltitudeMeters
        );
        const endMercator = mapboxgl.MercatorCoordinate.fromLngLat(
            { lng: normalizeLongitude(endLongitude), lat: clampLatitude(endLatitude) },
            endRenderAltitudeMeters
        );
        if (!startMercator || !endMercator) {
            return null;
        }

        const startTerrainAmsl = sampleTerrainAltitudeAmsl(startLongitude, startLatitude, true);
        const endTerrainAmsl = sampleTerrainAltitudeAmsl(endLongitude, endLatitude, true);
        const fallbackHomeAltitude = Number.isFinite(homeAltitudeAmsl) ? homeAltitudeAmsl : 0.0;

        return {
            startLatitude: clampLatitude(startLatitude),
            startLongitude: normalizeLongitude(startLongitude),
            endLatitude: clampLatitude(endLatitude),
            endLongitude: normalizeLongitude(endLongitude),
            startX: startMercator.x,
            startY: startMercator.y,
            startZ: startMercator.z,
            endX: endMercator.x,
            endY: endMercator.y,
            endZ: endMercator.z,
            startAltitudeAmsl: startRenderAltitudeMeters,
            endAltitudeAmsl: endRenderAltitudeMeters,
            startGroundAmsl: sceneRenderAltitudeMeters(
                Number.isFinite(startTerrainAmsl) ? startTerrainAmsl : fallbackHomeAltitude,
                homeAltitudeAmsl
            ),
            endGroundAmsl: sceneRenderAltitudeMeters(
                Number.isFinite(endTerrainAmsl) ? endTerrainAmsl : fallbackHomeAltitude,
                homeAltitudeAmsl
            )
        };
    }

    function appendGeoPolylineAsRouteSegments(routeSegments, samples, homeAltitudeAmsl) {
        if (!Array.isArray(routeSegments) || !Array.isArray(samples) || samples.length < 2) {
            return;
        }

        for (let sampleIndex = 1; sampleIndex < samples.length; sampleIndex++) {
            const startSample = samples[sampleIndex - 1];
            const endSample = samples[sampleIndex];
            if (!startSample || !endSample) {
                continue;
            }

            const segment = buildRouteSegmentObject(
                startSample.latitude,
                startSample.longitude,
                startSample.altitudeAmsl,
                endSample.latitude,
                endSample.longitude,
                endSample.altitudeAmsl,
                homeAltitudeAmsl
            );
            if (segment) {
                routeSegments.push(segment);
            }
        }
    }

    function buildFixedWingLandingRouteSamples(startPointMeta, landingPattern) {
        if (!startPointMeta || !landingPattern) {
            return null;
        }

        const startAltitudeAmsl = Number.isFinite(startPointMeta.sourceAltitudeAmsl)
            ? Number(startPointMeta.sourceAltitudeAmsl)
            : Number(landingPattern.finalApproachAltitudeAmsl);
        const centerLatitude = Number(landingPattern.finalApproachLatitude);
        const centerLongitude = Number(landingPattern.finalApproachLongitude);
        const radiusMeters = Number(landingPattern.loiterRadiusMeters);
        if (!Number.isFinite(startAltitudeAmsl) ||
                !Number.isFinite(centerLatitude) ||
                !Number.isFinite(centerLongitude) ||
                !Number.isFinite(radiusMeters) ||
                radiusMeters <= 0.0) {
            return null;
        }

        const samples = [{
            latitude: Number(startPointMeta.latitude),
            longitude: Number(startPointMeta.longitude),
            altitudeAmsl: startAltitudeAmsl
        }];

        if (landingPattern.useLoiterToAlt !== true) {
            samples.push({
                latitude: Number(landingPattern.finalApproachLatitude),
                longitude: Number(landingPattern.finalApproachLongitude),
                altitudeAmsl: Number(landingPattern.finalApproachAltitudeAmsl)
            });
            samples.push({
                latitude: Number(landingPattern.landingLatitude),
                longitude: Number(landingPattern.landingLongitude),
                altitudeAmsl: Number(landingPattern.landingAltitudeAmsl)
            });
            return samples;
        }

        const entryTangent = chooseCircleEntryPoint(
            centerLatitude,
            centerLongitude,
            radiusMeters,
            Number(startPointMeta.latitude),
            Number(startPointMeta.longitude)
        );
        if (!entryTangent) {
            return null;
        }

        const entrySeparationMeters = greatCircleDistanceMeters(
            startPointMeta.latitude,
            startPointMeta.longitude,
            entryTangent.latitude,
            entryTangent.longitude
        );
        if (!Number.isFinite(entrySeparationMeters)) {
            return null;
        }

        if (entrySeparationMeters > 0.75) {
            samples.push({
                latitude: entryTangent.latitude,
                longitude: entryTangent.longitude,
                altitudeAmsl: startAltitudeAmsl
            });
        }

        const exitLocalMeters = geoToLocalMeters(
            centerLatitude,
            centerLongitude,
            landingPattern.slopeStartLatitude,
            landingPattern.slopeStartLongitude
        );
        const exitAngleRadians = Math.atan2(exitLocalMeters.y, exitLocalMeters.x);
        const baseAngleSpan = angularDistanceAlongRotation(
            entryTangent.angleRadians,
            exitAngleRadians,
            landingPattern.loiterClockwise === true
        );
        const exitAltitudeAmsl = Number.isFinite(Number(landingPattern.slopeStartAltitudeAmsl))
            ? Number(landingPattern.slopeStartAltitudeAmsl)
            : Number(landingPattern.finalApproachAltitudeAmsl);
        const altitudeLossMeters = Math.max(0.0, startAltitudeAmsl - exitAltitudeAmsl);
        const glideSlopeRadians = degreesToRadians(
            Number.isFinite(Number(landingPattern.glideSlopeDegrees))
                ? Number(landingPattern.glideSlopeDegrees)
                : 0.0
        );
        const descentPerTurnMeters = (Math.PI * 2.0 * radiusMeters) * Math.tan(Math.max(glideSlopeRadians, 0.0));
        const baseTurns = baseAngleSpan / (Math.PI * 2.0);
        const requiredTurns = descentPerTurnMeters > 1e-3
            ? (altitudeLossMeters / descentPerTurnMeters)
            : 0.0;
        const extraTurns = requiredTurns > baseTurns
            ? Math.min(6, Math.ceil(requiredTurns - baseTurns - 1e-6))
            : 0;
        const totalAngleSpan = (landingPattern.loiterClockwise === true ? -1.0 : 1.0) *
            (baseAngleSpan + (extraTurns * Math.PI * 2.0));
        const helixSegmentCount = Math.min(
            240,
            Math.max(
                FIXED_WING_LANDING_HELIX_MIN_SEGMENTS,
                Math.ceil((Math.abs(totalAngleSpan) / (Math.PI * 2.0)) * FIXED_WING_LANDING_HELIX_SEGMENTS_PER_TURN)
            )
        );

        for (let segmentIndex = 1; segmentIndex <= helixSegmentCount; segmentIndex++) {
            const progress = segmentIndex / helixSegmentCount;
            const angleRadians = entryTangent.angleRadians + (totalAngleSpan * progress);
            const coordinate = localMetersToGeo(
                centerLatitude,
                centerLongitude,
                radiusMeters * Math.cos(angleRadians),
                radiusMeters * Math.sin(angleRadians)
            );
            samples.push({
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                altitudeAmsl: startAltitudeAmsl + ((exitAltitudeAmsl - startAltitudeAmsl) * progress)
            });
        }

        samples.push({
            latitude: Number(landingPattern.landingLatitude),
            longitude: Number(landingPattern.landingLongitude),
            altitudeAmsl: Number(landingPattern.landingAltitudeAmsl)
        });

        return samples;
    }

    function findBestRouteSegmentForArrow(routeSegments, arrowSegment) {
        if (!Array.isArray(routeSegments) || routeSegments.length === 0 || !arrowSegment) {
            return null;
        }

        let bestSegment = null;
        let bestScore = Number.POSITIVE_INFINITY;
        for (const segment of routeSegments) {
            if (!segment) {
                continue;
            }

            const startErrorMeters = greatCircleDistanceMeters(
                arrowSegment.coord1Latitude,
                arrowSegment.coord1Longitude,
                segment.startLatitude,
                segment.startLongitude
            );
            const endErrorMeters = greatCircleDistanceMeters(
                arrowSegment.coord2Latitude,
                arrowSegment.coord2Longitude,
                segment.endLatitude,
                segment.endLongitude
            );
            const score = startErrorMeters + endErrorMeters;
            if (score < bestScore) {
                bestScore = score;
                bestSegment = segment;
            }
        }

        if (!bestSegment || !Number.isFinite(bestScore)) {
            return null;
        }

        const maxAllowedScore = MISSION_ARROW_ROUTE_MATCH_TOLERANCE_METERS * 2.0;
        if (bestScore > maxAllowedScore) {
            return null;
        }

        return bestSegment;
    }

    function normalizeMapViewState(mapViewState) {
        if (!mapViewState) {
            return null;
        }

        const latitude = Number(mapViewState.latitude);
        const longitude = Number(mapViewState.longitude);
        const zoom = Number(mapViewState.zoom);
        if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || !Number.isFinite(zoom)) {
            return null;
        }

        return {
            latitude: clampLatitude(latitude),
            longitude: normalizeLongitude(longitude),
            zoom: clampZoomLevel(zoom)
        };
    }

    function clampRatio(value, fallback, minValue, maxValue) {
        const numericValue = Number(value);
        if (!Number.isFinite(numericValue)) {
            return fallback;
        }
        return clampValue(numericValue, minValue, maxValue);
    }

    function normalizeQualityMode(value) {
        const numericValue = Math.round(Number(value));
        if (!Number.isFinite(numericValue)) {
            return QUALITY_MODE_BALANCED;
        }
        return clampValue(numericValue, QUALITY_MODE_PERFORMANCE, QUALITY_MODE_QUALITY);
    }

    function currentQualityProfile() {
        switch (normalizeQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED)) {
        case QUALITY_MODE_PERFORMANCE:
            return {
                followCameraIntervalMs: 360,
                autoPanCameraIntervalMs: 440,
                followViewportMarginPx: 92,
                autoPanViewportMarginPx: 108,
                movingOverlayUpdateIntervalMs: 320,
                staticOverlayUpdateIntervalMs: 140,
                showTelemetryDuringMotion: false,
                trailRefreshScaleMoving: 1.65,
                trailRefreshScaleStatic: 1.28,
                trailPointDensityScaleMoving: 1.65,
                trailPointDensityScaleStatic: 1.25
            };
        case QUALITY_MODE_BALANCED:
            return {
                followCameraIntervalMs: 320,
                autoPanCameraIntervalMs: 400,
                followViewportMarginPx: 80,
                autoPanViewportMarginPx: 96,
                movingOverlayUpdateIntervalMs: 280,
                staticOverlayUpdateIntervalMs: 120,
                showTelemetryDuringMotion: false,
                trailRefreshScaleMoving: 1.45,
                trailRefreshScaleStatic: 1.18,
                trailPointDensityScaleMoving: 1.45,
                trailPointDensityScaleStatic: 1.15
            };
        case QUALITY_MODE_QUALITY:
        default:
            return {
                followCameraIntervalMs: 180,
                autoPanCameraIntervalMs: 240,
                followViewportMarginPx: 28,
                autoPanViewportMarginPx: 42,
                movingOverlayUpdateIntervalMs: 120,
                staticOverlayUpdateIntervalMs: 70,
                showTelemetryDuringMotion: true,
                trailRefreshScaleMoving: 0.92,
                trailRefreshScaleStatic: 0.88,
                trailPointDensityScaleMoving: 0.90,
                trailPointDensityScaleStatic: 0.82
            };
        }
    }

    function baseStyleUrlForQualityMode(qualityMode) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE:
            return DARK_STYLE_URL;
        case QUALITY_MODE_BALANCED:
            return SATELLITE_STYLE_URL;
        case QUALITY_MODE_QUALITY:
        default:
            return HYBRID_STYLE_URL;
        }
    }

    function normalizeBaseStyleMode(baseStyleMode) {
        switch (Math.round(Number(baseStyleMode))) {
        case BASE_STYLE_MODE_DARK:
        case BASE_STYLE_MODE_SATELLITE:
        case BASE_STYLE_MODE_HYBRID:
        case BASE_STYLE_MODE_OUTDOORS:
            return Math.round(Number(baseStyleMode));
        case BASE_STYLE_MODE_AUTOMATIC:
        default:
            return BASE_STYLE_MODE_AUTOMATIC;
        }
    }

    function baseStyleUrlForModeAndQuality(baseStyleMode, qualityMode) {
        switch (normalizeBaseStyleMode(baseStyleMode)) {
        case BASE_STYLE_MODE_DARK:
            return DARK_STYLE_URL;
        case BASE_STYLE_MODE_SATELLITE:
            return SATELLITE_STYLE_URL;
        case BASE_STYLE_MODE_HYBRID:
            return HYBRID_STYLE_URL;
        case BASE_STYLE_MODE_OUTDOORS:
            return OUTDOORS_STYLE_URL;
        case BASE_STYLE_MODE_AUTOMATIC:
        default:
            return baseStyleUrlForQualityMode(qualityMode);
        }
    }

    function currentBaseStyleUrl() {
        return baseStyleUrlForModeAndQuality(
            streamingConfig ? streamingConfig.baseStyleMode : BASE_STYLE_MODE_AUTOMATIC,
            streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED
        );
    }

    function mapFadeDurationForQualityMode(qualityMode) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE:
            return 0;
        case QUALITY_MODE_BALANCED:
            return 0;
        case QUALITY_MODE_QUALITY:
        default:
            return 120;
        }
    }

    function currentMapFadeDurationMs() {
        return mapFadeDurationForQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED);
    }

    function crossSourceCollisionsForQualityMode(qualityMode) {
        return normalizeQualityMode(qualityMode) === QUALITY_MODE_QUALITY;
    }

    function currentCrossSourceCollisions() {
        return crossSourceCollisionsForQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED);
    }

    function maxPitchForQualityMode(qualityMode, zoomValue) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE: {
            const zoom = Number(zoomValue);
            if (Number.isFinite(zoom)) {
                if (zoom <= 9.0) {
                    return 66;
                }
                if (zoom <= 10.0) {
                    return 68;
                }
                if (zoom <= 12.0) {
                    return 70;
                }
            }
            return 72;
        }
        case QUALITY_MODE_BALANCED: {
            const zoom = Number(zoomValue);
            if (Number.isFinite(zoom)) {
                if (zoom <= 10.0) {
                    return 72;
                }
                if (zoom <= 12.0) {
                    return 75;
                }
            }
            return 78;
        }
        case QUALITY_MODE_QUALITY:
        default:
            return 85;
        }
    }

    function currentMaxPitch(zoomValue) {
        const effectiveZoom = Number.isFinite(Number(zoomValue))
            ? Number(zoomValue)
            : currentMapZoomLevel();
        return maxPitchForQualityMode(
            streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED,
            effectiveZoom
        );
    }

    function syncMapPitchBudgetForZoom(zoomValue) {
        if (!map || typeof map.setMaxPitch !== "function") {
            return;
        }

        const effectiveMaxPitch = currentMaxPitch(zoomValue);
        try {
            map.setMaxPitch(effectiveMaxPitch);
        } catch (_error) {
            // Ignore runtimes that reject max-pitch changes.
        }
    }

    function terrainProfileForQualityMode(qualityMode) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE:
            return {
                tileSize: 512,
                maxzoom: 10
            };
        case QUALITY_MODE_BALANCED:
            return {
                tileSize: 512,
                maxzoom: 11
            };
        case QUALITY_MODE_QUALITY:
        default:
            return {
                tileSize: 512,
                maxzoom: 14
            };
        }
    }

    function currentTerrainProfile() {
        return terrainProfileForQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED);
    }

    function tileCacheProfileForQualityMode(qualityMode) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE:
            return {
                minTileCacheSize: 192,
                maxTileCacheSize: 768
            };
        case QUALITY_MODE_BALANCED:
            return {
                minTileCacheSize: 320,
                maxTileCacheSize: 1280
            };
        case QUALITY_MODE_QUALITY:
        default:
            return {
                minTileCacheSize: 256,
                maxTileCacheSize: 1024
            };
        }
    }

    function currentTileCacheProfile() {
        return tileCacheProfileForQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED);
    }

    function maxParallelImageRequestsForQualityMode(qualityMode) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE:
            return 8;
        case QUALITY_MODE_BALANCED:
            return 12;
        case QUALITY_MODE_QUALITY:
        default:
            return 16;
        }
    }

    function currentMaxParallelImageRequests() {
        return maxParallelImageRequestsForQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED);
    }

    function fogOptionsForQualityMode(qualityMode) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE:
            return {
                range: [0.55, 1.35],
                color: "rgba(13, 18, 24, 0.80)",
                "high-color": "rgba(34, 45, 60, 0.42)",
                "space-color": "rgba(6, 10, 16, 1)",
                "horizon-blend": 0.06
            };
        case QUALITY_MODE_BALANCED:
            return {
                range: [0.75, 1.70],
                color: "rgba(60, 70, 84, 0.24)",
                "high-color": "rgba(112, 128, 150, 0.12)",
                "space-color": "rgba(7, 12, 20, 1)",
                "horizon-blend": 0.12
            };
        default:
            return null;
        }
    }

    function desiredMapboxWorkerCount() {
        const hardwareThreads = Number(
            (window.navigator && window.navigator.hardwareConcurrency) || 0
        );
        if (Number.isFinite(hardwareThreads) && hardwareThreads >= 8) {
            return 4;
        }
        if (Number.isFinite(hardwareThreads) && hardwareThreads >= 6) {
            return 3;
        }
        return 2;
    }

    function configureMapboxRuntimeHints() {
        if (!window.mapboxgl) {
            return;
        }

        const desiredWorkerCount = desiredMapboxWorkerCount();
        if (Number.isFinite(desiredWorkerCount) && desiredWorkerCount > 0) {
            try {
                window.mapboxgl.workerCount = desiredWorkerCount;
            } catch (workerCountError) {
                console.warn("[Streaming3D] workerCount hint rejected:", workerCountError);
            }
        }

        const desiredMaxParallelImageRequests = currentMaxParallelImageRequests();
        if (Number.isFinite(desiredMaxParallelImageRequests) && desiredMaxParallelImageRequests > 0) {
            try {
                window.mapboxgl.maxParallelImageRequests = desiredMaxParallelImageRequests;
            } catch (imageRequestError) {
                console.warn("[Streaming3D] maxParallelImageRequests hint rejected:", imageRequestError);
            }
        }

        if (typeof window.mapboxgl.prewarm === "function") {
            try {
                window.mapboxgl.prewarm();
            } catch (prewarmError) {
                console.warn("[Streaming3D] prewarm failed:", prewarmError);
            }
        }
    }

    function shouldRenderBuildingOutlineInQualityMode(qualityMode) {
        return normalizeQualityMode(qualityMode) === QUALITY_MODE_QUALITY;
    }

    function shouldRenderMissionAnnotationsInQualityMode(qualityMode) {
        return true;
    }

    function missionTubeRadialSegmentsForQualityMode(qualityMode) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE:
            return 5;
        case QUALITY_MODE_BALANCED:
            return 6;
        case QUALITY_MODE_QUALITY:
            return MISSION_TUBE_RADIAL_SEGMENTS;
        default:
            return 8;
        }
    }

    function currentMissionTubeRadialSegments() {
        return missionTubeRadialSegmentsForQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED);
    }

    function missionDirectionConeRadialSegmentsForQualityMode(qualityMode) {
        switch (normalizeQualityMode(qualityMode)) {
        case QUALITY_MODE_PERFORMANCE:
            return 3;
        case QUALITY_MODE_BALANCED:
            return 4;
        case QUALITY_MODE_QUALITY:
            return MISSION_DIRECTION_CONE_RADIAL_SEGMENTS;
        default:
            return 6;
        }
    }

    function currentMissionDirectionConeRadialSegments() {
        return missionDirectionConeRadialSegmentsForQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED);
    }

    function terrainProfileKey(profile) {
        if (!profile) {
            return "";
        }
        return String(profile.tileSize) + ":" + String(profile.maxzoom);
    }

    function isSceneInMotion() {
        return !!(map && typeof map.isMoving === "function" && map.isMoving());
    }

    function normalizeConfig(config) {
        const tokenValue = config && config.token !== undefined && config.token !== null
            ? String(config.token).trim()
            : "";
        const qualityMode = normalizeQualityMode(config ? config.qualityMode : QUALITY_MODE_BALANCED);
        const baseStyleMode = normalizeBaseStyleMode(config ? config.baseStyleMode : BASE_STYLE_MODE_AUTOMATIC);
        const vehicleIconScale = clampRatio(
            config ? config.vehicleIconScale : Number.NaN,
            1.0,
            0.65,
            1.85
        );
        const trailThicknessScale = clampRatio(
            config ? config.trailThicknessScale : Number.NaN,
            1.0,
            0.55,
            2.2
        );
        const missionColorIntensity = clampRatio(
            config ? config.missionColorIntensity : Number.NaN,
            1.0,
            0.55,
            1.65
        );

        return {
            token: tokenValue,
            qualityMode: qualityMode,
            baseStyleMode: baseStyleMode,
            vehicleIconScale: vehicleIconScale,
            trailThicknessScale: trailThicknessScale,
            missionColorIntensity: missionColorIntensity
        };
    }

    function effectiveVehicleMarkerSizePx() {
        const scaledSize = VEHICLE_MARKER_SIZE_PX * clampRatio(
            streamingConfig.vehicleIconScale,
            1.0,
            0.65,
            1.85
        );
        return clampValue(scaledSize, VEHICLE_MARKER_SIZE_MIN_PX, VEHICLE_MARKER_SIZE_MAX_PX);
    }

    function effectiveVehicleNumberOffsetPx() {
        return Math.round(
            VEHICLE_NUMBER_VERTICAL_OFFSET_PX * clampRatio(streamingConfig.vehicleIconScale, 1.0, 0.65, 1.85)
        );
    }

    function effectiveVehicleTelemetryOffsetPx() {
        return Math.round(
            VEHICLE_TELEMETRY_VERTICAL_OFFSET_PX * clampRatio(streamingConfig.vehicleIconScale, 1.0, 0.65, 1.85)
        );
    }

    function effectiveMissionLineDiameterMeters() {
        const scaledDiameter = MISSION_LINE_DIAMETER_METERS * clampRatio(
            streamingConfig.trailThicknessScale,
            1.0,
            0.55,
            2.2
        );
        return clampValue(
            scaledDiameter,
            MISSION_LINE_DIAMETER_MIN_METERS,
            MISSION_LINE_DIAMETER_MAX_METERS
        );
    }

    function effectiveTrailLineDiameterMeters() {
        const scaledDiameter = VEHICLE_TRAIL_LINE_DIAMETER_METERS * clampRatio(
            streamingConfig.trailThicknessScale,
            1.0,
            0.55,
            2.2
        );
        return clampValue(
            scaledDiameter,
            VEHICLE_TRAIL_LINE_DIAMETER_MIN_METERS,
            VEHICLE_TRAIL_LINE_DIAMETER_MAX_METERS
        );
    }

    function colorWithIntensity(color, intensity) {
        if (!Array.isArray(color) || color.length < 4) {
            return [1.0, 1.0, 1.0, 1.0];
        }

        const factor = clampRatio(intensity, 1.0, 0.55, 1.65);
        return [
            clampValue(Number(color[0]) * factor, 0.0, 1.0),
            clampValue(Number(color[1]) * factor, 0.0, 1.0),
            clampValue(Number(color[2]) * factor, 0.0, 1.0),
            clampValue(Number(color[3]), 0.0, 1.0)
        ];
    }

    function currentMissionColorIntensity() {
        return clampRatio(streamingConfig.missionColorIntensity, 1.0, 0.55, 1.65);
    }

    function normalizeHeadingDegrees(headingDegrees) {
        const heading = Number(headingDegrees);
        if (!Number.isFinite(heading)) {
            return 0.0;
        }

        return ((heading % 360.0) + 360.0) % 360.0;
    }

    function toWebResourceUrl(resourcePath) {
        const normalizedPath = resourcePath !== undefined && resourcePath !== null
            ? String(resourcePath).trim()
            : "";
        if (!normalizedPath) {
            return DEFAULT_VEHICLE_ICON_SOURCE;
        }

        if (/^(https?:|data:|blob:|qrc:|file:)/i.test(normalizedPath)) {
            return normalizedPath;
        }

        if (normalizedPath.charAt(0) === "/") {
            return normalizedPath;
        }

        return "/" + normalizedPath;
    }

    function vehicleColorHash(vehicleId) {
        const key = String(vehicleId || "active");
        let hash = 0;
        for (let i = 0; i < key.length; i++) {
            hash = ((hash * 31) + key.charCodeAt(i)) >>> 0;
        }
        return hash >>> 0;
    }

    function vehicleIconColorForId(vehicleId) {
        const palette = VEHICLE_ICON_COLOR_PALETTE;
        if (!Array.isArray(palette) || palette.length === 0) {
            return DEFAULT_VEHICLE_ICON_COLOR;
        }
        return palette[vehicleColorHash(vehicleId) % palette.length];
    }

    function vehicleIconEdgeColorForId(vehicleId) {
        const palette = VEHICLE_ICON_EDGE_COLOR_PALETTE;
        if (!Array.isArray(palette) || palette.length === 0) {
            return "#223242";
        }
        return palette[vehicleColorHash(vehicleId) % palette.length];
    }

    function parseHexColor(hexColor) {
        const normalized = String(hexColor || "").trim();
        const shortMatch = /^#([0-9a-fA-F]{3})$/.exec(normalized);
        if (shortMatch) {
            return {
                r: parseInt(shortMatch[1].charAt(0) + shortMatch[1].charAt(0), 16),
                g: parseInt(shortMatch[1].charAt(1) + shortMatch[1].charAt(1), 16),
                b: parseInt(shortMatch[1].charAt(2) + shortMatch[1].charAt(2), 16)
            };
        }

        const fullMatch = /^#([0-9a-fA-F]{6})$/.exec(normalized);
        if (!fullMatch) {
            return null;
        }
        const value = fullMatch[1];
        return {
            r: parseInt(value.slice(0, 2), 16),
            g: parseInt(value.slice(2, 4), 16),
            b: parseInt(value.slice(4, 6), 16)
        };
    }

    function rgbToHexColor(r, g, b) {
        const rr = clampValue(Math.round(r), 0, 255).toString(16).padStart(2, "0");
        const gg = clampValue(Math.round(g), 0, 255).toString(16).padStart(2, "0");
        const bb = clampValue(Math.round(b), 0, 255).toString(16).padStart(2, "0");
        return "#" + rr + gg + bb;
    }

    function deriveVehicleIconEdgeColor(iconColor, vehicleId) {
        const parsed = parseHexColor(iconColor);
        if (!parsed) {
            return vehicleIconEdgeColorForId(vehicleId);
        }

        // Darken and slightly desaturate fill color to produce a clean edge ring.
        return rgbToHexColor(
            parsed.r * 0.62 + 6,
            parsed.g * 0.62 + 6,
            parsed.b * 0.62 + 6
        );
    }

    function normalizeVehicleIconColor(iconColor, vehicleId) {
        const normalizedColor = iconColor !== undefined && iconColor !== null
            ? String(iconColor).trim()
            : "";
        return normalizedColor || vehicleIconColorForId(vehicleId);
    }

    function vehicleSymbolImageId(iconColor, edgeColor) {
        const fillKey = String(iconColor || DEFAULT_VEHICLE_ICON_COLOR).replace(/[^0-9a-zA-Z]/g, "").toLowerCase();
        const edgeKey = String(edgeColor || "#223242").replace(/[^0-9a-zA-Z]/g, "").toLowerCase();
        return "qgc-vehicle-icon-" + fillKey + "-" + edgeKey;
    }

    function buildVehicleSymbolSvgDataUrl(iconColor, edgeColor) {
        const fillColor = normalizeVehicleIconColor(iconColor, "active");
        const strokeColor = edgeColor || deriveVehicleIconEdgeColor(fillColor, "active");
        const svg = [
            "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 72 72\">",
            "<path d=\"M35.5 2.118v51.573L1.118 70.882z\" fill=\"", fillColor, "\"/>",
            "<path d=\"M35 4.236v49.146L2.236 69.764zM36 0 0 72l36-18z\" fill=\"", strokeColor, "\"/>",
            "<path d=\"M36.5 53.691V2.118l34.382 68.764z\" fill=\"", fillColor, "\"/>",
            "<path d=\"m37 4.236 32.764 65.528L37 53.382zM36 0v54l36 18z\" fill=\"", strokeColor, "\"/>",
            "</svg>"
        ].join("");
        return "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svg);
    }

    function directionArrowImageId() {
        return "qgc-mission-direction-arrow";
    }

    function buildDirectionArrowSvgDataUrl() {
        const svg = [
            "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\">",
            "<path d=\"M12 2 L17.4 16.2 L6.6 16.2 Z\" fill=\"", MISSION_DIRECTION_ARROW_COLOR, "\" fill-opacity=\"0.96\"/>",
            "<path d=\"M12 3.6 L14.7 15.3 L12 15.3 Z\" fill=\"#ffffff\" fill-opacity=\"0.45\"/>",
            "<ellipse cx=\"12\" cy=\"16.7\" rx=\"5.3\" ry=\"1.9\" fill=\"", MISSION_DIRECTION_ARROW_COLOR, "\" fill-opacity=\"0.82\"/>",
            "<ellipse cx=\"12\" cy=\"16.7\" rx=\"5.1\" ry=\"1.6\" fill=\"none\" stroke=\"rgba(255,255,255,0.75)\" stroke-width=\"0.45\"/>",
            "</svg>"
        ].join("");
        return "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svg);
    }

    function ensureDirectionArrowImage() {
        if (!map || !mapLoaded || !window.mapboxgl) {
            return "";
        }
        const imageId = directionArrowImageId();
        if (typeof map.hasImage === "function" && map.hasImage(imageId)) {
            return imageId;
        }
        if (pendingVehicleSymbolImages.has(imageId)) {
            return imageId;
        }
        pendingVehicleSymbolImages.add(imageId);
        const image = new Image();
        image.onload = function () {
            pendingVehicleSymbolImages.delete(imageId);
            if (!map || !mapLoaded || (typeof map.hasImage === "function" && map.hasImage(imageId))) {
                return;
            }
            try {
                map.addImage(imageId, image, { pixelRatio: 2 });
                requestSceneRepaint();
            } catch (addImageError) {
                console.warn("[Streaming3D] direction arrow image add failed:", addImageError);
            }
        };
        image.onerror = function (loadError) {
            pendingVehicleSymbolImages.delete(imageId);
            console.warn("[Streaming3D] direction arrow image load failed:", loadError);
        };
        image.src = buildDirectionArrowSvgDataUrl();
        return imageId;
    }

    function ensureVehicleSymbolImage(iconColor, edgeColor) {
        if (!map || !mapLoaded || !window.mapboxgl) {
            return "";
        }

        const resolvedFillColor = normalizeVehicleIconColor(iconColor, "active");
        const resolvedEdgeColor = edgeColor || deriveVehicleIconEdgeColor(resolvedFillColor, "active");
        const imageId = vehicleSymbolImageId(resolvedFillColor, resolvedEdgeColor);
        if (typeof map.hasImage === "function" && map.hasImage(imageId)) {
            return imageId;
        }
        if (pendingVehicleSymbolImages.has(imageId)) {
            return imageId;
        }

        pendingVehicleSymbolImages.add(imageId);
        const image = new Image();
        image.onload = function () {
            pendingVehicleSymbolImages.delete(imageId);
            if (!map || !mapLoaded || (typeof map.hasImage === "function" && map.hasImage(imageId))) {
                return;
            }
            try {
                map.addImage(imageId, image, { pixelRatio: 2 });
                requestSceneRepaint();
            } catch (addImageError) {
                console.warn("[Streaming3D] vehicle icon image add failed:", addImageError);
            }
        };
        image.onerror = function (loadError) {
            pendingVehicleSymbolImages.delete(imageId);
            console.warn("[Streaming3D] vehicle icon image load failed:", loadError);
        };
        image.src = buildVehicleSymbolSvgDataUrl(resolvedFillColor, resolvedEdgeColor);
        return imageId;
    }

    function normalizeVehicleState(vehicleState) {
        if (!vehicleState) {
            return null;
        }

        const latitude = Number(vehicleState.latitude);
        const longitude = Number(vehicleState.longitude);
        if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
            return null;
        }

        const altitudeAmsl = Number(vehicleState.altitudeAmsl);
        const altitudeRelative = Number(vehicleState.altitudeRelative);
        const altitudeAboveTerrain = Number(vehicleState.altitudeAboveTerrain);
        const groundSpeed = Number(vehicleState.groundSpeed);
        const homeAltitudeAmsl = Number(vehicleState.homeAltitudeAmsl);
        const homeLatitude = Number(vehicleState.homeLatitude);
        const homeLongitude = Number(vehicleState.homeLongitude);
        const vehicleId = vehicleState.id !== undefined && vehicleState.id !== null
            ? String(vehicleState.id)
            : "active";

        return {
            id: vehicleId,
            latitude: clampLatitude(latitude),
            longitude: normalizeLongitude(longitude),
            heading: normalizeHeadingDegrees(vehicleState.heading),
            iconSource: toWebResourceUrl(vehicleState.iconSource),
            iconColor: normalizeVehicleIconColor(vehicleState.iconColor, vehicleId),
            armed: vehicleState.armed === true,
            flying: vehicleState.flying === true,
            altitudeAmsl: Number.isFinite(altitudeAmsl) ? altitudeAmsl : Number.NaN,
            altitudeRelative: Number.isFinite(altitudeRelative) ? altitudeRelative : Number.NaN,
            altitudeAboveTerrain: Number.isFinite(altitudeAboveTerrain) ? altitudeAboveTerrain : Number.NaN,
            groundSpeed: Number.isFinite(groundSpeed) ? groundSpeed : Number.NaN,
            homeAltitudeAmsl: Number.isFinite(homeAltitudeAmsl) ? homeAltitudeAmsl : Number.NaN,
            homeLatitude: Number.isFinite(homeLatitude) ? clampLatitude(homeLatitude) : Number.NaN,
            homeLongitude: Number.isFinite(homeLongitude) ? normalizeLongitude(homeLongitude) : Number.NaN,
            fixedWing: vehicleState.fixedWing === true,
            vtol: vehicleState.vtol === true
        };
    }

    function normalizeVehiclesState(vehicleStates, stabilize) {
        if (!Array.isArray(vehicleStates)) {
            return [];
        }

        const shouldStabilize = (stabilize !== false);
        const normalizedStates = [];
        for (const vehicleState of vehicleStates) {
            const normalized = normalizeVehicleState(vehicleState);
            if (normalized) {
                if (shouldStabilize) {
                    const stabilized = stabilizeVehicleRenderState(normalized);
                    if (stabilized) {
                        normalizedStates.push(stabilized);
                    }
                } else {
                    normalizedStates.push(normalized);
                }
            }
        }
        return normalizedStates;
    }

    function stabilizeVehicleRenderState(normalizedVehicleState) {
        if (!normalizedVehicleState) {
            return null;
        }

        const sampleTimestampMs = monotonicNowMs();
        const vehicleId = normalizedVehicleState.id || "active";
        const previousState = vehicleStableRenderStates.get(vehicleId);
        const groundSpeed = Number(normalizedVehicleState.groundSpeed);
        const stationary = !Number.isFinite(groundSpeed) || groundSpeed <= 1.0;
        const stampedState = Object.assign({}, normalizedVehicleState, {
            _renderStateTimestampMs: sampleTimestampMs
        });

        if (normalizedVehicleState.armed !== true && stationary && previousState) {
            const horizontalDriftMeters = greatCircleDistanceMeters(
                previousState.latitude,
                previousState.longitude,
                normalizedVehicleState.latitude,
                normalizedVehicleState.longitude
            );
            const previousRelativeAltitude = Number(previousState.altitudeRelative);
            const currentRelativeAltitude = Number(normalizedVehicleState.altitudeRelative);
            const previousAltitudeAboveTerrain = Number(previousState.altitudeAboveTerrain);
            const currentAltitudeAboveTerrain = Number(normalizedVehicleState.altitudeAboveTerrain);
            const verticalDriftMeters =
                Number.isFinite(previousRelativeAltitude) && Number.isFinite(currentRelativeAltitude)
                    ? Math.abs(currentRelativeAltitude - previousRelativeAltitude)
                    : (
                        Number.isFinite(previousAltitudeAboveTerrain) && Number.isFinite(currentAltitudeAboveTerrain)
                            ? Math.abs(currentAltitudeAboveTerrain - previousAltitudeAboveTerrain)
                            : 0.0
                    );

            if (Number.isFinite(horizontalDriftMeters) &&
                    horizontalDriftMeters <= DISARMED_POSITION_DEADBAND_METERS &&
                    verticalDriftMeters <= DISARMED_ALTITUDE_DEADBAND_METERS) {
                const stabilizedState = Object.assign({}, normalizedVehicleState, {
                    latitude: previousState.latitude,
                    longitude: previousState.longitude,
                    heading: Number.isFinite(previousState.heading)
                        ? previousState.heading
                        : normalizedVehicleState.heading,
                    altitudeAmsl: Number.isFinite(previousState.altitudeAmsl)
                        ? previousState.altitudeAmsl
                        : normalizedVehicleState.altitudeAmsl,
                    altitudeRelative: Number.isFinite(previousState.altitudeRelative)
                        ? previousState.altitudeRelative
                        : normalizedVehicleState.altitudeRelative,
                    altitudeAboveTerrain: Number.isFinite(previousState.altitudeAboveTerrain)
                        ? previousState.altitudeAboveTerrain
                        : normalizedVehicleState.altitudeAboveTerrain,
                    _renderStateTimestampMs: sampleTimestampMs
                });
                vehicleStableRenderStates.set(vehicleId, stabilizedState);
                return stabilizedState;
            }
        }

        if (!previousState) {
            vehicleStableRenderStates.set(vehicleId, stampedState);
            return stampedState;
        }

        const horizontalDistanceMeters = greatCircleDistanceMeters(
            previousState.latitude,
            previousState.longitude,
            normalizedVehicleState.latitude,
            normalizedVehicleState.longitude
        );
        if (Number.isFinite(horizontalDistanceMeters) &&
                horizontalDistanceMeters >= VEHICLE_INTERPOLATION_SNAP_DISTANCE_METERS) {
            vehicleStableRenderStates.set(vehicleId, stampedState);
            return stampedState;
        }

        const previousTimestampMs = Number(previousState._renderStateTimestampMs);
        const elapsedMs = Number.isFinite(previousTimestampMs)
            ? Math.max(1.0, sampleTimestampMs - previousTimestampMs)
            : adaptiveMarkerSmoothingWindowMs();
        const smoothingWindowMs = adaptiveMarkerSmoothingWindowMs();
        let alpha = clampValue(elapsedMs / smoothingWindowMs, VEHICLE_INTERPOLATION_MIN_ALPHA, 1.0);
        if (!Number.isFinite(alpha)) {
            alpha = 1.0;
        }

        if (alpha >= 0.999) {
            vehicleStableRenderStates.set(vehicleId, stampedState);
            return stampedState;
        }

        const previousLatitude = Number(previousState.latitude);
        const previousLongitude = Number(previousState.longitude);
        const previousHeading = Number(previousState.heading);
        const previousAltitudeAmsl = Number(previousState.altitudeAmsl);
        const previousAltitudeRelative = Number(previousState.altitudeRelative);
        const previousAltitudeAboveTerrain = Number(previousState.altitudeAboveTerrain);
        const previousHomeAltitudeAmsl = Number(previousState.homeAltitudeAmsl);

        const longitudeDelta = normalizeDeltaLongitude(
            normalizedVehicleState.longitude - previousLongitude
        );
        const headingDelta = normalizeDeltaLongitude(
            normalizedVehicleState.heading - previousHeading
        );

        const interpolatedState = Object.assign({}, normalizedVehicleState, {
            latitude: (Number.isFinite(previousLatitude) && Number.isFinite(normalizedVehicleState.latitude))
                ? clampLatitude(previousLatitude + ((normalizedVehicleState.latitude - previousLatitude) * alpha))
                : normalizedVehicleState.latitude,
            longitude: (Number.isFinite(previousLongitude) && Number.isFinite(normalizedVehicleState.longitude))
                ? normalizeLongitude(previousLongitude + (longitudeDelta * alpha))
                : normalizedVehicleState.longitude,
            heading: (Number.isFinite(previousHeading) && Number.isFinite(normalizedVehicleState.heading))
                ? normalizeHeadingDegrees(previousHeading + (headingDelta * alpha))
                : normalizedVehicleState.heading,
            altitudeAmsl: (Number.isFinite(previousAltitudeAmsl) && Number.isFinite(normalizedVehicleState.altitudeAmsl))
                ? (previousAltitudeAmsl + ((normalizedVehicleState.altitudeAmsl - previousAltitudeAmsl) * alpha))
                : normalizedVehicleState.altitudeAmsl,
            altitudeRelative: (Number.isFinite(previousAltitudeRelative) && Number.isFinite(normalizedVehicleState.altitudeRelative))
                ? (previousAltitudeRelative + ((normalizedVehicleState.altitudeRelative - previousAltitudeRelative) * alpha))
                : normalizedVehicleState.altitudeRelative,
            altitudeAboveTerrain: (Number.isFinite(previousAltitudeAboveTerrain) && Number.isFinite(normalizedVehicleState.altitudeAboveTerrain))
                ? (previousAltitudeAboveTerrain + ((normalizedVehicleState.altitudeAboveTerrain - previousAltitudeAboveTerrain) * alpha))
                : normalizedVehicleState.altitudeAboveTerrain,
            homeAltitudeAmsl: (Number.isFinite(previousHomeAltitudeAmsl) && Number.isFinite(normalizedVehicleState.homeAltitudeAmsl))
                ? (previousHomeAltitudeAmsl + ((normalizedVehicleState.homeAltitudeAmsl - previousHomeAltitudeAmsl) * alpha))
                : normalizedVehicleState.homeAltitudeAmsl,
            _renderStateTimestampMs: sampleTimestampMs
        });

        vehicleStableRenderStates.set(vehicleId, interpolatedState);
        return interpolatedState;
    }

    function normalizeVehicleCenterRequest(centerRequest) {
        if (centerRequest === undefined || centerRequest === null) {
            return null;
        }

        if (typeof centerRequest === "string" || typeof centerRequest === "number") {
            return {
                id: String(centerRequest),
                latitude: Number.NaN,
                longitude: Number.NaN,
                animate: true,
                durationMs: Number.NaN
            };
        }

        const id = centerRequest.id !== undefined && centerRequest.id !== null
            ? String(centerRequest.id)
            : "";
        const latitude = Number(centerRequest.latitude);
        const longitude = Number(centerRequest.longitude);
        const animate = centerRequest.animate === false ? false : true;
        const durationMs = Number(centerRequest.durationMs);

        return {
            id: id,
            latitude: Number.isFinite(latitude) ? clampLatitude(latitude) : Number.NaN,
            longitude: Number.isFinite(longitude) ? normalizeLongitude(longitude) : Number.NaN,
            animate: animate,
            durationMs: Number.isFinite(durationMs) && durationMs >= 0
                ? durationMs
                : Number.NaN
        };
    }

    function findVehicleStateById(vehicleStates, vehicleId) {
        if (!Array.isArray(vehicleStates) || !vehicleId) {
            return null;
        }

        const targetId = String(vehicleId);
        for (const vehicleState of vehicleStates) {
            if (!vehicleState) {
                continue;
            }
            if (String(vehicleState.id || "") === targetId) {
                return vehicleState;
            }
        }
        return null;
    }

    function centerMapOnCoordinate(latitude, longitude, animate, durationMs) {
        if (!map || !mapLoaded) {
            return false;
        }
        if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
            return false;
        }

        const zoom = Number.isFinite(map.getZoom()) ? map.getZoom() : defaultMapViewState.zoom;
        const pitch = Number.isFinite(map.getPitch()) ? map.getPitch() : DEFAULT_PITCH_DEGREES;
        const bearing = Number.isFinite(map.getBearing()) ? map.getBearing() : DEFAULT_BEARING_DEGREES;

        const targetOptions = {
            center: [normalizeLongitude(longitude), clampLatitude(latitude)],
            zoom: zoom,
            pitch: clampValue(
                pitch,
                CUSTOM_ROTATE_MIN_PITCH,
                Math.min(CUSTOM_ROTATE_MAX_PITCH, currentMaxPitch(zoom))
            ),
            bearing: bearing
        };

        suppressInteractionTrackingTemporarily(
            animate === true
                ? PROGRAMMATIC_EASE_MOVE_EVENT_SUPPRESS_MS
                : PROGRAMMATIC_MOVE_EVENT_SUPPRESS_MS
        );
        isApplyingExternalMapView = true;
        try {
            syncMapPitchBudgetForZoom(targetOptions.zoom);
            if (animate === true && typeof map.easeTo === "function") {
                map.easeTo({
                    center: targetOptions.center,
                    zoom: targetOptions.zoom,
                    pitch: targetOptions.pitch,
                    bearing: targetOptions.bearing,
                    duration: Number.isFinite(durationMs) ? Math.max(0, Math.round(durationMs)) : 420,
                    easing: function (t) { return t; },
                    essential: true
                });
            } else {
                map.jumpTo(targetOptions);
            }
        } finally {
            isApplyingExternalMapView = false;
        }

        requestSceneRepaint();
        return true;
    }

    function centerOnVehicle(centerRequest) {
        const normalizedRequest = normalizeVehicleCenterRequest(centerRequest);
        if (!normalizedRequest) {
            return false;
        }

        pendingCenterOnVehicleRequest = normalizedRequest;
        if (!map || !mapLoaded) {
            return false;
        }

        const normalizedStates = normalizeVehiclesState(
            window.__qgcVehiclesState ||
            pendingVehicleState ||
            (window.__qgcVehicleState ? [window.__qgcVehicleState] : [])
        );

        let focusLatitude = normalizedRequest.latitude;
        let focusLongitude = normalizedRequest.longitude;
        let targetVehicleId = normalizedRequest.id ? String(normalizedRequest.id) : "";

        if (normalizedRequest.id) {
            const matchedState = findVehicleStateById(normalizedStates, normalizedRequest.id);
            if (matchedState) {
                focusLatitude = matchedState.latitude;
                focusLongitude = matchedState.longitude;
                targetVehicleId = matchedState.id ? String(matchedState.id) : targetVehicleId;
            }
        }

        if (!Number.isFinite(focusLatitude) || !Number.isFinite(focusLongitude)) {
            const fallbackState = normalizedStates.length > 0 ? normalizedStates[0] : null;
            if (fallbackState) {
                focusLatitude = fallbackState.latitude;
                focusLongitude = fallbackState.longitude;
                if (!targetVehicleId && fallbackState.id) {
                    targetVehicleId = String(fallbackState.id);
                }
            }
        }

        if (!Number.isFinite(focusLatitude) || !Number.isFinite(focusLongitude)) {
            return false;
        }

        const centered = centerMapOnCoordinate(
            focusLatitude,
            focusLongitude,
            normalizedRequest.animate === true,
            normalizedRequest.durationMs
        );
        if (centered) {
            pendingCenterOnVehicleRequest = null;
            if (targetVehicleId) {
                followVehicleId = targetVehicleId;
            }
        }
        return centered;
    }

    function isVehicleStateWithinViewport(vehicleState, viewportMarginPx) {
        if (!map || !mapLoaded || !vehicleState) {
            return true;
        }

        const latitude = Number(vehicleState.latitude);
        const longitude = Number(vehicleState.longitude);
        if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
            return true;
        }

        let projectedPoint = null;
        try {
            projectedPoint = map.project([longitude, latitude]);
        } catch (projectionError) {
            return true;
        }

        if (!projectedPoint ||
                !Number.isFinite(Number(projectedPoint.x)) ||
                !Number.isFinite(Number(projectedPoint.y))) {
            return true;
        }

        const canvas = map.getCanvas();
        const canvasWidth = canvas
            ? Number.isFinite(Number(canvas.clientWidth)) && Number(canvas.clientWidth) > 0
                ? Number(canvas.clientWidth)
                : Number(canvas.width)
            : Number.NaN;
        const canvasHeight = canvas
            ? Number.isFinite(Number(canvas.clientHeight)) && Number(canvas.clientHeight) > 0
                ? Number(canvas.clientHeight)
                : Number(canvas.height)
            : Number.NaN;

        if (!Number.isFinite(canvasWidth) || !Number.isFinite(canvasHeight) ||
                canvasWidth <= 0 || canvasHeight <= 0) {
            return true;
        }

        const maxMargin = Math.max(0, (Math.min(canvasWidth, canvasHeight) * 0.33));
        const margin = clampValue(Number(viewportMarginPx), 0, maxMargin);
        const x = Number(projectedPoint.x);
        const y = Number(projectedPoint.y);
        const withinViewportBounds = x >= margin &&
            x <= (canvasWidth - margin) &&
            y >= margin &&
            y <= (canvasHeight - margin);
        if (!withinViewportBounds) {
            return false;
        }

        const centerX = canvasWidth * 0.5;
        const centerY = canvasHeight * 0.5;
        const maxCenterOffsetX = Math.max(40, canvasWidth * AUTO_PAN_CENTER_DEADBAND_X_RATIO);
        const maxCenterOffsetY = Math.max(28, canvasHeight * AUTO_PAN_CENTER_DEADBAND_Y_RATIO);
        return Math.abs(x - centerX) <= maxCenterOffsetX &&
            Math.abs(y - centerY) <= maxCenterOffsetY;
    }

    function isAutomaticCameraControlSuppressed(suppressUntilMs) {
        const nowMs = Date.now();
        if (Number.isFinite(Number(suppressUntilMs)) && nowMs < Number(suppressUntilMs)) {
            return true;
        }
        if (map && typeof map.isMoving === "function" && map.isMoving()) {
            return true;
        }
        return false;
    }

    function shouldRefreshFollowCamera(nowMs, vehicleState) {
        if (!vehicleState) {
            return false;
        }
        const qualityProfile = currentQualityProfile();
        if (isAutomaticCameraControlSuppressed(followTrackingSuppressUntilMs)) {
            return false;
        }
        if ((nowMs - lastFollowCameraUpdateMs) < qualityProfile.followCameraIntervalMs) {
            return false;
        }
        return !isVehicleStateWithinViewport(vehicleState, qualityProfile.followViewportMarginPx);
    }

    function shouldRefreshAutoPanCamera(nowMs, vehicleState) {
        if (!vehicleState) {
            return false;
        }
        const qualityProfile = currentQualityProfile();
        if (isAutomaticCameraControlSuppressed(autoPanTrackingSuppressUntilMs)) {
            return false;
        }
        if ((nowMs - lastAutoPanCameraUpdateMs) < qualityProfile.autoPanCameraIntervalMs) {
            return false;
        }
        return !isVehicleStateWithinViewport(vehicleState, qualityProfile.autoPanViewportMarginPx);
    }

    function resolveVehicleAltitudeMetrics(normalizedVehicleState) {
        if (!normalizedVehicleState) {
            return {
                aglMeters: 0.0,
                amslMeters: Number.NaN,
                relativeMeters: Number.NaN,
                homeAmslMeters: Number.NaN,
                terrainAmslMeters: Number.NaN,
                visualHomeAmslMeters: Number.NaN,
                source: "fallback_zero"
            };
        }

        const hasRelative = Number.isFinite(normalizedVehicleState.altitudeRelative);
        const hasHome = Number.isFinite(normalizedVehicleState.homeAltitudeAmsl);
        const hasHomeCoordinate =
            Number.isFinite(normalizedVehicleState.homeLatitude) &&
            Number.isFinite(normalizedVehicleState.homeLongitude);
        const currentTerrainAmsl = (elevationEnabled === true)
            ? sampleTerrainAltitudeAmsl(
                normalizedVehicleState.longitude,
                normalizedVehicleState.latitude,
                false
            )
            : Number.NaN;
        const homeTerrainAmsl = (elevationEnabled === true && hasHomeCoordinate)
            ? sampleTerrainAltitudeAmsl(
                normalizedVehicleState.homeLongitude,
                normalizedVehicleState.homeLatitude,
                false
            )
            : Number.NaN;

        if (elevationEnabled !== true) {
            const hasAmsl = Number.isFinite(normalizedVehicleState.altitudeAmsl);
            const hasReportedAgl = Number.isFinite(normalizedVehicleState.altitudeAboveTerrain);
            const resolvedRelative = hasRelative
                ? normalizedVehicleState.altitudeRelative
                : (
                    hasAmsl && hasHome
                        ? (normalizedVehicleState.altitudeAmsl - normalizedVehicleState.homeAltitudeAmsl)
                        : (hasReportedAgl ? normalizedVehicleState.altitudeAboveTerrain : Number.NaN)
                );
            const resolvedAmsl = Number.isFinite(resolvedRelative) && hasHome
                ? (normalizedVehicleState.homeAltitudeAmsl + resolvedRelative)
                : (hasAmsl ? normalizedVehicleState.altitudeAmsl : Number.NaN);
            const flatAglMeters = Number.isFinite(resolvedRelative)
                ? Math.max(0.0, resolvedRelative)
                : 0.0;

            return {
                aglMeters: flatAglMeters,
                amslMeters: Number.isFinite(resolvedAmsl) ? resolvedAmsl : Number.NaN,
                relativeMeters: Number.isFinite(resolvedRelative) ? resolvedRelative : Number.NaN,
                homeAmslMeters: hasHome ? normalizedVehicleState.homeAltitudeAmsl : Number.NaN,
                terrainAmslMeters: hasHome ? normalizedVehicleState.homeAltitudeAmsl : Number.NaN,
                visualHomeAmslMeters: hasHome ? normalizedVehicleState.homeAltitudeAmsl : Number.NaN,
                terrainHomeDeltaMeters: 0.0,
                source: "flat_relative_home"
            };
        }

        if (elevationEnabled === true &&
                hasRelative &&
                Number.isFinite(currentTerrainAmsl) &&
                Number.isFinite(homeTerrainAmsl)) {
            const terrainHomeDeltaMeters = currentTerrainAmsl - homeTerrainAmsl;
            const aglMeters = Math.max(
                0.0,
                normalizedVehicleState.altitudeRelative - terrainHomeDeltaMeters
            );
            const renderAmslMeters = homeTerrainAmsl + normalizedVehicleState.altitudeRelative;
            return {
                aglMeters: aglMeters,
                amslMeters: renderAmslMeters,
                relativeMeters: normalizedVehicleState.altitudeRelative,
                homeAmslMeters: hasHome ? normalizedVehicleState.homeAltitudeAmsl : homeTerrainAmsl,
                terrainAmslMeters: currentTerrainAmsl,
                terrainHomeDeltaMeters: terrainHomeDeltaMeters,
                visualHomeAmslMeters: homeTerrainAmsl,
                source: "relative_home_terrain"
            };
        }

        const resolver = window.__qgcAltitudeResolver;
        if (resolver && typeof resolver.resolveAltitudeMetrics === "function") {
            const resolved = resolver.resolveAltitudeMetrics({
                altitudeAmsl: normalizedVehicleState.altitudeAmsl,
                altitudeRelative: normalizedVehicleState.altitudeRelative,
                homeAltitudeAmsl: normalizedVehicleState.homeAltitudeAmsl,
                altitudeAboveTerrain: normalizedVehicleState.altitudeAboveTerrain
            });
            if (resolved && Number.isFinite(Number(resolved.aglMeters))) {
                resolved.visualHomeAmslMeters = Number.NaN;
                return resolved;
            }
        }

        const hasAmsl = Number.isFinite(normalizedVehicleState.altitudeAmsl);
        const hasReportedAgl = Number.isFinite(normalizedVehicleState.altitudeAboveTerrain);
        const amslFromRelative = (hasRelative && hasHome)
            ? (normalizedVehicleState.homeAltitudeAmsl + normalizedVehicleState.altitudeRelative)
            : Number.NaN;
        const resolvedAmsl = hasAmsl ? normalizedVehicleState.altitudeAmsl : amslFromRelative;
        const resolvedRelative = hasRelative
            ? normalizedVehicleState.altitudeRelative
            : (
                Number.isFinite(resolvedAmsl) && hasHome
                    ? (resolvedAmsl - normalizedVehicleState.homeAltitudeAmsl)
                    : Number.NaN
            );

        let aglMeters = Number.NaN;
        let source = "unknown";
        if (hasReportedAgl) {
            aglMeters = normalizedVehicleState.altitudeAboveTerrain;
            source = "reported_agl";
        } else if (hasRelative) {
            aglMeters = normalizedVehicleState.altitudeRelative;
            source = "relative";
        } else if (hasAmsl && hasHome) {
            aglMeters = normalizedVehicleState.altitudeAmsl - normalizedVehicleState.homeAltitudeAmsl;
            source = "amsl_home";
        } else {
            aglMeters = 0.0;
            source = "fallback_zero";
        }

        const terrainAmslMeters = Number.isFinite(resolvedAmsl) && Number.isFinite(aglMeters)
            ? (resolvedAmsl - aglMeters)
            : (hasHome && Number.isFinite(resolvedRelative) && Number.isFinite(aglMeters)
                ? ((normalizedVehicleState.homeAltitudeAmsl + resolvedRelative) - aglMeters)
                : Number.NaN);

        return {
            aglMeters: Math.max(0.0, aglMeters),
            amslMeters: Number.isFinite(resolvedAmsl) ? resolvedAmsl : Number.NaN,
            relativeMeters: Number.isFinite(resolvedRelative) ? resolvedRelative : Number.NaN,
            homeAmslMeters: hasHome ? normalizedVehicleState.homeAltitudeAmsl : Number.NaN,
            terrainAmslMeters: terrainAmslMeters,
            visualHomeAmslMeters: Number.NaN,
            terrainHomeDeltaMeters: Number.isFinite(terrainAmslMeters) && hasHome
                ? (terrainAmslMeters - normalizedVehicleState.homeAltitudeAmsl)
                : Number.NaN,
            source: source
        };
    }

    function resolveVehicleAltitudeAboveGround(normalizedVehicleState) {
        const metrics = resolveVehicleAltitudeMetrics(normalizedVehicleState);
        return Number.isFinite(metrics.aglMeters) ? metrics.aglMeters : 0.0;
    }

    function normalizeMissionWaypoint(rawWaypoint) {
        if (!rawWaypoint) {
            return null;
        }

        const latitude = Number(rawWaypoint.latitude);
        const longitude = Number(rawWaypoint.longitude);
        const altitudeAmsl = Number(
            rawWaypoint.altitudeAmsl !== undefined ? rawWaypoint.altitudeAmsl : rawWaypoint.altitudeAMSL_m
        );
        const routeAltitudeAmsl = Number(
            rawWaypoint.routeAltitudeAmsl !== undefined ? rawWaypoint.routeAltitudeAmsl : altitudeAmsl
        );
        const displayAltitudeAmsl = Number(
            rawWaypoint.displayAltitudeAmsl !== undefined ? rawWaypoint.displayAltitudeAmsl : altitudeAmsl
        );
        const rawGroundAltitudeAmsl = Number(
            rawWaypoint.groundAltitudeAmsl !== undefined ? rawWaypoint.groundAltitudeAmsl : rawWaypoint.groundAMSL_m
        );
        const groundAltitudeAmsl = Number.isFinite(rawGroundAltitudeAmsl) ? rawGroundAltitudeAmsl : Number.NaN;
        const inputAltitudeMeters = Number(
            rawWaypoint.altitudeInputMeters !== undefined ? rawWaypoint.altitudeInputMeters : rawWaypoint.inputAltitudeMeters
        );
        const routeInputAltitudeMeters = Number(
            rawWaypoint.routeInputAltitudeMeters !== undefined ? rawWaypoint.routeInputAltitudeMeters : routeAltitudeAmsl
        );
        if (!Number.isFinite(latitude) ||
                !Number.isFinite(longitude) ||
                !Number.isFinite(altitudeAmsl)) {
            return null;
        }

        const rawFrameType = rawWaypoint.frameType !== undefined && rawWaypoint.frameType !== null
            ? String(rawWaypoint.frameType).toUpperCase()
            : "AMSL";
        const frameType = rawFrameType === "RELATIVE" || rawFrameType === "AGL"
            ? rawFrameType
            : "AMSL";
        const rawRouteFrameType = rawWaypoint.routeFrameType !== undefined && rawWaypoint.routeFrameType !== null
            ? String(rawWaypoint.routeFrameType).toUpperCase()
            : rawFrameType;
        const routeFrameType = rawRouteFrameType === "RELATIVE" || rawRouteFrameType === "AGL"
            ? rawRouteFrameType
            : "AMSL";

        return {
            visualIndex: Number.isFinite(Number(rawWaypoint.visualIndex)) ? Number(rawWaypoint.visualIndex) : 0,
            sequenceNumber: Number.isFinite(Number(rawWaypoint.sequenceNumber)) ? Number(rawWaypoint.sequenceNumber) : 0,
            label: rawWaypoint.label !== undefined && rawWaypoint.label !== null ? String(rawWaypoint.label) : "",
            frameType: frameType,
            validTerrain: rawWaypoint.validTerrain === true,
            syntheticReturnHome: rawWaypoint.syntheticReturnHome === true,
            hideMarker: rawWaypoint.hideMarker === true,
            landCommand: rawWaypoint.landCommand === true,
            suppressVerticalLine: rawWaypoint.suppressVerticalLine === true,
            latitude: clampLatitude(latitude),
            longitude: normalizeLongitude(longitude),
            inputAltitudeMeters: Number.isFinite(inputAltitudeMeters) ? inputAltitudeMeters : Number.NaN,
            routeInputAltitudeMeters: Number.isFinite(routeInputAltitudeMeters) ? routeInputAltitudeMeters : Number.NaN,
            altitudeAmsl: altitudeAmsl,
            routeAltitudeAmsl: Number.isFinite(routeAltitudeAmsl) ? routeAltitudeAmsl : altitudeAmsl,
            routeFrameType: routeFrameType,
            displayAltitudeAmsl: Number.isFinite(displayAltitudeAmsl) ? displayAltitudeAmsl : altitudeAmsl,
            groundAltitudeAmsl: groundAltitudeAmsl
        };
    }

    function normalizeFixedWingLandingPattern(rawPattern) {
        if (!rawPattern || String(rawPattern.type) !== "fwLandingPattern") {
            return null;
        }

        const finalApproachLatitude = Number(rawPattern.finalApproachLatitude);
        const finalApproachLongitude = Number(rawPattern.finalApproachLongitude);
        const slopeStartLatitude = Number(rawPattern.slopeStartLatitude);
        const slopeStartLongitude = Number(rawPattern.slopeStartLongitude);
        const landingLatitude = Number(rawPattern.landingLatitude);
        const landingLongitude = Number(rawPattern.landingLongitude);
        const finalApproachAltitudeAmsl = Number(rawPattern.finalApproachAltitudeAmsl);
        const slopeStartAltitudeAmsl = Number(rawPattern.slopeStartAltitudeAmsl);
        const landingAltitudeAmsl = Number(rawPattern.landingAltitudeAmsl);
        const loiterRadiusMeters = Number(rawPattern.loiterRadiusMeters);
        const glideSlopeDegrees = Number(rawPattern.glideSlopeDegrees);
        if (!Number.isFinite(finalApproachLatitude) ||
                !Number.isFinite(finalApproachLongitude) ||
                !Number.isFinite(slopeStartLatitude) ||
                !Number.isFinite(slopeStartLongitude) ||
                !Number.isFinite(landingLatitude) ||
                !Number.isFinite(landingLongitude) ||
                !Number.isFinite(finalApproachAltitudeAmsl) ||
                !Number.isFinite(slopeStartAltitudeAmsl) ||
                !Number.isFinite(landingAltitudeAmsl) ||
                !Number.isFinite(loiterRadiusMeters) ||
                loiterRadiusMeters <= 0) {
            return null;
        }

        return {
            type: "fwLandingPattern",
            visualIndex: Number.isFinite(Number(rawPattern.visualIndex)) ? Number(rawPattern.visualIndex) : -1,
            sequenceNumber: Number.isFinite(Number(rawPattern.sequenceNumber)) ? Number(rawPattern.sequenceNumber) : -1,
            label: rawPattern.label !== undefined && rawPattern.label !== null ? String(rawPattern.label) : "",
            useLoiterToAlt: rawPattern.useLoiterToAlt === true,
            loiterClockwise: rawPattern.loiterClockwise === true,
            loiterRadiusMeters: loiterRadiusMeters,
            glideSlopeDegrees: Number.isFinite(glideSlopeDegrees) ? glideSlopeDegrees : Number.NaN,
            finalApproachLatitude: clampLatitude(finalApproachLatitude),
            finalApproachLongitude: normalizeLongitude(finalApproachLongitude),
            finalApproachAltitudeAmsl: finalApproachAltitudeAmsl,
            slopeStartLatitude: clampLatitude(slopeStartLatitude),
            slopeStartLongitude: normalizeLongitude(slopeStartLongitude),
            slopeStartAltitudeAmsl: slopeStartAltitudeAmsl,
            landingLatitude: clampLatitude(landingLatitude),
            landingLongitude: normalizeLongitude(landingLongitude),
            landingAltitudeAmsl: landingAltitudeAmsl
        };
    }

    function normalizeMissionDirectionArrow(rawDirectionArrow) {
        if (!rawDirectionArrow) {
            return null;
        }

        const coord1Latitude = Number(rawDirectionArrow.coord1Latitude);
        const coord1Longitude = Number(rawDirectionArrow.coord1Longitude);
        const coord2Latitude = Number(rawDirectionArrow.coord2Latitude);
        const coord2Longitude = Number(rawDirectionArrow.coord2Longitude);
        if (!Number.isFinite(coord1Latitude) ||
                !Number.isFinite(coord1Longitude) ||
                !Number.isFinite(coord2Latitude) ||
                !Number.isFinite(coord2Longitude)) {
            return null;
        }

        const coord1AltitudeAmsl = Number(rawDirectionArrow.coord1AltitudeAmsl);
        const coord2AltitudeAmsl = Number(rawDirectionArrow.coord2AltitudeAmsl);

        return {
            coord1Latitude: clampLatitude(coord1Latitude),
            coord1Longitude: normalizeLongitude(coord1Longitude),
            coord2Latitude: clampLatitude(coord2Latitude),
            coord2Longitude: normalizeLongitude(coord2Longitude),
            coord1AltitudeAmsl: Number.isFinite(coord1AltitudeAmsl) ? coord1AltitudeAmsl : Number.NaN,
            coord2AltitudeAmsl: Number.isFinite(coord2AltitudeAmsl) ? coord2AltitudeAmsl : Number.NaN
        };
    }

    function normalizeMissionData(missionData) {
        if (!missionData || !Array.isArray(missionData.waypoints)) {
            return {
                vehicleId: missionData && missionData.vehicleId !== undefined && missionData.vehicleId !== null
                    ? String(missionData.vehicleId)
                    : "mission",
                altitudeBiasMeters: 0.0,
                homeAltitudeAmsl: Number.NaN,
                homeLatitude: Number.NaN,
                homeLongitude: Number.NaN,
                waypoints: [],
                directionArrows: [],
                landingPatterns: []
            };
        }

        const waypoints = [];
        const directionArrows = [];
        const landingPatterns = [];
        for (const rawWaypoint of missionData.waypoints) {
            const normalizedWaypoint = normalizeMissionWaypoint(rawWaypoint);
            if (normalizedWaypoint) {
                waypoints.push(normalizedWaypoint);
            }
        }
        if (Array.isArray(missionData.directionArrows)) {
            for (const rawDirectionArrow of missionData.directionArrows) {
                const normalizedDirectionArrow = normalizeMissionDirectionArrow(rawDirectionArrow);
                if (normalizedDirectionArrow) {
                    directionArrows.push(normalizedDirectionArrow);
                }
            }
        }
        if (Array.isArray(missionData.landingPatterns)) {
            for (const rawPattern of missionData.landingPatterns) {
                const normalizedPattern = normalizeFixedWingLandingPattern(rawPattern);
                if (normalizedPattern) {
                    landingPatterns.push(normalizedPattern);
                }
            }
        }

        return {
            vehicleId: missionData.vehicleId !== undefined && missionData.vehicleId !== null
                ? String(missionData.vehicleId)
                : "mission",
            altitudeBiasMeters: Number.isFinite(Number(missionData.altitudeBiasMeters)) ? Number(missionData.altitudeBiasMeters) : 0.0,
            homeAltitudeAmsl: Number.isFinite(Number(missionData.homeAltitudeAmsl)) ? Number(missionData.homeAltitudeAmsl) : Number.NaN,
            homeLatitude: Number.isFinite(Number(missionData.homeLatitude)) ? clampLatitude(Number(missionData.homeLatitude)) : Number.NaN,
            homeLongitude: Number.isFinite(Number(missionData.homeLongitude)) ? normalizeLongitude(Number(missionData.homeLongitude)) : Number.NaN,
            waypoints: waypoints,
            directionArrows: directionArrows,
            landingPatterns: landingPatterns
        };
    }

    function normalizeMissionsData(missionsData) {
        if (!Array.isArray(missionsData)) {
            return [];
        }

        const normalizedMissions = [];
        for (const missionData of missionsData) {
            const normalized = normalizeMissionData(missionData);
            if (normalized) {
                normalizedMissions.push(normalized);
            }
        }
        return normalizedMissions;
    }

    function formatMeters(value, decimals) {
        const safeDecimals = Number.isFinite(decimals) ? decimals : 1;
        if (!Number.isFinite(value)) {
            return "--";
        }
        return value.toFixed(safeDecimals);
    }

    function sampleTerrainAltitudeAmsl(longitude, latitude, exaggerated) {
        if (!map || !mapLoaded || typeof map.queryTerrainElevation !== "function") {
            return Number.NaN;
        }

        try {
            const value = map.queryTerrainElevation([longitude, latitude], {
                exaggerated: exaggerated === true
            });
            return Number.isFinite(value) ? Number(value) : Number.NaN;
        } catch (error) {
            return Number.NaN;
        }
    }

    function sceneRenderAltitudeMeters(altitudeAmsl, homeAltitudeAmsl) {
        if (!Number.isFinite(altitudeAmsl)) {
            return Number.NaN;
        }
        if (elevationEnabled === true) {
            return altitudeAmsl;
        }
        const baselineAmsl = Number.isFinite(homeAltitudeAmsl) ? homeAltitudeAmsl : 0.0;
        return altitudeAmsl - baselineAmsl;
    }

    function missionVisualHomeAltitudeAmsl(missionData) {
        if (elevationEnabled !== true || !missionData) {
            return Number.NaN;
        }

        const homeLatitude = Number(missionData.homeLatitude);
        const homeLongitude = Number(missionData.homeLongitude);
        if (!Number.isFinite(homeLatitude) || !Number.isFinite(homeLongitude)) {
            return Number.NaN;
        }

        return sampleTerrainAltitudeAmsl(homeLongitude, homeLatitude, false);
    }

    function resolveMissionLogicalRenderAltitudeAmsl(logicalAltitudeAmsl, missionHomeAltitudeAmsl, missionVisualHomeAmsl, frameType, inputAltitudeMeters, syntheticReturnHome) {
        if (!Number.isFinite(logicalAltitudeAmsl)) {
            return Number.NaN;
        }

        if (elevationEnabled !== true) {
            return logicalAltitudeAmsl;
        }

        const effectiveFrameType = frameType ? String(frameType).toUpperCase() : "AMSL";
        const hasLogicalHome = Number.isFinite(missionHomeAltitudeAmsl);
        const hasVisualHome = Number.isFinite(missionVisualHomeAmsl);

        if ((effectiveFrameType === "RELATIVE" || syntheticReturnHome === true) && hasLogicalHome && hasVisualHome) {
            const relativeMeters = Number.isFinite(inputAltitudeMeters)
                ? inputAltitudeMeters
                : (logicalAltitudeAmsl - missionHomeAltitudeAmsl);
            if (Number.isFinite(relativeMeters)) {
                return missionVisualHomeAmsl + relativeMeters;
            }
        }

        return logicalAltitudeAmsl;
    }

    function resolveGroundAltitudeAmsl(waypoint, homeAltitudeAmsl) {
        const missionGroundAmsl = Number.isFinite(waypoint.groundAltitudeAmsl)
            ? Number(waypoint.groundAltitudeAmsl)
            : Number.NaN;
        const terrainRawAmsl = sampleTerrainAltitudeAmsl(waypoint.longitude, waypoint.latitude, false);
        const terrainRenderedAmsl = TERRAIN_EXAGGERATION !== 1.0
            ? sampleTerrainAltitudeAmsl(waypoint.longitude, waypoint.latitude, true)
            : terrainRawAmsl;

        let logicalGroundAmsl = Number.NaN;
        let validTerrain = false;

        if (waypoint.validTerrain === true && Number.isFinite(missionGroundAmsl)) {
            logicalGroundAmsl = missionGroundAmsl;
            validTerrain = true;
        } else if (Number.isFinite(terrainRawAmsl)) {
            logicalGroundAmsl = terrainRawAmsl;
            validTerrain = true;
        } else if (Number.isFinite(homeAltitudeAmsl)) {
            logicalGroundAmsl = homeAltitudeAmsl;
        } else {
            logicalGroundAmsl = 0.0;
        }

        const renderedGroundAmsl = Number.isFinite(terrainRenderedAmsl) && elevationEnabled === true
            ? terrainRenderedAmsl
            : sceneRenderAltitudeMeters(logicalGroundAmsl, homeAltitudeAmsl);

        return {
            groundAltitudeAmsl: logicalGroundAmsl,
            groundRenderAltitudeAmsl: renderedGroundAmsl,
            validTerrain: validTerrain
        };
    }

    function resolveWaypointRelativeAltitudeMeters(waypoint, homeAltitudeAmsl) {
        const displayAltitudeAmsl = Number.isFinite(waypoint.displayAltitudeAmsl)
            ? waypoint.displayAltitudeAmsl
            : waypoint.altitudeAmsl;
        if (waypoint && waypoint.frameType === "AGL") {
            if (Number.isFinite(waypoint.inputAltitudeMeters)) {
                return waypoint.inputAltitudeMeters;
            }
            if (Number.isFinite(displayAltitudeAmsl) && Number.isFinite(waypoint.groundAltitudeAmsl)) {
                return displayAltitudeAmsl - waypoint.groundAltitudeAmsl;
            }
        }
        if (waypoint && waypoint.frameType === "RELATIVE") {
            if (Number.isFinite(waypoint.inputAltitudeMeters)) {
                return waypoint.inputAltitudeMeters;
            }
            if (Number.isFinite(displayAltitudeAmsl) && Number.isFinite(homeAltitudeAmsl)) {
                return displayAltitudeAmsl - homeAltitudeAmsl;
            }
        }
        if (waypoint && waypoint.frameType === "AMSL") {
            if (Number.isFinite(displayAltitudeAmsl)) {
                return displayAltitudeAmsl;
            }
            if (Number.isFinite(waypoint.inputAltitudeMeters)) {
                return waypoint.inputAltitudeMeters;
            }
        }
        if (Number.isFinite(displayAltitudeAmsl)) {
            return displayAltitudeAmsl;
        }
        if (Number.isFinite(waypoint.inputAltitudeMeters)) {
            return waypoint.inputAltitudeMeters;
        }
        return Number.NaN;
    }

    function missionDebugText(waypoint, homeAltitudeAmsl) {
        const seqText = Number.isFinite(waypoint.sequenceNumber)
            ? String(Math.round(waypoint.sequenceNumber))
            : (waypoint.label && waypoint.label.length > 0 ? waypoint.label : "?");
        const relativeAltitude = resolveWaypointRelativeAltitudeMeters(waypoint, homeAltitudeAmsl);
        const relativeAltitudeText = formatMeters(relativeAltitude, 1);
        return [
            "WP " + seqText,
            (relativeAltitudeText === "--" ? relativeAltitudeText : (relativeAltitudeText + "m"))
        ].join("\n");
    }

    function createMissionDebugMarkerElement(text) {
        const element = document.createElement("div");
        element.className = "qgc-waypoint-label";
        element.style.pointerEvents = "none";
        element.dataset.qgcLodHidden = "0";

        element.textContent = text;

        return element;
    }

    function createMissionDirectionMarkerElement() {
        const element = document.createElement("div");
        element.className = "qgc-mission-direction-arrow";
        element.style.pointerEvents = "none";

        const svgNS = "http://www.w3.org/2000/svg";
        const svg = document.createElementNS(svgNS, "svg");
        svg.setAttribute("viewBox", "0 0 24 24");
        svg.setAttribute("width", "22");
        svg.setAttribute("height", "22");
        svg.classList.add("qgc-mission-direction-cone");

        const coneBody = document.createElementNS(svgNS, "path");
        coneBody.setAttribute("d", "M12 2 L17.4 16.2 L6.6 16.2 Z");
        coneBody.setAttribute("fill", MISSION_DIRECTION_ARROW_COLOR);
        coneBody.setAttribute("fill-opacity", "0.96");

        const coneHighlight = document.createElementNS(svgNS, "path");
        coneHighlight.setAttribute("d", "M12 3.6 L14.7 15.3 L12 15.3 Z");
        coneHighlight.setAttribute("fill", "#ffffff");
        coneHighlight.setAttribute("fill-opacity", "0.45");

        const coneBase = document.createElementNS(svgNS, "ellipse");
        coneBase.setAttribute("cx", "12");
        coneBase.setAttribute("cy", "16.7");
        coneBase.setAttribute("rx", "5.3");
        coneBase.setAttribute("ry", "1.9");
        coneBase.setAttribute("fill", MISSION_DIRECTION_ARROW_COLOR);
        coneBase.setAttribute("fill-opacity", "0.82");

        const coneRim = document.createElementNS(svgNS, "ellipse");
        coneRim.setAttribute("cx", "12");
        coneRim.setAttribute("cy", "16.7");
        coneRim.setAttribute("rx", "5.1");
        coneRim.setAttribute("ry", "1.6");
        coneRim.setAttribute("fill", "none");
        coneRim.setAttribute("stroke", "rgba(255,255,255,0.75)");
        coneRim.setAttribute("stroke-width", "0.45");

        svg.appendChild(coneBody);
        svg.appendChild(coneHighlight);
        svg.appendChild(coneBase);
        svg.appendChild(coneRim);
        element.appendChild(svg);

        return element;
    }

    function clearMissionDebugMarkers() {
        for (const marker of missionDebugMarkers) {
            if (marker && typeof marker.remove === "function") {
                marker.remove();
            }
        }
        missionDebugMarkers = [];
        missionDebugMarkerStates = [];
        lastMissionLabelLayoutMs = 0;

        if (map && mapLoaded) {
            const missionLabelSource = map.getSource(MISSION_LABEL_SOURCE_ID);
            if (missionLabelSource && typeof missionLabelSource.setData === "function") {
                missionLabelSource.setData({
                    type: "FeatureCollection",
                    features: []
                });
            }
        }
    }

    function clearMissionDirectionMarkers() {
        for (const marker of missionDirectionMarkers) {
            if (marker && typeof marker.remove === "function") {
                marker.remove();
            }
        }
        missionDirectionMarkers = [];

        if (map && mapLoaded) {
            const missionDirectionSource = map.getSource(MISSION_DIRECTION_SOURCE_ID);
            if (missionDirectionSource && typeof missionDirectionSource.setData === "function") {
                missionDirectionSource.setData({
                    type: "FeatureCollection",
                    features: []
                });
            }
        }
    }

    function missionLabelStepForZoom(zoom) {
        const safeZoom = Number.isFinite(Number(zoom))
            ? Number(zoom)
            : currentMapZoomLevel();
        if (safeZoom < 8.5) {
            return 10;
        }
        if (safeZoom < 10.5) {
            return 6;
        }
        if (safeZoom < 12.0) {
            return 3;
        }
        if (safeZoom < 13.2) {
            return 2;
        }
        return 1;
    }

    function rectsOverlap(lhsRect, rhsRect, paddingPx) {
        if (!lhsRect || !rhsRect) {
            return false;
        }
        const padding = Math.max(0, Number(paddingPx) || 0);
        if ((lhsRect.right + padding) < rhsRect.left) {
            return false;
        }
        if ((rhsRect.right + padding) < lhsRect.left) {
            return false;
        }
        if ((lhsRect.bottom + padding) < rhsRect.top) {
            return false;
        }
        if ((rhsRect.bottom + padding) < lhsRect.top) {
            return false;
        }
        return true;
    }

    function missionLabelApproximateScreenRect(marker, markerElement) {
        if (!map || typeof map.project !== "function" || !marker || !markerElement) {
            return null;
        }

        const markerLngLat = (typeof marker.getLngLat === "function") ? marker.getLngLat() : null;
        if (!markerLngLat || !Number.isFinite(markerLngLat.lng) || !Number.isFinite(markerLngLat.lat)) {
            return null;
        }

        const projected = map.project(markerLngLat);
        if (!projected || !Number.isFinite(projected.x) || !Number.isFinite(projected.y)) {
            return null;
        }

        const elementWidth = Math.max(40, Number(markerElement.offsetWidth) || 52);
        const elementHeight = Math.max(20, Number(markerElement.offsetHeight) || 28);
        const left = projected.x + MISSION_LABEL_OFFSET_X_PX;
        const top = projected.y - (0.5 * elementHeight);
        return {
            left: left,
            top: top,
            right: left + elementWidth,
            bottom: top + elementHeight
        };
    }

    function applyMissionLabelLodAndOverlap() {
        if (!map || !mapLoaded || !Array.isArray(missionDebugMarkerStates) || missionDebugMarkerStates.length === 0) {
            return;
        }

        if (!ENABLE_MISSION_WAYPOINT_LABEL_LOD) {
            for (const markerState of missionDebugMarkerStates) {
                if (!markerState || !markerState.element) {
                    continue;
                }
                markerState.element.dataset.qgcLodHidden = "0";
                markerState.element.style.transform = "translateZ(0)";
                markerState.element.style.opacity = "1.0";
            }
            return;
        }

        const markerCount = missionDebugMarkerStates.length;
        if (markerCount <= 0) {
            return;
        }

        const zoom = currentMapZoomLevel();
        const keepStep = missionLabelStepForZoom(zoom);
        const normalizedZoom = clampValue((zoom - 9.0) / 6.0, 0.0, 1.0);
        const labelScale = 0.82 + (0.30 * normalizedZoom);
        const labelOpacity = 0.66 + (0.34 * normalizedZoom);
        const shouldKeepByStep = function (index) {
            if (index <= 0 || index >= (markerCount - 1)) {
                return true;
            }
            return (index % keepStep) === 0;
        };

        const collisionRects = [];
        for (let index = 0; index < markerCount; index++) {
            const markerState = missionDebugMarkerStates[index];
            if (!markerState || !markerState.marker || !markerState.element) {
                continue;
            }
            markerState.element.style.transform = "translateZ(0) scale(" + labelScale.toFixed(3) + ")";
            markerState.element.style.opacity = labelOpacity.toFixed(3);

            let hiddenByLod = !shouldKeepByStep(index);
            if (!hiddenByLod) {
                const screenRect = missionLabelApproximateScreenRect(markerState.marker, markerState.element);
                if (!screenRect) {
                    hiddenByLod = true;
                } else {
                    for (const existingRect of collisionRects) {
                        if (rectsOverlap(existingRect, screenRect, MISSION_LABEL_OVERLAP_PADDING_PX)) {
                            hiddenByLod = true;
                            break;
                        }
                    }
                    if (!hiddenByLod) {
                        collisionRects.push(screenRect);
                    }
                }
            }

            markerState.element.dataset.qgcLodHidden = hiddenByLod ? "1" : "0";
        }
    }

    function setMarkerCollectionVisibility(markerCollection, visible) {
        if (!Array.isArray(markerCollection)) {
            return;
        }
        for (const marker of markerCollection) {
            if (!marker || typeof marker.getElement !== "function") {
                continue;
            }
            const markerElement = marker.getElement();
            if (!markerElement) {
                continue;
            }

            if (!visible) {
                markerElement.style.display = "none";
                continue;
            }

            const hiddenByLod =
                ENABLE_MISSION_WAYPOINT_LABEL_LOD &&
                markerElement.dataset &&
                markerElement.dataset.qgcLodHidden === "1";
            markerElement.style.display = hiddenByLod ? "none" : "";
        }
    }

    function shouldDeclutterMapLayer(layer) {
        if (!layer || !layer.id) {
            return false;
        }

        if (layer.id === MISSION_3D_LAYER_ID ||
                layer.id === MISSION_LABEL_LAYER_ID ||
                layer.id === MISSION_DIRECTION_LAYER_ID ||
                layer.id === VEHICLE_SYMBOL_LAYER_ID ||
                layer.id === VEHICLE_NUMBER_LAYER_ID ||
                layer.id === VEHICLE_TELEMETRY_LAYER_ID) {
            return false;
        }

        // In streamed 3D, declutter primarily means removing map label/icon noise.
        return layer.type === "symbol";
    }

    function applyBaseMapDeclutterState() {
        if (!map || !mapLoaded || typeof map.getStyle !== "function") {
            return;
        }

        const style = map.getStyle();
        if (!style || !Array.isArray(style.layers)) {
            return;
        }

        for (const layer of style.layers) {
            if (!shouldDeclutterMapLayer(layer)) {
                continue;
            }

            const layerId = layer.id;
            if (!mapDeclutterLayerVisibilityCache.has(layerId)) {
                let initialVisibility = "visible";
                try {
                    const currentVisibility = map.getLayoutProperty(layerId, "visibility");
                    initialVisibility = currentVisibility ? String(currentVisibility) : "visible";
                } catch (error) {
                    initialVisibility = "visible";
                }
                mapDeclutterLayerVisibilityCache.set(layerId, initialVisibility);
            }

            const restoredVisibility = mapDeclutterLayerVisibilityCache.get(layerId) || "visible";
            const targetVisibility = declutterEnabled ? "none" : restoredVisibility;
            try {
                if (map.getLayoutProperty(layerId, "visibility") !== targetVisibility) {
                    map.setLayoutProperty(layerId, "visibility", targetVisibility);
                }
            } catch (error) {
                // Ignore layers that reject runtime visibility changes.
            }
        }
    }

    function applyDeclutterState() {
        // Declutter keeps core mission geometry (routes/points) and hides
        // auxiliary mission overlays (labels/direction markers).
        const showMissionOverlays = !declutterEnabled;
        setLayerVisibilityIfPresent(MISSION_LABEL_LAYER_ID, showMissionOverlays);
        setLayerVisibilityIfPresent(MISSION_DIRECTION_LAYER_ID, showMissionOverlays);
        applyBaseMapDeclutterState();
        if (map && mapLoaded) {
            requestSceneRepaint();
        }
    }

    function updateMissionDebugLayer(debugLabels) {
        if (!map || !mapLoaded || !window.mapboxgl) {
            return;
        }

        clearMissionDebugMarkers();
        if (!ENABLE_MISSION_WAYPOINT_LABELS) {
            return;
        }
        if (!shouldRenderMissionAnnotationsInQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED)) {
            return;
        }
        if (!Array.isArray(debugLabels) || debugLabels.length === 0) {
            return;
        }

        if (!ensureMissionLabelLayer()) {
            return;
        }

        const missionLabelSource = map.getSource(MISSION_LABEL_SOURCE_ID);
        if (!missionLabelSource || typeof missionLabelSource.setData !== "function") {
            return;
        }

        missionLabelSource.setData(buildMissionLabelFeatureCollection(debugLabels));
        applyDeclutterState();
    }

    function updateMissionDirectionLayer(directionArrows) {
        if (!map || !mapLoaded || !window.mapboxgl) {
            return;
        }

        clearMissionDirectionMarkers();
        if (!shouldRenderMissionAnnotationsInQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED)) {
            return;
        }
        if (!Array.isArray(directionArrows) || directionArrows.length === 0) {
            return;
        }

        if (!ensureMissionDirectionLayer()) {
            return;
        }

        setMissionDirectionFeatureCollection(directionArrows);
        applyDeclutterState();
    }

    function removeMissionDebugLayer() {
        clearMissionDebugMarkers();
    }

    function removeMissionDirectionLayer() {
        clearMissionDirectionMarkers();
    }

    function applyStreamingConfig(config) {
        const normalizedConfig = normalizeConfig(config);
        const previousConfig = streamingConfig || normalizeConfig({});

        const vehicleIconScaleChanged =
            Math.abs(Number(normalizedConfig.vehicleIconScale) - Number(previousConfig.vehicleIconScale)) > 1e-4;
        const trailThicknessScaleChanged =
            Math.abs(Number(normalizedConfig.trailThicknessScale) - Number(previousConfig.trailThicknessScale)) > 1e-4;
        const missionColorIntensityChanged =
            Math.abs(Number(normalizedConfig.missionColorIntensity) - Number(previousConfig.missionColorIntensity)) > 1e-4;
        const qualityModeChanged =
            normalizeQualityMode(normalizedConfig.qualityMode) !== normalizeQualityMode(previousConfig.qualityMode);
        const baseStyleModeChanged =
            normalizeBaseStyleMode(normalizedConfig.baseStyleMode) !== normalizeBaseStyleMode(previousConfig.baseStyleMode);

        streamingConfig = normalizedConfig;

        if (!map || !mapLoaded) {
            return;
        }

        if (vehicleIconScaleChanged) {
            for (const numberMarker of vehicleNumberMarkers.values()) {
                if (!numberMarker || typeof numberMarker.setOffset !== "function") {
                    continue;
                }
                numberMarker.setOffset([0, -effectiveVehicleNumberOffsetPx()]);
            }

            for (const telemetryMarker of vehicleTelemetryMarkers.values()) {
                if (!telemetryMarker || typeof telemetryMarker.setOffset !== "function") {
                    continue;
                }
                telemetryMarker.setOffset([0, -effectiveVehicleTelemetryOffsetPx()]);
            }
        }

        if (qualityModeChanged || baseStyleModeChanged) {
            rebuildMapForQualityProfileChange();
            return;
        }

        if (vehicleIconScaleChanged) {
            const vehiclesPayload = Array.isArray(window.__qgcVehiclesState)
                ? window.__qgcVehiclesState
                : (pendingVehicleState || (window.__qgcVehicleState ? [window.__qgcVehicleState] : []));
            if (Array.isArray(vehiclesPayload) && vehiclesPayload.length > 0) {
                applyVehiclesState(vehiclesPayload);
            }
        }

        if (trailThicknessScaleChanged || qualityModeChanged) {
            const missionsPayload = Array.isArray(window.__qgcMissionsData)
                ? window.__qgcMissionsData
                : (pendingMissionData || (window.__qgcMissionData ? [window.__qgcMissionData] : []));
            if (Array.isArray(missionsPayload) && missionsPayload.length > 0) {
                applyMissionsData(missionsPayload);
            } else if (map.getLayer(MISSION_3D_LAYER_ID)) {
                refreshVehicleTrailsInLayer();
            }
        }

        if (qualityModeChanged) {
            lastVehicleDomOverlayUpdateMs = 0;
        }

        if (missionColorIntensityChanged || trailThicknessScaleChanged || vehicleIconScaleChanged || qualityModeChanged) {
            requestSceneRepaint();
        }
    }

    function setStatus(message, statusType) {
        if (!statusElement) {
            return;
        }

        if (!message) {
            statusElement.textContent = "";
            statusElement.classList.add("hidden");
            statusElement.classList.remove("error");
            statusElement.classList.remove("warning");
            activeStatusType = "";
            return;
        }

        statusElement.textContent = message;
        statusElement.classList.remove("hidden");
        statusElement.classList.toggle("error", statusType === "error");
        statusElement.classList.toggle("warning", statusType === "warning");
        activeStatusType = statusType || "";
    }

    function setError(message) {
        setStatus(message, "error");
    }

    function setWarning(message) {
        if (activeStatusType === "error") {
            return;
        }
        setStatus(message, "warning");
    }

    function clearWarning() {
        if (activeStatusType === "warning") {
            setStatus("", "");
        }
    }

    function validateToken(showMessage) {
        if (!streamingConfig.token || streamingConfig.token.length === 0) {
            if (showMessage === true) {
                setError(MISSING_TOKEN_MESSAGE);
            }
            return false;
        }

        return true;
    }

    function hasInitialMapViewState() {
        return normalizeMapViewState(window.__qgcMapViewState || pendingMapViewState) !== null;
    }

    function maybeCreateMapIfReady() {
        if (map || mapInitializing) {
            return;
        }

        if (!validateToken(false)) {
            return;
        }

        if (!hasInitialMapViewState()) {
            return;
        }

        createMap();
    }

    function teardownCustomInteractionHandlers() {
        if (typeof customWheelZoomHandlerTeardown === "function") {
            customWheelZoomHandlerTeardown();
        } else {
            customWheelZoomHandlerInstalled = false;
            pendingWheelZoomTarget = Number.NaN;
            wheelZoomFrameScheduled = false;
        }

        if (typeof customRotateHandlerTeardown === "function") {
            customRotateHandlerTeardown();
        } else {
            customRotateHandlerInstalled = false;
            rightDragRotateActive = false;
            rightDragRotateLastClientX = Number.NaN;
            rightDragRotateLastClientY = Number.NaN;
            pendingBearingDeltaDegrees = 0.0;
            pendingPitchDeltaDegrees = 0.0;
            rotateFrameScheduled = false;
        }
    }

    function ensureMissionLabelLayer() {
        if (!map || !mapLoaded) {
            return false;
        }

        if (!map.getSource(MISSION_LABEL_SOURCE_ID)) {
            map.addSource(MISSION_LABEL_SOURCE_ID, {
                type: "geojson",
                data: {
                    type: "FeatureCollection",
                    features: []
                }
            });
        }

        if (!map.getLayer(MISSION_LABEL_LAYER_ID)) {
            map.addLayer({
                id: MISSION_LABEL_LAYER_ID,
                type: "symbol",
                source: MISSION_LABEL_SOURCE_ID,
                layout: {
                    "symbol-placement": "point",
                    "symbol-z-order": "auto",
                    "symbol-z-elevate": true,
                    "symbol-elevation-reference": "ground",
                    "text-field": ["coalesce", ["get", "labelText"], ""],
                    "text-font": ["Open Sans Semibold", "Arial Unicode MS Regular"],
                    "text-size": [
                        "interpolate", ["linear"], ["zoom"],
                        8.5, 10.0,
                        13.5, 10.8,
                        16.5, 11.8
                    ],
                    "text-line-height": 1.15,
                    "text-letter-spacing": 0.01,
                    "text-anchor": "left",
                    "text-offset": [0.9, 0.0],
                    "text-pitch-alignment": "viewport",
                    "text-rotation-alignment": "viewport",
                    "text-allow-overlap": true,
                    "text-ignore-placement": true
                },
                paint: {
                    "text-color": "#f6f9ff",
                    "text-halo-color": "rgba(13, 20, 32, 0.92)",
                    "text-halo-width": 2.0,
                    "text-halo-blur": 0.3,
                    "symbol-z-offset": ["coalesce", ["get", "altitudeAboveGround"], 0.0]
                }
            });
        }

        return !!map.getLayer(MISSION_LABEL_LAYER_ID);
    }

    function ensureVehicleSymbolLayer() {
        if (!map || !mapLoaded) {
            return false;
        }

        if (!map.getSource(VEHICLE_SYMBOL_SOURCE_ID)) {
            map.addSource(VEHICLE_SYMBOL_SOURCE_ID, {
                type: "geojson",
                data: {
                    type: "FeatureCollection",
                    features: []
                }
            });
        }

        if (!map.getLayer(VEHICLE_SYMBOL_LAYER_ID)) {
            map.addLayer({
                id: VEHICLE_SYMBOL_LAYER_ID,
                type: "symbol",
                source: VEHICLE_SYMBOL_SOURCE_ID,
                layout: {
                    "symbol-placement": "point",
                    "symbol-z-order": "auto",
                    "symbol-z-elevate": true,
                    "symbol-elevation-reference": "ground",
                    "icon-image": ["coalesce", ["get", "iconImageId"], ""],
                    "icon-size": ["coalesce", ["get", "iconScale"], 1.0],
                    "icon-rotate": ["coalesce", ["get", "heading"], 0.0],
                    "icon-anchor": "center",
                    "icon-rotation-alignment": "map",
                    "icon-pitch-alignment": "map",
                    "icon-allow-overlap": true,
                    "icon-ignore-placement": true
                },
                paint: {
                    "icon-opacity": 1.0,
                    "symbol-z-offset": ["coalesce", ["get", "altitudeAboveGround"], 0.0]
                }
            });
        }

        return !!map.getLayer(VEHICLE_SYMBOL_LAYER_ID);
    }

    function ensureMissionDirectionLayer() {
        if (!map || !mapLoaded) {
            return false;
        }

        if (!map.getSource(MISSION_DIRECTION_SOURCE_ID)) {
            map.addSource(MISSION_DIRECTION_SOURCE_ID, {
                type: "geojson",
                data: {
                    type: "FeatureCollection",
                    features: []
                }
            });
        }

        ensureDirectionArrowImage();
        if (!map.getLayer(MISSION_DIRECTION_LAYER_ID)) {
            map.addLayer({
                id: MISSION_DIRECTION_LAYER_ID,
                type: "symbol",
                source: MISSION_DIRECTION_SOURCE_ID,
                layout: {
                    "symbol-placement": "point",
                    "symbol-z-order": "auto",
                    "symbol-z-elevate": true,
                    "symbol-elevation-reference": "ground",
                    "icon-image": directionArrowImageId(),
                    "icon-size": 0.92,
                    "icon-rotate": ["coalesce", ["get", "bearingDegrees"], 0.0],
                    "icon-anchor": "center",
                    "icon-rotation-alignment": "map",
                    "icon-pitch-alignment": "map",
                    "icon-allow-overlap": true,
                    "icon-ignore-placement": true
                },
                paint: {
                    "icon-opacity": 1.0,
                    "symbol-z-offset": ["coalesce", ["get", "altitudeAboveGround"], 0.0]
                }
            });
        }

        return !!map.getLayer(MISSION_DIRECTION_LAYER_ID);
    }

    function ensureVehicleNumberLayer() {
        if (!map || !mapLoaded) {
            return false;
        }

        if (!map.getSource(VEHICLE_NUMBER_SOURCE_ID)) {
            map.addSource(VEHICLE_NUMBER_SOURCE_ID, {
                type: "geojson",
                data: {
                    type: "FeatureCollection",
                    features: []
                }
            });
        }

        if (!map.getLayer(VEHICLE_NUMBER_LAYER_ID)) {
            map.addLayer({
                id: VEHICLE_NUMBER_LAYER_ID,
                type: "symbol",
                source: VEHICLE_NUMBER_SOURCE_ID,
                layout: {
                    "symbol-placement": "point",
                    "symbol-z-order": "auto",
                    "symbol-z-elevate": true,
                    "symbol-elevation-reference": "ground",
                    "text-field": ["coalesce", ["get", "numberText"], ""],
                    "text-font": ["Open Sans Bold", "Arial Unicode MS Regular"],
                    "text-size": 11.5,
                    "text-anchor": "bottom",
                    "text-offset": [0.0, -0.55],
                    "text-pitch-alignment": "viewport",
                    "text-rotation-alignment": "viewport",
                    "text-allow-overlap": true,
                    "text-ignore-placement": true
                },
                paint: {
                    "text-color": "#f5fbff",
                    "text-halo-color": "rgba(9, 15, 26, 0.98)",
                    "text-halo-width": 3.2,
                    "text-halo-blur": 0.4,
                    "symbol-z-offset": ["coalesce", ["get", "altitudeAboveGround"], 0.0]
                }
            });
        }

        return !!map.getLayer(VEHICLE_NUMBER_LAYER_ID);
    }

    function ensureVehicleTelemetryLayer() {
        if (!map || !mapLoaded) {
            return false;
        }

        if (!map.getSource(VEHICLE_TELEMETRY_SOURCE_ID)) {
            map.addSource(VEHICLE_TELEMETRY_SOURCE_ID, {
                type: "geojson",
                data: {
                    type: "FeatureCollection",
                    features: []
                }
            });
        }

        if (!map.getLayer(VEHICLE_TELEMETRY_LAYER_ID)) {
            map.addLayer({
                id: VEHICLE_TELEMETRY_LAYER_ID,
                type: "symbol",
                source: VEHICLE_TELEMETRY_SOURCE_ID,
                layout: {
                    "symbol-placement": "point",
                    "symbol-z-order": "auto",
                    "symbol-z-elevate": true,
                    "symbol-elevation-reference": "ground",
                    "text-field": ["coalesce", ["get", "telemetryText"], ""],
                    "text-font": ["Open Sans Semibold", "Arial Unicode MS Regular"],
                    "text-size": 10.3,
                    "text-line-height": 1.18,
                    "text-anchor": "bottom",
                    "text-offset": [0.0, -3.2],
                    "text-max-width": 17,
                    "text-pitch-alignment": "viewport",
                    "text-rotation-alignment": "viewport",
                    "text-allow-overlap": true,
                    "text-ignore-placement": true
                },
                paint: {
                    "text-color": "#f4fbff",
                    "text-halo-color": "rgba(10, 18, 31, 0.96)",
                    "text-halo-width": 4.4,
                    "text-halo-blur": 0.5,
                    "symbol-z-offset": ["coalesce", ["get", "altitudeAboveGround"], 0.0]
                }
            });
        }

        return !!map.getLayer(VEHICLE_TELEMETRY_LAYER_ID);
    }

    function buildMissionLabelFeatureCollection(debugLabels) {
        const features = [];
        if (!Array.isArray(debugLabels)) {
            return {
                type: "FeatureCollection",
                features: features
            };
        }

        for (const label of debugLabels) {
            if (!label || !Number.isFinite(label.longitude) || !Number.isFinite(label.latitude)) {
                continue;
            }
            features.push({
                type: "Feature",
                geometry: {
                    type: "Point",
                    coordinates: [label.longitude, label.latitude]
                },
                properties: {
                    labelText: String(label.text || ""),
                    altitudeAboveGround: Number.isFinite(label.altitudeAboveGround)
                        ? Math.max(0.0, Number(label.altitudeAboveGround))
                        : 0.0
                }
            });
        }

        return {
            type: "FeatureCollection",
            features: features
        };
    }

    function buildVehicleSymbolFeatureCollection(vehicleFeatures) {
        return {
            type: "FeatureCollection",
            features: Array.isArray(vehicleFeatures) ? vehicleFeatures : []
        };
    }

    function buildMissionDirectionFeatureCollection(directionArrows) {
        const features = [];
        if (!Array.isArray(directionArrows)) {
            return {
                type: "FeatureCollection",
                features: features
            };
        }

        for (const directionArrow of directionArrows) {
            if (!directionArrow ||
                    !Number.isFinite(directionArrow.longitude) ||
                    !Number.isFinite(directionArrow.latitude)) {
                continue;
            }
            features.push({
                type: "Feature",
                geometry: {
                    type: "Point",
                    coordinates: [directionArrow.longitude, directionArrow.latitude]
                },
                properties: {
                    altitudeAboveGround: Number.isFinite(directionArrow.altitudeAboveGround)
                        ? Math.max(0.0, Number(directionArrow.altitudeAboveGround))
                        : 0.0,
                    bearingDegrees: Number.isFinite(directionArrow.bearingDegrees)
                        ? Number(directionArrow.bearingDegrees)
                        : 0.0
                }
            });
        }

        return {
            type: "FeatureCollection",
            features: features
        };
    }

    function buildVehicleNumberFeatureCollection(vehicleFeatures) {
        return {
            type: "FeatureCollection",
            features: Array.isArray(vehicleFeatures) ? vehicleFeatures : []
        };
    }

    function buildVehicleTelemetryFeatureCollection(vehicleFeatures) {
        return {
            type: "FeatureCollection",
            features: Array.isArray(vehicleFeatures) ? vehicleFeatures : []
        };
    }

    function setVehicleSymbolFeatureCollection(vehicleFeatures) {
        if (!map || !mapLoaded) {
            return;
        }
        if (!ensureVehicleSymbolLayer()) {
            return;
        }

        const source = map.getSource(VEHICLE_SYMBOL_SOURCE_ID);
        if (source && typeof source.setData === "function") {
            source.setData(buildVehicleSymbolFeatureCollection(vehicleFeatures));
        }
    }

    function setMissionDirectionFeatureCollection(directionArrows) {
        if (!map || !mapLoaded) {
            return;
        }
        if (!ensureMissionDirectionLayer()) {
            return;
        }

        const source = map.getSource(MISSION_DIRECTION_SOURCE_ID);
        if (source && typeof source.setData === "function") {
            source.setData(buildMissionDirectionFeatureCollection(directionArrows));
        }
    }

    function setVehicleNumberFeatureCollection(vehicleFeatures) {
        if (!map || !mapLoaded) {
            return;
        }
        if (!ensureVehicleNumberLayer()) {
            return;
        }

        const source = map.getSource(VEHICLE_NUMBER_SOURCE_ID);
        if (source && typeof source.setData === "function") {
            source.setData(buildVehicleNumberFeatureCollection(vehicleFeatures));
        }
    }

    function setVehicleTelemetryFeatureCollection(vehicleFeatures) {
        if (!map || !mapLoaded) {
            return;
        }
        if (!ensureVehicleTelemetryLayer()) {
            return;
        }

        const source = map.getSource(VEHICLE_TELEMETRY_SOURCE_ID);
        if (source && typeof source.setData === "function") {
            source.setData(buildVehicleTelemetryFeatureCollection(vehicleFeatures));
        }
    }

    function rebuildMapForQualityProfileChange() {
        const preservedMapViewState =
            getCurrentMapViewState() ||
            normalizeMapViewState(window.__qgcMapViewState || pendingMapViewState) ||
            defaultMapViewState;
        pendingMapViewState = preservedMapViewState;

        teardownCustomInteractionHandlers();
        clearMissionDebugMarkers();
        clearMissionDirectionMarkers();
        removeAllVehicleMarkers();
        pendingVehicleSymbolImages.clear();
        mapDeclutterLayerVisibilityCache.clear();
        buildingLayersVisible = null;
        repaintScheduled = false;
        mapLoaded = false;
        mapInitializing = false;
        appliedBaseStyleUrl = "";
        appliedTerrainProfileKey = "";
        appliedMapFadeDurationMs = currentMapFadeDurationMs();
        appliedCrossSourceCollisions = currentCrossSourceCollisions();

        if (map && typeof map.remove === "function") {
            try {
                map.remove();
            } catch (removeError) {
                console.warn("map remove during quality rebuild failed:", removeError);
            }
        }

        map = null;
        maybeCreateMapIfReady();
    }

    function applyElevationState(force) {
        if (!map || !mapLoaded) {
            return false;
        }

        if (elevationEnabled !== true) {
            if (force !== true && appliedTerrainProfileKey === "") {
                return false;
            }

            try {
                if (typeof map.setTerrain === "function") {
                    map.setTerrain(null);
                }
            } catch (terrainDisableError) {
                console.warn("terrain disable skipped:", terrainDisableError);
            }

            if (map.getSource(TERRAIN_SOURCE_ID)) {
                try {
                    map.removeSource(TERRAIN_SOURCE_ID);
                } catch (terrainSourceRemoveError) {
                    console.warn("terrain source removal skipped:", terrainSourceRemoveError);
                }
            }

            appliedTerrainProfileKey = "";
            requestSceneRepaint();
            return true;
        }

        const terrainProfile = currentTerrainProfile();
        const desiredTerrainProfileKey = terrainProfileKey(terrainProfile);
        if (map.getSource(TERRAIN_SOURCE_ID) && appliedTerrainProfileKey !== "" &&
                appliedTerrainProfileKey !== desiredTerrainProfileKey) {
            try {
                if (typeof map.setTerrain === "function") {
                    map.setTerrain(null);
                }
            } catch (terrainDisableError) {
                console.warn("terrain disable skipped:", terrainDisableError);
            }
            try {
                map.removeSource(TERRAIN_SOURCE_ID);
            } catch (terrainSourceRemoveError) {
                console.warn("terrain source refresh skipped:", terrainSourceRemoveError);
            }
        }

        if (!map.getSource(TERRAIN_SOURCE_ID)) {
            map.addSource(TERRAIN_SOURCE_ID, {
                type: "raster-dem",
                url: "mapbox://mapbox.mapbox-terrain-dem-v1",
                tileSize: terrainProfile.tileSize,
                maxzoom: terrainProfile.maxzoom
            });
        }

        map.setTerrain({
            source: TERRAIN_SOURCE_ID,
            exaggeration: TERRAIN_EXAGGERATION
        });
        appliedTerrainProfileKey = desiredTerrainProfileKey;
        requestSceneRepaint();
        return true;
    }

    function installMapboxTerrainAndBuildings() {
        if (!map || !mapLoaded) {
            return;
        }

        applyElevationState(true);

        if (map.getLayer("qgc-3d-building-edge-accent")) {
            map.removeLayer("qgc-3d-building-edge-accent");
        }
        if (map.getLayer("qgc-3d-building-top-edge")) {
            map.removeLayer("qgc-3d-building-top-edge");
        }
        if (map.getLayer("qgc-3d-buildings")) {
            map.removeLayer("qgc-3d-buildings");
        }
        if (map.getLayer(BUILDING_BASE_OUTLINE_LAYER_ID)) {
            map.removeLayer(BUILDING_BASE_OUTLINE_LAYER_ID);
        }

        if (!map.getSource(BUILDING_VECTOR_SOURCE_ID)) {
            map.addSource(BUILDING_VECTOR_SOURCE_ID, {
                type: "vector",
                url: BUILDING_VECTOR_SOURCE_URL
            });
        }

        const style = map.getStyle();
        const firstLabelLayerId = style && style.layers
            ? style.layers.find(function (layer) { return layer.type === "symbol"; })
            : null;
        const buildingTargetHeight = ["to-number", ["get", "height"], 0];
        const buildingTargetBase = ["to-number", ["get", "min_height"], 0];
        const buildingFilter = [
            "any",
            ["==", ["get", "extrude"], "true"],
            ["==", ["get", "extrude"], true],
            ["has", "height"],
            ["has", "render_height"],
            ["has", "levels"]
        ];

        const insertionLayerId = firstLabelLayerId ? firstLabelLayerId.id : undefined;
        const addLayerSafely = function (layerSpec, label) {
            try {
                map.addLayer(layerSpec, insertionLayerId);
                if (!map.getLayer(layerSpec.id)) {
                    console.warn("[Streaming3D]", label, "layer did not register:", layerSpec.id);
                }
            } catch (layerError) {
                console.warn("[Streaming3D]", label, "layer add failed:", layerError);
            }
        };

        if (shouldRenderBuildingOutlineInQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED)) {
            addLayerSafely({
                    id: BUILDING_BASE_OUTLINE_LAYER_ID,
                    source: BUILDING_VECTOR_SOURCE_ID,
                    "source-layer": "building",
                    filter: buildingFilter,
                    type: "line",
                    minzoom: BUILDING_GROWTH_START_ZOOM - 1.0,
                    layout: {
                        "line-cap": "round",
                        "line-join": "round"
                    },
                    paint: {
                        "line-color": BUILDING_BASE_OUTLINE_COLOR,
                        "line-opacity": BUILDING_BASE_OUTLINE_OPACITY,
                        "line-width": [
                            "interpolate", ["linear"], ["zoom"],
                            BUILDING_GROWTH_START_ZOOM - 1.0, 0.55,
                            BUILDING_GROWTH_END_ZOOM, 1.38
                        ]
                    }
                }, "building base outline");
        }

        addLayerSafely({
                id: "qgc-3d-buildings",
                source: BUILDING_VECTOR_SOURCE_ID,
                "source-layer": "building",
                // Capture both old/new schema variants so buildings appear consistently.
                filter: buildingFilter,
                type: "fill-extrusion",
                // Keep layer active slightly before growth start so we avoid a hard layer pop.
                minzoom: BUILDING_GROWTH_START_ZOOM - 1.0,
                paint: {
                    "fill-extrusion-color": BUILDING_LAYER_COLOR,
                    "fill-extrusion-height": [
                        "interpolate", ["exponential", BUILDING_GROWTH_CURVE], ["zoom"],
                        BUILDING_GROWTH_START_ZOOM, 0,
                        BUILDING_GROWTH_END_ZOOM, buildingTargetHeight
                    ],
                    "fill-extrusion-base": [
                        "interpolate", ["exponential", BUILDING_GROWTH_CURVE], ["zoom"],
                        BUILDING_GROWTH_START_ZOOM, 0,
                        BUILDING_GROWTH_END_ZOOM, buildingTargetBase
                    ],
                    "fill-extrusion-opacity": BUILDING_LAYER_OPACITY
                }
            }, "building body");

        console.warn("[Streaming3D] Buildings layer stack refreshed source:", BUILDING_VECTOR_SOURCE_ID, "zoom:", BUILDING_GROWTH_START_ZOOM, "->", BUILDING_GROWTH_END_ZOOM);

        const fogOptions = fogOptionsForQualityMode(streamingConfig ? streamingConfig.qualityMode : QUALITY_MODE_BALANCED);
        if ((ENABLE_ATMOSPHERIC_FOG || fogOptions) && typeof map.setFog === "function") {
            try {
                if (fogOptions) {
                    map.setFog(fogOptions);
                } else {
                    map.setFog({
                        range: [-1.0, 2.0],
                        color: "rgba(186, 210, 235, 0.32)",
                        "high-color": "rgba(36, 92, 158, 0.12)",
                        "space-color": "rgba(10, 18, 32, 1)",
                        "horizon-blend": 0.2
                    });
                }
            } catch (fogError) {
                console.warn("fog setup skipped:", fogError);
            }
        }

        buildingLayersVisible = null;
        applyBuildingVisibility(true);
    }

    function setLayerVisibilityIfPresent(layerId, visible) {
        if (!map || !mapLoaded || !layerId || !map.getLayer(layerId)) {
            return false;
        }

        const targetVisibility = visible ? "visible" : "none";
        try {
            if (map.getLayoutProperty(layerId, "visibility") !== targetVisibility) {
                map.setLayoutProperty(layerId, "visibility", targetVisibility);
            }
            return true;
        } catch (visibilityError) {
            console.warn("[Streaming3D] layer visibility update failed:", layerId, visibilityError);
            return false;
        }
    }

    function applyBuildingVisibility(force) {
        if (!map || !mapLoaded) {
            return false;
        }

        const desiredVisibility = (buildingsEnabled === true);
        if (buildingLayersVisible === desiredVisibility && force !== true) {
            return false;
        }

        buildingLayersVisible = desiredVisibility;
        setLayerVisibilityIfPresent(BUILDING_BASE_OUTLINE_LAYER_ID, desiredVisibility);
        setLayerVisibilityIfPresent("qgc-3d-buildings", desiredVisibility);
        requestSceneRepaint();
        return true;
    }

    function logGlRendererInfo() {
        if (!map) {
            return;
        }

        try {
            const canvas = map.getCanvas();
            if (!canvas) {
                return;
            }

            const gl =
                canvas.getContext("webgl2") ||
                canvas.getContext("webgl") ||
                canvas.getContext("experimental-webgl");
            if (!gl) {
                return;
            }

            let renderer = gl.getParameter(gl.RENDERER) || "unknown";
            let vendor = gl.getParameter(gl.VENDOR) || "unknown";
            const dbgExt = gl.getExtension("WEBGL_debug_renderer_info");
            if (dbgExt) {
                renderer = gl.getParameter(dbgExt.UNMASKED_RENDERER_WEBGL) || renderer;
                vendor = gl.getParameter(dbgExt.UNMASKED_VENDOR_WEBGL) || vendor;
            }

            console.warn("[Streaming3D] WebGL renderer:", renderer, "vendor:", vendor);
        } catch (error) {
            console.warn("renderer diagnostics failed:", error);
        }
    }

    function configureInteractionHandlers() {
        if (!map) {
            return;
        }

        // Tune supported interaction handlers for desktop mouse usage in QWebEngine.
        try {
            if (map.scrollZoom && typeof map.scrollZoom.disable === "function") {
                map.scrollZoom.disable();
            }
            if (map.scrollZoom && typeof map.scrollZoom.setWheelZoomRate === "function") {
                map.scrollZoom.setWheelZoomRate(WHEEL_ZOOM_RATE);
            }
            if (map.scrollZoom && typeof map.scrollZoom.setZoomRate === "function") {
                map.scrollZoom.setZoomRate(TRACKPAD_ZOOM_RATE);
            }
        } catch (zoomTuningError) {
            console.warn("scroll zoom tuning skipped:", zoomTuningError);
        }

        try {
            if (map.dragPan && typeof map.dragPan.enable === "function") {
                map.dragPan.enable({
                    linearity: 0.075,
                    easing: function (t) { return t * t * (3.0 - (2.0 * t)); },
                    maxSpeed: PAN_MAX_SPEED,
                    deceleration: PAN_DECELERATION
                });
            }
        } catch (panTuningError) {
            console.warn("drag pan tuning skipped:", panTuningError);
        }

        try {
            if (map.dragRotate && typeof map.dragRotate.disable === "function") {
                map.dragRotate.disable();
            }
        } catch (rotateTuningError) {
            console.warn("drag rotate tuning skipped:", rotateTuningError);
        }

        try {
            if (typeof map.setBearing === "function" && Math.abs(Number(map.getBearing ? map.getBearing() : 0)) < 0.01) {
                map.setBearing(0);
            }
            if (typeof map.setPitch === "function" && Number.isFinite(Number(map.getPitch ? map.getPitch() : Number.NaN))) {
                map.setPitch(Math.max(38, Math.min(75, Number(map.getPitch()))));
            }
        } catch (cameraConstraintError) {
            console.warn("camera constraint tuning skipped:", cameraConstraintError);
        }

        installCustomWheelZoomHandler();
        installCustomRotateHandler();
    }

    function createVehicleMarkerElement(vehicleId) {
        const markerElement = document.createElement("div");
        markerElement.className = "qgc-vehicle-marker";
        markerElement.dataset.vehicleId = String(vehicleId || "active");
        const markerSizePx = effectiveVehicleMarkerSizePx();
        markerElement.style.width = markerSizePx.toFixed(1) + "px";
        markerElement.style.height = markerSizePx.toFixed(1) + "px";
        markerElement.style.pointerEvents = "none";
        markerElement.style.userSelect = "none";
        markerElement.style.transformOrigin = "50% 50%";
        markerElement.style.backgroundRepeat = "no-repeat";
        markerElement.style.backgroundPosition = "center";
        markerElement.style.backgroundSize = "contain";
        markerElement.style.filter =
            "drop-shadow(0 1px 1px rgba(0, 0, 0, 0.52)) " +
            "drop-shadow(0 0 2px rgba(255, 255, 255, 0.22))";

        return markerElement;
    }

    function vehicleNumberTextFromId(vehicleId) {
        const idText = String(vehicleId === undefined || vehicleId === null ? "" : vehicleId);
        const directNumber = Number(idText);
        if (Number.isFinite(directNumber)) {
            return String(Math.trunc(directNumber));
        }

        const firstNumberMatch = idText.match(/(\d+)/);
        return firstNumberMatch ? firstNumberMatch[1] : "";
    }

    function createVehicleNumberElement(vehicleId) {
        const numberElement = document.createElement("div");
        numberElement.className = "qgc-vehicle-number-badge";
        numberElement.dataset.vehicleId = String(vehicleId || "active");
        numberElement.style.pointerEvents = "none";
        numberElement.style.userSelect = "none";
        numberElement.textContent = vehicleNumberTextFromId(vehicleId);
        return numberElement;
    }

    function updateVehicleNumberElement(numberElement, vehicleId) {
        if (!numberElement) {
            return;
        }
        const numberText = vehicleNumberTextFromId(vehicleId);
        if (!numberElement.dataset || numberElement.dataset.numberText !== numberText) {
            numberElement.textContent = numberText;
            if (numberElement.dataset) {
                numberElement.dataset.numberText = numberText;
            }
        }
        numberElement.style.display = numberText.length > 0 ? "flex" : "none";
    }

    function formatTelemetryMeters(value, decimals) {
        const numericValue = Number(value);
        if (!Number.isFinite(numericValue)) {
            return "--";
        }
        const fixedDigits = Number.isFinite(Number(decimals)) ? Math.max(0, Math.trunc(Number(decimals))) : 1;
        return numericValue.toFixed(fixedDigits) + " m";
    }

    function formatSignedTelemetryMeters(value, decimals) {
        const numericValue = Number(value);
        if (!Number.isFinite(numericValue)) {
            return "--";
        }

        const fixedDigits = Number.isFinite(Number(decimals)) ? Math.max(0, Math.trunc(Number(decimals))) : 1;
        const absoluteText = Math.abs(numericValue).toFixed(fixedDigits) + " m";
        if (numericValue > 0) {
            return "+" + absoluteText;
        }
        if (numericValue < 0) {
            return "-" + absoluteText;
        }
        return absoluteText;
    }

    function vehicleTelemetryTextFromState(normalizedVehicleState, precomputedAltitudeMetrics) {
        if (!normalizedVehicleState) {
            return "";
        }

        const numberText = vehicleNumberTextFromId(normalizedVehicleState.id);
        const idPrefix = numberText.length > 0 ? ("#" + numberText + " ") : "";
        const altitudeMetrics = (
            precomputedAltitudeMetrics &&
            Number.isFinite(Number(precomputedAltitudeMetrics.aglMeters))
        )
            ? precomputedAltitudeMetrics
            : resolveVehicleAltitudeMetrics(normalizedVehicleState);
        return idPrefix +
            "AGL " + formatTelemetryMeters(altitudeMetrics.aglMeters, 1) +
            " | GROUND VS HOME " + formatSignedTelemetryMeters(altitudeMetrics.terrainHomeDeltaMeters, 1) +
            "\n" +
            "HOME AMSL " + formatTelemetryMeters(altitudeMetrics.homeAmslMeters, 1);
    }

    function shouldRefreshVehicleDomOverlays(nowMs) {
        const qualityProfile = currentQualityProfile();
        const refreshIntervalMs = isSceneInMotion()
            ? qualityProfile.movingOverlayUpdateIntervalMs
            : qualityProfile.staticOverlayUpdateIntervalMs;

        if (!Number.isFinite(lastVehicleDomOverlayUpdateMs) ||
                (nowMs - lastVehicleDomOverlayUpdateMs) >= refreshIntervalMs) {
            lastVehicleDomOverlayUpdateMs = nowMs;
            return true;
        }

        return false;
    }

    function createVehicleTelemetryElement(vehicleId) {
        const telemetryElement = document.createElement("div");
        telemetryElement.className = "qgc-vehicle-telemetry-label";
        telemetryElement.dataset.vehicleId = String(vehicleId || "active");
        telemetryElement.style.pointerEvents = "none";
        telemetryElement.style.userSelect = "none";
        return telemetryElement;
    }

    function updateVehicleTelemetryElement(telemetryElement, normalizedVehicleState, precomputedAltitudeMetrics) {
        if (!telemetryElement) {
            return;
        }

        const telemetryText = vehicleTelemetryTextFromState(normalizedVehicleState, precomputedAltitudeMetrics);
        if (!telemetryElement.dataset || telemetryElement.dataset.telemetryText !== telemetryText) {
            telemetryElement.textContent = telemetryText;
            if (telemetryElement.dataset) {
                telemetryElement.dataset.telemetryText = telemetryText;
            }
        }
        telemetryElement.style.display = (vehicleTelemetryOverlayEnabled === true && telemetryText.length > 0)
            ? "flex"
            : "none";
    }

    function updateVehicleMarkerIcon(markerElement, iconSource, iconColor) {
        if (!markerElement) {
            return;
        }

        const markerSizePx = effectiveVehicleMarkerSizePx();
        markerElement.style.width = markerSizePx.toFixed(1) + "px";
        markerElement.style.height = markerSizePx.toFixed(1) + "px";

        const resolvedIconSource = toWebResourceUrl(iconSource);
        const vehicleId = markerElement.dataset && markerElement.dataset.vehicleId
            ? markerElement.dataset.vehicleId
            : "active";
        const resolvedIconColor = normalizeVehicleIconColor(iconColor, vehicleId);
        const urlValue = "url(\"" + resolvedIconSource.replace(/"/g, "\\\"") + "\")";
        if (markerElement.dataset) {
            markerElement.dataset.iconSource = resolvedIconSource;
            markerElement.dataset.iconColor = resolvedIconColor;
        }
        const supportsMaskImage =
            markerElement.style && (
                ("maskImage" in markerElement.style) ||
                ("webkitMaskImage" in markerElement.style)
            );

        if (supportsMaskImage) {
            if (markerElement.style.maskImage !== urlValue) {
                markerElement.style.maskImage = urlValue;
                markerElement.style.webkitMaskImage = urlValue;
                markerElement.style.maskRepeat = "no-repeat";
                markerElement.style.webkitMaskRepeat = "no-repeat";
                markerElement.style.maskPosition = "center";
                markerElement.style.webkitMaskPosition = "center";
                markerElement.style.maskSize = "contain";
                markerElement.style.webkitMaskSize = "contain";
            }
            if (markerElement.style.backgroundColor !== resolvedIconColor) {
                markerElement.style.backgroundColor = resolvedIconColor;
            }
            markerElement.style.backgroundImage = "none";
        } else {
            // Fallback path for environments that do not support CSS masking.
            markerElement.style.backgroundColor = "transparent";
            if (markerElement.style.backgroundImage !== urlValue) {
                markerElement.style.backgroundImage = urlValue;
            }
        }
    }

    function removeVehicleMarkerById(vehicleId) {
        vehicleMarkers.delete(vehicleId);
        removeVehicleNumberMarkerById(vehicleId);
        removeVehicleTelemetryMarkerById(vehicleId);
    }

    function removeAllVehicleMarkers() {
        vehicleMarkers.clear();
        setVehicleSymbolFeatureCollection([]);
        removeAllVehicleNumberMarkers();
        removeAllVehicleTelemetryMarkers();
    }

    function removeVehicleNumberMarkerById(vehicleId) {
        vehicleNumberMarkers.delete(vehicleId);
    }

    function removeAllVehicleNumberMarkers() {
        vehicleNumberMarkers.clear();
        setVehicleNumberFeatureCollection([]);
    }

    function removeVehicleTelemetryMarkerById(vehicleId) {
        vehicleTelemetryMarkers.delete(vehicleId);
    }

    function removeAllVehicleTelemetryMarkers() {
        vehicleTelemetryMarkers.clear();
        setVehicleTelemetryFeatureCollection([]);
    }

    function vehicleTrailColorForId(vehicleId) {
        const paletteIndex = vehicleColorHash(vehicleId) % VEHICLE_TRAIL_COLOR_PALETTE.length;
        return VEHICLE_TRAIL_COLOR_PALETTE[paletteIndex].slice();
    }

    function clearVehicleTrailHistory() {
        vehicleTrailHistories.clear();
        latestVehicleTelemetryStates.clear();
        vehicleStableRenderStates.clear();
        vehicleMarkerAltitudeCache.clear();
        lastTrailGeometryRefreshMs = 0;
        if (missionLayerState) {
            setMissionTrailGeometry([]);
        }
    }

    function resolveVehicleRenderAltitudeAmsl(normalizedVehicleState) {
        if (!normalizedVehicleState) {
            return 0.0;
        }

        const altitudeMetrics = resolveVehicleAltitudeMetrics(normalizedVehicleState);
        if (elevationEnabled !== true &&
                Number.isFinite(altitudeMetrics.relativeMeters)) {
            return altitudeMetrics.relativeMeters;
        }
        if (elevationEnabled === true &&
                Number.isFinite(altitudeMetrics.visualHomeAmslMeters) &&
                Number.isFinite(normalizedVehicleState.altitudeRelative)) {
            return altitudeMetrics.visualHomeAmslMeters + normalizedVehicleState.altitudeRelative;
        }

        if (Number.isFinite(normalizedVehicleState.altitudeAmsl)) {
            return sceneRenderAltitudeMeters(
                normalizedVehicleState.altitudeAmsl,
                normalizedVehicleState.homeAltitudeAmsl
            );
        }
        if (Number.isFinite(normalizedVehicleState.homeAltitudeAmsl) &&
                Number.isFinite(normalizedVehicleState.altitudeRelative)) {
            return sceneRenderAltitudeMeters(
                normalizedVehicleState.homeAltitudeAmsl + normalizedVehicleState.altitudeRelative,
                normalizedVehicleState.homeAltitudeAmsl
            );
        }
        if (Number.isFinite(normalizedVehicleState.homeAltitudeAmsl) &&
                Number.isFinite(normalizedVehicleState.altitudeAboveTerrain)) {
            return sceneRenderAltitudeMeters(
                normalizedVehicleState.homeAltitudeAmsl + normalizedVehicleState.altitudeAboveTerrain,
                normalizedVehicleState.homeAltitudeAmsl
            );
        }
        if (Number.isFinite(normalizedVehicleState.altitudeRelative)) {
            return normalizedVehicleState.altitudeRelative;
        }
        if (Number.isFinite(normalizedVehicleState.altitudeAboveTerrain)) {
            return normalizedVehicleState.altitudeAboveTerrain;
        }
        return 0.0;
    }

    function resolveVehicleMarkerAltitudeAboveRenderedSurface(normalizedVehicleState) {
        if (!normalizedVehicleState) {
            return 0.0;
        }

        const vehicleId = normalizedVehicleState.id || "active";
        const cachedState = vehicleMarkerAltitudeCache.get(vehicleId);
        const nowMs = monotonicNowMs();
        const renderAltitudeAmsl = resolveVehicleRenderAltitudeAmsl(normalizedVehicleState);
        const renderedTerrainAmsl = sampleTerrainAltitudeAmsl(
            normalizedVehicleState.longitude,
            normalizedVehicleState.latitude,
            true
        );
        const altitudeMetrics = resolveVehicleAltitudeMetrics(normalizedVehicleState);
        const telemetryAltitudeAgl = Number.isFinite(altitudeMetrics.aglMeters)
            ? Math.max(0.0, altitudeMetrics.aglMeters)
            : Number.NaN;
        const groundSpeed = Number(normalizedVehicleState.groundSpeed);
        const nearlyStopped = !Number.isFinite(groundSpeed) || groundSpeed <= 1.0;
        const notFlying = normalizedVehicleState.flying !== true;

        if (elevationEnabled !== true) {
            if (notFlying && nearlyStopped && (!Number.isFinite(telemetryAltitudeAgl) || telemetryAltitudeAgl <= 0.75)) {
                vehicleMarkerAltitudeCache.set(vehicleId, {
                    altitudeAboveGround: 0.0,
                    timestampMs: nowMs
                });
                return 0.0;
            }
            const flatMapAltitude = Number.isFinite(renderAltitudeAmsl)
                ? Math.max(0.0, renderAltitudeAmsl)
                : (Number.isFinite(telemetryAltitudeAgl) ? telemetryAltitudeAgl : 0.0);
            vehicleMarkerAltitudeCache.set(vehicleId, {
                altitudeAboveGround: flatMapAltitude,
                timestampMs: nowMs
            });
            return flatMapAltitude;
        }

        const renderedAltitudeAboveSurface =
            Number.isFinite(renderAltitudeAmsl) && Number.isFinite(renderedTerrainAmsl)
                ? Math.max(0.0, renderAltitudeAmsl - renderedTerrainAmsl)
                : Number.NaN;

        if (notFlying && nearlyStopped) {
            const onGroundByRenderedSurface =
                Number.isFinite(renderedAltitudeAboveSurface) && renderedAltitudeAboveSurface <= 0.75;
            const onGroundByTelemetry =
                !Number.isFinite(telemetryAltitudeAgl) || telemetryAltitudeAgl <= 0.75;
            if (onGroundByRenderedSurface || onGroundByTelemetry) {
                vehicleMarkerAltitudeCache.set(vehicleId, {
                    altitudeAboveGround: 0.0,
                    timestampMs: nowMs
                });
                return 0.0;
            }
        }

        if (Number.isFinite(renderedAltitudeAboveSurface)) {
            let clampedAltitude = renderedAltitudeAboveSurface;
            if (normalizedVehicleState.flying === true &&
                    cachedState &&
                    Number.isFinite(cachedState.altitudeAboveGround)) {
                const elapsedMs = Number.isFinite(cachedState.timestampMs)
                    ? Math.max(1.0, nowMs - cachedState.timestampMs)
                    : 180.0;
                const maxStepMeters = Math.max(1.0, (elapsedMs / 1000.0) * 10.0);
                const deltaMeters = clampedAltitude - cachedState.altitudeAboveGround;
                if (Number.isFinite(deltaMeters) && Math.abs(deltaMeters) > maxStepMeters) {
                    clampedAltitude =
                        cachedState.altitudeAboveGround + (Math.sign(deltaMeters) * maxStepMeters);
                }
            }
            vehicleMarkerAltitudeCache.set(vehicleId, {
                altitudeAboveGround: clampedAltitude,
                timestampMs: nowMs
            });
            return clampedAltitude;
        }

        if (cachedState && Number.isFinite(cachedState.altitudeAboveGround)) {
            return cachedState.altitudeAboveGround;
        }

        return Number.isFinite(telemetryAltitudeAgl)
            ? telemetryAltitudeAgl
            : 0.0;
    }

    function pruneVehicleTrailSamples(samples, nowMs) {
        if (!Array.isArray(samples)) {
            return;
        }

        const cutoffTime = nowMs - VEHICLE_TRAIL_MAX_AGE_MS;
        while (samples.length > 0 && samples[0].timestampMs < cutoffTime) {
            samples.shift();
        }
        const adaptiveConfig = adaptiveTrailSamplingConfig();
        const adaptiveMaxPoints = Number.isFinite(Number(adaptiveConfig.maxPoints))
            ? Number(adaptiveConfig.maxPoints)
            : VEHICLE_TRAIL_MAX_POINTS;
        if (samples.length > adaptiveMaxPoints) {
            samples.splice(0, samples.length - adaptiveMaxPoints);
        }
    }

    function recordVehicleTrailSample(normalizedVehicleState, nowMs) {
        if (!normalizedVehicleState || !window.mapboxgl) {
            return;
        }

        const latitude = normalizedVehicleState.latitude;
        const longitude = normalizedVehicleState.longitude;
        if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
            return;
        }

        const renderAltitudeAmsl = resolveVehicleRenderAltitudeAmsl(normalizedVehicleState);
        const mercatorPoint = mapboxgl.MercatorCoordinate.fromLngLat(
            { lng: longitude, lat: latitude },
            renderAltitudeAmsl
        );
        if (!mercatorPoint) {
            return;
        }

        const vehicleId = normalizedVehicleState.id || "active";
        if (!vehicleTrailHistories.has(vehicleId)) {
            vehicleTrailHistories.set(vehicleId, {
                id: vehicleId,
                color: vehicleTrailColorForId(vehicleId),
                fixedWing: normalizedVehicleState.fixedWing === true,
                samples: []
            });
        }
        const history = vehicleTrailHistories.get(vehicleId);
        history.fixedWing = normalizedVehicleState.fixedWing === true;
        const sample = {
            x: mercatorPoint.x,
            y: mercatorPoint.y,
            z: mercatorPoint.z,
            latitude: latitude,
            longitude: longitude,
            heading: Number.isFinite(Number(normalizedVehicleState.heading))
                ? normalizeHeadingDegrees(Number(normalizedVehicleState.heading))
                : Number.NaN,
            renderAltitudeAmsl: renderAltitudeAmsl,
            timestampMs: nowMs
        };

        const samples = history.samples;
        const adaptiveConfig = adaptiveTrailSamplingConfig();
        const horizontalStepThreshold = Number.isFinite(Number(adaptiveConfig.horizontalStepMeters))
            ? Number(adaptiveConfig.horizontalStepMeters)
            : VEHICLE_TRAIL_MIN_HORIZONTAL_STEP_METERS;
        const verticalStepThreshold = Number.isFinite(Number(adaptiveConfig.verticalStepMeters))
            ? Number(adaptiveConfig.verticalStepMeters)
            : VEHICLE_TRAIL_MIN_VERTICAL_STEP_METERS;
        let effectiveHorizontalStepThreshold = horizontalStepThreshold;
        let effectiveVerticalStepThreshold = verticalStepThreshold;
        if (samples.length > 0) {
            const firstSample = samples[0];
            if (history.fixedWing === true && firstSample) {
                const distanceFromLaunchMeters = greatCircleDistanceMeters(
                    firstSample.latitude,
                    firstSample.longitude,
                    sample.latitude,
                    sample.longitude
                );
                const altitudeFromLaunchMeters = Math.abs(sample.renderAltitudeAmsl - firstSample.renderAltitudeAmsl);
                if (Number.isFinite(distanceFromLaunchMeters) &&
                        distanceFromLaunchMeters <= FIXED_WING_TAKEOFF_TRAIL_DISTANCE_WINDOW_METERS &&
                        (!Number.isFinite(altitudeFromLaunchMeters) || altitudeFromLaunchMeters <= FIXED_WING_TAKEOFF_TRAIL_ALTITUDE_WINDOW_METERS)) {
                    effectiveHorizontalStepThreshold = Math.max(
                        effectiveHorizontalStepThreshold,
                        FIXED_WING_TAKEOFF_TRAIL_MIN_HORIZONTAL_STEP_METERS
                    );
                    effectiveVerticalStepThreshold = Math.max(
                        effectiveVerticalStepThreshold,
                        FIXED_WING_TAKEOFF_TRAIL_MIN_VERTICAL_STEP_METERS
                    );
                }
            }

            const lastSample = samples[samples.length - 1];
            const horizontalStepMeters = greatCircleDistanceMeters(
                lastSample.latitude,
                lastSample.longitude,
                sample.latitude,
                sample.longitude
            );
            const verticalStepMeters = Math.abs(sample.renderAltitudeAmsl - lastSample.renderAltitudeAmsl);
            const headingDeltaDegrees =
                Number.isFinite(lastSample.heading) && Number.isFinite(sample.heading)
                    ? Math.abs(normalizeDeltaLongitude(sample.heading - lastSample.heading))
                    : 0.0;
            const turningEnoughToKeepSample =
                history.fixedWing !== true &&
                Number.isFinite(headingDeltaDegrees) &&
                headingDeltaDegrees >= 8.0 &&
                horizontalStepMeters >= Math.max(0.35, effectiveHorizontalStepThreshold * 0.35);
            if (horizontalStepMeters < effectiveHorizontalStepThreshold &&
                    verticalStepMeters < effectiveVerticalStepThreshold &&
                    turningEnoughToKeepSample !== true) {
                pruneVehicleTrailSamples(samples, nowMs);
                return;
            }
        }

        samples.push(sample);
        pruneVehicleTrailSamples(samples, nowMs);
    }

    function ensureVehicleMarker(vehicleId) {
        return null;
    }

    function ensureVehicleNumberMarker(vehicleId) {
        return null;
    }

    function ensureVehicleTelemetryMarker(vehicleId) {
        return null;
    }

    function applySingleVehicleState(normalizedVehicleState, telemetryVehicleState, vehicleSymbolFeatures, vehicleNumberFeatures, vehicleTelemetryFeatures) {
        if (!normalizedVehicleState) {
            return false;
        }

        const vehicleId = normalizedVehicleState.id || "active";
        const telemetryState = telemetryVehicleState || normalizedVehicleState;
        const altitudeMetrics = resolveVehicleAltitudeMetrics(telemetryState);
        const visualAltitudeAboveSurface = resolveVehicleMarkerAltitudeAboveRenderedSurface(telemetryState);

        if (Array.isArray(vehicleSymbolFeatures)) {
            const iconColor = normalizeVehicleIconColor(normalizedVehicleState.iconColor, vehicleId);
            const edgeColor = deriveVehicleIconEdgeColor(iconColor, vehicleId);
            const iconImageId = ensureVehicleSymbolImage(iconColor, edgeColor);
            vehicleSymbolFeatures.push({
                type: "Feature",
                geometry: {
                    type: "Point",
                    coordinates: [telemetryState.longitude, telemetryState.latitude]
                },
                properties: {
                    vehicleId: String(vehicleId),
                    heading: Number.isFinite(Number(telemetryState.heading)) ? Number(telemetryState.heading) : 0.0,
                    altitudeAboveGround: Number.isFinite(visualAltitudeAboveSurface) ? visualAltitudeAboveSurface : 0.0,
                    iconImageId: iconImageId,
                    iconScale: effectiveVehicleMarkerSizePx() / 72.0
                }
            });
        }

        const numberText = vehicleNumberTextFromId(vehicleId);
        if (Array.isArray(vehicleNumberFeatures) && numberText.length > 0) {
            vehicleNumberFeatures.push({
                type: "Feature",
                geometry: {
                    type: "Point",
                    coordinates: [telemetryState.longitude, telemetryState.latitude]
                },
                properties: {
                    numberText: numberText,
                    altitudeAboveGround: Number.isFinite(visualAltitudeAboveSurface) ? visualAltitudeAboveSurface : 0.0
                }
            });
        }

        if (vehicleTelemetryOverlayEnabled === true &&
                Array.isArray(vehicleTelemetryFeatures)) {
            const telemetryText = vehicleTelemetryTextFromState(telemetryState, altitudeMetrics);
            if (telemetryText.length > 0) {
                vehicleTelemetryFeatures.push({
                    type: "Feature",
                    geometry: {
                        type: "Point",
                        coordinates: [telemetryState.longitude, telemetryState.latitude]
                    },
                    properties: {
                        telemetryText: telemetryText,
                        altitudeAboveGround: Number.isFinite(visualAltitudeAboveSurface) ? visualAltitudeAboveSurface : 0.0
                    }
                });
            }
        }

        return true;
    }

    function refreshVehicleTelemetryOverlay(vehicleStates) {
        if (vehicleTelemetryOverlayEnabled !== true) {
            removeAllVehicleTelemetryMarkers();
            return;
        }

        const normalizedStates = normalizeVehiclesState(vehicleStates, false);
        const telemetryFeatures = [];
        for (const normalizedState of normalizedStates) {
            const altitudeMetrics = resolveVehicleAltitudeMetrics(normalizedState);
            const visualAltitudeAboveSurface = resolveVehicleMarkerAltitudeAboveRenderedSurface(normalizedState);
            const telemetryText = vehicleTelemetryTextFromState(normalizedState, altitudeMetrics);
            if (telemetryText.length <= 0) {
                continue;
            }
            telemetryFeatures.push({
                type: "Feature",
                geometry: {
                    type: "Point",
                    coordinates: [normalizedState.longitude, normalizedState.latitude]
                },
                properties: {
                    telemetryText: telemetryText,
                    altitudeAboveGround: Number.isFinite(visualAltitudeAboveSurface) ? visualAltitudeAboveSurface : 0.0
                }
            });
        }
        setVehicleTelemetryFeatureCollection(telemetryFeatures);
    }

    function applyVehiclesState(vehicleStates) {
        const normalizedStates = normalizeVehiclesState(vehicleStates, true);
        const telemetryStates = normalizeVehiclesState(vehicleStates, false);
        const telemetryStateById = new Map();
        for (const telemetryState of telemetryStates) {
            const telemetryVehicleId = telemetryState.id || "active";
            telemetryStateById.set(telemetryVehicleId, telemetryState);
        }
        pendingVehicleState = normalizedStates;

        if (!map || !mapLoaded) {
            return normalizedStates.length > 0;
        }

        if (normalizedStates.length > 0 && !map.getLayer(MISSION_3D_LAYER_ID)) {
            ensureMission3DLayer();
        }
        ensureVehicleSymbolLayer();
        ensureVehicleNumberLayer();
        ensureVehicleTelemetryLayer();

        const activeIds = new Set();
        const vehicleSymbolFeatures = [];
        const vehicleNumberFeatures = [];
        const vehicleTelemetryFeatures = [];
        const nowMs = Date.now();
        for (const normalizedState of normalizedStates) {
            const vehicleId = normalizedState.id || "active";
            activeIds.add(vehicleId);
            const telemetryState = telemetryStateById.get(vehicleId) || normalizedState;
            latestVehicleTelemetryStates.set(vehicleId, telemetryState);
            applySingleVehicleState(
                normalizedState,
                telemetryState,
                vehicleSymbolFeatures,
                vehicleNumberFeatures,
                vehicleTelemetryFeatures
            );
            recordVehicleTrailSample(telemetryState, nowMs);
        }

        setVehicleSymbolFeatureCollection(vehicleSymbolFeatures);
        setVehicleNumberFeatureCollection(vehicleNumberFeatures);
        setVehicleTelemetryFeatureCollection(vehicleTelemetryFeatures);

        for (const markerId of Array.from(vehicleMarkers.keys())) {
            if (!activeIds.has(markerId)) {
                removeVehicleMarkerById(markerId);
            }
        }

        for (const trailVehicleId of Array.from(vehicleTrailHistories.keys())) {
            if (!activeIds.has(trailVehicleId)) {
                vehicleTrailHistories.delete(trailVehicleId);
            }
        }

        for (const telemetryVehicleId of Array.from(latestVehicleTelemetryStates.keys())) {
            if (!activeIds.has(telemetryVehicleId)) {
                latestVehicleTelemetryStates.delete(telemetryVehicleId);
            }
        }

        for (const stableVehicleId of Array.from(vehicleStableRenderStates.keys())) {
            if (!activeIds.has(stableVehicleId)) {
                vehicleStableRenderStates.delete(stableVehicleId);
            }
        }
        for (const altitudeVehicleId of Array.from(vehicleMarkerAltitudeCache.keys())) {
            if (!activeIds.has(altitudeVehicleId)) {
                vehicleMarkerAltitudeCache.delete(altitudeVehicleId);
            }
        }

        if (activeIds.size === 0) {
            setMissionTrailGeometry([]);
            lastTrailGeometryRefreshMs = nowMs;
        } else {
            const elapsedMs = nowMs - lastTrailGeometryRefreshMs;
            const adaptiveRefreshIntervalMs = adaptiveTrailRefreshIntervalMs();
            const shouldRefreshTrails =
                !Number.isFinite(lastTrailGeometryRefreshMs) ||
                elapsedMs >= adaptiveRefreshIntervalMs;
            if (shouldRefreshTrails) {
                refreshVehicleTrailsInLayer();
                lastTrailGeometryRefreshMs = nowMs;
            }
        }

        pendingVehicleState = null;
        if (pendingCenterOnVehicleRequest) {
            centerOnVehicle(pendingCenterOnVehicleRequest);
        } else if (followVehicleEnabled === true && normalizedStates.length > 0) {
            const followState = findVehicleStateById(normalizedStates, followVehicleId);
            const fallbackState = followState || normalizedStates[0];
            if (shouldRefreshFollowCamera(nowMs, fallbackState)) {
                const qualityProfile = currentQualityProfile();
                lastFollowCameraUpdateMs = nowMs;
                centerOnVehicle({
                    id: fallbackState && fallbackState.id ? String(fallbackState.id) : "",
                    animate: true,
                    durationMs: qualityProfile.followCameraIntervalMs
                });
            }
        } else if (autoPanEnabled === true && normalizedStates.length > 0) {
            const autoPanState = findVehicleStateById(normalizedStates, followVehicleId) || normalizedStates[0];
            if (shouldRefreshAutoPanCamera(nowMs, autoPanState)) {
                const qualityProfile = currentQualityProfile();
                lastAutoPanCameraUpdateMs = nowMs;
                centerOnVehicle({
                    id: autoPanState.id ? String(autoPanState.id) : "",
                    animate: true,
                    durationMs: qualityProfile.autoPanCameraIntervalMs
                });
            }
        }
        requestSceneRepaint();
        return true;
    }

    function setFollowVehicleEnabled(enabled) {
        followVehicleEnabled = (enabled === true);
        followTrackingSuppressUntilMs = 0;
        autoPanTrackingSuppressUntilMs = 0;
        lastFollowCameraUpdateMs = 0;

        if (!followVehicleEnabled) {
            return true;
        }

        const normalizedStates = normalizeVehiclesState(
            window.__qgcVehiclesState ||
            pendingVehicleState ||
            (window.__qgcVehicleState ? [window.__qgcVehicleState] : []),
            true
        );

        if (normalizedStates.length === 0) {
            return true;
        }

        const followState = findVehicleStateById(normalizedStates, followVehicleId);
        const fallbackState = followState || normalizedStates[0];
        lastFollowCameraUpdateMs = Date.now();
        return centerOnVehicle({
            id: fallbackState && fallbackState.id ? String(fallbackState.id) : "",
            animate: false
        });
    }

    function setAutoPanEnabled(enabled) {
        autoPanEnabled = (enabled === true);
        autoPanTrackingSuppressUntilMs = 0;
        lastAutoPanCameraUpdateMs = 0;

        if (!autoPanEnabled || followVehicleEnabled === true) {
            return true;
        }

        const normalizedStates = normalizeVehiclesState(
            window.__qgcVehiclesState ||
            pendingVehicleState ||
            (window.__qgcVehicleState ? [window.__qgcVehicleState] : []),
            true
        );
        if (normalizedStates.length === 0) {
            return true;
        }

        const autoPanState = findVehicleStateById(normalizedStates, followVehicleId) || normalizedStates[0];
        if (!autoPanState) {
            return true;
        }

        if (isVehicleStateWithinViewport(autoPanState, AUTO_PAN_VIEWPORT_MARGIN_PX)) {
            return true;
        }

        lastAutoPanCameraUpdateMs = Date.now();
        return centerOnVehicle({
            id: autoPanState.id ? String(autoPanState.id) : "",
            animate: false
        });
    }

    function setDeclutterEnabled(enabled) {
        declutterEnabled = (enabled === true);
        applyDeclutterState();
        return true;
    }

    function setVehicleTelemetryOverlayEnabled(enabled) {
        vehicleTelemetryOverlayEnabled = (enabled === true);
        if (vehicleTelemetryOverlayEnabled !== true) {
            removeAllVehicleTelemetryMarkers();
            return true;
        }

        refreshVehicleTelemetryOverlay(
            window.__qgcVehiclesState ||
            pendingVehicleState ||
            (window.__qgcVehicleState ? [window.__qgcVehicleState] : [])
        );
        if (map) {
            requestSceneRepaint();
        }
        return true;
    }

    function setBuildingsEnabled(enabled) {
        buildingsEnabled = (enabled === true);
        applyBuildingVisibility(true);
        return true;
    }

    function setElevationEnabled(enabled) {
        elevationEnabled = (enabled === true);
        applyElevationState(true);
        return true;
    }

    function applyVehicleState(vehicleState) {
        if (!vehicleState) {
            pendingVehicleState = [];
            removeAllVehicleMarkers();
            clearVehicleTrailHistory();
            return false;
        }

        return applyVehiclesState([vehicleState]);
    }

    function removeVehicleMarker() {
        removeAllVehicleMarkers();
        clearVehicleTrailHistory();
    }

    function createMissionShader(gl, shaderType, source) {
        const shader = gl.createShader(shaderType);
        gl.shaderSource(shader, source);
        gl.compileShader(shader);
        if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
            const errorMessage = gl.getShaderInfoLog(shader);
            gl.deleteShader(shader);
            throw new Error("Mission layer shader compile failed: " + errorMessage);
        }
        return shader;
    }

    function createMissionProgram(gl) {
        const vertexSource = [
            "precision highp float;",
            "uniform mat4 u_matrix;",
            "uniform float u_pointSize;",
            "attribute vec3 a_position;",
            "void main() {",
            "    gl_Position = u_matrix * vec4(a_position, 1.0);",
            "    gl_PointSize = u_pointSize;",
            "}"
        ].join("\n");

        const fragmentSource = [
            "precision highp float;",
            "uniform vec4 u_color;",
            "uniform float u_renderMode;",
            "void main() {",
            "    if (u_renderMode > 0.5) {",
            "        vec2 uv = (gl_PointCoord * 2.0) - 1.0;",
            "        float radial = dot(uv, uv);",
            "        if (radial > 1.0) {",
            "            discard;",
            "        }",
            "        float nz = sqrt(max(0.0, 1.0 - radial));",
            "        vec3 normal = normalize(vec3(uv.x, uv.y, nz));",
            "        vec3 lightDirection = normalize(vec3(-0.36, -0.56, 0.74));",
            "        vec3 viewDirection = vec3(0.0, 0.0, 1.0);",
            "        float diffuse = 0.24 + (0.76 * max(dot(normal, lightDirection), 0.0));",
            "        vec3 reflected = reflect(-lightDirection, normal);",
            "        float specular = pow(max(dot(reflected, viewDirection), 0.0), 18.0);",
            "        float fresnel = pow(1.0 - max(nz, 0.0), 2.15);",
            "        vec3 baseColor = u_color.rgb * diffuse;",
            "        vec3 glow = vec3(0.15, 0.21, 0.28) * fresnel;",
            "        vec3 highlight = vec3(1.0) * (0.26 * specular);",
            "        vec3 shaded = baseColor + glow + highlight;",
            "        float edgeAlpha = 1.0 - smoothstep(0.82, 1.0, radial);",
            "        gl_FragColor = vec4(shaded, u_color.a * edgeAlpha);",
            "    } else {",
            "        gl_FragColor = u_color;",
            "    }",
            "}"
        ].join("\n");

        const vertexShader = createMissionShader(gl, gl.VERTEX_SHADER, vertexSource);
        const fragmentShader = createMissionShader(gl, gl.FRAGMENT_SHADER, fragmentSource);
        const program = gl.createProgram();
        gl.attachShader(program, vertexShader);
        gl.attachShader(program, fragmentShader);
        gl.bindAttribLocation(program, 0, "a_position");
        gl.linkProgram(program);
        if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
            const errorMessage = gl.getProgramInfoLog(program);
            gl.deleteProgram(program);
            gl.deleteShader(vertexShader);
            gl.deleteShader(fragmentShader);
            throw new Error("Mission layer program link failed: " + errorMessage);
        }

        gl.deleteShader(vertexShader);
        gl.deleteShader(fragmentShader);
        return {
            program: program,
            positionAttribute: 0,
            matrixUniform: gl.getUniformLocation(program, "u_matrix"),
            colorUniform: gl.getUniformLocation(program, "u_color"),
            pointSizeUniform: gl.getUniformLocation(program, "u_pointSize"),
            renderModeUniform: gl.getUniformLocation(program, "u_renderMode")
        };
    }

    function resetMissionLayerState() {
        missionLayerState = {
            gl: null,
            program: null,
            positionAttribute: 0,
            matrixUniform: null,
            colorUniform: null,
            pointSizeUniform: null,
            renderModeUniform: null,
            routeBuffer: null,
            verticalBuffer: null,
            verticalFallbackBuffer: null,
            directionBuffer: null,
            waypointBuffer: null,
            trailBuffers: [],
            routeVertices: new Float32Array(0),
            verticalVertices: new Float32Array(0),
            verticalFallbackVertices: new Float32Array(0),
            directionVertices: new Float32Array(0),
            waypointVertices: new Float32Array(0),
            trailBatches: [],
            routeVertexCount: 0,
            verticalVertexCount: 0,
            verticalFallbackVertexCount: 0,
            directionVertexCount: 0,
            waypointVertexCount: 0,
            originX: 0.0,
            originY: 0.0,
            originZ: 0.0
        };
    }

    function uploadMissionLayerBuffers() {
        if (!missionLayerState || !missionLayerState.gl) {
            return;
        }

        const gl = missionLayerState.gl;
        gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.routeBuffer);
        gl.bufferData(gl.ARRAY_BUFFER, missionLayerState.routeVertices, gl.DYNAMIC_DRAW);

        gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.verticalBuffer);
        gl.bufferData(gl.ARRAY_BUFFER, missionLayerState.verticalVertices, gl.DYNAMIC_DRAW);

        gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.verticalFallbackBuffer);
        gl.bufferData(gl.ARRAY_BUFFER, missionLayerState.verticalFallbackVertices, gl.DYNAMIC_DRAW);

        gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.directionBuffer);
        gl.bufferData(gl.ARRAY_BUFFER, missionLayerState.directionVertices, gl.DYNAMIC_DRAW);

        gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.waypointBuffer);
        gl.bufferData(gl.ARRAY_BUFFER, missionLayerState.waypointVertices, gl.DYNAMIC_DRAW);

        while (missionLayerState.trailBuffers.length < missionLayerState.trailBatches.length) {
            missionLayerState.trailBuffers.push(gl.createBuffer());
        }
        while (missionLayerState.trailBuffers.length > missionLayerState.trailBatches.length) {
            const bufferToDelete = missionLayerState.trailBuffers.pop();
            if (bufferToDelete) {
                gl.deleteBuffer(bufferToDelete);
            }
        }

        for (let i = 0; i < missionLayerState.trailBatches.length; i++) {
            const batch = missionLayerState.trailBatches[i];
            const buffer = missionLayerState.trailBuffers[i];
            if (!batch || !buffer) {
                continue;
            }
            gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
            gl.bufferData(gl.ARRAY_BUFFER, batch.vertices, gl.DYNAMIC_DRAW);
        }

        missionLayerNeedsUpload = false;
    }

    function setMissionLayerGeometry(routeVertices, verticalVertices, verticalFallbackVertices, directionVertices, waypointVertices, origin) {
        if (!missionLayerState) {
            resetMissionLayerState();
        }

        missionLayerState.routeVertices = routeVertices;
        missionLayerState.verticalVertices = verticalVertices;
        missionLayerState.verticalFallbackVertices = verticalFallbackVertices;
        missionLayerState.directionVertices = directionVertices;
        missionLayerState.waypointVertices = waypointVertices;
        missionLayerState.routeVertexCount = Math.floor(routeVertices.length / 3);
        missionLayerState.verticalVertexCount = Math.floor(verticalVertices.length / 3);
        missionLayerState.verticalFallbackVertexCount = Math.floor(verticalFallbackVertices.length / 3);
        missionLayerState.directionVertexCount = Math.floor(directionVertices.length / 3);
        missionLayerState.waypointVertexCount = Math.floor(waypointVertices.length / 3);
        missionLayerState.originX = origin && Number.isFinite(origin.x) ? origin.x : 0.0;
        missionLayerState.originY = origin && Number.isFinite(origin.y) ? origin.y : 0.0;
        missionLayerState.originZ = origin && Number.isFinite(origin.z) ? origin.z : 0.0;
        missionLayerNeedsUpload = true;

        if (missionLayerState.gl) {
            uploadMissionLayerBuffers();
        }
    }

    function setMissionTrailGeometry(trailBatches) {
        if (!missionLayerState) {
            resetMissionLayerState();
        }

        missionLayerState.trailBatches = Array.isArray(trailBatches) ? trailBatches : [];
        missionLayerNeedsUpload = true;
        if (missionLayerState.gl) {
            uploadMissionLayerBuffers();
        }
    }

    function hasStaticMissionGeometry() {
        return !!missionLayerState &&
            (missionLayerState.routeVertexCount > 0 ||
             missionLayerState.verticalVertexCount > 0 ||
             missionLayerState.verticalFallbackVertexCount > 0 ||
             missionLayerState.directionVertexCount > 0 ||
             missionLayerState.waypointVertexCount > 0);
    }

    function firstTrailSample() {
        for (const history of vehicleTrailHistories.values()) {
            if (!history || !Array.isArray(history.samples) || history.samples.length === 0) {
                continue;
            }
            return history.samples[0];
        }
        return null;
    }

    function resolveTrailOrigin() {
        if (!missionLayerState) {
            resetMissionLayerState();
        }

        if (hasStaticMissionGeometry()) {
            return {
                x: missionLayerState.originX,
                y: missionLayerState.originY,
                z: missionLayerState.originZ
            };
        }

        const sample = firstTrailSample();
        if (!sample) {
            return {
                x: missionLayerState.originX,
                y: missionLayerState.originY,
                z: missionLayerState.originZ
            };
        }

        missionLayerState.originX = sample.x;
        missionLayerState.originY = sample.y;
        missionLayerState.originZ = sample.z;
        return {
            x: sample.x,
            y: sample.y,
            z: sample.z
        };
    }

    function createTrailTerminalSample(normalizedVehicleState) {
        if (!normalizedVehicleState || !window.mapboxgl) {
            return null;
        }

        const latitude = Number(normalizedVehicleState.latitude);
        const longitude = Number(normalizedVehicleState.longitude);
        if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
            return null;
        }

        const renderAltitudeAmsl = resolveVehicleRenderAltitudeAmsl(normalizedVehicleState);
        const mercatorPoint = mapboxgl.MercatorCoordinate.fromLngLat(
            { lng: longitude, lat: latitude },
            renderAltitudeAmsl
        );
        if (!mercatorPoint) {
            return null;
        }

        return {
            x: mercatorPoint.x,
            y: mercatorPoint.y,
            z: mercatorPoint.z,
            latitude: latitude,
            longitude: longitude,
            heading: Number.isFinite(Number(normalizedVehicleState.heading))
                ? normalizeHeadingDegrees(Number(normalizedVehicleState.heading))
                : Number.NaN,
            renderAltitudeAmsl: renderAltitudeAmsl,
            timestampMs: monotonicNowMs()
        };
    }

    function buildVehicleTrailBatches(origin) {
        const batches = [];
        for (const history of vehicleTrailHistories.values()) {
            if (!history || !Array.isArray(history.samples) || history.samples.length < 2) {
                continue;
            }

            const samples = history.samples.slice();
            const latestTelemetryState = latestVehicleTelemetryStates.get(history.id);
            const terminalSample = createTrailTerminalSample(latestTelemetryState);
            if (terminalSample && samples.length > 0) {
                const lastSample = samples[samples.length - 1];
                const terminalHorizontalStepMeters = greatCircleDistanceMeters(
                    lastSample.latitude,
                    lastSample.longitude,
                    terminalSample.latitude,
                    terminalSample.longitude
                );
                const terminalVerticalStepMeters = Math.abs(
                    terminalSample.renderAltitudeAmsl - lastSample.renderAltitudeAmsl
                );
                if (terminalHorizontalStepMeters >= 0.18 || terminalVerticalStepMeters >= 0.12) {
                    samples.push(terminalSample);
                } else {
                    samples[samples.length - 1] = terminalSample;
                }
            }
            const renderSamples = samples;
            if (renderSamples.length < 2) {
                continue;
            }

            const referenceSample = renderSamples[Math.floor(renderSamples.length * 0.5)];
            const referenceLatitude = referenceSample && Number.isFinite(referenceSample.latitude)
                ? referenceSample.latitude
                : 0.0;
            const halfWidthWorld = Math.max(
                metersToMercatorUnits(0.5 * effectiveTrailLineDiameterMeters(), referenceLatitude),
                1e-10
            );

            const trailVertices = [];
            for (let i = 1; i < renderSamples.length; i++) {
                const prev = renderSamples[i - 1];
                const next = renderSamples[i];
                const start = {
                    x: prev.x - origin.x,
                    y: prev.y - origin.y,
                    z: prev.z - origin.z
                };
                const end = {
                    x: next.x - origin.x,
                    y: next.y - origin.y,
                    z: next.z - origin.z
                };
                appendTubeSegmentTriangles(
                    trailVertices,
                    start,
                    end,
                    halfWidthWorld,
                    currentMissionTubeRadialSegments()
                );
            }

            if (trailVertices.length < 9) {
                continue;
            }

            batches.push({
                color: Array.isArray(history.color) ? history.color.slice() : MISSION_ALTITUDE_COLOR.slice(),
                vertices: new Float32Array(trailVertices),
                vertexCount: Math.floor(trailVertices.length / 3)
            });
        }
        return batches;
    }

    function refreshVehicleTrailsInLayer() {
        if (!missionLayerState) {
            resetMissionLayerState();
        }

        if (!map || !mapLoaded || !map.getLayer(MISSION_3D_LAYER_ID)) {
            return;
        }

        const origin = resolveTrailOrigin();
        const trailBatches = buildVehicleTrailBatches(origin);
        setMissionTrailGeometry(trailBatches);
    }

    function appendTubeSegmentTriangles(triangleVertices, start, end, radiusWorld, radialSegments) {
        const deltaX = end.x - start.x;
        const deltaY = end.y - start.y;
        const deltaZ = end.z - start.z;
        const length = Math.sqrt((deltaX * deltaX) + (deltaY * deltaY) + (deltaZ * deltaZ));
        if (!Number.isFinite(length) || length <= 1e-12) {
            return;
        }

        const safeRadius = Math.max(radiusWorld, 1e-10);
        const segments = Math.max(3, Math.floor(radialSegments));
        const invLength = 1.0 / length;
        const dirX = deltaX * invLength;
        const dirY = deltaY * invLength;
        const dirZ = deltaZ * invLength;

        let refX = 0.0;
        let refY = 0.0;
        let refZ = 1.0;
        if (Math.abs(dirZ) > 0.92) {
            refX = 0.0;
            refY = 1.0;
            refZ = 0.0;
        }

        let uX = (dirY * refZ) - (dirZ * refY);
        let uY = (dirZ * refX) - (dirX * refZ);
        let uZ = (dirX * refY) - (dirY * refX);
        const uLength = Math.sqrt((uX * uX) + (uY * uY) + (uZ * uZ));
        if (!Number.isFinite(uLength) || uLength <= 1e-12) {
            return;
        }

        uX /= uLength;
        uY /= uLength;
        uZ /= uLength;

        let vX = (dirY * uZ) - (dirZ * uY);
        let vY = (dirZ * uX) - (dirX * uZ);
        let vZ = (dirX * uY) - (dirY * uX);
        const vLength = Math.sqrt((vX * vX) + (vY * vY) + (vZ * vZ));
        if (!Number.isFinite(vLength) || vLength <= 1e-12) {
            return;
        }

        vX /= vLength;
        vY /= vLength;
        vZ /= vLength;

        for (let segmentIndex = 0; segmentIndex < segments; segmentIndex++) {
            const angle0 = (segmentIndex / segments) * Math.PI * 2.0;
            const angle1 = ((segmentIndex + 1) / segments) * Math.PI * 2.0;
            const cos0 = Math.cos(angle0);
            const sin0 = Math.sin(angle0);
            const cos1 = Math.cos(angle1);
            const sin1 = Math.sin(angle1);

            const off0X = (uX * cos0 + vX * sin0) * safeRadius;
            const off0Y = (uY * cos0 + vY * sin0) * safeRadius;
            const off0Z = (uZ * cos0 + vZ * sin0) * safeRadius;
            const off1X = (uX * cos1 + vX * sin1) * safeRadius;
            const off1Y = (uY * cos1 + vY * sin1) * safeRadius;
            const off1Z = (uZ * cos1 + vZ * sin1) * safeRadius;

            const start0X = start.x + off0X;
            const start0Y = start.y + off0Y;
            const start0Z = start.z + off0Z;
            const start1X = start.x + off1X;
            const start1Y = start.y + off1Y;
            const start1Z = start.z + off1Z;
            const end0X = end.x + off0X;
            const end0Y = end.y + off0Y;
            const end0Z = end.z + off0Z;
            const end1X = end.x + off1X;
            const end1Y = end.y + off1Y;
            const end1Z = end.z + off1Z;

            triangleVertices.push(
                start0X, start0Y, start0Z,
                start1X, start1Y, start1Z,
                end0X, end0Y, end0Z,
                end0X, end0Y, end0Z,
                start1X, start1Y, start1Z,
                end1X, end1Y, end1Z
            );
        }
    }

    function appendDashedTubeSegmentTriangles(
            triangleVertices,
            start,
            end,
            radiusWorld,
            radialSegments,
            dashLengthWorld,
            dashGapWorld) {
        const deltaX = end.x - start.x;
        const deltaY = end.y - start.y;
        const deltaZ = end.z - start.z;
        const length = Math.sqrt((deltaX * deltaX) + (deltaY * deltaY) + (deltaZ * deltaZ));
        if (!Number.isFinite(length) || length <= 1e-12) {
            return;
        }

        const safeDashLength = Math.max(Number(dashLengthWorld), 1e-9);
        const safeDashGap = Math.max(Number(dashGapWorld), 0.0);
        const stepLength = safeDashLength + safeDashGap;
        if (!Number.isFinite(stepLength) || stepLength <= 1e-12) {
            appendTubeSegmentTriangles(triangleVertices, start, end, radiusWorld, radialSegments);
            return;
        }

        const invLength = 1.0 / length;
        const dirX = deltaX * invLength;
        const dirY = deltaY * invLength;
        const dirZ = deltaZ * invLength;

        let cursor = 0.0;
        while (cursor < length - 1e-12) {
            const dashStart = cursor;
            const dashEnd = Math.min(length, dashStart + safeDashLength);
            if (dashEnd - dashStart > 1e-12) {
                const segStart = {
                    x: start.x + (dirX * dashStart),
                    y: start.y + (dirY * dashStart),
                    z: start.z + (dirZ * dashStart)
                };
                const segEnd = {
                    x: start.x + (dirX * dashEnd),
                    y: start.y + (dirY * dashEnd),
                    z: start.z + (dirZ * dashEnd)
                };
                appendTubeSegmentTriangles(
                    triangleVertices,
                    segStart,
                    segEnd,
                    radiusWorld,
                    radialSegments
                );
            }
            cursor += stepLength;
        }
    }

    function buildMissionRouteTriangles(triangleVertices, points, halfWidthWorld) {
        const radialSegments = currentMissionTubeRadialSegments();
        for (let index = 1; index < points.length; index++) {
            appendTubeSegmentTriangles(
                triangleVertices,
                points[index - 1],
                points[index],
                halfWidthWorld,
                radialSegments
            );
        }
    }

    function appendSegmentArrayTriangles(triangleVertices, segmentArray, halfWidthWorld, origin) {
        const radialSegments = currentMissionTubeRadialSegments();
        for (const segment of segmentArray) {
            const start = {
                x: segment.sx - origin.x,
                y: segment.sy - origin.y,
                z: segment.sz - origin.z
            };
            const end = {
                x: segment.ex - origin.x,
                y: segment.ey - origin.y,
                z: segment.ez - origin.z
            };
            appendTubeSegmentTriangles(
                triangleVertices,
                start,
                end,
                halfWidthWorld,
                radialSegments
            );
        }
    }

    function appendDashedSegmentArrayTriangles(triangleVertices, segmentArray, halfWidthWorld, origin) {
        const radialSegments = currentMissionTubeRadialSegments();
        for (const segment of segmentArray) {
            const start = {
                x: segment.sx - origin.x,
                y: segment.sy - origin.y,
                z: segment.sz - origin.z
            };
            const end = {
                x: segment.ex - origin.x,
                y: segment.ey - origin.y,
                z: segment.ez - origin.z
            };
            const latitudeForScale = Number.isFinite(Number(segment.latitude))
                ? Number(segment.latitude)
                : 0.0;
            const dashLengthWorld = Math.max(
                metersToMercatorUnits(MISSION_RTL_DASH_LENGTH_METERS, latitudeForScale),
                halfWidthWorld * 1.2
            );
            const dashGapWorld = Math.max(
                metersToMercatorUnits(MISSION_RTL_DASH_GAP_METERS, latitudeForScale),
                halfWidthWorld * 0.9
            );
            appendDashedTubeSegmentTriangles(
                triangleVertices,
                start,
                end,
                halfWidthWorld,
                radialSegments,
                dashLengthWorld,
                dashGapWorld
            );
        }
    }

    function appendConeTriangles(triangleVertices, center, direction, coneLengthWorld, coneRadiusWorld, radialSegments) {
        if (!center || !direction) {
            return;
        }

        const length = Math.max(Number(coneLengthWorld), 1e-12);
        const radius = Math.max(Number(coneRadiusWorld), 1e-12);
        const segments = Math.max(6, Math.floor(radialSegments));

        const dirLength = Math.sqrt(
            (direction.x * direction.x) +
            (direction.y * direction.y) +
            (direction.z * direction.z)
        );
        if (!Number.isFinite(dirLength) || dirLength <= 1e-12) {
            return;
        }

        const dirX = direction.x / dirLength;
        const dirY = direction.y / dirLength;
        const dirZ = direction.z / dirLength;

        let refX = 0.0;
        let refY = 0.0;
        let refZ = 1.0;
        if (Math.abs(dirZ) > 0.92) {
            refX = 0.0;
            refY = 1.0;
            refZ = 0.0;
        }

        let uX = (dirY * refZ) - (dirZ * refY);
        let uY = (dirZ * refX) - (dirX * refZ);
        let uZ = (dirX * refY) - (dirY * refX);
        const uLength = Math.sqrt((uX * uX) + (uY * uY) + (uZ * uZ));
        if (!Number.isFinite(uLength) || uLength <= 1e-12) {
            return;
        }
        uX /= uLength;
        uY /= uLength;
        uZ /= uLength;

        let vX = (dirY * uZ) - (dirZ * uY);
        let vY = (dirZ * uX) - (dirX * uZ);
        let vZ = (dirX * uY) - (dirY * uX);
        const vLength = Math.sqrt((vX * vX) + (vY * vY) + (vZ * vZ));
        if (!Number.isFinite(vLength) || vLength <= 1e-12) {
            return;
        }
        vX /= vLength;
        vY /= vLength;
        vZ /= vLength;

        const halfLength = 0.5 * length;
        const tip = {
            x: center.x + (dirX * halfLength),
            y: center.y + (dirY * halfLength),
            z: center.z + (dirZ * halfLength)
        };
        const baseCenter = {
            x: center.x - (dirX * halfLength),
            y: center.y - (dirY * halfLength),
            z: center.z - (dirZ * halfLength)
        };

        for (let segmentIndex = 0; segmentIndex < segments; segmentIndex++) {
            const angle0 = (segmentIndex / segments) * Math.PI * 2.0;
            const angle1 = ((segmentIndex + 1) / segments) * Math.PI * 2.0;

            const cos0 = Math.cos(angle0);
            const sin0 = Math.sin(angle0);
            const cos1 = Math.cos(angle1);
            const sin1 = Math.sin(angle1);

            const ring0 = {
                x: baseCenter.x + ((uX * cos0 + vX * sin0) * radius),
                y: baseCenter.y + ((uY * cos0 + vY * sin0) * radius),
                z: baseCenter.z + ((uZ * cos0 + vZ * sin0) * radius)
            };
            const ring1 = {
                x: baseCenter.x + ((uX * cos1 + vX * sin1) * radius),
                y: baseCenter.y + ((uY * cos1 + vY * sin1) * radius),
                z: baseCenter.z + ((uZ * cos1 + vZ * sin1) * radius)
            };

            // Cone side
            triangleVertices.push(
                tip.x, tip.y, tip.z,
                ring0.x, ring0.y, ring0.z,
                ring1.x, ring1.y, ring1.z
            );

            // Base cap
            triangleVertices.push(
                baseCenter.x, baseCenter.y, baseCenter.z,
                ring1.x, ring1.y, ring1.z,
                ring0.x, ring0.y, ring0.z
            );
        }
    }

    function _emptyMissionGeometry() {
        return {
            routeVertices: new Float32Array(0),
            verticalVertices: new Float32Array(0),
            verticalFallbackVertices: new Float32Array(0),
            directionVertices: new Float32Array(0),
            waypointVertices: new Float32Array(0),
            debugLabels: [],
            directionArrows: [],
            origin: { x: 0.0, y: 0.0, z: 0.0 }
        };
    }

    function buildMissionGeometry(missionDataOrList) {
        const routeVertices = [];
        const verticalVertices = [];
        const verticalFallbackVertices = [];
        const directionVertices = [];
        const waypointVertices = [];
        const debugLabels = [];
        const directionArrows = [];
        const missionLineRadiusMeters = 0.5 * effectiveMissionLineDiameterMeters();
        let origin = null;
        let hasAnyGeometry = false;

        if (!map || !window.mapboxgl) {
            return _emptyMissionGeometry();
        }

        const missions = Array.isArray(missionDataOrList) ? missionDataOrList : [missionDataOrList];
        for (const missionData of missions) {
            if (!missionData || !Array.isArray(missionData.waypoints) || missionData.waypoints.length === 0) {
                continue;
            }

            const altitudeBiasMeters = Number.isFinite(Number(missionData.altitudeBiasMeters))
                ? Number(missionData.altitudeBiasMeters)
                : 0.0;
            const homeAltitudeAmsl = Number.isFinite(Number(missionData.homeAltitudeAmsl))
                ? Number(missionData.homeAltitudeAmsl)
                : 0.0;
            const visualHomeAltitudeAmsl = missionVisualHomeAltitudeAmsl(missionData);
            const landingPatternsByVisualIndex = new Map();
            if (Array.isArray(missionData.landingPatterns)) {
                for (const landingPattern of missionData.landingPatterns) {
                    if (!landingPattern || landingPattern.type !== "fwLandingPattern") {
                        continue;
                    }
                    if (!Number.isFinite(Number(landingPattern.visualIndex))) {
                        continue;
                    }
                    const adjustedLandingPattern = Object.assign({}, landingPattern);
                    if (Number.isFinite(visualHomeAltitudeAmsl) && Number.isFinite(homeAltitudeAmsl)) {
                        adjustedLandingPattern.finalApproachAltitudeAmsl = resolveMissionLogicalRenderAltitudeAmsl(
                            Number(landingPattern.finalApproachAltitudeAmsl),
                            homeAltitudeAmsl,
                            visualHomeAltitudeAmsl,
                            "RELATIVE",
                            Number(landingPattern.finalApproachAltitudeAmsl) - homeAltitudeAmsl,
                            false
                        );
                        adjustedLandingPattern.slopeStartAltitudeAmsl = resolveMissionLogicalRenderAltitudeAmsl(
                            Number(landingPattern.slopeStartAltitudeAmsl),
                            homeAltitudeAmsl,
                            visualHomeAltitudeAmsl,
                            "RELATIVE",
                            Number(landingPattern.slopeStartAltitudeAmsl) - homeAltitudeAmsl,
                            false
                        );
                        adjustedLandingPattern.landingAltitudeAmsl = resolveMissionLogicalRenderAltitudeAmsl(
                            Number(landingPattern.landingAltitudeAmsl),
                            homeAltitudeAmsl,
                            visualHomeAltitudeAmsl,
                            "RELATIVE",
                            Number(landingPattern.landingAltitudeAmsl) - homeAltitudeAmsl,
                            false
                        );
                    }
                    landingPatternsByVisualIndex.set(Number(landingPattern.visualIndex), adjustedLandingPattern);
                }
            }
            const routePointsWorld = [];
            const routePointsMeta = [];
            const verticalSegments = [];
            const verticalFallbackSegments = [];
            const verticalDashedSegments = [];
            const verticalDashedFallbackSegments = [];
            const directionConesWorld = [];

            for (const waypoint of missionData.waypoints) {
                const isSyntheticReturnHome = waypoint.syntheticReturnHome === true;
                const logicalRouteAltitudeAmsl = (
                    Number.isFinite(Number(waypoint.routeAltitudeAmsl))
                        ? Number(waypoint.routeAltitudeAmsl)
                        : Number(waypoint.altitudeAmsl)
                ) + altitudeBiasMeters;
                const logicalDisplayAltitudeAmsl = (
                    Number.isFinite(Number(waypoint.displayAltitudeAmsl))
                        ? Number(waypoint.displayAltitudeAmsl)
                        : Number(waypoint.altitudeAmsl)
                ) + altitudeBiasMeters;
                const routeLogicalRenderAltitudeAmsl = resolveMissionLogicalRenderAltitudeAmsl(
                    logicalRouteAltitudeAmsl,
                    homeAltitudeAmsl,
                    visualHomeAltitudeAmsl,
                    waypoint.routeFrameType,
                    waypoint.routeInputAltitudeMeters,
                    isSyntheticReturnHome
                );
                const displayLogicalRenderAltitudeAmsl = resolveMissionLogicalRenderAltitudeAmsl(
                    logicalDisplayAltitudeAmsl,
                    homeAltitudeAmsl,
                    visualHomeAltitudeAmsl,
                    waypoint.frameType,
                    waypoint.inputAltitudeMeters,
                    isSyntheticReturnHome
                );
                const routeRenderAltitudeAmsl = sceneRenderAltitudeMeters(routeLogicalRenderAltitudeAmsl, homeAltitudeAmsl);
                const displayRenderAltitudeAmsl = sceneRenderAltitudeMeters(displayLogicalRenderAltitudeAmsl, homeAltitudeAmsl);
                const groundResolution = resolveGroundAltitudeAmsl(waypoint, homeAltitudeAmsl);
                const groundRenderAltitudeAmsl = groundResolution.groundRenderAltitudeAmsl;
                const groundLineRenderAltitudeAmsl = groundRenderAltitudeAmsl + GROUND_ATTACH_EPSILON_METERS;
                const routeMercatorPoint = mapboxgl.MercatorCoordinate.fromLngLat(
                    { lng: waypoint.longitude, lat: waypoint.latitude },
                    routeRenderAltitudeAmsl
                );
                const displayMercatorPoint = mapboxgl.MercatorCoordinate.fromLngLat(
                    { lng: waypoint.longitude, lat: waypoint.latitude },
                    displayRenderAltitudeAmsl
                );
                const groundPoint = mapboxgl.MercatorCoordinate.fromLngLat(
                    { lng: waypoint.longitude, lat: waypoint.latitude },
                    groundLineRenderAltitudeAmsl
                );
                if (!routeMercatorPoint || !displayMercatorPoint || !groundPoint) {
                    continue;
                }

                routePointsWorld.push({
                    x: routeMercatorPoint.x,
                    y: routeMercatorPoint.y,
                    z: routeMercatorPoint.z
                });
                routePointsMeta.push({
                    visualIndex: Number.isFinite(Number(waypoint.visualIndex)) ? Number(waypoint.visualIndex) : -1,
                    latitude: waypoint.latitude,
                    longitude: waypoint.longitude,
                    x: routeMercatorPoint.x,
                    y: routeMercatorPoint.y,
                    z: routeMercatorPoint.z,
                    markerX: displayMercatorPoint.x,
                    markerY: displayMercatorPoint.y,
                    markerZ: displayMercatorPoint.z,
                    sourceAltitudeAmsl: routeLogicalRenderAltitudeAmsl,
                    renderAltitudeAmsl: routeRenderAltitudeAmsl,
                    displayAltitudeAmsl: displayRenderAltitudeAmsl,
                    groundRenderAltitudeAmsl: groundRenderAltitudeAmsl,
                    syntheticReturnHome: isSyntheticReturnHome,
                    hideMarker: waypoint.hideMarker === true,
                    landCommand: waypoint.landCommand === true,
                    suppressVerticalLine: waypoint.suppressVerticalLine === true
                });

                if (waypoint.suppressVerticalLine !== true) {
                    const verticalTopPoint = (waypoint.landCommand === true)
                        ? routeMercatorPoint
                        : displayMercatorPoint;
                    if (groundResolution.validTerrain) {
                        const targetSegments = isSyntheticReturnHome ? verticalDashedSegments : verticalSegments;
                        targetSegments.push({
                            sx: groundPoint.x,
                            sy: groundPoint.y,
                            sz: groundPoint.z,
                            ex: verticalTopPoint.x,
                            ey: verticalTopPoint.y,
                            ez: verticalTopPoint.z,
                            latitude: waypoint.latitude
                        });
                    } else {
                        const targetSegments = isSyntheticReturnHome ? verticalDashedFallbackSegments : verticalFallbackSegments;
                        targetSegments.push({
                            sx: groundPoint.x,
                            sy: groundPoint.y,
                            sz: groundPoint.z,
                            ex: verticalTopPoint.x,
                            ey: verticalTopPoint.y,
                            ez: verticalTopPoint.z,
                            latitude: waypoint.latitude
                        });
                    }
                }

                if (!isSyntheticReturnHome && waypoint.hideMarker !== true) {
                    if (ENABLE_MISSION_WAYPOINT_LABELS) {
                        debugLabels.push({
                            longitude: waypoint.longitude,
                            latitude: waypoint.latitude,
                            altitudeAboveGround: Math.max(0.0, displayRenderAltitudeAmsl - groundRenderAltitudeAmsl),
                            text: missionDebugText(waypoint, homeAltitudeAmsl)
                        });
                    }
                }
            }

            const routeSegments = [];
            if (routePointsMeta.length >= 2) {
                for (let routeIndex = 1; routeIndex < routePointsMeta.length; routeIndex++) {
                    const startPoint = routePointsMeta[routeIndex - 1];
                    const endPoint = routePointsMeta[routeIndex];
                    if (!startPoint || !endPoint) {
                        continue;
                    }
                    const landingPattern = landingPatternsByVisualIndex.get(Number(endPoint.visualIndex));
                    if (landingPattern) {
                        const landingSamples = buildFixedWingLandingRouteSamples(startPoint, landingPattern);
                        if (Array.isArray(landingSamples) && landingSamples.length >= 2) {
                            appendGeoPolylineAsRouteSegments(routeSegments, landingSamples, homeAltitudeAmsl);
                            continue;
                        }
                    }

                    routeSegments.push({
                        startLatitude: startPoint.latitude,
                        startLongitude: startPoint.longitude,
                        endLatitude: endPoint.latitude,
                        endLongitude: endPoint.longitude,
                        startX: startPoint.x,
                        startY: startPoint.y,
                        startZ: startPoint.z,
                        endX: endPoint.x,
                        endY: endPoint.y,
                        endZ: endPoint.z,
                        startAltitudeAmsl: startPoint.renderAltitudeAmsl,
                        endAltitudeAmsl: endPoint.renderAltitudeAmsl,
                        startGroundAmsl: startPoint.groundRenderAltitudeAmsl,
                        endGroundAmsl: endPoint.groundRenderAltitudeAmsl,
                        syntheticReturnHome: endPoint.syntheticReturnHome === true
                    });
                }
            }

            if (Array.isArray(missionData.directionArrows) && routeSegments.length > 0) {
                for (const arrowSegment of missionData.directionArrows) {
                    if (!arrowSegment) {
                        continue;
                    }

                    const coord1Latitude = Number(arrowSegment.coord1Latitude);
                    const coord1Longitude = Number(arrowSegment.coord1Longitude);
                    const coord2Latitude = Number(arrowSegment.coord2Latitude);
                    const coord2Longitude = Number(arrowSegment.coord2Longitude);
                    if (!Number.isFinite(coord1Latitude) ||
                            !Number.isFinite(coord1Longitude) ||
                            !Number.isFinite(coord2Latitude) ||
                            !Number.isFinite(coord2Longitude)) {
                        continue;
                    }

                    const matchedSegment = findBestRouteSegmentForArrow(routeSegments, {
                        coord1Latitude: coord1Latitude,
                        coord1Longitude: coord1Longitude,
                        coord2Latitude: coord2Latitude,
                        coord2Longitude: coord2Longitude
                    });
                    if (!matchedSegment) {
                        continue;
                    }

                    const t = MISSION_DIRECTION_ARROW_FRACTION;
                    const interpolatedMercatorX = matchedSegment.startX + (t * (matchedSegment.endX - matchedSegment.startX));
                    const interpolatedMercatorY = matchedSegment.startY + (t * (matchedSegment.endY - matchedSegment.startY));
                    let arrowLatitude = Number.NaN;
                    let arrowLongitude = Number.NaN;

                    try {
                        const mercatorCoordinate = new mapboxgl.MercatorCoordinate(interpolatedMercatorX, interpolatedMercatorY, 0.0);
                        const lngLat = mercatorCoordinate.toLngLat();
                        if (lngLat && Number.isFinite(Number(lngLat.lat)) && Number.isFinite(Number(lngLat.lng))) {
                            arrowLatitude = clampLatitude(Number(lngLat.lat));
                            arrowLongitude = normalizeLongitude(Number(lngLat.lng));
                        }
                    } catch (_error) {
                        // Fall through to geographic interpolation fallback.
                    }

                    if (!Number.isFinite(arrowLatitude) || !Number.isFinite(arrowLongitude)) {
                        const fallbackCoordinate = interpolateGreatCircle(
                            matchedSegment.startLatitude,
                            matchedSegment.startLongitude,
                            matchedSegment.endLatitude,
                            matchedSegment.endLongitude,
                            t
                        );
                        arrowLatitude = fallbackCoordinate.latitude;
                        arrowLongitude = fallbackCoordinate.longitude;
                    }

                    const arrowAltitudeAmsl = matchedSegment.startAltitudeAmsl +
                        (t * (matchedSegment.endAltitudeAmsl - matchedSegment.startAltitudeAmsl));
                    const arrowX = matchedSegment.startX + (t * (matchedSegment.endX - matchedSegment.startX));
                    const arrowY = matchedSegment.startY + (t * (matchedSegment.endY - matchedSegment.startY));
                    const arrowZ = matchedSegment.startZ + (t * (matchedSegment.endZ - matchedSegment.startZ));
                    const sampledGroundAmsl = sampleTerrainAltitudeAmsl(
                        arrowLongitude,
                        arrowLatitude,
                        true
                    );
                    const fallbackGroundAmsl = matchedSegment.startGroundAmsl +
                        (t * (matchedSegment.endGroundAmsl - matchedSegment.startGroundAmsl));
                    const arrowGroundAmsl = Number.isFinite(sampledGroundAmsl)
                        ? sampledGroundAmsl
                        : (Number.isFinite(fallbackGroundAmsl) ? fallbackGroundAmsl : homeAltitudeAmsl);
                    const arrowAltitudeAboveGround = Math.max(0.0, arrowAltitudeAmsl - arrowGroundAmsl);
                    const arrowBearing = bearingDegrees(
                        matchedSegment.startLatitude,
                        matchedSegment.startLongitude,
                        matchedSegment.endLatitude,
                        matchedSegment.endLongitude
                    );

                    directionArrows.push({
                        latitude: arrowLatitude,
                        longitude: arrowLongitude,
                        altitudeAboveGround: arrowAltitudeAboveGround,
                        bearingDegrees: arrowBearing
                    });

                    directionConesWorld.push({
                        x: arrowX,
                        y: arrowY,
                        z: arrowZ,
                        latitude: arrowLatitude,
                        direction: {
                            x: matchedSegment.endX - matchedSegment.startX,
                            y: matchedSegment.endY - matchedSegment.startY,
                            z: matchedSegment.endZ - matchedSegment.startZ
                        }
                    });
                }
            }

            if (routePointsWorld.length < 1) {
                continue;
            }

            if (!origin) {
                origin = {
                    x: routePointsWorld[0].x,
                    y: routePointsWorld[0].y,
                    z: routePointsWorld[0].z
                };
            }

            const routePointsLocal = routePointsWorld.map(function (point) {
                return {
                    x: point.x - origin.x,
                    y: point.y - origin.y,
                    z: point.z - origin.z
                };
            });
            const routeRadialSegments = currentMissionTubeRadialSegments();
            const directionConeRadialSegments = currentMissionDirectionConeRadialSegments();

            const referenceLatitude = missionData.waypoints.length > 0
                ? missionData.waypoints[0].latitude
                : 0.0;
            const lineHalfWidthWorld = Math.max(
                metersToMercatorUnits(missionLineRadiusMeters, referenceLatitude),
                1e-10
            );

            for (let pointIndex = 0; pointIndex < routePointsLocal.length; pointIndex++) {
                const pointMeta = routePointsMeta[pointIndex];
                if (!pointMeta) {
                    continue;
                }
                if (pointMeta && pointMeta.hideMarker === true) {
                    continue;
                }
                waypointVertices.push(
                    pointMeta.markerX - origin.x,
                    pointMeta.markerY - origin.y,
                    pointMeta.markerZ - origin.z
                );
            }

            for (const routeSegment of routeSegments) {
                if (!routeSegment) {
                    continue;
                }

                const startPoint = {
                    x: routeSegment.startX - origin.x,
                    y: routeSegment.startY - origin.y,
                    z: routeSegment.startZ - origin.z
                };
                const endPoint = {
                    x: routeSegment.endX - origin.x,
                    y: routeSegment.endY - origin.y,
                    z: routeSegment.endZ - origin.z
                };

                const isRtlReturnSegment = routeSegment.syntheticReturnHome === true;
                if (isRtlReturnSegment) {
                    const latitudeForScale = 0.5 * (Number(routeSegment.startLatitude) + Number(routeSegment.endLatitude));
                    const dashLengthWorld = Math.max(
                        metersToMercatorUnits(MISSION_RTL_DASH_LENGTH_METERS, latitudeForScale),
                        lineHalfWidthWorld * 1.2
                    );
                    const dashGapWorld = Math.max(
                        metersToMercatorUnits(MISSION_RTL_DASH_GAP_METERS, latitudeForScale),
                        lineHalfWidthWorld * 0.9
                    );
                    appendDashedTubeSegmentTriangles(
                        routeVertices,
                        startPoint,
                        endPoint,
                        lineHalfWidthWorld,
                        routeRadialSegments,
                        dashLengthWorld,
                        dashGapWorld
                    );
                } else {
                    appendTubeSegmentTriangles(
                        routeVertices,
                        startPoint,
                        endPoint,
                        lineHalfWidthWorld,
                        routeRadialSegments
                    );
                }
            }

            appendSegmentArrayTriangles(verticalVertices, verticalSegments, lineHalfWidthWorld, origin);
            appendSegmentArrayTriangles(verticalFallbackVertices, verticalFallbackSegments, lineHalfWidthWorld, origin);
            appendDashedSegmentArrayTriangles(verticalVertices, verticalDashedSegments, lineHalfWidthWorld, origin);
            appendDashedSegmentArrayTriangles(verticalFallbackVertices, verticalDashedFallbackSegments, lineHalfWidthWorld, origin);

            for (const coneWorld of directionConesWorld) {
                const coneCenterLocal = {
                    x: coneWorld.x - origin.x,
                    y: coneWorld.y - origin.y,
                    z: coneWorld.z - origin.z
                };
                const coneLengthWorld = Math.max(
                    metersToMercatorUnits(MISSION_DIRECTION_CONE_LENGTH_METERS, coneWorld.latitude),
                    lineHalfWidthWorld * 3.0
                );
                const coneRadiusWorld = Math.max(
                    metersToMercatorUnits(MISSION_DIRECTION_CONE_RADIUS_METERS, coneWorld.latitude),
                    lineHalfWidthWorld * 1.2
                );
                appendConeTriangles(
                    directionVertices,
                    coneCenterLocal,
                    coneWorld.direction,
                    coneLengthWorld,
                    coneRadiusWorld,
                    directionConeRadialSegments
                );
            }

            hasAnyGeometry = true;
        }

        if (!hasAnyGeometry || !origin) {
            return _emptyMissionGeometry();
        }

        return {
            routeVertices: new Float32Array(routeVertices),
            verticalVertices: new Float32Array(verticalVertices),
            verticalFallbackVertices: new Float32Array(verticalFallbackVertices),
            directionVertices: new Float32Array(directionVertices),
            waypointVertices: new Float32Array(waypointVertices),
            debugLabels: debugLabels,
            directionArrows: directionArrows,
            origin: origin
        };
    }

    function ensureMission3DLayer() {
        if (!map || !mapLoaded || !window.mapboxgl) {
            return false;
        }

        if (map.getLayer(MISSION_3D_LAYER_ID)) {
            return true;
        }

        resetMissionLayerState();

        mission3DLayer = {
            id: MISSION_3D_LAYER_ID,
            type: "custom",
            renderingMode: "3d",
            onAdd: function (_map, gl) {
                try {
                    const shaderProgram = createMissionProgram(gl);
                    missionLayerState.gl = gl;
                    missionLayerState.program = shaderProgram.program;
                    missionLayerState.positionAttribute = shaderProgram.positionAttribute;
                    missionLayerState.matrixUniform = shaderProgram.matrixUniform;
                    missionLayerState.colorUniform = shaderProgram.colorUniform;
                    missionLayerState.pointSizeUniform = shaderProgram.pointSizeUniform;
                    missionLayerState.renderModeUniform = shaderProgram.renderModeUniform;
                    missionLayerState.routeBuffer = gl.createBuffer();
                    missionLayerState.verticalBuffer = gl.createBuffer();
                    missionLayerState.verticalFallbackBuffer = gl.createBuffer();
                    missionLayerState.directionBuffer = gl.createBuffer();
                    missionLayerState.waypointBuffer = gl.createBuffer();
                    uploadMissionLayerBuffers();
                } catch (error) {
                    console.warn("mission layer onAdd failed:", error);
                }
            },
            render: function (gl, matrix) {
                if (!missionLayerState || !missionLayerState.program) {
                    return;
                }

                if (missionLayerNeedsUpload) {
                    uploadMissionLayerBuffers();
                }

                const drawMatrix = matrixWithTranslation(
                    matrix,
                    missionLayerState.originX,
                    missionLayerState.originY,
                    missionLayerState.originZ
                );

                gl.useProgram(missionLayerState.program);
                gl.uniformMatrix4fv(missionLayerState.matrixUniform, false, drawMatrix);
                gl.enable(gl.BLEND);
                gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
                gl.enable(gl.DEPTH_TEST);
                gl.depthMask(true);
                gl.enableVertexAttribArray(missionLayerState.positionAttribute);
                const missionColorIntensity = currentMissionColorIntensity();
                const routeColor = colorWithIntensity(MISSION_ROUTE_COLOR, missionColorIntensity);
                const altitudeColor = colorWithIntensity(MISSION_ALTITUDE_COLOR, missionColorIntensity);
                const altitudeFallbackColor = colorWithIntensity(MISSION_ALTITUDE_FALLBACK_COLOR, missionColorIntensity);
                const waypointHaloColor = colorWithIntensity(MISSION_WAYPOINT_HALO_COLOR, missionColorIntensity);
                const waypointCoreColor = colorWithIntensity(MISSION_WAYPOINT_CORE_COLOR, missionColorIntensity);

                if (missionLayerState.routeVertexCount >= 3) {
                    gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.routeBuffer);
                    gl.vertexAttribPointer(missionLayerState.positionAttribute, 3, gl.FLOAT, false, 0, 0);
                    gl.uniform4f(
                        missionLayerState.colorUniform,
                        routeColor[0],
                        routeColor[1],
                        routeColor[2],
                        routeColor[3]
                    );
                    gl.uniform1f(missionLayerState.renderModeUniform, 0.0);
                    gl.uniform1f(missionLayerState.pointSizeUniform, 1.0);
                    gl.drawArrays(gl.TRIANGLES, 0, missionLayerState.routeVertexCount);
                }

                if (missionLayerState.verticalVertexCount >= 3) {
                    gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.verticalBuffer);
                    gl.vertexAttribPointer(missionLayerState.positionAttribute, 3, gl.FLOAT, false, 0, 0);
                    gl.uniform4f(
                        missionLayerState.colorUniform,
                        altitudeColor[0],
                        altitudeColor[1],
                        altitudeColor[2],
                        altitudeColor[3]
                    );
                    gl.uniform1f(missionLayerState.renderModeUniform, 0.0);
                    gl.uniform1f(missionLayerState.pointSizeUniform, 1.0);
                    gl.drawArrays(gl.TRIANGLES, 0, missionLayerState.verticalVertexCount);
                }

                if (missionLayerState.verticalFallbackVertexCount >= 3) {
                    gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.verticalFallbackBuffer);
                    gl.vertexAttribPointer(missionLayerState.positionAttribute, 3, gl.FLOAT, false, 0, 0);
                    gl.uniform4f(
                        missionLayerState.colorUniform,
                        altitudeFallbackColor[0],
                        altitudeFallbackColor[1],
                        altitudeFallbackColor[2],
                        altitudeFallbackColor[3]
                    );
                    gl.uniform1f(missionLayerState.renderModeUniform, 0.0);
                    gl.uniform1f(missionLayerState.pointSizeUniform, 1.0);
                    gl.drawArrays(gl.TRIANGLES, 0, missionLayerState.verticalFallbackVertexCount);
                }

                if (missionLayerState.directionVertexCount >= 3) {
                    gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.directionBuffer);
                    gl.vertexAttribPointer(missionLayerState.positionAttribute, 3, gl.FLOAT, false, 0, 0);
                    gl.uniform4f(
                        missionLayerState.colorUniform,
                        altitudeColor[0],
                        altitudeColor[1],
                        altitudeColor[2],
                        altitudeColor[3]
                    );
                    gl.uniform1f(missionLayerState.renderModeUniform, 0.0);
                    gl.uniform1f(missionLayerState.pointSizeUniform, 1.0);
                    gl.drawArrays(gl.TRIANGLES, 0, missionLayerState.directionVertexCount);
                }

                if (!declutterEnabled &&
                        Array.isArray(missionLayerState.trailBatches) &&
                        missionLayerState.trailBatches.length > 0) {
                    for (let trailIndex = 0; trailIndex < missionLayerState.trailBatches.length; trailIndex++) {
                        const trailBatch = missionLayerState.trailBatches[trailIndex];
                        const trailBuffer = missionLayerState.trailBuffers[trailIndex];
                        if (!trailBatch || !trailBuffer || !Number.isFinite(trailBatch.vertexCount) || trailBatch.vertexCount < 3) {
                            continue;
                        }

                        const color = Array.isArray(trailBatch.color) && trailBatch.color.length >= 4
                            ? trailBatch.color
                            : altitudeColor;
                        const trailColor = colorWithIntensity(color, missionColorIntensity);
                        gl.bindBuffer(gl.ARRAY_BUFFER, trailBuffer);
                        gl.vertexAttribPointer(missionLayerState.positionAttribute, 3, gl.FLOAT, false, 0, 0);
                        gl.uniform4f(
                            missionLayerState.colorUniform,
                            Number(trailColor[0]),
                            Number(trailColor[1]),
                            Number(trailColor[2]),
                            Number(trailColor[3])
                        );
                        gl.uniform1f(missionLayerState.renderModeUniform, 0.0);
                        gl.uniform1f(missionLayerState.pointSizeUniform, 1.0);
                        gl.drawArrays(gl.TRIANGLES, 0, trailBatch.vertexCount);
                    }
                }

                if (missionLayerState.waypointVertexCount >= 1) {
                    const waypointCoreSizePx = resolveWaypointPointSizePx();
                    const waypointHaloSizePx = Math.max(
                        waypointCoreSizePx + 1.0,
                        waypointCoreSizePx * MISSION_POINT_HALO_SCALE
                    );
                    gl.bindBuffer(gl.ARRAY_BUFFER, missionLayerState.waypointBuffer);
                    gl.vertexAttribPointer(missionLayerState.positionAttribute, 3, gl.FLOAT, false, 0, 0);
                    gl.uniform4f(
                        missionLayerState.colorUniform,
                        waypointHaloColor[0],
                        waypointHaloColor[1],
                        waypointHaloColor[2],
                        waypointHaloColor[3]
                    );
                    gl.uniform1f(missionLayerState.renderModeUniform, 1.0);
                    gl.uniform1f(missionLayerState.pointSizeUniform, waypointHaloSizePx);
                    gl.drawArrays(gl.POINTS, 0, missionLayerState.waypointVertexCount);
                    gl.uniform4f(
                        missionLayerState.colorUniform,
                        waypointCoreColor[0],
                        waypointCoreColor[1],
                        waypointCoreColor[2],
                        waypointCoreColor[3]
                    );
                    gl.uniform1f(missionLayerState.pointSizeUniform, waypointCoreSizePx);
                    gl.drawArrays(gl.POINTS, 0, missionLayerState.waypointVertexCount);
                }

                gl.depthMask(true);
                gl.enable(gl.DEPTH_TEST);
            },
            onRemove: function (mapInstance, gl) {
                if (missionLayerState && missionLayerState.program) {
                    gl.deleteProgram(missionLayerState.program);
                }
                if (missionLayerState && missionLayerState.routeBuffer) {
                    gl.deleteBuffer(missionLayerState.routeBuffer);
                }
                if (missionLayerState && missionLayerState.verticalBuffer) {
                    gl.deleteBuffer(missionLayerState.verticalBuffer);
                }
                if (missionLayerState && missionLayerState.verticalFallbackBuffer) {
                    gl.deleteBuffer(missionLayerState.verticalFallbackBuffer);
                }
                if (missionLayerState && missionLayerState.directionBuffer) {
                    gl.deleteBuffer(missionLayerState.directionBuffer);
                }
                if (missionLayerState && missionLayerState.waypointBuffer) {
                    gl.deleteBuffer(missionLayerState.waypointBuffer);
                }
                if (missionLayerState && Array.isArray(missionLayerState.trailBuffers)) {
                    for (const trailBuffer of missionLayerState.trailBuffers) {
                        if (trailBuffer) {
                            gl.deleteBuffer(trailBuffer);
                        }
                    }
                }
                resetMissionLayerState();
                mission3DLayer = null;
            }
        };

        try {
            map.addLayer(mission3DLayer);
            return true;
        } catch (error) {
            console.warn("failed to add mission 3D layer:", error);
            mission3DLayer = null;
            resetMissionLayerState();
            return false;
        }
    }

    function removeMission3DLayer() {
        if (!map) {
            pendingMissionData = null;
            return;
        }

        if (map.getLayer(MISSION_3D_LAYER_ID)) {
            map.removeLayer(MISSION_3D_LAYER_ID);
        }
        mission3DLayer = null;
        resetMissionLayerState();
        removeMissionDebugLayer();
        removeMissionDirectionLayer();
        pendingMissionData = null;
        requestSceneRepaint();
    }

    function clearMissionGeometryAndOverlays() {
        removeMissionDebugLayer();
        removeMissionDirectionLayer();
        pendingMissionData = null;

        if (!map || !mapLoaded || !missionLayerState || !map.getLayer(MISSION_3D_LAYER_ID)) {
            return;
        }

        const emptyGeometry = _emptyMissionGeometry();
        const currentOrigin = {
            x: Number.isFinite(Number(missionLayerState.originX)) ? Number(missionLayerState.originX) : 0.0,
            y: Number.isFinite(Number(missionLayerState.originY)) ? Number(missionLayerState.originY) : 0.0,
            z: Number.isFinite(Number(missionLayerState.originZ)) ? Number(missionLayerState.originZ) : 0.0
        };

        setMissionLayerGeometry(
            emptyGeometry.routeVertices,
            emptyGeometry.verticalVertices,
            emptyGeometry.verticalFallbackVertices,
            emptyGeometry.directionVertices,
            emptyGeometry.waypointVertices,
            currentOrigin
        );
        refreshVehicleTrailsInLayer();
        requestSceneRepaint();
    }

    function applyMissionsData(missionsData) {
        const normalizedMissions = normalizeMissionsData(missionsData);
        const hasWaypoints = normalizedMissions.some(function (mission) {
            return mission && Array.isArray(mission.waypoints) && mission.waypoints.length > 0;
        });
        if (!hasWaypoints) {
            clearMissionGeometryAndOverlays();
            return false;
        }

        pendingMissionData = normalizedMissions;
        if (!map || !mapLoaded) {
            return false;
        }

        if (!ensureMission3DLayer()) {
            return false;
        }

        const geometry = buildMissionGeometry(normalizedMissions);
        setMissionLayerGeometry(
            geometry.routeVertices,
            geometry.verticalVertices,
            geometry.verticalFallbackVertices,
            geometry.directionVertices,
            geometry.waypointVertices,
            geometry.origin
        );
        refreshVehicleTrailsInLayer();
        updateMissionDebugLayer(geometry.debugLabels);
        removeMissionDirectionLayer();
        pendingMissionData = null;
        requestSceneRepaint();
        return true;
    }

    function applyMissionData(missionData) {
        if (!missionData) {
            return applyMissionsData([]);
        }
        return applyMissionsData([missionData]);
    }

    function getCurrentMapViewState() {
        if (!map || !mapLoaded) {
            return null;
        }

        const center = map.getCenter();
        const zoom = map.getZoom();
        if (!center || !Number.isFinite(center.lat) || !Number.isFinite(center.lng) || !Number.isFinite(zoom)) {
            return null;
        }

        return {
            latitude: clampLatitude(center.lat),
            longitude: normalizeLongitude(center.lng),
            zoom: clampZoomLevel(zoom)
        };
    }

    function getScaleLineMeters(scaleLinePixelLength, yPixel) {
        if (!map || !mapLoaded) {
            return null;
        }

        const pixelLength = Number(scaleLinePixelLength);
        const y = Number(yPixel);
        if (!Number.isFinite(pixelLength) || pixelLength <= 0 || !Number.isFinite(y)) {
            return null;
        }

        const canvas = map.getCanvas();
        const canvasHeight = canvas && Number.isFinite(Number(canvas.height))
            ? Number(canvas.height)
            : Number.NaN;
        const clampedY = Number.isFinite(canvasHeight) ? clampValue(y, 0, canvasHeight) : y;

        const leftCoord = map.unproject([0, clampedY]);
        const rightCoord = map.unproject([pixelLength, clampedY]);
        if (!leftCoord || !rightCoord) {
            return null;
        }

        const leftLat = Number(leftCoord.lat);
        const leftLon = Number(leftCoord.lng);
        const rightLat = Number(rightCoord.lat);
        const rightLon = Number(rightCoord.lng);
        if (!Number.isFinite(leftLat) ||
                !Number.isFinite(leftLon) ||
                !Number.isFinite(rightLat) ||
                !Number.isFinite(rightLon)) {
            return null;
        }

        return greatCircleDistanceMeters(leftLat, leftLon, rightLat, rightLon);
    }

    function applyMapViewState(mapViewState) {
        const normalized = normalizeMapViewState(mapViewState);
        if (!normalized) {
            return false;
        }

        if (!map || !mapLoaded) {
            pendingMapViewState = normalized;
            return false;
        }

        const pitch = clampValue(
            Number.isFinite(map.getPitch()) ? map.getPitch() : DEFAULT_PITCH_DEGREES,
            CUSTOM_ROTATE_MIN_PITCH,
            Math.min(CUSTOM_ROTATE_MAX_PITCH, currentMaxPitch(normalized.zoom))
        );
        const bearing = Number.isFinite(map.getBearing()) ? map.getBearing() : DEFAULT_BEARING_DEGREES;

        suppressInteractionTrackingTemporarily(PROGRAMMATIC_MOVE_EVENT_SUPPRESS_MS);
        isApplyingExternalMapView = true;
        try {
            syncMapPitchBudgetForZoom(normalized.zoom);
            map.jumpTo({
                center: [normalized.longitude, normalized.latitude],
                zoom: normalized.zoom,
                pitch: pitch,
                bearing: bearing
            });
        } finally {
            isApplyingExternalMapView = false;
        }

        pendingMapViewState = null;
        hasUserInteractedSinceExternalSync = false;
        requestSceneRepaint();
        return true;
    }

    function suppressFollowTrackingTemporarily(holdoffMs) {
        if (followVehicleEnabled !== true) {
            return;
        }

        const durationMs = Number(holdoffMs);
        const effectiveHoldoffMs =
            Number.isFinite(durationMs) && durationMs > 0
                ? durationMs
                : FOLLOW_USER_PAN_HOLDOFF_MS;
        const untilMs = Date.now() + effectiveHoldoffMs;
        if (!Number.isFinite(followTrackingSuppressUntilMs) || untilMs > followTrackingSuppressUntilMs) {
            followTrackingSuppressUntilMs = untilMs;
        }
    }

    function suppressAutoPanTrackingTemporarily(holdoffMs) {
        if (autoPanEnabled !== true || followVehicleEnabled === true) {
            return;
        }

        const durationMs = Number(holdoffMs);
        const effectiveHoldoffMs =
            Number.isFinite(durationMs) && durationMs > 0
                ? durationMs
                : AUTO_PAN_USER_HOLDOFF_MS;
        const untilMs = Date.now() + effectiveHoldoffMs;
        if (!Number.isFinite(autoPanTrackingSuppressUntilMs) || untilMs > autoPanTrackingSuppressUntilMs) {
            autoPanTrackingSuppressUntilMs = untilMs;
        }
    }

    function suppressInteractionTrackingTemporarily(durationMs) {
        const requestedMs = Number(durationMs);
        if (!Number.isFinite(requestedMs) || requestedMs <= 0) {
            return;
        }

        const untilMs = Date.now() + requestedMs;
        if (!Number.isFinite(interactionTrackingSuppressUntilMs) || untilMs > interactionTrackingSuppressUntilMs) {
            interactionTrackingSuppressUntilMs = untilMs;
        }
    }

    function markUserInteraction(potentialCenterChange) {
        hasUserInteractedSinceExternalSync = true;
        // Manual interaction should temporarily override both follow and auto-pan.
        // Mapbox can emit rotate/pitch gestures without a reliable center delta,
        // so suppress recentering on all gesture starts and move events.
        suppressFollowTrackingTemporarily(FOLLOW_USER_PAN_HOLDOFF_MS);
        suppressAutoPanTrackingTemporarily(AUTO_PAN_USER_HOLDOFF_MS);
    }

    function setupInteractionTracking() {
        if (!map) {
            return;
        }

        const onManualInteraction = function (potentialCenterChange, guaranteedUserInput) {
            if (isApplyingExternalMapView) {
                return;
            }
            if (guaranteedUserInput !== true && Date.now() < interactionTrackingSuppressUntilMs) {
                return;
            }
            markUserInteraction(potentialCenterChange);
        };

        const immediateOverrideEvents = [
            "mousedown",
            "touchstart",
            "dragstart",
            "rotatestart",
            "pitchstart",
            "zoomstart",
            "wheel"
        ];
        for (const eventName of immediateOverrideEvents) {
            map.on(eventName, function () {
                onManualInteraction(true, true);
            });
        }

        map.on("movestart", function () {
            onManualInteraction(false, false);
        });

        map.on("move", function () {
            onManualInteraction(true, false);
        });

        map.on("moveend", function () {
            onManualInteraction(true, false);
            lastVehicleDomOverlayUpdateMs = 0;
        });
    }

    window.__qgcApplyStreaming3DConfig = function (config) {
        hasReceivedExternalConfig = true;
        applyStreamingConfig(config);
        if (!validateToken(false)) {
            setError(MISSING_TOKEN_MESSAGE);
            return;
        }

        if (activeStatusType === "error") {
            setStatus("", "");
        }

        // Wait for both token and initial 2D map state before creating the map.
        maybeCreateMapIfReady();
    };

    window.__qgcOnViewerActivated = function () {
        if (!map) {
            return;
        }

        map.resize();
        applyBuildingVisibility(true);
        requestSceneRepaint();
    };

    window.__qgcWarmScene = function () {
        if (!map) {
            return false;
        }

        map.resize();
        requestSceneRepaint();
        return true;
    };

    window.__qgcSetZoomLevel = function (zoomValue) {
        const targetZoom = clampZoomLevel(Number(zoomValue));
        if (!map || !mapLoaded || !Number.isFinite(targetZoom)) {
            return false;
        }

        const center = map.getCenter();
        if (!center || !Number.isFinite(Number(center.lat)) || !Number.isFinite(Number(center.lng))) {
            return false;
        }

        const pitch = clampValue(
            Number.isFinite(map.getPitch()) ? map.getPitch() : DEFAULT_PITCH_DEGREES,
            CUSTOM_ROTATE_MIN_PITCH,
            Math.min(CUSTOM_ROTATE_MAX_PITCH, currentMaxPitch(targetZoom))
        );
        const bearing = Number.isFinite(map.getBearing()) ? map.getBearing() : DEFAULT_BEARING_DEGREES;

        suppressInteractionTrackingTemporarily(PROGRAMMATIC_EASE_MOVE_EVENT_SUPPRESS_MS);
        isApplyingExternalMapView = true;
        try {
            syncMapPitchBudgetForZoom(targetZoom);
            if (typeof map.easeTo === "function") {
                map.easeTo({
                    center: [Number(center.lng), Number(center.lat)],
                    zoom: targetZoom,
                    pitch: pitch,
                    bearing: bearing,
                    duration: EXPLICIT_ZOOM_EASE_DURATION_MS,
                    easing: function (t) { return 1.0 - Math.pow(1.0 - t, 1.15); },
                    essential: true
                });
            } else {
                map.jumpTo({
                    center: [Number(center.lng), Number(center.lat)],
                    zoom: targetZoom,
                    pitch: pitch,
                    bearing: bearing
                });
            }
        } finally {
            isApplyingExternalMapView = false;
        }

        requestSceneRepaint();
        return true;
    };

    window.__qgcSetMapViewState = function (mapViewState) {
        const normalized = normalizeMapViewState(mapViewState);
        if (!normalized) {
            return false;
        }

        hasReceivedExternalMapView = true;
        pendingMapViewState = normalized;
        if (!map || !mapLoaded) {
            maybeCreateMapIfReady();
            return false;
        }

        return applyMapViewState(normalized);
    };

    window.__qgcSetVehicleState = function (vehicleState) {
        window.__qgcVehicleState = vehicleState || null;
        window.__qgcVehiclesState = window.__qgcVehicleState ? [window.__qgcVehicleState] : [];
        return applyVehicleState(window.__qgcVehicleState);
    };

    window.__qgcSetVehiclesState = function (vehicleStates) {
        window.__qgcVehiclesState = Array.isArray(vehicleStates) ? vehicleStates : [];
        if ((!window.__qgcVehiclesState || window.__qgcVehiclesState.length === 0) && window.__qgcVehicleState) {
            window.__qgcVehiclesState = [window.__qgcVehicleState];
        }
        return applyVehiclesState(window.__qgcVehiclesState);
    };

    window.__qgcCenterOnVehicle = function (centerRequest) {
        return centerOnVehicle(centerRequest);
    };

    window.__qgcSetFollowVehicleEnabled = function (enabled) {
        return setFollowVehicleEnabled(enabled);
    };

    window.__qgcSetAutoPanEnabled = function (enabled) {
        return setAutoPanEnabled(enabled);
    };

    window.__qgcSetDeclutterEnabled = function (enabled) {
        return setDeclutterEnabled(enabled);
    };

    window.__qgcSetVehicleTelemetryOverlayEnabled = function (enabled) {
        return setVehicleTelemetryOverlayEnabled(enabled);
    };

    window.__qgcSetBuildingsEnabled = function (enabled) {
        return setBuildingsEnabled(enabled);
    };

    window.__qgcSetElevationEnabled = function (enabled) {
        return setElevationEnabled(enabled);
    };

    window.__qgcClearVehicleState = function () {
        window.__qgcVehiclesState = [];
        window.__qgcVehicleState = null;
        pendingVehicleState = null;
        removeVehicleMarker();
        return true;
    };

    window.__qgcSetMissionData = function (missionData) {
        window.__qgcMissionData = missionData || null;
        window.__qgcMissionsData = window.__qgcMissionData ? [window.__qgcMissionData] : [];
        return applyMissionData(window.__qgcMissionData);
    };

    window.__qgcSetMissionsData = function (missionsData) {
        window.__qgcMissionsData = Array.isArray(missionsData) ? missionsData : [];
        window.__qgcMissionData = (window.__qgcMissionsData.length > 0)
            ? window.__qgcMissionsData[0]
            : null;
        return applyMissionsData(window.__qgcMissionsData);
    };

    window.__qgcClearMissionData = function () {
        window.__qgcMissionsData = [];
        window.__qgcMissionData = null;
        applyMissionsData([]);
        return true;
    };

    window.__qgcGetMapViewState = function () {
        return getCurrentMapViewState();
    };

    window.__qgcGetStableMapViewState = function () {
        return getCurrentMapViewState();
    };

    window.__qgcGetScaleLineMeters = function (scaleLinePixelLength, yPixel) {
        return getScaleLineMeters(scaleLinePixelLength, yPixel);
    };

    window.__qgcConsumeMapViewStateIfInteracted = function () {
        if (!hasUserInteractedSinceExternalSync) {
            return null;
        }

        const mapViewState = getCurrentMapViewState();
        hasUserInteractedSinceExternalSync = false;
        return mapViewState;
    };

    function setupHomeButton() {
        if (!homeButton) {
            return;
        }

        homeButton.addEventListener("click", function () {
            const targetState = normalizeMapViewState(window.__qgcMapViewState || pendingMapViewState || defaultMapViewState);
            if (targetState) {
                applyMapViewState(targetState);
            }
        });
    }

    function createMap() {
        if (map || mapInitializing) {
            return;
        }

        if (!window.mapboxgl) {
            setError("Could not load Mapbox GL JS from the internet source.");
            return;
        }

        try {
            mapInitializing = true;
            applyStreamingConfig(window.__qgcStreaming3DConfig || {});
            if (!validateToken(false)) {
                if (hasReceivedExternalConfig) {
                    setError(MISSING_TOKEN_MESSAGE);
                }
                mapInitializing = false;
                return;
            }

            if (!hasInitialMapViewState()) {
                if (hasReceivedExternalMapView) {
                    console.warn("initial map view state is invalid");
                }
                mapInitializing = false;
                return;
            }

            mapboxgl.accessToken = streamingConfig.token;
            configureMapboxRuntimeHints();

            const initialMapViewState =
                normalizeMapViewState(window.__qgcMapViewState || pendingMapViewState) ||
                defaultMapViewState;
            defaultMapViewState = initialMapViewState;
            const tileCacheProfile = currentTileCacheProfile();

            map = new mapboxgl.Map({
                container: "globe",
                style: currentBaseStyleUrl(),
                center: [initialMapViewState.longitude, initialMapViewState.latitude],
                zoom: initialMapViewState.zoom,
                pitch: DEFAULT_PITCH_DEGREES,
                bearing: DEFAULT_BEARING_DEGREES,
                bearingSnap: 0,
                projection: "mercator",
                minZoom: MIN_MAP_ZOOM,
                maxZoom: MAX_MAP_ZOOM,
                maxPitch: currentMaxPitch(initialMapViewState.zoom),
                pitchWithRotate: false,
                antialias: false,
                attributionControl: false,
                hash: false,
                fadeDuration: currentMapFadeDurationMs(),
                crossSourceCollisions: currentCrossSourceCollisions(),
                renderWorldCopies: false,
                performanceMetricsCollection: false,
                minTileCacheSize: tileCacheProfile.minTileCacheSize,
                maxTileCacheSize: tileCacheProfile.maxTileCacheSize
            });
            appliedBaseStyleUrl = currentBaseStyleUrl();
            appliedTerrainProfileKey = "";
            appliedMapFadeDurationMs = currentMapFadeDurationMs();
            appliedCrossSourceCollisions = currentCrossSourceCollisions();

            map.on("render", function (event) {
                const renderTimestampMs = event && Number.isFinite(Number(event.timeStamp))
                    ? Number(event.timeStamp)
                    : monotonicNowMs();
                updateFrameTimingSample(renderTimestampMs);
                if (ENABLE_MISSION_WAYPOINT_LABEL_LOD && !declutterEnabled && missionDebugMarkers.length > 0) {
                    if (!Number.isFinite(lastMissionLabelLayoutMs) ||
                            (renderTimestampMs - lastMissionLabelLayoutMs) >= MISSION_LABEL_LAYOUT_INTERVAL_MS) {
                        applyMissionLabelLodAndOverlap();
                        setMarkerCollectionVisibility(missionDebugMarkers, true);
                        lastMissionLabelLayoutMs = renderTimestampMs;
                    }
                }
            });

            configureInteractionHandlers();

            map.on("load", function () {
                mapLoaded = true;
                mapInitializing = false;
                mapDeclutterLayerVisibilityCache.clear();
                clearWarning();
                setStatus("", "");
                configureInteractionHandlers();
                installMapboxTerrainAndBuildings();
                applyDeclutterState();
                setupInteractionTracking();
                if (pendingMapViewState) {
                    applyMapViewState(pendingMapViewState);
                }
                if ((window.__qgcVehiclesState && window.__qgcVehiclesState.length > 0) ||
                        (window.__qgcVehicleState) ||
                        (pendingVehicleState && pendingVehicleState.length > 0)) {
                    applyVehiclesState(window.__qgcVehiclesState || pendingVehicleState || (window.__qgcVehicleState ? [window.__qgcVehicleState] : []));
                }
                if (pendingCenterOnVehicleRequest) {
                    centerOnVehicle(pendingCenterOnVehicleRequest);
                }
                if ((window.__qgcMissionsData && window.__qgcMissionsData.length > 0) ||
                        Array.isArray(window.__qgcMissionsData) ||
                        (pendingMissionData && pendingMissionData.length > 0)) {
                    const missionsPayload = Array.isArray(window.__qgcMissionsData)
                        ? window.__qgcMissionsData
                        : (pendingMissionData || (window.__qgcMissionData ? [window.__qgcMissionData] : []));
                    applyMissionsData(missionsPayload);
                }
                logGlRendererInfo();
                window.__qgcOnViewerActivated();
            });

            map.on("style.load", function () {
                if (mapLoaded) {
                    appliedBaseStyleUrl = currentBaseStyleUrl();
                    appliedTerrainProfileKey = "";
                    installMapboxTerrainAndBuildings();
                    mapDeclutterLayerVisibilityCache.clear();
                    applyDeclutterState();
                    if ((window.__qgcMissionsData && window.__qgcMissionsData.length > 0) ||
                            Array.isArray(window.__qgcMissionsData) ||
                            (pendingMissionData && pendingMissionData.length > 0)) {
                        const missionsPayload = Array.isArray(window.__qgcMissionsData)
                            ? window.__qgcMissionsData
                            : (pendingMissionData || (window.__qgcMissionData ? [window.__qgcMissionData] : []));
                        applyMissionsData(missionsPayload);
                    }
                }
            });

            map.on("error", function (event) {
                const errorDetail = event && event.error ? event.error : event;
                console.warn("map error:", errorDetail);
                const message = String(errorDetail && errorDetail.message ? errorDetail.message : errorDetail || "");
                const status = Number(errorDetail && (errorDetail.status || errorDetail.statusCode));
                if (status === 401 || /access token|unauthorized|forbidden/i.test(message)) {
                    setError("Mapbox access token is invalid or unauthorized.");
                }
            });
        } catch (error) {
            mapInitializing = false;
            const message = error && (error.stack || error.message) ? (error.stack || error.message) : String(error);
            console.warn("createMap failed:", message);
            setError("Unable to initialize streamed 3D map view.");
        }
    }

    window.addEventListener("error", function (event) {
        const errorSummary = {
            message: event && event.message ? event.message : "",
            filename: event && event.filename ? event.filename : "",
            lineno: event && Number.isFinite(event.lineno) ? event.lineno : 0,
            colno: event && Number.isFinite(event.colno) ? event.colno : 0,
            error: event && event.error ? event.error : null
        };
        console.warn("window error:", errorSummary);
        setError("An unexpected error occurred while running streamed 3D view.");
    });

    window.addEventListener("unhandledrejection", function (event) {
        const reason = event && event.reason ? event.reason : "unknown";
        console.warn("unhandled rejection:", reason);
    });

    resetMissionLayerState();
    setupHomeButton();
    maybeCreateMapIfReady();
})();
