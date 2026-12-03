// Windows frequency meter workstation, with the same replay decoder used by the GUI.
#include "desk.h"
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QTextStream>
#ifdef Q_OS_WIN
#include "windowframe.h"
#include <QQuickWindow>
#endif
int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setOrganizationName("FrequencyMeterLab");
    app.setApplicationName("FrequencyDesk");
    app.setWindowIcon(QIcon(":/brand/meter.ico"));
    QQuickStyle::setStyle("Basic");
    Desk desk;
    const auto args = app.arguments();
    int replay = args.indexOf("--replay"), exp = args.indexOf("--export");
    if (replay > 0)
    {
        if (!desk.replay(args.value(replay + 1)))
            return 2;
        if (exp > 0)
        {
            QString err;
            if (!Records::exportJson(desk.recentFile(), args.value(exp + 1), err))
            {
                QTextStream(stderr) << desk.recentFile() << " : " << err << Qt::endl;
                return 3;
            }
            return 0;
        }
    }
#ifdef Q_OS_WIN
    WindowFrame windowFrame;
#endif
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("desk", &desk);
#ifdef Q_OS_WIN
    engine.rootContext()->setContextProperty("windowFrame", &windowFrame);
#endif
    engine.loadFromModule("FrequencyDesk", "Main");
    if (engine.rootObjects().isEmpty())
        return 1;
#ifdef Q_OS_WIN
    windowFrame.attach(qobject_cast<QQuickWindow *>(engine.rootObjects().first()));
#endif
    return app.exec();
}
