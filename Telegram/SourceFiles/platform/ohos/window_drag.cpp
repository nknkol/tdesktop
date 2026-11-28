/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/window_drag.h"

#include "styles/style_window.h"

#include <QtGui/QMouseEvent>
#include <QtGui/QWindow>

#include <algorithm>

namespace Platform {
namespace {

constexpr auto kDragThreshold = 4;

} // namespace

DragArea::DragArea(QWidget *parent)
: RpWidget(parent) {
	show();
}

void DragArea::moveToWindow() {
	const auto parent = parentWidget();
	if (!parent) {
		return;
	}
	setGeometry(
		0,
		0,
		std::max(parent->width() - st::windowControlsInset, 0),
		st::windowDragHeight);
	raise();
}

void DragArea::mousePressEvent(QMouseEvent *e) {
	if (e->button() != Qt::LeftButton) {
		RpWidget::mousePressEvent(e);
		return;
	}
	_pressed = true;
	_manual = false;
	_pressPosition = e->globalPosition().toPoint();
	_windowPosition = window()->pos();
	e->accept();
}

void DragArea::mouseMoveEvent(QMouseEvent *e) {
	if (!_pressed || !(e->buttons() & Qt::LeftButton)) {
		return;
	}
	const auto position = e->globalPosition().toPoint();
	if (!_manual) {
		if ((position - _pressPosition).manhattanLength() < kDragThreshold) {
			return;
		}
		if (const auto handle = window()->windowHandle()) {
			if (handle->startSystemMove()) {
				_pressed = false;
				return;
			}
		}
		_manual = true;
		grabMouse();
	}
	if (const auto handle = window()->windowHandle()) {
		handle->setPosition(_windowPosition + (position - _pressPosition));
	} else {
		window()->move(_windowPosition + (position - _pressPosition));
	}
}

void DragArea::mouseReleaseEvent(QMouseEvent *e) {
	if (_manual) {
		releaseMouse();
	}
	_manual = false;
	_pressed = false;
	RpWidget::mouseReleaseEvent(e);
}

void DragArea::mouseDoubleClickEvent(QMouseEvent *e) {
	if (e->button() != Qt::LeftButton) {
		return;
	}
	const auto state = window()->windowState();
	window()->setWindowState((state & Qt::WindowMaximized)
		? (state & ~Qt::WindowMaximized)
		: (state | Qt::WindowMaximized));
}

} // namespace Platform
