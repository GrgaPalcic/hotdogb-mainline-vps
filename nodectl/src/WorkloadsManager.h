#pragma once

#include <QMap>
#include <QObject>
#include <QSet>
#include <QString>
#include <QTimer>
#include <QVariantList>

class WorkloadsManager : public QObject {
    Q_OBJECT

    Q_PROPERTY(QVariantList containers READ containers NOTIFY containersChanged)
    Q_PROPERTY(int containerCount READ containerCount NOTIFY containersChanged)
    Q_PROPERTY(bool dockerAvailable READ dockerAvailable NOTIFY containersChanged)

    Q_PROPERTY(QVariantList services READ services NOTIFY servicesChanged)
    Q_PROPERTY(int failedServiceCount READ failedServiceCount NOTIFY servicesChanged)

    Q_PROPERTY(QString logsContainer READ logsContainer NOTIFY logsChanged)
    Q_PROPERTY(QString logsContent READ logsContent NOTIFY logsChanged)
    Q_PROPERTY(bool logsLoading READ logsLoading NOTIFY logsChanged)

public:
    explicit WorkloadsManager(QObject *parent = nullptr);
    ~WorkloadsManager() override = default;

    QVariantList containers() const { return m_containers; }
    int containerCount() const { return static_cast<int>(m_containers.size()); }
    bool dockerAvailable() const { return m_dockerAvailable; }

    QVariantList services() const { return m_services; }
    int failedServiceCount() const { return m_failedServiceCount; }

    QString logsContainer() const { return m_logsContainer; }
    QString logsContent() const { return m_logsContent; }
    bool logsLoading() const { return m_logsLoading; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void startContainer(const QString &name);
    Q_INVOKABLE void stopContainer(const QString &name);
    Q_INVOKABLE void restartContainer(const QString &name);
    Q_INVOKABLE void fetchLogs(const QString &name);
    Q_INVOKABLE void closeLogs();

signals:
    void containersChanged();
    void servicesChanged();
    void logsChanged();

private:
    struct ContainerStats {
        QString cpu;
        QString ram;
    };

    void pollContainers();
    void pollStats();
    void pollServices();
    void pollFailedServices();
    void runContainerAction(const QString &action, const QString &name);
    void rebuildContainersList();
    static QString formatUptime(const QString &dockerStatus);
    static QString formatRamUsage(const QString &memUsage);

    QTimer m_pollTimer;

    struct RawContainer {
        QString id;
        QString name;
        bool running = false;
        QString status;
    };
    QList<RawContainer> m_rawContainers;
    QMap<QString, ContainerStats> m_statsById;
    QSet<QString> m_busyContainers;
    QVariantList m_containers;
    bool m_dockerAvailable = true;

    QVariantList m_services;
    int m_failedServiceCount = 0;

    QString m_logsContainer;
    QString m_logsContent;
    bool m_logsLoading = false;

    bool m_psRunning = false;
    bool m_statsRunning = false;
    bool m_svcRunning = false;
    bool m_failedRunning = false;
};
