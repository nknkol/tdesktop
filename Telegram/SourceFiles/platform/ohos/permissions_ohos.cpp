/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/permissions_ohos.h"

#include "platform/ohos/specific_ohos.h"

#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>

#include <crl/crl_on_main.h>

#include <map>
#include <utility>

namespace Platform::Permissions {
namespace {

enum class Kind {
	Query,
	Request,
};

char PermissionsToken = 0;
uint64 OperationCounter = 1;
std::map<QString, std::pair<Kind, StatesCallback>> Waiters;

void SendList(StatesCallback done);

[[nodiscard]] States ParseStates(const QJsonObject &event) {
	auto result = States();
	const auto data = event.value(u"data"_q).toString();
	if (data.isEmpty()) {
		return result;
	}
	const auto parsed = QJsonDocument::fromJson(data.toUtf8());
	if (!parsed.isArray()) {
		return result;
	}
	for (const auto &value : parsed.array()) {
		const auto object = value.toObject();
		auto status = Status();
		status.id = object.value(u"id"_q).toString();
		status.granted = object.value(u"granted"_q).toBool();
		if (!status.id.isEmpty()) {
			result.push_back(std::move(status));
		}
	}
	return result;
}

[[nodiscard]] bool Send(
		const QString &type,
		Kind kind,
		const QString &permission,
		StatesCallback done) {
	auto command = QJsonObject();
	command.insert(u"version"_q, 1);
	command.insert(u"type"_q, type);
	const auto operationId = QString::number(OperationCounter++);
	command.insert(u"operationId"_q, operationId);
	if (!permission.isEmpty()) {
		command.insert(u"permission"_q, permission);
	}
	if (!SendCommandToPlatform(command)) {
		return false;
	}
	Waiters.emplace(operationId, std::make_pair(kind, std::move(done)));
	return true;
}

void SendList(StatesCallback done) {
	auto copy = done;
	if (!Send(u"permissions.list"_q, Kind::Query, QString(), std::move(copy))) {
		if (done) {
			done(States());
		}
	}
}

void HandleResult(const QJsonObject &event) {
	const auto operationId = event.value(u"operationId"_q).toString();
	const auto i = Waiters.find(operationId);
	if (i == Waiters.end()) {
		return;
	}
	auto waiter = std::move(i->second);
	Waiters.erase(i);
	if (!waiter.second) {
		return;
	} else if (waiter.first == Kind::Query) {
		waiter.second(ParseStates(event));
	} else if (event.value(u"success"_q).toBool()) {
		SendList(std::move(waiter.second));
	} else {
		waiter.second(States());
	}
}

void EnsureHandlers() {
	static auto installed = false;
	if (installed) {
		return;
	}
	installed = true;
	AddPlatformEventHandler(&PermissionsToken, [] (const QJsonObject &event) {
		if (event.value(u"type"_q).toString() != u"operation.result"_q) {
			return false;
		}
		const auto type = event.value(u"commandType"_q).toString();
		if (type != u"permissions.list"_q && type != u"permissions.request"_q) {
			return false;
		}
		const auto copy = event;
		crl::on_main([copy] {
			HandleResult(copy);
		});
		return true;
	});
}

} // namespace

void Query(StatesCallback done) {
	EnsureHandlers();
	SendList(std::move(done));
}

void Request(const QString &id, StatesCallback done) {
	EnsureHandlers();
	auto copy = done;
	if (!Send(u"permissions.request"_q, Kind::Request, id, std::move(copy))) {
		if (done) {
			done(States());
		}
	}
}

} // namespace Platform::Permissions
