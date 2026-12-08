cmake_minimum_required(VERSION 3.21)

project(nodectl
    VERSION 1.0.0
    DESCRIPTION "NodeCtl 2400x1080 OLED Touch Dashboard & Terminal for OnePlus 7T Mainline Linux VPS"
    LANGUAGES CXX
)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Qml Quick)

qt_standard_project_setup(REQUIRES 6.5)

qt_add_executable(nodectl
    src/main.cpp
    src/SystemTelemetry.h
    src/SystemTelemetry.cpp
    src/WorkloadsManager.h
    src/WorkloadsManager.cpp
    src/BluetoothManager.h
    src/BluetoothManager.cpp
    src/TerminalSession.h
    src/TerminalSession.cpp
)

set_source_files_properties(qml/Theme.qml PROPERTIES
    QT_QML_SINGLETON_TYPE TRUE
)

qt_add_qml_module(nodectl
    URI NodeCtl
    VERSION 1.0
    QML_FILES
        qml/Main.qml
        qml/Theme.qml
        qml/Card.qml
        qml/ActionButton.qml
        qml/StatusTag.qml
        qml/BatteryGauge.qml
        qml/SliderControl.qml
        qml/Sparkline.qml
        qml/NavRail.qml
        qml/OverviewPage.qml
        qml/WorkloadsPage.qml
        qml/DevicePage.qml
        qml/BluetoothOverlay.qml
        qml/TerminalPage.qml
        qml/SplitKeyboard.qml
        qml/ConfirmOverlay.qml
        qml/LogsOverlay.qml
        qml/SleepOverlay.qml
)

target_compile_options(nodectl PRIVATE
    -Wall
    -Wextra
    -Wno-unused-parameter
)

target_link_libraries(nodectl PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    util
)

install(TARGETS nodectl
    RUNTIME DESTINATION bin
)
