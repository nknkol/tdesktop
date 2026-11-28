/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/specific_ohos.h"

#include "platform/ohos/file_save_ohos.h"
#include "platform/ohos/file_share_ohos.h"

#include "base/platform/ohos/base_system_media_controls_ohos.h"
#include "data/data_location.h"

#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QJsonDocument>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/qpermissions.h>
#include <QtCore/QStandardPaths>
#include <QtGui/QDesktopServices>
#include <QtGui/QGuiApplication>
#include <QtWidgets/QApplication>
#include <QtWidgets/QSystemTrayIcon>

#include <cstdio>
#include <cstring>
#include <dlfcn.h>
#include <mutex>
#include <vector>

namespace Platform {

void LogWindowRestore(const QString &what) {
	auto log = QFile(psAppCachePath() + u"window-restore.log"_q);
	if (!log.open(QIODevice::WriteOnly | QIODevice::Append)) {
		return;
	}
	log.write(u"%1 %2\n"_q
		.arg(QDateTime::currentDateTime().toString(u"hh:mm:ss.zzz"_q))
		.arg(what).toUtf8());
}

void SendWindowBackgroundColor(const QString &color) {
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"window.background"_q },
		{ u"color"_q, color },
	});
}

namespace {

QPermission PermissionForType(PermissionType type) {
	switch (type) {
	case PermissionType::Microphone:
		return QMicrophonePermission();
	case PermissionType::Camera:
		return QCameraPermission();
	}
	Unexpected("Permission type in PermissionForType.");
}

PermissionStatus PermissionStatusFromQt(Qt::PermissionStatus status) {
	switch (status) {
	case Qt::PermissionStatus::Granted:
		return PermissionStatus::Granted;
	case Qt::PermissionStatus::Undetermined:
		return PermissionStatus::CanRequest;
	case Qt::PermissionStatus::Denied:
		return PermissionStatus::Denied;
	}
	Unexpected("Permission status in PermissionStatusFromQt.");
}

bool SendPlatformCommand(const QJsonObject &command) {
	using Callback = bool (*)(const char *);
	const auto library = dlopen("libentry.so", RTLD_NOW | RTLD_LOCAL);
	if (!library) {
		return false;
	}
	const auto callback = reinterpret_cast<Callback>(dlsym(
		library,
		"TelegramPlatformCommand"));
	auto result = false;
	if (callback) {
		const auto serialized = QJsonDocument(command).toJson(
			QJsonDocument::Compact);
		result = callback(serialized.constData());
	}
	dlclose(library);
	return result;
}

void CopyDirectoryRecursively(const QString &from, const QString &to) {
	if (!QFileInfo(from).isDir()) {
		return;
	}
	QDir().mkpath(to);
	const auto entries = QDir(from).entryInfoList(
		QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot);
	for (const auto &entry : entries) {
		const auto target = to + QChar('/') + entry.fileName();
		if (entry.isDir()) {
			CopyDirectoryRecursively(entry.absoluteFilePath(), target);
		} else {
			QFile::copy(entry.absoluteFilePath(), target);
		}
	}
}

QString AppDataPathOnce() {
	static const auto result = [] {
		const auto home = QDir::homePath();
		const auto newPath = home + u"/TelegramDesktop"_q;
		const auto oldPath = QStandardPaths::writableLocation(
			QStandardPaths::AppDataLocation);
		if (!QFileInfo::exists(newPath)
			&& !oldPath.isEmpty()
			&& QFileInfo::exists(oldPath)) {
			QDir().mkpath(home);
			if (!QDir().rename(oldPath, newPath)) {
				CopyDirectoryRecursively(oldPath, newPath);
				QDir(oldPath).removeRecursively();
			}
		}
		return newPath + QChar('/');
	}();
	return result;
}

constexpr auto kMaxPlatformEventBytes = 16 * 1024;

std::mutex HandlersMutex;

std::vector<std::pair<const void *, PlatformEventCallback>> &Handlers() {
	static auto result = std::vector<
		std::pair<const void *, PlatformEventCallback>>();
	return result;
}

bool DispatchEventToHandlers(const QJsonObject &event) {
	auto handlers = std::vector<PlatformEventCallback>();
	{
		const auto guard = std::lock_guard(HandlersMutex);
		handlers.reserve(Handlers().size());
		for (const auto &entry : Handlers()) {
			handlers.push_back(entry.second);
		}
	}
	for (const auto &handler : handlers) {
		if (handler && handler(event)) {
			return true;
		}
	}
	return false;
}

bool DispatchPlatformEvent(const char *serialized) {
	if (!serialized) {
		return false;
	}
	const auto size = strnlen(serialized, kMaxPlatformEventBytes + 1);
	if (!size || size > kMaxPlatformEventBytes) {
		return false;
	}
	const auto document = QJsonDocument::fromJson(
		QByteArray(serialized, int(size)));
	return document.isObject()
		&& DispatchEventToHandlers(document.object());
}

struct EventBinding {
	void (*flush)() = nullptr;
};

EventBinding EnsurePlatformEventHandler() {
	using RegisterHandler = void (*)(bool (*)(const char *));
	static const auto result = [] {
		auto result = EventBinding();
		const auto library = dlopen("libentry.so", RTLD_NOW | RTLD_LOCAL);
		if (!library) {
			return result;
		}
		const auto callback = reinterpret_cast<RegisterHandler>(dlsym(
			library,
			"TelegramRegisterPlatformEventHandler"));
		result.flush = reinterpret_cast<void (*)()>(dlsym(
			library,
			"TelegramFlushPlatformEvents"));
		if (callback) {
			callback(&DispatchPlatformEvent);
		}
		return result;
	}();
	return result;
}

} // namespace

