// Measurement decoding, append-only sessions, replay and structured JSON export.
#pragma once
#include <QFile>
#include <QJsonObject>
#include <QStringList>
#include <QVariantList>

namespace Records
{
QJsonObject decode(const QByteArray &line);
QString folder();
QString path(const QString &name);
QStringList sessions();
QList<QJsonObject> page(const QString &file, int start, int limit, int &total);
bool exportJson(const QString &source, const QString &target, QString &error, int firstSample = 0,
                int lastSample = -1);
} // namespace Records
