/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/main_window_ohos.h"

#include "window/window_session_controller.h"
#include "window/main_window.h"
#include "main/main_session.h"

namespace Platform {

MainWindow::MainWindow(not_null<Window::Controller*> controller)
: Window::MainWindow(controller) {
}

void MainWindow::updateWindowIcon() {
	const auto session = sessionController()
		? &sessionController()->session()
		: nullptr;
	setWindowIcon(Window::CreateIcon(session));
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
