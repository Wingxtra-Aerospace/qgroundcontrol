target_sources(${CMAKE_PROJECT_NAME}
    PRIVATE
        DispatchControllerTest.cc
        DispatchControllerTest.h
        FlyViewMissionCompleteDialogTest.cc
        FlyViewMissionCompleteDialogTest.h
        PreFlightMotorSpoolControllerTest.cc
        PreFlightMotorSpoolControllerTest.h
        PreciseGotoControllerTest.cc
        PreciseGotoControllerTest.h
        Viewer3DAltitudeResolverTest.cc
        Viewer3DAltitudeResolverTest.h
)

target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

add_subdirectory(preferences)
