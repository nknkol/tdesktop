/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/main_window_ohos.h"

#include "core/application.h"
#include "platform/ohos/file_save_ohos.h"

#include "platform/ohos/specific_ohos.h"
#include "webview/platform/ohos/webview_ohos_host.h"
#include "platform/ohos/notifications_manager_ohos.h"
#include "platform/ohos/window_controls.h"
#include "platform/ohos/stall_watch.h"
#include "platform/ohos/tray_ohos.h"
#include "platform/ohos/url_scheme_ohos.h"
#include "platform/ohos/window_drag.h"
#include "ui/ui_utility.h"
#include "window/window_session_controller.h"
#include "window/main_window.h"
#include "main/main_session.h"
#include "styles/style_widgets.h"
#include "window/themes/window_theme.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QDateTime>
#include <QtCore/QElapsedTimer>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QMetaObject>
#include <QtCore/QTimer>
#include <QtCore/QPointer>
#include <QtGui/QWindow>
#include <QtGui/QPaintEvent>
#include <QtGui/QResizeEvent>
#include <QtWidgets/QApplication>

#include <algorithm>

namespace Platform {
namespace {

void SetupQuitHandler() {
	static const char Token = 0;
	AddPlatformEventHandler(&Token, [] (const QJsonObject &event) {
		if (event.value(u"type"_q).toString() != u"app.quit"_q) {
			return false;
		}
		QMetaObject::invokeMethod(
			QCoreApplication::instance(),
			[] { Core::Quit(); },
			Qt::QueuedConnection);
		return true;
	});
}

void SetupWebviewTransport() {
	Webview::OhosHost::SetTransport({
		.send = [] (const QJsonObject &command) {
			return SendCommandToPlatform(command);
		},
		.addHandler = [] (
				const void *token,
				Webview::OhosHost::HandlerCallback callback) {
			AddPlatformEventHandler(token, std::move(callback));
		},
		.removeHandler = [] (const void *token) {
			RemovePlatformEventHandler(token);
		},
	});
}

void LogRestoreTrace(const QString &what, qint64 elapsed) {
	LogWindowRestore(u"+%1ms %2"_q.arg(elapsed).arg(what));
}

void SendSnapshotCommand(bool shown);

class RestoreTrace final : public QObject {
public:
	explicit RestoreTrace(not_null<QWidget*> window) : _window(window.get()) {
		{
			auto log = QFile(psAppCachePath() + u"window-restore.log"_q);
			[[maybe_unused]] const auto cleared = log.open(
				QIODevice::WriteOnly | QIODevice::Truncate);
		}
		window->installEventFilter(this);
		_quiet.setSingleShot(true);
		_quiet.setInterval(kQuietReleaseDelay);
		QObject::connect(&_quiet, &QTimer::timeout, [this] {
			releaseSnapshot();
		});
		_cap.setSingleShot(true);
		_cap.setInterval(kForcedReleaseDelay);
		QObject::connect(&_cap, &QTimer::timeout, [this] {
			releaseSnapshot();
		});
	}

protected:
	bool eventFilter(QObject *object, QEvent *event) override {
		const auto type = event->type();
		if (type == QEvent::Show && object == _window) {
			_events = 0;
			_snapshotReleased = false;
			_sawFullPaint = false;
			_quiet.stop();
			_cap.start();
			_elapsed.start();
			LogRestoreTrace(u"show"_q, 0);
			if (const auto handle = _window->windowHandle()) {
				if (!_handleWatched) {
					_handleWatched = true;
					handle->installEventFilter(this);
				}
			}
			return false;
		} else if (!_elapsed.isValid() || _events > kMaxLoggedEvents) {
			return false;
		}
		++_events;
		if (object != _window) {
			if (type == QEvent::Expose) {
				LogRestoreTrace(u"surface expose"_q, _elapsed.elapsed());
			} else if (type == QEvent::UpdateRequest) {
				LogRestoreTrace(u"surface updateRequest"_q, _elapsed.elapsed());
			} else if (type == QEvent::Show) {
				LogRestoreTrace(u"surface show"_q, _elapsed.elapsed());
			}
			return false;
		} else if (type == QEvent::Hide) {
			LogRestoreTrace(u"hide"_q, _elapsed.elapsed());
			_elapsed.invalidate();
			_quiet.stop();
			_cap.stop();
		} else if (type == QEvent::Paint) {
			const auto rect = static_cast<QPaintEvent*>(event)->rect();
			const auto widget = static_cast<QWidget*>(object);
			if (!_snapshotReleased) {
				const auto area = qint64(rect.width()) * rect.height();
				const auto total = qint64(widget->width()) * widget->height();
				if (total > 0 && area * 4 >= total) {
					_sawFullPaint = true;
				}
				if (_sawFullPaint) {
					_quiet.start();
				}
			}
			if (_elapsed.elapsed() <= kMaxTraceElapsed) {
				LogRestoreTrace(
					u"paint %1x%2 window %3x%4"_q
						.arg(rect.width())
						.arg(rect.height())
						.arg(widget->width())
						.arg(widget->height()),
					_elapsed.elapsed());
			}
		} else if (type == QEvent::ActivationChange) {
			LogRestoreTrace(
				u"activation %1"_q.arg(
					QApplication::activeWindow() ? u"on"_q : u"off"_q),
				_elapsed.elapsed());
		} else if (type == QEvent::Resize) {
			const auto size = static_cast<QResizeEvent*>(event)->size();
			LogRestoreTrace(
				u"resize %1x%2"_q.arg(size.width()).arg(size.height()),
				_elapsed.elapsed());
		} else if (type == QEvent::WindowStateChange) {
			LogRestoreTrace(u"stateChanged"_q, _elapsed.elapsed());
		}
		return false;
	}

private:
	static constexpr auto kMaxLoggedEvents = 2000;
	static constexpr auto kMaxTraceElapsed = 4000;
	static constexpr auto kQuietReleaseDelay = 250;
	static constexpr auto kForcedReleaseDelay = 2500;

