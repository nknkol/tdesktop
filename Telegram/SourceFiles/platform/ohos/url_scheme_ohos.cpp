/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/url_scheme_ohos.h"

#include "base/debug_log.h"
#include "platform/ohos/specific_ohos.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QJsonObject>
#include <QtCore/QUrl>
#include <QtGui/QFileOpenEvent>

namespace Platform {
namespace {

constexpr auto kMaxUrlLength = 8192;

[[nodiscard]] QString NormalizeDeepLink(QString url) {
	url = url.trimmed();
	if (url.isEmpty() || (url.size() > kMaxUrlLength)) {
		return {};
	}
	const auto colon = url.indexOf(QChar(':'));
	if (colon <= 0) {
		return {};
	}
	const auto scheme = url.left(colon).toLower();
	auto command = url.mid(colon + 1);
	while (command.startsWith(u"//"_q)) {
		command = command.mid(2);
	}
	if (command.isEmpty()) {
		return {};
	} else if (scheme == u"tg"_q || scheme == u"telegram"_q) {
		return u"tg://"_q + command;
	} else if (scheme == u"tonsite"_q) {
		return u"tonsite://"_q + command;
	}
	return {};
}

bool HandlePlatformEvent(const QJsonObject &event) {
	if (event.value(u"type"_q).toString() != u"urlscheme.open"_q) {
		return false;
	}
	const auto url = NormalizeDeepLink(event.value(u"url"_q).toString());
	if (url.isEmpty()) {
		LOG(("Deep Link Error: unexpected url in platform event."));
		return true;
	}
	LOG(("Deep Link: opening %1.").arg(url));
	QCoreApplication::postEvent(
		QCoreApplication::instance(),
		new QFileOpenEvent(QUrl(url)));
	return true;
}

char HandlerToken = 0;

} // namespace

void SetupUrlSchemeHandler() {
	AddPlatformEventHandler(&HandlerToken, HandlePlatformEvent);
}

} // namespace Platform
