#pragma once

#include <QObject>
#include <QPointer>

class QQuickWindow;

class WindowFrame final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool alwaysOnTop READ alwaysOnTop NOTIFY alwaysOnTopChanged)
public:
    void attach(QQuickWindow *window);
    bool alwaysOnTop() const;
    Q_INVOKABLE void setAlwaysOnTop(bool enabled);
signals:
    void alwaysOnTopChanged();
private:
    QPointer<QQuickWindow> m_window;
};
