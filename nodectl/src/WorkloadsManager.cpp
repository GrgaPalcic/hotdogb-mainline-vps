#include "WorkloadsManager.h"

#include <QProcess>
#include <QRegularExpression>
#include <QVariantMap>

namespace {

struct ServiceSpec {
    const char *label;
    const char *unit;
};

constexpr ServiceSpec kMonitoredServices[] = {
    {"sshd",         "sshd.service"},
    {"dockerd",      "docker.service"},
    {"nftables",     "nftables.service"},
    {"tailscaled",   "tailscaled.service"},
    {"charge-guard", "hotdogb-charge-guard.service"},
    {"watchdog",     "hotdogb-watchdog.service"},
};

} // namespace

WorkloadsManager::WorkloadsManager(QObject *parent)
    : QObject(parent)
{
    for (const auto &spec : kMonitoredServices) {
        QVariantMap row;
        row.insert(QStringLiteral("label"), QString::fromLatin1(spec.label));
        row.insert(QStringLiteral("unit"), QString::fromLatin1(spec.unit));
        row.insert(QStringLiteral("state"), QStringLiteral("checking"));
        row.insert(QStringLiteral("active"), false);
        row.insert(QStringLiteral("failed"), false);
        m_services.append(row);
    }

    connect(&m_pollTimer, &QTimer::timeout, this, &WorkloadsManager::refresh);
    refresh();
    m_pollTimer.start(4000);
}

void WorkloadsManager::refresh() {
    pollContainers();
    pollServices();
    pollFailedServices();
}

QString WorkloadsManager::formatUptime(const QString &dockerStatus) {
    // Examples: "Up 14 days", "Up 2 hours", "Up 45 minutes", "Up About an hour", "Up 3 weeks"
    if (!dockerStatus.startsWith(QStringLiteral("Up "), Qt::CaseInsensitive)) {
        return QStringLiteral("—");
    }
    QString s = dockerStatus.mid(3).trimmed();
    // Strip trailing "(healthy)" etc.
    const int paren = s.indexOf(QLatin1Char('('));
    if (paren > 0) {
        s = s.left(paren).trimmed();
    }
    if (s.contains(QStringLiteral("About an hour"), Qt::CaseInsensitive)) {
        return QStringLiteral("1h");
    }
    if (s.contains(QStringLiteral("About a minute"), Qt::CaseInsensitive)) {
        return QStringLiteral("1m");
    }
    if (s.contains(QStringLiteral("Less than a second"), Qt::CaseInsensitive)) {
        return QStringLiteral("<1s");
    }
    static const QRegularExpression re(QStringLiteral(R"((\d+)\s+(second|minute|hour|day|week|month))"),
                                       QRegularExpression::CaseInsensitiveOption);
    const auto m = re.match(s);
    if (m.hasMatch()) {
        const QString n = m.captured(1);
        const QString unit = m.captured(2).toLower();
        if (unit.startsWith(QLatin1Char('w'))) return QString::number(n.toInt() * 7) + QStringLiteral("d");
        if (unit.startsWith(QLatin1Char('d'))) return n + QStringLiteral("d");
        if (unit.startsWith(QLatin1Char('h'))) return n + QStringLiteral("h");
        if (unit.startsWith(QStringLiteral("mo"))) return n + QStringLiteral("mo");
        if (unit.startsWith(QLatin1Char('m'))) return n + QStringLiteral("m");
        if (unit.startsWith(QLatin1Char('s'))) return n + QStringLiteral("s");
    }
    return s.left(12);
}

QString WorkloadsManager::formatRamUsage(const QString &memUsage) {
    // Example: "42.3MiB / 7.7GiB" -> "42 MB"
    const QString used = memUsage.section(QLatin1Char('/'), 0, 0).trimmed();
    static const QRegularExpression re(QStringLiteral(R"(([0-9.]+)\s*([KMGkmg]i?[Bb]))"));
    const auto m = re.match(used);
    if (!m.hasMatch()) {
        return used.isEmpty() ? QStringLiteral("—") : used;
    }
    const double val = m.captured(1).toDouble();
    const QString unit = m.captured(2).toUpper();
    if (unit.startsWith(QLatin1Char('G'))) {
        return QStringLiteral("%1 GB").arg(QString::number(val, 'f', 1));
    }
    if (unit.startsWith(QLatin1Char('M'))) {
        return QStringLiteral("%1 MB").arg(QString::number(val, 'f', 0));
    }
    if (unit.startsWith(QLatin1Char('K'))) {
        return QStringLiteral("%1 KB").arg(QString::number(val, 'f', 0));
    }
    return used;
}

