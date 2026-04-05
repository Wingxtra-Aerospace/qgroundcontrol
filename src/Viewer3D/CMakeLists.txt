if(NOT QGC_VIEWER3D)
    return()
endif()

target_compile_definitions(${CMAKE_PROJECT_NAME} PRIVATE QGC_VIEWER3D)
