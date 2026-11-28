/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#pragma once

#include "ui/rp_widget.h"

#include <QtCore/QPoint>

namespace Platform {

class DragArea final : public Ui::RpWidget {
public:
	explicit DragArea(QWidget *parent);

	void moveToWindow();

protected:
	void mousePressEvent(QMouseEvent *e) override;
	void mouseMoveEvent(QMouseEvent *e) override;
	void mouseReleaseEvent(QMouseEvent *e) override;
	void mouseDoubleClickEvent(QMouseEvent *e) override;

private:
	QPoint _pressPosition;
	QPoint _windowPosition;
	bool _pressed = false;
	bool _manual = false;

};

} // namespace Platform
