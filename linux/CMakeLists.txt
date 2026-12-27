cmake_minimum_required(VERSION 3.22)
project(HikmetgahLinux LANGUAGES CXX)

find_package(Qt6 6.8 REQUIRED COMPONENTS Quick Network Concurrent Multimedia)
qt_add_executable(hikmetgah-linux-smoke smoke.cpp)
target_compile_features(hikmetgah-linux-smoke PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-linux-smoke PRIVATE Qt6::Quick Qt6::Network Qt6::Concurrent Qt6::Multimedia)

enable_testing()
add_test(NAME qt_quick_offscreen COMMAND hikmetgah-linux-smoke --smoke)
set_tests_properties(qt_quick_offscreen PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 10)

set(CMAKE_AUTOMOC ON)
qt_add_executable(hikmetgah app/main.cpp app/updater.cpp app/updater.h app/desktop.cpp app/desktop.h app/catalog.cpp app/catalog.h app/imageengine.cpp app/imageengine.h app/chatimage.cpp app/chatimage.h app/picturebundle.cpp app/picturebundle.h app/audioengine.cpp app/audioengine.h app/videoengine.cpp app/videoengine.h app/wanengine.cpp app/wanengine.h app/presentation.h)
target_compile_features(hikmetgah PRIVATE cxx_std_17)
target_link_libraries(hikmetgah PRIVATE Qt6::Quick Qt6::Network Qt6::Concurrent Qt6::Multimedia)
qt_add_resources(hikmetgah "desktop_ui" PREFIX "/" FILES app/Main.qml app/AudioPane.qml app/VideoPane.qml app/preview_webkit.py packaging/setup-comfyui.sh packaging/extract-update.py)
qt_add_resources(hikmetgah "desktop_assets" PREFIX "/assets" BASE "${CMAKE_CURRENT_SOURCE_DIR}/.." FILES ../QuietSignals.jpg)
add_test(NAME desktop_window COMMAND hikmetgah --smoke)
set_tests_properties(desktop_window PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 10)