	void releaseSnapshot() {
		if (_snapshotReleased) {
			return;
		}
		_snapshotReleased = true;
		_quiet.stop();
		_cap.stop();
		SendSnapshotCommand(false);
	}

	QPointer<QWidget> _window;
	QElapsedTimer _elapsed;
	QTimer _quiet;
	QTimer _cap;
	int _events = 0;
	bool _handleWatched = false;
	bool _sawFullPaint = false;
	bool _snapshotReleased = true;
};

void SendSnapshotCommand(bool shown) {
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"window.snapshot"_q },
		{ u"shown"_q, shown },
	});
}

void CaptureRestoreSnapshot(not_null<QWidget*> window) {
	const auto image = window->grab().toImage();
	if (image.isNull()) {
		return;
	}
	const auto base = QFileInfo(QDir::homePath()).absolutePath();
	const auto directory = base + u"/haps/entry/cache"_q;
	QDir().mkpath(directory);
	const auto path = directory + u"/window-snapshot.jpg"_q;
	if (image.save(path, "JPG", 85)) {
		SendSnapshotCommand(true);
	}
}

void ApplyFloatingTitleButtonColors() {
	const auto over = Window::Theme::IsNightMode()
		? QColor(255, 255, 255, 40)
		: QColor(0, 0, 0, 26);
	st::titleButtonBg.set(0, 0, 0, 0);
	st::titleButtonBgActive.set(0, 0, 0, 0);
	st::titleButtonCloseBg.set(0, 0, 0, 0);
	st::titleButtonCloseBgActive.set(0, 0, 0, 0);
	st::titleButtonBgOver.set(
		over.red(), over.green(), over.blue(), over.alpha());
	st::titleButtonBgActiveOver.set(
		over.red(), over.green(), over.blue(), over.alpha());
}

} // namespace

MainWindow::MainWindow(not_null<Window::Controller*> controller)
: Window::MainWindow(controller) {
	ApplyFloatingTitleButtonColors();
	Window::Theme::IsNightModeValue(
	) | rpl::on_next([=] {
		ApplyFloatingTitleButtonColors();
	}, lifetime());

	SetupStallWatch();
	SetupQuitHandler();
	SetupTrayHandler();
	SetupUrlSchemeHandler();
	SetupWebviewTransport();
	Platform::File::StartStagingWatch();
	Platform::File::RequestDownloadDirectory();
	_controls = Ui::CreateChild<WindowControls>(this);
	_dragArea = Ui::CreateChild<DragArea>(this);
	updateWindowControls();
	new RestoreTrace(this);
}

void MainWindow::updateWindowControls() {
	if (_dragArea) {
		_dragArea->moveToWindow();
	}
	if (_controls) {
		_controls->moveToWindow();
		_controls->raise();
	}
}

void MainWindow::resizeEvent(QResizeEvent *e) {
	Window::MainWindow::resizeEvent(e);
	updateWindowControls();
}

void MainWindow::showEvent(QShowEvent *e) {
	Window::MainWindow::showEvent(e);
	updateWindowControls();
	if (_controls) {
		_controls->resetHoverState();
	}
	if (_hiddenToStatusBar) {
		_hiddenToStatusBar = false;
		ShowFromStatusBar();
	}
}

void MainWindow::closeWithoutDestroy() {
	if (_controls) {
		_controls->resetHoverState();
	}
	CaptureRestoreSnapshot(this);
	Window::MainWindow::closeWithoutDestroy();
	_hiddenToStatusBar = true;
	HideToStatusBar();
}

void MainWindow::updateWindowIcon() {
	const auto session = sessionController()
		? &sessionController()->session()
		: nullptr;
	setWindowIcon(Window::CreateIcon(session));
}

void MainWindow::unreadCounterChangedHook() {
	if (!isPrimary()) {
		return;
	}
	Notifications::SetBadge(std::max(Core::App().unreadBadge(), 0));
}

int32 ScreenNameChecksum(const QString &name) {
	return qHash(name);
}

int32 ScreenNameChecksum(const QScreen *screen) {
	return screen ? ScreenNameChecksum(screen->name()) : 0;
}

QString ScreenDisplayLabel(const QScreen *screen) {
	return screen ? screen->name() : QString();
}

} // namespace Platform
