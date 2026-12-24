#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QUrl>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("codexbar"));
    app.setDesktopFileName(QStringLiteral("com.steipete.CodexBar"));
    const QString icon = QString::fromLocal8Bit(qgetenv("CODEXBAR_ICON"));
    if (!icon.isEmpty())
        app.setWindowIcon(QIcon(icon));
    if (argc < 2)
        return 2;
    QQmlApplicationEngine engine;
    engine.load(QUrl::fromLocalFile(QString::fromLocal8Bit(argv[1])));
    if (engine.rootObjects().isEmpty())
        return 1;
    return app.exec();
}
