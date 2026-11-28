/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/file_save_ohos.h"

#include "platform/ohos/specific_ohos.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonObject>
#include <QtCore/QMimeDatabase>
#include <QtCore/QTimer>

#include <crl/crl_on_main.h>
#include <crl/crl_time.h>

#include <map>
#include <set>
#include <vector>

namespace Platform::File {
namespace {

constexpr auto kPollInterval = 200;
constexpr auto kStableChecks = 2;
constexpr auto kPickTimeout = crl::time(90 * 1000);

constexpr auto kDownloadSendRetry = crl::time(1000);
constexpr auto kDownloadDeniedRetry = crl::time(30 * 60 * 1000);
constexpr auto kDownloadRequestTimeout = crl::time(10 * 1000);

std::set<QString> Known;
std::set<QString> Pending;
std::set<QString> Ready;
std::map<QString, qint64> Sizes;
std::map<QString, int> Stable;
std::map<QString, crl::time> Started;
std::map<QString, QString> Targets;
std::map<QString, QString> Picks;
std::map<QString, QString> Copies;
QTimer *WatchTimer = nullptr;
uint64 OperationCounter = 1;
char ExportToken = 0;
QString DownloadsPath;
QString DownloadsRequest;
crl::time DownloadsRequestTime = 0;
crl::time DownloadsNextAttempt = 0;

void PollStaging();
void SendCopyToTarget(const QString &path);

void LogDiag(const QString &line) {
	auto log = QFile(::psAppCachePath() + u"download-diag.log"_q);
	if (log.open(QIODevice::WriteOnly | QIODevice::Append)) {
		log.write(line.toUtf8());
	}
}

void Forget(const QString &path) {
	Pending.erase(path);
	Ready.erase(path);
	Targets.erase(path);
	Started.erase(path);
	Sizes.erase(path);
	Stable.erase(path);
}

void HandlePickResult(const QString &operationId, const QJsonObject &event) {
	const auto pick = Picks.find(operationId);
	if (pick == Picks.end()) {
		return;
	}
	const auto path = pick->second;
	Picks.erase(pick);
	if (!event.value(u"success"_q).toBool()) {
		LogDiag(u"pick cancelled "_q + QFileInfo(path).fileName()
			+ u" code="_q
			+ QString::number(event.value(u"errorCode"_q).toInt())
			+ u"\n"_q);
		Forget(path);
		return;
	}
	const auto target = event.value(u"uri"_q).toString();
	if (target.isEmpty()) {
		LogDiag(u"pick empty "_q + QFileInfo(path).fileName() + u"\n"_q);
		Forget(path);
		return;
	}
	Targets[path] = target;
	LogDiag(u"pick target "_q + QFileInfo(path).fileName() + u"\n"_q);
	if (Ready.find(path) != Ready.end()) {
		SendCopyToTarget(path);
	}
}

void HandleCopyResult(const QString &operationId, const QJsonObject &event) {
	const auto copy = Copies.find(operationId);
	if (copy == Copies.end()) {
		return;
	}
	const auto path = copy->second;
	Copies.erase(copy);
	LogDiag(u"copy "_q + QFileInfo(path).fileName()
		+ (event.value(u"success"_q).toBool() ? u" ok"_q : u" failed"_q)
		+ u" code="_q
		+ QString::number(event.value(u"errorCode"_q).toInt())
		+ u"\n"_q);
	Forget(path);
}

void HandleResult(const QJsonObject &event) {
	const auto type = event.value(u"commandType"_q).toString();
	const auto operationId = event.value(u"operationId"_q).toString();
	if (type == u"file.pick"_q) {
		HandlePickResult(operationId, event);
	} else if (type == u"file.copy"_q) {
		HandleCopyResult(operationId, event);
	} else if (type == u"file.downloads"_q) {
		if (operationId != DownloadsRequest) {
			return;
		}
		DownloadsRequest.clear();
		if (event.value(u"success"_q).toBool()) {
			DownloadsPath = event.value(u"path"_q).toString();
			LogDiag(u"result path=" + DownloadsPath + u"\n"_q);
			if (!DownloadsPath.isEmpty()) {
				DownloadsPath += QChar('/');
			}
		} else {
			LogDiag(u"result failed code="_q
				+ QString::number(event.value(u"errorCode"_q).toInt())
				+ u"\n"_q);
			DownloadsNextAttempt = crl::now() + kDownloadDeniedRetry;
		}
	}
}

void EnsureHandlers() {
	static auto installed = false;
	if (installed) {
		return;
	}
	installed = true;
	AddPlatformEventHandler(&ExportToken, [] (const QJsonObject &event) {
		if (event.value(u"type"_q).toString() != u"operation.result"_q) {
			return false;
		}
		const auto type = event.value(u"commandType"_q).toString();
		if (type != u"file.pick"_q
			&& type != u"file.copy"_q
			&& type != u"file.downloads"_q) {
			return false;
		}
		const auto copy = event;
		crl::on_main([copy] {
			HandleResult(copy);
		});
		return true;
	});
}

void EnsureTimer() {
	if (WatchTimer) {
		return;
	}
	WatchTimer = new QTimer(QCoreApplication::instance());
	WatchTimer->setInterval(kPollInterval);
	QObject::connect(WatchTimer, &QTimer::timeout, [] {
		PollStaging();
		RequestDownloadDirectory();
	});
	WatchTimer->start();
}

[[nodiscard]] QStringList StagedFiles() {
	const auto info = QFileInfo(StagingDirectory());
	if (!info.isDir()) {
		return QStringList();
	}
	auto result = QStringList();
	const auto entries = QDir(info.absoluteFilePath()).entryInfoList(
		QDir::Files | QDir::Hidden | QDir::NoDotAndDotDot);
	for (const auto &entry : entries) {
		result.push_back(entry.absoluteFilePath());
	}
	return result;
}

void SendPick(const QString &path) {
	const auto operationId = QString::number(OperationCounter++);
	auto command = QJsonObject();
	command.insert(u"version"_q, 1);
	command.insert(u"type"_q, u"file.pick"_q);
	command.insert(u"operationId"_q, operationId);
	command.insert(u"name"_q, QFileInfo(path).fileName());
	const auto sent = SendCommandToPlatform(command);
	LogDiag(u"pick "_q + QFileInfo(path).fileName()
		+ (sent ? u" sent\n"_q : u" failed\n"_q));
	if (sent) {
		Picks.emplace(operationId, path);
	}
}

void SendCopyToTarget(const QString &path) {
	const auto target = Targets.find(path);
	if (target == Targets.end()) {
		return;
	}
	const auto operationId = QString::number(OperationCounter++);
	auto command = QJsonObject();
	command.insert(u"version"_q, 1);
	command.insert(u"type"_q, u"file.copy"_q);
	command.insert(u"operationId"_q, operationId);
	command.insert(u"path"_q, path);
	command.insert(u"uri"_q, target->second);
	command.insert(u"name"_q, QFileInfo(path).fileName());
	const auto sent = SendCommandToPlatform(command);
	LogDiag(u"copy "_q + QFileInfo(path).fileName()
		+ (sent ? u" sent\n"_q : u" failed\n"_q));
	if (sent) {
		Copies.emplace(operationId, path);
	}
}

void PollStaging() {
	auto seen = std::set<QString>();
	const auto files = StagedFiles();
	for (const auto &path : files) {
		seen.emplace(path);
		if (Known.find(path) != Known.end()) {
			continue;
		} else if (Pending.find(path) == Pending.end()
			&& Ready.find(path) == Ready.end()) {
			continue;
		}
		const auto size = QFileInfo(path).size();
		if (size <= 0) {
			continue;
		} else if (Sizes[path] != size) {
			Sizes[path] = size;
			Stable[path] = 1;
			continue;
		} else if (++Stable[path] < kStableChecks) {
			continue;
		}
		Known.emplace(path);
		Sizes.erase(path);
		Stable.erase(path);
		if (Pending.erase(path)) {
			Ready.emplace(path);
			SendCopyToTarget(path);
		}
	}
	for (auto i = Sizes.begin(); i != Sizes.end();) {
		i = (seen.find(i->first) == seen.end())
			? Sizes.erase(i)
			: std::next(i);
	}
	for (auto i = Stable.begin(); i != Stable.end();) {
		i = (seen.find(i->first) == seen.end())
			? Stable.erase(i)
			: std::next(i);
	}

	const auto now = crl::now();
	auto expired = std::vector<QString>();
	for (const auto &[path, started] : Started) {
		if (Pending.find(path) != Pending.end()
			&& now - started >= kPickTimeout) {
			expired.push_back(path);
		}
	}
	for (const auto &path : expired) {
		LogDiag(u"pick timeout "_q + QFileInfo(path).fileName() + u"\n"_q);
		Forget(path);
	}
}

} // namespace

QString StagingDirectory() {
	return ::psAppCachePath() + u"outgoing"_q + QChar('/');
}

QString StagedPathForSave(const QString &suggestedName) {
	auto name = QFileInfo(suggestedName).fileName();
	if (name.isEmpty()) {
		name = u"file"_q;
	}
	const auto directory = StagingDirectory();
	if (!QDir().mkpath(directory)) {
		return QString();
	}
	const auto info = QFileInfo(name);
	const auto base = info.completeBaseName().isEmpty()
		? name
		: info.completeBaseName();
	const auto extension = info.suffix().isEmpty()
		? QString()
		: (u"."_q + info.suffix());
	auto result = directory + name;
	for (auto i = 1; QFileInfo::exists(result) && i != 1000; ++i) {
		result = directory + base + u"-"_q + QString::number(i) + extension;
	}
	Pending.emplace(result);
	Started[result] = crl::now();
	LogDiag(u"staged path="_q + result + u"\n"_q);
	SendPick(result);
	return result;
}

void StartStagingWatch() {
	static auto started = false;
	if (started) {
		return;
	}
	started = true;
	QDir().mkpath(StagingDirectory());
	for (const auto &path : StagedFiles()) {
		Known.emplace(path);
	}
	EnsureHandlers();
	EnsureTimer();
}

void Initialize() {
	StartStagingWatch();
}

bool OpenWithChooser(const QString &path) {
	if (path.isEmpty() || !QFileInfo(path).exists()) {
		return false;
	}
	EnsureHandlers();
	auto command = QJsonObject();
	command.insert(u"version"_q, 1);
	command.insert(u"type"_q, u"file.openWith"_q);
	command.insert(u"path"_q, path);
	command.insert(
		u"mime"_q,
		QMimeDatabase().mimeTypeForFile(
			path,
			QMimeDatabase::MatchExtension).name());
	const auto sent = SendCommandToPlatform(command);
	LogDiag(u"openWith "_q + QFileInfo(path).fileName()
		+ (sent ? u" sent\n"_q : u" failed\n"_q));
	return sent;
}

QString DownloadDirectory() {
	return DownloadsPath;
}

void RefreshDownloadDirectory() {
	DownloadsNextAttempt = 0;
	RequestDownloadDirectory();
}

void HandleDownloadedFile(const QString &path) {
	const auto staging = StagingDirectory();
	if (!path.startsWith(staging)) {
		return;
	}
	StartStagingWatch();
	Known.erase(path);
	Sizes.erase(path);
	Stable.erase(path);
	Pending.emplace(path);
	Started[path] = crl::now();
	SendPick(path);
}

void RequestDownloadDirectory() {
	if (!DownloadsPath.isEmpty()) {
		return;
	}
	const auto now = crl::now();
	if (!DownloadsRequest.isEmpty()) {
		if (now - DownloadsRequestTime < kDownloadRequestTimeout) {
			return;
		}
		LogDiag(u"request timeout "_q + DownloadsRequest + u"\n"_q);
		DownloadsRequest.clear();
	}
	if (now < DownloadsNextAttempt) {
		return;
	}
	EnsureHandlers();
	DownloadsRequest = QString::number(OperationCounter++);
	DownloadsRequestTime = crl::now();
	auto command = QJsonObject();
	command.insert(u"version"_q, 1);
	command.insert(u"type"_q, u"file.downloads"_q);
	command.insert(u"operationId"_q, DownloadsRequest);
	const auto sent = SendCommandToPlatform(command);
	LogDiag(u"request " + DownloadsRequest + (sent ? u" sent\n"_q : u" failed\n"_q));
	if (!sent) {
		DownloadsRequest.clear();
		DownloadsNextAttempt = crl::now() + kDownloadSendRetry;
	}
}

} // namespace Platform::File
