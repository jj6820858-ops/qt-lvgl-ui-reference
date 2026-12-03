// Frequency meter transport, instrument settings, capture conditions and session lifecycle.
#include "desk.h"
#include "pair.h"
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QSaveFile>
#include <QJsonDocument>
#include <QNetworkInterface>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSerialPortInfo>
#include <QSslConfiguration>
#include <QSslError>
#include <QStringConverter>
#include <QTextStream>
#include <QUuid>
#include <cmath>
#include <limits>

static QString nowUtc()
{
    return QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs);
}
static QVariantMap fields(const QByteArray &line)
{
    QVariantMap f;
    for (const QByteArray &word : line.split(' '))
    {
        int i = word.indexOf('=');
        if (i > 0)
            f.insert(QString::fromLatin1(word.left(i)), QString::fromUtf8(word.mid(i + 1)));
    }
    return f;
}
static bool validConfig(const QVariantMap &f)
{
    const int ref = f.value("REF").toInt();
    const int n = f.value("N").toInt();
    bool hasSequence = false;
    f.value("seq").toString().toUInt(&hasSequence);
    const QString result = f.value("result").toString();
    return hasSequence && (ref == 100000 || ref == 1000000 || ref == 10000000) &&
           (n == 1 || n == 8) &&
           (result == "OK" || result == "BUSY" || result == "INVALID" || result == "SAVE_ERROR");
}
Desk::Desk(QObject *parent) : QObject(parent)
{
    traffic.setFileTemplate(Records::folder() + "/traffic-XXXXXX");
    traffic.open();
    clock.start();
    state = {{"connection", "离线"},   {"record", "预览"}, {"capable", false},
             {"online", false},        {"ref", 0},         {"n", 0},
             {"found", QStringList{}}, {"page", 0},        {"total", 0}};
    QFile pem(":/pair/server.crt");
    if (pem.open(QIODevice::ReadOnly))
        cert = QSslCertificate(pem.readAll());
    connect(&serial, &QSerialPort::readyRead, this,
            [this]
            {
                const auto bytes = serial.readAll();
                for (char c : bytes)
                {
                    if (c == '\n')
                    {
                        if (!dropLine && !rx.isEmpty())
                            receiveDeviceLine(rx.trimmed());
                        rx.clear();
                        dropLine = false;
                    }
                    else if (rx.size() >= 1024)
                    {
                        dropLine = true;
                    }
                    else if (!dropLine)
                        rx.append(c);
                }
            });
    connect(&serial, &QSerialPort::errorOccurred, this,
            [this](auto e)
            {
                if (e == QSerialPort::ResourceError && serial.isOpen())
                {
                    serial.close();
                    lostLink("USB 已断开");
                }
            });
    connect(&socket, &QWebSocket::connected, this,
            [this]
            {
                if (socket.peerPort() == 0 || cert.isNull() ||
                    socket.sslConfiguration().peerCertificate() != cert)
                {
                    note("仪器证书不匹配");
                    socket.abort();
                    return;
                }
                socket.sendTextMessage(QStringLiteral("PAIR ") + QString::fromLatin1(FM_TOKEN));
            });
    connect(&socket, &QWebSocket::sslErrors, this,
            [this](const QList<QSslError> &errs)
            {
                if (!cert.isNull() && socket.sslConfiguration().peerCertificate() == cert)
                    socket.ignoreSslErrors(errs);
            });
    connect(&socket, &QWebSocket::textMessageReceived, this,
            [this](const QString &msg)
            {
                if (!targetHost.isEmpty() && msg == "PAIRED" && !state["bridgeOnline"].toBool())
                {
                    state["bridgeOnline"] = true;
                    lastBridgeReply = clock.elapsed();
                    beginProbe();
                    send("NET?");
                    return;
                }
                if (state["bridgeOnline"].toBool() && msg.size() < 1024)
                    receiveDeviceLine(msg.toUtf8());
            });
    connect(&socket, &QWebSocket::disconnected, this,
            [this]
            {
                if (!targetHost.isEmpty())
                    lostLink("Wi-Fi 会话断开");
            });
    connect(&socket, &QWebSocket::errorOccurred, this,
            [this](auto)
            {
                if (!targetHost.isEmpty())
                    lostLink(socket.errorString());
            });
    retry.setSingleShot(true);
    connect(&retry, &QTimer::timeout, this,
            [this]
            {
                if (!targetHost.isEmpty() && socket.state() == QAbstractSocket::UnconnectedState)
                {
                    QUrl url;
                    url.setScheme("wss");
                    url.setHost(targetHost);
                    url.setPort(443);
                    url.setPath("/stream");
                    socket.open(url);
                }
                else if (!portName.isEmpty() && !serial.isOpen())
                {
                    serial.setPortName(portName);
                    if (serial.open(QIODevice::ReadWrite))
                        beginProbe();
                    else
                        retry.start(2500);
                }
            });
    connect(&udp, &QUdpSocket::readyRead, this,
            [this]
            {
                while (udp.hasPendingDatagrams())
                {
                    char buffer[96];
                    QHostAddress peer;
                    auto n = udp.readDatagram(buffer, sizeof(buffer), &peer);
                    QByteArray msg(buffer, qMax<qint64>(0, n));
                    if (!msg.startsWith("FM_DEVICE FM-"))
                        continue;
                    const auto ip = QHostAddress(peer.toIPv4Address()).toString();
                    QStringList found = state["found"].toStringList();
                    if (!found.contains(ip))
                    {
                        found.append(ip);
                        state["found"] = found;
                        note("发现 " + msg.mid(10) + " · " + ip);
                    }
                    if (!targetHost.isEmpty() && !ready &&
                        msg.mid(10) == state["device"].toByteArray() && targetHost != ip)
                    {
                        targetHost = ip;
                        state["address"] = ip;
                        retry.start(50);
                    }
                }
            });
    connect(&probe, &QTimer::timeout, this, [this] {
        if (ready)
        {
            // Streaming firmware may emit a measurement before it receives the first GET.
            if (++probeCount <= 3)
                send("GET");
            else
                probe.stop();
            return;
        }
        if (++probeCount < 4)
        {
            send("GET");
            return;
        }
        if (state["bridgeOnline"].toBool())
        {
            if (probeCount == 4)
            {
                state["connection"] = "Wi-Fi 桥已连接 · 主控未应答";
                note("可设置桥接网络，采集等待主控应答");
                probe.setInterval(3000);
            }
            send("GET");
            return;
        }
        const QString port = portName;
        disconnectLink();
        state["connection"] = "未识别到频率计";
        note(port + " 未收到频率计协议应答，端口已释放");
    });
    commandTimeout.setSingleShot(true);
    connect(&commandTimeout, &QTimer::timeout, this,
            [this]
            {
                state["configMessage"] = "仪器未确认，请重新读取";
                note(state["configMessage"].toString());
            });
    connect(&refresh, &QTimer::timeout, this,
            [this]
            {
                if (mode == "writing" && maxSecs > 0 &&
                    clock.elapsed() - began >= qint64(maxSecs) * 1000)
                    stop();
                checkLink();
                if (plotDirty && !paused && !history)
                {
                    graph = liveGraph;
                    plotDirty = false;
                    emit plotted();
                }
                if (dirty)
                {
                    dirty = false;
                    emit changed();
                }
            });
    refresh.start(120);
}
Desk::~Desk()
{
    refresh.stop();
    retry.stop();
    probe.stop();
    commandTimeout.stop();
    QObject::disconnect(&socket, nullptr, this, nullptr);
    QObject::disconnect(&serial, nullptr, this, nullptr);
    QObject::disconnect(&udp, nullptr, this, nullptr);
    if (file.isOpen())
        stop();
    socket.abort();
    if (serial.isOpen())
        serial.close();
}
QStringList Desk::ports() const
{
    QStringList result;
    for (const auto &p : QSerialPortInfo::availablePorts())
    {
        const QString description = p.description();
        if (!description.contains("Bluetooth", Qt::CaseInsensitive) &&
            !description.contains(QStringLiteral("蓝牙")))
            result << p.portName();
    }
    return result;
}
void Desk::logLine(const QString &msg)
{
    QString stamp = QDateTime::currentDateTime().toString("HH:mm:ss.zzz  ") + msg;
    logs.append(stamp);
    while (logs.size() > 600)
        logs.removeFirst();
    if (traffic.isOpen())
        traffic.write(stamp.toUtf8() + '\n');
}
void Desk::note(const QString &msg)
{
    logLine(msg);
    state["message"] = msg;
    dirty = true;
}
void Desk::event(const QString &type, const QString &msg)
{
    note(msg);
    QJsonObject row{
        {"type", type}, {"message", msg}, {"received_utc", nowUtc()}, {"segment", segment}};
    if (file.isOpen())
        record(row);
}
void Desk::split(const QString &why)
{
    ++segment;
    pre.clear();
    haveSeq = false;
    haveCfg = false;
    event("segment", why);
}
void Desk::disconnectLink()
{
    const bool active = ready || !targetHost.isEmpty() || !portName.isEmpty();
    targetHost.clear();
    portName.clear();
    retry.stop();
    probe.stop();
    commandTimeout.stop();
    ready = false;
    if (serial.isOpen())
        serial.close();
    socket.abort();
    rx.clear();
    dropLine = false;
    state["apPassword"] = "";
    state["latest"] = QVariantMap{};
    state["online"] = false;
    state["capable"] = false;
    state["bridgeOnline"] = false;
    state["configMessage"] = "";
    state["ref"] = 0;
    state["n"] = 0;
    state["connection"] = "离线";
    state["device"] = "";
    state["net"] = "";
    state["address"] = "";
    state["source"] = "";
    state["ssid"] = "";
    state["savedSsid"] = "";
    if (active)
        split("已断开连接");
    dirty = true;
}
void Desk::connectUsb(QString port)
{
    disconnectLink();
    if (port.trimmed().isEmpty())
    {
        note("请选择串口");
        return;
    }
    portName = port.trimmed();
    serial.setPortName(portName);
    serial.setBaudRate(115200);
    state["source"] = "USB " + portName;
    if (serial.open(QIODevice::ReadWrite))
        beginProbe();
    else
    {
        const QString error = serial.errorString();
        disconnectLink();
        note(port + " 打开失败：" + error);
    }
}
void Desk::connectWifi(QString host)
{
    disconnectLink();
    host = host.trimmed();
    if (QHostAddress(host).isNull())
    {
        note("请输入 OLED 上的 IP 地址");
        return;
    }
    targetHost = host;
    state["address"] = host;
    state["source"] = "Wi-Fi " + host;
    state["connection"] = "正在连接";
    auto conf = QSslConfiguration::defaultConfiguration();
    conf.setCaCertificates({cert});
    socket.setSslConfiguration(conf);
    retry.start(1);
    dirty = true;
}
void Desk::discover()
{
    state["found"] = QStringList{};
    if (udp.state() == QAbstractSocket::UnconnectedState)
        udp.bind(QHostAddress::AnyIPv4, 0);
    for (auto &iface : QNetworkInterface::allInterfaces())
        for (auto &entry : iface.addressEntries())
            if (iface.flags().testFlag(QNetworkInterface::IsUp) && !entry.broadcast().isNull())
                udp.writeDatagram("FM_FIND", entry.broadcast(), 41234);
    dirty = true;
}
void Desk::beginProbe()
{
    rx.clear();
    dropLine = false;
    probeCount = 0;
    state["connection"] = "正在识别频率计";
    note(state["source"].toString() + " · 等待频率计协议应答");
    probe.start(1000);
    send("GET");
}
void Desk::receiveDeviceLine(const QByteArray &raw)
{
    const bool fromMeter = raw.startsWith("CFG ") ? validConfig(fields(raw)) :
        ((raw.startsWith("MEAS ") || raw.startsWith("REF ")) &&
         Records::decode(raw).value("type").toString() != "unknown");
    if (fromMeter)
        lastMeterReply = clock.elapsed();
    if (state["bridgeOnline"].toBool() && (fromMeter || raw.startsWith("NET ")))
        lastBridgeReply = clock.elapsed();
    if (!ready)
    {
        if (raw.startsWith("NET ") && state["bridgeOnline"].toBool())
        {
            line(raw);
            return;
        }
        if (!fromMeter)
            return;
        readyLink();
    }
    line(raw);
}
void Desk::checkLink()
{
    const qint64 now = clock.elapsed();
    const bool bridge = state["bridgeOnline"].toBool();
    if (bridge && now - lastBridgeReply >= 7000)
    {
        socket.abort();
        if (state["bridgeOnline"].toBool())
            lostLink("Wi-Fi 桥无应答");
        return;
    }
    if (!ready)
        return;
    if (now - lastMeterReply >= 5500)
    {
        if (bridge)
        {
            split("Wi-Fi 桥在线，主控无应答");
            ready = false;
            state["online"] = false;
            state["capable"] = false;
            state["latest"] = QVariantMap{};
            state["ref"] = 0;
            state["n"] = 0;
            commandTimeout.stop();
            beginProbe();
        }
        else
        {
            serial.close();
            lostLink("USB 主控无应答，已释放串口");
        }
    }
    else if (now - lastMeterReply >= 1800 && now - lastHealthQuery >= 1200 &&
             !commandTimeout.isActive())
    {
        lastHealthQuery = now;
        send("GET");
    }
}
void Desk::readyLink()
{
    retry.stop();
    probeCount = 0;
    probe.start(900);
    ready = true;
    state["online"] = true;
    state["capable"] = false;
    state["connection"] = "已连接";
    split("已连接 " + state["source"].toString());
    send("NET?");
}
void Desk::lostLink(const QString &why)
{
    probe.stop();
    commandTimeout.stop();
    if (ready)
        split(why);
    else if (!retry.isActive())
        note(why);
    ready = false;
    state["latest"] = QVariantMap{};
    state["online"] = false;
    state["capable"] = false;
    state["bridgeOnline"] = false;
    state["configMessage"] = "";
    state["net"] = "";
    state["ref"] = 0;
    state["n"] = 0;
    state["connection"] = "等待重连";
    dirty = true;
    if (!targetHost.isEmpty())
        discover();
    if (!targetHost.isEmpty() || !portName.isEmpty())
        retry.start(2500);
}
void Desk::send(const QByteArray &cmd)
{
    if (!ready && !state["bridgeOnline"].toBool() && !(cmd == "GET" && serial.isOpen() && probe.isActive()))
    {
        note("请先连接仪器");
        return;
    }
    if (serial.isOpen())
        serial.write(cmd + "\r\n");
    else
        socket.sendTextMessage(QString::fromLatin1(cmd));
}
void Desk::settings(int ref, int n, bool save)
{
    if (!ready || !state["capable"].toBool())
    {
        note("当前固件尚未确认支持远程设参");
        return;
    }
    state["configMessage"] = "等待仪器确认";
    dirty = true;
    commandTimeout.start(3500);
    send("SET " + QByteArray::number(ref) + " " + QByteArray::number(n) + " " +
         QByteArray::number(save ? 1 : 0));
}
void Desk::wifi(QString ssid, QString password)
{
    const auto s = ssid.toUtf8(), p = password.toUtf8();
    if (s.size() < 1 || s.size() > 32 || p.size() < 8 || p.size() > 63 || s.contains('\0') ||
        p.contains('\0'))
    {
        note("网络名需 1–32 字节，密码需 8–63 字节");
        return;
    }
    send("WIFI " + s.toHex() + " " + p.toHex());
}
void Desk::softAp()
{
    if (ready && serial.isOpen())
    {
        send("SOFTAP");
        state["apPassword"] = QString::fromLatin1(FM_TOKEN, 12);
        dirty = true;
    }
}
void Desk::line(const QByteArray &raw)
{
    if (raw.isEmpty())
        return;
    if (raw.startsWith("CFG "))
    {
        const auto f = fields(raw);
        if (!validConfig(f))
            return;
        probe.stop();
        commandTimeout.stop();
        state["ref"] = f.value("REF").toInt();
        state["n"] = f.value("N").toInt();
        state["capable"] = true;
        state["configMessage"] = f.value("result").toString() == "OK"
                                     ? "仪器已确认"
                                     : "仪器回报 " + f.value("result").toString();
        event("config", QString::fromLatin1(raw));
        return;
    }
    if (raw.startsWith("NET "))
    {
        auto f = fields(raw);
        state["device"] = f.value("id");
        state["ssid"] = QString::fromUtf8(QByteArray::fromHex(f.value("ssid").toByteArray()));
        state["savedSsid"] = QString::fromUtf8(QByteArray::fromHex(f.value("saved").toByteArray()));
        QString net = state["ssid"].toString() + " · " + f.value("state").toString() + " · " +
                      f.value("ip").toString() + " · " + f.value("result").toString();
        if (state["net"] != net)
        {
            state["net"] = net;
            event("network", net);
        }
        return;
    }
    if (raw.startsWith("WIFI ") || raw.startsWith("PAIR "))
        return;
    auto row = Records::decode(raw);
    const auto type = row["type"].toString();
    if (type == "boot")
        split("设备重新启动");
    if (type == "measurement" || type == "reference")
    {
        const quint32 seq = quint32(row["seq"].toInteger());
        if (haveSeq && quint32(lastSeq + 1) != seq)
            split(QString("序号不连续 %1 → %2").arg(lastSeq).arg(seq));
        if (type == "measurement")
        {
            auto ref = quint32(row["reference_nominal_hz"].toInteger()),
                 n = quint32(row["periods"].toInteger()),
                 base = quint32(row["base_eighth_hz"].toInteger());
            if (haveCfg && (ref != lastRef || n != lastN || base != lastBase))
                split("测量配置已变化");
            haveCfg = true;
            lastRef = ref;
            lastN = n;
            lastBase = base;
            state["ref"] = ref;
            state["n"] = n;
        }
        else if (haveCfg)
            split("正在校验时基");
        lastSeq = seq;
        haveSeq = true;
        liveGraph.append(row.toVariantMap());
        if (liveGraph.size() > 400)
            liveGraph.removeFirst();
        state["latest"] = row.toVariantMap();
        plotDirty = true;
    }
    row["received_utc"] = importedTime.isEmpty() ? nowUtc() : importedTime;
    row["segment"] = segment;
    if (!liveGraph.isEmpty() && (type == "measurement" || type == "reference"))
        liveGraph.last() = row.toVariantMap();
    logLine(QString::fromUtf8(raw));
    dirty = true;
    append(row);
}
bool Desk::beginFile()
{
    lastFile = Records::path(QDateTime::currentDateTime().toString("yyyyMMdd-HHmmss-zzz") + "-" +
                             QUuid::createUuid().toString(QUuid::Id128).left(5) + ".jsonl");
    file.setFileName(lastFile);
    if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly))
    {
        note(file.errorString());
        mode = "idle";
        state["record"] = "预览";
        return false;
    }
    mode = "writing";
    state["record"] = "记录中";
    began = clock.elapsed();
    valid = 0;
    QJsonObject meta{{"type", "session"},
                     {"name", activeName},
                     {"source", state["source"].toString()},
                     {"device", state["device"].toString()},
                     {"start_utc", nowUtc()},
                     {"stop_seconds", maxSecs},
                     {"stop_valid", maxValid},
                     {"triggered", state["triggered"].toBool()},
                     {"nominal_hz", nominalHz},
                     {"tolerance_percent", tol}};
    record(meta);
    emit sessionsChanged();
    return file.isOpen();
}
void Desk::record(const QJsonObject &row)
{
    if (!file.isOpen())
        return;
    auto bytes = QJsonDocument(row).toJson(QJsonDocument::Compact) + '\n';
    if (file.write(bytes) != bytes.size() || !file.flush())
    {
        auto msg = file.errorString();
        file.close();
        mode = "idle";
        state["record"] = "写入失败";
        note(msg);
    }
}
void Desk::append(QJsonObject row)
{
    if (mode == "armed")
    {
        const qint64 now = clock.elapsed();
        while (!pre.isEmpty() && now - pre.first()["_time"].toInteger() > 5000)
            pre.removeFirst();
        if (pre.size() > 1024)
            pre.removeFirst();
        double hz = row["frequency_hz"].toDouble();
        if (!row["frequency_hz"].isDouble() || std::abs(hz - nominalHz) <= nominalHz * tol / 100.0)
        {
            row["_time"] = now;
            pre.append(row);
            return;
        }
        if (!beginFile())
            return;
        for (auto earlier : pre)
        {
            earlier.remove("_time");
            record(earlier);
        }
        pre.clear();
        record(QJsonObject{{"type", "trigger"}, {"seq", row["seq"]}, {"received_utc", nowUtc()}});
    }
    if (mode != "writing")
        return;
    record(row);
    if (row["frequency_hz"].isDouble() && ++valid == maxValid && maxValid > 0)
        stop();
}
void Desk::start(QString name, int duration, int limit, bool trigger, double nominal,
                 double tolerance)
{
    if (mode != "idle" || !ready)
    {
        note("请先连接仪器，再开始记录");
        return;
    }
    if (trigger && (!(nominal > 0) || !(tolerance > 0)))
    {
        note("请填写有效的标称频率和容差");
        return;
    }
    activeName = name.trimmed();
    maxSecs = qMax(0, duration);
    maxValid = qMax(0, limit);
    nominalHz = nominal;
    tol = tolerance;
    state["triggered"] = trigger;
    pre.clear();
    if (trigger)
    {
        mode = "armed";
        state["record"] = "等待触发";
    }
    else
        beginFile();
    dirty = true;
}
void Desk::stop()
{
    if (mode == "writing")
    {
        record(QJsonObject{{"type", "end"}, {"received_utc", nowUtc()}});
        file.close();
    }
    mode = "idle";
    state["record"] = "预览";
    pre.clear();
    dirty = true;
}
void Desk::mark(QString text)
{
    if (!text.trimmed().isEmpty() && file.isOpen())
        event("marker", text.trimmed());
}
void Desk::pausePlot(bool pause)
{
    paused = pause;
    if (!pause)
        plotDirty = true;
}
void Desk::inspect(QString session, int offset)
{
    if (session.isEmpty())
        return;
    history = true;
    graph.clear();
    int total = 0;
    offset = qMax(0, offset);
    const auto rows = Records::page(Records::path(session), offset, 400, total);
    for (auto &r : rows)
        graph << r.toVariantMap();
    state["page"] = offset;
    state["total"] = total;
    dirty = true;
    emit plotted();
}
void Desk::live()
{
    history = false;
    paused = false;
    plotDirty = true;
    dirty = true;
}
void Desk::exportFile(QString session, QUrl url, int first, int last)
{
    QString error;
    QString src = session.isEmpty() ? lastFile : Records::path(session);
    if (src.isEmpty() || !url.isLocalFile())
    {
        note("请选择一条实验记录和导出文件");
        return;
    }
    if (Records::exportJson(src, url.toLocalFile(), error, first, last))
        note("已导出 " + url.toLocalFile());
    else
        note(error);
}
void Desk::saveLog(QUrl url)
{
    QSaveFile out(url.toLocalFile());
    if (!out.open(QIODevice::WriteOnly))
    {
        note(out.errorString());
        return;
    }
    if (traffic.isOpen())
    {
        traffic.flush();
        QFile input(traffic.fileName());
        if (!input.open(QIODevice::ReadOnly))
        {
            note(input.errorString());
            return;
        }
        while (!input.atEnd())
            if (out.write(input.read(65536)) < 0)
            {
                note(out.errorString());
                return;
            }
    }
    else
        out.write(logs.join('\n').toUtf8());
    if (out.commit())
        note("通信日志已导出");
    else
        note(out.errorString());
}
bool Desk::replay(const QString &input)
{
    if (mode != "idle")
    {
        note("请先结束当前记录");
        return false;
    }
    QFile f(input);
    if (!f.open(QIODevice::ReadOnly))
    {
        note(f.errorString());
        return false;
    }
    disconnectLink();
    activeName = QFileInfo(input).completeBaseName();
    state["source"] = "日志导入";
    state["latest"] = QVariantMap{};
    state["triggered"] = false;
    maxSecs = maxValid = 0;
    nominalHz = tol = 0;
    liveGraph.clear();
    split("导入日志");
    if (!beginFile())
        return false;
    QTextStream in(&f);
    in.setEncoding(QStringConverter::Utf8);
    QRegularExpression prefix(R"((?:^|[：:\s])((?:MEAS|REF|BOOT)\s+.*)$)");
    int rows = 0;
    while (!in.atEnd())
    {
        auto sourceLine = in.readLine();
        if (sourceLine.startsWith('['))
        {
            auto end = sourceLine.indexOf(']');
            auto stamp =
                QDateTime::fromString(sourceLine.mid(1, end - 1), "yyyy-MM-dd HH:mm:ss.zzz");
            importedTime = stamp.isValid() ? stamp.toUTC().toString(Qt::ISODateWithMs) : QString();
        }
        auto match = prefix.match(sourceLine);
        if (match.hasMatch())
        {
            line(match.captured(1).toUtf8());
            ++rows;
        }
    }
    importedTime.clear();
    stop();
    if (!rows)
    {
        QFile::remove(lastFile);
        lastFile.clear();
        emit sessionsChanged();
    }
    note(QString("已导入 %1 行").arg(rows));
    return rows > 0;
}
bool Desk::importLog(QUrl url)
{
    return url.isLocalFile() && replay(url.toLocalFile());
}
