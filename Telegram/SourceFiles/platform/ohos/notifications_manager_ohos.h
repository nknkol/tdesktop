/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#pragma once

#include "platform/platform_notifications_manager.h"

namespace Platform::Notifications {

class Manager final : public Window::Notifications::DummyManager {
public:
	using DummyManager::DummyManager;
};

} // namespace Platform::Notifications
