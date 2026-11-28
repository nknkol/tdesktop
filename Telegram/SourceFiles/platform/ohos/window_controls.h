/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#pragma once

#include "base/object_ptr.h"
#include "ui/rp_widget.h"

#include <QtGui/QColor>

namespace Platform {

class WindowControls final : public Ui::RpWidget {
public:
	explicit WindowControls(QWidget *parent);
	~WindowControls();

	void moveToWindow();
	void moveToWindow(int centerInHeight);
	void resetHoverState();

	[[nodiscard]] QColor glyphColor(bool over) const;

protected:
	void paintEvent(QPaintEvent *e) override;

private:
	class Button;

	void updateColors();
	void minimize();
	void close();

	object_ptr<Button> _minimize;
	object_ptr<Button> _close;
	QColor _fg;
	QColor _fgOver;

};

} // namespace Platform
