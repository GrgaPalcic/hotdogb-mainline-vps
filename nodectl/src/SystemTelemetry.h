#pragma once

#include <QObject>
#include <QProcess>
#include <QString>
#include <QTimer>
#include <QVariantList>

class SystemTelemetry : public QObject {
    Q_OBJECT

    // Host / Rail status
    Q_PROPERTY(bool online READ online NOTIFY slowChanged)
    Q_PROPERTY(QString uptimeText READ uptimeText NOTIFY slowChanged)
    Q_PROPERTY(QString osKernelText READ osKernelText CONSTANT)
    Q_PROPERTY(QString hardwareModel READ hardwareModel CONSTANT)
    Q_PROPERTY(QString hostName READ hostName CONSTANT)

    // Overview: Compute
    Q_PROPERTY(int cpuPercent READ cpuPercent NOTIFY fastChanged)
    Q_PROPERTY(int gpuPercent READ gpuPercent NOTIFY fastChanged)
    Q_PROPERTY(int socTempC READ socTempC NOTIFY fastChanged)
    Q_PROPERTY(QString loadAvgText READ loadAvgText NOTIFY fastChanged)
    Q_PROPERTY(QVariantList cpuHistory READ cpuHistory NOTIFY fastChanged)

    // Overview: Capacity
    Q_PROPERTY(QString memoryText READ memoryText NOTIFY fastChanged)
    Q_PROPERTY(double memoryRatio READ memoryRatio NOTIFY fastChanged)
    Q_PROPERTY(QString swapText READ swapText NOTIFY fastChanged)
    Q_PROPERTY(double swapRatio READ swapRatio NOTIFY fastChanged)
    Q_PROPERTY(QString storageText READ storageText NOTIFY slowChanged)
    Q_PROPERTY(double storageRatio READ storageRatio NOTIFY slowChanged)

    // Overview: Network
    Q_PROPERTY(QString ipAddress READ ipAddress NOTIFY slowChanged)
    Q_PROPERTY(QString wifiSsid READ wifiSsid NOTIFY slowChanged)
    Q_PROPERTY(bool tailscaleConnected READ tailscaleConnected NOTIFY slowChanged)
    Q_PROPERTY(QString tailscaleText READ tailscaleText NOTIFY slowChanged)
    Q_PROPERTY(int sshSessions READ sshSessions NOTIFY slowChanged)

    // Overview & Device: Battery Guard
    Q_PROPERTY(int batteryPercent READ batteryPercent NOTIFY fastChanged)
    Q_PROPERTY(int batteryTempC READ batteryTempC NOTIFY fastChanged)
    Q_PROPERTY(QString powerDrawText READ powerDrawText NOTIFY fastChanged)
    Q_PROPERTY(bool acOnline READ acOnline NOTIFY fastChanged)
    Q_PROPERTY(bool charging READ charging NOTIFY fastChanged)
    Q_PROPERTY(QString batteryBadgeText READ batteryBadgeText NOTIFY fastChanged)
    Q_PROPERTY(QString batteryOverviewSub READ batteryOverviewSub NOTIFY fastChanged)
    Q_PROPERTY(QString batteryDeviceSub READ batteryDeviceSub NOTIFY fastChanged)
    Q_PROPERTY(QString powerSourceText READ powerSourceText NOTIFY fastChanged)
    Q_PROPERTY(int chargeLimit READ chargeLimit NOTIFY deviceControlChanged)
    Q_PROPERTY(int thermalCutoffC READ thermalCutoffC NOTIFY deviceControlChanged)

    // Device: Display & Sound
    Q_PROPERTY(int brightnessPercent READ brightnessPercent NOTIFY deviceControlChanged)
    Q_PROPERTY(int volumePercent READ volumePercent NOTIFY deviceControlChanged)
    Q_PROPERTY(bool audioMuted READ audioMuted NOTIFY deviceControlChanged)
    Q_PROPERTY(bool screenAsleep READ screenAsleep NOTIFY deviceControlChanged)
    Q_PROPERTY(bool dpConnected READ dpConnected NOTIFY slowChanged)
    Q_PROPERTY(QString dpStatusText READ dpStatusText NOTIFY slowChanged)

    // Device: Host Power / A/B Slot
    Q_PROPERTY(QString bootSlotText READ bootSlotText NOTIFY slowChanged)

public:
    explicit SystemTelemetry(QObject *parent = nullptr);
    ~SystemTelemetry() override = default;

    bool online() const { return m_online; }
    QString uptimeText() const { return m_uptimeText; }
    QString osKernelText() const { return m_osKernelText; }
    QString hardwareModel() const { return m_hardwareModel; }
    QString hostName() const { return m_hostName; }

    int cpuPercent() const { return m_cpuPercent; }
    int gpuPercent() const { return m_gpuPercent; }
    int socTempC() const { return m_socTempC; }
    QString loadAvgText() const { return m_loadAvgText; }
    QVariantList cpuHistory() const { return m_cpuHistory; }

    QString memoryText() const { return m_memoryText; }
    double memoryRatio() const { return m_memoryRatio; }
    QString swapText() const { return m_swapText; }
    double swapRatio() const { return m_swapRatio; }
    QString storageText() const { return m_storageText; }
    double storageRatio() const { return m_storageRatio; }

