/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#pragma once

#include "platform/platform_tray.h"

#include <QtCore/QJsonObject>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtGui/QIcon>
#include <QtGui/QImage>

#include <memory>
#include <vector>

namespace Ui {
class DynamicImage;
} // namespace Ui

namespace Platform {

struct TrayEventBridge;

void SetupTrayHandler();

void HideToStatusBar();
void ShowFromStatusBar();

class Tray final {
public:
	Tray();
	~Tray();

	[[nodiscard]] rpl::producer<> aboutToShowRequests() const;
	[[nodiscard]] rpl::producer<> showFromTrayRequests() const;
	[[nodiscard]] rpl::producer<> hideToTrayRequests() const;
	[[nodiscard]] rpl::producer<> iconClicks() const;

	[[nodiscard]] bool hasIcon() const;

	void createIcon();
	void destroyIcon();
	void updateIcon();

	void createMenu();
	void destroyMenu();

	void addAction(rpl::producer<QString> text, Fn<void()> &&callback);
	void addAction(
		rpl::producer<QString> text,
		Fn<void()> &&callback,
		const QIcon &icon);
	void addAction(
		rpl::producer<QString> text,
		Fn<void()> &&callback,
		std::shared_ptr<Ui::DynamicImage> icon,
		int size);
	void addSeparator();

	void showTrayMessage() const;
	[[nodiscard]] bool hasTrayMessageSupport() const;

	[[nodiscard]] rpl::lifetime &lifetime();

private:
	struct Item {
		QString id;
		std::shared_ptr<QString> title;
		std::shared_ptr<QImage> icon;
		Fn<void()> callback;
	};

	friend struct TrayEventBridge;

	void applyEvent(const QJsonObject &event);
	void pushCreate();
	void pushMenu();
	void pushHover();
	void scheduleMenuPush();
	void addItem(
		rpl::producer<QString> text,
		Fn<void()> &&callback,
		std::shared_ptr<QString> title,
		std::shared_ptr<QImage> icon);

	std::vector<Item> _items;
	rpl::event_stream<> _iconClicks;
	rpl::lifetime _lifetime;
	rpl::lifetime _menuLifetime;
	QTimer _pushTimer;
	bool _hasIcon = false;
	int _nextId = 0;
};

} // namespace Platform
