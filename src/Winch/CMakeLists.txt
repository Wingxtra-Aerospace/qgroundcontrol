target_sources(${CMAKE_PROJECT_NAME}
    PRIVATE
        WinchController.cc
        WinchController.h
        WinchProtocol.cc
        WinchProtocol.h
)

target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