    QString ipAddress() const { return m_ipAddress; }
    QString wifiSsid() const { return m_wifiSsid; }
    bool tailscaleConnected() const { return m_tailscaleConnected; }
    QString tailscaleText() const { return m_tailscaleText; }
    int sshSessions() const { return m_sshSessions; }

    int batteryPercent() const { return m_batteryPercent; }
    int batteryTempC() const { return m_batteryTempC; }
    QString powerDrawText() const { return m_powerDrawText; }
    bool acOnline() const { return m_acOnline; }
    bool charging() const { return m_charging; }
    QString batteryBadgeText() const;
    QString batteryOverviewSub() const;
    QString batteryDeviceSub() const;
    QString powerSourceText() const;
    int chargeLimit() const { return m_chargeLimit; }
    int thermalCutoffC() const { return m_thermalCutoffC; }

    int brightnessPercent() const { return m_brightnessPercent; }
    int volumePercent() const { return m_volumePercent; }
    bool audioMuted() const { return m_audioMuted; }
    bool screenAsleep() const { return m_screenAsleep; }
    bool dpConnected() const { return m_dpConnected; }
    QString dpStatusText() const { return m_dpStatusText; }

    QString bootSlotText() const { return m_bootSlotText; }

    Q_INVOKABLE void setChargeLimit(int pct);
    Q_INVOKABLE void setBrightness(int pct);
    Q_INVOKABLE void setVolume(int pct);
    Q_INVOKABLE void toggleMute();
    Q_INVOKABLE void sleepScreen();
    Q_INVOKABLE void wakeScreen();
    Q_INVOKABLE void rebootHost();
    Q_INVOKABLE void powerOffHost();

signals:
    void fastChanged();
    void slowChanged();
    void deviceControlChanged();

private:
    void pollFast();
    void pollSlow();

    void readCpu();
    void readGpu();
    void readSocTemp();
    void readLoadAvg();
    void readMemory();
    void readStorage();
    void readUptime();
    void readNetworkLocal();
    void readSshSessions();
    void readBattery();
    void readChargeConfig();
    void readBacklight();
    void readDisplayPort();
    void readBootSlot();

    void pollWifiAsync();
    void pollTailscaleAsync();
    void pollAudioAsync();
    void applyBrightnessNow(int rawValue);
    void runWpctl(const QStringList &args, bool refreshAfter = false);
    void runPrivileged(const QString &program, const QStringList &args);

    static QString readFirstLine(const QString &path);
    static QString findBacklightDir();
    static QString findChargerDir();

    QTimer m_fastTimer;
    QTimer m_slowTimer;
    QTimer m_brightnessDebounce;
    QTimer m_volumeDebounce;

    // CPU delta state
    quint64 m_prevIdle = 0;
    quint64 m_prevTotal = 0;
    bool m_hasPrevCpu = false;

    // Static host metadata
    QString m_osKernelText;
    QString m_hardwareModel = QStringLiteral("OnePlus 7T");
    QString m_hostName = QStringLiteral("hotdogb-vps");

    // Fast telemetry
    int m_cpuPercent = 0;
    int m_gpuPercent = 0;
    int m_socTempC = 0;
    QString m_loadAvgText = QStringLiteral("0.00 · 0.00 · 0.00");
    QVariantList m_cpuHistory;

    QString m_memoryText = QStringLiteral("0.0 / 8.0 GB");
    double m_memoryRatio = 0.0;
    QString m_swapText = QStringLiteral("0.0 / 2.0 GB");
    double m_swapRatio = 0.0;

    int m_batteryPercent = 0;
    int m_batteryTempC = 0;
    QString m_powerDrawText = QStringLiteral("0.0 W");
    bool m_acOnline = false;
    bool m_charging = false;

    // Slow telemetry
    bool m_online = false;
    QString m_uptimeText = QStringLiteral("Up 0d 00h");
    QString m_storageText = QStringLiteral("0.0 / 96 GB");
    double m_storageRatio = 0.0;
    QString m_ipAddress = QStringLiteral("No network");
    QString m_wifiSsid = QStringLiteral("Disconnected");
    bool m_tailscaleConnected = false;
    QString m_tailscaleText = QStringLiteral("Tailscale offline");
    int m_sshSessions = 0;
    bool m_dpConnected = false;
    QString m_dpStatusText = QStringLiteral("Disconnected · USB-C Alt-Mode");
    QString m_bootSlotText = QStringLiteral("Slot A · Verified");

    // Device controls
    int m_chargeLimit = 60;
    int m_thermalCutoffC = 45;
    QString m_backlightDir;
    int m_maxBrightness = 1023;
    int m_brightnessPercent = 42;
    int m_savedRawBrightness = 430;
    int m_pendingBrightnessPct = -1;
    bool m_screenAsleep = false;

    int m_volumePercent = 35;
    int m_pendingVolumePct = -1;
    bool m_audioMuted = false;

    // Async subprocess guards
    bool m_wifiRunning = false;
    bool m_tailscaleRunning = false;
    bool m_audioRunning = false;
    QString m_audioUser = QStringLiteral("onevps");
};
