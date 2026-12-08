#include "BluetoothManager.h"
#include "SystemTelemetry.h"
#include "TerminalSession.h"
#include "WorkloadsManager.h"

#include <QFont>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>

#include <cstdlib>

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("NodeCtl"));
    app.setOrganizationName(QStringLiteral("OnePlus7T-VPS"));
    app.setApplicationVersion(QStringLiteral("1.0.0"));

    // Prefer Inter / JetBrains Mono with graceful system fallbacks
    QFont defaultFont;
    defaultFont.setFamilies({QStringLiteral("Inter"), QStringLiteral("Noto Sans"), QStringLiteral("DejaVu Sans")});
    defaultFont.setPixelSize(24);
    app.setFont(defaultFont);

    qmlRegisterType<TerminalCanvas>("NodeCtl", 1, 0, "TerminalCanvas");

    SystemTelemetry telemetry;
    WorkloadsManager workloads;
    BluetoothManager bluetooth;
    TerminalManager terminal;

    // Optional rotation override via NODECTL_ROTATION ("auto", "0", "90", "180", "270")
    const QString rotEnv = qEnvironmentVariable("NODECTL_ROTATION", QStringLiteral("auto")).trimmed().toLower();
    int forcedRotation = -1;
    if (rotEnv == QStringLiteral("0")) forcedRotation = 0;
    else if (rotEnv == QStringLiteral("90")) forcedRotation = 90;
    else if (rotEnv == QStringLiteral("180")) forcedRotation = 180;
    else if (rotEnv == QStringLiteral("270")) forcedRotation = 270;

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("telemetry"), &telemetry);
    engine.rootContext()->setContextProperty(QStringLiteral("workloads"), &workloads);
    engine.rootContext()->setContextProperty(QStringLiteral("bluetooth"), &bluetooth);
    engine.rootContext()->setContextProperty(QStringLiteral("terminal"), &terminal);
    engine.rootContext()->setContextProperty(QStringLiteral("forcedRotation"), forcedRotation);

    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection
    );

    engine.loadFromModule("NodeCtl", "Main");
    if (engine.rootObjects().isEmpty()) {
        return -1;
    }

    return app.exec();
}