bool SendCommandToPlatform(const QJsonObject &command) {
	return SendPlatformCommand(command);
}

void AddPlatformEventHandler(
		const void *token,
		PlatformEventCallback callback) {
	if (!token || !callback) {
		return;
	}
	{
		const auto guard = std::lock_guard(HandlersMutex);
		auto &handlers = Handlers();
		auto replaced = false;
		for (auto &entry : handlers) {
			if (entry.first == token) {
				entry.second = std::move(callback);
				replaced = true;
				break;
			}
		}
		if (!replaced) {
			handlers.emplace_back(token, std::move(callback));
		}
	}
	const auto binding = EnsurePlatformEventHandler();
	if (binding.flush) {
		binding.flush();
	}
}

void RemovePlatformEventHandler(const void *token) {
	const auto guard = std::lock_guard(HandlersMutex);
	auto &handlers = Handlers();
	for (auto i = handlers.begin(); i != handlers.end(); ++i) {
		if (i->first == token) {
			handlers.erase(i);
			return;
		}
	}
}

void SetApplicationIcon(const QIcon &icon) {
	QApplication::setWindowIcon(icon);
}

void RemoveStartingWindow() {
	using Callback = void (*)();
	const auto library = dlopen("libentry.so", RTLD_NOW | RTLD_LOCAL);
	if (!library) {
		return;
	}
	const auto callback = reinterpret_cast<Callback>(dlsym(
		library,
		"TelegramRemoveStartingWindow"));
	if (callback) {
		callback();
	}
	dlclose(library);
}

QString SingleInstanceLocalServerName(const QString &hash) {
	return QDir::tempPath() + u"/tdesktop-"_q + hash;
}

PermissionStatus GetPermissionStatus(PermissionType type) {
	return PermissionStatusFromQt(
		QCoreApplication::instance()->checkPermission(
			PermissionForType(type)));
}

void RequestPermission(
		PermissionType type,
		Fn<void(PermissionStatus)> resultCallback) {
	QCoreApplication::instance()->requestPermission(
		PermissionForType(type),
		QCoreApplication::instance(),
		[callback = std::move(resultCallback)](
				const QPermission &permission) mutable {
			if (callback) {
				callback(PermissionStatusFromQt(permission.status()));
			}
		});
}

void OpenSystemSettingsForPermission(PermissionType type) {
	SendPlatformCommand({
		{ u"version"_q, 1 },
		{ u"type"_q, u"permission.openSettings"_q },
		{ u"operationId"_q, u"18446744073709551615"_q },
		{ u"permission"_q, (type == PermissionType::Microphone)
			? u"microphone"_q
			: u"camera"_q },
	});
}

bool OpenSystemSettings(SystemSettingsType type) {
	return false;
}

bool AutostartSupported() {
	return false;
}

void AutostartToggle(bool enabled, Fn<void(bool)> done) {
	if (done) {
		done(false);
	}
}

bool AutostartSkip() {
	return true;
}

bool TrayIconSupported() {
	return QSystemTrayIcon::isSystemTrayAvailable();
}

bool SkipTaskbarSupported() {
	return false;
}

QString ExecutablePathForShortcuts() {
	return QCoreApplication::applicationFilePath();
}

QString psAppDataPath() {
	return AppDataPathOnce();
}

int psCleanup() {
	return 0;
}

int psFixPrevious() {
	return 0;
}

void SetupMediaControlsHandler() {
	static const char Token = 0;
	AddPlatformEventHandler(&Token, [] (const QJsonObject &event) {
		if (event.value(u"type"_q).toString() != u"media.command"_q) {
			return false;
		}
		base::Platform::HandleOhosMediaControlsCommand(event);
		return true;
	});
	base::Platform::SetOhosMediaControlsUpdate([] (const QJsonObject &state) {
		auto command = state;
		command.insert(u"version"_q, 1);
		command.insert(u"type"_q, u"media.update"_q);
		SendCommandToPlatform(command);
	});
}

void start() {
	QGuiApplication::setDesktopFileName(u"org.telegram.desktop"_q);
	File::Initialize();
	SetupFileShareHandler();
	SetupMediaControlsHandler();
}

void finish() {
	SendCommandToPlatform({
		{ u"version"_q, 1 },
		{ u"type"_q, u"app.terminate"_q },
	});
}

void NewVersionLaunched(int oldVersion) {
}

QImage DefaultApplicationIcon() {
	return QImage();
}

QString ApplicationIconName() {
	return u"org.telegram.desktop"_q;
}

void LaunchMaps(const Data::LocationPoint &point, Fn<void()> fail) {
	const auto url = u"https://maps.google.com/?q=%1,%2"_q
		.arg(point.lat())
		.arg(point.lon());
	if (!QDesktopServices::openUrl(QUrl(url)) && fail) {
		fail();
	}
}

namespace ThirdParty {

void start() {
}

void finish() {
}

} // namespace ThirdParty
} // namespace Platform

void psSendToMenu(bool send, bool silent) {
}

QString psAppDataPath() {
	return Platform::AppDataPathOnce();
}

int psCleanup() {
	return 0;
}

int psFixPrevious() {
	return 0;
}

QString psAppCachePath() {
	const auto home = QDir::homePath();
	return QFileInfo(home).absolutePath() + u"/cache/"_q;
}

bool linuxMoveFile(const char *from, const char *to) {
	return std::rename(from, to) == 0;
}