void WorkloadsManager::pollContainers() {
    if (m_psRunning) return;
    m_psRunning = true;

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc](int exitCode, QProcess::ExitStatus) {
                m_psRunning = false;
                const QString out = QString::fromUtf8(proc->readAllStandardOutput());
                proc->deleteLater();

                if (exitCode != 0) {
                    m_dockerAvailable = false;
                    m_rawContainers.clear();
                    rebuildContainersList();
                    return;
                }

                m_dockerAvailable = true;
                m_rawContainers.clear();
                bool anyRunning = false;

                for (const QString &line : out.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
                    const QStringList cols = line.split(QLatin1Char('\t'));
                    if (cols.size() < 4) continue;
                    RawContainer c;
                    c.id = cols[0].trimmed();
                    c.name = cols[1].trimmed();
                    c.running = (cols[2].trimmed().compare(QStringLiteral("running"), Qt::CaseInsensitive) == 0);
                    c.status = cols[3].trimmed();
                    if (c.running) anyRunning = true;
                    m_rawContainers.append(c);
                }

                rebuildContainersList();
                if (anyRunning) {
                    pollStats();
                }
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc]() {
        m_psRunning = false;
        m_dockerAvailable = false;
        m_rawContainers.clear();
        rebuildContainersList();
        proc->deleteLater();
    });

    proc->start(QStringLiteral("docker"), {
        QStringLiteral("ps"), QStringLiteral("-a"),
        QStringLiteral("--format"), QStringLiteral("{{.ID}}\t{{.Names}}\t{{.State}}\t{{.Status}}")
    });
}

void WorkloadsManager::pollStats() {
    if (m_statsRunning) return;
    m_statsRunning = true;

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc](int exitCode, QProcess::ExitStatus) {
                m_statsRunning = false;
                const QString out = QString::fromUtf8(proc->readAllStandardOutput());
                proc->deleteLater();
                if (exitCode != 0) return;

                m_statsById.clear();
                for (const QString &line : out.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
                    const QStringList cols = line.split(QLatin1Char('\t'));
                    if (cols.size() < 3) continue;
                    ContainerStats st;
                    st.cpu = cols[1].trimmed();
                    st.ram = formatRamUsage(cols[2].trimmed());
                    m_statsById.insert(cols[0].trimmed(), st);
                }
                rebuildContainersList();
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc]() {
        m_statsRunning = false;
        proc->deleteLater();
    });

    proc->start(QStringLiteral("docker"), {
        QStringLiteral("stats"), QStringLiteral("--no-stream"),
        QStringLiteral("--format"), QStringLiteral("{{.ID}}\t{{.CPUPerc}}\t{{.MemUsage}}")
    });
}

void WorkloadsManager::rebuildContainersList() {
    QVariantList next;
    next.reserve(m_rawContainers.size());
    for (const auto &c : m_rawContainers) {
        QVariantMap row;
        row.insert(QStringLiteral("id"), c.id);
        row.insert(QStringLiteral("name"), c.name);
        row.insert(QStringLiteral("running"), c.running);
        row.insert(QStringLiteral("stateLabel"), c.running ? QStringLiteral("Running") : QStringLiteral("Stopped"));
        row.insert(QStringLiteral("busy"), m_busyContainers.contains(c.name));

        if (c.running) {
            const auto it = m_statsById.constFind(c.id);
            row.insert(QStringLiteral("cpu"), (it != m_statsById.constEnd() && !it->cpu.isEmpty()) ? it->cpu : QStringLiteral("0.0%"));
            row.insert(QStringLiteral("ram"), (it != m_statsById.constEnd() && !it->ram.isEmpty()) ? it->ram : QStringLiteral("—"));
            row.insert(QStringLiteral("uptime"), formatUptime(c.status));
        } else {
            row.insert(QStringLiteral("cpu"), QStringLiteral("—"));
            row.insert(QStringLiteral("ram"), QStringLiteral("—"));
            row.insert(QStringLiteral("uptime"), QStringLiteral("—"));
        }
        next.append(row);
    }
    m_containers = next;
    emit containersChanged();
}

