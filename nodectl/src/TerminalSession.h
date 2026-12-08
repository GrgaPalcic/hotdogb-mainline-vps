#pragma once

#include <QColor>
#include <QFont>
#include <QObject>
#include <QQuickPaintedItem>
#include <QSocketNotifier>
#include <QString>
#include <QVariantList>

#include <deque>
#include <memory>
#include <sys/types.h>
#include <vector>

struct TermCell {
    char32_t ch = U' ';
    QColor fg = QColor(QStringLiteral("#EEF0ED"));
    QColor bg = QColor(); // invalid = transparent (viewport bg)
    bool bold = false;
    bool inverse = false;
};

using TermRow = std::vector<TermCell>;

class TerminalTab : public QObject {
    Q_OBJECT

public:
    TerminalTab(const QString &title, const QString &command, int cols, int rows, QObject *parent = nullptr);
    ~TerminalTab() override;

    QString title() const { return m_title; }
    bool alive() const { return m_masterFd >= 0; }
    int cols() const { return m_cols; }
    int rows() const { return m_rows; }
    int cursorRow() const { return m_cursorRow; }
    int cursorCol() const { return m_cursorCol; }
    bool cursorVisible() const { return m_cursorVisible; }
    int scrollbackSize() const { return static_cast<int>(m_scrollback.size()); }
    int scrollOffset() const { return m_scrollOffset; }
    bool inAltScreen() const { return m_inAltScreen; }

    const TermRow &visibleRow(int row) const;

    void resize(int cols, int rows);
    void writeBytes(const QByteArray &data);
    void scrollBy(int deltaLines);
    void resetScroll();

signals:
    void updated();
    void exited();

private:
    void spawn(const QString &command);
    void onReadable();
    void feedBytes(const char *data, int len);
    void handleCodepoint(char32_t cp);
    void handleCsi(char finalByte);
    void applySgr(const std::vector<int> &params);
    void putChar(char32_t cp);
    void lineFeed();
    void reverseIndex();
    void scrollUp(int top, int bottom, int count);
    void scrollDown(int top, int bottom, int count);
    void clearGrid(std::vector<TermRow> &grid, int cols, int rows);
    void enterAltScreen();
    void leaveAltScreen();

    static QColor ansi256Color(int idx);
    static QColor ansi16Color(int idx, bool bright);

    QString m_title;
    int m_masterFd = -1;
    pid_t m_childPid = -1;
    QSocketNotifier *m_notifier = nullptr;

    int m_cols = 80;
    int m_rows = 24;
    int m_cursorRow = 0;
    int m_cursorCol = 0;
    int m_savedRow = 0;
    int m_savedCol = 0;
    int m_scrollTop = 0;
    int m_scrollBottom = 23;
    bool m_cursorVisible = true;
    bool m_pendingWrap = false;
    bool m_inAltScreen = false;
    int m_scrollOffset = 0;

    // Current pen attributes
    QColor m_fg = QColor(QStringLiteral("#EEF0ED"));
    QColor m_bg;
    bool m_bold = false;
    bool m_dim = false;
    bool m_inverse = false;

    std::vector<TermRow> m_grid;
    std::vector<TermRow> m_altGrid;
    std::deque<TermRow> m_scrollback;
    TermRow m_emptyRow;

    // UTF-8 decoder state
    char32_t m_utf8Codepoint = 0;
    int m_utf8Remaining = 0;

    // ANSI/VT100 parser state
    enum class ParseState { Ground, Esc, Csi, Osc, OscEsc, Charset };
    ParseState m_state = ParseState::Ground;
    QByteArray m_csiBuf;
};

class TerminalManager : public QObject {
    Q_OBJECT

    Q_PROPERTY(QVariantList tabs READ tabs NOTIFY tabsChanged)
    Q_PROPERTY(int activeIndex READ activeIndex NOTIFY activeIndexChanged)
    Q_PROPERTY(int tabCount READ tabCount NOTIFY tabsChanged)
    Q_PROPERTY(int fontSize READ fontSize NOTIFY fontSizeChanged)
    Q_PROPERTY(bool ctrlArmed READ ctrlArmed NOTIFY modifiersChanged)
    Q_PROPERTY(bool altArmed READ altArmed NOTIFY modifiersChanged)

public:
    explicit TerminalManager(QObject *parent = nullptr);
    ~TerminalManager() override = default;

    QVariantList tabs() const;
    int activeIndex() const { return m_activeIndex; }
    int tabCount() const { return static_cast<int>(m_tabs.size()); }
    int fontSize() const { return m_fontSize; }
    bool ctrlArmed() const { return m_ctrlArmed; }
    bool altArmed() const { return m_altArmed; }

    TerminalTab *activeTab() const;

    Q_INVOKABLE void selectTab(int index);
    Q_INVOKABLE void addTab();
    Q_INVOKABLE void closeTab(int index);
    Q_INVOKABLE void increaseFont();
    Q_INVOKABLE void decreaseFont();
    Q_INVOKABLE void toggleCtrl();
    Q_INVOKABLE void toggleAlt();
    Q_INVOKABLE void sendText(const QString &text);
    Q_INVOKABLE void sendSpecialKey(const QString &keyName);
    Q_INVOKABLE void sendQtKey(int qtKey, int qtModifiers, const QString &text);

    void updateTerminalSize(int cols, int rows);

signals:
    void tabsChanged();
    void activeIndexChanged();
    void fontSizeChanged();
    void modifiersChanged();
    void activeTabContentChanged();

private:
    void createTab(const QString &title, const QString &command);
    void clearStickyModifiers();

    std::vector<std::unique_ptr<TerminalTab>> m_tabs;
    int m_activeIndex = 0;
    int m_fontSize = 26;
    int m_cols = 88;
    int m_rows = 14;
    bool m_ctrlArmed = false;
    bool m_altArmed = false;
};

class TerminalCanvas : public QQuickPaintedItem {
    Q_OBJECT

    Q_PROPERTY(TerminalManager *manager READ manager WRITE setManager NOTIFY managerChanged)
    Q_PROPERTY(int fontSize READ fontSize WRITE setFontSize NOTIFY fontSizeChanged)

public:
    explicit TerminalCanvas(QQuickItem *parent = nullptr);

    TerminalManager *manager() const { return m_manager; }
    void setManager(TerminalManager *mgr);

    int fontSize() const { return m_fontSize; }
    void setFontSize(int px);

    Q_INVOKABLE void scrollLines(int delta);

    void paint(QPainter *painter) override;

signals:
    void managerChanged();
    void fontSizeChanged();

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void wheelEvent(QWheelEvent *event) override;

private:
    void recalcGrid();

    TerminalManager *m_manager = nullptr;
    int m_fontSize = 26;
    QFont m_font;
    qreal m_charWidth = 15.6;
    qreal m_lineHeight = 36.0;
    qreal m_ascent = 26.0;
};
