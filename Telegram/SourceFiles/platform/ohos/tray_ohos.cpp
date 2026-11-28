/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/tray_ohos.h"

#include "base/debug_log.h"
#include "base/timer.h"
#include "base/weak_ptr.h"
#include "core/version.h"
#include "platform/ohos/specific_ohos.h"
#include "ui/dynamic_image.h"

#include <QtCore/QBuffer>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QMetaObject>
#include <QtGui/QIcon>

namespace Platform {
namespace {

constexpr auto kMaxMenuItems = 20;
constexpr auto kMaxIconBytes = 96 * 1024;
constexpr auto kMenuIconSize = 48;

Tray *Current = nullptr;

[[nodiscard]] QString EncodeIcon(const QImage &image) {
	if (image.isNull()) {
		return {};
	}
	auto bytes = QByteArray();
	auto buffer = QBuffer(&bytes);
	buffer.open(QIODevice::WriteOnly);
	if (!image.save(&buffer, "PNG") || bytes.size() > kMaxIconBytes) {
		return {};
	}
	return QString::fromLatin1(bytes.toBase64());
}

} // namespace

struct TrayEventBridge {
	static void Handle(const QJsonObject &event) {
		if (Current) {
			Current->applyEvent(event);
		}
	}
};

void SetupTrayHandler() {
	static const char Token = 0;
	AddPlatformEventHandler(&Token, [] (const QJsonObject &event) {
		const auto type = event.value(u"type"_q).toString();
		if (!type.startsWith(u"tray."_q)) {
			return false;
		}
		TrayEventBridge::Handle(event);
		return true;
	});
}

void HideToStatusBar() {
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"window.hide"_q },
	});
}

void ShowFromStatusBar() {
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"window.show"_q },
	});
}

Tray::Tray() {
	Current = this;
	_pushTimer.setSingleShot(true);
	_pushTimer.setInterval(0);
	QObject::connect(&_pushTimer, &QTimer::timeout, &_pushTimer, [=] {
		pushMenu();
	});
}

Tray::~Tray() {
	if (Current == this) {
		Current = nullptr;
	}
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"tray.destroy"_q },
	});
}

rpl::producer<> Tray::aboutToShowRequests() const {
	return rpl::never<>();
}

rpl::producer<> Tray::showFromTrayRequests() const {
	return rpl::never<>();
}

rpl::producer<> Tray::hideToTrayRequests() const {
	return rpl::never<>();
}

rpl::producer<> Tray::iconClicks() const {
	return _iconClicks.events();
}

bool Tray::hasIcon() const {
	return _hasIcon;
}

void Tray::createIcon() {
	pushCreate();
}

void Tray::destroyIcon() {
	_hasIcon = false;
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"tray.destroy"_q },
	});
}

void Tray::updateIcon() {
	pushHover();
}

void Tray::createMenu() {
	destroyMenu();
}

void Tray::destroyMenu() {
	_items.clear();
	_menuLifetime.destroy();
}

void Tray::addAction(rpl::producer<QString> text, Fn<void()> &&callback) {
	addAction(std::move(text), std::move(callback), QIcon());
}

void Tray::addAction(
		rpl::producer<QString> text,
		Fn<void()> &&callback,
		const QIcon &icon) {
	auto image = icon.isNull()
		? std::shared_ptr<QImage>()
		: std::make_shared<QImage>(icon.pixmap(
			kMenuIconSize,
			kMenuIconSize).toImage());
	addItem(
		std::move(text),
		std::move(callback),
		std::make_shared<QString>(),
		std::move(image));
}

void Tray::addAction(
		rpl::producer<QString> text,
		Fn<void()> &&callback,
		std::shared_ptr<Ui::DynamicImage> icon,
		int size) {
	if (!icon) {
		addItem(
			std::move(text),
			std::move(callback),
			std::make_shared<QString>(),
			nullptr);
		return;
	}
	auto image = std::make_shared<QImage>(icon->image(size));
	const auto update = crl::guard(&_pushTimer, [=] {
		*image = icon->image(size);
		scheduleMenuPush();
	});
	icon->subscribeToUpdates([=] {
		crl::on_main(update);
	});
	_menuLifetime.add([=] {
		icon->subscribeToUpdates(nullptr);
	});
	addItem(
		std::move(text),
		std::move(callback),
		std::make_shared<QString>(),
		std::move(image));
}

void Tray::addSeparator() {
}

void Tray::addItem(
		rpl::producer<QString> text,
		Fn<void()> &&callback,
		std::shared_ptr<QString> title,
		std::shared_ptr<QImage> icon) {
	auto item = Item();
	item.id = u"t"_q + QString::number(++_nextId);
	item.title = std::move(title);
	item.icon = std::move(icon);
	item.callback = std::move(callback);
	_items.push_back(std::move(item));

	const auto weak = _items.back().title;
	std::move(text) | rpl::on_next([=](const QString &value) {
		*weak = value;
		scheduleMenuPush();
	}, _menuLifetime);

	scheduleMenuPush();
}

void Tray::showTrayMessage() const {
}

bool Tray::hasTrayMessageSupport() const {
	return false;
}

rpl::lifetime &Tray::lifetime() {
	return _lifetime;
}

void Tray::applyEvent(const QJsonObject &event) {
	const auto type = event.value(u"type"_q).toString();
	if (type == u"tray.created"_q) {
		_hasIcon = true;
		pushHover();
		pushMenu();
	} else if (type == u"tray.unavailable"_q) {
		_hasIcon = false;
		LOG(("Tray Error: status bar is not available."));
	} else if (type == u"tray.click"_q) {
		QMetaObject::invokeMethod(&_pushTimer, [=] {
			_iconClicks.fire({});
		}, Qt::QueuedConnection);
	} else if (type == u"tray.menu"_q) {
		const auto id = event.value(u"id"_q).toString();
		auto callback = Fn<void()>();
		for (const auto &item : _items) {
			if (item.id == id) {
				callback = item.callback;
				break;
			}
		}
		if (callback) {
			QMetaObject::invokeMethod(&_pushTimer, std::move(callback),
				Qt::QueuedConnection);
		}
	}
}

void Tray::pushCreate() {
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"tray.create"_q },
		{ u"title"_q, AppName.utf16() },
	});
}

void Tray::pushMenu() {
	auto items = QJsonArray();
	for (const auto &item : _items) {
		if (items.size() >= kMaxMenuItems) {
			break;
		}
		auto object = QJsonObject();
		object.insert(u"id"_q, item.id);
		object.insert(
			u"title"_q,
			item.title ? *item.title : QString());
		const auto encoded = item.icon
			? EncodeIcon(*item.icon)
			: QString();
		if (!encoded.isEmpty()) {
			object.insert(u"iconPng"_q, encoded);
		}
		items.append(object);
	}
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"tray.menu"_q },
		{ u"items"_q, items },
	});
}

void Tray::pushHover() {
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"tray.hover"_q },
		{ u"hover"_q, AppName.utf16() },
	});
}

void Tray::scheduleMenuPush() {
	if (!_pushTimer.isActive()) {
		_pushTimer.start();
	}
}

bool HasMonochromeSetting() {
	return false;
}

} // namespace Platform