void WorkloadsManager::pollServices() {
    if (m_svcRunning) return;
    m_svcRunning = true;

    QStringList args = {QStringLiteral("is-active")};
    for (const auto &spec : kMonitoredServices) {
        args.append(QString::fromLatin1(spec.unit));
    }

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc](int, QProcess::ExitStatus) {
                m_svcRunning = false;
                const QStringList states = QString::fromUtf8(proc->readAllStandardOutput())
                                               .split(QLatin1Char('\n'), Qt::SkipEmptyParts);
                proc->deleteLater();

                QVariantList updated;
                int i = 0;
                for (const auto &spec : kMonitoredServices) {
                    const QString st = (i < states.size()) ? states[i].trimmed() : QStringLiteral("unknown");
                    QVariantMap row;
                    row.insert(QStringLiteral("label"), QString::fromLatin1(spec.label));
                    row.insert(QStringLiteral("unit"), QString::fromLatin1(spec.unit));
                    row.insert(QStringLiteral("state"), st);
                    row.insert(QStringLiteral("active"), st == QStringLiteral("active"));
                    row.insert(QStringLiteral("failed"), st == QStringLiteral("failed"));
                    updated.append(row);
                    ++i;
                }
                m_services = updated;
                emit servicesChanged();
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc]() {
        m_svcRunning = false;
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"), args);
}

void WorkloadsManager::pollFailedServices() {
    if (m_failedRunning) return;
    m_failedRunning = true;

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc](int, QProcess::ExitStatus) {
                m_failedRunning = false;
                const QStringList lines = QString::fromUtf8(proc->readAllStandardOutput())
                                              .split(QLatin1Char('\n'), Qt::SkipEmptyParts);
                proc->deleteLater();

                const int count = static_cast<int>(lines.size());
                if (count != m_failedServiceCount) {
                    m_failedServiceCount = count;
                    emit servicesChanged();
                }
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc]() {
        m_failedRunning = false;
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"), {
        QStringLiteral("--failed"), QStringLiteral("--no-legend"), QStringLiteral("--no-pager")
    });
}

void WorkloadsManager::runContainerAction(const QString &action, const QString &name) {
    if (name.isEmpty() || m_busyContainers.contains(name)) return;
    m_busyContainers.insert(name);
    rebuildContainersList();

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc, name](int, QProcess::ExitStatus) {
                m_busyContainers.remove(name);
                proc->deleteLater();
                pollContainers();
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, name]() {
        m_busyContainers.remove(name);
        rebuildContainersList();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("docker"), {action, name});
}

void WorkloadsManager::startContainer(const QString &name) {
    runContainerAction(QStringLiteral("start"), name);
}

void WorkloadsManager::stopContainer(const QString &name) {
    runContainerAction(QStringLiteral("stop"), name);
}

void WorkloadsManager::restartContainer(const QString &name) {
    runContainerAction(QStringLiteral("restart"), name);
}

void WorkloadsManager::fetchLogs(const QString &name) {
    m_logsContainer = name;
    m_logsLoading = true;
    m_logsContent = QStringLiteral("Loading logs…");
    emit logsChanged();

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc, name](int exitCode, QProcess::ExitStatus) {
                const QString out = QString::fromUtf8(proc->readAllStandardOutput());
                const QString err = QString::fromUtf8(proc->readAllStandardError());
                proc->deleteLater();
                if (m_logsContainer != name) return;

                m_logsLoading = false;
                QString combined = (out + err).trimmed();
                if (combined.isEmpty()) {
                    combined = (exitCode == 0)
                        ? QStringLiteral("(no recent log output)")
                        : QStringLiteral("Unable to read logs (exit %1)").arg(exitCode);
                }
                m_logsContent = combined;
                emit logsChanged();
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, name]() {
        proc->deleteLater();
        if (m_logsContainer != name) return;
        m_logsLoading = false;
        m_logsContent = QStringLiteral("Failed to invoke docker logs.");
        emit logsChanged();
    });

    proc->start(QStringLiteral("docker"), {
        QStringLiteral("logs"), QStringLiteral("--tail"), QStringLiteral("80"),
        QStringLiteral("--timestamps"), name
    });
}

void WorkloadsManager::closeLogs() {
    m_logsContainer.clear();
    m_logsContent.clear();
    m_logsLoading = false;
    emit logsChanged();
}
