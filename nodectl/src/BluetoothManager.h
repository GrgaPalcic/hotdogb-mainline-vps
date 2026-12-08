#pragma once

#include <QMap>
#include <QObject>
#include <QProcess>
#include <QSet>
#include <QString>
#include <QTimer>
#include <QVariantList>

class BluetoothManager : public QObject {
    Q_OBJECT

    Q_PROPERTY(bool powered READ powered NOTIFY stateChanged)
    Q_PROPERTY(bool scanning READ scanning NOTIFY stateChanged)
    Q_PROPERTY(QVariantList pairedDevices READ pairedDevices NOTIFY devicesChanged)
    Q_PROPERTY(QVariantList availableDevices READ availableDevices NOTIFY devicesChanged)

public:
    explicit BluetoothManager(QObject *parent = nullptr);
    ~BluetoothManager() override;

    bool powered() const { return m_powered; }
    bool scanning() const { return m_scanning; }
    QVariantList pairedDevices() const { return m_pairedDevices; }
    QVariantList availableDevices() const { return m_availableDevices; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void toggleScan();
    Q_INVOKABLE void stopScan();
    Q_INVOKABLE void connectDevice(const QString &mac);
    Q_INVOKABLE void disconnectDevice(const QString &mac);
    Q_INVOKABLE void pairDevice(const QString &mac);
    Q_INVOKABLE void forgetDevice(const QString &mac);

signals:
    void stateChanged();
    void devicesChanged();

private:
    struct BtDevice {
        QString mac;
        QString name;
        QString kind = QStringLiteral("Device");
        QString transport = QStringLiteral("Bluetooth");
        bool paired = false;
        bool connected = false;
    };

    void pollAdapter();
    void pollDevices();
    void inspectDevices(const QStringList &macs);
    void rebuildLists();
    void runBtAction(const QStringList &args, const QString &mac);

    static QString kindFromIcon(const QString &icon);
    static bool isLikelyUnnamedMac(const QString &name, const QString &mac);

    QTimer m_pollTimer;
    QTimer m_scanTimeout;
    QProcess *m_scanProc = nullptr;

    bool m_powered = false;
    bool m_scanning = false;
    bool m_adapterRunning = false;
    bool m_devicesRunning = false;

    QMap<QString, BtDevice> m_devices;
    QSet<QString> m_busyMacs;
    QVariantList m_pairedDevices;
    QVariantList m_availableDevices;
};
