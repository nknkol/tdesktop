/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#pragma once

#include "base/basic_types.h"

#include <QtCore/QString>

#include <vector>

namespace Platform::Permissions {

struct Status {
	QString id;
	bool granted = false;
};

using States = std::vector<Status>;
using StatesCallback = Fn<void(States)>;

void Query(StatesCallback done);
void Request(const QString &id, StatesCallback done);

} // namespace Platform::Permissions
