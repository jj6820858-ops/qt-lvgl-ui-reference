// Decode the instrument protocol and stream large recordings without retaining the full experiment in RAM.
#include "recording.h"
#include <QDateTime>
#include <QDir>
#include <QJsonDocument>
#include <QJsonArray>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>
#include <cmath>
#include <algorithm>

namespace Records
{
static const QMap<QByteArray, QString> fields = {
    {"seq", "seq"},       {"ms", "device_ms"},      {"REF", "reference_nominal_hz"},
    {"N", "periods"},     {"COUNT", "count_ticks"}, {"BASE8", "base_eighth_hz"},
    {"resync", "resync"}, {"reject", "reject"},     {"LCD_COUNT", "lcd_count"},
    {"PA0_Hz", "pa0_hz"}};

QJsonObject decode(const QByteArray &raw)
{
    const auto words = raw.simplified().split(' ');
    QJsonObject out{{"type", "unknown"}, {"raw", QString::fromUtf8(raw)}};
    if (words.value(0) == "BOOT")
    {
        out["type"] = "boot";
        return out;
    }
    const bool meas = words.value(0) == "MEAS";
    if (!meas && words.value(0) != "REF")
        return out;
    QJsonObject data{{"raw", out["raw"]}, {"type", meas ? "measurement" : "reference"}};
    for (const auto &w : words.mid(1))
    {
        const int pos = w.indexOf('=');
        if (pos <= 0)
            return out;
        const auto key = w.left(pos), value = w.mid(pos + 1);
        bool ok = false;
        if (fields.contains(key))
        {
            const uint n = value.toUInt(&ok);
            if (!ok)
                return out;
            data[fields[key]] = qint64(n);
        }
        else if (key == "status")
            data["device_status"] = QString::fromLatin1(value);
        else if (key == "LCD_STATUS")
            data["lcd_status"] = QString::fromLatin1(value);
        else if (key == "Hz")
        {
            const double n = value.toDouble(&ok);
            if (!ok || !std::isfinite(n) || n < 0)
                return out;
            data["frequency_hz"] = n;
        }
    }
    if (!data.contains("seq") || !data.contains("device_ms") || !data.contains("base_eighth_hz"))
        return out;
    if (!meas)
        return data.contains("pa0_hz") ? data : out;
    for (const char *key :
         {"device_status", "count_ticks", "reference_nominal_hz", "periods", "frequency_hz"})
        if (!data.contains(key))
            return out;
    if (data["device_status"] != "OK")
        data["frequency_hz"] = QJsonValue::Null;
    else if (data["count_ticks"].toInteger() == 0 || data["frequency_hz"].toDouble() <= 0)
        return out;
    if (!data.contains("reject"))
        data["reject"] = QJsonValue::Null;
    if (!data.contains("lcd_count"))
        data["lcd_count"] = QJsonValue::Null;
    return data;
}
QString folder()
{
    const QString d =
        QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + "/sessions";
    QDir().mkpath(d);
    return d;
}
QString path(const QString &name)
{
    return QDir(folder()).filePath(QFileInfo(name).fileName());
}
QStringList sessions()
{
    return QDir(folder()).entryList({"*.jsonl"}, QDir::Files, QDir::Time);
}
QList<QJsonObject> page(const QString &name, int start, int limit, int &total)
{
    total = 0;
    QList<QJsonObject> rows;
    QFile f(name);
    if (!f.open(QIODevice::ReadOnly))
        return rows;
    while (!f.atEnd())
    {
        auto obj = QJsonDocument::fromJson(f.readLine()).object();
        auto t = obj["type"].toString();
        if (t != "measurement" && t != "reference")
            continue;
        if (total >= start && rows.size() < limit)
            rows.append(obj);
        ++total;
    }
    return rows;
}
bool exportJson(const QString &src, const QString &dest, QString &error, int firstSample,
                int lastSample)
{
    if (QFileInfo(src).absoluteFilePath() == QFileInfo(dest).absoluteFilePath())
    {
        error = QStringLiteral("请选择新的 JSON 文件");
        return false;
    }
    QFile f(src);
    QSaveFile output(dest);
    if (!f.open(QIODevice::ReadOnly))
    {
        error = f.errorString();
        return false;
    }
    if (!output.open(QIODevice::WriteOnly))
    {
        error = output.errorString();
        return false;
    }
    QJsonObject metadata, summary;
    QJsonArray segments;
    QList<double> values;
    auto finishSegment = [&](int id)
    {
        if (values.isEmpty())
            return;
        std::sort(values.begin(), values.end());
        const qsizetype n = values.size();
        segments.append(QJsonObject{{"segment", id},
                                    {"valid", qint64(n)},
                                    {"min_hz", values.first()},
                                    {"max_hz", values.last()},
                                    {"peak_to_peak_hz", values.last() - values.first()},
                                    {"median_hz", (values[(n - 1) / 2] + values[n / 2]) / 2}});
        values.clear();
    };
    int sampleIndex = -1, segment = -1;
    qsizetype count = 0, valid = 0, invalid = 0;
    double low = 0, high = 0;
    output.write("{\"schema_version\":1,\"records\":[\n");
    bool first = true;
    while (!f.atEnd())
    {
        const auto bytes = f.readLine();
        QJsonParseError parse;
        const auto obj = QJsonDocument::fromJson(bytes, &parse).object();
        if (obj.isEmpty())
        {
            if (f.atEnd() && !bytes.endsWith('\n'))
                break;
            error = QStringLiteral("记录文件含损坏的数据行");
            return false;
        }
        if (obj["type"] == "session")
            metadata = obj;
        const auto type = obj["type"].toString();
        if (type == "measurement" || type == "reference")
            ++sampleIndex;
        if (type != "session" && type != "end" &&
            (sampleIndex < firstSample || (lastSample >= 0 && sampleIndex > lastSample)) &&
            (firstSample != 0 || lastSample >= 0))
            continue;
        if (obj["type"] == "measurement")
        {
            const int next = obj["segment"].toInt();
            if (next != segment)
            {
                finishSegment(segment);
                segment = next;
            }
            ++count;
            if (obj["frequency_hz"].isDouble())
            {
                const double n = obj["frequency_hz"].toDouble();
                values.append(n);
                low = valid ? std::min(low, n) : n;
                high = valid ? std::max(high, n) : n;
                ++valid;
            }
            else
                ++invalid;
        }
        if (!first)
            output.write(",\n");
        first = false;
        output.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    }
    finishSegment(segment);
    summary = {{"segments", segments},
               {"measurements", qint64(count)},
               {"valid", qint64(valid)},
               {"invalid", qint64(invalid)},
               {"min_hz", valid ? QJsonValue(low) : QJsonValue()},
               {"max_hz", valid ? QJsonValue(high) : QJsonValue()}};
    output.write("],\"session\":");
    output.write(QJsonDocument(metadata).toJson(QJsonDocument::Compact));
    output.write(",\"summary\":");
    output.write(QJsonDocument(summary).toJson(QJsonDocument::Compact));
    output.write("}\n");
    if (!output.commit())
    {
        error = output.errorString();
        return false;
    }
    return true;
}
} // namespace Records