qt_add_executable(hikmetgah-integration app/test_desktop.cpp app/desktop.cpp app/desktop.h)
target_compile_features(hikmetgah-integration PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-integration PRIVATE Qt6::Quick Qt6::Network Qt6::Concurrent Qt6::Multimedia)
qt_add_executable(hikmetgah-runtime-fixture app/test_runtime_fixture.cpp)
target_link_libraries(hikmetgah-runtime-fixture PRIVATE Qt6::Network)
add_test(NAME local_chat_integration COMMAND hikmetgah-integration $<TARGET_FILE:hikmetgah-runtime-fixture>)
set_tests_properties(local_chat_integration PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen" TIMEOUT 20)

qt_add_executable(hikmetgah-image-integration app/test_image.cpp app/imageengine.cpp app/imageengine.h)
target_compile_features(hikmetgah-image-integration PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-image-integration PRIVATE Qt6::Quick)
add_test(NAME local_image_process COMMAND hikmetgah-image-integration)
set_tests_properties(local_image_process PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen" TIMEOUT 20)
add_test(NAME desktop_images_window COMMAND hikmetgah --smoke --images)
set_tests_properties(desktop_images_window PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 10)
qt_add_executable(hikmetgah-catalog-test app/test_catalog.cpp app/catalog.cpp app/catalog.h)
target_compile_features(hikmetgah-catalog-test PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-catalog-test PRIVATE Qt6::Network)
add_test(NAME complete_gguf_variants COMMAND hikmetgah-catalog-test)
# Same estimator and benchmark table as on macOS
add_executable(hikmetgah-advisor-test ../shared/test_modeladvisor.c)
set_source_files_properties(../shared/test_modeladvisor.c PROPERTIES LANGUAGE CXX)
target_compile_features(hikmetgah-advisor-test PRIVATE cxx_std_17)
add_test(NAME shared_model_advisor COMMAND hikmetgah-advisor-test)

add_test(NAME missing_flux_opens_download COMMAND hikmetgah --smoke --images --missing-flux)
set_tests_properties(missing_flux_opens_download PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;HIKMETGAH_LINUX_DATA_DIR=${CMAKE_CURRENT_BINARY_DIR}/empty-flux-test" TIMEOUT 10)

add_test(NAME picture_search_finds_klein_9b COMMAND hikmetgah --smoke --images --picture-search-ui)
set_tests_properties(picture_search_finds_klein_9b PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 10)

add_test(NAME mac_workspace_controls COMMAND hikmetgah --smoke --workspace-parity-ui)
set_tests_properties(mac_workspace_controls PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 10)

find_package(Qt6 6.8 REQUIRED COMPONENTS Test)
qt_add_executable(hikmetgah-input-test app/test_input.cpp app/updater.cpp app/updater.h app/desktop.cpp app/desktop.h app/catalog.cpp app/catalog.h app/imageengine.cpp app/imageengine.h app/chatimage.cpp app/chatimage.h app/picturebundle.cpp app/picturebundle.h app/audioengine.cpp app/audioengine.h app/videoengine.cpp app/videoengine.h app/wanengine.cpp app/wanengine.h app/presentation.h)
target_compile_features(hikmetgah-input-test PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-input-test PRIVATE Qt6::Quick Qt6::Network Qt6::Concurrent Qt6::Test Qt6::Multimedia)
qt_add_resources(hikmetgah-input-test "test_input_ui" PREFIX "/" FILES app/Main.qml app/AudioPane.qml app/VideoPane.qml app/preview_webkit.py packaging/setup-comfyui.sh packaging/extract-update.py)
qt_add_resources(hikmetgah-input-test "test_input_assets" PREFIX "/assets" BASE "${CMAKE_CURRENT_SOURCE_DIR}/.." FILES ../QuietSignals.jpg)
add_test(NAME composer_right_click_pastes COMMAND hikmetgah-input-test --right-click)
add_test(NAME composer_enter_sends COMMAND hikmetgah-input-test)
set_tests_properties(composer_right_click_pastes composer_enter_sends PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 20)
qt_add_executable(hikmetgah-presentation-test app/test_presentation.cpp app/presentation.h)
target_compile_features(hikmetgah-presentation-test PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-presentation-test PRIVATE Qt6::Quick)
add_test(NAME safe_reply_presentation COMMAND hikmetgah-presentation-test)
set_tests_properties(safe_reply_presentation PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen" TIMEOUT 20)

add_test(NAME menu_actions_open COMMAND hikmetgah-input-test --menu-actions)
set_tests_properties(menu_actions_open PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 20)

add_test(NAME chat_and_coding_animations COMMAND hikmetgah-input-test --animation-ui)
set_tests_properties(chat_and_coding_animations PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 20)

add_test(NAME engine_acceleration_status COMMAND hikmetgah-input-test --acceleration-ui)
set_tests_properties(engine_acceleration_status PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 20)
qt_add_executable(hikmetgah-video-integration app/test_video.cpp app/videoengine.cpp app/videoengine.h)
target_compile_features(hikmetgah-video-integration PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-video-integration PRIVATE Qt6::Core)
add_test(NAME local_video_clip COMMAND hikmetgah-video-integration)
set_tests_properties(local_video_clip PROPERTIES TIMEOUT 60 SKIP_RETURN_CODE 77)
qt_add_executable(hikmetgah-wan-integration app/test_wan.cpp app/wanengine.cpp app/wanengine.h app/picturebundle.cpp app/picturebundle.h)
target_compile_features(hikmetgah-wan-integration PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-wan-integration PRIVATE Qt6::Gui Qt6::Network Qt6::Concurrent)
add_test(NAME local_wan_manifest COMMAND hikmetgah-wan-integration)
set_tests_properties(local_wan_manifest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen" TIMEOUT 20)

qt_add_executable(hikmetgah-chatimage-test app/test_chatimage.cpp app/chatimage.cpp app/chatimage.h app/desktop.cpp app/desktop.h)
target_compile_features(hikmetgah-chatimage-test PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-chatimage-test PRIVATE Qt6::Quick Qt6::Network Qt6::Concurrent)
add_test(NAME inline_chat_image_local_fixture COMMAND hikmetgah-chatimage-test)
set_tests_properties(inline_chat_image_local_fixture PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen" TIMEOUT 20)

add_test(NAME chat_image_model_storage_ui COMMAND hikmetgah-input-test --model-storage-ui)
set_tests_properties(chat_image_model_storage_ui PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 20)

add_test(NAME responsive_tiling_sidebar COMMAND hikmetgah-input-test --tiling-ui)
set_tests_properties(responsive_tiling_sidebar PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 20)

set_source_files_properties(../install-engines.sh PROPERTIES QT_RESOURCE_ALIAS install-engines.sh)
qt_add_resources(hikmetgah "llama_install" PREFIX "/" FILES ../install-engines.sh packaging/build-llama-runtime.sh)
qt_add_resources(hikmetgah-input-test "llama_install_test" PREFIX "/" FILES ../install-engines.sh packaging/build-llama-runtime.sh)

add_test(NAME local_runtime_detection_ui COMMAND hikmetgah-input-test --runtime-ui)
set_tests_properties(local_runtime_detection_ui PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software" TIMEOUT 20)

add_test(NAME verified_llama_engine_swap COMMAND bash ${CMAKE_CURRENT_SOURCE_DIR}/packaging/test-llama-installer.sh)
set_tests_properties(verified_llama_engine_swap PROPERTIES TIMEOUT 20)

qt_add_executable(hikmetgah-updater-test app/test_updater.cpp app/updater.cpp app/updater.h)
target_compile_features(hikmetgah-updater-test PRIVATE cxx_std_17)
target_link_libraries(hikmetgah-updater-test PRIVATE Qt6::Network)
add_test(NAME verified_update_release_selection COMMAND hikmetgah-updater-test)
find_package(Python3 QUIET COMPONENTS Interpreter)
if(Python3_Interpreter_FOUND)
    add_test(NAME safe_update_archive_extraction COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/packaging/test-extract-update.py)
endif()
