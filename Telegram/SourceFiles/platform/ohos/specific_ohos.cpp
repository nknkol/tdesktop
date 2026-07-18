/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/specific_ohos.h"

#include "data/data_location.h"

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QStandardPaths>
#include <QtGui/QDesktopServices>
#include <QtGui/QGuiApplication>
#include <QtWidgets/QApplication>
#include <QtWidgets/QSystemTrayIcon>

#include <cstdio>

namespace Platform {

void SetApplicationIcon(const QIcon &icon) {
	QApplication::setWindowIcon(icon);
}

QString SingleInstanceLocalServerName(const QString &hash) {
	return QDir::tempPath() + u"/tdesktop-"_q + hash;
}

PermissionStatus GetPermissionStatus(PermissionType type) {
	return PermissionStatus::CanRequest;
}

void RequestPermission(
		PermissionType type,
		Fn<void(PermissionStatus)> resultCallback) {
	resultCallback(PermissionStatus::CanRequest);
}

void OpenSystemSettingsForPermission(PermissionType type) {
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
	return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
		+ '/';
}

int psCleanup() {
	return 0;
}

int psFixPrevious() {
	return 0;
}

void start() {
	QGuiApplication::setDesktopFileName(u"org.telegram.desktop"_q);
}

void finish() {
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
	return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
		+ '/';
}

int psCleanup() {
	return 0;
}

int psFixPrevious() {
	return 0;
}

bool linuxMoveFile(const char *from, const char *to) {
	return std::rename(from, to) == 0;
}
