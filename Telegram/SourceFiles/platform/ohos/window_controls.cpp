/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/window_controls.h"

#include "ui/abstract_button.h"
#include "ui/painter.h"
#include "ui/style/style_core.h"
#include "styles/style_window.h"
#include "styles/style_info.h"
#include "styles/style_widgets.h"
#include "window/themes/window_theme.h"

namespace Platform {
namespace {

enum class Kind {
	Minimize,
	Close,
};

} // namespace

class WindowControls::Button final : public Ui::AbstractButton {
public:
	Button(
		QWidget *parent,
		not_null<WindowControls*> owner,
		Kind kind)
	: AbstractButton(parent)
	, _owner(owner)
	, _kind(kind) {
		setPointerCursor(false);
		setAcceptBoth(true, true);
	}

protected:
	void paintEvent(QPaintEvent *e) override {
		auto p = QPainter(this);
		auto hq = PainterHighQualityEnabler(p);
		const auto over = isOver() || isDown();
		const auto fg = _owner->glyphColor(over);
		const auto radius = style::ConvertFloatScale(8.);
		if (isOver()) {
			p.setPen(Qt::NoPen);
			p.setBrush(QColor(
				fg.red(),
				fg.green(),
				fg.blue(),
				isDown() ? 44 : 24));
			p.drawRoundedRect(
				QRect(rect()).marginsRemoved(QMargins(
					style::ConvertScale(3),
					style::ConvertScale(3),
					style::ConvertScale(3),
					style::ConvertScale(3))),
				radius,
				radius);
		}
		p.setPen(QPen(
			fg,
			style::ConvertFloatScale(1.6),
			Qt::SolidLine,
			Qt::RoundCap,
			Qt::RoundJoin));
		p.setBrush(Qt::NoBrush);

		const auto center = QRectF(rect()).center();
		const auto half = style::ConvertFloatScale(6.);
		switch (_kind) {
		case Kind::Minimize:
			p.drawLine(
				QPointF(center.x() - half, center.y()),
				QPointF(center.x() + half, center.y()));
			break;
		case Kind::Close:
			p.drawLine(
				QPointF(center.x() - half, center.y() - half),
				QPointF(center.x() + half, center.y() + half));
			p.drawLine(
				QPointF(center.x() + half, center.y() - half),
				QPointF(center.x() - half, center.y() + half));
			break;
		}
	}

private:
	not_null<WindowControls*> _owner;
	Kind _kind = Kind::Minimize;

};

WindowControls::WindowControls(QWidget *parent)
: RpWidget(parent)
, _minimize(this, not_null(this), Kind::Minimize)
, _close(this, not_null(this), Kind::Close) {
	const auto button = st::windowControlsButton;
	resize(2 * button, button);
	_minimize->setGeometry(0, 0, button, button);
	_close->setGeometry(button, 0, button, button);

	_minimize->setClickedCallback([=] { minimize(); });
	_close->setClickedCallback([=] { close(); });

	updateColors();
	style::PaletteChanged(
	) | rpl::on_next([=] {
		updateColors();
	}, lifetime());

	Window::Theme::IsNightModeValue(
	) | rpl::on_next([=] {
		updateColors();
	}, lifetime());
}

WindowControls::~WindowControls() = default;

void WindowControls::updateColors() {
	const auto night = Window::Theme::IsNightMode();
	_fg = night ? QColor(238, 238, 238) : QColor(72, 76, 82);
	_fgOver = night ? QColor(255, 255, 255) : QColor(28, 30, 34);
	update();
}

QColor WindowControls::glyphColor(bool over) const {
	return over ? _fgOver : _fg;
}

void WindowControls::resetHoverState() {
	_minimize->clearState();
	_close->clearState();
}

void WindowControls::moveToWindow() {
	moveToWindow(st::topBarHeight);
}

void WindowControls::moveToWindow(int centerInHeight) {
	const auto parent = parentWidget();
	if (!parent) {
		return;
	}
	const auto top = (centerInHeight - st::windowControlsButton) / 2;
	const auto x = parent->width() - width() - st::windowControlsSkip;
	setGeometry(x, top, width(), height());
	raise();
}

void WindowControls::paintEvent(QPaintEvent *e) {
}

void WindowControls::minimize() {
	if (const auto window = this->window()) {
		window->setWindowState(window->windowState() | Qt::WindowMinimized);
	}
}

void WindowControls::close() {
	if (const auto window = this->window()) {
		window->close();
	}
}

} // namespace Platform
