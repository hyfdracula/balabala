cmake_minimum_required(VERSION 3.5.0)
project(vr_render)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})
add_definitions(-DOHOS_PLATFORM)

if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

include_directories(
    ${NATIVERENDER_ROOT_PATH}
)

add_library(vr_render SHARED
    vr_renderer.cpp
    video_color_enhancer.cpp
    audio_transcoder.cpp
    mp4_remuxer.cpp
    wsola_stretcher.cpp
    pitch_audio_engine.cpp
    napi_init.cpp
)

target_link_libraries(vr_render PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
    libEGL.so
    libGLESv3.so
    libnative_image.so
    libnative_window.so
    libnative_buffer.so
    libvideo_processing.so
    libnative_media_core.so
    libnative_media_codecbase.so
    libnative_media_acodec.so
    libnative_media_avsource.so
    libnative_media_avdemuxer.so
    libnative_media_avmuxer.so
    libohaudio.so
)
