// Qt interface shared by Wi-Fi, USB, session recording and history playback.
#pragma once
#include "recording.h"
#include <QObject>
#include <QSerialPort>
#include <QWebSocket>
#include <QUdpSocket>
#include <QElapsedTimer>
#include <QTimer>
#include <QTemporaryFile>
#include <QSslCertificate>

class Desk : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap ui READ ui NOTIFY changed)
    Q_PROPERTY(QVariantList points READ points NOTIFY plotted)
    Q_PROPERTY(QStringList log READ log NOTIFY changed)
    Q_PROPERTY(QStringList sessions READ sessions NOTIFY sessionsChanged)
  public:
    explicit Desk(QObject *parent = nullptr);
    ~Desk() override;
    QVariantMap ui() const
    {
        return state;
    }
    QVariantList points() const
    {
        return graph;
    }
    QStringList log() const
    {
        return logs;
    }
    QStringList sessions() const
    {
        return Records::sessions();
    }
    Q_INVOKABLE QStringList ports() const;
    Q_INVOKABLE void connectUsb(QString port);
    Q_INVOKABLE void connectWifi(QString host);
    Q_INVOKABLE void discover();
    Q_INVOKABLE void disconnectLink();
    Q_INVOKABLE void settings(int ref, int n, bool save);
    Q_INVOKABLE void wifi(QString ssid, QString password);
    Q_INVOKABLE void softAp();
    Q_INVOKABLE void start(QString name, int duration, int limit, bool triggered, double nominal,
                           double tolerance);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void mark(QString text);
    Q_INVOKABLE void inspect(QString session, int offset);
    Q_INVOKABLE void live();
    Q_INVOKABLE void pausePlot(bool pause);
    Q_INVOKABLE void exportFile(QString session, QUrl target, int first = 0, int last = -1);
    Q_INVOKABLE void saveLog(QUrl file);
    Q_INVOKABLE bool importLog(QUrl file);
    bool replay(const QString &input);
    QString recentFile() const
    {
        return lastFile;
    }
  signals:
    void changed();
    void plotted();
    void sessionsChanged();

  private:
    QSerialPort serial;
    QWebSocket socket;
    QUdpSocket udp;
    QSslCertificate cert;
    QTimer refresh, retry, commandTimeout, probe;
    QElapsedTimer clock;
    QFile file;
    QTemporaryFile traffic;
    QVariantMap state;
    QVariantList graph, liveGraph;
    QList<QJsonObject> pre;
    QStringList logs;
    QByteArray rx;
    QString importedTime, targetHost, portName, lastFile, mode = "idle", activeName;
    int maxSecs = 0, maxValid = 0, valid = 0, segment = 0;
    qint64 began = 0;
    double nominalHz = 0, tol = 0;
    bool history = false, paused = false, dirty = false, plotDirty = false, ready = false,
         dropLine = false;
    bool haveSeq = false, haveCfg = false;
    quint32 lastSeq = 0, lastRef = 0, lastN = 0, lastBase = 0;
    int probeCount = 0;
    qint64 lastMeterReply = 0, lastBridgeReply = 0, lastHealthQuery = 0;
    void checkLink();
    void beginProbe();
    void receiveDeviceLine(const QByteArray &raw);
    void readyLink();
    void lostLink(const QString &why);
    void send(const QByteArray &line);
    void event(const QString &type, const QString &message);
    void note(const QString &message);
    void line(const QByteArray &line);
    void append(QJsonObject row);
    void record(const QJsonObject &row);
    bool beginFile();
    void split(const QString &why);
    void logLine(const QString &line);
};
