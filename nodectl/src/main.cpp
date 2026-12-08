#include "BluetoothManager.h"
#include "SystemTelemetry.h"
#include "TerminalSession.h"
#include "WorkloadsManager.h"

#include <QElapsedTimer>
#include <QEvent>
#include <QFont>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QTimer>

#include <cstdlib>

namespace {

class IdleSleepFilter : public QObject {
public:
    IdleSleepFilter(SystemTelemetry *telemetry, int timeoutSec, QObject *parent = nullptr)
        : QObject(parent), m_telemetry(telemetry), m_timeoutMs(timeoutSec * 1000) {
        m_timer.setSingleShot(true);
        if (m_timeoutMs > 0) {
            connect(&m_timer, &QTimer::timeout, this, [this]() {
                if (!m_telemetry->screenAsleep()) {
                    m_telemetry->sleepScreen();
                }
            });
            connect(m_telemetry, &SystemTelemetry::deviceControlChanged, this, [this]() {
                if (m_telemetry->screenAsleep()) {
                    m_timer.stop();
                } else if (!m_timer.isActive()) {
                    m_timer.start(m_timeoutMs);
                }
            });
            m_timer.start(m_timeoutMs);
        }
    }

protected:
    bool eventFilter(QObject *watched, QEvent *event) override {
        switch (event->type()) {
        case QEvent::TouchBegin:
        case QEvent::TouchUpdate:
        case QEvent::TouchEnd:
        case QEvent::MouseButtonPress:
        case QEvent::MouseButtonRelease:
        case QEvent::MouseMove:
        case QEvent::Wheel:
        case QEvent::KeyPress:
            if (m_telemetry->screenAsleep()) {
                if (event->type() == QEvent::TouchBegin ||
                    event->type() == QEvent::MouseButtonPress ||
                    event->type() == QEvent::KeyPress) {
                    m_telemetry->wakeScreen();
                    m_wakeGuard.start();
                    if (m_timeoutMs > 0) {
                        m_timer.start(m_timeoutMs);
                    }
                }
                return true; // Consume wake gesture so it does not trigger underlying UI
            }
            if (m_wakeGuard.isValid() && m_wakeGuard.elapsed() < 350 &&
                event->type() != QEvent::KeyPress) {
                return true; // Swallow trailing TouchEnd/synthesized mouse events from the wake tap
            }
            if (m_timeoutMs > 0) {
                m_timer.start(m_timeoutMs);
            }
            break;
        default:
            break;
        }
        return QObject::eventFilter(watched, event);
    }

private:
    SystemTelemetry *m_telemetry;
    QTimer m_timer;
    QElapsedTimer m_wakeGuard;
    int m_timeoutMs;
};

} // namespace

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

    // Automatic OLED inactivity sleep (default 60s; set NODECTL_IDLE_SLEEP_SEC=0 to disable)
    bool idleOk = false;
    int idleSleepSec = qEnvironmentVariable("NODECTL_IDLE_SLEEP_SEC", QStringLiteral("60")).trimmed().toInt(&idleOk);
    if (!idleOk || idleSleepSec < 0) idleSleepSec = 60;
    IdleSleepFilter idleFilter(&telemetry, idleSleepSec, &app);
    app.installEventFilter(&idleFilter);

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
